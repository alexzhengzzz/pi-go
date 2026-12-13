// Agent registry and detection for Pi Go daemon.
import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { findSession as findPiSession, invalidateSessionCatalog, listSessions as listPiSessions } from '../daemon/catalog.mjs';
import { archivedCodexSessionIds, codexHome, findCodexSession, invalidateCodexCatalog, listCodexSessions } from './codex/catalog.mjs';
import { agyAuthed, archivedAgySessionIds, findAgySession, invalidateAgyCatalog, listAgySessions } from './agy/catalog.mjs';
import { archivedDshSessionIds, dshAuthed, findDshSession, invalidateDshCatalog, listDshSessions } from './dsh/catalog.mjs';
import { findOrcaSession, invalidateOrcaCatalog, listOrcaSessions } from './orca/catalog.mjs';

const run = promisify(execFile);

export const agentProviders = [
  {
    id: 'pi',
    label: 'Pi',
    findSession: async (cwd, id) => {
      const found = await findPiSession(cwd, id);
      return found ? { ...found, agent: 'pi' } : undefined;
    },
    listSessions: async (cwd, refresh = false) => (await listPiSessions(cwd, refresh))
      .map(({ id, name, modified }) => ({ agent: 'pi', id, name, modified })),
    invalidateCatalog: () => invalidateSessionCatalog(),
    archivedSessionIds: async () => new Set(),
    archiveBehavior: 'none',
  },
  {
    id: 'codex',
    label: 'Codex',
    findSession: (cwd, id) => findCodexSession(cwd, id),
    listSessions: async (cwd, refresh = false) => (await listCodexSessions(cwd, refresh).catch(() => []))
      .map(({ id, name, modified }) => ({ agent: 'codex', id, name, modified })),
    invalidateCatalog: () => invalidateCodexCatalog(),
    archivedSessionIds: () => archivedCodexSessionIds().catch(() => new Set()),
    archiveBehavior: 'drop',
  },
  {
    id: 'agy',
    label: 'Antigravity',
    findSession: (cwd, id) => findAgySession(cwd, id),
    listSessions: async (cwd, refresh = false) => (await listAgySessions(cwd, refresh).catch(() => []))
      .map(({ id, name, modified }) => ({ agent: 'agy', id, name, modified })),
    invalidateCatalog: () => invalidateAgyCatalog(),
    archivedSessionIds: (ids) => archivedAgySessionIds(ids).catch(() => new Set()),
    archiveBehavior: 'mark',
  },
  {
    id: 'dsh',
    label: 'DSH',
    findSession: (cwd, id) => findDshSession(cwd, id),
    listSessions: async (cwd, refresh = false) => (await listDshSessions(cwd, refresh).catch(() => []))
      .map(({ id, name, modified }) => ({ agent: 'dsh', id, name, modified })),
    invalidateCatalog: () => invalidateDshCatalog(),
    archivedSessionIds: () => archivedDshSessionIds(),
    archiveBehavior: 'drop',
  },
  {
    // Agents running inside Orca, reached through the Orca CLI control plane.
    // Sessions are opened read+send against Orca's own agent runtime; there
    // is no local store, so deleting/archiving is not offered and new-session
    // creation stays out of detectAgents below.
    id: 'orca',
    label: 'Orca',
    findSession: (cwd, id) => findOrcaSession(cwd, id),
    listSessions: async (cwd, refresh = false) => (await listOrcaSessions(cwd, refresh).catch(() => []))
      .map(({ id, name, modified }) => ({ agent: 'orca', id, name, modified })),
    invalidateCatalog: () => invalidateOrcaCatalog(),
    archivedSessionIds: async () => new Set(),
    archiveBehavior: 'none',
  },
];

const providerById = new Map(agentProviders.map((provider) => [provider.id, provider]));
const knownAgents = agentProviders.map((provider) => provider.id);

export function getAgentProvider(id) {
  return providerById.get(normalizeAgent(id));
}

export function listAgentProviders(requestedAgent) {
  if (!requestedAgent) return agentProviders;
  const provider = providerById.get(requestedAgent);
  return provider ? [provider] : [];
}

export function invalidateAllAgentCatalogs() {
  for (const provider of agentProviders) provider.invalidateCatalog();
}

// Orca is a read+send window onto agents Orca already runs, not a locally
// spawned agent, so it never appears as a creatable agent in /health.
let cachedStatus = agentProviders.filter(({ id }) => id !== 'orca').map(({ id, label }) => ({ id, label }));
let cachedAt = 0;
let detecting;

export function normalizeAgent(value) {
  if (value === undefined || value === null || value === '') return 'pi';
  if (typeof value === 'string' && knownAgents.includes(value)) return value;
  return undefined;
}

export function currentAgents() {
  if (Date.now() - cachedAt > 30000 && !detecting) {
    detecting = detectAgents(true).finally(() => { detecting = undefined; });
  }
  return cachedStatus;
}

export async function detectAgents(force = false) {
  if (!force && cachedAt > 0 && Date.now() - cachedAt < 30000) return cachedStatus;
  const piBin = process.env.PIGO_PI_BIN || 'pi';
  const codexBin = process.env.PIGO_CODEX_BIN || 'codex';
  const agyBin = process.env.PIGO_AGY_BIN || 'agy';
  const dshBin = process.env.PIGO_DSH_BIN || 'dsh';
  const [piVersion, codexVersion, agyVersion, dshVersion] = await Promise.all([
    run(piBin, ['--version'], { timeout: 3000 }).then(({ stdout }) => stdout.trim().split('\n')[0]).catch(() => undefined),
    run(codexBin, ['--version'], { timeout: 3000 }).then(({ stdout }) => stdout.trim().split('\n')[0]).catch(() => undefined),
    run(agyBin, ['--version'], { timeout: 3000 }).then(({ stdout }) => stdout.trim().split('\n')[0]).catch(() => undefined),
    run(dshBin, ['--version'], { timeout: 3000 }).then(({ stdout }) => stdout.trim().split('\n')[0]).catch(() => undefined),
  ]);
  const codexAuthed = Boolean(process.env.OPENAI_API_KEY) || existsSync(join(codexHome(), 'auth.json')) || existsSync(join(codexHome(), 'config.toml'));
  cachedStatus = [
    { id: 'pi', label: 'Pi', installed: Boolean(piVersion), version: piVersion, authed: true },
    { id: 'codex', label: 'Codex', installed: Boolean(codexVersion), version: codexVersion, authed: codexAuthed },
    { id: 'agy', label: 'Antigravity', installed: Boolean(agyVersion), version: agyVersion, authed: agyAuthed() },
    { id: 'dsh', label: 'DSH', installed: Boolean(dshVersion), version: dshVersion, authed: dshAuthed() },
  ];
  cachedAt = Date.now();
  return cachedStatus;
}
