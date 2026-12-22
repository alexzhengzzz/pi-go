import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { Meditation, dayTitle } = await import('../harmony/entry/src/main/ets/model/Meditation.ets');
const { MeditationJournal, readEntry } = await import('../harmony/entry/src/main/ets/model/MeditationJournal.ets');

// Run the production statements against a real temporary SQLite file. Only
// adapt ArkData's result cursor and connection API, not the storage logic.
function device(t) {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-meditation-'));
  let db;
  const context = {
    fail: false,
    async getRdbStore(options) {
      assert.equal(options.encrypt, true);
      assert.equal(options.securityLevel, 'S3');
      db?.close();
      db = new DatabaseSync(join(dir, options.name));
      return {
        async executeSql(sql, values = []) {
          if (context.fail) throw new Error('disk failure');
          db.prepare(sql).run(...values);
        },
        async querySql(sql, values) {
          const rows = db.prepare(sql).all(...values);
          let i = -1;
          return {
            goToNextRow: () => ++i < rows.length,
            getString: index => Object.values(rows[i])[index],
            close() {}
          };
        }
      };
    },
    async launch() {
      const app = new Meditation();
      await app.connect(context);
      assert.ok(app.ready, app.error);
      return app;
    }
  };
  t.after(() => {
    db?.close();
    rmSync(dir, { recursive: true, force: true });
  });
  return context;
}

function start(app, at, minutes = 5) {
  app.stage = 'setup';
  app.minutes = minutes;
  app.start(at, '听雨', '细雨 · 远雷');
  assert.equal(app.stage, 'running');
}

function mockOrganizer(t, answer) {
  const calls = [];
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request(_url, options) {
        calls.push(JSON.parse(options.extraData).messages);
        const content = await answer(calls.length);
        return { responseCode: 200, result: JSON.stringify({ choices: [{ message: { content } }] }) };
      },
      destroy() {}
    })
  };
  t.after(() => { delete globalThis.pigoTestHttp; });
  return calls;
}

test('AI receives only the confirmed note, and preview, undo and adoption respect the local draft', async t => {
  const original = '听见雨声  肩膀松了一点';
  const revised = '听见雨声，肩膀松了一点。';
  const calls = mockOrganizer(t, () => revised);
  const phone = device(t);
  const app = await phone.launch();
  start(app, 1000);
  await app.finish(42000);
  app.change(original, '疲惫');
  await app.organize();
  app.confirm = 'organize';
  app.back();
  assert.equal(calls.length, 0);
  app.confirm = 'organize';
  await Promise.all([app.organize(), app.organize(), app.saveDraft()]);
  assert.equal(calls.length, 1);
  assert.equal(calls[0][0].role, 'system');
  assert.deepEqual(calls[0].slice(1), [{ role: 'user', content: original }]);
  assert.equal(app.proposal, revised);
  assert.equal(app.note, original);
  const [entry] = await app.journal.read(false);
  assert.equal(entry.note, '');
  assert.deepEqual(entry.draft, { note: original, mood: '疲惫' });
  app.applyProposal();
  assert.equal(app.confirm, '');
  assert.equal(app.note, revised);
  app.change(app.note, '轻松');
  app.undoOrganize();
  assert.equal(app.note, original);
  assert.equal(app.mood, '轻松');
  await app.closeEntry();
  await app.showHistory();
  app.openEntry(app.history[0].entries[0]);
  app.confirm = 'organize';
  await app.organize();
  app.back();
  assert.equal(app.proposal, '');
  assert.equal(app.dirty(), false);
  app.confirm = 'organize';
  await app.organize();
  app.applyProposal();
  await app.closeEntry();
  const next = await phone.launch();
  await next.showHistory();
  const saved = next.history[0].entries[0];
  assert.equal(saved.id, entry.id);
  assert.equal(saved.note, revised);
  assert.equal(saved.mood, '轻松');
  assert.equal(saved.seconds, 41);
  assert.equal(saved.draft, undefined);
});

test('dismissing or editing invalidates late AI results without cancelling a newer preview', async t => {
  const first = Promise.withResolvers();
  const second = Promise.withResolvers();
  mockOrganizer(t, n => n === 1 ? first.promise : second.promise);
  const app = await device(t).launch();
  start(app, 1000);
  await app.finish(10000);
  app.change('第一句', '');
  app.confirm = 'organize';
  const earlier = app.organize();
  app.back();
  assert.equal(app.organizing, false);
  app.confirm = 'organize';
  const later = app.organize();
  first.resolve('过期的回复');
  await earlier;
  assert.equal(app.organizing, true);
  assert.equal(app.proposal, '');
  app.back();
  app.change('继续手写', '');
  await app.closeEntry();
  await app.showHistory();
  app.openEntry(app.history[0].entries[0]);
  second.resolve('不应出现');
  await later;
  assert.equal(app.note, '继续手写');
  assert.equal(app.proposal, '');
  assert.equal(app.confirm, '');
});

test('AI skips blank or oversized notes and failures never prevent local editing and saving', async t => {
  const calls = mockOrganizer(t, n => {
    if (n === 1) throw new Error('offline');
    return n === 2 ? '  ' : '雨停了。';
  });
  const app = await device(t).launch();
  start(app, 1000);
  await app.finish(3000);
  const long = '雨'.repeat(2001);
  for (const note of ['  ', long]) {
    app.change(note, '平静');
    assert.equal(app.canOrganize(), false);
    app.confirm = 'organize';
    await app.organize();
    app.back();
  }
  assert.equal(calls.length, 0);
  await app.closeEntry();
  await app.showHistory();
  const saved = app.history[0].entries[0];
  assert.equal(saved.note, long);
  app.openEntry(saved);
  app.change('雨停了', '');
  app.confirm = 'organize';
  for (let i = 0; i < 2; i++) {
    await app.organize();
    assert.ok(app.organizeError);
    assert.equal(app.organizing, false);
    assert.equal(app.note, '雨停了');
    assert.equal(app.proposal, '');
  }
  await app.organize();
  assert.equal(app.organizeError, '');
  assert.equal(app.proposal, '雨停了。');
  app.applyProposal();
  app.change('雨停了。天亮了。', '');
  app.undoOrganize();
  assert.equal(app.note, '雨停了。天亮了。');
  await app.closeEntry(true);
  assert.equal(app.history[0].entries[0].note, long);
});

test('time is saved before reflection, and tapping finish twice cannot duplicate a session', async t => {
  const phone = device(t);
  const app = await phone.launch();
  const now = Date.now();
  start(app, now);
  assert.equal(app.timerText(), '05:00');
  assert.equal(app.tick(now + 299999), false);
  assert.equal(app.tick(now + 400000), true);
  const saving = app.finish(now + 400000);
  assert.equal(app.saved, false);
  assert.equal(app.stage, 'record');
  await Promise.all([saving, app.finish(now + 400001)]);
  assert.equal(app.saved, true);
  app.back();
  assert.equal(app.stage, 'home');
  const next = await phone.launch();
  await next.showHistory();
  assert.equal(next.history[0].entries.length, 1);
  const item = next.history[0].entries[0];
  assert.equal(item.seconds, 300);
  assert.equal(item.phase, 'timed');
  assert.equal(item.scene, '听雨');
  assert.equal(item.sound, '细雨 · 远雷');
  assert.equal(item.note, '');
});

test('free timer excludes paused time, preserves fractions and supports abandon', async t => {
  const app = await device(t).launch();
  start(app, 100, 0);
  app.pause(120500);
  app.resume(180500);
  app.tick(240100);
  assert.equal(app.timerText(), '03:00');
  app.pause(240100);
  await app.finish(300100);
  assert.equal(app.entry.seconds, 180);
  assert.equal(app.entry.phase, 'manual');
  await app.closeEntry();
  start(app, 400100);
  app.pause(401100);
  app.confirm = 'abandon';
  app.back();
  assert.equal(app.stage, 'paused');
  app.confirm = 'abandon';
  await app.remove();
  await app.showHistory();
  assert.equal(app.history[0].entries.length, 1);
});

test('local day survives midnight and later edits, same-day entries stay separate', async t => {
  const app = await device(t).launch();
  const now = new Date(2026, 11, 31, 23, 59).getTime();
  for (const at of [now - 3600000, now, now + 3600000]) {
    start(app, at);
    await app.finish(at + 120000);
    await app.closeEntry();
  }
  await app.showHistory();
  assert.equal(app.history.length, 2);
  assert.equal(app.history[1].seconds, 240);
  assert.equal(dayTitle(app.history[1].date, now + 3600000), '昨天');
  const old = app.history[1].entries[0];
  assert.equal(old.start, now);
  app.openEntry(old);
  app.change('绕路回家。\n闻到桂花香。', '轻松');
  await app.closeEntry();
  assert.equal(app.history[1].entries[0].id, old.id);
  assert.equal(app.history[1].entries[0].note, '绕路回家。\n闻到桂花香。');
  assert.equal(app.history[1].entries[1].note, '');
});

test('unsaved draft survives relaunch, discard restores original, queued writes do not revive deleted entries', async t => {
  const phone = device(t);
  let app = await phone.launch();
  const now = Date.now();
  start(app, now);
  await app.finish(now + 1000);
  app.change('原文', '平静');
  await app.closeEntry();
  await app.showHistory();
  app.openEntry(app.history[0].entries[0]);
  app.change('草稿', '疲惫');
  app.background();
  await app.journal.read(false);
  app = await phone.launch();
  await app.showHistory();
  const original = app.history[0].entries[0];
  assert.equal(original.note, '原文');
  app.openEntry(original);
  assert.equal(app.note, '草稿');
  app.back();
  assert.equal(app.confirm, 'leave');
  await app.closeEntry(true);
  const restored = app.history[0].entries[0];
  assert.equal(restored.mood, '平静');
  assert.equal(restored.draft, undefined);
  app.openEntry(restored);
  app.change('临时草稿', '');
  const pending = app.saveDraft();
  app.confirm = 'delete';
  await Promise.all([pending, app.remove()]);
  assert.deepEqual(await app.journal.read(false), []);
});

test('a failed write keeps the reflection and duration available for retry', async t => {
  const phone = device(t);
  const app = await phone.launch();
  start(app, 1000);
  phone.fail = true;
  await app.finish(42000);
  assert.equal(app.saved, false);
  app.back();
  assert.equal(app.stage, 'record');
  assert.equal(app.confirm, 'abandon');
  app.back();
  phone.fail = false;
  await app.saveDuration();
  app.change('仍然在这里', '说不清');
  phone.fail = true;
  await app.closeEntry();
  assert.ok(app.error);
  assert.equal(app.note, '仍然在这里');
  assert.equal(app.stage, 'record');
  phone.fail = false;
  await app.closeEntry();
  await app.showHistory();
  assert.equal(app.history[0].seconds, 41);
  assert.equal(app.history[0].entries[0].note, '仍然在这里');
});

test('relaunch finishes overdue timed sessions once and restores interrupted free practice paused', async t => {
  const phone = device(t);
  let app = await phone.launch();
  const now = Date.now();
  start(app, now - 500000, 3);
  await app.journal.read(true);
  app = await phone.launch();
  assert.equal(app.stage, 'record');
  assert.equal(app.entry.seconds, 180);
  await app.closeEntry();
  start(app, now - 60000, 0);
  app.tick(now - 40000);
  await app.journal.read(true);
  app = await phone.launch();
  assert.equal(app.stage, 'paused');
  assert.equal(app.timerText(), '00:20');
  app.resume(now);
  await app.finish(now + 10000);
  await app.closeEntry();
  await app.showHistory();
  assert.equal(app.history.flatMap(day => day.entries).length, 2);
});

test('editing earlier practice in the same minute never changes ordering or totals', async t => {
  const app = await device(t).launch();
  const now = new Date(2026, 11, 31, 23, 59).getTime();
  for (const at of [now, now + 30000]) {
    start(app, at, 0);
    await app.finish(at + 20000);
    await app.closeEntry();
  }
  await app.showHistory();
  app.openEntry(app.history[0].entries[1]);
  app.change('', '平静');
  await app.closeEntry();
  assert.equal(app.history[0].seconds, 40);
  assert.equal(app.history[0].entries[1].mood, '平静');
  assert.equal(app.history[0].entries[0].start, now + 30000);
});

test('reverting a draft retries a failed draft cleanup and never restores stale text', async t => {
  const phone = device(t);
  const app = await phone.launch();
  start(app, 1000);
  await app.finish(10000);
  app.change('不要恢复此草稿', '');
  await app.saveDraft();
  app.change('', '');
  phone.fail = true;
  await app.saveDraft();
  assert.ok(app.error);
  phone.fail = false;
  await app.closeEntry();
  const reboot = await phone.launch();
  await reboot.showHistory();
  assert.equal(reboot.history[0].entries[0].draft, undefined);
});

test('damaged row does not mask other records and the original three controls do not log practice', async t => {
  assert.equal(readEntry('{"seconds":5}'), undefined);
  assert.equal(readEntry('{'), undefined);
  const app = await device(t).launch();
  app.stage = 'breathe';
  app.back();
  app.stage = 'watch';
  app.back();
  app.mixer = true;
  app.back();
  assert.ok(app.journal instanceof MeditationJournal);
  assert.deepEqual(await app.journal.read(false), []);
  assert.deepEqual(await app.journal.read(true), []);
  start(app, 2000);
  await app.finish(5000);
  await app.journal.save({ id: 'broken', localStart: '2026.12.31', start: 0 });
  assert.equal((await app.journal.read(false)).length, 1);
});
