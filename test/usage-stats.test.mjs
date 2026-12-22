import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { UsageStats, usageStats } = await import('../harmony/entry/src/main/ets/model/UsageStats.ets');
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');
const { Meditation } = await import('../harmony/entry/src/main/ets/model/Meditation.ets');

function preferences() {
  const data = new Map();
  return {
    getSync: (key, fallback) => data.get(key) ?? fallback,
    putSync: (key, value) => data.set(key, value),
    flush: async () => {},
  };
}

function connected(storage) {
  const stats = new UsageStats();
  stats.connect(() => storage);
  return stats;
}

test('rates count distinct active local days, while counts include repeated visits', t => {
  const storage = preferences();
  const stats = connected(storage);
  const now = t.mock.method(Date, 'now', () => new Date(2026, 11, 26, 23, 59).getTime());
  stats.record('todo');
  stats.record('todo');
  now.mock.mockImplementation(() => new Date(2026, 11, 27, 0, 1).getTime());
  stats.record('todo');
  stats.record('create');
  now.mock.mockImplementation(() => new Date(2027, 0, 2, 0, 1).getTime());
  stats.record('info');
  const restarted = connected(storage);
  assert.equal(restarted.report(1).activeDays, 1);
  assert.equal(restarted.report(7).activeDays, 2);
  assert.deepEqual(restarted.report(7).actions[0], { label: '新建待办', days: 1, count: 1, rate: 50 });
  assert.deepEqual(restarted.report(30).pages[0], { label: '待办', days: 2, count: 3, rate: 67 });
  assert.deepEqual(restarted.report(1).pages[0], { label: '综合资讯', days: 1, count: 1, rate: 100 });
});

test('disable, expiry and clearing survive relaunch, including when no events are recorded', t => {
  const storage = preferences();
  const stats = connected(storage);
  const now = t.mock.method(Date, 'now', () => new Date(2026, 1, 1, 15).getTime());
  stats.record('ai');
  now.mock.mockImplementation(() => new Date(2026, 1, 2, 12).getTime());
  stats.record('stock');
  stats.setEnabled(false);
  const paused = connected(storage);
  assert.equal(paused.enabled, false);
  paused.record('send');
  assert.equal(paused.report(30).actions.every(row => row.count === 0), true);
  now.mock.mockImplementation(() => new Date(2026, 2, 3, 0).getTime());
  paused.refresh();
  assert.equal(paused.report(30).activeDays, 1);
  assert.deepEqual(JSON.parse(storage.getSync('days_v1')), [{ date: 20260202, counts: { stock: 1 } }]);
  paused.clear();
  const cleared = connected(storage);
  assert.equal(cleared.enabled, false);
  assert.equal(cleared.report(30).activeDays, 0);
  assert.equal(cleared.report(30).pages.every(row => row.rate === 0), true);
  cleared.setEnabled(true);
  cleared.record('daily');
  assert.equal(connected(storage).report(1).pages[0].count, 1);
});

test('only allowlisted counters survive storage and errors do not break the tracked operation', async () => {
  const storage = preferences();
  storage.putSync('days_v1', 'broken');
  const stats = connected(storage);
  assert.ok(stats.notice);
  stats.record('not a feature');
  assert.equal(stats.report(1).activeDays, 0);
  stats.record('meditation');
  await Promise.resolve();
  const [day] = JSON.parse(storage.getSync('days_v1'));
  storage.putSync('days_v1', JSON.stringify([{ date: day.date, counts: { meditation: 3, send: -1, title: 1 } }, day]));
  const cleaned = connected(storage);
  assert.deepEqual(JSON.parse(storage.getSync('days_v1')), [{ date: day.date, counts: { meditation: 3 } }]);
  storage.flush = async () => { throw new Error('disk full'); };
  cleaned.record('breathe');
  await Promise.resolve();
  assert.ok(cleaned.notice);
  assert.equal(cleaned.report(1).actions[0].count, 1);
});

test('real actions count successful commits, completions and new practices without saving user data', async () => {
  const storage = preferences();
  usageStats.connect(() => storage);
  let fail = true;
  const tasks = new ActionTaskController({
    readSetting: () => '',
    saveSetting: async () => { if (fail) throw new Error('disk full'); },
    foregroundComputerId: () => '', currentId: () => 'private-session', celebrate: () => {},
  });
  tasks.openQuickDraft('/private/workspace');
  tasks.state.draftItems[0].title = 'private task';
  await tasks.commitDraft();
  assert.equal(usageStats.report(1).activeDays, 0);
  fail = false;
  await tasks.commitDraft();
  await tasks.toggleDone(tasks.state.tasks[0]);
  await tasks.undoLastDone();
  const meditation = new Meditation();
  meditation.ready = true;
  meditation.stage = 'setup';
  meditation.checkpoint = () => {};
  meditation.start(Date.now(), 'private scene', 'private mix');
  meditation.start(Date.now(), 'private scene', 'private mix');
  meditation.pause(Date.now());
  meditation.resume(Date.now());
  const [day] = JSON.parse(storage.getSync('days_v1'));
  assert.deepEqual(day.counts, { create: 1, done: 1, practice: 1 });
  assert.deepEqual(Object.keys(day).sort(), ['counts', 'date']);
});

test('chart series keeps calendar gaps, separates visits from actions and matches both breakdowns', t => {
  const storage = preferences();
  const now = t.mock.method(Date, 'now', () => new Date(2026, 11, 31, 23, 55).getTime());
  const stats = connected(storage);
  stats.record('daily');
  stats.record('daily');
  stats.record('meditation');
  stats.record('practice');
  now.mock.mockImplementation(() => new Date(2027, 0, 2, 0, 5).getTime());
  stats.record('send');
  stats.record('create');
  const report = connected(storage).report(7);
  assert.equal(report.daily.length, 7);
  assert.equal(report.activeDays, 2);
  assert.deepEqual(report.daily.slice(-3), [
    { date: 20261231, visits: 3, operations: 1 },
    { date: 20270101, visits: 0, operations: 0 },
    { date: 20270102, visits: 0, operations: 2 },
  ]);
  assert.equal(report.visits, report.pages.reduce((n, row) => n + row.count, 0));
  assert.equal(report.operations, report.actions.reduce((n, row) => n + row.count, 0));
  assert.deepEqual(stats.report(1).daily, report.daily.slice(-1));
  assert.equal(stats.report(1).visits, 0);
  assert.equal(stats.report(1).operations, 2);
  const month = stats.report(30);
  assert.equal(month.daily.length, 30);
  assert.equal(month.daily[0].date, 20261204);
  assert.deepEqual(month.daily.slice(-7), report.daily);
  stats.clear();
  assert.equal(stats.report(30).daily.every(point => !point.visits && !point.operations), true);
});
