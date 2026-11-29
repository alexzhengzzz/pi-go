import type { ActionQuadrant, ActionTaskItem } from './ActionTasks';
import {
  isTaskDueToday,
  isTaskDueWithinDays,
  isTaskOverdue,
  normalizeQuadrant,
  parseDueTimestamp,
} from './ActionTasks';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formProvider } from '@kit.FormKit';

const FORM_KEY = 'form_';
const FORM_MODE_KEY = 'mode_';
const SUMMARY_KEY = 'action_tasks_summary_v4';
const PENDING_TOGGLES_KEY = 'action_tasks_pending_toggles_v2';
const REFRESH_INTERVAL_MS = 5 * 60 * 1000;
const WEEKDAYS: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
const QUADRANT_PRIORITY: Record<string, number> = {
  'Q1': 0,
  'Q2': 1,
  'Q3': 2,
  'Q4': 3,
};

export interface WidgetActionParams {
  destination: string;
  eventId?: string;
  quadrant?: string;
}

export interface WidgetTaskItem {
  id: string;
  title: string;
  owner: string;
  quadrant: ActionQuadrant;
  dueLabel: string;
  dueTone: string;
  dueBucket: string;
  done: boolean;
}

export interface WidgetSnapshot {
  dimension?: number;
  openCount: number;
  overdueCount: number;
  todayCount: number;
  doneTodayCount: number;
  q1Count: number;
  q2Count: number;
  q3Count: number;
  q4Count: number;
  dateLabel: string;
  updatedAt: number;
  tasks: WidgetTaskItem[];
  q1Items: WidgetTaskItem[];
  q2Items: WidgetTaskItem[];
  q3Items: WidgetTaskItem[];
  q4Items: WidgetTaskItem[];
}

interface WidgetBindingPayload {
  dimension: number;
  viewMode: string;
  openCount: number;
  overdueCount: number;
  todayCount: number;
  doneTodayCount: number;
  q1Count: number;
  q2Count: number;
  q3Count: number;
  q4Count: number;
  dateLabel: string;
  updatedAt: number;
  tasksJson: string;
  q1Json: string;
  q2Json: string;
  q3Json: string;
  q4Json: string;
}

export interface WidgetTaskToggle {
  taskId: string;
  done: boolean;
  toggledAt: number;
}

export interface WidgetOverview {
  tasks: ActionTaskItem[];
  nowMs?: number;
}

export interface WidgetToggleResult {
  snapshot: WidgetSnapshot;
  toggled: boolean;
  done: boolean;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

export function formatWidgetDateLabel(nowMs: number = Date.now()): string {
  const now = new Date(nowMs);
  return `${now.getMonth() + 1}月${now.getDate()}日 ${WEEKDAYS[now.getDay()]}`;
}

function formatWidgetDue(dueAt: string, nowMs: number): [string, string] {
  const clean = dueAt.trim();
  if (!clean) return ['', 'none'];
  const ts = parseDueTimestamp(clean);
  if (ts <= 0) return [clean.slice(0, 12), 'normal'];
  if (isTaskOverdue(clean, nowMs)) return ['已逾期', 'overdue'];
  const target = new Date(ts);
  if (isTaskDueToday(clean, nowMs)) {
    return [`今天 ${pad2(target.getHours())}:${pad2(target.getMinutes())}`, 'today'];
  }
  const tomorrowMs = nowMs + 86400000;
  if (isTaskDueToday(clean, tomorrowMs)) {
    return ['明天', 'normal'];
  }
  return [`${target.getMonth() + 1}/${target.getDate()}`, 'normal'];
}

function isSameLocalDay(ts: number, nowMs: number): boolean {
  if (ts <= 0) return false;
  const a = new Date(ts);
  const b = new Date(nowMs);
  return a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate();
}

function toWidgetTask(item: ActionTaskItem, nowMs: number): WidgetTaskItem {
  const dueAt = item.dueAt || '';
  const due = formatWidgetDue(dueAt, nowMs);
  let dueBucket = 'later';
  if (isTaskOverdue(dueAt, nowMs)) {
    dueBucket = 'overdue';
  } else if (isTaskDueToday(dueAt, nowMs)) {
    dueBucket = 'today';
  } else if (isTaskDueWithinDays(dueAt, 7, nowMs)) {
    dueBucket = 'week';
  }
  return {
    id: item.id,
    title: item.title,
    owner: item.owner || '我',
    quadrant: normalizeQuadrant(item.quadrant),
    dueLabel: due[0],
    dueTone: due[1],
    dueBucket: dueBucket,
    done: item.status === 'done',
  };
}

function comparePriority(a: ActionTaskItem, b: ActionTaskItem, nowMs: number): number {
  const aOverdue = isTaskOverdue(a.dueAt || '', nowMs) ? 0 : 1;
  const bOverdue = isTaskOverdue(b.dueAt || '', nowMs) ? 0 : 1;
  if (aOverdue !== bOverdue) return aOverdue - bOverdue;

  const qDiff = (QUADRANT_PRIORITY[normalizeQuadrant(a.quadrant)] ?? 9) -
    (QUADRANT_PRIORITY[normalizeQuadrant(b.quadrant)] ?? 9);
  if (qDiff !== 0) return qDiff;

  const aDueTs = parseDueTimestamp(a.dueAt || '') || Number.MAX_SAFE_INTEGER;
  const bDueTs = parseDueTimestamp(b.dueAt || '') || Number.MAX_SAFE_INTEGER;
  if (aDueTs !== bDueTs) return aDueTs - bDueTs;

  return (b.updatedAt || 0) - (a.updatedAt || 0);
}

export function buildWidgetSnapshot(overview: WidgetOverview): WidgetSnapshot {
  const nowMs = overview.nowMs ?? Date.now();
  const all = Array.isArray(overview.tasks) ? overview.tasks : [];
  const open = all.filter((item: ActionTaskItem): boolean => item && item.status !== 'done');
  const sortedOpen = [...open].sort((a: ActionTaskItem, b: ActionTaskItem): number => comparePriority(a, b, nowMs));

  let overdueCount = 0;
  let todayCount = 0;
  let q1Count = 0;
  let q2Count = 0;
  let q3Count = 0;
  let q4Count = 0;

  const q1Raw: ActionTaskItem[] = [];
  const q2Raw: ActionTaskItem[] = [];
  const q3Raw: ActionTaskItem[] = [];
  const q4Raw: ActionTaskItem[] = [];

  for (const item of sortedOpen) {
    const dueAt = item.dueAt || '';
    if (isTaskOverdue(dueAt, nowMs)) {
      overdueCount += 1;
    } else if (isTaskDueToday(dueAt, nowMs)) {
      todayCount += 1;
    }
    const q = normalizeQuadrant(item.quadrant);
    if (q === 'Q1') {
      q1Count += 1;
      if (q1Raw.length < 3) q1Raw.push(item);
    } else if (q === 'Q2') {
      q2Count += 1;
      if (q2Raw.length < 3) q2Raw.push(item);
    } else if (q === 'Q3') {
      q3Count += 1;
      if (q3Raw.length < 3) q3Raw.push(item);
    } else {
      q4Count += 1;
      if (q4Raw.length < 3) q4Raw.push(item);
    }
  }

  let doneTodayCount = 0;
  for (const item of all) {
    if (item && item.status === 'done' && isSameLocalDay(item.completedAt || item.updatedAt || 0, nowMs)) {
      doneTodayCount += 1;
    }
  }

  return {
    openCount: sortedOpen.length,
    overdueCount: overdueCount,
    todayCount: todayCount,
    doneTodayCount: doneTodayCount,
    q1Count: q1Count,
    q2Count: q2Count,
    q3Count: q3Count,
    q4Count: q4Count,
    dateLabel: formatWidgetDateLabel(nowMs),
    updatedAt: nowMs,
    tasks: sortedOpen.slice(0, 20).map((item: ActionTaskItem): WidgetTaskItem => toWidgetTask(item, nowMs)),
    q1Items: q1Raw.map((item: ActionTaskItem): WidgetTaskItem => toWidgetTask(item, nowMs)),
    q2Items: q2Raw.map((item: ActionTaskItem): WidgetTaskItem => toWidgetTask(item, nowMs)),
    q3Items: q3Raw.map((item: ActionTaskItem): WidgetTaskItem => toWidgetTask(item, nowMs)),
    q4Items: q4Raw.map((item: ActionTaskItem): WidgetTaskItem => toWidgetTask(item, nowMs)),
  };
}

export function applyWidgetTaskToggle(snapshot: WidgetSnapshot, taskId: string, nowMs: number = Date.now()): WidgetToggleResult {
  if (!taskId) return { snapshot: snapshot, toggled: false, done: false };
  let found: WidgetTaskItem | undefined;
  const searchLists: WidgetTaskItem[][] = [
    snapshot.tasks,
    snapshot.q1Items,
    snapshot.q2Items,
    snapshot.q3Items,
    snapshot.q4Items,
  ];
  for (const list of searchLists) {
    const match = list.find((item: WidgetTaskItem): boolean => item.id === taskId);
    if (match) {
      found = match;
      break;
    }
  }
  if (!found) return { snapshot: snapshot, toggled: false, done: false };

  const nextDone = !found.done;
  const delta = nextDone ? -1 : 1;
  const mapList = (list: WidgetTaskItem[]): WidgetTaskItem[] => list.map((item: WidgetTaskItem): WidgetTaskItem => {
    if (item.id !== taskId) return item;
    return {
      id: item.id,
      title: item.title,
      owner: item.owner,
      quadrant: item.quadrant,
      dueLabel: item.dueLabel,
      dueTone: item.dueTone,
      dueBucket: item.dueBucket,
      done: nextDone,
    };
  });

  const nextSnapshot: WidgetSnapshot = {
    openCount: Math.max(0, snapshot.openCount + delta),
    overdueCount: found.dueTone === 'overdue' ? Math.max(0, snapshot.overdueCount + delta) : snapshot.overdueCount,
    todayCount: found.dueTone === 'today' ? Math.max(0, snapshot.todayCount + delta) : snapshot.todayCount,
    doneTodayCount: Math.max(0, snapshot.doneTodayCount - delta),
    q1Count: found.quadrant === 'Q1' ? Math.max(0, snapshot.q1Count + delta) : snapshot.q1Count,
    q2Count: found.quadrant === 'Q2' ? Math.max(0, snapshot.q2Count + delta) : snapshot.q2Count,
    q3Count: found.quadrant === 'Q3' ? Math.max(0, snapshot.q3Count + delta) : snapshot.q3Count,
    q4Count: found.quadrant === 'Q4' ? Math.max(0, snapshot.q4Count + delta) : snapshot.q4Count,
    dateLabel: formatWidgetDateLabel(nowMs),
    updatedAt: nowMs,
    tasks: mapList(snapshot.tasks),
    q1Items: mapList(snapshot.q1Items),
    q2Items: mapList(snapshot.q2Items),
    q3Items: mapList(snapshot.q3Items),
    q4Items: mapList(snapshot.q4Items),
  };
  return { snapshot: nextSnapshot, toggled: true, done: nextDone };
}

export function emptyWidgetSnapshot(nowMs: number = Date.now()): WidgetSnapshot {
  return {
    openCount: 0,
    overdueCount: 0,
    todayCount: 0,
    doneTodayCount: 0,
    q1Count: 0,
    q2Count: 0,
    q3Count: 0,
    q4Count: 0,
    dateLabel: formatWidgetDateLabel(nowMs),
    updatedAt: 0,
    tasks: [],
    q1Items: [],
    q2Items: [],
    q3Items: [],
    q4Items: [],
  };
}

function widgetStore(context: common.Context): preferences.Preferences | undefined {
  if (!preferences.isStorageTypeSupported(preferences.StorageType.GSKV)) return undefined;
  return preferences.getPreferencesSync(context, { name: 'pigo_inbox_widget', storageType: preferences.StorageType.GSKV });
}

function normalizeTaskList(raw?: WidgetTaskItem[], limit: number = 20): WidgetTaskItem[] {
  if (!Array.isArray(raw)) return [];
  const out: WidgetTaskItem[] = [];
  for (const item of raw) {
    if (!item || typeof item.id !== 'string' || typeof item.title !== 'string') continue;
    out.push({
      id: item.id,
      title: item.title,
      owner: typeof item.owner === 'string' && item.owner ? item.owner : '我',
      quadrant: normalizeQuadrant(item.quadrant),
      dueLabel: typeof item.dueLabel === 'string' ? item.dueLabel : '',
      dueTone: typeof item.dueTone === 'string' ? item.dueTone : 'none',
      dueBucket: typeof item.dueBucket === 'string' && item.dueBucket ? item.dueBucket : 'later',
      done: Boolean(item.done),
    });
    if (out.length >= limit) break;
  }
  return out;
}

function normalizeSnapshot(parsed?: Partial<WidgetSnapshot>): WidgetSnapshot {
  const base = emptyWidgetSnapshot();
  if (!parsed) return base;
  return {
    openCount: Number(parsed.openCount ?? 0),
    overdueCount: Number(parsed.overdueCount ?? 0),
    todayCount: Number(parsed.todayCount ?? 0),
    doneTodayCount: Number(parsed.doneTodayCount ?? 0),
    q1Count: Number(parsed.q1Count ?? 0),
    q2Count: Number(parsed.q2Count ?? 0),
    q3Count: Number(parsed.q3Count ?? 0),
    q4Count: Number(parsed.q4Count ?? 0),
    dateLabel: typeof parsed.dateLabel === 'string' && parsed.dateLabel ? parsed.dateLabel : base.dateLabel,
    updatedAt: Number(parsed.updatedAt ?? 0),
    tasks: normalizeTaskList(parsed.tasks, 20),
    q1Items: normalizeTaskList(parsed.q1Items, 3),
    q2Items: normalizeTaskList(parsed.q2Items, 3),
    q3Items: normalizeTaskList(parsed.q3Items, 3),
    q4Items: normalizeTaskList(parsed.q4Items, 3),
  };
}

function readSnapshot(store?: preferences.Preferences): WidgetSnapshot {
  const saved = store?.getSync(SUMMARY_KEY, '') as string | undefined;
  if (!saved) return emptyWidgetSnapshot();
  try {
    return normalizeSnapshot(JSON.parse(saved) as Partial<WidgetSnapshot>);
  } catch {
    return emptyWidgetSnapshot();
  }
}

function readFormDimension(store: preferences.Preferences | undefined, id: string): number {
  const raw = store?.getSync(FORM_KEY + id, 3);
  if (typeof raw === 'number' && raw >= 1 && raw <= 7) return raw;
  return 3;
}

function normalizeViewMode(mode?: string): string {
  if (mode === 'owner' || mode === 'time') return mode;
  return 'quadrant';
}

function readFormMode(store: preferences.Preferences | undefined, id: string): string {
  const raw = store?.getSync(FORM_MODE_KEY + id, 'quadrant');
  return typeof raw === 'string' ? normalizeViewMode(raw) : 'quadrant';
}

function binding(snapshot: WidgetSnapshot, dimension: number = 3, viewMode: string = 'quadrant'): formBindingData.FormBindingData {
  const payload: WidgetBindingPayload = {
    dimension: dimension,
    viewMode: normalizeViewMode(viewMode),
    openCount: snapshot.openCount,
    overdueCount: snapshot.overdueCount,
    todayCount: snapshot.todayCount,
    doneTodayCount: snapshot.doneTodayCount,
    q1Count: snapshot.q1Count,
    q2Count: snapshot.q2Count,
    q3Count: snapshot.q3Count,
    q4Count: snapshot.q4Count,
    dateLabel: snapshot.dateLabel || formatWidgetDateLabel(),
    updatedAt: snapshot.updatedAt,
    tasksJson: JSON.stringify(snapshot.tasks),
    q1Json: JSON.stringify(snapshot.q1Items),
    q2Json: JSON.stringify(snapshot.q2Items),
    q3Json: JSON.stringify(snapshot.q3Items),
    q4Json: JSON.stringify(snapshot.q4Items),
  };
  return formBindingData.createFormBindingData(payload);
}

function snapshotSignature(snapshot: WidgetSnapshot): string {
  const sig: WidgetSnapshot = {
    openCount: snapshot.openCount,
    overdueCount: snapshot.overdueCount,
    todayCount: snapshot.todayCount,
    doneTodayCount: snapshot.doneTodayCount,
    q1Count: snapshot.q1Count,
    q2Count: snapshot.q2Count,
    q3Count: snapshot.q3Count,
    q4Count: snapshot.q4Count,
    dateLabel: snapshot.dateLabel,
    updatedAt: 0,
    tasks: snapshot.tasks,
    q1Items: snapshot.q1Items,
    q2Items: snapshot.q2Items,
    q3Items: snapshot.q3Items,
    q4Items: snapshot.q4Items,
  };
  return JSON.stringify(sig);
}

export function inboxFormData(context: common.Context, id?: string, dimension?: number): formBindingData.FormBindingData {
  try {
    const store = widgetStore(context);
    const snapshot = readSnapshot(store);
    snapshot.dateLabel = formatWidgetDateLabel();
    const resolvedDim = dimension ?? (id ? readFormDimension(store, id) : 3);
    const resolvedMode = id ? readFormMode(store, id) : 'quadrant';
    return binding(snapshot, resolvedDim, resolvedMode);
  } catch {
    return binding(emptyWidgetSnapshot(), dimension ?? 3, 'quadrant');
  }
}

export function registerInboxForm(context: common.Context, id: string, active: boolean, dimension?: number): void {
  if (!/^\d+$/.test(id)) return;
  try {
    const store = widgetStore(context);
    if (active) {
      const existing = readFormDimension(store, id);
      store?.putSync(FORM_KEY + id, dimension ?? existing);
    } else {
      store?.deleteSync(FORM_KEY + id);
      store?.deleteSync(FORM_MODE_KEY + id);
    }
  } catch { /* The system can still open the app from the card. */ }
}

export async function setWidgetFormMode(context: common.Context, formId: string, mode: string): Promise<void> {
  if (!/^\d+$/.test(formId)) return;
  try {
    const store = widgetStore(context);
    if (!store) return;
    const normalized = normalizeViewMode(mode);
    store.putSync(FORM_MODE_KEY + formId, normalized);
    const snapshot = readSnapshot(store);
    snapshot.dateLabel = formatWidgetDateLabel();
    const dim = readFormDimension(store, formId);
    await formProvider.updateForm(formId, binding(snapshot, dim, normalized)).catch((): void => {});
  } catch { /* Ignore background mode persistence errors. */ }
}

function readPendingToggles(store?: preferences.Preferences): WidgetTaskToggle[] {
  const raw = store?.getSync(PENDING_TOGGLES_KEY, '') as string | undefined;
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as WidgetTaskToggle[];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function drainWidgetTaskToggles(context: common.Context): WidgetTaskToggle[] {
  try {
    const store = widgetStore(context);
    if (!store) return [];
    const toggles = readPendingToggles(store);
    if (toggles.length > 0) {
      store.putSync(PENDING_TOGGLES_KEY, '[]');
    }
    return toggles;
  } catch {
    return [];
  }
}

export async function toggleWidgetTaskDone(context: common.Context, taskId: string): Promise<void> {
  try {
    const store = widgetStore(context);
    if (!store || !taskId) return;
    const current = readSnapshot(store);
    const nowMs = Date.now();
    const result = applyWidgetTaskToggle(current, taskId, nowMs);
    if (!result.toggled) return;

    store.putSync(SUMMARY_KEY, JSON.stringify(result.snapshot));
    const pending = readPendingToggles(store).filter((entry: WidgetTaskToggle): boolean => entry.taskId !== taskId);
    pending.push({ taskId: taskId, done: result.done, toggledAt: nowMs });
    store.putSync(PENDING_TOGGLES_KEY, JSON.stringify(pending.slice(-50)));

    const keys = Object.keys(store.getAllSync()).filter((key: string): boolean => key.startsWith(FORM_KEY));
    await Promise.all(keys.map((key: string): Promise<void> => {
      const formId = key.slice(FORM_KEY.length);
      const dim = readFormDimension(store, formId);
      const mode = readFormMode(store, formId);
      return formProvider.updateForm(formId, binding(result.snapshot, dim, mode)).catch((): void => {});
    }));
  } catch { /* Keep the widget responsive even if background storage fails. */ }
}

export class InboxWidget {
  private publishing: boolean = false;
  private queued?: WidgetSnapshot;

  async publish(context: common.Context, input: WidgetSnapshot): Promise<void> {
    this.queued = normalizeSnapshot(input);
    if (this.publishing) return;
    this.publishing = true;
    try {
      const store = widgetStore(context);
      if (!store) return;
      while (this.queued) {
        const snapshot = this.queued;
        this.queued = undefined;
        const previous = readSnapshot(store);
        const contentChanged = snapshotSignature(snapshot) !== snapshotSignature(previous);
        if (!contentChanged && snapshot.updatedAt - previous.updatedAt < REFRESH_INTERVAL_MS) continue;
        store.putSync(SUMMARY_KEY, JSON.stringify(snapshot));
        const keys = Object.keys(store.getAllSync()).filter((key: string): boolean => key.startsWith(FORM_KEY));
        await Promise.all(keys.map((key: string): Promise<void> => {
          const formId = key.slice(FORM_KEY.length);
          const dim = readFormDimension(store, formId);
          const mode = readFormMode(store, formId);
          return formProvider.updateForm(formId, binding(snapshot, dim, mode)).catch((): void => {});
        }));
      }
    } catch { /* A widget update must leave the in-app board usable. */ }
    finally { this.publishing = false; }
  }
}
