import assert from 'node:assert/strict';
import { constants, generateKeyPairSync, verify } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { pushMessage, RunPush } from '../host/bridge/run-push.mjs';

test('Push Kit signs requests and deduplicates a retried event across paired transports', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'pigo-push-test-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  process.env.PIGO_STATE_DIR = directory;
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const account = { project: '12345', keyId: 'key-id', issuer: 'service-account', privateKey, test: true };
  const requests = [];
  const fetch = async (url, options) => {
    const [, jwt] = options.headers.Authorization.split(' ');
    const [header, claims, signature] = jwt.split('.');
    assert.equal(verify('sha256', Buffer.from(`${header}.${claims}`), {
      key: publicKey, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32
    }, Buffer.from(signature, 'base64url')), true);
    assert.equal(JSON.parse(Buffer.from(header, 'base64url')).alg, 'PS256');
    assert.equal(JSON.parse(Buffer.from(claims, 'base64url')).iss, account.issuer);
    requests.push({ url, body: JSON.parse(options.body) });
    if (requests.length === 1) throw new Error('network down');
    return { ok: true, json: async () => ({ code: '80000000' }) };
  };
  const bridgeA = new RunPush(join(directory, 'pair-a.json'), { account, fetch });
  const bridgeB = new RunPush(join(directory, 'pair-b.json'), { account, fetch });
  const register = { enabled: true, token: 't'.repeat(112), device: 'a'.repeat(64) };
  assert.equal(bridgeA.register('bearer-a', register)[0], 200);
  assert.equal(bridgeB.register('bearer-b', { ...register, device: 'b'.repeat(64) })[0], 200);
  const event = { id: 'e'.repeat(32), sessionId: 'opaque-session', status: 'waiting',
    title: 'Confidential title', cwd: '/private/repo', pendingId: 'question-id', finishedAt: Date.now() };
  await bridgeA.deliver([event], 'revoked', () => false);
  assert.equal(requests.length, 0);
  await bridgeA.deliver([event], 'bearer-a', () => true);
  await Promise.all([bridgeA.deliver([event], 'bearer-a', () => true),
    bridgeB.deliver([event], 'bearer-b', () => true)]);
  await bridgeB.deliver([event], 'bearer-b', () => true);
  assert.equal(requests.length, 2);
  const { body } = requests[1];
  assert.equal(requests[1].url, 'https://push-api.cloud.huawei.com/v3/12345/messages:send');
  assert.equal(body.pushOptions.testMessage, true);
  assert.equal(body.payload.notification.foregroundShow, true);
  assert.equal(body.payload.notification.clickAction.data.pigoPushPending, 'question-id');
  assert.doesNotMatch(JSON.stringify(body), /Confidential|\/private\/repo/);
  assert.equal(body.pushOptions.ttl, 120);
  const originalSince = bridgeA.subscription('bearer-a').since;
  assert.equal(bridgeA.register('bearer-a', { ...register, mutedSources: ['watcher'] })[0], 200);
  assert.equal(bridgeA.subscription('bearer-a').since, originalSince);
  const alerts = [
    { id: 'muted', status: 'alert', source: 'watcher', title: 'Muted', finishedAt: Date.now() },
    { id: 'allowed', status: 'alert', source: 'local', title: 'Allowed', finishedAt: Date.now() }
  ];
  await bridgeA.deliver(alerts, 'bearer-a', () => true);
  assert.deepEqual(requests.slice(2).map(({ body }) => body.payload.notification.title), ['Allowed']);
  assert.equal(bridgeA.register('bearer-a', { ...register, mutedSources: [] })[0], 200);
  assert.deepEqual(bridgeA.subscription('bearer-a').mutedSources, []);
  assert.equal(bridgeA.register('bearer-a', { enabled: false })[0], 200);
  assert.equal(bridgeA.subscription('bearer-a'), undefined);

  const failing = new RunPush(join(directory, 'pair-err.json'), {
    account,
    fetch: async () => ({ ok: true, status: 200, json: async () => ({ code: '80200001', msg: 'Authentication Error' }) })
  });
  assert.equal(failing.register('bearer-e', register)[0], 200);
  await failing.deliver([{ ...event, id: 'f'.repeat(32), finishedAt: Date.now() }], 'bearer-e', () => true);
  assert.equal(failing.lastError, '80200001: Authentication Error');
});

test('Feishu relay uses the selected Hermes profile and retries without duplicating delivery', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'pigo-feishu-test-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  process.env.PIGO_STATE_DIR = directory;
  const relay = { sshTarget: 'home-local', profile: 'assistant', target: 'feishu:oc_dm', since: Date.now() - 1000 };
  const messages = [];
  let attempts = 0;
  const bridge = new RunPush(join(directory, 'pair.json'), {
    relay,
    feishuSend: async (config, text) => {
      attempts++;
      assert.deepEqual(config, relay);
      if (attempts === 1) throw new Error('ssh unavailable');
      messages.push(text);
    }
  });
  const event = { id: 'event-1', status: 'alert', title: '任务完成', body: '报告已生成',
    cwd: '/private/repo', finishedAt: Date.now() };
  await bridge.deliverFeishu([event], '', () => true);
  assert.equal(bridge.feishuLastError, 'relay_error');
  await bridge.deliverFeishu([event], '', () => true);
  await bridge.deliverFeishu([event], '', () => true);
  assert.equal(attempts, 2);
  assert.deepEqual(messages, ['任务完成\n报告已生成']);
  assert.equal(bridge.feishuLastError, '');

  const scheduled = { id: 'scheduled-1', status: 'completed', scheduled: true,
    name: 'AIHOT 每日早报', summary: '# 今日早报\n\n第一条摘要', finishedAt: Date.now() };
  await bridge.deliverFeishu([scheduled], '', () => true);
  assert.equal(messages[1], 'AIHOT 每日早报\n# 今日早报\n\n第一条摘要');
  const harmony = pushMessage(scheduled, { device: 'a'.repeat(64) }, false).payload.notification;
  assert.equal(harmony.title, 'Pi Go');
  assert.equal(harmony.body, '任务已完成');
});

test('Feishu can relay only stock signals and reviews with their full text', async (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'pigo-stock-relay-test-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  process.env.PIGO_STATE_DIR = directory;
  const messages = [];
  const bridge = new RunPush(join(directory, 'pair.json'), {
    relay: { sshTarget: 'local', profile: 'assistant', target: 'feishu:oc_dm',
      since: 0, sources: ['stock-alert', 'stock-alert-review', 'tdx-scan'] },
    feishuSend: async (_, text) => messages.push(text)
  });
  const body = '今日信号\n\n' + '复盘内容'.repeat(40);
  const row = { id: 'review', status: 'alert', source: 'stock-alert-review',
    title: '买卖点日复盘', body, finishedAt: Date.now() };
  await bridge.deliverFeishu([
    { ...row, id: 'unrelated', source: 'decisions-tasks' },
    { ...row, id: 'schedule', status: 'completed', scheduled: true },
    { ...row, id: 'signal', source: 'stock-alert', title: '15 分钟 KDJ', body: '信号详情' },
    { ...row, id: 'opening', source: 'tdx-scan', title: '开盘八法', body: '10:30 确认' },
    row
  ], '', () => true);
  assert.deepEqual(messages, ['15 分钟 KDJ\n信号详情', '开盘八法\n10:30 确认', `买卖点日复盘\n${body}`]);
});
