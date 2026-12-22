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

interface RawDraftGroup {
  quadrant?: string;
  name?: string;
  key?: string;
  title?: string;
  items?: RawDraftItem[];
  tasks?: RawDraftItem[];
  todos?: RawDraftItem[];
  actions?: RawDraftItem[];
}

interface RawDraftQuadrantMap {
  Q1?: RawDraftItem[];
  Q2?: RawDraftItem[];
  Q3?: RawDraftItem[];
  Q4?: RawDraftItem[];
  q1?: RawDraftItem[];
  q2?: RawDraftItem[];
  q3?: RawDraftItem[];
  q4?: RawDraftItem[];
}

interface RawDraftPayload extends RawDraftQuadrantMap {
  title?: string;
  topic?: string;
  name?: string;
  items?: RawDraftItem[];
  tasks?: RawDraftItem[];
  todos?: RawDraftItem[];
  actions?: RawDraftItem[];
  list?: RawDraftItem[];
  draft?: RawDraftItem[];
  actionItems?: RawDraftItem[];
  action_items?: RawDraftItem[];
  quadrants?: RawDraftQuadrantMap | RawDraftGroup[];
}

interface RawDraftItem {
  title?: string;
  task?: string;
  name?: string;
  item?: string;
  subject?: string;
  summary?: string;
  content?: string;
  plan?: string | string[];
  actionPlan?: string | string[];
  action_plan?: string | string[];
  action?: string | string[];
  steps?: string | string[];
  description?: string;
  detail?: string;
  details?: string;
  nextStep?: string;
  next_step?: string;
  owner?: string;
  assignee?: string;
  responsible?: string;
  person?: string;
  pic?: string;
  quadrant?: string;
  priority?: string;
  category?: string;
  dueAt?: string;
  due?: string;
  deadline?: string;
  due_at?: string;
  dueDate?: string;
  due_date?: string;
  closeTime?: string;
  close_time?: string;
  closeAt?: string;
  close_at?: string;
  targetDate?: string;
  eta?: string;
  remindAt?: string;
  remind_at?: string;
  reminder?: string;
  addToCalendar?: boolean;
  add_to_calendar?: boolean;
}

interface TaggedRawDraftItem {
  entry: RawDraftItem;
  fallbackQuadrant: string;
}

export const TASK_DRAFT_FORMAT_GUIDE =
  '请严格使用 ```pigo-tasks JSON 代码块输出结构化待办草案（必须是合法 JSON，不要附带注释或多余文字）：\n' +
  '{"title":"待办主题","items":[{"title":"具体事项标题","plan":"可执行行动计划（未拍板可在开头标注 [待决策] 并简写备选方向）","owner":"我","quadrant":"Q1","dueAt":"2026-12-03 18:00","remindAt":"","addToCalendar":true}]}。\n' +
  '字段要求：quadrant 仅取 Q1（重要紧急）/ Q2（重要不急）/ Q3（紧急不重）/ Q4（暂缓待定）；dueAt 格式为 YYYY-MM-DD HH:mm 或留空；owner 填具体责任人或“我”；items 必须是非空数组。';

// 「一句话 AI 拆解」的 system 提示词：让直连大模型把一句话拆成 pigo-tasks 草案。
export const AI_TASK_DECOMPOSE_PROMPT =
  '你是待办拆解助手。把用户给出的一句话分解成 1-6 条可独立闭环的待办事项，按四象限（Q1-Q4）给出事项标题、行动计划、责任人和闭环时间。\n' +
  '时间信息以当前日期时间为基准推算成 YYYY-MM-DD HH:mm；「周五/下周一」这类相对日期必须按给出的星期对齐；推算出的时刻若今天已过，顺延到明天同一时刻；句子没提到时间就留空。\n' +
  '未拍板的事项在 plan 开头标注 [待决策] 并简写备选方向。\n' +
  '句子里的并列内容（顿号、分号、逗号、“和”等）通常对应多条事项。除代码块外不要输出任何其他文字。\n\n' +
  TASK_DRAFT_FORMAT_GUIDE;

const WEEKDAY_NAMES: string[] = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];

// 推算「周五/下周一」这类相对时间需要当天星期与当前时刻基准，调用时拼进 system 提示词。
// 直接给出未来七天日期对照表，避免模型自行做星期算术出错。
export function aiTaskDecomposeSystemPrompt(nowMs: number = Date.now()): string {
  const now = new Date(nowMs);
  const days: string[] = [];
  for (let i = 0; i < 7; i++) {
    const day = new Date(nowMs + i * 86400000);
    days.push(`${formatLocalDate(day)} ${WEEKDAY_NAMES[day.getDay()]}${i === 0 ? '（今天）' : ''}`);
  }
  const weekRule = now.getDay() === 0
    ? '今天是周日，「下周X」与「周X」同义，都指明天开始的那一周。'
    : '「周X/本周X」指对照表里最近的那个周X；「下周X」在它基础上再加 7 天。';
  return `${AI_TASK_DECOMPOSE_PROMPT}\n当前时间：${formatLocalDateTime(now)}（${WEEKDAY_NAMES[now.getDay()]}）。\n` +
    `未来七天日期对照：${days.join('、')}。\n${weekRule}「周X/下周X」类闭环日期必须从对照表取；「月底前/年底」等其他表述按当前日期推算。`;
}

// 从模型回复全文中提取 ```pigo-tasks 围栏代码块的内容（未闭合的尾随块也接受，
// 兼容流式中断）。找不到时返回空串，由调用方决定是否整段兜底解析。
export function findTaskDraftBlock(source: string): string {
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  let fence = '';
  let language = '';
  let buffer: string[] = [];
  const closeFence = (text: string): string => {
    if (isTaskDraftLanguage(language) && text.trim()) return text.trim();
    return '';
  };
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (fence) {
      const close = /^ {0,3}(`{3,}|~{3,})\s*$/.exec(line);
      if (close && close[1][0] === fence[0] && close[1].length >= fence.length) {
        const hit = closeFence(buffer.join('\n'));
        if (hit) return hit;
        buffer = [];
        fence = '';
        language = '';
      } else {
        buffer.push(line);
      }
      continue;
    }
    const start = /^ {0,3}(`{3,}|~{3,})\s*([^\s`~]*).*$/.exec(line);
    if (start) {
      fence = start[1];
      language = start[2];
      buffer = [];
    }
  }
  if (fence) return closeFence(buffer.join('\n'));
  return '';
}

export const ALL_QUADRANTS: ActionQuadrant[] = ['Q1', 'Q2', 'Q3', 'Q4'];

export function normalizeQuadrant(value?: string): ActionQuadrant {
  const raw = (value ?? '').trim();
  const upper = raw.toUpperCase();
  if (upper === 'Q1' || /^Q1\b/.test(upper) || upper.startsWith('Q1') || upper === 'P0' || upper === 'P1') return 'Q1';
  if (upper === 'Q2' || /^Q2\b/.test(upper) || upper.startsWith('Q2') || upper === 'P2') return 'Q2';
  if (upper === 'Q3' || /^Q3\b/.test(upper) || upper.startsWith('Q3') || upper === 'P3') return 'Q3';
  if (upper === 'Q4' || /^Q4\b/.test(upper) || upper.startsWith('Q4') || upper === 'P4') return 'Q4';
  if (raw.includes('不重要不紧急') || raw.includes('不重要且不紧急') || raw.includes('暂缓') || raw.includes('第四象限')) return 'Q4';
  if (raw.includes('重要且紧急') || raw.includes('重要紧急') || raw.includes('第一象限')) return 'Q1';
  if (raw.includes('重要不紧急') || raw.includes('重要不急') || raw.includes('第二象限')) return 'Q2';
  if (raw.includes('紧急不重要') || raw.includes('紧急不重') || raw.includes('第三象限')) return 'Q3';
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

export function quadrantColorHex(q: ActionQuadrant, dark: boolean = false): string {
  if (q === 'Q1') return dark ? '#F2AAA0' : '#993E32';
  if (q === 'Q2') return dark ? '#ACCAEE' : '#1B365D';
  if (q === 'Q3') return dark ? '#E3BC82' : '#805821';
  return dark ? '#D6D4C9' : '#504E49';
}

export function quadrantTintHex(q: ActionQuadrant, dark: boolean): string {
  if (q === 'Q1') return dark ? '#402522' : '#F8E8E2';
  if (q === 'Q2') return dark ? '#253346' : '#E4ECF5';
  if (q === 'Q3') return dark ? '#382C1D' : '#F5EBD9';
  return dark ? '#30302E' : '#E8E6DC';
}

export function isSelfOwner(owner: string): boolean {
  const normalized = owner.trim().toLowerCase();
  return normalized === '我' || normalized === '我自己' || normalized === 'me' || normalized === 'self';
}

export function isTaskDraftLanguage(language?: string): boolean {
  const lower = (language ?? '').trim().toLowerCase();
  return lower === 'pigo-tasks' || lower === 'pigo-action-draft';
}

function firstText(values: (string | undefined)[]): string {
  for (let i = 0; i < values.length; i++) {
    const val = values[i];
    if (typeof val === 'string' && val.trim()) return val.trim();
  }
  return '';
}

function firstPlanText(values: (string | string[] | undefined)[]): string {
  for (let i = 0; i < values.length; i++) {
    const val = values[i];
    if (typeof val === 'string' && val.trim()) return val.trim();
    if (Array.isArray(val)) {
      const joined = val
        .filter((part: string): boolean => typeof part === 'string' && !!part.trim())
        .map((part: string): string => part.trim())
        .join('\n');
      if (joined) return joined;
    }
  }
  return '';
}

function appendTaggedItems(target: TaggedRawDraftItem[], list: RawDraftItem[] | undefined, fallbackQuadrant: string): void {
  if (!Array.isArray(list)) return;
  for (let i = 0; i < list.length; i++) {
    target.push({ entry: list[i], fallbackQuadrant: fallbackQuadrant });
  }
}

function appendQuadrantMapItems(target: TaggedRawDraftItem[], map: RawDraftQuadrantMap | undefined): void {
  if (!map || typeof map !== 'object') return;
  appendTaggedItems(target, map.Q1 ?? map.q1, 'Q1');
  appendTaggedItems(target, map.Q2 ?? map.q2, 'Q2');
  appendTaggedItems(target, map.Q3 ?? map.q3, 'Q3');
  appendTaggedItems(target, map.Q4 ?? map.q4, 'Q4');
}

function tryParseDraftJson(raw: string): RawDraftPayload | RawDraftItem[] | undefined {
  const candidates: string[] = [];
  const trimmed = raw.trim();
  if (trimmed) candidates.push(trimmed);
  const withoutTrailingCommas = trimmed.replace(/,(\s*[\]}])/g, '$1');
  if (withoutTrailingCommas && withoutTrailingCommas !== trimmed) {
    candidates.push(withoutTrailingCommas);
  }
  const objStart = withoutTrailingCommas.indexOf('{');
  const objEnd = withoutTrailingCommas.lastIndexOf('}');
  if (objStart >= 0 && objEnd > objStart) {
    const slice = withoutTrailingCommas.slice(objStart, objEnd + 1);
    if (!candidates.includes(slice)) candidates.push(slice);
  }
  const arrStart = withoutTrailingCommas.indexOf('[');
  const arrEnd = withoutTrailingCommas.lastIndexOf(']');
  if (arrStart >= 0 && arrEnd > arrStart) {
    const slice = withoutTrailingCommas.slice(arrStart, arrEnd + 1);
    if (!candidates.includes(slice)) candidates.push(slice);
  }
  for (let i = 0; i < candidates.length; i++) {
    try {
      const parsed = JSON.parse(candidates[i]) as RawDraftPayload | RawDraftItem[];
      if (parsed && typeof parsed === 'object') return parsed;
    } catch {
      // try next candidate
    }
  }
  return undefined;
}

function collectRawDraftItems(parsed: RawDraftPayload | RawDraftItem[]): TaggedRawDraftItem[] {
  const tagged: TaggedRawDraftItem[] = [];
  if (Array.isArray(parsed)) {
    appendTaggedItems(tagged, parsed, '');
    return tagged;
  }
  const directList = parsed.items ?? parsed.tasks ?? parsed.todos ?? parsed.actions
    ?? parsed.list ?? parsed.draft ?? parsed.actionItems ?? parsed.action_items;
  if (Array.isArray(directList) && directList.length) {
    appendTaggedItems(tagged, directList, '');
    return tagged;
  }
  if (Array.isArray(parsed.quadrants)) {
    for (let i = 0; i < parsed.quadrants.length; i++) {
      const group = parsed.quadrants[i];
      if (!group || typeof group !== 'object') continue;
      const groupQuadrant = firstText([group.quadrant, group.key, group.name, group.title]);
      appendTaggedItems(tagged, group.items ?? group.tasks ?? group.todos ?? group.actions, groupQuadrant);
    }
    if (tagged.length) return tagged;
  } else if (parsed.quadrants && typeof parsed.quadrants === 'object') {
    appendQuadrantMapItems(tagged, parsed.quadrants);
    if (tagged.length) return tagged;
  }
  appendQuadrantMapItems(tagged, parsed);
  return tagged;
}

export function parseActionTaskDraft(raw: string): ActionTaskDraft | undefined {
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  const parsed = tryParseDraftJson(trimmed);
  if (!parsed) return undefined;
  const rawItems = collectRawDraftItems(parsed);
  if (!rawItems.length) return undefined;
  const title = !Array.isArray(parsed)
    ? (firstText([parsed.title, parsed.topic, parsed.name]) || '待办事项草案')
    : '待办事项草案';
  const items: ActionDraftItem[] = [];
  for (let i = 0; i < rawItems.length && items.length < 50; i++) {
    const entry = rawItems[i].entry;
    if (!entry || typeof entry !== 'object') continue;
    const itemTitle = firstText([entry.title, entry.task, entry.name, entry.item, entry.subject, entry.summary, entry.content]);
    if (!itemTitle) continue;
    const owner = firstText([entry.owner, entry.assignee, entry.responsible, entry.person, entry.pic]) || '我';
    const dueRaw = firstText([
      entry.dueAt, entry.due, entry.deadline, entry.due_at,
      entry.dueDate, entry.due_date, entry.closeTime, entry.close_time,
      entry.closeAt, entry.close_at, entry.targetDate, entry.eta,
    ]);
    const plan = firstPlanText([
      entry.plan, entry.actionPlan, entry.action_plan, entry.action,
      entry.steps, entry.description, entry.detail, entry.details,
      entry.nextStep, entry.next_step,
    ]);
    const remindAt = firstText([entry.remindAt, entry.remind_at, entry.reminder]);
    const rawAddToCalendar = typeof entry.addToCalendar === 'boolean'
      ? entry.addToCalendar
      : (typeof entry.add_to_calendar === 'boolean' ? entry.add_to_calendar : undefined);
    const addToCalendar = rawAddToCalendar !== undefined ? rawAddToCalendar : isSelfOwner(owner);
    const rawQuadrant = firstText([entry.quadrant, entry.priority, entry.category]) || rawItems[i].fallbackQuadrant;
    items.push({
      localId: `draft-${i + 1}-${itemTitle.slice(0, 8)}`,
      title: itemTitle,
      plan: plan,
      owner: owner,
      quadrant: normalizeQuadrant(rawQuadrant),
      dueAt: dueRaw,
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
  const match = /^(\d{4})-(\d{1,2})-(\d{1,2})(?:[T\s](\d{1,2}):(\d{2}))?$/.exec(clean);
  if (match) {
    const year = Number(match[1]);
    const month = Number(match[2]) - 1;
    const day = Number(match[3]);
    const hour = match[4] !== undefined ? Number(match[4]) : 18;
    const minute = match[5] !== undefined ? Number(match[5]) : 0;
    const date = new Date(year, month, day, hour, minute, 0, 0);
    if (date.getFullYear() !== year || date.getMonth() !== month || date.getDate() !== day ||
      date.getHours() !== hour || date.getMinutes() !== minute) return 0;
    return date.getTime();
  }
  return 0;
}

export function isTaskOverdue(dueAt: string, nowMs: number = Date.now()): boolean {
  const ts = boardDeadline(dueAt);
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
  return /^\d{4}-\d{1,2}-\d{1,2}$/.test(dueAt.trim()) ? formatLocalDate(base) : formatLocalDateTime(base);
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
  if (/^\d{4}-\d{1,2}-\d{1,2}$/.test(dueAt.trim())) {
    if (isTaskDueToday(dueAt, nowMs)) return '今天';
    if (isTaskDueToday(dueAt, new Date(nowMs).setHours(24, 0, 0, 0))) return '明天';
    return `${target.getMonth() + 1}/${target.getDate()}`;
  }
  const timePart = `${pad2(target.getHours())}:${pad2(target.getMinutes())}`;
  if (isTaskDueToday(dueAt, nowMs)) return `今天 ${timePart}`;
  const tomorrowMs = nowMs + 86400000;
  if (isTaskDueToday(dueAt, tomorrowMs)) return `明天 ${timePart}`;
  return `${target.getMonth() + 1}/${target.getDate()} ${timePart}`;
}

export interface TaskTimeGroup {
  key: string;
  title: string;
  items: ActionTaskItem[];
}

// A date without a clock stays actionable through the entire local day.
// Keep CalendarKit's default event time independent of board ordering.
function boardDeadline(dueAt: string): number {
  const ts = parseDueTimestamp(dueAt || '');
  if (!ts || !/^\d{4}-\d{1,2}-\d{1,2}$/.test(dueAt.trim())) return ts;
  return new Date(ts).setHours(23, 59, 59, 999);
}

interface TimedTask {
  task: ActionTaskItem;
  deadline: number;
}

export function taskTimeGroups(items: ActionTaskItem[], now: number): TaskTimeGroup[] {
  const groups: TaskTimeGroup[] = [
    { key: 'overdue', title: '逾期', items: [] },
    { key: 'today', title: '今天', items: [] },
    { key: 'week', title: '未来 7 天', items: [] },
    { key: 'later', title: '更晚', items: [] },
    { key: 'unscheduled', title: '未排期', items: [] },
  ];
  const date = new Date(now);
  const tomorrow = date.setHours(24, 0, 0, 0);
  const end = date.setDate(date.getDate() + 7);
  const sorted = items.map((task: ActionTaskItem): TimedTask => ({
    task: task, deadline: boardDeadline(task.dueAt),
  })).sort((a: TimedTask, b: TimedTask): number =>
    a.deadline - b.deadline || ALL_QUADRANTS.indexOf(a.task.quadrant) - ALL_QUADRANTS.indexOf(b.task.quadrant));
  for (const entry of sorted) {
    const ts = entry.deadline;
    const index = !ts ? 4 : ts < now ? 0 : ts < tomorrow ? 1 : ts < end ? 2 : 3;
    groups[index].items.push(entry.task);
  }
  return groups.filter((group: TaskTimeGroup): boolean => group.items.length > 0);
}

export function taskSummary(items: ActionTaskItem[], now: number): string {
  let open = 0;
  let late = 0;
  let today = 0;
  const tomorrow = new Date(now).setHours(24, 0, 0, 0);
  for (const task of items) {
    if (task.status === 'done') continue;
    open++;
    const ts = boardDeadline(task.dueAt);
    if (!ts) continue;
    if (ts < now) late++;
    else if (ts < tomorrow) today++;
  }
  if (!open) return items.length ? '全部完成' : '暂无待办';
  return (late ? `逾期 ${late} · ` : '') + `今天 ${today} · 共 ${open} 项未完成`;
}
