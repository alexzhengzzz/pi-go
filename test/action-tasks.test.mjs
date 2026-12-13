import './harmony-modules.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');
const {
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
    getEvents: async () => events,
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

test('the one-time desktop import preserves local completion and owners after restart', async () => {
  const settings = new Map();
  let requests = 0;
  const binding = {
    request: async (route) => {
      assert.equal(route, '/tasks/sync');
      requests += 1;
      return { tasks: [task], ownersByCwd: { [cwd]: ['Laptop'] } };
    },
  };
  const action = controller(binding, settings);
  await action.syncAll();
  assert.equal(action.state.tasks.length, 1);
  assert.deepEqual(action.state.ownersList, ['我', 'Laptop']);
  await action.toggleDone(action.state.tasks[0]);
  assert.equal(action.state.tasks[0].status, 'done');

  const restarted = controller(binding, settings);
  restarted.restorePending();
  await restarted.syncAll();
  assert.equal(restarted.state.tasks.length, 1);
  assert.equal(restarted.state.tasks[0].status, 'done');
  assert.equal(requests, 2);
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
