import { http } from '@kit.NetworkKit';

interface MinuteSeries {
  date: string;
  data: string[];
}

interface ExtendedTrade {
  tag: string;
  last: string;
  pct: string;
  time: string;
}

interface ExtendedQuote {
  session: string;
  price: string;
  change: number;
  time: string;
}

interface MinuteMarket {
  pandata?: ExtendedTrade;
  qt: Record<string, string[]>;
  data: MinuteSeries;
}

interface MinuteReply {
  code: number;
  data: Record<string, MinuteMarket>;
}

export interface StockQuote {
  id: string;
  name: string;
  price: string;
  previous: number;
  change: number;
  date: string;
  time: string;
  delayed: boolean;
  marketStatus?: string;
  extended?: ExtendedQuote;
  quoteStamp?: string;
  minutes: number[];
  prices: number[];
}

export interface WatchRow {
  id: string;
  quote?: StockQuote;
  stale: boolean;
  revision?: number;
}

export const WATCH_LIMIT = 20;
export const WATCH_PREVIEW_COUNT = 10;
const LIST_KEY = 'stock_watch_list_v1';
const LAST_REFRESH_KEY = 'stock_watch_last_complete_v1';
const QUOTE_KEY = 'stock_watch_price_v1_';

export interface WatchStorage {
  read: (key: string) => string;
  write: (key: string, value: string) => Promise<void>;
}

export function stockId(input: string): string {
  const text = input.trim().toUpperCase();
  if (/^(SH|SZ)\d{6}$/.test(text)) return text.toLowerCase();
  if (/^\d{6}$/.test(text)) return (/^[569]/.test(text) ? 'sh' : 'sz') + text;
  const ticker = text.replace(/^US[:. ]/, '');
  if (/^[A-Z]{1,6}(\.[A-Z])?$/.test(ticker)) return 'us' + ticker;
  return '';
}

function validId(id: string): boolean {
  return /^(sh|sz)\d{6}$/.test(id) || /^us[A-Z]{1,6}(\.[A-Z])?$/.test(id);
}

export function stockLabel(id: string): string {
  return id.slice(0, 2).toUpperCase() + ' ' + id.slice(2);
}

export function changeText(change: number): string {
  return (change > 0 ? '+' : '') + change.toFixed(2) + '%';
}

// qt.market reports exchange status separately from the last (possibly delayed) trade.
// Match the exact exchange token so US never picks up NEWUS, USA or USB.
function exchangeStatus(id: string, market: string[]): string {
  if (!Array.isArray(market) || typeof market[0] !== 'string') return '';
  const prefix = id.slice(0, 2).toUpperCase() + '_';
  const entry = market[0].split('|').find((part: string): boolean => part.startsWith(prefix));
  if (!entry) return '';
  const parts = entry.split('_');
  const code = parts[1].toLowerCase();
  const label = parts.slice(2).join('');
  if (/午间|午休|休盘/.test(label) || code === 'break') return '午休中';
  if (/未开|开盘前/.test(label)) return '未开盘';
  if (/夜盘|隔夜/.test(label)) return '夜盘';
  if (/盘前/.test(label)) return '盘前';
  if (/盘后/.test(label)) return '盘后';
  if (/集合竞价/.test(label)) return '集合竞价';
  if (/收盘|休市|闭市/.test(label) || code === 'close') return '已收盘';
  if (/交易中|已开盘|开市中/.test(label) || code === 'open') return '交易中';
  return '';
}

// An extended-hours snapshot has its own timestamp and reference price. Never
// splice it into the regular-session series or infer a live session from it.
function extendedQuote(trade: ExtendedTrade | undefined, regularStamp: string): ExtendedQuote | undefined {
  if (!trade || typeof trade.time !== 'string' || !/^\d{4}-\d{2}-\d{2} (?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d$/.test(trade.time) ||
    trade.time.replace(/[- :]/g, '') <= regularStamp ||
    typeof trade.last !== 'string' || !(Number(trade.last) > 0) || !Number.isFinite(Number(trade.last)) ||
    typeof trade.pct !== 'string' || !trade.pct.trim() || !Number.isFinite(Number(trade.pct))) return undefined;
  let session = '';
  if (trade.tag === 'after') session = '盘后';
  if (trade.tag === 'pre' || trade.tag === 'before') session = '盘前';
  if (trade.tag === 'overnight' || trade.tag === 'night') session = '夜盘';
  if (!session) return undefined;
  return { session, price: trade.last, change: Number(trade.pct), time: trade.time };
}

// Store offsets on the trading clock, excluding the mainland lunch break.
// A partial day must end at the latest observed minute, not the closing bell.
function tradingMinute(time: string, us: boolean): number {
  if (!/^\d{4}$/.test(time) || Number(time.slice(2)) > 59) return -1;
  const offset = Number(time.slice(0, 2)) * 60 + Number(time.slice(2)) - 570;
  if (us) return offset <= 390 ? offset : -1;
  if (offset <= 120) return offset;
  return offset >= 210 && offset <= 330 ? offset - 90 : -1;
}

export function parseStockQuote(id: string, body: string): StockQuote {
  const reply = JSON.parse(body) as MinuteReply;
  const market = reply.data?.[id];
  const fields = market?.qt?.[id];
  const us = id.startsWith('us');
  if (reply.code !== 0 || !Array.isArray(fields) || !fields[1] ||
    fields[2]?.split('.')[0] !== id.slice(2).split('.')[0] ||
    !(Number(fields[3]) > 0) || !Number.isFinite(Number(fields[3])) ||
    !(Number(fields[4]) > 0) || !Number.isFinite(Number(fields[4])) ||
    !fields[32]?.trim() || !Number.isFinite(Number(fields[32]))) {
    throw new Error('quote_unavailable');
  }
  const stamp = fields[30].replace(/[- :]/g, '');
  if (!/^\d{14}$/.test(stamp)) throw new Error('quote_time');
  const date = stamp.slice(0, 8);
  const minutes: number[] = [];
  const prices: number[] = [];
  const series = market.data;
  if (series?.date === date && Array.isArray(series.data)) {
    for (const line of series.data) {
      const parts = line.trim().split(/\s+/);
      const minute = tradingMinute(parts[0], us);
      const price = Number(parts[1]);
      if (minute < 0 || !Number.isFinite(price) || price <= 0) continue;
      if (minutes.length && minute <= minutes[minutes.length - 1]) continue;
      minutes.push(minute);
      prices.push(price);
    }
  }
  return {
    id, name: fields[1], price: fields[3], previous: Number(fields[4]), change: Number(fields[32]),
    date, time: stamp.slice(8, 10) + ':' + stamp.slice(10, 12),
    quoteStamp: stamp, extended: us ? extendedQuote(market.pandata, stamp) : undefined,
    delayed: fields[0] === 'delay', marketStatus: exchangeStatus(id, market.qt['market']), minutes, prices
  };
}

export async function fetchStockQuote(id: string): Promise<StockQuote> {
  if (!validId(id)) throw new Error('symbol_invalid');
  const route = id.startsWith('us') ? 'UsMinute' : 'minute';
  const request = http.createHttp();
  try {
    const response = await request.request('https://web.ifzq.gtimg.cn/appstock/app/' + route + '/query?code=' + id, {
      method: http.RequestMethod.GET, expectDataType: http.HttpDataType.STRING, usingCache: false,
      connectTimeout: 4500, readTimeout: 6500
    });
    if (response.responseCode !== 200 || typeof response.result !== 'string') throw new Error('quote_http');
    return parseStockQuote(id, response.result as string);
  } catch {
    throw new Error('quote_unavailable');
  } finally {
    request.destroy();
  }
}

function cachedQuote(id: string, raw: string): StockQuote | undefined {
  if (!raw) return undefined;
  try {
    const q = JSON.parse(raw) as StockQuote;
    if (q.id === id && typeof q.name === 'string' && typeof q.price === 'string' &&
      Number(q.price) > 0 && Number.isFinite(q.change) && q.previous > 0 &&
      typeof q.date === 'string' && /^\d{8}$/.test(q.date) && typeof q.time === 'string' &&
      Array.isArray(q.minutes) && Array.isArray(q.prices) && q.minutes.length === q.prices.length &&
      q.minutes.length <= 391 && q.minutes.every((m: number): boolean => Number.isFinite(m)) &&
      q.prices.every((p: number): boolean => Number.isFinite(p) && p > 0)) return q;
  } catch {}
  return undefined;
}

function quoteOrder(q: StockQuote): string {
  return q.quoteStamp ?? (q.date + q.time.replace(':', '') + '00');
}

function refreshClock(stamp: number): string {
  const date = new Date(stamp);
  const now = new Date();
  const two = (value: number): string => String(value).padStart(2, '0');
  const day = date.toDateString() === now.toDateString() ? '' : two(date.getMonth() + 1) + '/' + two(date.getDate()) + ' ';
  return day + two(date.getHours()) + ':' + two(date.getMinutes()) + ':' + two(date.getSeconds());
}

@ObservedV2
export class StockWatch {
  @Trace rows: WatchRow[] = [];
  @Trace expanded: boolean = false;
  @Trace selected: string = '';
  @Trace editing: boolean = false;
  @Trace standalone: boolean = false;
  @Trace loading: boolean = false;
  @Trace error: string = '';
  @Trace lastCompleteAt: number = 0;
  private storage?: WatchStorage;
  private generation: number = 0;

  init(storage: WatchStorage, seed: () => string): void {
    if (this.storage) return;
    this.storage = storage;
    try {
      const saved = storage.read(LIST_KEY);
      const ids = JSON.parse(saved || seed()) as string[];
      if (!Array.isArray(ids)) return;
      const unique = ids.filter((id: string, i: number): boolean =>
        typeof id === 'string' && validId(id) && ids.indexOf(id) === i).slice(0, WATCH_LIMIT);
      this.rows = unique.map((id: string): WatchRow => {
        return { id, quote: cachedQuote(id, storage.read(QUOTE_KEY + id)), stale: true };
      });
    } catch {
      this.rows = [];
    }
    try {
      const savedAt = Number(storage.read(LAST_REFRESH_KEY));
      if (savedAt > 0 && savedAt <= Date.now() && this.rows.length &&
        this.rows.every((r: WatchRow): boolean => !!r.quote)) this.lastCompleteAt = savedAt;
    } catch {}
  }

  refreshText(): string {
    if (this.loading) return '更新中…';
    if (this.error) return this.rows.every((r: WatchRow): boolean => r.stale) ? '更新失败' : '部分更新失败';
    if (this.lastCompleteAt) return '刷新于 ' + refreshClock(this.lastCompleteAt);
    return this.rows.some((r: WatchRow): boolean => !!r.quote) ? '缓存行情' : '等待更新';
  }

  failureText(): string {
    const previous = this.lastCompleteAt ? '上次全部更新 ' + refreshClock(this.lastCompleteAt) + ' · ' : '';
    return previous + this.error;
  }

  visibleRows(): WatchRow[] {
    if (this.selected) return this.rows.filter((row: WatchRow): boolean => row.id === this.selected);
    return this.expanded ? this.rows : this.rows.slice(0, WATCH_PREVIEW_COUNT);
  }

  marketSummary(): string {
    let mainland = '';
    let us = '';
    for (const row of this.visibleRows()) {
      if (row.stale || !row.quote?.marketStatus) continue;
      if (row.id.startsWith('us')) us = row.quote.marketStatus;
      else mainland = row.quote.marketStatus;
    }
    const usLabel = us === '已收盘' || us === '交易中' ? '美股常规盘' : '美股';
    return '腾讯行情' + (mainland ? '  ·  沪深' + mainland : '') + (us ? '  ·  ' + usLabel + us : '');
  }

  back(): boolean {
    if (this.selected) this.selected = '';
    else if (this.editing) this.editing = false;
    else if (this.standalone) this.standalone = false;
    else return false;
    return true;
  }

  async addCandidate(id: string): Promise<void> {
    if (this.rows.some((r: WatchRow): boolean => r.id === id)) return;
    if (this.rows.length >= WATCH_LIMIT) throw new Error('watch_full');
    const quote = await fetchStockQuote(id);
    if (this.editing || this.selected) throw new Error('watch_changed');
    if (this.rows.some((r: WatchRow): boolean => r.id === id)) return;
    const expanded = this.expanded;
    await this.save(this.rows.concat([{ id: id, quote: quote, stale: false }]));
    this.expanded = expanded || this.rows.length > WATCH_PREVIEW_COUNT;
  }

  async save(next: WatchRow[]): Promise<void> {
    if (!this.storage) throw new Error('watch_storage');
    const ids = next.map((row: WatchRow): string => row.id);
    if (ids.length > WATCH_LIMIT || ids.some((id: string, i: number): boolean => !validId(id) || ids.indexOf(id) !== i)) {
      throw new Error('invalid_watchlist');
    }
    await this.storage.write(LIST_KEY, JSON.stringify(ids));
    this.stop();
    this.rows = next;
    this.error = '';
    this.lastCompleteAt = 0;
    void this.storage.write(LAST_REFRESH_KEY, '').catch(() => {});
    this.selected = '';
    this.editing = false;
    this.expanded = false;
  }

  stop(): void {
    this.generation++;
    this.loading = false;
  }

  async refresh(): Promise<void> {
    if (this.loading || this.editing || !this.rows.length) return;
    const generation = ++this.generation;
    this.loading = true;
    const queue = this.rows.slice();
    const worker = async (): Promise<void> => {
      while (queue.length && generation === this.generation) {
        const row = queue.shift()!;
        let quote: StockQuote | undefined;
        try {
          quote = await fetchStockQuote(row.id);
        } catch {}
        if (generation !== this.generation) return;
        if (quote && row.quote && quoteOrder(quote) < quoteOrder(row.quote)) quote = undefined;
        const value = quote ? JSON.stringify(quote) : '';
        const stale = !quote;
        // ArkUI ForEach keeps the original builder arguments for an unchanged key.
        if (row.stale !== stale || (quote && value !== JSON.stringify(row.quote))) {
          const updated: WatchRow = {
            id: row.id, quote: quote ?? row.quote, stale, revision: (row.revision ?? 0) + 1
          };
          this.rows = this.rows.map((r: WatchRow): WatchRow => r.id === row.id ? updated : r);
        }
        if (quote && this.storage) {
          try {
            if (value !== this.storage.read(QUOTE_KEY + row.id)) {
              void this.storage.write(QUOTE_KEY + row.id, value).catch(() => {});
            }
          } catch {}
        }
      }
    };
    try {
      await Promise.all([worker(), worker(), worker()]);
      if (generation !== this.generation) return;
      const failed = this.rows.filter((r: WatchRow): boolean => r.stale);
      if (failed.length) {
        const cached = failed.filter((r: WatchRow): boolean => !!r.quote).length;
        this.error = cached ? cached + ' 只显示缓存' : '';
        if (cached < failed.length) this.error += (cached ? '，' : '') + (failed.length - cached) + ' 只暂无报价';
      } else {
        // This clock is for a completed phone fetch, never the timestamp of a trade.
        this.error = '';
        this.lastCompleteAt = Date.now();
        if (this.storage) {
          void this.storage.write(LAST_REFRESH_KEY, String(this.lastCompleteAt)).catch(() => {});
        }
      }
    } finally {
      if (generation === this.generation) this.loading = false;
    }
  }
}
