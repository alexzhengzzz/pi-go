import type { BridgeReply, Payload, TrendChange, TrendCheck, TrendRow, TrendSnapshot } from './PiGoTypes';
import type { WatchRow } from './StockWatch';

export function trendSymbols(rows: WatchRow[]): string[] {
  return rows.map((r: WatchRow): string => r.id)
    .filter((id: string): boolean => /^(sh6[08]|sz[03]0)\d{4}$/.test(id)).sort();
}

export interface TrendCategory {
  key: string;
  label: string;
  hint: string;
}

export const TREND_CATEGORIES: TrendCategory[] = [
  { key: 'S1_actionable', label: '开仓候选', hint: '通过全部精选条件，下一交易日还需看开盘价格。' },
  { key: 'S1_observe', label: '趋势观察', hint: '趋势较强，仍有条件未满足。点股票看具体原因。' },
  { key: 'S2_watch', label: '回调机会', hint: '前期强势股出现回调，等企稳转强再判断。' },
  { key: 'S3_warning', label: '高位预警', hint: '这些股票有过热或转弱迹象，仅提示风险。' }
];

export function marketRows(entries: TrendRow[], selected: string): TrendRow[] {
  if (selected) return entries.filter((r: TrendRow): boolean => r.group === selected);
  // Keep warnings out of the opportunity list. Give each nonempty group a place in the preview.
  const groups = TREND_CATEGORIES.slice(0, 3).map((category: TrendCategory): TrendRow[] =>
    entries.filter((r: TrendRow): boolean => r.group === category.key));
  const rows: TrendRow[] = [];
  for (let i = 0; i < entries.length; i++) {
    const previous = rows.length;
    for (const group of groups) if (i < group.length) rows.push(group[i]);
    if (previous === rows.length) break;
  }
  return rows;
}

export function trendQuestion(row: TrendRow, date: string): string {
  const checks = (row.checks ?? []).map((check: TrendCheck): string =>
    (check.passed ? '满足 ' : '未满足 ') + check.text).join('。');
  const history = row.history.map((h: TrendChange): string => h.date + ' ' + h.label).join('，');
  return `请用白话解释 ${row.name}（${row.id}）的 V10 强趋势判断和需要留意的变化。` +
    `以下是 ${date} 的收盘数据，不代表盘中报价。\n${row.label}（${row.group}） ${row.reason}\n` +
    `趋势评分 ${row.score ?? '缺失'}，收盘 ${row.close ?? '缺失'}，10 日线 ${row.ma10 ?? '缺失'}。\n` +
    (checks ? `精选条件核对结果为 ${checks}。\n` : '') +
    `最近状态（从新到旧）${history || '暂无'}。请区分观察、风险预警与交易条件，不要假设我已持仓。`;
}

@ObservedV2
export class TrendMonitor {
  @Trace snapshot?: TrendSnapshot;
  @Trace busy: boolean = false;
  @Trace notice: string = '';
  @Trace category: string = '';
  @Trace expandedId: string = '';
  @Trace analysisId: string = '';
  @Trace showAll: boolean = false;
  @Trace options: boolean = false;
  private origin: string = '';
  private epoch: number = 0;

  reset(): void {
    this.epoch++;
    this.origin = '';
    this.snapshot = undefined;
    this.options = false;
    this.select('');
    this.notice = '';
    this.busy = false;
  }

  select(key: string): void {
    this.expandedId = '';
    this.analysisId = '';
    this.showAll = false;
    this.category = key;
  }

  back(): boolean {
    if (this.options) this.options = false;
    else if (this.analysisId) this.analysisId = '';
    else if (this.expandedId) this.expandedId = '';
    else if (this.showAll) this.showAll = false;
    else if (this.category) this.select('');
    else return false;
    return true;
  }

  row(id: string): TrendRow | undefined {
    if (!this.snapshot?.enabled) return undefined;
    return this.snapshot.rows.find((r: TrendRow): boolean => r.id === id);
  }

  async sync(base: string, rows: WatchRow[], request: (input: Payload) => Promise<BridgeReply>,
    option: string = '', value: boolean = false): Promise<void> {
    if (base !== this.origin) { this.reset(); this.origin = base; }
    if (this.busy || !base) return;
    const epoch = this.epoch;
    this.busy = true;
    try {
      let state = this.snapshot;
      if (!state || !option) state = (await request({ operation: 'read' })).trend;
      if (epoch !== this.epoch) return;
      if (!state) throw new Error('trend_unsupported');
      const symbols = trendSymbols(rows);
      const firstVisit = state.revision === 0 && !state.enabled && state.discovery;
      if (firstVisit || option || (state.enabled && state.symbols.join() !== symbols.join())) {
        const update: Payload = {
          operation: 'update', revision: state.revision, symbols: symbols,
          enabled: option === 'enabled' ? value : (firstVisit || state.enabled),
          alerts: option === 'alerts' ? value : state.alerts,
          digest: option === 'digest' ? value : state.digest,
          discovery: option === 'discovery' ? value : state.discovery
        };
        state = (await request(update)).trend;
        if (epoch !== this.epoch) return;
        if (!state) throw new Error('trend_unsupported');
      }
      if (this.snapshot?.date !== state.date || this.snapshot?.discovery !== state.discovery || !state.enabled) this.select('');
      if (!symbols.includes(this.analysisId)) this.analysisId = '';
      this.snapshot = state;
      this.notice = '';
    } catch {
      if (epoch === this.epoch) {
        this.notice = option ? '设置未确认，请刷新后重试' : '盯盘未同步，请检查电脑连接和版本';
      }
    } finally {
      if (epoch === this.epoch) this.busy = false;
    }
  }
}
