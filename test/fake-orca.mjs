#!/usr/bin/env node
// Offline fake `orca` CLI used by the Orca integration test.
//
// State (worktrees, agents, conversation entries, pending turns) lives in
// PIGO_ORCA_FAKE_HOME/state.json so the daemon, the broker and worker
// processes all observe the same Orca "app" across separate CLI invocations.
//
// Supported commands:
//   --version
//   agent list --json
//   agent show <id> --json
//   agent read <id> [--limit n] --json
//   agent send <id> <text> --json
//   agent wait <request-id> [--timeout n] --json
//   worktree list [--limit n] --json
//   worktree show --worktree <id> --json
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

if (process.argv.includes('--version')) {
  process.stdout.write('1.4.308-fake\n');
  process.exit(0);
}

const home = resolve(process.env.PIGO_ORCA_FAKE_HOME || join(homedir(), '.orca-fake'));
const statePath = join(home, 'state.json');
const emptyState = () => ({ worktrees: [], agents: [], entries: {}, turns: {} });

function load() {
  if (!existsSync(statePath)) return emptyState();
  try { return JSON.parse(readFileSync(statePath, 'utf8')); } catch { return emptyState(); }
}

function save(state) {
  mkdirSync(home, { recursive: true, mode: 0o700 });
  writeFileSync(statePath, JSON.stringify(state));
}

const ok = (result) => {
  process.stdout.write(`${JSON.stringify({ id: 'fake', ok: true, result })}\n`);
  process.exit(0);
};

const fail = (error) => {
  process.stdout.write(`${JSON.stringify({ id: 'fake', ok: false, error })}\n`);
  process.exit(1);
};

const argv = process.argv.slice(2).filter((argument) => argument !== '--json');
const [command, sub, first, second] = argv;
const flag = (name) => {
  const index = argv.indexOf(name);
  return index >= 0 ? argv[index + 1] : undefined;
};

if (command === 'agent' && sub === 'list') {
  ok({ agents: load().agents });
}

if (command === 'agent' && sub === 'show') {
  const agent = load().agents.find((row) => row.orcaSessionId === first);
  if (!agent) fail('not_found');
  ok({ places: [agent] });
}

if (command === 'agent' && sub === 'read') {
  const state = load();
  const agent = state.agents.find((row) => row.orcaSessionId === first);
  const entries = state.entries[first] ?? [];
  ok({ orcaSessionId: first, kind: agent?.kind ?? 'chat', agent: agent?.agent ?? 'pi', source: 'chat', limited: entries.length >= 100, entries });
}

if (command === 'agent' && sub === 'send') {
  const state = load();
  if (typeof first !== 'string' || typeof second !== 'string' || !second) fail('invalid_send');
  const agent = state.agents.find((row) => row.orcaSessionId === first);
  if (agent?.kind === 'terminal') fail('terminal_refused');
  state.entries[first] ??= [];
  state.entries[first].push({ kind: 'message', role: 'user', text: second });
  const requestId = `turn-${Date.now()}-${Math.floor(Math.random() * 1000)}`;
  state.turns[requestId] = { sessionId: first, text: second, sentAt: Date.now(), done: false };
  save(state);
  ok({
    status: 'accepted',
    receipt: { v: 1, kind: 'chat', orcaSessionId: first, requestId, delivery: 'admitted_submitted' },
    mutation: { requestId, replayed: false },
  });
}

if (command === 'agent' && sub === 'wait') {
  const replyDelayMs = 250;
  const timeoutSeconds = Math.min(Number(flag('--timeout') ?? 60) || 60, 600);
  const deadline = Date.now() + timeoutSeconds * 1000;
  while (Date.now() < deadline) {
    const state = load();
    const turn = state.turns[first];
    if (!turn) fail('not_found');
    if (Date.now() - turn.sentAt >= replyDelayMs) {
      if (!turn.done) {
        turn.done = true;
        state.entries[turn.sessionId].push({ kind: 'message', role: 'assistant', text: `orca 回复: ${turn.text}` });
        save(state);
      }
      ok({ requestId: first, orcaSessionId: turn.sessionId, status: 'done', turn: 'own', outcome: 'success' });
    }
    await sleep(50);
  }
  const turn = load().turns[first];
  ok({ requestId: first, orcaSessionId: turn?.sessionId, status: 'timed_out' });
}

if (command === 'worktree' && sub === 'list') {
  ok({ worktrees: load().worktrees.map(({ id, path }) => ({ id, path })) });
}

if (command === 'worktree' && sub === 'show') {
  const worktree = load().worktrees.find((row) => row.id === flag('--worktree'));
  if (!worktree) fail('not_found');
  ok({ worktree: { id: worktree.id, path: worktree.path, displayName: worktree.displayName } });
}

process.stderr.write(`fake-orca: unsupported command: ${process.argv.slice(2).join(' ')}\n`);
process.exit(1);
