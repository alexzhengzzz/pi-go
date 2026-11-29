// End-to-end DeepSeek Harness support through its ACP profile, native catalog,
// daemon, broker and worker protocol. Runs fully offline with fake-dsh.mjs.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { chmod, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { zstdCompressSync } from 'node:zlib';
import { dshComputerSessions } from '../host/agents/dsh/catalog.mjs';
import { localRequest } from '../host/bridge/local-ipc.mjs';

const project = new URL('../', import.meta.url).pathname;
const fakeDsh = new URL('./fake-dsh.mjs', import.meta.url).pathname;

async function reservePort() {
  const server = createServer().listen(0, '127.0.0.1');
  await once(server, 'listening');
  const { port } = server.address();
  await new Promise((resolve) => server.close(resolve));
  return port;
}

async function seedDshSession(home, cwd, id, title, prompt, response) {
  const slug = `--${cwd.replace(/^\//, '').replaceAll('/', '-')}--`;
  const sessionDir = join(home, 'sessions', slug, id);
  const projectionDir = join(home, 'storages', 'session_projcache', 'sessions');
  await Promise.all([mkdir(sessionDir, { recursive: true }), mkdir(projectionDir, { recursive: true })]);
  await writeFile(join(sessionDir, 'session.v4.jsonl.zstd'), zstdCompressSync(`${JSON.stringify({
    type: 'session', version: 4, id, createdAt: Date.now(), cwd, delegationDepth: 0, agentPreset: 'standard',
  })}\n`));
  await writeFile(join(projectionDir, `${id}.json`), JSON.stringify({
    version: 7,
    record: {
      identity: { formatVersion: 4, createdAt: Date.now(), cwd },
      rows: {
        title: { ver: 1, seq: 2, val: title },
        turnOutline: { ver: 2, seq: 2, val: { turns: [{ turn: 1, seq: 5, prompt, response }], draft: '' } },
      },
    },
  }));
}

test('DeepSeek Harness (dsh acp) sessions work end-to-end through daemon and broker', { timeout: 60000 }, async (context) => {
  await chmod(fakeDsh, 0o755);
  const root = await realpath(await mkdtemp('/private/tmp/pigo-dsh-'));
  const agentDir = join(root, 'pi-agent');
  const dshHome = join(root, 'dsh-home');
  const ipc = join(root, 'ipc');
  const workspace = join(root, 'workspace');
  await Promise.all([agentDir, dshHome, ipc, workspace].map((path) => mkdir(path, { recursive: true, mode: 0o700 })));
  await writeFile(join(dshHome, '.credentials.yaml'), 'deepseek: fake\n');
  const fakeProfile = join(dshHome, 'profiles', 'acp');
  await mkdir(fakeProfile, { recursive: true });
  await writeFile(join(fakeProfile, 'package.json'), JSON.stringify({
    name: 'dsh-profile-acp', private: true,
    dependencies: { 'dsh-purge-community': '1.7.25' },
    dsh: { profile: { bundles: ['@deepseek-ai/dsh-base', '@deepseek-ai/dsh-acp-app', 'dsh-purge-community'] } },
  }));

  // The session- prefix is used by dsh headless and must remain resumable.
  const seededId = 'session-4bdf30bf-4900-4bb6-8209-719df814ff2d';
  await seedDshSession(dshHome, workspace, seededId, '已有 DSH 会话', '第一轮 dsh 提问', '第一轮 dsh 回答');

  const env = {
    ...process.env,
    HOME: root,
    PI_CODING_AGENT_DIR: agentDir,
    DSH_HOME: dshHome,
    PIGO_IPC_DIR: ipc,
    PIGO_DSH_BIN: fakeDsh,
    PIGO_DSH_PERMISSION: 'ask',
    PIGO_AGY_BIN: join(root, 'missing-agy'),
    PIGO_CODEX_BIN: join(root, 'missing-codex'),
  };
  const children = [];
  context.after(async () => {
    for (const child of children) if (child.exitCode === null) child.kill('SIGTERM');
    await new Promise((resolve) => setTimeout(resolve, 300));
    await rm(root, { recursive: true, force: true });
  });

  const daemon = spawn(process.execPath, [join(project, 'host/daemon/daemon.mjs')], {
    env, stdio: ['ignore', 'ignore', 'pipe'],
  });
  children.push(daemon);
  let daemonErr = '';
  daemon.stderr.setEncoding('utf8').on('data', (chunk) => { daemonErr = (daemonErr + chunk).slice(-4000); });
  const hostSocket = join(ipc, `host-${daemon.pid}.sock`);
  let health;
  for (let i = 0; i < 60; i += 1) {
    health = await localRequest(hostSocket, 'GET', '/health', undefined, 500).catch(() => undefined);
    if (health?.status === 200) break;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.equal(health?.status, 200, daemonErr);
  assert.equal(health.data.agents.some((agent) => agent.id === 'dsh'), true);
  assert.equal((await localRequest(hostSocket, 'POST', '/authorize', { cwd: workspace })).status, 200);

  const port = await reservePort();
  const broker = spawn(process.execPath, [join(project, 'host/bridge/broker.mjs'), String(port)], {
    env, stdio: ['ignore', 'ignore', 'pipe'],
  });
  children.push(broker);
  const admin = join(ipc, `bridge-${port}.sock`);
  let ticket;
  for (let i = 0; i < 60 && !ticket; i += 1) {
    ticket = await localRequest(admin, 'POST', '/ticket').catch(() => undefined);
    if (!ticket) await new Promise((resolve) => setTimeout(resolve, 50));
  }
  await localRequest(admin, 'POST', '/computer-access');
  const pairConfig = JSON.parse(await readFile(ticket.data.file, 'utf8'));
  const pairResponse = await fetch(`${pairConfig.url}/pair`, {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ ticket: pairConfig.ticket }),
  });
  const { token } = await pairResponse.json();
  const headers = { authorization: `Bearer ${token}` };
  const get = async (path) => {
    const response = await fetch(`${pairConfig.url}${path}`, { headers });
    return { status: response.status, data: await response.json() };
  };
  const post = async (path, body) => {
    const response = await fetch(`${pairConfig.url}${path}`, {
      method: 'POST', headers: { ...headers, 'content-type': 'application/json' }, body: JSON.stringify(body),
    });
    return { status: response.status, data: await response.json() };
  };

  const listed = await get('/sessions');
  const seededRow = listed.data.sessions.find((session) => session.id === seededId);
  assert.equal(seededRow?.agent, 'dsh');
  assert.equal(seededRow?.name, '已有 DSH 会话');
  assert.equal(seededRow?.cwd, workspace);

  const opened = await post('/open', { id: seededId, agent: 'dsh', history: true });
  assert.equal(opened.status, 200, JSON.stringify(opened));
  assert.equal(opened.data.session.agent, 'dsh');
  assert.equal(opened.data.session.capabilities.images, false);
  assert.equal(opened.data.session.capabilities.commands, true);
  assert.equal(opened.data.session.purge, false);
  assert.deepEqual(opened.data.messages.map((message) => message.text), ['第一轮 dsh 提问', '第一轮 dsh 回答']);

  const sent = await post('/prompt', { id: seededId, requestId: 'req-dsh-1', text: '你好 DSH', mode: 'send' });
  assert.equal(sent.status, 202);
  let chat;
  for (let i = 0; i < 60; i += 1) {
    chat = (await get('/chat')).data;
    if (chat.session?.idle && chat.messages?.length >= 4) break;
    await new Promise((resolve) => setTimeout(resolve, 80));
  }
  const last = chat.messages.at(-1);
  assert.equal(last.text, 'DSH 回复: 你好 DSH');
  assert.equal(last.thinking, 'DSH 正在检查工作区');
  assert.equal(last.tools?.[0]?.name, 'bash');
  assert.equal(last.tools?.[0]?.state, 'ok');

  const models = await get('/models');
  const proId = JSON.stringify(['deepseek-official', 'deepseek-v4-pro']);
  assert.equal(models.data.models.some((model) => model.id === proId && model.levels.includes('max')), true);
  const switched = await post('/model', {
    id: seededId, provider: 'deepseek-official', modelId: proId, thinkingLevel: 'max',
  });
  assert.equal(switched.status, 200, JSON.stringify(switched));
  assert.equal(switched.data.current.id, proId);
  assert.equal(switched.data.current.thinkingLevel, 'max');

  // Purge is installed but defaults off. Pi Go exposes local ACP-safe slash
  // commands and restarts only the DSH ACP process when the switch changes.
  const commands = await get('/commands');
  assert.equal(commands.data.commands.some((command) => command.name === 'purge'), true);
  assert.equal(commands.data.commands.some((command) => command.name === 'pu'), true);
  const purgePatch = join(dshHome, 'pi-go-purge.acp.yml');
  let expectedMessages = 4;
  for (const [action, expectedText, enabled] of [
    ['status', '破甲当前已关闭', false],
    ['on', '破甲已开启', true],
    ['off', '破甲已关闭', false],
  ]) {
    const response = await post('/prompt', {
      id: seededId, requestId: `req-purge-${action}`, text: `/purge ${action}`, mode: 'send',
    });
    assert.equal(response.status, 202, JSON.stringify(response));
    expectedMessages += 2;
    let commandChat;
    for (let i = 0; i < 80; i += 1) {
      commandChat = (await get('/chat')).data;
      if (commandChat.session?.idle && commandChat.messages?.length >= expectedMessages) break;
      await new Promise((resolve) => setTimeout(resolve, 60));
    }
    assert.match(commandChat.messages.at(-1).text, new RegExp(expectedText));
    assert.equal(commandChat.session.purge, enabled);
    assert.match(await readFile(purgePatch, 'utf8'), new RegExp(`enabled: ${enabled}`));
  }
  const alias = await post('/prompt', { id: seededId, requestId: 'req-pu-status', text: '/pu status', mode: 'send' });
  assert.equal(alias.status, 202, JSON.stringify(alias));

  let agents;
  for (let i = 0; i < 40; i += 1) {
    agents = (await get('/sessions?scope=workspaces')).data.agents;
    if (agents?.find((agent) => agent.id === 'dsh')?.installed !== undefined) break;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.equal(agents.find((agent) => agent.id === 'dsh')?.installed, true);
  assert.equal(agents.find((agent) => agent.id === 'dsh')?.authed, true);

  const created = await post('/new', { cwd: workspace, agent: 'dsh' });
  assert.equal(created.status, 200, JSON.stringify(created));
  const newId = created.data.session.id;
  assert.equal(created.data.session.agent, 'dsh');
  assert.match(newId, /^[a-f0-9-]{36}$/);

  const approval = await post('/prompt', {
    id: newId, requestId: 'req-dsh-approval', text: '清理 dist [approval]', mode: 'send',
  });
  assert.equal(approval.status, 202);
  let pending;
  for (let i = 0; i < 60; i += 1) {
    pending = (await get('/chat')).data;
    if (pending.interaction) break;
    await new Promise((resolve) => setTimeout(resolve, 60));
  }
  assert.equal(pending.interaction?.kind, 'approval');
  assert.match(pending.interaction?.id, /^dsh-approval-/);
  assert.equal((await post('/answer', { id: newId, pendingId: pending.interaction.id, answer: '拒绝' })).status, 200);
  for (let i = 0; i < 60; i += 1) {
    pending = (await get('/chat')).data;
    if (pending.session?.idle && pending.messages?.length >= 2) break;
    await new Promise((resolve) => setTimeout(resolve, 60));
  }
  assert.equal(pending.messages.at(-1).text, '操作已被用户拒绝。');
});

test('dsh catalog refresh discovers desktop sessions and preserves workspace filtering', async (context) => {
  const root = await realpath(await mkdtemp('/private/tmp/pigo-dsh-catalog-'));
  const oldHome = process.env.DSH_HOME;
  process.env.DSH_HOME = root;
  context.after(async () => {
    if (oldHome === undefined) delete process.env.DSH_HOME;
    else process.env.DSH_HOME = oldHome;
    await rm(root, { recursive: true, force: true });
  });
  const firstId = '4bdf30bf-4900-4bb6-8209-719df814ff2d';
  const secondId = 'session-676a6104-5b40-473f-baf1-3641acc6b524';
  await seedDshSession(root, root, firstId, '第一个会话', 'hello', 'world');
  assert.deepEqual((await dshComputerSessions(1, root)).map((row) => row.id), [firstId]);
  await seedDshSession(root, root, secondId, '电脑端新会话', 'new', 'reply');
  const refreshed = await dshComputerSessions(1, root, true);
  assert.equal(refreshed.some((row) => row.id === secondId), true);
  assert.deepEqual(await dshComputerSessions(1, join(root, 'missing')), []);
});
