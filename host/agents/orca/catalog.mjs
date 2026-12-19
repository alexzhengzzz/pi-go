// Orca (Orca.app) agent catalog for Pi Go.
//
// Pi Go only sees sessions it can map onto a workspace directory, so agents
// running inside Orca never surface through the native pi/codex/agy/dsh
// stores. Orca exposes its own control plane over the `orca` CLI:
//
//   agent list --json                 agents in this host's workspaces
//   worktree list --json              repo::<path> worktrees (with path)
//   worktree show --worktree <id>     native folder worktrees (not in list)
//
// Every row carries `agent: 'orca'` and a `cwd` resolved from the agent's
// Orca worktree, so sessions group under the same workspace as their native
// counterparts. The underlying Orca agent is kept in `orcaAgent`.
import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { realpath } from 'node:fs/promises';
import { join } from 'node:path';
import { promisify } from 'node:util';

const run = promisify(execFile);

const idPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const cacheMs = 5000;
const maxSessions = 250;
const cliTimeoutMs = 8000;

const appCli = '/Applications/Orca.app/Contents/Resources/bin/orca';

export function orcaCli() {
  if (process.env.PIGO_ORCA_BIN) return process.env.PIGO_ORCA_BIN;
  if (process.env.ORCA_CLI_COMMAND) return process.env.ORCA_CLI_COMMAND;
  if (existsSync(appCli)) return appCli;
  return 'orca';
}

// Run one Orca CLI command and return its `result` payload, or undefined when
// the CLI is missing, Orca is not running, or the reply is not ok JSON.
// Never throws: an unreachable Orca simply yields no sessions.
export async function runOrca(args, timeoutMs = cliTimeoutMs) {
  try {
    const { stdout } = await run(orcaCli(), args, { timeout: timeoutMs, maxBuffer: 8 * 1024 * 1024 });
    const parsed = JSON.parse(stdout);
    return parsed && parsed.ok === true ? parsed.result : undefined;
  } catch {
    return undefined;
  }
}

const cache = new Map();
const pending = new Map();
let generation = 0;

export function invalidateOrcaCatalog() {
  cache.clear();
  pending.clear();
  generation += 1;
}

// worktreeId -> workspace path. Repo worktrees come from `worktree list`;
// native folders are resolved one by one with `worktree show` because
// `worktree list` does not enumerate them.
export async function workspacePaths(agentRows) {
  const paths = new Map();
  for (const row of agentRows) {
    const id = row.worktreeId;
    if (typeof id !== 'string' || !id) continue;
    const separator = id.indexOf('::');
    if (separator > 0) paths.set(id, id.slice(separator + 2));
  }
  const listed = await runOrca(['worktree', 'list', '--limit', '10000', '--json']);
  for (const worktree of listed?.worktrees ?? []) {
    if (typeof worktree?.id === 'string' && typeof worktree?.path === 'string') {
      paths.set(worktree.id, worktree.path);
    }
  }
  const missing = [...new Set(agentRows.map((row) => row.worktreeId)
    .filter((id) => typeof id === 'string' && id && !paths.has(id)))];
  await Promise.all(missing.map(async (id) => {
    const shown = await runOrca(['worktree', 'show', '--worktree', id, '--json']);
    const path = shown?.worktree?.path;
    if (typeof path === 'string' && path) paths.set(id, path);
  }));
  return paths;
}

function toRow(row, cwd) {
  const modified = Number.isFinite(row.updatedAt) ? new Date(row.updatedAt).toISOString() : '';
  return {
    agent: 'orca',
    id: row.orcaSessionId,
    cwd,
    name: (typeof row.title === 'string' && row.title.trim()) || row.workspace || '未命名会话',
    modified,
    active: row.state === 'working',
    kind: row.kind,
    orcaAgent: row.agent,
    workspace: typeof row.workspace === 'string' ? row.workspace : undefined,
    lastAssistantMessage: typeof row.lastAssistantMessage === 'string' ? row.lastAssistantMessage : undefined,
  };
}

async function scanOrcaAgents() {
  const result = await runOrca(['agent', 'list', '--json']);
  const agents = (result?.agents ?? []).filter((row) =>
    row && typeof row.orcaSessionId === 'string' && idPattern.test(row.orcaSessionId) &&
    (row.hostId === undefined || row.hostId === 'local'));
  if (!agents.length) return [];
  const paths = await workspacePaths(agents);
  const locations = new Map();
  const resolve = (path) => {
    if (!locations.has(path)) locations.set(path, realpath(path).catch(() => undefined));
    return locations.get(path);
  };
  const rows = [];
  for (const row of agents) {
    const raw = row.worktreeId ? paths.get(row.worktreeId) : undefined;
    if (typeof raw !== 'string' || !raw) continue;
    const cwd = await resolve(raw);
    if (cwd) rows.push(toRow(row, cwd));
  }
  rows.sort((a, b) => (b.modified ?? '').localeCompare(a.modified ?? '') || a.id.localeCompare(b.id));
  return rows.slice(0, maxSessions);
}

export async function orcaComputerSessions(revision, workspace, refresh = false) {
  const key = workspace ?? '';
  const hit = cache.get(key);
  if (!refresh && hit && hit.revision === revision && Date.now() - hit.time < cacheMs) return hit.rows;
  const inflight = pending.get(key);
  if (inflight && inflight.revision === revision && (!refresh || inflight.refresh)) return inflight.promise;
  const scanGeneration = generation;
  const promise = (async () => {
    const rows = await scanOrcaAgents().catch(() => []);
    return workspace ? rows.filter((row) => row.cwd === workspace) : rows;
  })();
  pending.set(key, { revision, refresh, promise });
  try {
    const rows = await promise;
    if (scanGeneration === generation && pending.get(key)?.promise === promise) {
      cache.delete(key);
      cache.set(key, { revision, time: Date.now(), rows });
      if (cache.size > 8) cache.delete(cache.keys().next().value);
    }
    return rows;
  } finally {
    if (pending.get(key)?.promise === promise) pending.delete(key);
  }
}

export async function listOrcaSessions(cwd, refresh = false) {
  const target = await realpath(cwd).catch(() => undefined);
  if (!target) return [];
  return orcaComputerSessions(undefined, target, refresh);
}

export async function findOrcaSession(cwd, id) {
  if (!idPattern.test(id)) return undefined;
  const target = cwd ? await realpath(cwd).catch(() => cwd) : undefined;
  const rows = await orcaComputerSessions(undefined, target, false).catch(() => []);
  return rows.find((row) => row.id === id && (!target || row.cwd === target));
}
