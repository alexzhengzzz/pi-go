import { parseDueTimestamp, taskTimeGroups } from './ActionTasks';
import type { ActionTaskItem } from './ActionTasks';

const MINUTE = 60000;
export const TASK_DURATION = 30 * MINUTE;

export function taskStartReminder(task: ActionTaskItem): number {
  const reminder = parseDueTimestamp(task.remindAt || '');
  const due = parseDueTimestamp(task.dueAt || '');
  return reminder > 0 && reminder >= due - TASK_DURATION && reminder < due ? reminder : 0;
}

export interface TimeSlot {
  start: number;
  end: number;
}

export function overdueToday(tasks: ActionTaskItem[], now: number): ActionTaskItem[] {
  const open = tasks.filter((t: ActionTaskItem): boolean => t.status !== 'done');
  return taskTimeGroups(open, now).find(group => group.key === 'overdue')?.items ?? [];
}

// Prefer full free blocks. When the day is packed the reminder still matters:
// keep it in the future and on this local day, even if it overlaps a meeting.
export function planToday(tasks: ActionTaskItem[], count: number, busy: TimeSlot[], now: number): TimeSlot[] {
  const limit = new Date(now).setHours(23, 59, 0, 0);
  const earliest = Math.ceil((now + MINUTE) / MINUTE) * MINUTE;
  const slots: TimeSlot[] = [];
  if (count <= 0 || earliest >= limit) return slots;
  const periods = busy.slice();
  for (const task of tasks) {
    if (task.status === 'done' || !task.dueAt || !task.dueAt.includes(':')) continue;
    const due = parseDueTimestamp(task.dueAt);
    if (due > now && due <= limit) periods.push({ start: due - TASK_DURATION, end: due });
  }
  periods.push({ start: limit, end: limit });
  periods.sort((a: TimeSlot, b: TimeSlot): number => a.start - b.start);

  let cursor = earliest;
  for (const period of periods) {
    const until = Math.min(limit, period.start);
    while (cursor + TASK_DURATION <= until && slots.length < count) {
      const rounded = Math.ceil(cursor / (5 * MINUTE)) * 5 * MINUTE;
      const capacity = Math.min(count - slots.length, Math.floor((until - cursor) / TASK_DURATION));
      const start = rounded + capacity * TASK_DURATION <= until ? rounded : cursor;
      slots.push({ start: start, end: start + TASK_DURATION });
      cursor = start + TASK_DURATION;
    }
    if (slots.length === count) return slots;
    cursor = Math.max(cursor, Math.ceil(period.end / MINUTE) * MINUTE);
  }

  // Relax meeting conflicts before allowing two task reminders to coincide.
  const missing = count - slots.length;
  const available = (limit - earliest) / MINUTE;
  const step = Math.max(1, Math.min(30, Math.floor(available / count)));
  const used = new Set<number>(slots.map((slot: TimeSlot): number => slot.start));
  let candidate = earliest;
  for (let i = 0; i < missing; i++) {
    while (candidate < limit && used.has(candidate)) candidate += MINUTE;
    if (candidate >= limit) candidate = earliest;
    slots.push({ start: candidate, end: Math.min(candidate + TASK_DURATION, limit) });
    used.add(candidate);
    candidate += step * MINUTE;
  }
  slots.sort((a: TimeSlot, b: TimeSlot): number => a.start - b.start);
  return slots;
}
