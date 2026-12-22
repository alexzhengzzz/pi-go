import { randomBytes } from 'node:crypto';
import { createReadStream, lstatSync, realpathSync, unlinkSync } from 'node:fs';
import { createServer, request as ipcRequest } from 'node:http';
import { createServer as createSecureServer } from 'node:https';
import { homedir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { pipeline } from 'node:stream/promises';
import { ipcDirectory, localRequest, localUpload } from './local-ipc.mjs';
import { createSocketRegistry } from './socket-registry.mjs';
import { newLanIdentity, newPublicIdentity, newTailscaleIdentity, privateIPv4, publicAddress, tailscaleIPv4 } from './lan-tls.mjs';
import { startDiscovery } from './lan-discovery.mjs';
import { listFiles, previewFile, readWorkspaceActions, saveFile, openWorkspaceDownload, findWorkspaceFileByName } from './workspace-files.mjs';
import { SessionMetadata, stateDirectory } from './session-metadata.mjs';
import { readColdSnapshot } from './session-snapshot.mjs';
import { computerSessions, findComputerSessions } from './computer-sessions.mjs';
import { agentProviders } from '../agents/registry.mjs';
import { readRuns, readRunFullText, readRunPatch, readRunTextPage } from './run-results.mjs';
import { RunPush } from './run-push.mjs';
import { bridgeAgentRunToCard } from '../daemon/feed.mjs';
import { maxFileBytes, maxHistoryImageBase64, maxImageBytes, maxPromptBody, safeAttachmentName } from './attachments.mjs';
import { body, createRemoteLimiter, digest, error, matches, rawBody, reply, workerPath as buildWorkerPath } from './broker-http.mjs';
import { createTicketManager, loadPairingState, savePairingState } from './broker-pairing.mjs';

const remote = process.argv[3] === '--remote';
const tailscale = process.argv[3] === '--tailscale';
const lan = !remote && !tailscale && Boolean(process.argv[3]);
const transport = remote ? 'remote' : tailscale ? 'tailscale' : lan ? 'lan' : 'usb';
const host = tailscale ? process.argv[4] : lan ? process.argv[3] : '127.0.0.1';
const port = Number(process.argv[2] ?? '18977');
if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('invalid_port');
const address = remote ? publicAddress(process.argv[4], Number(process.argv[5])) : `${host}:${port}`;
const ticketRoute = transport === 'usb' ? '/ticket' : `/ticket-${transport}`;
const metadata = new SessionMetadata(remote || tailscale ? 18981 : port);
const pairingFile = join(stateDirectory(), `pairing-${transport}-${port}.json`);
const pairingProfile = resolve(process.env.PI_CODING_AGENT_DIR || join(homedir(), '.pi', 'agent'));
const saved = loadPairingState({ pairingFile, host, pairingProfile, address, lan, remote, tailscale });
const tls = remote ? newPublicIdentity(process.argv[4], saved?.identity) :
  tailscale ? newTailscaleIdentity(host, saved?.identity) : lan ? newLanIdentity(host, saved?.identity) : undefined;
const sameIdentity = !tls || tls.cert === saved?.identity?.cert;
const adminPath = join(ipcDirectory(), `bridge-${port}.sock`);
const options = { requestTimeout: 5000, headersTimeout: 5000, connectionsCheckingInterval: 1000 };
// Phone uploads can carry one 8 MiB file, so the public listener gets a longer
// request budget; header/keepalive limits and maxConnections still apply.
const publicOptions = { ...options, requestTimeout: 60000, ...(remote ? { maxHeaderSize: 8192, keepAliveTimeout: 25000 } : {}) };
let bearer = sameIdentity && saved?.bearer ? Buffer.from(saved.bearer, 'hex') : undefined;
let lastSeen;
let computerAccess = remote || (saved?.computerAccess ?? false);
const tickets = createTicketManager({ tls, address, remote, transport });
let selected;
let chosen = false;
let closing = false;
let handoffPending = false;
const warmingSessions = new Map();
let handoffQueue = Promise.resolve();
let stopDiscovery;
let selectionVersion = 0;
let lastCatalogRevision;
const grants = new Map();
const streams = new Set();
const acceptRemoteRequest = createRemoteLimiter();
const workerPath = (path, session, requireTarget = false) => buildWorkerPath(path, session, { remote, requireTarget });
const savePairing = (nextBearer) => savePairingState({ pairingFile, host, pairingProfile, address, remote, tls, computerAccess, nextBearer });
const clearTicket = () => tickets.clear();
const issueTicket = () => tickets.issue();

const runPush = new RunPush(pairingFile);
const bridgedAgentRuns = new Set();
let pushTimer;
let pollingPush = false;

const registry = createSocketRegistry({ shouldShare: () => computerAccess && Boolean(bearer) && !closing });

const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const timingEnabled = process.env.PIGO_TIMING === '1';
const logTiming = (label, startMs, extra = '') => {
  if (!timingEnabled) return;
  process.stderr.write(`[pigo-timing] broker.${label}: ${(performance.now() - startMs).toFixed(1)}ms${extra ? ` ${extra}` : ''}\n`);
};

async function pumpEvents(client, authorization) {
  try {
    while (!client.closed && matches(authorization, bearer)) {
      let live = registry.workers();
      let current = client.target ? paneWorker(live, client.target) : selectionFor(live);
      if (!current) {
        const warm = warmingFor(client.target ?? selected);
        if (warm) {
          await warm.promise;
          if (client.closed || !matches(authorization, bearer)) break;
          live = registry.workers();
          current = client.target ? paneWorker(live, client.target) : selectionFor(live);
        }
      }
      if (!current) {
        client.session = undefined;
        if (client.response.destroyed || client.response.writableEnded) break;
        client.response.write(`data: ${JSON.stringify({ type: 'bridge/status', state: selected ? 'session_closed' : 'no_session_selected' })}\n\n`);
        if (client.sequenced) break;
        await pause(400);
        continue;
      }
      client.session = sessionKey(current.session);
      const version = selectionVersion;
      const changed = () => !client.target && version !== selectionVersion;
      let finish;
      let lastWriteAt = Date.now();
      const done = new Promise((resolve) => { finish = resolve; });
      const tick = setInterval(() => {
        if (client.closed || !matches(authorization, bearer) || changed() ||
            client.response.destroyed || client.response.writableEnded || client.response.writableLength > 512 * 1024) {
          client.upstream?.destroy();
        } else if (!client.sequenced || Date.now() - lastWriteAt >= 10000) {
          client.response.write(': keepalive\n\n');
          lastWriteAt = Date.now();
        }
      }, 4000);
      const path = workerPath(client.sequenced ? '/events?sync=2' : '/events', current.session, true);
      const upstream = ipcRequest({ socketPath: current.socket, path, method: 'GET', agent: false }, (res) => {
        if (res.statusCode !== 200) { res.resume(); finish(); return; }
        res.setEncoding('utf8');
        res.on('data', (chunk) => {
          if (client.sequenced && (changed() || !matches(authorization, bearer))) upstream.destroy();
          else if (client.response.destroyed || client.response.writableEnded) upstream.destroy();
          else {
            lastWriteAt = Date.now();
            if (!client.response.write(chunk)) {
              res.pause();
              client.response.once('drain', () => { if (!client.closed && !res.destroyed) res.resume(); });
            }
          }
        });
        res.on('end', finish);
        res.on('close', finish);
        res.on('error', finish);
      });
      upstream.on('error', finish);
      upstream.on('close', finish);
      upstream.end();
      client.upstream = upstream;
      await done;
      clearInterval(tick);
      client.upstream = undefined;
      upstream.destroy();
      if (client.sequenced) break;
      if (!client.closed) await pause(300);
    }
  } catch {} finally {
    try { client.response.end(); } catch {}
  }
}

const sessionAgent = (row) => row.agent ?? 'pi';
const sessionKey = (row) => JSON.stringify([row.cwd, sessionAgent(row), row.id]);
const matchesSession = (row, target) => row.id === target.id &&
  (target.cwd === undefined || row.cwd === target.cwd) &&
  (target.agent === undefined || sessionAgent(row) === target.agent);

function warmingFor(target) {
  if (!target) return;
  if (target.cwd !== undefined && target.agent !== undefined) return warmingSessions.get(sessionKey(target));
  const matches = [...warmingSessions.values()].filter((row) => matchesSession(row, target));
  return matches.length === 1 ? matches[0] : undefined;
}

function select(worker) {
  metadata.visit(worker.session);
  chosen = true;
  selected = { socket: worker.socket, id: worker.session.id, cwd: worker.session.cwd, agent: sessionAgent(worker.session) };
  selectionVersion += 1;
  for (const client of streams) {
    if (!client.target && (client.sequenced || client.session !== sessionKey(selected))) client.upstream?.destroy();
  }
}

function paneWorker(live, target) {
  const workers = live.filter(({ session }) => matchesSession(session, target));
  return workers.length === 1 ? workers[0] : undefined;
}

const paneRoutes = new Set([
  'GET /session/snapshot', 'GET /chat', 'GET /history', 'GET /events', 'GET /tool-detail',
  'GET /message-image', 'GET /message-text', 'POST /upload', 'POST /prompt', 'POST /abort',
  'POST /answer', 'POST /receipt', 'POST /regenerate', 'POST /phone-screen'
]);

function selectionFor(live) {
  if (!chosen && live.length === 1) select(live[0]);
  return selected && live.find(({ socket, session }) => socket === selected.socket && matchesSession(session, selected));
}

function recentActivity(row) {
  const modified = typeof row.modified === 'string' ? row.modified : '';
  const visited = typeof row.lastVisited === 'string' ? row.lastVisited : '';
  return modified > visited ? modified : visited;
}

async function catalog(live, hostSocket, granted = [], includeComputerHistory = true, revision, workspace, refresh = false) {
  if (workspace) live = live.filter(({ session }) => session.cwd === workspace);
  const counts = new Map();
  for (const { session } of live) {
    const key = sessionKey(session);
    counts.set(key, (counts.get(key) ?? 0) + 1);
  }
  const rows = new Map(live.map(({ session }) => [sessionKey(session), {
    ...session, agent: sessionAgent(session), active: true, occupied: counts.get(sessionKey(session)) > 1,
  }]));
  const projects = new Map(live.map((worker) => [JSON.stringify([worker.session.cwd, sessionAgent(worker.session), worker.historyDirectory]), worker]));
  const livePaths = new Set(live.map(({ session }) => session.cwd));
  const native = computerAccess && includeComputerHistory ? await computerSessions(revision, workspace, refresh) : [];
  const nativeKeys = new Set(native.map(sessionKey));
  let nativeRoot;
  if (computerAccess && includeComputerHistory) {
    try { nativeRoot = realpathSync(join(pairingProfile, 'sessions')); } catch {}
  }
  await Promise.all([...projects.values()].map(async ({ socket, session, historyDirectory }) => {
    const { cwd } = session;
    // Reuse native history for workers backed by this broker's Pi data directory.
    // Older workers omit the directory, so match their live ID and project.
    if (nativeRoot && sessionAgent(session) === 'pi' && (historyDirectory ? dirname(historyDirectory) === nativeRoot
      : nativeKeys.has(sessionKey(session)))) return;
    let cursor = 0;
    for (let page = 0; page < 3; page += 1) {
      const path = workerPath(`/sessions?limit=100&cursor=${cursor}`, session, true);
      const result = await localRequest(socket, 'GET', path).catch(() => undefined);
      if (result?.status !== 200 || result.data.current?.cwd !== cwd || !Array.isArray(result.data.sessions)) return;
      for (const record of result.data.sessions) {
        const agent = record.agent ?? session.agent ?? 'pi';
        const key = sessionKey({ ...record, agent, cwd });
        const prior = rows.get(key);
        if (!prior) rows.set(key, { ...record, agent, cwd, active: false });
        else if (prior.cwd === cwd && prior.active) rows.set(key, { ...record, ...prior, agent: prior.agent ?? agent, name: prior.name || record.name });
      }
      const next = result.data.nextCursor;
      if (!Number.isInteger(next) || next <= cursor) break;
      cursor = next;
    }
  }));
  // In computer-wide mode the native store supplies history without asking
  // the host to register a workspace during a read-only listing.
  if (hostSocket && !computerAccess) await Promise.all(granted.filter((cwd) => workspace ? cwd === workspace : !livePaths.has(cwd)).map(async (cwd) => {
    const result = await localRequest(hostSocket, 'POST', '/catalog', { cwd, scoped: Boolean(workspace), refresh }).catch(() => undefined);
    if (!grants.has(cwd) || result?.status !== 200 || !Array.isArray(result.data.sessions)) return;
    for (const record of result.data.sessions) {
      const key = sessionKey({ ...record, cwd });
      if (!rows.has(key)) rows.set(key, { ...record, agent: sessionAgent(record), cwd, active: false });
    }
  }));
  for (const record of native) {
    const key = sessionKey(record);
    const liveRow = rows.get(key);
    if (!liveRow) rows.set(key, { ...record, agent: sessionAgent(record) });
    else if (!liveRow.modified && record.modified) liveRow.modified = record.modified;
  }
  const merged = [...rows.values()];
  // Drop sessions natively archived by providers whose archive semantics exclude them from listings.
  const dropArchives = new Map();
  await Promise.all(agentProviders.filter((p) => p.archiveBehavior === 'drop').map(async (provider) => {
    const ids = merged.filter(({ agent }) => agent === provider.id).map(({ id }) => id);
    if (ids.length) dropArchives.set(provider.id, await provider.archivedSessionIds(ids));
  }));
  return merged.filter(({ agent, id }) => {
    const archived = dropArchives.get(agent);
    return !archived || (!archived.has(id) && !archived.has(id.toLowerCase()));
  }).sort((left, right) =>
    Number(right.active) - Number(left.active) || (right.modified ?? '').localeCompare(left.modified ?? '') ||
    left.id.localeCompare(right.id)).slice(0, computerAccess || workspace ? undefined : 250);
}

async function hostContext() {
  const hosts = registry.hosts();
  if (hosts.length !== 1) return { ambiguous: hosts.length > 1, granted: [] };
  const { socket, health } = hosts[0];
  const profile = health.profile;
  const workspaceReply = health.workspaceLibrary === true
    ? await localRequest(socket, 'POST', '/workspaces', {}).catch(() => undefined) : undefined;
  const supportsWorkspaces = health.workspaceLibrary === true;
  const registered = workspaceReply?.status === 200 && Array.isArray(workspaceReply.data.workspaces)
    ? workspaceReply.data.workspaces.filter((row) => typeof row.cwd === 'string') : undefined;
  const removedPaths = new Set(Array.isArray(workspaceReply?.data?.removed) ? workspaceReply.data.removed : []);
  const registeredPaths = registered && new Set(registered.map(({ cwd }) => cwd));
  const granted = [];
  for (const [cwd, owner] of grants) {
    if (owner !== profile) continue;
    if (!supportsWorkspaces || registeredPaths?.has(cwd)) granted.push(cwd);
    else if (registeredPaths) grants.delete(cwd);
  }
  if (computerAccess && registeredPaths) granted.push(...registeredPaths);
  else if (computerAccess && !supportsWorkspaces) {
    const projects = await localRequest(socket, 'POST', '/projects', {}).catch(() => undefined);
    if (projects?.status === 200 && Array.isArray(projects.data.projects)) granted.push(...projects.data.projects);
  }
  const workspaces = registered?.filter(({ cwd }) => granted.includes(cwd)).map(({ cwd, name }) => ({ cwd, name }));
  return { socket, profile, granted: [...new Set(granted)], workspaces, removedPaths, revision: workspaceReply?.data?.revision,
    canRecallWorkspace: computerAccess && health.canRecallWorkspace === true,
    canCreateWorkspace: computerAccess && health.canCreateWorkspace === true,
    schedules: health.schedules === true,
    alerts: health.alerts === true,
    tasks: health.tasks === true,
    feed: health.feed === true,
    agents: Array.isArray(health.agents) ? health.agents : [{ id: 'pi', label: 'Pi', installed: true }] };
}

async function sharedWorkspace(cwd, live, granted) {
  if (granted.includes(cwd)) return true;
  const workers = live.filter(({ session }) => session.cwd === cwd);
  // A cache entry alone must not extend filesystem access past a worker's lifetime.
  return (await Promise.all(workers.map(async ({ socket, session }) => {
    const result = await localRequest(socket, 'GET', workerPath('/session', session, true),
      undefined, 700).catch(() => undefined);
    return result?.status === 200 && result.data.session?.id === session.id && result.data.session.cwd === cwd;
  }))).some(Boolean);
}

async function scheduleRequest(request, response, path) {
  const input = await body(request);
  if (!input || typeof input !== 'object') return error(response, 400, 'invalid_schedule');
  const context = await hostContext();
  if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
  if (!context.socket) return error(response, 409, 'desktop_handoff_required');
  if (!context.schedules) return error(response, 404, 'schedules_unsupported');
  let payload;
  if (path === '/schedules/sync') {
    const knownRuns = Array.isArray(input.knownRuns)
      ? input.knownRuns.filter((id) => typeof id === 'string' && /^[\w:-]{1,117}$/.test(id)).slice(0, 80) : [];
    const pendingManualRuns = Array.isArray(input.pendingManualRuns)
      ? input.pendingManualRuns.filter((id) => typeof id === 'string' && /^[\w:-]{1,117}$/.test(id)).slice(0, 100) : [];
    payload = { paths: context.granted, knownRuns, pendingManualRuns, includeJobs: input.includeJobs === true };
  } else {
    if (typeof input.cwd !== 'string' || !context.granted.includes(input.cwd)) {
      return error(response, 403, 'desktop_workspace_unshared');
    }
    if (path === '/schedules/result') {
      const { cwd, id, source, offset } = input;
      payload = { cwd, id, source, offset };
    } else {
      const { cwd, operation, id, name, prompt, kind, time, at, interval, catchUp, scheduleVersion, requestId, agent, source } = input;
      payload = { cwd, operation, id, name, prompt, kind, time, at, interval, catchUp, version: scheduleVersion, requestId, source, ...(agent !== undefined ? { agent } : {}) };
    }
    if (Buffer.byteLength(JSON.stringify(payload)) > 7900) return error(response, 400, 'invalid_schedule');
  }
  const result = await localRequest(context.socket, 'POST', path, payload).catch(() => undefined);
  if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
  if (!result) return error(response, 409, 'desktop_handoff_unconfirmed');
  return reply(response, result.status, result.data);
}

const workerIdentity = ({ socket, session }) => ({ id: session.id, pid: Number(/(?:^|\/)w-(\d+)-/.exec(socket)?.[1]) });

async function pendingInteraction(worker) {
  if (worker.session?.interactions === 'worker') {
    const path = workerPath('/pending', worker.session, true);
    const pending = await localRequest(worker.socket, 'GET', path, undefined, 700).catch(() => undefined);
    if (pending?.status === 200) return pending.data.interaction;
    return undefined;
  }
  let hosts = registry.hosts();
  if (hosts.length === 0) {
    await registry.sweep();
    hosts = registry.hosts();
  }
  if (hosts.length !== 1) return undefined;
  const pending = await localRequest(hosts[0].socket, 'POST', '/pending', workerIdentity(worker), 700).catch(() => undefined);
  if (pending?.status === 200) return pending.data.interaction;
}

async function runInbox(live, context, sessionId) {
  const visible = (row) => context.granted.includes(row.cwd) ||
    live.some(({ session }) => session.id === row.sessionId && session.cwd === row.cwd);
  const finished = readRuns(pairingProfile).filter((row) => visible(row) && (sessionId ? row.sessionId === sessionId : !row.scheduled));
  if (sessionId) return finished;
  const latestBySession = [];
  const seenSessions = new Set();
  for (const row of finished) {
    const key = row.sessionId ? `${row.cwd}\0${row.sessionId}` : row.id;
    if (seenSessions.has(key)) continue;
    seenSessions.add(key);
    latestBySession.push(row);
  }
  const pending = await Promise.all(live.slice(0, 32).map(async (worker) => {
    const interaction = await pendingInteraction(worker);
    if (!interaction || typeof interaction.id !== 'string') return;
    const session = worker.session;
    return { id: digest(JSON.stringify([session.id, interaction.id])).toString('hex'),
      sessionId: session.id, cwd: session.cwd, title: session.name, status: 'waiting',
      pendingId: interaction.id, finishedAt: interaction.requestedAt || Date.now() };
  }));
  return [...pending.filter(Boolean), ...latestBySession];
}

async function daemonAlerts(context) {
  if (!context.socket || !context.alerts) return [];
  const reply = await localRequest(context.socket, 'POST', '/alerts/sync', {
    paths: context.granted
  }, 1500).catch(() => undefined);
  const list = reply?.status === 200 && Array.isArray(reply.data?.alerts) ? reply.data.alerts : [];
  return list.map((alert) => ({
    id: alert.id,
    sessionId: '',
    cwd: alert.cwd || '',
    title: alert.title,
    ...(alert.body ? { body: alert.body } : {}),
    ...(alert.source ? { source: alert.source } : {}),
    ...(alert.severity ? { severity: alert.severity } : {}),
    ...(alert.suggestedPrompt ? { suggestedPrompt: alert.suggestedPrompt } : {}),
    ...(Array.isArray(alert.artifacts) && alert.artifacts.length ? { artifacts: alert.artifacts } : {}),
    status: 'alert',
    finishedAt: alert.createdAt,
  }));
}

async function syncAgentRunsToFeed(context, rows) {
  if (!context.socket || !context.feed || !Array.isArray(rows) || rows.length === 0) return;
  const now = Date.now();
  const recentPushCutoff = now - 60 * 60 * 1000;
  const backfillCutoff = now - 14 * 24 * 60 * 60 * 1000;
  for (const row of rows.slice(0, 30)) {
    if (!row.id || bridgedAgentRuns.has(row.id) || (row.finishedAt ?? 0) < backfillCutoff) continue;
    if (typeof row.cwd === 'string' && row.cwd.includes('/pigo-contract-')) continue;
    bridgedAgentRuns.add(row.id);
    if (bridgedAgentRuns.size > 400) {
      const oldest = bridgedAgentRuns.values().next().value;
      bridgedAgentRuns.delete(oldest);
    }
    const fullText = readRunFullText(pairingProfile, row);
    const card = bridgeAgentRunToCard(fullText ? { ...row, output: fullText } : row);
    if ((row.finishedAt ?? 0) < recentPushCutoff) card.silent_backfill = true;
    await localRequest(context.socket, 'POST', '/feed/push', card, 2000).catch(() => {});
  }
}

async function pollRunPush() {
  const paired = bearer;
  const identity = paired?.toString('hex');
  if (!identity || (!runPush.subscription(identity) && !runPush.relay) || pollingPush) return;
  pollingPush = true;
  try {
    const context = await hostContext();
    const rows = await runInbox(registry.workers(), context);
    if (context.socket && context.feed) {
      await syncAgentRunsToFeed(context, rows);
      const feedReply = await localRequest(context.socket, 'POST', '/feed/pending-push', {
        since: Date.now() - 60 * 60 * 1000
      }, 2000).catch(() => undefined);
      const feedEvents = feedReply?.status === 200 && Array.isArray(feedReply.data?.events)
        ? feedReply.data.events : [];
      const stillPaired = () => bearer === paired && !closing;
      void runPush.deliverFeishu(feedEvents, identity, stillPaired).catch(() => {
        console.warn('[PiGoPush] Feishu delivery state unavailable');
      });
      await runPush.deliver(feedEvents, identity, stillPaired);
      return;
    }
    const alerts = await daemonAlerts(context);
    rows.push(...alerts);
    if (context.schedules && context.granted.length) {
      const reply = await localRequest(context.socket, 'POST', '/schedules/sync', {
        paths: context.granted, knownRuns: [], includeJobs: false
      }).catch(() => undefined);
      for (const run of reply?.data?.runs ?? []) {
        if (['succeeded', 'failed', 'interrupted'].includes(run.status)) {
          rows.push({ id: digest(run.id).toString('hex'), sessionId: run.sessionId, finishedAt: run.finishedAt,
            status: run.status === 'succeeded' ? 'completed' : 'failed', scheduled: true,
            name: run.name, summary: run.summary });
        }
      }
    }
    const stillPaired = () => bearer === paired && !closing;
    void runPush.deliverFeishu(rows, identity, stillPaired).catch(() => {
      console.warn('[PiGoPush] Feishu delivery state unavailable');
    });
    await runPush.deliver(rows, identity, stillPaired);
  } catch { /* The application can still recover its inbox over the bridge. */ }
  finally { pollingPush = false; }
}

async function replyOpen(request, response, worker, includeHistory, selectTarget = true) {
  if (selectTarget) select(worker);
  else metadata.visit(worker.session);
  const opened = { session: worker.session };
  if (!includeHistory) return reply(response, 200, opened);
  const version = selectionVersion;
  const path = workerPath('/session/snapshot?history=1', worker.session, true);
  const [snapshot, interaction] = await Promise.all([
    localRequest(worker.socket, 'GET', path, undefined, 2500).catch(() => undefined),
    pendingInteraction(worker).catch(() => undefined),
  ]);
  if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
  if (selectTarget && version !== selectionVersion) return error(response, 409, 'session_changed');
  const chat = snapshot?.data;
  // Older workers may return only the live snapshot. The client can then fetch history separately.
  if (snapshot?.status !== 200 || !Array.isArray(chat.messages) || !chat.cursor) return reply(response, 200, opened);
  if (!chat.session || !matchesSession(chat.session, { ...worker.session, agent: sessionAgent(worker.session) }) ||
      chat.cursor.sessionId !== worker.session.id) return error(response, 409, 'session_changed');
  chat.interaction = interaction;
  return reply(response, 200, chat);
}

function enqueueDaemonHandoff(fn) {
  const queued = handoffQueue.then(fn, fn);
  handoffQueue = queued.then(() => {}, () => {});
  return queued;
}

function startBackgroundWarmup(row, context, agent, selectTarget) {
  const entry = { id: row.id, cwd: row.cwd, agent: agent ?? sessionAgent(row), promise: undefined };
  const key = sessionKey(entry);
  const existing = warmingSessions.get(key);
  if (existing) return existing;
  entry.promise = enqueueDaemonHandoff(async () => {
    const t0 = performance.now();
    try {
      if (closing || !bearer || !context.socket) return { error: 'desktop_handoff_required' };
      const already = registry.workers().filter(({ session }) => matchesSession(session, entry));
      if (already.length === 1) {
        if (selectTarget && selected && matchesSession(selected, entry) && !selected.socket) select(already[0]);
        return { worker: already[0] };
      }
      const payload = agent ? { cwd: row.cwd, id: row.id, agent } : { cwd: row.cwd, id: row.id };
      const result = await localRequest(context.socket, 'POST', '/open', payload, 12000).catch(() => undefined);
      if (closing || !bearer) return { error: 'unpaired' };
      if (!result || result.status !== 200 || typeof result.data?.id !== 'string' || result.data.id !== row.id) {
        return { error: result?.data?.error ?? 'desktop_handoff_failed' };
      }
      const expected = realpathSync(row.cwd);
      const isTarget = ({ session }) => {
        try { return session.id === row.id && sessionAgent(session) === entry.agent && realpathSync(session.cwd) === expected; }
        catch { return false; }
      };
      if (typeof result.data.socket === 'string') {
        await registry.refreshSocket(result.data.socket);
      }
      await registry.waitForWorker(isTarget, 2500);
      const available = registry.workers().filter(isTarget);
      if (available.length !== 1) return { error: available.length ? 'session_occupied' : 'desktop_share_failed' };
      if (selectTarget && selected && matchesSession(selected, entry) && !selected.socket) {
        select(available[0]);
      }
      logTiming('warmup.ready', t0, `agent=${agent ?? 'pi'}`);
      return { worker: available[0] };
    } catch {
      return { error: 'desktop_handoff_failed' };
    } finally {
      if (warmingSessions.get(key) === entry) warmingSessions.delete(key);
    }
  });
  warmingSessions.set(key, entry);
  return entry;
}

async function nativeHandoff(request, response, route, cwd, id, context, hasLiveProject, includeHistory = false, fork, agent, selectTarget = true) {
  if (handoffPending) return error(response, 409, 'desktop_busy');
  handoffPending = true;
  try {
    if (context.ambiguous) return error(response, 409, 'desktop_host_ambiguous');
    if (!context.socket) return error(response, 409, 'desktop_handoff_required');
    if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    if (!computerAccess && !hasLiveProject && !context.granted.includes(cwd)) {
      return error(response, 403, 'desktop_workspace_unshared');
    }
    if (fork) {
      if (fork.version !== selectionVersion) return error(response, 409, 'session_changed');
      const { worker, messageId } = fork;
      const branch = await localRequest(worker.socket, 'POST', workerPath('/fork', worker.session, true),
        { id: worker.session.id, messageId }).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (fork.version !== selectionVersion) return error(response, 409, 'session_changed');
      if (!branch) return error(response, 409, 'session_unavailable');
      if (branch.status !== 200) return reply(response, branch.status, branch.data);
      id = branch.data.id;
      agent = branch.data.agent ?? worker.session.agent;
      if (typeof id !== 'string' || id === worker.session.id) return error(response, 409, 'session_changed');
    }
    if (route === '/new' && agent && !context.agents?.some((entry) => entry.id === agent && entry.installed !== false)) {
      return error(response, 409, 'desktop_agent_unavailable');
    }
    const tDaemon = performance.now();
    const payload = agent ? { cwd, id, agent } : { cwd, id };
    const result = await enqueueDaemonHandoff(() =>
      localRequest(context.socket, 'POST', route, payload, 12000).catch(() => undefined));
    logTiming(`handoff.daemon(${route})`, tDaemon, `agent=${agent ?? 'auto'}`);
    if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    if (!result) return error(response, 409, 'desktop_handoff_unconfirmed');
    if (result.status !== 200) return error(response, result.status, result.data.error ?? 'desktop_handoff_failed');
    if (typeof result.data.id !== 'string' || (id !== undefined && result.data.id !== id)) return error(response, 409, 'session_changed');
    const expectedAgent = agent ?? (route === '/new' ? 'pi' : result.data.agent);
    if (expectedAgent && result.data.agent !== undefined && result.data.agent !== expectedAgent) {
      return error(response, 409, 'desktop_agent_mismatch');
    }
    const expected = realpathSync(cwd);
    const isTarget = ({ session }) => {
      try {
        return (!expectedAgent || sessionAgent(session) === expectedAgent) &&
          session.id === result.data.id && realpathSync(session.cwd) === expected;
      } catch { return false; }
    };
    const tWait = performance.now();
    if (typeof result.data.socket === 'string') {
      await registry.refreshSocket(result.data.socket);
    }
    await registry.waitForWorker(isTarget, 2500);
    logTiming('handoff.waitForWorker', tWait);
    const available = registry.workers().filter(isTarget);
    if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    if (available.length !== 1) return error(response, 409, available.length ? 'session_occupied' : 'desktop_share_failed');
    const tReply = performance.now();
    const replied = await replyOpen(request, response, available[0], includeHistory, selectTarget);
    logTiming('handoff.replyOpen', tReply);
    return replied;
  } finally { handoffPending = false; }
}

const publicHandler = async (request, response) => {
  try {
    const authenticated = matches(request.headers.authorization, bearer);
    if (remote && !authenticated) response.setHeader('Connection', 'close');
    if (request.headers.host !== address || request.headers.origin !== undefined ||
      (lan && !privateIPv4(request.socket.remoteAddress)) ||
      (tailscale && !tailscaleIPv4(request.socket.remoteAddress))) return error(response, 403, 'invalid_source');
    const path = (request.url ?? '').split('?')[0];
    const route = `${request.method} ${path}`;
    if (!remote && route === 'GET /health') return reply(response, 200, { protocol: 'pi-go-bridge/1' });
    if (route === 'POST /pair') {
      if (remote && !acceptRemoteRequest(response)) return;
      const activePairing = tickets.current;
      if (remote && (!activePairing || activePairing.expiresAt <= Date.now())) return error(response, 401, 'invalid_ticket');
      const input = await body(request, remote ? 1024 : undefined);
      if (remote && tickets.current?.expiresAt <= Date.now()) clearTicket();
      const currentPairing = tickets.current;
      if (!matches(input.ticket, currentPairing?.ticket) && !matches(input.ticket, currentPairing?.code)) {
        if (currentPairing && ++currentPairing.attempts >= 5) clearTicket();
        return error(response, 401, 'invalid_ticket');
      }
      const token = randomBytes(32).toString('hex');
      const nextBearer = digest(`Bearer ${token}`);
      try { savePairing(nextBearer); }
      catch { return error(response, 500, 'pairing_state_unavailable'); }
      clearTicket();
      bearer = nextBearer;
      await registry.enableSharing();
      await registry.sweep();
      lastSeen = Date.now();
      selected = undefined;
      chosen = false;
      selectionVersion += 1;
      for (const client of streams) remote ? client.response.destroy() : client.upstream?.destroy();
      return reply(response, 200, tls ? { token, ca: tls.cert, pin: tls.pin } : { token });
    }
    if (!authenticated) return error(response, 401, 'unpaired');
    if (remote && !acceptRemoteRequest(response)) return;
    lastSeen = Date.now();
    if (route === 'GET /health') return reply(response, 200, { protocol: 'pi-go-bridge/1' });
    if (route === 'POST /runs/push') {
      const input = await body(request, 64 * 1024);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const [status, result] = runPush.register(bearer.toString('hex'), input);
      return reply(response, status, result);
    }
    if (path === '/api/feed' || path.startsWith('/api/feed/')) {
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!context.socket) return error(response, 409, 'desktop_handoff_required');
      if (!context.feed) return error(response, 404, 'feed_unsupported');
      if (route === 'GET /api/feed') {
        const params = new URL(request.url ?? '/', 'http://pi-go').searchParams;
        const channelParam = params.get('channel') ?? 'all';
        if (channelParam === 'all' || channelParam === 'agent' || channelParam === 'daily') {
          const rows = await runInbox(registry.workers(), context).catch(() => []);
          await syncAgentRunsToFeed(context, rows);
        }
        const result = await localRequest(context.socket, 'POST', '/feed/list', {
          channel: channelParam,
          unread_only: params.get('unread_only') ?? '',
          read_only: params.get('read_only') ?? '',
          starred: params.get('starred') ?? '',
          cursor: params.get('cursor') ?? '',
          limit: params.get('limit') ?? '20',
          include_markdown: params.get('include_markdown') ?? '',
        }, 4000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      if (route === 'POST /api/feed/trend') {
        const input = await body(request, 2048);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        const result = await localRequest(context.socket, 'POST', '/feed/trend', input, 4000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      if (route === 'POST /api/feed/push') {
        const input = await body(request, 256 * 1024);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        const result = await localRequest(context.socket, 'POST', '/feed/push', input, 4000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        if (!result) return error(response, 409, 'desktop_handoff_unconfirmed');
        if (result.status === 200 && result.data?.pushed === true) void pollRunPush();
        return reply(response, result.status, result.data);
      }
      if (route === 'POST /api/feed/read-all') {
        const input = request.headers['content-type'] === 'application/json' ? await body(request, 2048) : {};
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        const result = await localRequest(context.socket, 'POST', '/feed/read-all', {
          channel: input?.channel ?? 'all',
        }, 3000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      const imageMatch = request.method === 'GET' ? /^\/api\/feed\/(card_[a-f0-9]{16,48})\/image\/(\d+)$/.exec(path) : null;
      if (imageMatch) {
        const [, id, index] = imageMatch;
        const result = await localRequest(context.socket, 'POST', '/feed/image', { id, index: Number(index) }, 3000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        if (!result) return error(response, 409, 'desktop_handoff_unconfirmed');
        if (result.status !== 200) return reply(response, result.status, result.data);
        response.writeHead(200, {
          'Content-Type': result.data.contentType,
          'Content-Length': result.data.size,
          'Cache-Control': 'private, max-age=300',
        });
        await pipeline(createReadStream(result.data.path), response);
        return;
      }
      const detailMatch = request.method === 'GET' ? /^\/api\/feed\/(card_[a-f0-9]{16,48})$/.exec(path) : null;
      if (detailMatch) {
        const result = await localRequest(context.socket, 'POST', '/feed/detail', { id: detailMatch[1] }, 3000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      const deleteMatch = request.method === 'DELETE' ? /^\/api\/feed\/(card_[a-f0-9]{16,48})$/.exec(path) : null;
      if (deleteMatch) {
        const result = await localRequest(context.socket, 'POST', '/feed/delete', { id: deleteMatch[1] }, 3000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      const actionMatch = request.method === 'POST' ? /^\/api\/feed\/(card_[a-f0-9]{16,48})\/(read|star|action|delete)$/.exec(path) : null;
      if (actionMatch) {
        const [, id, op] = actionMatch;
        const input = request.headers['content-type'] === 'application/json' ? await body(request, 16384) : {};
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        const result = await localRequest(context.socket, 'POST', `/feed/${op}`, { ...input, id }, 4000).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
      }
      return error(response, 404, 'not_found');
    }
    if (route === 'GET /runs/inbox' || route === 'GET /runs/results' || route === 'GET /runs/diff' || route === 'GET /runs/text') {
      const params = new URL(request.url ?? '/', 'http://pi-go').searchParams;
      const sessionId = params.get('session');
      if (route !== 'GET /runs/inbox' && (!sessionId || !/^[\w.-]{1,200}$/.test(sessionId))) {
        return error(response, 400, 'invalid_session');
      }
      const context = await hostContext();
      const rows = await runInbox(registry.workers(), context, route === 'GET /runs/inbox' ? undefined : sessionId);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (route === 'GET /runs/diff') {
        const run = rows.find(({ id }) => id === params.get('run'));
        const file = params.get('path');
        if (!run || !run.files?.some(({ path, diff }) => path === file && diff)) return error(response, 404, 'diff_not_found');
        const text = readRunPatch(pairingProfile, run, file);
        return text === undefined ? error(response, 404, 'diff_not_found') : reply(response, 200, { text });
      }
      if (route === 'GET /runs/text') {
        const run = rows.find(({ id }) => id === params.get('run'));
        if (!run) return error(response, 404, 'run_text_not_found');
        const [status, result] = readRunTextPage(pairingProfile, run, params.get('offset') ?? '0');
        return reply(response, status, result);
      }
      if (route === 'GET /runs/inbox') {
        const alerts = await daemonAlerts(context);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        const combined = [...rows.map(({ files, checks, screenshots, ...row }) => row), ...alerts]
          .sort((a, b) => Number(b.status === 'waiting') - Number(a.status === 'waiting') || (b.finishedAt ?? 0) - (a.finishedAt ?? 0));
        return reply(response, 200, { runEvents: combined.slice(0, 80),
          pushAvailable: Boolean(runPush.account), ...(runPush.lastError ? { pushError: runPush.lastError } : {}) });
      }
      return reply(response, 200, { runEvents: rows.slice(0, 50) });
    }
    if (route === 'POST /alerts/delete') {
      const input = await body(request, 2048);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const context = await hostContext();
      if (!context.socket || !context.alerts) return reply(response, 200, { deleted: false });
      const result = await localRequest(context.socket, 'POST', '/alerts/delete', {
        id: input?.id, paths: context.granted
      }).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
    }
    if (route === 'POST /schedules/sync' || route === 'POST /schedules/update' || route === 'POST /schedules/result') {
      return await scheduleRequest(request, response, path);
    }
    if (route === 'POST /tasks/sync' || route === 'POST /tasks/commit' || route === 'POST /tasks/commit-v2' || route === 'POST /tasks/update' || route === 'POST /tasks/delete') {
      const input = await body(request, path.startsWith('/tasks/commit') ? 256 * 1024 : 16384);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const context = await hostContext();
      if (!context.socket) return error(response, 409, 'desktop_handoff_required');
      if (!context.tasks) return error(response, 404, 'tasks_unsupported');
      const payload = { ...(input && typeof input === 'object' ? input : {}), paths: context.granted };
      if (path !== '/tasks/sync' && !context.granted.includes(payload.cwd)) {
        return error(response, 403, 'workspace_not_allowed');
      }
      const result = await localRequest(context.socket, 'POST', path, payload, 5000).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
    }
    if (route === 'GET /workspace-candidates' || route === 'POST /recall-workspace') {
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!computerAccess) return error(response, 403, 'computer_access_required');
      const input = request.method === 'POST' ? await body(request) : {};
      if (request.method === 'POST' && typeof input?.cwd !== 'string') return error(response, 400, 'invalid_target');
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!context.socket || !context.canRecallWorkspace) return error(response, 409, 'workspace_recall_unsupported');
      const result = await localRequest(context.socket, 'POST', path, input, 12000).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      return result ? reply(response, result.status, result.data) : error(response, 409, 'desktop_handoff_unconfirmed');
    }
    if (!['GET /session', 'GET /session/snapshot', 'GET /chat', 'GET /history', 'GET /tool-detail', 'GET /message-image', 'GET /message-text', 'GET /sessions', 'GET /sessions/status', 'GET /models', 'GET /commands', 'GET /events', 'GET /files/download', 'POST /open', 'POST /session/open', 'POST /new', 'POST /fork', 'POST /regenerate', 'POST /prompt', 'POST /upload', 'POST /phone-screen', 'POST /abort', 'POST /answer', 'POST /receipt', 'POST /model', 'POST /rename', 'POST /session-meta', 'POST /create-workspace', 'POST /close-workspace', 'POST /files/list', 'POST /files/actions', 'POST /files/read', 'POST /files/save'].includes(route)) return error(response, 404, 'not_found');
    const paneParams = new URL(request.url ?? '/', 'http://pi-go').searchParams;
    const paneId = paneParams.get('pane');
    const paneCwd = paneParams.get('paneCwd');
    const paneAgent = paneParams.get('paneAgent');
    const target = paneId && paneCwd && paneAgent !== '' ? { id: paneId, cwd: paneCwd, agent: paneAgent ?? undefined } : undefined;
    if ((paneId !== null || paneCwd !== null || paneAgent !== null) && (!target || !paneRoutes.has(route))) {
      return error(response, 400, 'invalid_target');
    }
    if (route === 'POST /phone-screen' && (!target || target.agent !== 'pi')) {
      return error(response, 400, 'invalid_target');
    }
    if (route === 'GET /events') {
      if (streams.size >= 12) return error(response, 429, 'too_many_streams');
      request.socket.setTimeout(0);
      response.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store', 'Connection': 'keep-alive' });
      const sequenced = new URL(request.url ?? '/', 'http://pi-go').searchParams.get('sync') === '2';
      const client = { response, sequenced, target, closed: false, session: undefined, upstream: undefined };
      streams.add(client);
      response.on('close', () => { client.closed = true; streams.delete(client); client.upstream?.destroy(); });
      void pumpEvents(client, request.headers.authorization);
      return;
    }
    if (route === 'GET /files/download') {
      // The phone pulls files the agent produced ("send me this file"), so the
      // response is raw bytes instead of the JSON every other route replies with.
      const parameters = new URL(request.url ?? '/', 'http://pi-go').searchParams;
      const cwd = parameters.get('cwd') ?? '';
      const path = parameters.get('path') ?? '';
      const live = registry.workers();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const shared = await sharedWorkspace(cwd, live, context.granted);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!shared) return error(response, 403, 'desktop_workspace_unshared');
      try {
        let file;
        try { file = openWorkspaceDownload(cwd, path); }
        catch (cause) {
          if (cause.code !== 'ENOENT' || path.includes('/') || parameters.get('lookup') !== 'name') throw cause;
          const match = await findWorkspaceFileByName(cwd, path);
          if (response.destroyed) return;
          if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
          file = openWorkspaceDownload(cwd, match);
        }
        const { size, stream } = file;
        response.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store', 'Content-Length': size });
        if (!stream) return response.end();
        await pipeline(stream, response);
        return;
      } catch (cause) {
        if (response.headersSent || response.destroyed) return response.destroy();
        const code = cause.code === 'ENOENT' ? 'file_not_found' : cause.code === 'EACCES' || cause.code === 'EPERM' || cause.code === 'ELOOP' ? 'path_forbidden' : cause.message;
        const status = { invalid_path: 400, path_forbidden: 403, file_not_found: 404, file_too_large: 413, not_file: 400,
          ambiguous_file_name: 409, file_lookup_limit: 422 }[code];
        if (status) return error(response, status, code);
        throw cause;
      }
    }
    if (route === 'POST /upload') {
      if (request.headers['content-type'] !== 'application/octet-stream') return error(response, 400, 'invalid_content_type');
      const parameters = new URL(request.url ?? '/', 'http://pi-go').searchParams;
      const kind = parameters.get('kind');
      const name = safeAttachmentName(parameters.get('name') ?? '');
      if ((kind !== 'image' && kind !== 'file') || !name) return error(response, 400, 'invalid_attachment');
      let live = registry.workers();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      let current = target ? paneWorker(live, target) : selectionFor(live);
      if (!current) {
        const warm = warmingFor(target ?? selected);
        if (warm) {
          await warm.promise;
          if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
          live = registry.workers();
          current = target ? paneWorker(live, target) : selectionFor(live);
        }
      }
      if (!current) return error(response, 409, 'session_unavailable');
      if (!target && live.filter(({ session }) => matchesSession(session, selected)).length !== 1) return error(response, 409, 'session_occupied');
      const bytes = await rawBody(request, kind === 'image' ? maxImageBytes : maxFileBytes);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const result = await localUpload(current.socket, workerPath(request.url ?? '/upload', current.session, true), bytes).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!result) return error(response, 409, 'session_unavailable');
      return reply(response, result.status, result.data);
    }
    const input = request.method === 'POST' ? await body(request, route === 'POST /prompt' || route === 'POST /phone-screen' ? maxPromptBody :
      route === 'POST /files/save' ? 512 * 1024 : undefined) : undefined;
    if (route === 'POST /create-workspace') {
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!computerAccess) return error(response, 403, 'computer_access_required');
      if (typeof input.name !== 'string') return error(response, 400, 'invalid_workspace_name');
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (context.ambiguous) return error(response, 409, 'desktop_host_ambiguous');
      if (!context.socket || !context.canCreateWorkspace) return error(response, 409, 'desktop_workspace_creation_unsupported');
      const result = await localRequest(context.socket, 'POST', '/create-workspace', { name: input.name }, 12000).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!result) return error(response, 409, 'desktop_handoff_unconfirmed');
      return reply(response, result.status, result.data);
    }
    const openingSession = route === 'POST /open' || route === 'POST /session/open';
    const live = registry.workers();
    if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    const detached = route === 'POST /session/open';
    const current = target ? paneWorker(live, target) : detached ? undefined : selectionFor(live);
    if (path.startsWith('/files/')) {
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const shared = typeof input.cwd === 'string' && await sharedWorkspace(input.cwd, live, context.granted);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!shared) return error(response, 403, 'desktop_workspace_unshared');
      try {
        if (path === '/files/list') return reply(response, 200, listFiles(input.cwd, input.path, input.cursor));
        if (path === '/files/actions') return reply(response, 200, readWorkspaceActions(input.cwd));
        if (path === '/files/save') return reply(response, 200, saveFile(input.cwd, input.path, input.text, input.version));
        try { return reply(response, 200, previewFile(input.cwd, input.path)); }
        catch (cause) {
          if (cause.code !== 'ENOENT' || input.lookup !== 'name' || input.path.includes('/')) throw cause;
          const match = await findWorkspaceFileByName(input.cwd, input.path);
          if (response.destroyed) return;
          if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
          return reply(response, 200, previewFile(input.cwd, match));
        }
      } catch (cause) {
        const code = cause.code === 'ENOENT' ? 'file_not_found' : cause.code === 'EACCES' || cause.code === 'EPERM' || cause.code === 'ELOOP' ? 'path_forbidden' : cause.message;
        const status = { invalid_path: 400, invalid_file: 400, path_forbidden: 403, file_not_found: 404,
          file_conflict: 409, file_too_large: 413, not_text_file: 415, not_directory: 400,
          ambiguous_file_name: 409, file_lookup_limit: 422 }[code];
        if (status) return error(response, status, code);
        throw cause;
      }
    }
    if (route === 'POST /session-meta') {
      if (typeof input.id !== 'string' || typeof input.cwd !== 'string' || !Number.isSafeInteger(input.revision) || input.revision < 0 ||
        (input.pinned !== undefined && typeof input.pinned !== 'boolean') ||
        (input.archived !== undefined && typeof input.archived !== 'boolean') ||
        (input.pinned === undefined && input.archived === undefined)) return error(response, 400, 'invalid_metadata');
      const context = await hostContext();
      const candidates = (await catalog(live, context.socket, context.granted)).filter((row) => matchesSession(row, input));
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (candidates.length > 1) return error(response, 409, 'session_occupied');
      const [row] = candidates;
      if (!row) return error(response, 404, 'session_not_found');
      const patch = {};
      if (input.pinned !== undefined) patch.pinned = input.pinned;
      if (input.archived !== undefined) patch.archived = input.archived;
      try { return reply(response, 200, { metadata: metadata.update(row, patch, input.revision) }); }
      catch (cause) { if (cause.message === 'metadata_conflict') return error(response, 409, 'metadata_conflict'); throw cause; }
    }
    if (route === 'GET /sessions/status') {
      const running = [];
      const seen = new Set();
      const idle = new Set();
      for (const { session, socket } of live) {
        if (session.idle === true && session.queued !== true) idle.add(session.id);
        if ((session.idle === false || session.queued === true) && !seen.has(session.id)) {
          seen.add(session.id);
          running.push({ id: session.id, name: session.name, cwd: session.cwd,
            started: !!session.runId || session.queued === true,
            state: session.idle === false ? 'streaming' : 'queued',
            worker: { socket, session },
            pid: Number(/(?:^|\/)w-(\d+)-/.exec(socket)?.[1]) });
        }
      }
      if (running.length) {
        await Promise.all(running.map(async (row) => {
          const interaction = await pendingInteraction(row.worker);
          if (interaction) row.state = 'waiting';
        }));
      }
      for (const row of running) { delete row.pid; delete row.worker; }
      return reply(response, 200, { runningSessionIds: [...seen], runningSessions: running,
        idleSessionIds: [...idle].filter((id) => !seen.has(id)) });
    }
    if (route === 'GET /sessions') {
      const parameters = new URL(request.url ?? '/', 'http://pi-go').searchParams;
      const scope = parameters.get('scope');
      if (scope !== null && !['workspaces', 'workspace', 'filtered'].includes(scope)) return error(response, 400, 'invalid_scope');
      const query = (parameters.get('query') ?? '').trim().toLowerCase().slice(0, 100);
      const cursor = Number(parameters.get('cursor') ?? '0');
      const limit = Math.min(Math.max(Math.floor(Number(parameters.get('limit') ?? '50') || 50), 1), 100);
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const view = parameters.get('view') ?? 'all';
      if (!['all', 'archived', 'pinned', 'recent'].includes(view)) return error(response, 400, 'invalid_view');
      if (scope === 'filtered' && view === 'all') return error(response, 400, 'invalid_view');
      if (scope === 'workspaces' && computerAccess) {
        // Start warming history before waiting for worker discovery, so a tab
        // switch or workspace expansion can reuse more of the scan.
        void computerSessions(context.revision).catch(() => {});
      }
      let sessionLive = live;
      if (parameters.get('refresh') === '1' || context.revision !== lastCatalogRevision) {
        lastCatalogRevision = context.revision;
        await registry.sweep();
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        sessionLive = registry.workers();
      }
      const catalogInfo = {
        current: current?.session,
        desktopHandoff: Boolean(context.socket), canRecallWorkspace: context.canRecallWorkspace === true, canCreateWorkspace: context.canCreateWorkspace === true,
        workspaces: context.workspaces,
        agents: context.agents,
        projects: scope === null ? [...new Set([...sessionLive.map(({ session }) => session.cwd).filter((cwd) => !context.removedPaths?.has(cwd)), ...context.granted])].sort()
          : (context.workspaces ?? []).map(({ cwd }) => cwd),
      };
      if (scope === 'workspaces') return reply(response, 200, { ...catalogInfo, sessions: [] });
      const cwd = scope === 'workspace' ? parameters.get('cwd') : undefined;
      if (scope === 'workspace' && !catalogInfo.projects.includes(cwd)) return error(response, 403, 'desktop_workspace_unshared');
      const merged = await catalog(sessionLive, context.socket, context.granted, true, context.revision, cwd, parameters.get('refresh') === '1');
      // Read native archive flags after merging so cached rows and live workers respect desktop changes.
      const markedArchives = new Map();
      await Promise.all(agentProviders.filter((p) => p.archiveBehavior === 'mark').map(async (provider) => {
        const ids = merged.filter(({ agent }) => agent === provider.id).map(({ id }) => id);
        if (ids.length) markedArchives.set(provider.id, await provider.archivedSessionIds(ids));
      }));
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      const decorated = merged.map((row) => {
        const local = metadata.get(row);
        if (markedArchives.get(row.agent)?.has(row.id)) return { ...row, ...local, archived: true, nativeArchived: true };
        return { ...row, ...local };
      });
      const visible = decorated.filter((row) => view === 'archived' ? row.archived :
        !row.archived && (view === 'pinned' ? row.pinned : view === 'recent' ? !!recentActivity(row) : true));
      if (scope === 'workspace' && view === 'all') {
        visible.sort((left, right) => (right.modified ?? right.lastVisited ?? '').localeCompare(left.modified ?? left.lastVisited ?? '') ||
          left.id.localeCompare(right.id));
      } else if (view === 'recent') {
        visible.sort((left, right) => recentActivity(right).localeCompare(recentActivity(left)) || left.id.localeCompare(right.id));
      }
      const filtered = query ? visible.filter((row) =>
        `${row.name ?? ''} ${row.id} ${row.cwd ?? ''}`.toLowerCase().includes(query)) : visible;
      const start = Number.isInteger(cursor) && cursor >= 0 ? Math.min(cursor, filtered.length) : 0;
      return reply(response, 200, { ...catalogInfo, sessions: filtered.slice(start, start + limit),
        total: filtered.length, nextCursor: start + limit < filtered.length ? start + limit : undefined });
    }
    if (openingSession) {
      const tOpen = performance.now();
      if (handoffPending) return error(response, 409, 'desktop_busy');
      // Legacy /open accepted an advisory cwd; explicit agent and detached opens use it for routing.
      const cwd = detached || input.agent !== undefined ? input.cwd : undefined;
      if (typeof input.id !== 'string' || (cwd !== undefined && (typeof cwd !== 'string' || !cwd)) ||
          (input.agent !== undefined && (typeof input.agent !== 'string' || !input.agent))) return error(response, 400, 'invalid_session');
      const openTarget = { id: input.id, cwd, agent: input.agent };
      const includeHistory = input.history === true;
      const allowFastSnapshot = includeHistory && (detached || input.fast === true);
      let currentLive = live;
      let targets = currentLive.filter(({ session }) => matchesSession(session, openTarget));
      if (targets.length === 0) {
        const activeWarm = warmingFor(openTarget);
        if (activeWarm && !allowFastSnapshot) {
          await activeWarm.promise;
          if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
          currentLive = registry.workers();
          targets = currentLive.filter(({ session }) => matchesSession(session, openTarget));
        }
      }
      if (targets.length === 0) {
        // Overlap local sweep with hostContext + native lookup so cold opens
        // don't pay a serial sweep cost while still catching just-shared CLI workers.
        const tLookup = performance.now();
        const [, context, native] = await Promise.all([
          registry.sweep(),
          hostContext(),
          computerAccess ? findComputerSessions(openTarget) : [],
        ]);
        logTiming('open.sweep+lookup', tLookup);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        currentLive = registry.workers();
        targets = currentLive.filter(({ session }) => matchesSession(session, openTarget));
        if (targets.length === 0) {
          const candidates = native.length ? native : (await catalog(currentLive, context.socket, context.granted, false))
            .filter((row) => matchesSession(row, openTarget));
          if (candidates.length > 1) return error(response, 409, 'session_occupied');
          const [row] = candidates;
          if (!row) return error(response, 409, 'desktop_handoff_required');
          const hasLiveProject = currentLive.some(({ session }) => session.cwd === row.cwd);
          const resolvedAgent = input.agent ?? row.agent;
          if (allowFastSnapshot && !context.ambiguous && context.socket &&
              (computerAccess || hasLiveProject || context.granted.includes(row.cwd))) {
            const tCold = performance.now();
            const cold = await readColdSnapshot({ ...row, agent: resolvedAgent }).catch(() => undefined);
            logTiming('open.coldSnapshot', tCold, `agent=${resolvedAgent ?? 'pi'} hit=${Boolean(cold)}`);
            if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
            if (cold) {
              metadata.visit(cold.session);
              if (!detached) {
                chosen = true;
                selected = { socket: undefined, id: row.id, cwd: row.cwd, agent: resolvedAgent };
                selectionVersion += 1;
              }
              startBackgroundWarmup(row, context, resolvedAgent, !detached);
              logTiming('open.total(cold-fast)', tOpen, `agent=${resolvedAgent ?? 'pi'}`);
              return reply(response, 200, cold);
            }
          }
          const res = await nativeHandoff(request, response, '/open', row.cwd, row.id, context,
            hasLiveProject, includeHistory, undefined, resolvedAgent, !detached);
          logTiming('open.total(cold)', tOpen, `agent=${resolvedAgent ?? 'pi'}`);
          return res;
        }
      }
      if (targets.length !== 1) return error(response, 409, 'session_occupied');
      const res = await replyOpen(request, response, targets[0], includeHistory, !detached);
      logTiming('open.total(warm)', tOpen);
      return res;
    }
    if (route === 'POST /new') {
      const context = await hostContext();
      if (typeof input.cwd !== 'string' || (!live.some(({ session }) => session.cwd === input.cwd) && !context.granted.includes(input.cwd))) return error(response, 403, 'desktop_workspace_unshared');
      return await nativeHandoff(request, response, '/new', input.cwd, undefined, context, live.some(({ session }) => session.cwd === input.cwd), input.history !== false, undefined, input.agent);
    }
    if (route === 'POST /close-workspace') {
      // The host removes the workspace registration and preserves its files.
      if (typeof input.cwd !== 'string') return error(response, 400, 'invalid_target');
      const priorGrant = grants.get(input.cwd);
      const context = await hostContext();
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!context.socket) return error(response, 409, 'desktop_handoff_required');
      const mayRetry = context.removedPaths?.has(input.cwd) && (computerAccess || (priorGrant !== undefined && priorGrant === context.profile));
      if (!live.some(({ session }) => session.cwd === input.cwd) && !context.granted.includes(input.cwd) && !mayRetry) {
        return error(response, 403, 'desktop_workspace_unshared');
      }
      const result = await localRequest(context.socket, 'POST', '/close-workspace', { cwd: input.cwd, retry: true }, 12000).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (!result) {
        await registry.sweep();
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return error(response, 409, registry.hosts().length === 0 ? 'desktop_handoff_required' : 'desktop_handoff_unconfirmed');
      }
      if (result.status !== 200) return error(response, result.status, result.data?.error ?? 'desktop_close_failed');
      try { grants.delete(realpathSync(input.cwd)); } catch {}
      if (selected) {
        let hosted = selected.cwd === input.cwd;
        if (!hosted) {
          try { hosted = realpathSync(selected.cwd) === realpathSync(input.cwd); } catch {}
        }
        if (hosted) { selected = undefined; chosen = false; selectionVersion += 1; }
      }
      await registry.sweep();
      return reply(response, 200, { closed: true });
    }
    const snapshot = route === 'GET /session/snapshot';
    let activeLive = live;
    let activeCurrent = current;
    if (!activeCurrent) {
      const warm = warmingFor(target ?? selected);
      if (warm) {
        await warm.promise;
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        activeLive = registry.workers();
        activeCurrent = target ? paneWorker(activeLive, target) : selectionFor(activeLive);
      }
    }
    if (!activeCurrent) {
      if (target) return error(response, 409, 'session_unavailable');
      if (selected && (snapshot || route === 'GET /chat')) {
        const target = selected;
        const hosts = registry.hosts();
        const result = hosts.length === 1
          ? await localRequest(hosts[0].socket, 'POST', '/session-deleted', target, 700).catch(() => undefined) : undefined;
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        if (selected !== target) return error(response, 409, 'session_changed');
        if (result?.data?.deleted === true) {
          return reply(response, 200, { messages: [], state: 'session_deleted', deletedSessionId: target.id });
        }
      }
      if (snapshot) return reply(response, 200, { state: selected ? 'session_closed' : live.length ? 'no_session_selected' : 'no_shared_sessions' });
      if (route === 'GET /chat' || route === 'GET /session') return reply(response, 200, { messages: [], state: selected ? 'session_closed' : live.length ? 'no_session_selected' : 'no_shared_sessions' });
      return error(response, 409, 'session_unavailable');
    }
    if (route === 'GET /session') return reply(response, 200, { session: activeCurrent.session });
    if (input && (input.id !== activeCurrent.session.id || (!target &&
        activeLive.filter(({ session }) => matchesSession(session, selected)).length !== 1))) return error(response, 409, 'session_changed');
    if (route === 'POST /fork') {
      const version = selectionVersion;
      const context = await hostContext();
      return await nativeHandoff(request, response, '/open', activeCurrent.session.cwd, undefined, context, true,
        input.history === true, { worker: activeCurrent, messageId: input.messageId, version });
    }
    if (route === 'POST /answer') {
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      if (activeCurrent.session?.interactions === 'worker') {
        const answer = await localRequest(activeCurrent.socket, 'POST', workerPath('/answer', activeCurrent.session, true),
          { pendingId: input.pendingId, answer: input.answer }).catch(() => undefined);
        if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
        return reply(response, answer?.status ?? 409, answer?.data ?? { error: 'interaction_unavailable' });
      }
      const hosts = registry.hosts();
      if (hosts.length !== 1) return error(response, 409, 'interaction_unavailable');
      const answer = await localRequest(hosts[0].socket, 'POST', '/answer', { ...workerIdentity(activeCurrent), pendingId: input.pendingId, answer: input.answer }).catch(() => undefined);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
      return reply(response, answer?.status ?? 409, answer?.data ?? { error: 'interaction_unavailable' });
    }
    const isImage = route === 'GET /message-image';
    const sessionScopedMessage = isImage || route === 'GET /message-text';
    const scopedRead = sessionScopedMessage || snapshot || route === 'GET /history';
    const version = selectionVersion;
    const upstreamPath = workerPath(request.url, activeCurrent.session, { requireTarget: route === 'POST /phone-screen' });
    const result = await localRequest(activeCurrent.socket, request.method, upstreamPath, input,
      isImage ? 8000 : undefined, isImage ? maxHistoryImageBase64 + 1024 : undefined).catch(() => undefined);
    if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    if (!result) return error(response, 409, 'session_unavailable');
    if (scopedRead && !target && version !== selectionVersion) return error(response, 409, 'session_changed');
    if ((snapshot || route === 'GET /chat' || (remote && route === 'GET /models')) && result.status === 200 &&
        (!result.data.session || !matchesSession(result.data.session, { id: activeCurrent.session.id,
          cwd: snapshot || remote ? activeCurrent.session.cwd : undefined, agent: sessionAgent(activeCurrent.session) }))) {
      return error(response, 409, 'session_changed');
    }
    if ((snapshot || route === 'GET /chat') && result.status === 200) {
      result.data.interaction = await pendingInteraction(activeCurrent);
      if (!matches(request.headers.authorization, bearer)) return error(response, 401, 'unpaired');
    }
    if (scopedRead && !target && version !== selectionVersion) return error(response, 409, 'session_changed');
    return reply(response, result.status, result.data);
  } catch (cause) {
    if (!response.headersSent) {
      if (cause.message === 'oversized_body') {
        response.setHeader('Connection', 'close');
        request.resume();
        return error(response, 413, 'payload_too_large');
      }
      error(response, 400, 'request_failed');
    } else response.destroy();
  }
};
const publicServer = tls ? createSecureServer({ ...publicOptions, minVersion: 'TLSv1.2', key: tls.key, cert: tls.cert,
  handshakeTimeout: 5000 }, publicHandler) : createServer(publicOptions, publicHandler);
publicServer.maxConnections = 32;
publicServer.setTimeout(65000, (socket) => socket.destroy());

const admin = createServer(options, async (request, response) => {
  if (request.headers.origin !== undefined) return error(response, 403, 'invalid_source');
  if (request.method === 'GET' && request.url === '/status') return reply(response, 200, {
    protocol: 'pi-go-pairing/1', workspaceLibrary: true, workspacePages: true, computerAccess, transport, host, port,
    ...(remote ? { address } : {}),
    paired: Boolean(bearer), lastSeen: bearer ? lastSeen : undefined, expiresAt: tickets.current?.expiresAt,
  });
  if (request.method !== 'POST') return error(response, 404, 'not_found');
  try {
    if (request.url === '/computer-access' && !remote) {
      computerAccess = true;
      await registry.enableSharing();
      return reply(response, 200, { enabled: true });
    }
    if (['/ticket', '/ticket-lan', '/ticket-remote', '/ticket-tailscale'].includes(request.url)) {
      if (request.url !== ticketRoute) return error(response, 409, 'wrong_transport');
      if (lan || tailscale) {
        const input = await body(request);
        if (input.host !== host) return error(response, 409, 'wrong_address');
      }
      return reply(response, 200, { file: issueTicket() });
    }
    if (request.url === '/revoke-device') {
      savePairing(undefined);
      clearTicket();
      bearer = undefined;
      selected = undefined;
      chosen = false;
      selectionVersion += 1;
      for (const client of streams) remote ? client.response.destroy() : client.upstream?.destroy();
      return reply(response, 200, { revoked: true });
    }
    if (!remote && (request.url === '/grant' || request.url === '/revoke-project')) {
      const input = await body(request);
      if (typeof input.cwd !== 'string') return error(response, 400, 'invalid_target');
      const cwd = realpathSync(input.cwd);
      if (request.url === '/revoke-project') {
        grants.delete(cwd);
        return reply(response, 200, { revoked: true });
      }
      const context = await hostContext();
      if (!context.socket || !/^[a-f0-9]{64}$/.test(context.profile ?? '')) return error(response, 409, 'desktop_handoff_required');
      const result = await localRequest(context.socket, 'POST', '/authorize', { cwd });
      if (result.status !== 200 || result.data.cwd !== cwd || result.data.profile !== context.profile) return error(response, 403, 'desktop_workspace_untrusted');
      if (grants.size >= 8 && !grants.has(cwd)) return error(response, 409, 'too_many_projects');
      grants.set(cwd, context.profile);
      return reply(response, 200, { granted: true });
    }
    if (request.url === '/stop') {
      response.once('finish', stop);
      reply(response, 200, { stopped: true });
      return;
    }
    return error(response, 404, 'not_found');
  } catch { return error(response, 500, 'admin_failure'); }
});

function stop() {
  if (closing) return;
  closing = true;
  clearTicket();
  clearInterval(pushTimer);
  bearer = undefined;
  stopDiscovery?.();
  registry.stop();
  warmingSessions.clear();
  for (const client of streams) { client.closed = true; client.upstream?.destroy(); try { client.response.destroy(); } catch {} }
  streams.clear();
  publicServer.close();
  publicServer.closeAllConnections();
  admin.close();
  admin.closeAllConnections();
}

function listen(server, ...args) {
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(...args, () => { server.off('error', reject); resolve(); });
  });
}

process.once('SIGINT', stop);
process.once('SIGTERM', stop);
try {
  await registry.start();
  if (runPush.account || runPush.relay) pushTimer = setInterval(() => void pollRunPush(), 6000).unref();
  await listen(publicServer, port, host);
  try {
    const previous = lstatSync(adminPath);
    if (!previous.isSocket() || previous.uid !== process.getuid()) throw new Error('unsafe_admin_socket');
    try {
      await localRequest(adminPath, 'GET', '/status', undefined, 700);
      throw new Error('bridge_port_already_managed');
    } catch (cause) {
      if (cause.code !== 'ECONNREFUSED') throw cause;
    }
    const current = lstatSync(adminPath);
    if (current.dev !== previous.dev || current.ino !== previous.ino) throw new Error('admin_socket_changed');
    unlinkSync(adminPath);
  } catch (cause) { if (cause.code !== 'ENOENT') throw cause; }
  await listen(admin, adminPath);
  if (remote && !sameIdentity) savePairing(undefined);
  if (lan) stopDiscovery = startDiscovery(host, port);
} catch (cause) {
  stop();
  throw cause;
}
