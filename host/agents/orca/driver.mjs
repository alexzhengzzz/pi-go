// Orca agent driver for the Pi Go worker protocol.
//
// Bridges an agent running inside Orca (a chat backed by pi, antigravity,
// codex, ...) onto the worker socket protocol:
//
//   state     from `orca agent show` polling (working/done)
//   history   `orca agent read <id> --limit 100 --json`
//   prompt    `orca agent send <id> <text>` + `orca agent wait <requestId>`
//
// The Orca session keeps its own lifecycle: this driver never spawns or kills
// the underlying agent, it only talks to Orca's control plane. Turns driven
// from the Orca desktop surface through state polling, so both sides can
// drive the same conversation.
import { EventEmitter } from 'node:events';
import { realpathSync } from 'node:fs';
import { findOrcaSession, listOrcaSessions, runOrca } from './catalog.mjs';

const pollMs = 5000;
const waitSliceSeconds = 25;
const turnTimeoutMs = 15 * 60 * 1000;

const toolState = (state) => (state === 'failed' || state === 'error' ? 'fail' : 'ok');

// `agent read` entries are chronological messages and bare tool records.
// Tool records carry no arguments, so they attach as tool chips on the next
// assistant message (Orca logs tool calls ahead of the assistant text).
function normalizeEntries(rawEntries) {
  const entries = [];
  let pendingTools = [];
  let seq = 0;
  for (const raw of Array.isArray(rawEntries) ? rawEntries : []) {
    if (!raw || typeof raw !== 'object') continue;
    seq += 1;
    if (raw.kind === 'tool' && typeof raw.name === 'string' && raw.name) {
      pendingTools.push({
        summary: { id: `orca-tool-${seq}`, name: raw.name, detail: raw.name, state: toolState(raw.state) },
      });
      continue;
    }
    if (raw.kind === 'message' && (raw.role === 'user' || raw.role === 'assistant') && typeof raw.text === 'string' && raw.text) {
      if (raw.role === 'assistant') {
        entries.push({ id: `orca-${seq}`, role: 'assistant', text: raw.text, tools: pendingTools.length ? pendingTools : undefined });
      } else {
        if (pendingTools.length) entries.push({ id: `orca-tools-${seq}`, role: 'assistant', text: '', tools: pendingTools });
        entries.push({ id: `orca-${seq}`, role: 'user', text: raw.text });
      }
      pendingTools = [];
    }
  }
  if (pendingTools.length) entries.push({ id: `orca-tools-${seq}`, role: 'assistant', text: '', tools: pendingTools });
  return entries;
}

export class OrcaDriver extends EventEmitter {
  constructor({ cwd, sessionId, sessionName, scheduled = false }) {
    super();
    this.agent = 'orca';
    this.cwd = realpathSync(cwd);
    this.sessionId = sessionId;
    this.scheduled = scheduled;
    // Messages travel through Orca's own agent runtime; approvals stay with
    // the desktop side. There is nothing for the phone to approve here.
    this.permission = 'bypass';
    this.capabilities = {
      steer: false,
      followUp: true,
      images: false,
      models: false,
      thinking: false,
      commands: false,
      rename: false,
      fork: false,
      regenerate: false,
      approvals: false,
    };
    this.sessionTitle = sessionName && sessionName !== '未命名会话' ? sessionName : undefined;
    // Live-view feed cards for Orca sessions come from the daemon's
    // OrcaLiveMonitor (Orca's agent list is the source of truth), not from
    // this worker's own turn events, which cannot see desktop-driven turns.
    this.externalRunCards = true;
    this.kind = undefined;
    this.orcaAgent = undefined;
    this.entriesList = [];
    this.working = false;
    this.waiting = undefined;
    this.pollDelay = undefined;
    this.pollTimer = undefined;
    this.stopping = false;
  }

  async start() {
    if (!this.sessionId) throw new Error('orca_session_required');
    const found = await findOrcaSession(this.cwd, this.sessionId);
    if (!found) throw new Error('orca_session_not_found');
    this.kind = found.kind;
    this.orcaAgent = found.orcaAgent;
    this.sessionTitle ??= found.name;
    await this.refreshHistory();
    // Watch for turns driven from the Orca desktop while the phone is open.
    this.pollDelay = setTimeout(() => {
      this.pollDelay = undefined;
      if (this.stopping) return;
      this.pollTimer = setInterval(() => { void this.pollState(); }, pollMs);
      this.pollTimer.unref?.();
      void this.pollState();
    }, 1000);
    this.pollDelay.unref?.();
  }

  state() {
    return {
      id: this.sessionId,
      cwd: this.cwd,
      name: this.sessionTitle ?? '未命名会话',
      idle: !this.waiting && !this.working,
      kind: this.kind,
      orcaAgent: this.orcaAgent,
    };
  }

  isStreaming() {
    return Boolean(this.waiting || this.working);
  }

  async entries() {
    return this.entriesList;
  }

  async listProjectSessions() {
    const rows = await listOrcaSessions(this.cwd).catch(() => []);
    return rows.map(({ id, cwd, name, modified }) => ({ id, cwd, name, modified }));
  }

  async refreshHistory() {
    const result = await runOrca(['agent', 'read', this.sessionId, '--limit', '100', '--json']);
    const entries = normalizeEntries(result?.entries);
    if (entries.length >= this.entriesList.length) this.entriesList = entries;
    if (result?.state === 'working') this.working = true;
    return result;
  }

  async prompt({ text }) {
    if (this.kind !== 'chat') throw new Error('session_readonly');
    if (!this.sessionId || typeof text !== 'string' || !text.trim()) throw new Error('orca_send_failed');
    const sent = await runOrca(['agent', 'send', this.sessionId, text.trim(), '--json']);
    const requestId = sent?.receipt?.requestId ?? sent?.mutation?.requestId;
    if (sent?.status !== 'accepted' || typeof requestId !== 'string' || !requestId) {
      throw new Error('orca_send_failed');
    }
    this.trackTurn(requestId);
  }

  // Follow an `agent send` to its turn end. `agent wait` blocks up to
  // waitSliceSeconds per call; timed_out just means the turn is still queued
  // or running, so keep waiting until the overall deadline.
  trackTurn(requestId) {
    this.waiting = requestId;
    this.emit('turn_start', {});
    void (async () => {
      const deadline = Date.now() + turnTimeoutMs;
      while (!this.stopping && Date.now() < deadline) {
        const result = await runOrca(['agent', 'wait', requestId, '--timeout', String(waitSliceSeconds), '--json'], (waitSliceSeconds + 8) * 1000);
        const status = result?.status;
        if (status === 'done') {
          const success = result?.outcome === 'success';
          await this.refreshHistory().catch(() => {});
          this.waiting = undefined;
          this.emit('message_final', success ? 'stop' : 'error');
          this.emit('turn_end', { reason: success ? 'stop' : 'error' });
          return;
        }
        if (status === 'refused' || status === 'fenced') {
          this.waiting = undefined;
          this.emit('turn_end', { reason: 'error' });
          return;
        }
        if (status !== 'timed_out' && status !== 'unproven') {
          // Unknown status: bail out rather than spin forever.
          this.waiting = undefined;
          this.emit('turn_end', { reason: 'error' });
          return;
        }
      }
      if (this.stopping) return;
      this.waiting = undefined;
      this.emit('turn_end', { reason: 'error' });
    })();
  }

  async pollState() {
    if (this.stopping || this.waiting) return;
    const shown = await runOrca(['agent', 'show', this.sessionId, '--json']);
    const place = shown?.places?.[0];
    if (!place || typeof place.state !== 'string') return;
    const working = place.state === 'working';
    if (working && !this.working) {
      this.working = true;
      if (typeof place.title === 'string' && place.title.trim()) this.sessionTitle = place.title.trim();
      this.emit('turn_start', {});
    } else if (!working && this.working) {
      this.working = false;
      await this.refreshHistory().catch(() => {});
      this.emit('message_final', 'stop');
      this.emit('turn_end', {});
    }
  }

  // Orca chats have no remote interrupt; aborting from the phone just stops
  // surfacing the turn locally (the desktop side keeps running).
  async abort() {}

  async stop() {
    this.stopping = true;
    if (this.pollDelay) { clearTimeout(this.pollDelay); this.pollDelay = undefined; }
    if (this.pollTimer) { clearInterval(this.pollTimer); this.pollTimer = undefined; }
  }
}
