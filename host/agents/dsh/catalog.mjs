// DeepSeek Harness (`dsh`) native session catalog for Pi Go.
//
// DSH stores each session under <DSH_HOME>/sessions/<workspace>/<id>/ and
// maintains a small JSON projection cache with titles and turn outlines. The
// native log remains the source of truth for identity, cwd and modification
// time; the projection only supplies presentation metadata and cold history.
import { createReadStream, existsSync } from 'node:fs';
import { readdir, readFile, realpath, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { createZstdDecompress } from 'node:zlib';
import { sessionTitlePreview } from '../../bridge/message-view.mjs';

const idPattern = /^(?:session-)?[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const logPattern = /^session(?:\.v\d+)?\.jsonl(?:\.zstd)?$/;
const maxSessions = 250;
const cacheMs = 5000;
const cache = new Map();
const pending = new Map();
let generation = 0;

export function dshHome() {
  if (process.env.DSH_HOME) return resolve(process.env.DSH_HOME);
  // Match the existing AGY test/profile isolation contract. Production users
  // with a custom DSH location can always set DSH_HOME explicitly.
  if (process.env.PI_CODING_AGENT_DIR) return join(resolve(process.env.PI_CODING_AGENT_DIR), 'dsh');
  return join(homedir(), '.dsh');
}

export function dshSessionsRoot() {
  return join(dshHome(), 'sessions');
}

export function dshProjectionRoot() {
  return join(dshHome(), 'storages', 'session_projcache', 'sessions');
}

export function dshAuthed() {
  if (process.env.DEEPSEEK_API_KEY || process.env.OPENAI_API_KEY || process.env.ANTHROPIC_API_KEY) return true;
  return ['.credentials.yaml', '.env', 'settings.yaml'].some((name) => existsSync(join(dshHome(), name)));
}

async function firstJsonLine(file) {
  const input = createReadStream(file);
  // DSH puts the session header in the first Zstandard frame. Stop after its
  // first line instead of decompressing a potentially large transcript.
  const stream = file.endsWith('.zstd') ? input.pipe(createZstdDecompress()) : input;
  stream.setEncoding('utf8');
  const lines = createInterface({ input: stream, crlfDelay: Infinity });
  try {
    for await (const line of lines) {
      if (line.trim()) return JSON.parse(line);
    }
    return undefined;
  } finally {
    lines.close();
    stream.destroy();
    input.destroy();
  }
}

async function selectNativeLog(directory) {
  const entries = await readdir(directory, { withFileTypes: true }).catch(() => []);
  const candidates = entries.filter((entry) => entry.isFile() && logPattern.test(entry.name));
  candidates.sort((a, b) => {
    const av = Number(/\.v(\d+)\./.exec(a.name)?.[1] ?? 0);
    const bv = Number(/\.v(\d+)\./.exec(b.name)?.[1] ?? 0);
    return bv - av || a.name.localeCompare(b.name);
  });
  return candidates[0] ? join(directory, candidates[0].name) : undefined;
}

async function readProjection(id) {
  if (!idPattern.test(id)) return undefined;
  try {
    const parsed = JSON.parse(await readFile(join(dshProjectionRoot(), `${id}.json`), 'utf8'));
    return parsed?.record && typeof parsed.record === 'object' ? parsed.record : undefined;
  } catch {
    return undefined;
  }
}

function projectionTitle(projection) {
  const value = projection?.rows?.title?.val;
  return typeof value === 'string' && value.trim() ? value.trim() : undefined;
}

function projectionTurns(projection) {
  const turns = projection?.rows?.turnOutline?.val?.turns;
  return Array.isArray(turns) ? turns : [];
}

async function inspectSession(directory, targetId, workspace, locations) {
  const path = await selectNativeLog(directory);
  if (!path) return undefined;
  const header = await firstJsonLine(path).catch(() => undefined);
  if (!header || header.type !== 'session' || !idPattern.test(header.id) ||
    (targetId !== undefined && header.id !== targetId) || typeof header.cwd !== 'string' ||
    header.origin === 'subagent' || Number(header.delegationDepth) > 0) return undefined;
  if (!locations.has(header.cwd)) locations.set(header.cwd, realpath(header.cwd).catch(() => undefined));
  const cwd = await locations.get(header.cwd);
  if (!cwd || (workspace && cwd !== workspace)) return undefined;
  const [info, projection] = await Promise.all([stat(path), readProjection(header.id)]);
  const turns = projectionTurns(projection);
  const firstPrompt = turns.find((turn) => typeof turn?.prompt === 'string' && turn.prompt.trim())?.prompt;
  const name = projectionTitle(projection) || (firstPrompt ? sessionTitlePreview(firstPrompt) : undefined) || '未命名会话';
  return {
    agent: 'dsh',
    id: header.id,
    cwd,
    path,
    name,
    modified: info.mtime.toISOString(),
    messageCount: turns.reduce((count, turn) => count + (turn?.prompt ? 1 : 0) + (turn?.response ? 1 : 0), 0),
    active: false,
  };
}

export function invalidateDshCatalog() {
  cache.clear();
  pending.clear();
  generation += 1;
}

export async function dshComputerSessions(revision, workspace, refresh = false) {
  const root = await realpath(dshSessionsRoot()).catch(() => undefined);
  if (!root) return [];
  const key = workspace ?? '';
  const hit = cache.get(key);
  if (!refresh && hit?.root === root && hit.revision === revision && Date.now() - hit.time < cacheMs) return hit.rows;
  const inflight = pending.get(key);
  if (inflight?.root === root && inflight.revision === revision && (!refresh || inflight.refresh)) return inflight.promise;
  const scanGeneration = generation;
  const promise = (async () => {
    const rows = [];
    const locations = new Map();
    const projects = await readdir(root, { withFileTypes: true }).catch(() => []);
    for (const project of projects) {
      if (!project.isDirectory()) continue;
      const projectDir = join(root, project.name);
      const sessions = await readdir(projectDir, { withFileTypes: true }).catch(() => []);
      await Promise.all(sessions.map(async (entry) => {
        if (!entry.isDirectory() || !idPattern.test(entry.name)) return;
        const row = await inspectSession(join(projectDir, entry.name), entry.name, workspace, locations).catch(() => undefined);
        if (row) rows.push(row);
      }));
    }
    rows.sort((a, b) => b.modified.localeCompare(a.modified) || a.id.localeCompare(b.id));
    const limited = rows.slice(0, maxSessions);
    if (scanGeneration === generation && pending.get(key)?.promise === promise) {
      cache.delete(key);
      cache.set(key, { root, revision, time: Date.now(), rows: limited });
      if (cache.size > 8) cache.delete(cache.keys().next().value);
    }
    return limited;
  })();
  pending.set(key, { root, revision, refresh, promise });
  try { return await promise; } finally { if (pending.get(key)?.promise === promise) pending.delete(key); }
}

export async function listDshSessions(cwd, refresh = false) {
  const target = await realpath(cwd).catch(() => undefined);
  if (!target) return [];
  return dshComputerSessions(undefined, target, refresh);
}

export async function findDshSession(cwd, id) {
  if (!idPattern.test(id)) return undefined;
  const target = cwd ? await realpath(cwd).catch(() => cwd) : undefined;
  let rows = await dshComputerSessions(undefined, target, false);
  let row = rows.find((item) => item.id === id);
  if (row && await stat(row.path).catch(() => undefined)) return row;
  // A desktop session may have appeared after the five-second catalog cache.
  rows = await dshComputerSessions(undefined, target, true);
  row = rows.find((item) => item.id === id);
  if (row && await stat(row.path).catch(() => undefined)) return row;
  return undefined;
}

export async function archivedDshSessionIds() {
  return new Set();
}

// Return the portable history exposed by DSH's projection cache. ACP resume
// deliberately does not replay transcript events, so this outline is also used
// to populate the worker before the first new turn.
export async function readDshHistory(id) {
  const projection = await readProjection(id);
  if (!projection) return { name: undefined, entries: [] };
  const entries = [];
  for (const [index, turn] of projectionTurns(projection).entries()) {
    const turnId = typeof turn?.turn === 'number' || typeof turn?.turn === 'string' ? turn.turn : index + 1;
    const prompt = typeof turn?.prompt === 'string' ? turn.prompt : '';
    const response = typeof turn?.response === 'string' ? turn.response : '';
    if (prompt) entries.push({ id: `dsh-${turnId}:user`, role: 'user', text: prompt });
    if (response) entries.push({ id: `dsh-${turnId}:assistant`, role: 'assistant', text: response, thinking: '', tools: [] });
  }
  return { name: projectionTitle(projection), entries };
}

