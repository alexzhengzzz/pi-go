import type { preferences } from '@kit.ArkData';

export type PageId = 'info' | 'stock' | 'daily' | 'starred' | 'ai' | 'todo' | 'meditation' | 'console';
type ActionId = 'card' | 'send' | 'create' | 'done' | 'decompose' | 'practice' | 'breathe' | 'mix' | 'scene';
type UsageId = PageId | ActionId;

interface Feature {
  id: UsageId;
  label: string;
}

const PAGES: Feature[] = [
  { id: 'info', label: '综合资讯' }, { id: 'stock', label: '盯盘' },
  { id: 'daily', label: '日报' }, { id: 'starred', label: '收藏' },
  { id: 'ai', label: 'AI 动态' }, { id: 'todo', label: '待办' },
  { id: 'meditation', label: '静心' }, { id: 'console', label: '会话接管' }
];

const ACTIONS: Feature[] = [
  { id: 'card', label: '打开卡片' }, { id: 'send', label: '发送消息' },
  { id: 'create', label: '新建待办' }, { id: 'done', label: '完成待办' },
  { id: 'decompose', label: 'AI 拆解' }, { id: 'practice', label: '开始冥想' },
  { id: 'breathe', label: '呼吸练习' }, { id: 'mix', label: '打开混音' },
  { id: 'scene', label: '切换场景' }
];

const FEATURES = PAGES.concat(ACTIONS);
const RETENTION = 30;

interface UsageDay {
  date: number;
  counts: Record<string, number>;
}

export interface UsageRow {
  label: string;
  count: number;
  days: number;
  rate: number;
}

export interface DailyUsage {
  date: number;
  visits: number;
  operations: number;
}

export interface UsageReport {
  activeDays: number;
  daily: DailyUsage[];
  visits: number;
  operations: number;
  pages: UsageRow[];
  actions: UsageRow[];
}

// Compare local calendar dates, including across daylight-saving transitions.
function localDate(now: number, offset: number = 0): number {
  const date = new Date(now);
  date.setDate(date.getDate() + offset);
  return date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate();
}

function recent(days: UsageDay[], span: number, now: number): UsageDay[] {
  const first = localDate(now, 1 - span);
  const last = localDate(now);
  return days.filter((day: UsageDay): boolean => day.date >= first && day.date <= last);
}

function readDays(raw: string, now: number): UsageDay[] {
  const parsed = JSON.parse(raw) as UsageDay[];
  if (!Array.isArray(parsed)) return [];
  const days: UsageDay[] = [];
  for (const day of parsed) {
    if (!day || !Number.isInteger(day.date) || !day.counts || days.some((d: UsageDay): boolean => d.date === day.date)) continue;
    const counts: Record<string, number> = {};
    for (const feature of FEATURES) {
      const count = day.counts[feature.id];
      if (Number.isSafeInteger(count) && count > 0) counts[feature.id] = count;
    }
    if (Object.keys(counts).length) days.push({ date: day.date, counts });
  }
  return recent(days, RETENTION, now);
}

function rows(features: Feature[], days: UsageDay[]): UsageRow[] {
  return features.map((feature: Feature): UsageRow => {
    let count = 0;
    let used = 0;
    for (const day of days) {
      const hits = day.counts[feature.id] ?? 0;
      count += hits;
      if (hits > 0) used++;
    }
    return { label: feature.label, count, days: used, rate: days.length ? Math.round(100 * used / days.length) : 0 };
  }).sort((a: UsageRow, b: UsageRow): number => b.days - a.days || b.count - a.count);
}

function hits(day: UsageDay, features: Feature[]): number {
  return features.reduce((total: number, item: Feature): number => total + (day.counts[item.id] ?? 0), 0);
}

@ObservedV2
export class UsageStats {
  @Trace enabled: boolean = false;
  @Trace notice: string = '';
  @Trace private days: UsageDay[] = [];
  private storage?: preferences.Preferences;
  private revision: number = 0;

  connect(open: () => preferences.Preferences): void {
    if (this.storage) return;
    try {
      const storage = open();
      this.enabled = storage.getSync('enabled', true) === true;
      const raw = storage.getSync('days_v1', '[]') as string;
      this.storage = storage;
      this.notice = '';
      this.days = readDays(raw, Date.now());
      if (raw !== JSON.stringify(this.days)) void this.save();
    } catch {
      this.notice = '无法读取本机统计数据';
    }
  }

  refresh(): void {
    const days = recent(this.days, RETENTION, Date.now());
    const expired = days.length !== this.days.length;
    this.days = days;
    if (expired) void this.save();
  }

  record(id: UsageId): void {
    if (!this.enabled || !this.storage || !FEATURES.some((item: Feature): boolean => item.id === id)) return;
    const now = Date.now();
    const date = localDate(now);
    const days = recent(this.days, RETENTION, now);
    let today = days.find((day: UsageDay): boolean => day.date === date);
    if (!today) {
      today = { date, counts: {} };
      days.push(today);
    }
    today.counts[id] = (today.counts[id] ?? 0) + 1;
    this.days = days;
    void this.save();
  }

  report(span: number): UsageReport {
    const now = Date.now();
    const days = recent(this.days, span, now);
    const daily: DailyUsage[] = [];
    let visits = 0;
    let operations = 0;
    // Leave missing dates on the time axis without treating them as active days.
    for (let offset = 1 - span; offset <= 0; offset++) {
      const date = localDate(now, offset);
      const day = days.find((item: UsageDay): boolean => item.date === date);
      const point: DailyUsage = {
        date, visits: day ? hits(day, PAGES) : 0, operations: day ? hits(day, ACTIONS) : 0
      };
      daily.push(point);
      visits += point.visits;
      operations += point.operations;
    }
    return { activeDays: days.length, daily, visits, operations, pages: rows(PAGES, days), actions: rows(ACTIONS, days) };
  }

  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
    void this.save();
  }

  clear(): void {
    this.days = [];
    void this.save();
  }

  private async save(): Promise<void> {
    const revision = ++this.revision;
    try {
      if (!this.storage) throw new Error('usage_unavailable');
      this.storage.putSync('enabled', this.enabled);
      this.storage.putSync('days_v1', JSON.stringify(this.days));
      await this.storage.flush();
      if (revision === this.revision) this.notice = '';
    } catch {
      if (revision === this.revision) this.notice = '无法保存统计更改，重启后可能丢失';
    }
  }
}

// All windows in this process contribute to the same device-local counters.
export const usageStats = new UsageStats();
