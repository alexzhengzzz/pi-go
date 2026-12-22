import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { request as httpRequest } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { promisify } from 'node:util';
import { AlertService } from '../host/daemon/alerts.mjs';
import { FeedService, bridgeAlertToCard, bridgeScheduleRunToCard, bridgeAgentRunToCard } from '../host/daemon/feed.mjs';
import { TrendWatch } from '../host/daemon/trend-watch.mjs';
import { createDaemonHost } from '../host/daemon/host.mjs';
import { WorkspaceRegistry } from '../host/daemon/registry.mjs';
import { RuntimePool } from '../host/daemon/runtimes.mjs';
import { localRequest } from '../host/bridge/local-ipc.mjs';
import { pushMessage, RunPush } from '../host/bridge/run-push.mjs';
import { readRunFullText, saveRunResult } from '../host/bridge/run-results.mjs';

const runExec = promisify(execFile);

function requestHttp(port, method, path, body, token) {
  return new Promise((resolve, reject) => {
    const payload = body !== undefined ? JSON.stringify(body) : undefined;
    const req = httpRequest({
      host: '127.0.0.1',
      port,
      method,
      path,
      headers: {
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...(payload ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) } : {}),
      },
    }, (res) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => {
        const buffer = Buffer.concat(chunks);
        let data;
        try { data = JSON.parse(buffer.toString('utf8')); } catch { data = buffer; }
        resolve({ status: res.statusCode, headers: res.headers, data, raw: buffer });
      });
    });
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

async function waitFor(fn, timeoutMs = 4000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const val = await fn();
    if (val) return val;
    await new Promise((r) => setTimeout(r, 40));
  }
  throw new Error('timed_out');
}

test('FeedService handles persistence, dedup cooldown, pagination, read/star, and active live_view', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-unit-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  let clock = 1_797_149_000_000;
  const file = join(dir, 'feed.json');
  const feed = new FeedService(file, { now: () => clock });

  // 1. Push stock live_view signal with dedup_key
  const [s1, r1] = feed.push({
    channel: 'stock',
    priority: 'live_view',
    card_type: 'signal',
    title: '宁德时代 突破前高 +4.2%',
    summary: '15分钟放量突破 268.50',
    markdown: '### 异动明细\n\n- 现价：268.80\n- 量比：2.3',
    tags: ['300750', '突破'],
    dedup_key: 'stock:300750:breakout',
    cooldown_sec: 900,
  });
  assert.equal(s1, 200);
  assert.equal(r1.deduplicated, false);
  assert.equal(r1.pushed, true);
  assert.match(r1.card.id, /^card_[a-f0-9]{24}$/);

  // 2. Push same dedup_key within cooldown -> silent merge, no re-push
  clock += 300_000;
  const [s2, r2] = feed.push({
    channel: 'stock',
    priority: 'live_view',
    card_type: 'signal',
    title: '宁德时代 持续走强 +5.1%',
    summary: '15分钟放量突破 271.20',
    dedup_key: 'stock:300750:breakout',
    cooldown_sec: 900,
  });
  assert.equal(s2, 200);
  assert.equal(r2.deduplicated, true);
  assert.equal(r2.pushed, false);
  assert.equal(r2.card.id, r1.card.id);
  assert.equal(r2.card.title, '宁德时代 持续走强 +5.1%');
  assert.equal(r2.card.suppressed_count, 1);

  // 3. Push daily digest + agent status with session_ref + silent card
  clock += 1000;
  const [, daily] = feed.push({
    channel: 'daily',
    priority: 'normal',
    card_type: 'digest',
    title: 'AI 早报 12-13',
    markdown: '# 今日要闻\n\n1. 新模型发布\n2. 端侧推理提速',
    tags: ['AIHOT'],
  });
  clock += 1000;
  const [, agent] = feed.push({
    channel: 'agent',
    priority: 'urgent',
    card_type: 'status',
    title: 'Codex 构建完成',
    summary: '所有单元测试通过',
    session_ref: { provider: 'codex', session_id: 'sess-123', workspace: '/tmp/repo' },
  });
  clock += 1000;
  const [, silent] = feed.push({
    channel: 'system',
    priority: 'silent',
    card_type: 'status',
    title: '后台静默同步完成',
  });
  assert.equal(silent.pushed, false);

  // 4. After cooldown expires, same dedup_key creates a new card
  clock += 901_000;
  const [, rAfter] = feed.push({
    channel: 'stock',
    priority: 'urgent',
    card_type: 'signal',
    title: '宁德时代 二次拉升 +6.8%',
    dedup_key: 'stock:300750:breakout',
    cooldown_sec: 900,
  });
  assert.equal(rAfter.deduplicated, false);
  assert.equal(rAfter.pushed, true);
  assert.notEqual(rAfter.card.id, r1.card.id);

  // 5. List pagination, channel filtering, active_live_card, unread counts
  const [ls, page1] = feed.list({ limit: 2 });
  assert.equal(ls, 200);
  assert.equal(page1.cards.length, 2);
  assert.ok(page1.next_cursor);
  assert.equal(page1.total, 5);
  assert.equal(page1.unread_counts.all, 5);
  assert.equal(page1.unread_counts.stock, 2);
  assert.equal(page1.active_live_card?.id, r1.card.id);

  const [, page2] = feed.list({ limit: 2, cursor: page1.next_cursor });
  assert.equal(page2.cards.length, 2);
  assert.notEqual(page2.cards[0].id, page1.cards[1].id);

  // 6. Star, read, read-all, reload persistence
  assert.equal(feed.toggleStar(daily.card.id, true)[0], 200);
  assert.equal(feed.markRead(r1.card.id, true)[0], 200);
  const [, starredList] = feed.list({ starred: true });
  assert.deepEqual(starredList.cards.map((c) => c.id), [daily.card.id]);
  assert.equal(starredList.active_live_card, null); // live_view card was marked read

  const [, readOnlyList] = feed.list({ read_only: true });
  assert.deepEqual(readOnlyList.cards.map((c) => c.id), [r1.card.id]);
  const [, stockReadList] = feed.list({ channel: 'stock', read_only: true });
  assert.deepEqual(stockReadList.cards.map((c) => c.id), [r1.card.id]);
  const [, dailyReadList] = feed.list({ channel: 'daily', read_only: true });
  assert.deepEqual(dailyReadList.cards, []);

  const [, readAll] = feed.markAllRead('daily');
  assert.equal(readAll.updated, 1);
  assert.equal(readAll.unread_counts.daily, 0);

  const reloaded = new FeedService(file, { now: () => clock });
  const [ds, detail] = reloaded.detail(agent.card.id);
  assert.equal(ds, 200);
  assert.deepEqual(detail.card.session_ref, { provider: 'codex', session_id: 'sess-123', workspace: '/tmp/repo' });
});

test('FeedService executes whitelisted One-tap Actions and pushes result card back into feed', async (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-action-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const scriptPath = join(dir, 'deep-dive.mjs');
  writeFileSync(scriptPath, `
    let raw = '';
    for await (const chunk of process.stdin) raw += chunk;
    const payload = JSON.parse(raw);
    process.stdout.write(JSON.stringify({
      title: '深度分析：' + payload.card.title,
      summary: '已完成深度分析 (' + payload.params.ticker + ')',
      markdown: '## 结论\\n\\n趋势强势，量价配合良好。',
      priority: 'normal'
    }));
  `, { mode: 0o700 });
  const actionsFile = join(dir, 'feed-actions.json');
  writeFileSync(actionsFile, JSON.stringify({
    actions: {
      deep_dive_stock: {
        command: process.execPath,
        args: [scriptPath],
        timeout_sec: 10,
      }
    }
  }), { mode: 0o600 });

  const feed = new FeedService(join(dir, 'feed.json'), { actionsFile });
  const [, pushed] = feed.push({
    channel: 'stock',
    priority: 'urgent',
    card_type: 'signal',
    title: '中际旭创 放量异动',
    actions: [
      { id: 'deep_dive', label: '让 AI 深度分析', action_key: 'deep_dive_stock', params: { ticker: '300308' } },
      { id: 'evil', label: '未授权脚本', action_key: 'not_in_whitelist', params: {} },
    ],
  });

  // Non-whitelisted action is blocked with 403
  assert.equal(feed.triggerAction(pushed.card.id, { action_id: 'evil' })[0], 403);

  // Whitelisted action returns 202 and pushes a new card asynchronously
  const [status, res] = feed.triggerAction(pushed.card.id, { action_id: 'deep_dive' });
  assert.equal(status, 202);
  assert.equal(res.accepted, true);

  const generated = await waitFor(() => {
    const [, listed] = feed.list({});
    return listed.cards.find((c) => c.title.startsWith('深度分析：'));
  });
  assert.equal(generated.channel, 'stock');
  assert.match(generated.summary, /300308/);
});

test('RunPush routes FeedCard priorities (silent skipped, normal/urgent/live_view payloads)', async (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-push-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  process.env.PIGO_STATE_DIR = dir;
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const account = { project: '12345', keyId: 'k1', issuer: 'iss', privateKey, test: true };
  const sent = [];
  const bridge = new RunPush(join(dir, 'pair.json'), {
    account,
    fetch: async (_url, opts) => {
      sent.push(JSON.parse(opts.body));
      return { ok: true, json: async () => ({ code: '80000000' }) };
    }
  });
  const reg = { enabled: true, token: 't'.repeat(112), device: 'd'.repeat(64) };
  assert.equal(bridge.register('bearer-1', reg)[0], 200);

  const now = Date.now();
  const events = [
    { id: 'card_111111111111111111111111', cardId: 'card_111111111111111111111111', feedCard: true, channel: 'system', priority: 'silent', title: 'Silent', summary: 'Should skip', finishedAt: now },
    { id: 'card_222222222222222222222222', cardId: 'card_222222222222222222222222', feedCard: true, channel: 'daily', priority: 'normal', title: 'AI 日报', summary: '今日摘要', finishedAt: now },
    { id: 'card_333333333333333333333333', cardId: 'card_333333333333333333333333', feedCard: true, channel: 'stock', priority: 'urgent', title: '异动提醒', summary: '突破前高', finishedAt: now },
    { id: 'card_444444444444444444444444', cardId: 'card_444444444444444444444444', feedCard: true, channel: 'stock', priority: 'live_view', title: '盘中实况', summary: '+3.5%', finishedAt: now },
  ];
  await bridge.deliver(events, 'bearer-1', () => true);

  assert.equal(sent.length, 3);
  assert.equal(sent[0].payload.notification.category, 'WORK');
  assert.equal(sent[0].payload.notification.clickAction.data.pigoPushCard, 'card_222222222222222222222222');
  assert.equal(sent[1].payload.notification.category, 'IM');
  assert.match(sent[1].payload.notification.title, /^【紧急】/);
  assert.equal(sent[1].payload.notification.clickAction.data.pigoPushPriority, 'urgent');
  assert.equal(sent[2].payload.notification.clickAction.data.pigoPushPriority, 'live_view');
  assert.equal(sent[2].pushOptions.ttl, 1800);

  // Verify direct pushMessage helper
  const urgentMsg = pushMessage(events[2], { device: 'd'.repeat(64), token: 't'.repeat(112) }, false);
  assert.equal(urgentMsg.payload.notification.clickAction.data.pigoPushChannel, 'stock');
});

test('Bridge mappers convert alerts, schedule runs, and agent runs into typed FeedCards', () => {
  const stockCard = bridgeAlertToCard({ id: 'a1', source: 'tdx-scan', title: '开盘八法异动', body: '放量上攻', severity: 'warn', dedupeKey: 'k1' });
  assert.equal(stockCard.channel, 'stock');
  assert.equal(stockCard.card_type, 'signal');
  assert.equal(stockCard.priority, 'urgent');

  const dailyCard = bridgeScheduleRunToCard({ id: 'r1', name: '每日 AI 日报', status: 'succeeded', summary: '汇总', output: '# 日报\n正文', cwd: '/repo', sessionId: 's1' }, { kind: 'daily', agent: 'pi' });
  assert.equal(dailyCard.channel, 'daily');
  assert.equal(dailyCard.card_type, 'digest');
  assert.equal(dailyCard.session_ref?.session_id, 's1');

  const agentCard = bridgeAgentRunToCard({ id: 'run1', agent: 'agy', sessionId: 's2', cwd: '/proj', title: '修复 bug', status: 'waiting' });
  assert.equal(agentCard.channel, 'agent');
  assert.equal(agentCard.card_type, 'status');
  assert.equal(agentCard.priority, 'urgent');
  assert.deepEqual(agentCard.session_ref, { provider: 'agy', session_id: 's2', workspace: '/proj' });

  // Full output (>500 chars) is preserved in agent cards without 500-char truncation
  const longBody = '段落内容。'.repeat(240); // 1200 chars
  const longAgentCard = bridgeAgentRunToCard({
    id: 'run2',
    agent: 'pi',
    sessionId: 's3',
    cwd: '/repo',
    title: '分析代码架构',
    status: 'completed',
    summary: longBody.slice(0, 500),
    output: longBody,
  });
  assert.equal(longAgentCard.channel, 'agent');
  assert.ok(longAgentCard.markdown.includes(longBody));
  assert.ok(longAgentCard.markdown.length > 1200);

  // Orca-triggered Twitter / AIHOT daily runs route into daily digest with clean title & full body
  const twitterFull = `# X 热点日报｜2026-12-13\n\n## 今日一句话概览\n${'热点详情说明。'.repeat(160)}\n\n## 数据说明\n完整结尾。`;
  const twitterCard = bridgeAgentRunToCard({
    id: 'run3',
    agent: 'pi',
    sessionId: 's4',
    cwd: '/Users/alexzheng/Pi Go',
    title: '你是一名 X（Twitter）热点编辑。请获取过去 24 小时内的 X 最新热点，生成一份中文…',
    status: 'completed',
    finishedAt: 1797122850480,
    summary: twitterFull.slice(0, 500),
    output: twitterFull,
  });
  assert.equal(twitterCard.channel, 'daily');
  assert.equal(twitterCard.card_type, 'digest');
  assert.equal(twitterCard.title, 'X 热点日报｜2026-12-13');
  assert.equal(twitterCard.markdown, twitterFull);
  assert.ok(twitterCard.markdown.endsWith('完整结尾。'));

  const aihotFull = `本次 AIHOT 实时查询成功\n- **北京时间**：2026-12-13 08:30\n${'AI 动态内容。'.repeat(150)}\n全部 5 条完毕。`;
  const aihotCard = bridgeAgentRunToCard({
    id: 'run4',
    agent: 'pi',
    sessionId: 's5',
    cwd: '/Users/alexzheng/Pi Go',
    title: '使用已安装的 aihot Skill，实时请求 AIHOT 的 /api/v1/agent/l…',
    status: 'completed',
    finishedAt: 1797121869803,
    summary: aihotFull.slice(0, 500),
    output: aihotFull,
  });
  assert.equal(aihotCard.channel, 'daily');
  assert.equal(aihotCard.card_type, 'digest');
  assert.equal(aihotCard.title, 'AIHOT 每日早报｜2026-12-13');
  assert.equal(aihotCard.markdown, aihotFull);
});

test('readRunFullText restores untruncated .text payload saved by saveRunResult', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-run-fulltext-'));
  const prevState = process.env.PIGO_STATE_DIR;
  process.env.PIGO_STATE_DIR = dir;
  t.after(() => {
    if (prevState === undefined) delete process.env.PIGO_STATE_DIR; else process.env.PIGO_STATE_DIR = prevState;
    rmSync(dir, { recursive: true, force: true });
  });
  const fullText = `# X 热点日报｜2026-12-13\n\n${'完整正文内容。'.repeat(200)}末尾标记`;
  const event = { id: 'run_full_1', agent: 'pi', sessionId: 'sess_1', cwd: '/tmp', title: '推特新闻', status: 'completed', finishedAt: 1797122850480 };
  saveRunResult('/tmp/profile', event, {}, fullText);
  const restored = readRunFullText('/tmp/profile', { ...event, hasFullResult: true });
  assert.equal(restored, fullText);
  assert.ok(restored.endsWith('末尾标记'));
});

test('End-to-end broker /api/feed/* + image streaming + pi-go push CLI + alert bridging', async (t) => {
  const root = mkdtempSync(join(tmpdir(), 'pigo-feed-e2e-'));
  const ipcDir = join(root, 'ipc');
  const stateDir = join(root, 'state');
  const agentDir = join(root, 'agent');
  const port = 19200 + Math.floor(Math.random() * 500);
  t.after(() => rmSync(root, { recursive: true, force: true }));

  const prevIpc = process.env.PIGO_IPC_DIR;
  const prevState = process.env.PIGO_STATE_DIR;
  const prevAgent = process.env.PI_CODING_AGENT_DIR;
  process.env.PIGO_IPC_DIR = ipcDir;
  process.env.PIGO_STATE_DIR = stateDir;
  process.env.PI_CODING_AGENT_DIR = agentDir;
  t.after(() => {
    if (prevIpc === undefined) delete process.env.PIGO_IPC_DIR; else process.env.PIGO_IPC_DIR = prevIpc;
    if (prevState === undefined) delete process.env.PIGO_STATE_DIR; else process.env.PIGO_STATE_DIR = prevState;
    if (prevAgent === undefined) delete process.env.PI_CODING_AGENT_DIR; else process.env.PI_CODING_AGENT_DIR = prevAgent;
  });

  // Write a tiny valid 1x1 PNG for image endpoint testing
  const pngPath = join(root, 'kline.png');
  const pngBytes = Buffer.from('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c63000100000500010d0a2db40000000049454e44ae426082', 'hex');
  writeFileSync(pngPath, pngBytes);

  const feed = new FeedService(join(root, 'feed.json'));
  const alerts = new AlertService(join(root, 'alerts.json'), {
    onEmit: (alert) => feed.push(bridgeAlertToCard(alert)),
  });
  const registry = new WorkspaceRegistry(join(root, 'workspaces.json'));
  const runtimes = new RuntimePool();
  const trend = new TrendWatch(join(root, 'trend.json'), { feed });
  const host = createDaemonHost({ registry, runtimes, alerts, feed, trend });
  await new Promise((resolve, reject) => {
    host.server.once('error', reject);
    host.server.listen(host.path, () => { host.server.off('error', reject); resolve(); });
  });
  t.after(() => {
    host.shutdown();
    host.server.close();
  });

  const broker = spawn(process.execPath, [join(process.cwd(), 'host/bridge/broker.mjs'), String(port)], {
    env: { ...process.env, PIGO_IPC_DIR: ipcDir, PIGO_STATE_DIR: stateDir, PI_CODING_AGENT_DIR: agentDir },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  t.after(() => { broker.kill('SIGTERM'); });

  const adminSock = join(ipcDir, `bridge-${port}.sock`);
  await waitFor(async () => {
    const res = await localRequest(adminSock, 'GET', '/status', undefined, 500).catch(() => undefined);
    return res?.status === 200;
  });

  const ticketReply = await localRequest(adminSock, 'POST', '/ticket', {});
  assert.equal(ticketReply.status, 200);
  const ticketFile = JSON.parse(readFileSync(ticketReply.data.file, 'utf8'));
  const pairRes = await requestHttp(port, 'POST', '/pair', { ticket: ticketFile.ticket });
  assert.equal(pairRes.status, 200);
  const token = pairRes.data.token;

  const watch = await requestHttp(port, 'POST', '/api/feed/trend', { operation: 'read' }, token);
  assert.equal(watch.status, 200);
  assert.equal(watch.data.trend.enabled, false);
  const options = { operation: 'update', revision: watch.data.trend.revision, enabled: true,
    digest: true, alerts: true, discovery: false, symbols: [] };
  assert.equal((await requestHttp(port, 'POST', '/api/feed/trend', options, token)).data.trend.enabled, true);
  assert.equal((await requestHttp(port, 'POST', '/api/feed/trend', options, token)).status, 409);

  // 1. Push via HTTP POST /api/feed/push (with local PNG image)
  const pushRes = await requestHttp(port, 'POST', '/api/feed/push', {
    channel: 'stock',
    priority: 'live_view',
    card_type: 'signal',
    title: '上证指数放量突破',
    summary: '3450 关键位确认',
    markdown: '### K 线信号\n\n放量阳线突破',
    images: [pngPath],
    dedup_key: 'idx:000001',
    cooldown_sec: 900,
  }, token);
  assert.equal(pushRes.status, 200);
  const cardId = pushRes.data.card.id;

  // 2. Push via `pi-go push` CLI
  const cliEnv = { ...process.env, PIGO_IPC_DIR: ipcDir, PIGO_STATE_DIR: stateDir, PI_CODING_AGENT_DIR: agentDir };
  const cliOut = await runExec(process.execPath, [
    join(process.cwd(), 'host/scripts/pigo-cli.mjs'), 'push',
    '--channel', 'daily',
    '--priority', 'normal',
    '--type', 'digest',
    '--title', 'CLI 每日早报',
    '--summary', 'CLI 推送摘要',
    '--markdown', '# 早报\n\n- 第一条',
    '--tag', 'daily-cli',
  ], { env: cliEnv });
  const cliJson = JSON.parse(cliOut.stdout);
  assert.equal(cliJson.card.channel, 'daily');
  assert.equal(cliJson.card.title, 'CLI 每日早报');

  // 3. Emit legacy alert -> bridged automatically into Feed
  alerts.emit({ source: 'stock-alert', title: '自选股涨停提醒', body: '封单超 5 亿', severity: 'warn', dedupeKey: 'zt1' });

  // 4. Query GET /api/feed, GET /api/feed/:id, GET /api/feed/:id/image/0, POST read/star
  const listRes = await requestHttp(port, 'GET', '/api/feed?channel=all&limit=10', undefined, token);
  assert.equal(listRes.status, 200);
  assert.equal(listRes.data.cards.length, 3);
  assert.equal(listRes.data.unread_counts.stock, 2);
  assert.equal(listRes.data.unread_counts.daily, 1);
  const inline = await requestHttp(port, 'GET', '/api/feed?channel=info&include_markdown=auto', undefined, token);
  assert.equal(inline.status, 200);
  assert.equal(inline.data.cards.find(card => card.title === 'CLI 每日早报')?.markdown, '# 早报\n\n- 第一条');

  const detailRes = await requestHttp(port, 'GET', `/api/feed/${cardId}`, undefined, token);
  assert.equal(detailRes.status, 200);
  assert.equal(detailRes.data.card.image_urls[0], `/api/feed/${cardId}/image/0`);

  const imgRes = await requestHttp(port, 'GET', `/api/feed/${cardId}/image/0`, undefined, token);
  assert.equal(imgRes.status, 200);
  assert.equal(imgRes.headers['content-type'], 'image/png');
  assert.deepEqual(imgRes.raw, pngBytes);

  const starRes = await requestHttp(port, 'POST', `/api/feed/${cardId}/star`, { starred: true }, token);
  assert.equal(starRes.status, 200);
  assert.equal(starRes.data.card.starred, true);

  const readRes = await requestHttp(port, 'POST', `/api/feed/${cardId}/read`, { read: true }, token);
  assert.equal(readRes.status, 200);
  assert.ok(readRes.data.card.read_at > 0);

  const readAllRes = await requestHttp(port, 'POST', '/api/feed/read-all', { channel: 'all' }, token);
  assert.equal(readAllRes.status, 200);
  assert.equal(readAllRes.data.unread_counts.all, 0);

  // 5. Delete single card via POST /api/feed/:id/delete and DELETE /api/feed/:id
  const delPostRes = await requestHttp(port, 'POST', `/api/feed/${cardId}/delete`, {}, token);
  assert.equal(delPostRes.status, 200);
  assert.equal(delPostRes.data.deleted, true);
  assert.equal(delPostRes.data.id, cardId);
  assert.equal(delPostRes.data.unread_counts.starred, 0);

  const missingAfterDel = await requestHttp(port, 'GET', `/api/feed/${cardId}`, undefined, token);
  assert.equal(missingAfterDel.status, 404);

  const delRestRes = await requestHttp(port, 'DELETE', `/api/feed/${cliJson.card.id}`, undefined, token);
  assert.equal(delRestRes.status, 200);
  assert.equal(delRestRes.data.deleted, true);

  const afterDelList = await requestHttp(port, 'GET', '/api/feed?channel=all&limit=10', undefined, token);
  assert.equal(afterDelList.status, 200);
  assert.equal(afterDelList.data.cards.length, 1);
});

test('FeedService.remove persists deletion and blocks backfill resurrection while allowing new live pushes', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-del-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  let clock = 1_797_150_000_000;
  const file = join(dir, 'feed.json');
  const feed = new FeedService(file, { now: () => clock });

  assert.equal(feed.remove('bad-id')[0], 400);
  assert.equal(feed.remove('card_0123456789abcdef01234567')[0], 404);

  const [, stock] = feed.push({
    channel: 'stock',
    priority: 'live_view',
    card_type: 'signal',
    title: '中芯国际放量 +5%',
    dedup_key: 'stock:688981:breakout',
  });
  const [, runCard] = feed.push({
    channel: 'agent',
    priority: 'normal',
    card_type: 'status',
    title: 'Codex 运行完成',
    dedup_key: 'agent-run:run_999',
  });

  const [delStatus, delData] = feed.remove(stock.card.id);
  assert.equal(delStatus, 200);
  assert.equal(delData.deleted, true);
  assert.equal(delData.active_live_card, null);
  assert.equal(delData.unread_counts.stock, 0);

  // Silent backfill must not resurrect deleted dedup_key
  const [bfStatus, bfData] = feed.push({
    channel: 'stock',
    title: '旧回填',
    dedup_key: 'stock:688981:breakout',
    silent_backfill: true,
  });
  assert.equal(bfStatus, 200);
  assert.equal(bfData.deduplicated, true);
  assert.equal(feed.list({ channel: 'stock' })[1].cards.length, 0);

  // Fresh live push with the same recurring stock dedup_key IS allowed
  clock += 1000;
  const [liveStatus, liveData] = feed.push({
    channel: 'stock',
    title: '中芯国际二次突破 +7%',
    dedup_key: 'stock:688981:breakout',
  });
  assert.equal(liveStatus, 200);
  assert.equal(liveData.deduplicated, false);
  assert.equal(feed.list({ channel: 'stock' })[1].cards.length, 1);

  // Deleting an agent-run card blocks broker re-sync for the same agent-run id
  assert.equal(feed.remove(runCard.card.id)[0], 200);
  const [, resync] = feed.push({
    channel: 'agent',
    title: 'Codex 运行完成',
    dedup_key: 'agent-run:run_999',
  });
  assert.equal(resync.deduplicated, true);
  assert.equal(feed.list({ channel: 'agent' })[1].cards.length, 0);

  // Reload from disk preserves deletion
  const reloaded = new FeedService(file, { now: () => clock });
  assert.equal(reloaded.list({ channel: 'all' })[1].cards.length, 1);
});

test('HarmonyOS frontstage uses FeedHomePage by default and hides TakeoverConsole behind backdoor + session_ref', () => {
  const indexSrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/pages/Index.ets'), 'utf8');
  const homeSrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/components/FeedHomePage.ets'), 'utf8');
  const detailSrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/components/FeedDetailPage.ets'), 'utf8');
  const settingsSrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/components/SettingsView.ets'), 'utf8');
  const storeSrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/model/PiGoPageStore.ets'), 'utf8');
  const abilitySrc = readFileSync(join(process.cwd(), 'harmony/entry/src/main/ets/EntryAbility.ets'), 'utf8');

  // Default entry renders FeedHomePage; TakeoverConsolePage is gated behind takeoverConsoleOpen
  assert.match(indexSrc, /if \(this\.store\.takeoverConsoleOpen\)\s*\{\s*TakeoverConsolePage/);
  assert.match(indexSrc, /FeedHomePage\(\{ store: this\.store \}\)/);
  assert.match(indexSrc, /FeedDetailPage\(\{ store: this\.store \}\)/);
  assert.match(storeSrc, /@Trace takeoverConsoleOpen: boolean = false;/);

  // Backdoor #1: 1000ms long press on FeedHomePage title with haptic feedback
  assert.match(homeSrc, /LongPressGesture\(\{ repeat: false, duration: 1000 \}\)/);
  assert.match(homeSrc, /enterTakeoverConsole\(undefined, true\)/);

  // Backdoor #2: Settings -> 高级 -> 会话接管控制台
  assert.match(settingsSrc, /mineEntry\('advanced', '高级'/);
  assert.match(settingsSrc, /打开会话接管控制台/);

  // Card context direct takeover ONLY when session_ref exists
  assert.match(detailSrc, /if \(card\.session_ref && card\.session_ref\.session_id\)/);
  assert.match(detailSrc, /value: '接管此会话'/);
  assert.match(detailSrc, /toggleSpeech\(card\)/);
  assert.match(detailSrc, /triggerAction\(card, action\)/);

  // Push Kit & Live View deep-link routing carries card_id
  assert.match(abilitySrc, /pigoPushCard/);
  assert.match(abilitySrc, /pigoLiveCard/);
  assert.match(indexSrc, /@SyncMonitor\('store\.appState\.pushLaunchCard'\)/);
  // Single-card deletion and particle dissolve wiring
  assert.match(homeSrc, /CardParticleDissolve/);
  assert.match(homeSrc, /\.swipeAction\(/);
  assert.match(homeSrc, /deleteCard\(card, true\)/);
  assert.match(homeSrc, /finishDeleteAnimation\(card\.id\)/);
  assert.match(detailSrc, /value: '删除卡片'/);

  // Focus-first calm UI invariants: porcelain default, dimmed scenic backdrop, single spotlight & editorial reader
  assert.match(storeSrc, /@Trace themeId: string = 'pure:porcelain';/);
  assert.match(indexSrc, /dimmed: true,/);
  assert.match(homeSrc, /FeedFocusCard/);
  assert.match(homeSrc, /id\('feed-floating-tabs'\)/);
  assert.match(homeSrc, /FEED_HOME_TABS/);
  assert.match(homeSrc, /ActionBoardView/);
  assert.match(indexSrc, /ActionDraftOverlay/);
  assert.match(detailSrc, /feedReaderCanvas/);
});

test('FeedService supports virtual info (stock+daily) and ai (agent) channel groups', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-groups-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const service = new FeedService(join(dir, 'feed.json'));
  service.push({ channel: 'stock', title: '开盘异动', summary: '信号' });
  service.push({ channel: 'daily', title: '每日早报', summary: '简报' });
  service.push({ channel: 'agent', title: '构建完成', summary: '成功' });
  service.push({ channel: 'system', title: '推送测试', summary: '已启用' });

  const [s1, infoList] = service.list({ channel: 'info', limit: 20 });
  assert.equal(s1, 200);
  assert.deepEqual(infoList.cards.map((c) => c.channel).sort(), ['daily', 'stock']);

  const [s2, aiList] = service.list({ channel: 'ai', limit: 20 });
  assert.equal(s2, 200);
  assert.deepEqual(aiList.cards.map((c) => c.channel), ['agent']);

  const [s3, readInfo] = service.markAllRead('info');
  assert.equal(s3, 200);
  assert.equal(readInfo.updated, 2);
  assert.equal(readInfo.unread_counts.stock, 0);
  assert.equal(readInfo.unread_counts.daily, 0);
  assert.equal(readInfo.unread_counts.agent, 1);
  assert.equal(readInfo.unread_counts.system, 1);

  const [s4, readAi] = service.markAllRead('ai');
  assert.equal(s4, 200);
  assert.equal(readAi.updated, 1);
  assert.equal(readAi.unread_counts.agent, 0);
  assert.equal(readAi.unread_counts.system, 1);
});

test('auto list bodies fit a shared wire budget and skip live cards and history', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-feed-auto-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  let now = Date.now();
  const feed = new FeedService(join(dir, 'feed.json'), { now: () => ++now });
  for (const [title, markdown, priority] of [
    ['small', '完整正文', 'normal'],
    ['second', '乙'.repeat(12000), 'normal'],
    ['first', '甲'.repeat(12000), 'normal'],
    ['live', 'live', 'live_view'],
  ]) {
    assert.equal(feed.push({ title, markdown, channel: 'stock', card_type: 'signal', priority })[0], 200);
  }
  const list = query => feed.list(query)[1].cards;
  const plain = list({});
  const auto = list({ include_markdown: 'auto' });
  assert.ok(plain.every(card => card.markdown === undefined));
  assert.deepEqual(auto.map(card => card.markdown?.length), [undefined, 12000, undefined, 4]);
  assert.deepEqual(auto.map(({ markdown, ...card }) => card), plain);
  assert.ok(list({ include_markdown: 'auto', cursor: '1' }).every(card => card.markdown === undefined));
  assert.ok(list({ include_markdown: '1' }).every(card => card.markdown));
});

test('list preview follows a deduplicated edit after repeated reads', t => {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-preview-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const feed = new FeedService(join(dir, 'feed.json'));
  const input = { title: '日报', dedup_key: 'preview', cooldown_sec: 600 };
  feed.push({ ...input, markdown: '旧内容' });
  const preview = () => feed.list({ include_markdown: 'auto' })[1].cards[0].markdown_preview;
  assert.equal(preview(), '旧内容');
  assert.equal(preview(), '旧内容');
  assert.equal(feed.push({ ...input, markdown: '新内容' })[1].deduplicated, true);
  assert.equal(preview(), '新内容');
});
