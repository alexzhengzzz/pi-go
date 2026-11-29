import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

export function actionKey(parts: string[]): string {
  const hash = cryptoFramework.createMd('SHA256');
  hash.updateSync({ data: new util.TextEncoder().encodeInto(JSON.stringify(parts)) });
  return Array.from(hash.digestSync().data, (byte: number): string => byte.toString(16).padStart(2, '0')).join('');
}

export type ActionQuadrant = 'Q1' | 'Q2' | 'Q3' | 'Q4';

export interface ActionDraftItem {
  localId: string;
  title: string;
  plan: string;
  owner: string;
  quadrant: ActionQuadrant;
  dueAt: string;
  remindAt: string;
  addToCalendar: boolean;
}

export interface ActionTaskDraft {
  title: string;
  items: ActionDraftItem[];
}

export interface ActionTaskItem {
  id: string;
  title: string;
  plan: string;
  owner: string;
  quadrant: ActionQuadrant;
  dueAt: string;
  remindAt: string;
  addToCalendar: boolean;
  calendarEventId: string;
  calendarSynced: boolean;
  status: string;
  sourceSessionId: string;
  cwd: string;
  createdAt: number;
  updatedAt: number;
  completedAt: number;
  computerId: string;
  computerName: string;
}

export interface QuickDatePreset {
  label: string;
  value: string;
}

interface RawDraftPayload {
  title?: string;
  items?: RawDraftItem[];
}

interface RawDraftItem {
  title?: string;
  plan?: string;
  owner?: string;
  quadrant?: string;
  dueAt?: string;
  due?: string;
  deadline?: string;
  remindAt?: string;
  addToCalendar?: boolean;
}

export const ALL_QUADRANTS: ActionQuadrant[] = ['Q1', 'Q2', 'Q3', 'Q4'];

export function normalizeQuadrant(value?: string): ActionQuadrant {
  const upper = (value ?? '').trim().toUpperCase();
  if (upper === 'Q1') return 'Q1';
  if (upper === 'Q2') return 'Q2';
  if (upper === 'Q3') return 'Q3';
  if (upper === 'Q4') return 'Q4';
  return 'Q2';
}

export function nextQuadrant(current: ActionQuadrant): ActionQuadrant {
  if (current === 'Q1') return 'Q2';
  if (current === 'Q2') return 'Q3';
  if (current === 'Q3') return 'Q4';
  return 'Q1';
}

export function quadrantShortLabel(q: ActionQuadrant): string {
  if (q === 'Q1') return '重要紧急';
  if (q === 'Q2') return '重要不急';
  if (q === 'Q3') return '紧急不重';
  return '暂缓待定';
}

export function quadrantHint(q: ActionQuadrant): string {
  if (q === 'Q1') return '立即推进';
  if (q === 'Q2') return '排期推进';
  if (q === 'Q3') return '委托跟进';
  return '暂缓/不做';
}

export function quadrantTitle(q: ActionQuadrant): string {
  if (q === 'Q1') return '重要且紧急 · 立即推进';
  if (q === 'Q2') return '重要不紧急 · 排期推进';
  if (q === 'Q3') return '紧急不重要 · 委托跟进';
  return '不重要不紧急 · 暂缓';
}

export function quadrantColorHex(q: ActionQuadrant): string {
  if (q === 'Q1') return '#D9383A';
  if (q === 'Q2') return '#2563EB';
  if (q === 'Q3') return '#D97706';
  return '#6B7280';
}

export function quadrantTintHex(q: ActionQuadrant, dark: boolean): string {
  if (q === 'Q1') return dark ? '#3B191B' : '#FDECEC';
  if (q === 'Q2') return dark ? '#172544' : '#EAF1FF';
  if (q === 'Q3') return dark ? '#3B2811' : '#FEF3E2';
  return dark ? '#26292E' : '#F1F2F4';
}

export function isSelfOwner(owner: string): boolean {
  const normalized = owner.trim().toLowerCase();
  return normalized === '我' || normalized === '我自己' || normalized === 'me' || normalized === 'self';
}

export function isTaskDraftLanguage(language?: string): boolean {
  const lower = (language ?? '').trim().toLowerCase();
  return lower === 'pigo-tasks' || lower === 'pigo-action-draft';
}

export function parseActionTaskDraft(raw: string): ActionTaskDraft | undefined {
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  let parsed: RawDraftPayload | RawDraftItem[];
  try {
    parsed = JSON.parse(trimmed) as RawDraftPayload | RawDraftItem[];
  } catch {
    return undefined;
  }
  const rawItems: RawDraftItem[] = Array.isArray(parsed)
    ? parsed
    : (Array.isArray(parsed.items) ? parsed.items : []);
  if (!rawItems.length) return undefined;
  const title = !Array.isArray(parsed) && typeof parsed.title === 'string' && parsed.title.trim()
    ? parsed.title.trim()
    : '待办事项草案';
  const items: ActionDraftItem[] = [];
  for (let i = 0; i < rawItems.length && items.length < 50; i++) {
    const entry = rawItems[i];
    if (!entry || typeof entry !== 'object') continue;
    const itemTitle = typeof entry.title === 'string' ? entry.title.trim() : '';
    if (!itemTitle) continue;
    const owner = typeof entry.owner === 'string' && entry.owner.trim() ? entry.owner.trim() : '我';
    const dueRaw = typeof entry.dueAt === 'string'
      ? entry.dueAt
      : (typeof entry.due === 'string' ? entry.due : (typeof entry.deadline === 'string' ? entry.deadline : ''));
    const plan = typeof entry.plan === 'string' ? entry.plan.trim() : '';
    const remindAt = typeof entry.remindAt === 'string' ? entry.remindAt.trim() : '';
    const addToCalendar = typeof entry.addToCalendar === 'boolean' ? entry.addToCalendar : isSelfOwner(owner);
    items.push({
      localId: `draft-${i + 1}-${itemTitle.slice(0, 8)}`,
      title: itemTitle,
      plan: plan,
      owner: owner,
      quadrant: normalizeQuadrant(entry.quadrant),
      dueAt: dueRaw.trim(),
      remindAt: remindAt,
      addToCalendar: addToCalendar,
    });
  }
  if (!items.length) return undefined;
  return { title: title, items: items };
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function formatLocalDateTime(date: Date): string {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())} ${pad2(date.getHours())}:${pad2(date.getMinutes())}`;
}

export function formatLocalDate(date: Date): string {
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`;
}

export function parseDueTimestamp(dueAt: string): number {
  const clean = dueAt.trim();
  if (!clean) return 0;
  const match = /^(\d{4})-(\d{1,2})-(\d{1,2})(?:[T\s](\d{1,2}):(\d{2}))?/.exec(clean);
  if (match) {
    const year = Number(match[1]);
    const month = Number(match[2]) - 1;
    const day = Number(match[3]);
    const hour = match[4] !== undefined ? Number(match[4]) : 18;
    const minute = match[5] !== undefined ? Number(match[5]) : 0;
    return new Date(year, month, day, hour, minute, 0, 0).getTime();
  }
  const ts = Date.parse(clean);
  return Number.isFinite(ts) ? ts : 0;
}

export function isTaskOverdue(dueAt: string, nowMs: number = Date.now()): boolean {
  const ts = parseDueTimestamp(dueAt);
  return ts > 0 && ts < nowMs;
}

export function isTaskDueToday(dueAt: string, nowMs: number = Date.now()): boolean {
  const ts = parseDueTimestamp(dueAt);
  if (ts <= 0) return false;
  const now = new Date(nowMs);
  const target = new Date(ts);
  return now.getFullYear() === target.getFullYear() &&
    now.getMonth() === target.getMonth() &&
    now.getDate() === target.getDate();
}

export function isTaskDueWithinDays(dueAt: string, days: number, nowMs: number = Date.now()): boolean {
  const ts = parseDueTimestamp(dueAt);
  if (ts <= 0) return false;
  return ts >= nowMs && ts <= nowMs + days * 86400000;
}

export function shiftDueDate(dueAt: string, days: number, nowMs: number = Date.now()): string {
  const baseTs = parseDueTimestamp(dueAt);
  const base = baseTs > 0 ? new Date(baseTs) : new Date(nowMs);
  if (baseTs <= 0) {
    base.setHours(18, 0, 0, 0);
  }
  base.setDate(base.getDate() + days);
  return formatLocalDateTime(base);
}

export function quickDuePresets(nowMs: number = Date.now()): QuickDatePreset[] {
  const today = new Date(nowMs);
  today.setHours(18, 0, 0, 0);

  const tomorrow = new Date(today.getTime());
  tomorrow.setDate(tomorrow.getDate() + 1);

  const friday = new Date(today.getTime());
  const day = friday.getDay();
  const diffToFri = day <= 5 ? (5 - day) : 6;
  friday.setDate(friday.getDate() + (diffToFri === 0 ? 7 : diffToFri));

  const nextMon = new Date(today.getTime());
  const diffToMon = (8 - nextMon.getDay()) % 7 || 7;
  nextMon.setDate(nextMon.getDate() + diffToMon);

  const plus3 = new Date(today.getTime());
  plus3.setDate(plus3.getDate() + 3);

  return [
    { label: '今天 18:00', value: formatLocalDateTime(today) },
    { label: '明天 18:00', value: formatLocalDateTime(tomorrow) },
    { label: '本周五 18:00', value: formatLocalDateTime(friday) },
    { label: '下周一 18:00', value: formatLocalDateTime(nextMon) },
    { label: '+3 天', value: formatLocalDateTime(plus3) },
  ];
}

export function formatDueShort(dueAt: string, nowMs: number = Date.now()): string {
  if (!dueAt.trim()) return '待定';
  const ts = parseDueTimestamp(dueAt);
  if (ts <= 0) return dueAt.trim();
  const target = new Date(ts);
  const timePart = `${pad2(target.getHours())}:${pad2(target.getMinutes())}`;
  if (isTaskDueToday(dueAt, nowMs)) return `今天 ${timePart}`;
  const tomorrowMs = nowMs + 86400000;
  if (isTaskDueToday(dueAt, tomorrowMs)) return `明天 ${timePart}`;
  return `${target.getMonth() + 1}/${target.getDate()} ${timePart}`;
}
