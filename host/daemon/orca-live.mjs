// Orca run-state monitor for the Pi Go daemon.
//
// The phone's AI feed shows 运行中 by surfacing agent-channel live_view cards.
// Worker-driven turns push their own card, but agents driven from the Orca
// desktop have no Pi Go worker in the loop, and a worker that dies mid-turn
// leaves its live card stranded. Orca itself is the source of truth for run
// state (`orca agent list` reports state working/done), so the daemon
// reconciles the two every tick:
//
//   state=working  -> ensure a live_view card exists (dedup run-live:orca:<id>)
//   otherwise      -> remove the card (including stranded ones from previous
//                     workers or restarts: reconciliation is total, not incremental)
//
// Cards managed here carry the `run-live:orca:` dedup prefix only, so worker
// cards for pi/codex/agy/dsh are never touched.
import { runOrca } from '../agents/orca/catalog.mjs';

const MANAGED_PREFIX = 'run-live:orca:';
const RUN_LIVE_PREFIX = 'run-live:';
const DEFAULT_INTERVAL_MS = 5000;
// A failed `agent list` (Orca restarting, CLI hiccup) must not flap cards.
// Only after a sustained outage do we assume Orca is gone and clear ours.
const FAILURE_CLEAR_THRESHOLD = 6;
// Stale run-live cards (a worker that died mid-turn never retracted its own)
// are physically removed once they have not been touched for this long.
const RUN_CARD_TTL_MS = 30 * 60 * 1000;

export class OrcaLiveMonitor {
  constructor({ feed, intervalMs = DEFAULT_INTERVAL_MS, orcaList } = {}) {
    this.feed = feed;
    this.intervalMs = intervalMs;
    this.listAgents = orcaList ?? (() => runOrca(['agent', 'list', '--json']));
    this.timer = undefined;
    this.failures = 0;
    this.ticking = false;
  }

  start() {
    if (this.timer) return;
    this.timer = setInterval(() => { void this.tick(); }, this.intervalMs);
    this.timer.unref?.();
    void this.tick();
  }

  stop() {
    if (this.timer) { clearInterval(this.timer); this.timer = undefined; }
  }

  managedCards() {
    const [status, data] = this.feed.list({ channel: 'agent' });
    if (status !== 200 || !Array.isArray(data?.cards)) return [];
    return data.cards.filter((card) =>
      typeof card.dedup_key === 'string' && card.dedup_key.startsWith(MANAGED_PREFIX));
  }

  // Remove every stale run-live card (any agent): workers that died mid-turn
  // leave these behind and nothing else retracts them.
  pruneStaleRunCards(now = Date.now()) {
    const [status, data] = this.feed.list({ channel: 'agent' });
    if (status !== 200 || !Array.isArray(data?.cards)) return;
    for (const card of data.cards) {
      if (card.priority !== 'live_view' || typeof card.dedup_key !== 'string' ||
        !card.dedup_key.startsWith(RUN_LIVE_PREFIX)) continue;
      const touched = card.updated_at ?? card.created_at ?? 0;
      if (now - touched > RUN_CARD_TTL_MS) this.feed.remove(card.id);
    }
  }

  async tick() {
    if (this.ticking) return;
    this.ticking = true;
    try {
      const result = await this.listAgents();
      const agents = result?.agents;
      if (!Array.isArray(agents)) {
        this.failures += 1;
        if (this.failures >= FAILURE_CLEAR_THRESHOLD) {
          for (const card of this.managedCards()) this.feed.remove(card.id);
        }
        return;
      }
      this.failures = 0;
      this.pruneStaleRunCards();

      const desired = new Map();
      for (const row of agents) {
        if (row && row.state === 'working' && typeof row.orcaSessionId === 'string' && row.orcaSessionId) {
          desired.set(MANAGED_PREFIX + row.orcaSessionId, row);
        }
      }
      const managed = this.managedCards();
      for (const card of managed) {
        if (!desired.has(card.dedup_key)) this.feed.remove(card.id);
      }
      const existing = new Set(managed.map((card) => card.dedup_key));
      for (const [key, row] of desired) {
        if (existing.has(key)) continue;
        this.feed.push({
          channel: 'agent',
          priority: 'live_view',
          card_type: 'status',
          title: String(row.title || row.workspace || 'AI 任务').slice(0, 160),
          summary: row.agent ? `正在运行 · ${row.agent}` : '正在运行…',
          tags: ['run', 'orca', ...(row.agent ? [row.agent] : [])],
          dedup_key: key,
          cooldown_sec: 0,
          session_ref: {
            provider: 'orca',
            session_id: row.orcaSessionId,
            workspace: typeof row.workspace === 'string' ? row.workspace : '',
          },
        });
      }
    } catch { /* Orca state is best-effort; never disturb the daemon. */ }
    finally { this.ticking = false; }
  }
}
