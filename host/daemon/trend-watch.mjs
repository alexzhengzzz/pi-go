import { execFile } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const execute = promisify(execFile);
const here = dirname(fileURLToPath(import.meta.url));
const bundled = join(here, '../strong_trend');
const strategy = existsSync(join(bundled, 'watch.py')) ? bundled : join(here, '../../strong_trend');
const labels = new Map([
  ['S1_actionable', '开仓候选'], ['S1_observe', '趋势观察'], ['S1_hold_only', '趋势健康'],
  ['S2_watch', '回调机会'], ['S3_warning', '高位预警'], ['excluded', '暂无信号'], ['unavailable', '数据不足'],
]);
const validId = id => typeof id === 'string' && /^(sh6[08]|sz[03]0)\d{4}$/.test(id);
const marketGroups = new Set(['S1_actionable', 'S1_observe', 'S2_watch', 'S3_warning']);
const initial = () => ({ version: 2, revision: 0, enabled: false, discovery: true, digest: true, alerts: true,
  symbols: [], rows: [], candidates: [], date: '', completed: '', error: '' });

// Shanghai has a fixed UTC+8 offset. The index date is the final trading-day check.
function clock(now) {
  const local = new Date(now + 8 * 3600000);
  const text = local.toISOString();
  return { day: text.slice(0, 10), beforeOpen: text.slice(11, 16) < '09:00',
    afterClose: text.slice(11, 16) >= '15:30', weekend: [0, 6].includes(local.getUTCDay()) };
}

export async function scanTrend({ symbols, discovery, day, directory, signal }) {
  const hint = join(strategy, 'python-path');
  const python = process.env.EASY_TDX_PYTHON || (existsSync(hint) && readFileSync(hint, 'utf8').trim()) ||
    join(strategy, '../../easy_tdx/.venv/bin/python');
  const cache = mkdtempSync(join(directory, 'trend-scan-'));
  try {
    const { stdout, stderr } = await execute(python, [join(strategy, 'watch.py'), ...(day ? ['--day', day] : []),
      ...(discovery ? ['--discovery'] : []), ...symbols], {
      env: { ...process.env, PIGO_TREND_CACHE: cache, PYTHONDONTWRITEBYTECODE: '1' },
      signal, timeout: 45 * 60000, maxBuffer: 2 * 1024 * 1024,
    });
    logTrendData(stderr);
    return JSON.parse(stdout);
  } catch (error) {
    logTrendData(error.stderr);
    throw error;
  } finally {
    rmSync(cache, { recursive: true, force: true });
  }
}

function logTrendData(stderr = '') {
  // Keep a bounded diagnostic sample after the per-scan cache is removed.
  const lines = stderr.split('\n').filter(line => line.startsWith('trend-data '));
  if (lines.length) console.error('Pi Go trend watch:', lines.length, lines.slice(0, 5).join('\n'));
}

function marketReport(market) {
  if (!market || !Number.isSafeInteger(market.scanned) || market.scanned < 1 || !Array.isArray(market.entries) ||
      market.entries.length > market.scanned || new Set(market.entries.map(row => row.id)).size !== market.entries.length ||
      market.entries.some(row => !validId(row.id) || !marketGroups.has(row.group) || !Number.isFinite(row.score) ||
        !row.name || !row.reason)) throw new Error('invalid_market_report');
  return { scanned: market.scanned, entries: market.entries.map(row => ({ ...row, label: labels.get(row.group), history: [] })) };
}

function describe(row) {
  return `${row.name}（${row.id.slice(2)}） · ${row.label}${row.score == null ? '' : ` ${row.score} 分`}\n\n${row.reason}`;
}

export class TrendWatch {
  constructor(file, { feed, scan = scanTrend, now = Date.now }) {
    this.file = file;
    this.feed = feed;
    this.scan = scan;
    this.now = now;
    this.state = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : initial();
    // The first release saved discovery=false by default. Apply the new default only once.
    if (this.state.version === undefined) {
      this.save({ ...this.state, version: 2, discovery: true, revision: this.state.revision + 1 });
    }
    if (this.state.enabled && this.state.discovery && !this.state.market) this.state.completed = '';
    this.retryAt = 0;
  }

  start() {
    this.timer = setInterval(() => this.kick(), 60000);
    this.timer.unref();
    this.kick();
  }

  stop() {
    clearInterval(this.timer);
    this.stopped = true;
    this.controller?.abort();
  }

  kick() {
    void this.tick().catch(error => console.error('Pi Go trend watch:', error.message));
  }

  save(state) {
    mkdirSync(dirname(this.file), { recursive: true, mode: 0o700 });
    writeFileSync(this.file + '.tmp', JSON.stringify(state), { mode: 0o600 });
    renameSync(this.file + '.tmp', this.file);
    this.state = state;
  }

  sync(input) {
    const s = this.state;
    if (input?.operation === 'update') {
      const { enabled, discovery, digest, alerts, symbols, revision } = input;
      if (![enabled, discovery, digest, alerts].every(v => typeof v === 'boolean') || !Array.isArray(symbols) ||
          symbols.length > 20 || !symbols.every(validId) || new Set(symbols).size !== symbols.length)
        return [400, { error: 'invalid_trend_watch' }];
      if (revision !== s.revision) return [409, { error: 'trend_watch_changed' }];
      const ids = enabled ? [...symbols].sort() : [];
      const changed = enabled !== s.enabled || discovery !== s.discovery || ids.join() !== s.symbols.join();
      const market = enabled && discovery ? s.market : undefined;
      const rows = s.rows.filter(row => ids.includes(row.id));
      // An explicit add can reuse the same closing bar, without starting another all-market scan.
      for (const id of ids) {
        if (rows.some(r => r.id === id)) continue;
        const entry = market?.entries.find(r => r.id === id);
        if (entry) rows.push({ ...entry, history: [{ date: s.date, group: entry.group, label: entry.label }] });
      }
      const rescan = changed && (!enabled || !s.completed || rows.length !== ids.length || (discovery && !market));
      this.save({ ...s, enabled, discovery, digest, alerts, symbols: ids, revision: revision + 1,
        rows, market, candidates: enabled && discovery ? s.candidates.filter(c => !ids.includes(c.id)) : [],
        date: enabled ? s.date : '', completed: rescan ? '' : s.completed, error: rescan ? '' : s.error });
      if (changed) {
        this.retryAt = 0;
        this.controller?.abort();
        this.kick();
      }
    } else if (input?.operation !== 'read') return [400, { error: 'invalid_trend_watch' }];
    return [200, { trend: { ...this.state, running: Boolean(this.controller) } }];
  }

  card(channel, key, title, markdown, priority = 'normal') {
    const [status] = this.feed.push({ channel, title, markdown, priority, tags: ['强趋势'],
      dedup_key: 'trend:' + key, cooldown_sec: 86400 });
    if (status !== 200) throw new Error('trend_card_failed');
  }

  apply(result, day, silent) {
    const s = this.state;
    const { date, rows, candidates } = result;
    if (!/^\d{4}-\d\d-\d\d$/.test(date) || date > day || date < s.date) throw new Error('invalid_trend_date');
    if (date !== day && !silent) {
      if (!result.skipped) throw new Error('stale_trend_date');
      // Holiday or delayed index. Do not invent a signal or mark today's close as processed.
      this.retryAt = this.now() + 60 * 60000;
      return;
    }
    if (!Array.isArray(rows) || rows.length !== s.symbols.length || !Array.isArray(candidates) ||
        !s.symbols.every(id => rows.some(r => r.id === id && labels.has(r.group))) ||
        !candidates.every(c => validId(c.id))) throw new Error('incomplete_trend_result');
    const market = s.discovery ? marketReport(result.market) : undefined;
    const changes = [];
    const next = rows.map(row => {
      const old = s.rows.find(r => r.id === row.id);
      const label = labels.get(row.group);
      const history = old?.history ?? [];
      const previous = history[0];
      if (row.group === 'unavailable') return { ...row, label, history };
      const changed = previous?.group !== row.group;
      if (changed && previous && previous.date < date) {
        changes.push(`${previous.label} → ${label}\n\n${describe({ ...row, label })}`);
      }
      return { ...row, label, history: changed ? [{ date, group: row.group, label }, ...history].slice(0, 5) : history };
    });
    const fresh = market?.entries.filter(row => row.group === 'S1_actionable' && !s.symbols.includes(row.id))
      .map(({ id, name, reason }) => ({ id, name, reason })) ?? [];
    const added = fresh.filter(c => !s.candidates.some(old => old.id === c.id) &&
      !s.market?.entries.some(old => old.id === c.id && old.group === 'S1_actionable'));
    if (!silent) {
      if (changes.length && s.alerts) this.card('stock', `changes:${date}`, `强趋势 · ${changes.length} 只自选状态变化`,
        `${date} 收盘确认\n\n` + changes.join('\n\n---\n\n'));
      if (s.digest && next.length) this.card('daily', `daily:${date}`, `盯盘复盘 · ${date}`,
        `自选 ${next.length} 只，状态变化 ${changes.length} 只，数据不足 ${next.filter(r => r.group === 'unavailable').length} 只。\n\n` +
        next.map(describe).join('\n\n---\n\n'), changes.length && s.alerts ? 'silent' : 'normal');
      if (s.alerts && added.length) this.card('stock', `discovery:${date}`, `强趋势 · 新增 ${added.length} 只开仓候选`,
        `${date} 全市场筛选，未加入自选。\n\n` + added.map(c => `${c.name}（${c.id.slice(2)}） ${c.reason}`).join('\n\n'));
    }
    this.save({ ...s, date, rows: next, market, candidates: fresh, completed: date, error: '' });
  }

  async tick() {
    const s = this.state;
    const { day, afterClose, beforeOpen, weekend } = clock(this.now());
    const baseline = weekend || beforeOpen;
    if (this.stopped || this.controller || !s.enabled || (!s.symbols.length && !s.discovery) ||
        s.completed === day || this.retryAt > this.now() || (baseline ? s.completed : !afterClose)) return;
    const controller = this.controller = new AbortController();
    try {
      const result = await this.scan({ symbols: s.symbols, discovery: s.discovery, day: baseline ? '' : day,
        directory: dirname(this.file), signal: controller.signal });
      if (!controller.signal.aborted && clock(this.now()).day === day) this.apply(result, day, baseline);
    } catch (error) {
      if (controller.signal.aborted) return;
      this.retryAt = this.now() + 30 * 60000;
      const message = error.code === 'ENOENT' ? '电脑端缺少 easy_tdx Python 环境' : '收盘分析未完成，请检查电脑端行情服务';
      this.save({ ...this.state, error: message });
      if (!baseline && s.alerts) this.card('stock', `error:${day}`, '强趋势 · 分析暂停', message + '，稍后自动重试。');
    } finally {
      this.controller = undefined;
      if (controller.signal.aborted && !this.stopped) this.kick();
    }
  }
}
