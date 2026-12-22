import { abilityAccessCtrl } from '@kit.AbilityKit';
import type { common, Permissions } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { actionKey, parseDueTimestamp } from './ActionTasks';
import type { TimeSlot } from './TodayAgenda';
import { TASK_DURATION, taskStartReminder } from './TodayAgenda';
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

// CalendarKit may expose only Pi Go's own events. Use the instances we can
// see, including recurrences, without claiming that other calendars are free.
export async function readTodayAgenda(context: common.UIAbilityContext, now: number): Promise<TimeSlot[]> {
  if (!await ensureCalendarPermission(context)) {
    throw new Error('请允许读写系统日历后再安排提醒');
  }
  const busy: TimeSlot[] = [];
  const end = new Date(now).setHours(24, 0, 0, 0);
  const manager = calendarManager.getCalendarManager(context);
  const calendars = await manager.getAllCalendars().catch((): calendarManager.Calendar[] => []);
  for (const calendar of calendars) {
    const events = await calendar.queryEventInstances(now, end, [],
      ['instanceStartTime', 'instanceEndTime', 'startTime', 'endTime', 'isAllDay'])
      .catch((): calendarManager.Event[] => []);
    for (const event of events) {
      const from = event.instanceStartTime ?? event.startTime;
      const to = event.instanceEndTime ?? event.endTime;
      if (!event.isAllDay && from < end && to > now && from < to) busy.push({ start: from, end: to });
    }
  }
  return busy;
}

const calendarWrites = new Map<string, Promise<CalendarSyncOutcome>>();

// Serialize revisions of one task. A completion or undo during a slow write must
// apply its own reminder policy even when the preceding write succeeds.
export async function syncTaskCalendar(
  context: common.UIAbilityContext,
  task: ActionTaskItem,
  remove: boolean = false
): Promise<CalendarSyncOutcome> {
  const key = actionKey(['calendar', task.computerId, task.cwd, task.id]);
  const previous = calendarWrites.get(key);
  const writing = previous
    ? previous.then(() => reconcile(context, task, key, remove))
    : reconcile(context, task, key, remove);
  calendarWrites.set(key, writing);
  try {
    return await writing;
  } finally {
    if (calendarWrites.get(key) === writing) calendarWrites.delete(key);
  }
}

function sameReminders(current: number[] = [], wanted: number[] = []): boolean {
  return current.length === wanted.length && wanted.every((minutes: number): boolean => current.includes(minutes));
}

async function reconcile(
  context: common.UIAbilityContext,
  task: ActionTaskItem,
  key: string,
  remove: boolean
): Promise<CalendarSyncOutcome> {
  const due = parseDueTimestamp(task.dueAt || '');
  if (!remove && due <= 0) return { ok: false, eventId: '', error: '请先设置有效的截止日期' };
  if (!await ensureCalendarPermission(context)) {
    return { ok: false, eventId: '', error: '未授予日历权限，无法同步日程' };
  }
  try {
    const calendar = await calendarManager.getCalendarManager(context).getCalendar();
    // IDs can be reused. Never change an event based solely on its ID or title.
    const marker = `Pi Go: ${key}`;
    const matches = (await calendar.getEvents()).filter((event: calendarManager.Event): boolean =>
      !!event.id && (event.description ?? '').trimEnd().endsWith(`\n${marker}`));
    if (remove) {
      for (const match of matches) await calendar.deleteEvent(match.id!);
      return { ok: true, eventId: '', error: '' };
    }

    const existing = matches.find((event: calendarManager.Event): boolean =>
      String(event.id) === task.calendarEventId) ?? matches[0];
    const descParts: string[] = [`象限：${task.quadrant}`, `责任人：${task.owner}`];
    if (task.plan) descParts.push(`行动计划：\n${task.plan}`);
    descParts.push(marker);
    const reminder = taskStartReminder(task);
    const wanted: calendarManager.Event = {
      type: calendarManager.EventType.NORMAL,
      title: `[${task.quadrant}] ${task.title}`,
      description: descParts.join('\n'),
      startTime: reminder || due - TASK_DURATION,
      endTime: due,
      reminderTime: task.status === 'done' ? [] : (reminder ? [0] : [30, 120]),
    };
    if (existing) {
      if (existing.title !== wanted.title || existing.description !== wanted.description ||
        existing.startTime !== wanted.startTime || existing.endTime !== wanted.endTime ||
        !sameReminders(existing.reminderTime, wanted.reminderTime)) {
        existing.title = wanted.title;
        existing.description = wanted.description;
        existing.startTime = wanted.startTime;
        existing.endTime = wanted.endTime;
        existing.reminderTime = wanted.reminderTime;
        await calendar.updateEvent(existing);
      }
      return { ok: true, eventId: String(existing.id), error: '' };
    }
    const eventId = await calendar.addEvent(wanted);
    return eventId > 0
      ? { ok: true, eventId: String(eventId), error: '' }
      : { ok: false, eventId: '', error: '系统日历未确认写入' };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return { ok: false, eventId: '', error: `${remove ? '删除日程' : '写入日历'}失败：${message}` };
  }
}
