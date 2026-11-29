import { abilityAccessCtrl } from '@kit.AbilityKit';
import type { common, Permissions } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { actionKey, parseDueTimestamp } from './ActionTasks';
import type { ActionTaskItem } from './ActionTasks';

export interface CalendarSyncOutcome {
  ok: boolean;
  eventId: string;
  error: string;
}

const CALENDAR_PERMISSIONS: Permissions[] = [
  'ohos.permission.READ_CALENDAR',
  'ohos.permission.WRITE_CALENDAR',
];

async function ensureCalendarPermission(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const atManager = abilityAccessCtrl.createAtManager();
    const result = await atManager.requestPermissionsFromUser(context, CALENDAR_PERMISSIONS);
    if (!result || !result.authResults || result.authResults.length < CALENDAR_PERMISSIONS.length) {
      return false;
    }
    return result.authResults.every((code: number): boolean => code === 0);
  } catch {
    return false;
  }
}

const calendarWrites = new Map<string, Promise<CalendarSyncOutcome>>();

export async function addTaskToHarmonyCalendar(
  context: common.UIAbilityContext,
  task: ActionTaskItem
): Promise<CalendarSyncOutcome> {
  // Never use calendarEventId here: it is empty before the first write and changes afterwards.
  const key = actionKey(['calendar', task.computerId, task.cwd, task.id]);
  const existing = calendarWrites.get(key);
  if (existing) return existing;
  const writing = findOrAddCalendarEvent(context, task, key);
  calendarWrites.set(key, writing);
  try { return await writing; }
  finally { calendarWrites.delete(key); }
}

async function findOrAddCalendarEvent(
  context: common.UIAbilityContext,
  task: ActionTaskItem,
  key: string
): Promise<CalendarSyncOutcome> {
  const granted = await ensureCalendarPermission(context);
  if (!granted) {
    return { ok: false, eventId: '', error: '未授予日历权限，已跳过日程写入' };
  }
  try {
    const manager = calendarManager.getCalendarManager(context);
    const calendar = await manager.getCalendar();
    // CalendarKit assigns the event ID. A description marker also survives a lost add response.
    const marker = `Pi Go: ${key}`;
    const events = await calendar.getEvents();
    const existing = events.find((event: calendarManager.Event): boolean =>
      (event.description ?? '').endsWith(marker));
    if (existing && existing.id !== undefined && existing.id > 0) {
      return { ok: true, eventId: String(existing.id), error: '' };
    }
    const dueTs = parseDueTimestamp(task.dueAt);
    const endTime = dueTs > 0 ? dueTs : (Date.now() + 2 * 3600000);
    const startTime = endTime - 30 * 60000;
    const descParts: string[] = [`象限：${task.quadrant}`, `责任人：${task.owner}`];
    if (task.plan) descParts.push(`行动计划：\n${task.plan}`);
    descParts.push(marker);
    const event: calendarManager.Event = {
      type: calendarManager.EventType.NORMAL,
      title: `[${task.quadrant}] ${task.title}`,
      description: descParts.join('\n'),
      startTime: startTime,
      endTime: endTime,
      reminderTime: [30, 120],
    };
    const eventId = await calendar.addEvent(event);
    return eventId > 0
      ? { ok: true, eventId: String(eventId), error: '' }
      : { ok: false, eventId: '', error: '系统日历未确认写入' };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return { ok: false, eventId: '', error: `写入日历失败：${message}` };
  }
}
