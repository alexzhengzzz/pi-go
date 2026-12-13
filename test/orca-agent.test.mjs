// End-to-end Orca support through the Orca CLI control plane: catalog,
// workspace mapping (repo + native folder worktrees), daemon, broker and
// worker protocol. Runs fully offline with fake-orca.mjs.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { chmod, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { findOrcaSession } from '../host/agents/orca/catalog.mjs';
import { localRequest } from '../host/bridge/local-ipc.mjs';

const project = new URL('../', import.meta.url).pathname;
const fakeOrca = new URL('./fake-orca.mjs', import.meta.url).pathname;

async function reservePort() {
  const server = createServer().listen(0, '127.0.0.1');
  await once(server, 'listening');
  const { port } = server.address();
  await new Promise((resolve) => server.close(resolve));
  return port;
}

test('Orca agents surface end-to-end through daemon and broker', { timeout: 90000 }, async (context) => {
  await chmod(fakeOrca, 0o755);
  const root = await realpath(await mkdtemp('/private/tmp/pigo-orca-'));
  const agentDir = join(root, 'pi-agent');
  const orcaHome = join(root, 'orca-fake-home');
  const ipc = join(root, 'ipc');
  const workspace = join(root, 'workspace');
  const folderWorkspace = join(root, 'folder-workspace');
  await Promise.all([agentDir, orcaHome, ipc, workspace, folderWorkspace]
    .map((path) => mkdir(path, { recursive: true, mode: 0o700 })));

  const chatId = '4b0e2f9a-3c1d-4e5f-8a9b-0c1d2e3f4a5b';
  const folderId = 'c1d2e3f4-4a5b-6c7d-8e9f-0a1b2c3d4e5f';
  const terminalId = 'd5e6f7a8-4a5b-6c7d-8e9f-0a1b2c3d4e5f';
  const skippedId = 'e7f8a9b0-4a5b-6c7d-8e9f-0a1b2c3d4e5f';
  await writeFile(join(orcaHome, 'state.json'), JSON.stringify({
    worktrees: [
      { id: `repo-77::${workspace}`, path: workspace, displayName: 'workspace' },
      { id: 'folder:11111111-2222-3333-4444-555555555555', path: folderWorkspace, displayName: 'folder-ws' },
    ],
    agents: [
      {
        orcaSessionId: chatId, kind: 'chat', agent: 'pi', state: 'done', hostId: 'local',
        worktreeId: `repo-77::${workspace}`, workspace: 'workspace', title: '已有 Orca 会话',
        lastAssistantMessage: '第一轮 orca 回答', updatedAt: Date.now() - 1000,
      },
      {
        orcaSessionId: folderId, kind: 'chat', agent: 'antigravity', state: 'working', hostId: 'local',
        worktreeId: 'folder:11111111-2222-3333-4444-555555555555', workspace: 'folder-ws', title: '文件夹工作区会话',
        updatedAt: Date.now(),
      },
      {
        orcaSessionId: terminalId, kind: 'terminal', agent: 'codex', state: 'done', hostId: 'local',
        worktreeId: `repo-77::${workspace}`, workspace: 'workspace', title: '终端型 Orca 会话',
        updatedAt: Date.now() - 2000,
      },
      {
        // Unresolvable worktree: the row must be dropped from the catalog.
        orcaSessionId: skippedId, kind: 'chat', agent: 'pi', state: 'done', hostId: 'local',
        worktreeId: 'folder:00000000-0000-0000-0000-000000000000', workspace: 'ghost', title: '幽灵工作区',
        updatedAt: Date.now(),
      },
    ],
    entries: {
      [chatId]: [
        { kind: 'message', role: 'user', text: '第一轮 orca 提问' },
        { kind: 'tool', name: 'bash', state: 'completed' },
        { kind: 'tool', name: 'bash', state: 'completed' },
        { kind: 'message', role: 'assistant', text: '第一轮 orca 回答' },
      ],
      [terminalId]: [
        { kind: 'message', role: 'user', text: '终端会话提问' },
        { kind: 'message', role: 'assistant', text: '终端会话回答' },
      ],
    },
    turns: {},
  }));

  const env = {
    ...process.env,
    HOME: root,
    PI_CODING_AGENT_DIR: agentDir,
    PIGO_IPC_DIR: ipc,
    PIGO_ORCA_BIN: fakeOrca,
    PIGO_ORCA_FAKE_HOME: orcaHome,
    PIGO_AGY_BIN: join(root, 'missing-agy'),
    PIGO_CODEX_BIN: join(root, 'missing-codex'),
    PIGO_DSH_BIN: join(root, 'missing-dsh'),
  };
  const children = [];
  context.after(async () => {
    for (const child of children) if (child.exitCode === null) child.kill('SIGTERM');
    await new Promise((resolve) => setTimeout(resolve, 300));
    await rm(root, { recursive: true, force: true });
  });

  // Catalog unit checks against the fake control plane (in this process).
  process.env.PIGO_ORCA_BIN = fakeOrca;
  process.env.PIGO_ORCA_FAKE_HOME = orcaHome;
  const found = await findOrcaSession(workspace, chatId);
  assert.equal(found?.agent, 'orca');
  assert.equal(found?.kind, 'chat');
  assert.equal(found?.orcaAgent, 'pi');
  assert.equal(found?.name, '已有 Orca 会话');
  const folderFound = await findOrcaSession(folderWorkspace, folderId);
  assert.equal(folderFound?.name, '文件夹工作区会话');
  assert.equal(folderFound?.active, true);
  assert.equal(await findOrcaSession(workspace, skippedId), undefined);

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
  // Orca is a window onto agents Orca already runs, not a creatable agent.
  assert.equal(health.data.agents.some((agent) => agent.id === 'orca'), false);
  assert.equal((await localRequest(hostSocket, 'POST', '/authorize', { cwd: workspace })).status, 200);
  assert.equal((await localRequest(hostSocket, 'POST', '/authorize', { cwd: folderWorkspace })).status, 200);

  const catalog = await localRequest(hostSocket, 'POST', '/catalog', { cwd: workspace, scoped: true });
  const catalogRow = catalog.data?.sessions?.find((session) => session.id === chatId);
  assert.equal(catalogRow?.agent, 'orca');
  assert.equal(catalogRow?.name, '已有 Orca 会话');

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
  const chatRow = listed.data.sessions.find((session) => session.id === chatId);
  assert.equal(chatRow?.agent, 'orca');
  assert.equal(chatRow?.name, '已有 Orca 会话');
  assert.equal(chatRow?.cwd, workspace);
  assert.equal(chatRow?.active, false);
  const folderRow = listed.data.sessions.find((session) => session.id === folderId);
  assert.equal(folderRow?.cwd, folderWorkspace);
  assert.equal(folderRow?.active, true);
  assert.equal(listed.data.sessions.some((session) => session.id === skippedId), false);

  const opened = await post('/open', { id: chatId, agent: 'orca', history: true });
  assert.equal(opened.status, 200, JSON.stringify(opened));
  assert.equal(opened.data.session.agent, 'orca');
  assert.equal(opened.data.session.kind, 'chat');
  assert.equal(opened.data.session.orcaAgent, 'pi');
  assert.equal(opened.data.session.capabilities.images, false);
  assert.equal(opened.data.session.permission, 'bypass');
  assert.deepEqual(opened.data.messages.map((message) => message.text), ['第一轮 orca 提问', '第一轮 orca 回答']);
  assert.equal(opened.data.messages[1].tools?.map((tool) => tool.name).join(','), 'bash,bash');

  const sent = await post('/prompt', { id: chatId, requestId: 'req-orca-1', text: '你好 Orca', mode: 'send' });
  assert.equal(sent.status, 202, JSON.stringify(sent));
  let chat;
  for (let i = 0; i < 80; i += 1) {
    chat = (await get('/chat')).data;
    if (chat.session?.idle && chat.messages?.length >= 4) break;
    await new Promise((resolve) => setTimeout(resolve, 80));
  }
  assert.equal(chat.session?.idle, true);
  assert.equal(chat.messages.at(-1)?.text, 'orca 回复: 你好 Orca');

  // Terminal-kind Orca sessions are read-only from the phone.
  const terminalOpened = await post('/open', { id: terminalId, agent: 'orca', history: true });
  assert.equal(terminalOpened.status, 200, JSON.stringify(terminalOpened));
  assert.equal(terminalOpened.data.session.kind, 'terminal');
  const terminalSent = await post('/prompt', { id: terminalId, requestId: 'req-orca-2', text: '你好终端', mode: 'send' });
  assert.equal(terminalSent.status, 409);
  assert.equal(terminalSent.data.error, 'session_readonly');

  // The phone cannot delete an Orca session (no local artifact).
  const deleted = await post('/delete-session', { cwd: workspace, id: chatId, agent: 'orca' });
  assert.equal(deleted.status, 404);
});
