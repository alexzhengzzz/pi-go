import './harmony-modules.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');
const { BridgeFailure } = await import('../harmony/entry/src/main/ets/model/PiGoTypes.ets');

const laptop = { address: 'http://127.0.0.1:18977', computerId: 'laptop', token: 'a'.repeat(64) };
const resident = { address: 'http://127.0.0.1:18978', computerId: 'mini', token: 'b'.repeat(64) };
const alternate = { address: 'http://127.0.0.1:18979', computerId: 'mini', token: 'c'.repeat(64) };
const cwd = '/same-workspace';
const task = { id: 'shared-id', title: 'Existing', cwd };

function controller(overrides = {}, settings = new Map()) {
  return new ActionTaskController({
    computers: () => [laptop, resident],
    residentComputerId: () => 'mini',
    foregroundComputerId: () => 'laptop',
    workspaceCwd: () => cwd,
    currentId: () => 'chat',
    scheduleEndpoint: (computer) => computer,
    scheduleComputerName: (computer) => computer.computerId,
    readSetting: (key) => settings.get(key) ?? '',
    saveSetting: async (key, value) => { settings.set(key, value); },
    getUIContext: () => ({ getHostContext: () => ({}) }),
    celebrate: () => {},
    openFollowUpSession: async () => true,
    ...overrides,
  });
}

test('a draft retains its original computer and request ID across a switch and lost response', async () => {
  const requests = [];
  const settings = new Map();
  let foreground = laptop.computerId;
  const binding = {
    foregroundComputerId: () => foreground,
    request: async (route, input, endpoint) => {
      if (route === '/tasks/sync') return { tasks: [] };
      assert.equal(route, '/tasks/commit-v2');
      requests.push({ input, endpoint });
      if (requests.length === 1) throw new Error('lost response');
      if (requests.length === 2) throw new BridgeFailure(403, 'workspace_not_allowed');
      return { tasks: [{ ...task, addToCalendar: false }], committedCount: 1 };
    },
  };
  const first = controller(binding, settings);
  first.openManualDraft(cwd);
  first.state.draftItems[0].title = 'New';
  foreground = resident.computerId;
  await first.commitDraft();
  assert.ok(first.state.pendingCommit);

  const restarted = controller(binding, settings);
  restarted.restorePending();
  assert.ok(restarted.state.pendingCommit);
  await restarted.retryPendingCommit();
  assert.ok(restarted.state.pendingCommit);
  await restarted.retryPendingCommit();
  assert.equal(restarted.state.pendingCommit, false);
  assert.equal(requests[0].endpoint, laptop);
  assert.deepEqual(requests, [requests[0], requests[0], requests[0]]);
});

test('task paging preserves the last complete snapshot and uses the reachable connection for the same computer', async () => {
  let offline = false;
  let computers = [laptop, resident, alternate];
  const mutations = [];
  const action = controller({
    computers: () => computers,
    request: async (route, input, endpoint) => {
      if (route !== '/tasks/sync') { mutations.push(endpoint); return {}; }
      if (endpoint === laptop) return { tasks: [task], ownersByCwd: { [cwd]: ['Laptop'] } };
      if (endpoint === resident) throw new Error('first connection unavailable');
      if (!input.taskCursor) return { tasks: [{ ...task, id: 'first-page' }], nextTaskCursor: 'second' };
      if (offline) throw new Error('second page offline');
      return { tasks: [{ ...task, id: 'page-two' }], ownersByCwd: { [cwd]: ['Mini'] } };
    },
  });
  await action.syncAll();
  assert.equal(action.state.tasks.length, 3);
  assert.deepEqual(action.ownersForWorkspace('mini', cwd), ['我', 'Mini']);
  assert.deepEqual(action.ownersForWorkspace('laptop', cwd), ['我', 'Laptop']);
  const owned = action.state.tasks.find((row) => row.id === 'page-two');
  await action.toggleDone(owned);
  assert.deepEqual(mutations, [alternate]);

  offline = true;
  await action.syncAll();
  assert.equal(action.state.tasks.length, 3);
  assert.match(action.state.error, /mini/);
  computers = [laptop];
  await action.deleteTask(owned);
  assert.deepEqual(mutations, [alternate]);
});

test('a lost CalendarKit add reply and a lost daemon acknowledgement never add a second event', async (t) => {
  const events = [];
  let adds = 0;
  globalThis.pigoTestCalendar = {
    getEvents: async () => events,
    addEvent: async (event) => {
      events.push({ ...event, id: ++adds });
      throw new Error('reply lost after write');
    },
  };
  t.after(() => { delete globalThis.pigoTestCalendar; });
  const settings = new Map();
  let acknowledged = false;
  let writes = 0;
  const binding = {
    computers: () => [laptop],
    residentComputerId: () => '',
    request: async (route, input) => {
      if (route === '/tasks/sync') return { tasks: [{ ...task, calendarSynced: acknowledged }] };
      assert.deepEqual(input.patch, { addToCalendar: true, calendarSynced: true });
      if (++writes === 1) throw new BridgeFailure(409, 'desktop_handoff_unconfirmed');
      acknowledged = true;
      return { task: { ...task, calendarSynced: true } };
    },
  };
  const first = controller(binding, settings);
  await first.syncAll();
  await first.syncSingleToCalendar(first.state.tasks[0]);
  assert.equal(adds, 1);
  await first.syncSingleToCalendar(first.state.tasks[0]);
  assert.match(first.state.notice, /待确认/);

  const restarted = controller(binding, settings);
  await restarted.syncAll();
  assert.equal(restarted.state.tasks[0].calendarEventId, '1');
  await restarted.syncSingleToCalendar(restarted.state.tasks[0]);
  assert.equal(adds, 1);
  assert.equal(writes, 2);
  assert.ok(restarted.state.tasks[0].calendarSynced);
});
