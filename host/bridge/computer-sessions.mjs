import { readdir, stat, realpath } from 'node:fs/promises';
import { createReadStream } from 'node:fs';
import { createInterface } from 'node:readline';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { sessionTitlePreview } from './message-view.mjs';
import { codexComputerSessions, findCodexSession } from '../agents/codex/catalog.mjs';
import { agyComputerSessions, findAgySession } from '../agents/agy/catalog.mjs';
import { dshComputerSessions, findDshSession } from '../agents/dsh/catalog.mjs';
import { orcaComputerSessions, findOrcaSession } from '../agents/orca/catalog.mjs';

const idPattern = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const cache = new Map();
const pending = new Map();
const combinedCache = new Map();
const combinedPending = new Map();
const piFileIndex = new Map();
let generation = 0;

function resolveWorkspace(path, locations) {
  if (!locations.has(path)) locations.set(path, realpath(path).catch(() => undefined));
  return locations.get(path);
}

async function inspect(file, targetId, info, cwd, resolvedPaths) {
  const stream = createReadStream(file, { encoding: 'utf8' });
  const lines = createInterface({ input: stream, crlfDelay: Infinity });
  let header, name, firstTitle, messageCount = 0;
  try {
    for await (const line of lines) {
      let row; try { row = JSON.parse(line); } catch { continue; }
      if (!header) {
        if (row.type !== 'session' || !idPattern.test(row.id) || typeof row.cwd !== 'string' ||
          (targetId !== undefined && row.id !== targetId)) return;
        if (cwd && await resolveWorkspace(row.cwd, resolvedPaths) !== cwd) return;
        header = row;
      }
      if (row.type === 'session_info' && typeof row.name === 'string') name = row.name.trim();
      if (row.type === 'message') {
        if (targetId !== undefined) return { id: header.id, cwd: header.cwd, path: file, name: name || firstTitle };
        messageCount++;
        if (firstTitle === undefined && row.message?.role === 'user') firstTitle = sessionTitlePreview(row.message.content) ?? '';
      }
    }
    if (!header || !messageCount) return;
    return { agent: 'pi', id: header.id, cwd: header.cwd, name: name || firstTitle || '未命名会话',
      modified: info.mtime.toISOString(), messageCount, active: false };
  } finally { lines.close(); stream.destroy(); }
}

function sessionRoot() {
  const configuredRoot = resolve(process.env.PI_CODING_AGENT_DIR || join(homedir(), '.pi', 'agent'), 'sessions');
  return realpath(configuredRoot).catch((e) => { if (e.code === 'ENOENT') return undefined; throw e; });
}

async function sessionFiles(root, matches, cwd) {
  const files = [];
  const projects = await readdir(root, { withFileTypes: true }).catch((e) => { if (e.code === 'ENOENT') return []; throw e; });
  for (const entry of projects) {
    if (!entry.isDirectory()) continue;
    // Pi encodes the cwd in its native directory name. Also support older,
    // custom directories by checking their session headers.
    if (cwd && entry.name.startsWith('--') && entry.name.endsWith('--') &&
        entry.name !== `--${cwd.replace(/^[/\\]/, '').replace(/[/\\:]/g, '-')}--`) continue;
    const directory = join(root, entry.name);
    for (const file of await readdir(directory, { withFileTypes: true }).catch(() => [])) {
      if (!file.isFile() || !matches(file.name)) continue;
      files.push(join(directory, file.name));
    }
  }
  return files;
}

// Match the supported native session filename forms when restoring an ID.
export async function findComputerSessions({ id, agent, cwd }) {
  const dshIdPattern = /^session-[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
  if (!idPattern.test(id) && !dshIdPattern.test(id)) return [];
  const findPi = async () => {
    const indexedFile = cwd && piFileIndex.get(JSON.stringify([cwd, id]));
    const locations = new Map();
    if (indexedFile) {
      const row = await inspect(indexedFile, id, undefined, cwd, locations).catch(() => undefined);
      if (row) return [{ ...row, cwd, agent: 'pi' }];
      piFileIndex.delete(JSON.stringify([cwd, id]));
    }
    const root = await sessionRoot();
    if (!root) return [];
    const filename = `${id}.jsonl`;
    const files = await sessionFiles(root, (name) => name === filename || name.endsWith(`_${filename}`), cwd);
    const rows = new Map();
    for (const file of files) {
      if (await realpath(file).catch(() => undefined) !== file) continue;
      const row = await inspect(file, id, undefined, cwd, locations).catch(() => undefined);
      if (!row) continue;
      const location = await resolveWorkspace(row.cwd, locations) ?? row.cwd;
      if (!rows.has(location)) {
        rows.set(location, { ...row, cwd: location, agent: 'pi' });
        piFileIndex.set(JSON.stringify([location, id]), file);
      }
    }
    return [...rows.values()];
  };
  const matches = await Promise.all([
    !agent || agent === 'pi' ? findPi() : [],
    !agent || agent === 'codex' ? findCodexSession(cwd, id).catch(() => undefined) : undefined,
    !agent || agent === 'agy' ? findAgySession(cwd, id).catch(() => undefined) : undefined,
    !agent || agent === 'dsh' ? findDshSession(cwd, id).catch(() => undefined) : undefined,
    !agent || agent === 'orca' ? findOrcaSession(cwd, id).catch(() => undefined) : undefined,
  ]);
  return matches.flat().filter(Boolean);
}

// Read all supported agents' native stores, including projects without an active session.
export function invalidateComputerSessions() {
  cache.clear();
  pending.clear();
  combinedCache.clear();
  combinedPending.clear();
  piFileIndex.clear();
  generation += 1;
}

function refreshComputerSessions(revision, cwd, refresh) {
  const key = cwd ?? '';
  const inflight = combinedPending.get(key);
  if (inflight && inflight.revision === revision && (!refresh || inflight.refresh)) return inflight.promise;
  const scanGeneration = generation;
  const promise = (async () => {
    const [piRows, codexRows, agyRows, dshRows, orcaRows] = await Promise.all([
      piComputerSessions(revision, cwd, refresh),
      codexComputerSessions(revision, cwd, refresh).catch(() => []),
      agyComputerSessions(revision, cwd, refresh).catch(() => []),
      dshComputerSessions(revision, cwd, refresh).catch(() => []),
      orcaComputerSessions(revision, cwd, refresh).catch(() => []),
    ]);
    const combined = [...piRows, ...codexRows, ...agyRows, ...dshRows, ...orcaRows];
    combined.sort((a, b) => (b.modified ?? '').localeCompare(a.modified ?? ''));
    return combined;
  })();
  combinedPending.set(key, { revision, refresh, promise });
  promise.then((rows) => {
    if (scanGeneration !== generation || combinedPending.get(key)?.promise !== promise) return;
    combinedCache.delete(key);
    combinedCache.set(key, { revision, time: Date.now(), rows });
    if (combinedCache.size > 8) combinedCache.delete(combinedCache.keys().next().value);
  }).catch(() => {}).finally(() => {
    if (combinedPending.get(key)?.promise === promise) combinedPending.delete(key);
  });
  return promise;
}

export async function computerSessions(revision, cwd, refresh = false) {
  const cached = combinedCache.get(cwd ?? '');
  if (!refresh && cached && cached.revision === revision) {
    if (Date.now() - cached.time < 5000) return cached.rows;
    // A stale list is more useful than a spinner. Refresh all providers in the
    // background; explicit pull-to-refresh still waits for the scan below.
    void refreshComputerSessions(revision, cwd, false).catch(() => {});
    return cached.rows;
  }
  return refreshComputerSessions(revision, cwd, refresh);
}

async function piComputerSessions(revision, cwd, refresh) {
  const root = await sessionRoot();
  if (!root) return [];
  const key = cwd ?? '';
  const cached = cache.get(key);
  const global = cwd ? cache.get('') : undefined;
  const inflight = pending.get(key);
  if (!refresh && cached?.root === root && cached.revision === revision && Date.now() - cached.time < 5000) return cached.rows;
  if (inflight?.root === root && inflight.revision === revision && (!refresh || inflight.refresh)) return inflight.promise;
  const promise = (async () => {
    const files = await sessionFiles(root, (name) => name.endsWith('.jsonl'), cwd);
    const entries = new Map();
    const rows = [];
    const resolvedPaths = new Map();
    const previous = cached?.root === root ? cached.entries : undefined;
    // The workspace list warms the global catalog. Reuse its parsed files while
    // rechecking the file and workspace matches for the narrower request.
    const globalEntries = global?.root === root ? global.entries : undefined;
    let next = 0;
    await Promise.all(Array.from({ length: Math.min(8, files.length) }, async () => {
      while (next < files.length) {
        const file = files[next++];
        if (await realpath(file).catch(() => undefined) !== file) continue;
        const info = await stat(file).catch(() => undefined);
        if (!info) continue;
        const prior = previous?.get(file) ?? globalEntries?.get(file);
        let row;
        if (prior?.mtime === info.mtimeMs && prior.size === info.size && prior.ino === info.ino) {
          row = prior.row;
          if (row && cwd && await resolveWorkspace(row.cwd, resolvedPaths) !== cwd) row = undefined;
        } else {
          row = await inspect(file, undefined, info, cwd, resolvedPaths).catch(() => undefined);
        }
        entries.set(file, { mtime: info.mtimeMs, size: info.size, ino: info.ino, row });
        if (row) {
          const location = await resolveWorkspace(row.cwd, resolvedPaths) ?? row.cwd;
          rows.push({ ...row, cwd: location });
          piFileIndex.set(JSON.stringify([location, row.id]), file);
        }
      }
    }));
    rows.sort((a, b) => b.modified.localeCompare(a.modified));
    if (pending.get(key)?.promise === promise) {
      cache.delete(key);
      cache.set(key, { root, revision, time: Date.now(), rows, entries });
      if (cache.size > 8) cache.delete(cache.keys().next().value);
    }
    return rows;
  })();
  pending.set(key, { root, revision, refresh, promise });
  try { return await promise; } finally { if (pending.get(key)?.promise === promise) pending.delete(key); }
}
