import './harmony-modules.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');
const {
  taskTimeGroups, taskSummary, formatDueShort, shiftDueDate, parseDueTimestamp,
  TASK_DRAFT_FORMAT_GUIDE,
  normalizeQuadrant,
  parseActionTaskDraft,
} = await import('../harmony/entry/src/main/ets/ActionTasks.ets');

const laptop = { address: 'http://127.0.0.1:18977', computerId: 'laptop', token: 'a'.repeat(64) };
const resident = { address: 'http://127.0.0.1:18978', computerId: 'mini', token: 'b'.repeat(64) };
const cwd = '/same-workspace';
const task = { id: 'shared-id', title: 'Existing', cwd };

function controller(overrides = {}, settings = new Map()) {
  return new ActionTaskController({
    computers: () => [laptop],
    residentComputerId: () => 'mini',
    foregroundComputerId: () => 'laptop',
    workspaceCwd: () => cwd,
    currentId: () => 'chat',
    scheduleEndpoint: (computer) => computer,
    scheduleComputerName: (computer) => computer.computerId,
    readSetting: (key) => settings.get(key) ?? '',
    saveSetting: async (key, value) => { settings.set(key, value); },
    request: async () => ({ tasks: [] }),
    getUIContext: () => ({ getHostContext: () => ({}) }),
    celebrate: () => {},
    openFollowUpSession: async () => true,
    ...overrides,
  });
}

function mockCalendar(t, addEvent) {
  const events = [];
  let adds = 0;
  globalThis.pigoTestCalendar = {
    getEvents: async () => structuredClone(events),
    updateEvent: async event => {
      const i = events.findIndex(row => row.id === event.id);
      assert.notEqual(i, -1);
      events[i] = structuredClone(event);
    },
    deleteEvent: async id => {
      const i = events.findIndex(row => row.id === id);
      assert.notEqual(i, -1);
      events.splice(i, 1);
    },
    addEvent: async (event) => {
      adds += 1;
      if (addEvent) return await addEvent(event, events, adds);
      const id = adds;
      events.push({ ...event, id });
      return id;
    },
  };
  t.after(() => { delete globalThis.pigoTestCalendar; });
  return { events, adds: () => adds };
}

test('a local draft retains its original computer and task ID across a switch and restart', async () => {
  const settings = new Map();
  let foreground = laptop.computerId;
  const first = controller({
    foregroundComputerId: () => foreground,
    request: async () => { throw new Error('local commit must not call the daemon'); },
  }, settings);
  first.openManualDraft(cwd);
  first.addBlankDraftItem();
  first.state.draftItems[0].title = 'New';
  first.state.draftItems[0].addToCalendar = false;
  foreground = resident.computerId;
  await first.commitDraft();

  assert.equal(first.state.draftVisible, false);
  assert.equal(first.state.tasks.length, 1);
  assert.equal(first.state.tasks[0].computerId, laptop.computerId);
  assert.equal(first.state.pendingCommit, false);

  const restarted = controller({}, settings);
  restarted.restorePending();
  assert.deepEqual(restarted.state.tasks, first.state.tasks);
});

test('offline tasks and owners survive pairing, and an empty local board stays empty', async () => {
  const settings = new Map();
  let requests = 0;
  const binding = {
    computers: () => [resident, laptop],
    request: async () => {
      requests += 1;
      return { tasks: [task], ownersByCwd: { [cwd]: ['Laptop'] } };
    },
  };
  const offline = controller({ computers: () => [], foregroundComputerId: () => '',
    workspaceCwd: () => '', currentId: () => '' }, settings);
  offline.openManualDraft('');
  offline.addBlankDraftItem();
  Object.assign(offline.state.draftItems[0], { title: '本机事项', owner: '小李', addToCalendar: false });
  await offline.commitDraft();
  await offline.toggleDone(offline.state.tasks[0]);

  const paired = controller(binding, settings);
  paired.restorePending();
  assert.deepEqual(paired.state.tasks, offline.state.tasks);
  assert.equal(paired.state.tasks[0].status, 'done');
  assert.deepEqual(paired.state.ownersList, ['我', '小李']);
  await paired.deleteTask(paired.state.tasks[0]);

  const restarted = controller(binding, settings);
  restarted.restorePending();
  assert.deepEqual(restarted.state.tasks, []);
  assert.deepEqual(restarted.state.ownersList, ['我', '小李']);
  assert.equal(requests, 0);
});

test('widget toggles only change existing tasks with no newer local edits', async () => {
  const local = { ...task, status: 'open', updatedAt: 100 };
  const settings = new Map([['action_tasks_local_v1', JSON.stringify([local])]]);
  const action = controller({}, settings);
  assert.equal(await action.applyWidgetToggles([
    { taskId: task.id, done: true, toggledAt: 99 },
    { taskId: 'deleted', done: true, toggledAt: 101 },
  ]), false);
  assert.deepEqual(action.state.tasks, [local]);
  assert.equal(await action.applyWidgetToggles([{ taskId: task.id, done: true, toggledAt: 102 }]), true);
  assert.equal(action.state.tasks[0].status, 'done');
});

test('a malformed or full local board cannot be overwritten by a new draft', async () => {
  const full = Array.from({ length: 500 }, (_, i) => ({ ...task, id: String(i) }));
  for (const raw of ['[broken', JSON.stringify(full)]) {
    const settings = new Map([['action_tasks_local_v1', raw]]);
    const action = controller({}, settings);
    action.openManualDraft(cwd);
    action.addBlankDraftItem();
    action.state.draftItems[0].title = 'New';
    await action.commitDraft();
    assert.ok(action.state.draftError);
    assert.equal(settings.get('action_tasks_local_v1'), raw);
  }
});

test('a failed local write leaves the original board intact and the draft retryable', async () => {
  const settings = new Map([['action_tasks_local_v1', JSON.stringify([task])]]);
  const action = controller({ saveSetting: async () => { throw new Error('full'); } }, settings);
  action.openManualDraft(cwd);
  action.addBlankDraftItem();
  Object.assign(action.state.draftItems[0], { title: 'New', addToCalendar: false });
  await action.commitDraft();
  assert.deepEqual(action.state.tasks, [task]);
  assert.equal(action.state.draftVisible, true);
  assert.ok(action.state.draftError);
});

test('distinct tasks in one local commit create distinct calendar events', async (t) => {
  const calendar = mockCalendar(t);
  const action = controller();
  action.openManualDraft(cwd);
  action.addBlankDraftItem();
  action.state.draftItems[0].title = '第一条';
  action.state.draftItems[0].dueAt = '2026-12-03 18:00';
  action.addBlankDraftItem();
  action.state.draftItems[1].title = '第二条';
  action.state.draftItems[1].dueAt = '2026-12-04 18:00';

  await action.commitDraft();

  assert.equal(calendar.adds(), 2);
  assert.equal(calendar.events.length, 2);
  assert.notEqual(calendar.events[0].description, calendar.events[1].description);
  assert.equal(action.state.tasks.length, 2);
  assert.deepEqual(action.state.tasks.map((item) => item.calendarSynced), [true, true]);
  assert.equal(new Set(action.state.tasks.map((item) => item.calendarEventId)).size, 2);
  assert.match(action.state.notice, /写入 2 条系统日程/);
});

test('saving a legacy false-positive calendar badge repairs the missing event', async (t) => {
  const calendar = mockCalendar(t);
  const settings = new Map();
  settings.set('action_tasks_local_v1', JSON.stringify([{
    ...task,
    plan: '', owner: '我', quadrant: 'Q1', dueAt: '2026-12-03 18:00', remindAt: '',
    addToCalendar: true, calendarEventId: '595', calendarSynced: true,
    status: 'open', sourceSessionId: '', createdAt: 1, updatedAt: 1, completedAt: 0,
    computerId: laptop.computerId, computerName: laptop.computerId,
  }]));
  const action = controller({}, settings);
  action.restorePending();
  assert.equal(action.state.tasks[0].calendarSynced, true);

  action.openTaskEditor(action.state.tasks[0]);
  await action.commitDraft();

  assert.equal(calendar.adds(), 1);
  assert.equal(calendar.events[0].title, '[Q1] Existing');
  assert.match(calendar.events[0].description, /Pi Go: [a-f0-9]{64}$/);
  assert.equal(action.state.tasks[0].calendarEventId, '1');
  assert.equal(action.state.tasks[0].calendarSynced, true);
});

test('a lost CalendarKit add reply never adds a second event on retry or restart', async (t) => {
  const calendar = mockCalendar(t, async (event, events, id) => {
    events.push({ ...event, id });
    throw new Error('reply lost after write');
  });
  const settings = new Map();
  const first = controller({}, settings);
  first.openManualDraft(cwd);
  first.addBlankDraftItem();
  first.state.draftItems[0].title = '只写一次';
  first.state.draftItems[0].dueAt = '2026-12-04 18:00';
  await first.commitDraft();
  assert.equal(calendar.adds(), 1);
  assert.equal(first.state.tasks[0].calendarSynced, false);
  assert.match(first.state.notice, /写入日历失败/);

  await first.syncSingleToCalendar(first.state.tasks[0]);
  assert.equal(calendar.adds(), 1);
  assert.equal(first.state.tasks[0].calendarEventId, '1');
  assert.equal(first.state.tasks[0].calendarSynced, true);

  const restarted = controller({}, settings);
  restarted.restorePending();
  await restarted.syncSingleToCalendar(restarted.state.tasks[0]);
  assert.equal(calendar.adds(), 1);
  assert.equal(restarted.state.tasks[0].calendarEventId, '1');
  assert.equal(restarted.state.tasks[0].calendarSynced, true);
});

test('toggling a task done can be unchecked again or undone even with a stale item snapshot', async () => {
  const settings = new Map();
  const action = controller({}, settings);
  action.openManualDraft(cwd);
  action.addBlankDraftItem();
  action.state.draftItems[0].title = '误触测试事项';
  action.state.draftItems[0].addToCalendar = false;
  await action.commitDraft();

  const initialSnapshot = action.state.tasks[0];
  assert.equal(initialSnapshot.status, 'open');

  // First click: mark done
  await action.toggleDone(initialSnapshot);
  assert.equal(action.state.tasks[0].status, 'done');
  assert.deepEqual(action.state.recentlyDoneIds, [initialSnapshot.id]);
  assert.equal(action.state.undoTaskId, initialSnapshot.id);
  assert.match(action.state.notice, /已闭环/);

  // Second click even with stale snapshot: uncheck back to open
  await action.toggleDone(initialSnapshot);
  assert.equal(action.state.tasks[0].status, 'open');
  assert.deepEqual(action.state.recentlyDoneIds, []);
  assert.equal(action.state.undoTaskId, '');
  assert.equal(action.state.notice, '');

  // Mark done again and verify undoLastDone restores it
  await action.toggleDone(action.state.tasks[0]);
  assert.equal(action.state.tasks[0].status, 'done');
  assert.equal(action.state.undoTaskId, initialSnapshot.id);

  await action.undoLastDone();
  assert.equal(action.state.tasks[0].status, 'open');
  assert.deepEqual(action.state.recentlyDoneIds, []);
  assert.equal(action.state.undoTaskId, '');
  assert.equal(action.state.notice, '');
});

test('parseActionTaskDraft handles standard, quadrant-grouped, aliased, and trailing-comma JSON payloads', () => {
  assert.match(TASK_DRAFT_FORMAT_GUIDE, /pigo-tasks/);
  assert.match(TASK_DRAFT_FORMAT_GUIDE, /"items"/);

  // 1. Quadrant-grouped object (common when model groups by Q1-Q4)
  const grouped = parseActionTaskDraft(`{
    "title": "版本收口待办",
    "Q1": [
      { "task": "修复登录态掉线", "action_plan": ["补充并发锁", "回归压测"], "assignee": "我", "close_time": "2026-12-03 18:00" }
    ],
    "Q3": [
      { "name": "同步测试排期", "steps": ["发群同步"], "responsible": "小王", "dueDate": "2026-12-04 12:00", }
    ],
  }`);
  assert.ok(grouped);
  assert.equal(grouped.title, '版本收口待办');
  assert.equal(grouped.items.length, 2);
  assert.equal(grouped.items[0].quadrant, 'Q1');
  assert.equal(grouped.items[0].title, '修复登录态掉线');
  assert.equal(grouped.items[0].plan, '补充并发锁\n回归压测');
  assert.equal(grouped.items[0].owner, '我');
  assert.equal(grouped.items[0].dueAt, '2026-12-03 18:00');
  assert.equal(grouped.items[0].addToCalendar, true);
  assert.equal(grouped.items[1].quadrant, 'Q3');
  assert.equal(grouped.items[1].owner, '小王');
  assert.equal(grouped.items[1].addToCalendar, false);

  // 2. tasks alias + descriptive Chinese quadrant labels
  const aliased = parseActionTaskDraft(JSON.stringify({
    topic: '会议行动项',
    tasks: [
      { title: '确认上线窗口', plan: '与运维确认', owner: '张三', quadrant: 'Q1 重要且紧急', deadline: '2026-12-05 18:00' },
      { title: '整理复盘文档', description: '下周汇总', quadrant: '不重要不紧急' },
    ],
  }));
  assert.ok(aliased);
  assert.equal(aliased.title, '会议行动项');
  assert.equal(aliased.items[0].quadrant, 'Q1');
  assert.equal(aliased.items[1].quadrant, 'Q4');
  assert.equal(normalizeQuadrant('第一象限'), 'Q1');
  assert.equal(normalizeQuadrant('Q2-重要不紧急'), 'Q2');

  // 3. Nested quadrants array
  const nested = parseActionTaskDraft(JSON.stringify({
    quadrants: [
      { quadrant: 'Q2', items: [{ title: '补齐埋点', plan: '接入统计' }] },
    ],
  }));
  assert.ok(nested);
  assert.equal(nested.items.length, 1);
  assert.equal(nested.items[0].quadrant, 'Q2');

  // 4. Incomplete streaming JSON still returns undefined
  assert.equal(parseActionTaskDraft('{"title":"未完成","items":[{"title":"半截'), undefined);
  assert.equal(parseActionTaskDraft('{}'), undefined);
});

test('time groups use local days, chronological ordering and quadrant ties without mutating tasks', () => {
  const now = new Date(2026, 11, 28, 20).getTime();
  const tasks = [
    ['no date', ''], ['day', '2026-12-28'], ['night', '2026-12-28 23:50'],
    ['tie', '2026-12-28 21:00'], ['urgent', '2026-12-28 21:00', 'Q1'],
    ['late', '2026-12-28 19:00'], ['last day', '2027-01-04 23:59'],
    ['later', '2027-01-05'], ['tomorrow', '2026-12-29 00:00'],
  ].map(([title, dueAt, quadrant = 'Q2']) => ({ title, dueAt, quadrant }));
  const before = structuredClone(tasks);
  assert.deepEqual(taskTimeGroups(tasks, now).map(g => [g.key, g.items.map(t => t.title)]), [
    ['overdue', ['late']], ['today', ['urgent', 'tie', 'night', 'day']],
    ['week', ['tomorrow', 'last day']], ['later', ['later']], ['unscheduled', ['no date']],
  ]);
  assert.deepEqual(tasks, before);
  assert.equal(taskSummary([...tasks, { status: 'done', dueAt: '2026-12-27' }], now),
    '逾期 1 · 今天 4 · 共 9 项未完成');
  assert.equal(taskSummary(tasks, new Date(2026, 11, 29, 0, 1).getTime()), '逾期 6 · 今天 0 · 共 9 项未完成');
  assert.equal(formatDueShort('2026-12-28', now), '今天');
  assert.equal(shiftDueDate('2026-12-31', 1), '2027-01-01');
});

test('quick entry saves offline without a calendar event and restores the selected view', async t => {
  const settings = new Map();
  const calendar = mockCalendar(t);
  const action = controller({ computers: () => [] }, settings);
  action.openQuickDraft('');
  assert.equal(action.state.boardView, 'time');
  assert.equal(action.state.draftItems.length, 1);
  action.state.draftItems[0].title = '  记录  ';
  await action.commitDraft();
  assert.equal(calendar.adds(), 0);
  assert.equal(action.state.notice, '已加入未排期');
  assert.equal(action.state.locateTaskId, action.state.tasks[0].id);
  action.clearNotice();
  assert.equal(action.state.locateTaskId, '');
  await action.selectBoardView('owner');
  const next = controller({}, settings);
  next.restorePending();
  assert.equal(next.state.boardView, 'owner');
  const [saved] = next.boardTasks();
  assert.deepEqual([saved.title, saved.owner, saved.quadrant, saved.dueAt, saved.addToCalendar],
    ['记录', '我', 'Q2', '', false]);
  next.openTaskEditor(saved, true);
  assert.equal(next.state.editDate, true);
  assert.equal(next.state.quickEntry, false);
});

test('a retained editor row sees date changes immediately, while the saved task changes only on commit', async () => {
  const settings = new Map();
  const action = controller({}, settings);
  action.openQuickDraft(cwd);
  const [quick] = action.state.draftItems;
  action.updateDraftItem(quick.localId, item => ({
    ...item, title: '改期', dueAt: '2026-12-25 08:00', addToCalendar: false,
  }));
  assert.equal(quick.dueAt, '2026-12-25 08:00');
  await action.commitDraft();

  const [saved] = action.boardTasks();
  action.openTaskEditor(saved, true);
  // ArkUI keeps this reference for the row and for the date picker's initial value.
  const [row] = action.state.draftItems;
  action.updateDraftItem(row.localId, item => ({ ...item, dueAt: '2026-12-23 18:00' }));
  assert.equal(row.dueAt, '2026-12-23 18:00');
  action.updateDraftItem(row.localId, item => ({ ...item, dueAt: '2026-12-24 17:01' }));
  await action.postponeEditingTask(1);
  await action.postponeEditingTask(3);
  assert.equal(row.dueAt, '2026-12-28 17:01');
  assert.equal(action.boardTasks()[0].dueAt, '2026-12-25 08:00');
  await action.commitDraft();

  const restarted = controller({}, settings);
  restarted.restorePending();
  restarted.openTaskEditor(restarted.boardTasks()[0]);
  assert.equal(restarted.state.draftItems[0].dueAt, '2026-12-28 17:01');
});

test('editing a date in an imported draft only updates the selected row and can be cleared', () => {
  const action = controller();
  action.openDraft(JSON.stringify({ items: [{ title: '第一条' }, { title: '第二条' }] }), cwd, 'chat');
  const [first, second] = action.state.draftItems;
  action.updateDraftItem(second.localId, item => ({ ...item, dueAt: '2026-12-23' }));
  assert.equal(first.dueAt, '');
  assert.equal(second.dueAt, '2026-12-23');
  action.updateDraftItem(second.localId, item => ({ ...item, dueAt: '' }));
  assert.equal(second.dueAt, '');
});

test('board counts repeated IDs once, keeps same-title tasks and leaves storage intact', () => {
  const action = controller();
  action.state.tasks = [task, task, { ...task, id: 'different' }];
  assert.equal(action.openTaskCount(), 2);
  assert.equal(action.state.tasks.length, 3);
});

test('failed completion restores the open row without a stale undo', async () => {
  const action = controller({ saveSetting: async () => { throw Error('disk full'); } });
  action.restorePending();
  action.state.tasks = [{ ...task, status: 'open' }];
  await action.toggleDone(task);
  assert.equal(action.state.tasks[0].status, 'open');
  assert.deepEqual(action.state.recentlyDoneIds, []);
  assert.equal(action.state.undoTaskId, '');
  assert.ok(action.state.error);
});

async function createCalendarTask(action) {
  action.openManualDraft(cwd);
  action.addBlankDraftItem();
  Object.assign(action.state.draftItems[0], { title: '提交报告', dueAt: '2026-12-23', addToCalendar: true });
  await action.commitDraft();
  return action.state.tasks[0];
}

test('edits, quadrant moves and postponements update the same calendar event', async t => {
  const { events, adds } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  assert.equal(events[0].endTime, new Date(2026, 11, 23, 18).getTime());
  events[0].location = { location: 'Room A' };
  await action.updateQuadrant(initial, 'Q1');
  assert.equal(events[0].title, '[Q1] 提交报告');
  assert.match(events[0].description, /^象限：Q1/);
  await action.postponeTask(initial, 1);
  await action.postponeTask(initial, 1);
  assert.equal(events[0].endTime, new Date(2026, 11, 25, 18).getTime());
  action.openTaskEditor(action.state.tasks[0]);
  Object.assign(action.state.draftItems[0], { title: '审核报告', owner: '同事', plan: '复核', dueAt: '2026-12-26 00:10' });
  await action.commitDraft();
  assert.equal(adds(), 1);
  assert.equal(events[0].title, '[Q1] 审核报告');
  assert.equal(events[0].location.location, 'Room A');
  assert.match(events[0].description, /责任人：同事\n行动计划：\n复核\nPi Go: /);
  assert.equal(events[0].startTime, new Date(2026, 11, 25, 23, 40).getTime());
  assert.equal(events[0].endTime, new Date(2026, 11, 26, 0, 10).getTime());
  assert.equal(action.state.tasks[0].calendarEventId, initial.calendarEventId);
});

test('completion, undo and widget changes silence and restore reminders without losing history', async t => {
  const { events, adds } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  await action.toggleDone(initial);
  assert.deepEqual(events[0].reminderTime, []);
  await action.undoLastDone();
  assert.deepEqual(events[0].reminderTime, [30, 120]);
  for (const done of [true, false]) {
    await action.applyWidgetToggles([{ taskId: initial.id, done, toggledAt: action.state.tasks[0].updatedAt + 1 }]);
    assert.deepEqual(events[0].reminderTime, done ? [] : [30, 120]);
  }
  assert.equal(adds(), 1);
});

test('invalid dates cannot be silently truncated, rolled over or scheduled at a fallback time', async t => {
  const { events } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  action.openTaskEditor(initial);
  for (const due of ['2026-12-22=1992', '2026-02-29', '2026-11-31', '2026-12-23 24:10', '2026-12-23 08:60']) {
    assert.equal(parseDueTimestamp(due), 0);
    action.state.draftItems[0].dueAt = due;
    await action.commitDraft();
    assert.match(action.state.draftError, /截止日期/);
    assert.equal(action.state.tasks[0].dueAt, '2026-12-23');
  }
  assert.equal(events.length, 1);
  assert.equal(events[0].endTime, new Date(2026, 11, 23, 18).getTime());
  assert.equal(parseDueTimestamp('2028-02-29T04:05'), new Date(2028, 1, 29, 4, 5).getTime());
});

test('disabling, clearing the date and deleting only remove the marked event, even with a stale ID', async t => {
  const { events } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  const other = { ...events[0], description: '个人日程' };
  events[0].id = 99;
  events.push(other);
  for (const change of [{ addToCalendar: false }, { dueAt: '' }]) {
    action.openTaskEditor(action.state.tasks[0]);
    Object.assign(action.state.draftItems[0], change);
    await action.commitDraft();
    assert.deepEqual(events, [other]);
    assert.equal(action.state.tasks[0].calendarSynced, false);
    assert.equal(action.state.tasks[0].calendarEventId, '');
    action.openTaskEditor(action.state.tasks[0]);
    Object.assign(action.state.draftItems[0], { addToCalendar: true, dueAt: '2026-12-23' });
    await action.commitDraft();
    assert.equal(events.length, 2);
  }
  await action.deleteTask(initial);
  assert.deepEqual(events, [other]);
  assert.equal(action.state.tasks.length, 0);
});

test('failed updates and removals stay retryable without showing a successful sync', async t => {
  const { events } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  const cal = globalThis.pigoTestCalendar;
  const { updateEvent, deleteEvent } = cal;
  cal.updateEvent = async () => { throw new Error('offline'); };
  await action.updateQuadrant(initial, 'Q1');
  assert.equal(action.state.tasks[0].calendarSynced, false);
  assert.match(action.state.error, /offline/);
  cal.updateEvent = updateEvent;
  await action.syncSingleToCalendar(initial);
  assert.equal(events[0].title, '[Q1] 提交报告');
  assert.equal(action.state.tasks[0].calendarSynced, true);
  cal.deleteEvent = async () => { throw new Error('permission'); };
  action.openTaskEditor(action.state.tasks[0]);
  await action.deleteEditingTask();
  assert.match(action.state.draftError, /permission/);
  assert.equal(action.state.tasks.length, 1);
  assert.equal(events.length, 1);
  cal.deleteEvent = deleteEvent;
  await action.deleteEditingTask();
  assert.equal(action.state.tasks.length, 0);
  assert.equal(events.length, 0);
});

test('a local write failure neither creates an orphan nor deletes a linked event', async t => {
  const { events } = mockCalendar(t);
  let fail = true;
  const action = controller({ saveSetting: async () => { if (fail) throw new Error('full'); } });
  await createCalendarTask(action);
  assert.equal(events.length, 0);
  fail = false;
  await action.commitDraft();
  assert.equal(events.length, 1);
  fail = true;
  await assert.rejects(action.deleteTask(action.state.tasks[0]));
  assert.equal(events.length, 1);
  assert.equal(action.state.tasks[0].calendarSynced, true);
});

test('an undo while the completion update is pending still restores both reminders', async t => {
  const { events } = mockCalendar(t);
  const action = controller();
  const initial = await createCalendarTask(action);
  const cal = globalThis.pigoTestCalendar;
  const { updateEvent } = cal;
  const started = Promise.withResolvers();
  const release = Promise.withResolvers();
  cal.updateEvent = async event => {
    started.resolve();
    await release.promise;
    await updateEvent(event);
  };
  const first = action.toggleDone(initial);
  await started.promise;
  const second = action.toggleDone(initial);
  release.resolve();
  await Promise.all([first, second]);
  assert.equal(action.state.tasks[0].status, 'open');
  assert.deepEqual(events[0].reminderTime, [30, 120]);
  assert.equal(events.length, 1);
  assert.equal(action.state.undoTaskId, '');
});

const { planToday, overdueToday } = await import('../harmony/entry/src/main/ets/TodayAgenda.ets');
const clock = (h, m = 0) => new Date(2026, 11, 22, h, m).getTime();

test('today scheduling avoids overlapping meetings, local tasks and cross-day events and fits exact gaps', () => {
  const slots = planToday([{ dueAt: '2026-12-22 11:00' }], 3, [
    { start: clock(11), end: clock(12) },
    { start: clock(-3), end: clock(9, 2) },
    { start: clock(10, 2), end: clock(10, 18) },
    { start: clock(11, 30), end: clock(12, 30) },
  ], clock(8));
  assert.deepEqual(slots, [
    { start: clock(9, 2), end: clock(9, 32) },
    { start: clock(9, 32), end: clock(10, 2) },
    { start: clock(12, 30), end: clock(13) },
  ]);
});

test('a fully booked or nearly finished day still gets future reminders without crossing midnight', () => {
  for (const now of [clock(10), clock(23, 45)]) {
    const slots = planToday([], 3, [{ start: clock(0), end: clock(24) }], now);
    assert.equal(slots.length, 3);
    assert.equal(new Set(slots.map(slot => slot.start)).size, 3);
    for (const slot of slots) assert.ok(slot.start > now && slot.start < slot.end && slot.end < clock(24));
  }
  assert.deepEqual(planToday([], 1, [], clock(23, 59)), []);
});

test('overdue selection excludes finished, date-only today, future and unscheduled tasks', () => {
  const rows = ['2026-12-22 07:00', '2026-12-22', '2026-12-21', '', '2026-12-25'].map(dueAt => ({ dueAt }));
  rows.push({ dueAt: '2026-12-01', status: 'done' });
  assert.deepEqual(overdueToday(rows, clock(9)), [rows[2], rows[0]]);
});

test('one tap enables reminders and updates existing events silently, even with simultaneous taps', async t => {
  t.mock.method(Date, 'now', () => clock(9));
  const { events, adds } = mockCalendar(t);
  globalThis.pigoTestCalendars = [
    { queryEventInstances: async () => [{ startTime: clock(-10), endTime: clock(-9),
      instanceStartTime: clock(8), instanceEndTime: clock(10) }] },
    { queryEventInstances: async () => [{ startTime: clock(10), endTime: clock(10, 30) }] },
  ];
  t.after(() => { delete globalThis.pigoTestCalendars; });
  const settings = new Map();
  const action = controller({}, settings);
  action.openManualDraft(cwd);
  for (const [title, addToCalendar] of [['A', true], ['B', false]]) {
    action.addBlankDraftItem();
    Object.assign(action.state.draftItems.at(-1), { title, dueAt: '2026-12-21', addToCalendar });
  }
  await action.commitDraft();
  assert.equal(adds(), 1);
  await Promise.all([action.arrangeToday(), action.arrangeToday()]);
  assert.equal(action.state.notice, '');
  assert.equal(action.state.error, '');
  assert.equal(action.state.arranging, false);
  assert.equal(adds(), 2);
  assert.equal(events.find(e => e.title.endsWith('A')).id, 1);
  assert.deepEqual(events.map(e => e.startTime).sort(), [clock(10, 30), clock(11)]);
  for (const event of events) assert.deepEqual(event.reminderTime, [0]);
  const restored = controller({}, settings);
  restored.restorePending();
  for (const item of restored.state.tasks) {
    assert.ok(item.addToCalendar && item.calendarSynced);
    const event = events.find(e => String(e.id) === item.calendarEventId);
    assert.equal(event.startTime, parseDueTimestamp(item.remindAt));
    assert.equal(event.endTime, parseDueTimestamp(item.dueAt));
  }
  await restored.arrangeToday();
  assert.equal(adds(), 2);
});

test('single-row scheduling survives an unavailable calendar query and ignores unrelated items', async t => {
  t.mock.method(Date, 'now', () => clock(13));
  const { events } = mockCalendar(t);
  globalThis.pigoTestCalendar.queryEventInstances = async () => { throw new Error('unavailable'); };
  const original = ['a','b'].map(id => ({ ...task, id, quadrant: 'Q1', dueAt: '2026-12-21', status: 'open',
    addToCalendar: false, calendarSynced: false, calendarEventId: '', remindAt: '' }));
  const action = controller({}, new Map([['action_tasks_local_v1', JSON.stringify(original)]]));
  await action.arrangeToday('a');
  assert.equal(action.state.notice, '');
  assert.equal(events.length, 1);
  assert.ok(events[0].startTime > clock(13));
  assert.deepEqual(action.state.tasks.find(row => row.id === 'b'), original[1]);
  await action.arrangeToday('a');
  assert.equal(events.length, 1);
  await action.toggleDone(action.state.tasks.find(row => row.id === 'a'));
  assert.deepEqual(events[0].reminderTime, []);
  await action.undoLastDone();
  assert.deepEqual(events[0].reminderTime, [0]);
});
