#!/usr/bin/env node
// Offline fake `dsh --profile acp` binary used by the DSH integration test.
import { createInterface } from 'node:readline';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { zstdCompressSync } from 'node:zlib';

if (process.argv.includes('--version')) {
  process.stdout.write('0.2.2-fake\n');
  process.exit(0);
}

const home = resolve(process.env.DSH_HOME || join(homedir(), '.dsh'));
const sessions = new Map();
const pendingServerReqs = new Map();
let serverSeq = 9000;

function write(message) {
  process.stdout.write(`${JSON.stringify({ jsonrpc: '2.0', ...message })}\n`);
}

function notify(sessionId, update) {
  write({ method: 'session/update', params: { sessionId, update } });
}

function serverRequest(method, params) {
  const id = ++serverSeq;
  return new Promise((resolvePromise) => {
    pendingServerReqs.set(id, resolvePromise);
    write({ id, method, params });
  });
}

function workspaceSlug(cwd) {
  return `--${cwd.replace(/^[/\\]/, '').replace(/[/\\:]/g, '-')}--`;
}

function logPath(session) {
  return join(home, 'sessions', workspaceSlug(session.cwd), session.id, 'session.v4.jsonl.zstd');
}

function projectionPath(id) {
  return join(home, 'storages', 'session_projcache', 'sessions', `${id}.json`);
}

function persist(session) {
  const log = logPath(session);
  mkdirSync(join(log, '..'), { recursive: true, mode: 0o700 });
  mkdirSync(join(projectionPath(session.id), '..'), { recursive: true, mode: 0o700 });
  writeFileSync(log, zstdCompressSync(`${JSON.stringify({
    type: 'session', version: 4, id: session.id, createdAt: session.createdAt,
    cwd: session.cwd, isSeeded: false, delegationDepth: 0, agentPreset: 'standard',
  })}\n`));
  const turns = session.turns.map((turn, index) => ({
    turn: index + 1, seq: index * 10 + 5, prompt: turn.prompt, response: turn.response,
  }));
  writeFileSync(projectionPath(session.id), JSON.stringify({
    version: 7,
    record: {
      identity: { formatVersion: 4, createdAt: session.createdAt, cwd: session.cwd },
      rows: {
        title: { ver: 1, seq: turns.length + 1, val: session.title || turns[0]?.prompt || '' },
        turnOutline: { ver: 2, seq: turns.length + 1, val: { turns, draft: '' } },
      },
    },
  }));
}

function load(id) {
  if (sessions.has(id)) return sessions.get(id);
  const projectionFile = projectionPath(id);
  if (!existsSync(projectionFile)) return undefined;
  const projection = JSON.parse(readFileSync(projectionFile, 'utf8')).record;
  const session = {
    id,
    cwd: projection.identity.cwd,
    createdAt: projection.identity.createdAt,
    title: projection.rows.title?.val || '',
    model: 'deepseek-v4-flash',
    thinking: 'high',
    turns: (projection.rows.turnOutline?.val?.turns || []).map((turn) => ({ prompt: turn.prompt, response: turn.response })),
  };
  sessions.set(id, session);
  return session;
}

function config(session) {
  const value = (model) => JSON.stringify(['deepseek-official', model]);
  return [
    {
      id: 'model', name: 'Model', category: 'model', type: 'select', currentValue: value(session.model),
      options: [{
        group: 'deepseek-official', name: 'DeepSeek', options: [
          { value: value('deepseek-v4-flash'), name: 'DeepSeek V4 Flash' },
          { value: value('deepseek-v4-pro'), name: 'DeepSeek V4 Pro' },
        ],
      }],
    },
    {
      id: 'reasoning_effort', name: 'Reasoning effort', category: 'thought_level', type: 'select', currentValue: session.thinking,
      options: [
        { value: 'off', name: 'Off' }, { value: 'low', name: 'Low' },
        { value: 'high', name: 'High' }, { value: 'max', name: 'Max' },
      ],
    },
  ];
}

async function prompt(session, params) {
  const text = (params.prompt || []).filter((part) => part.type === 'text').map((part) => part.text).join('\n');
  let response = `DSH 回复: ${text}`;
  if (text.includes('[approval]')) {
    const permission = await serverRequest('session/request_permission', {
      sessionId: session.id,
      toolCall: { title: '执行清理命令', rawInput: { command: 'rm -rf dist' } },
      options: [
        { optionId: 'allow_once', name: '允许一次', kind: 'allow_once' },
        { optionId: 'reject_once', name: '拒绝', kind: 'reject_once' },
      ],
    });
    if (permission?.outcome?.optionId !== 'allow_once') response = '操作已被用户拒绝。';
  }
  notify(session.id, { sessionUpdate: 'agent_thought_chunk', content: { type: 'text', text: 'DSH 正在检查工作区' } });
  notify(session.id, {
    sessionUpdate: 'tool_call', toolCallId: 'dsh-tool-1', kind: 'bash', title: 'git status --short',
    status: 'in_progress', rawInput: { ToolName: 'bash', command: 'git status --short' },
  });
  notify(session.id, {
    sessionUpdate: 'tool_call_update', toolCallId: 'dsh-tool-1', status: 'completed',
    content: [{ type: 'text', text: 'package.json' }],
  });
  notify(session.id, { sessionUpdate: 'agent_message_chunk', content: { type: 'text', text: response } });
  session.turns.push({ prompt: text, response });
  if (!session.title) session.title = text;
  persist(session);
  return { stopReason: 'end_turn' };
}

createInterface({ input: process.stdin, crlfDelay: Infinity }).on('line', async (line) => {
  let message;
  try { message = JSON.parse(line); } catch { return; }
  if (message.id !== undefined && !message.method) {
    const resolveRequest = pendingServerReqs.get(message.id);
    if (resolveRequest) {
      pendingServerReqs.delete(message.id);
      resolveRequest(message.result);
    }
    return;
  }
  if (!message.method) return;
  if (message.id === undefined) return;
  try {
    let result = {};
    const params = message.params || {};
    if (message.method === 'initialize') {
      result = {
        protocolVersion: 1,
        agentInfo: { name: 'deepseek-harness-acp', version: '0.2.2-fake' },
        agentCapabilities: {
          mcpCapabilities: { http: true },
          promptCapabilities: { image: false, audio: false, embeddedContext: false },
          sessionCapabilities: { close: {}, list: {}, resume: {} },
        },
        authMethods: [],
      };
    } else if (message.method === 'session/new') {
      const session = {
        id: randomUUID(), cwd: params.cwd, createdAt: Date.now(), title: '',
        model: 'deepseek-v4-flash', thinking: 'high', turns: [],
      };
      sessions.set(session.id, session);
      persist(session);
      result = { sessionId: session.id, configOptions: config(session) };
    } else if (message.method === 'session/resume') {
      const session = load(params.sessionId);
      if (!session || session.cwd !== params.cwd) throw new Error('session is not resumable');
      result = { configOptions: config(session) };
    } else if (message.method === 'session/list') {
      const root = join(home, 'storages', 'session_projcache', 'sessions');
      const ids = existsSync(root) ? readdirSync(root).filter((name) => name.endsWith('.json')).map((name) => name.slice(0, -5)) : [];
      result = { sessions: ids.map(load).filter(Boolean).filter((session) => !params.cwd || session.cwd === params.cwd)
        .map((session) => ({ sessionId: session.id, cwd: session.cwd })) };
    } else if (message.method === 'session/set_config_option') {
      const session = load(params.sessionId);
      if (params.configId === 'model') session.model = JSON.parse(params.value)[1];
      else if (params.configId === 'reasoning_effort') session.thinking = params.value;
      else throw new Error('unknown config option');
      persist(session);
      result = { configOptions: config(session) };
    } else if (message.method === 'session/prompt') {
      result = await prompt(load(params.sessionId), params);
    } else if (message.method === 'session/close') {
      result = {};
    } else {
      write({ id: message.id, error: { code: -32601, message: 'method not found' } });
      return;
    }
    write({ id: message.id, result });
  } catch (error) {
    write({ id: message.id, error: { code: -32602, message: String(error?.message || error) } });
  }
});

