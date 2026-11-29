import './harmony-modules.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');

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
