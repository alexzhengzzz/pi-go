import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { FeedService } from '../host/daemon/feed.mjs';
import { TrendWatch } from '../host/daemon/trend-watch.mjs';
import './harmony-modules.mjs';
const { TrendMonitor, trendSymbols, trendQuestion, marketRows } = await import('../harmony/entry/src/main/ets/model/TrendMonitor.ets');

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'pigo-trend-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const clock = { time: '2026-12-18T15:29:00+08:00' };
  const now = () => Date.parse(clock.time);
  const feed = new FeedService(join(dir, 'feed.json'), { now });
  const calls = [];
  const data = { group: 'S1_observe', candidates: [] };
  const scan = async ({ symbols, discovery, day }) => {
    calls.push({ day, discovery });
    return { date: day || '2026-12-17', candidates: data.candidates,
      market: discovery ? { scanned: 5223, entries: data.candidates.map(c => ({ group: 'S1_actionable', score: 85, ...c })) } : undefined,
      rows: symbols.map(id => ({ id, name: '样本', reason: '收盘判断', group: data.group, score: 82 })) };
  };
  const service = () => new TrendWatch(join(dir, 'trend.json'), { feed, now, scan });
  const watch = service();
  const config = { operation: 'update', revision: 0, symbols: ['sh600256'], enabled: true,
    digest: true, alerts: true, discovery: false };
  return { service, watch, feed, clock, calls, config, data };
}

test('Shanghai close, restart deduplication, missing bars and real group transitions', async t => {
  const { watch, feed, clock, calls, config, data, service } = fixture(t);
  assert.equal(watch.sync(config)[0], 200);
  assert.equal(watch.sync(config)[0], 409);
  assert.equal(calls.length, 0);
  clock.time = '2026-12-18T15:30:00+08:00';
  await watch.tick();
  assert.deepEqual(calls, [{ day: '2026-12-18', discovery: false }]);
  assert.equal(feed.state.cards.length, 1);
  const restored = service();
  await restored.tick();
  clock.time = '2026-12-19T17:30:00+08:00';
  await restored.tick();
  assert.equal(calls.length, 1);
  for (const [day, group] of [[21,'S1_observe'], [22,'unavailable'], [23,'S2_watch'], [24,'S2_watch'], [25,'S3_warning']]) {
    clock.time = `2026-12-${day}T15:35:00+08:00`;
    data.group = group;
    await restored.tick();
  }
  assert.deepEqual(restored.state.rows[0].history.map(r => r.group), ['S3_warning', 'S2_watch', 'S1_observe']);
  assert.equal(feed.state.cards.filter(c => c.channel === 'daily').length, 6);
  const signals = feed.state.cards.filter(c => c.channel === 'stock');
  assert.equal(signals.length, 2);
  assert.match(signals[1].markdown, /趋势观察 → 回调机会/);
  assert.match(signals[0].markdown, /回调机会 → 高位预警/);
  assert.equal(feed.pushableEvents().length, 6);
});

test('pre-open baseline is silent, discovery only notifies on new actionable entries and never edits symbols', async t => {
  const { watch, config, feed, data, clock, service } = fixture(t);
  clock.time = '2026-12-18T08:30:00+08:00';
  watch.sync({ ...config, discovery: true });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(watch.state.date, '2026-12-17');
  assert.equal(feed.state.cards.length, 0);
  clock.time = '2026-12-18T15:30:00+08:00';
  data.candidates = [{ id: 'sz300224', name: '样本', reason: '条件成立' }];
  await watch.tick();
  clock.time = '2026-12-21T15:30:00+08:00';
  await watch.tick();
  assert.equal(feed.state.cards.filter(c => c.channel === 'stock').length, 1);
  assert.deepEqual(service().state.symbols, config.symbols);
  assert.deepEqual(watch.state.candidates, data.candidates);
  watch.sync({ ...config, enabled: false, revision: 1 });
  assert.deepEqual(watch.state.rows, []);
  assert.deepEqual(watch.state.symbols, []);
  assert.deepEqual(watch.state.candidates, []);
});

test('zero actionable still shows distinct groups, no alert for observations and no scan on explicit add', async t => {
  const { watch, config, clock, calls, feed, service } = fixture(t);
  const entries = ['S1_observe', 'S1_observe', 'S2_watch', 'S3_warning'].map((group, n) => ({
    group, id: `sh60000${n}`, name: `示例${n}`, score: 81, reason: '核对条件', bars: [[11, 12, 10, 11.5]]
  }));
  watch.sync({ ...config, discovery: true });
  clock.time = '2026-12-18T15:30:00+08:00';
  const scan = watch.scan;
  watch.scan = async input => ({ ...await scan(input), market: { scanned: 5223, entries } });
  await watch.tick();
  const market = service().state.market;
  assert.equal(market.scanned, 5223);
  assert.deepEqual(marketRows(market.entries, '').map(item => item.id), ['sh600000', 'sh600002', 'sh600001']);
  assert.equal(marketRows(market.entries, 'S1_actionable').length, 0);
  assert.equal(marketRows(market.entries, 'S3_warning')[0].label, '高位预警');
  assert.match(trendQuestion({ ...market.entries[0], checks: [{ passed: false, text: '评分差 1 分' }] }, '2026-12-18'),
    /示例0.*未满足 评分差 1 分/s);
  assert.equal(feed.state.cards.filter(card => card.channel === 'stock').length, 0);
  watch.sync({ ...config, discovery: true, revision: 1, symbols: ['sh600256', 'sh600002'] });
  assert.equal(calls.length, 1);
  assert.equal(watch.state.rows.find(row => row.id === 'sh600002').group, 'S2_watch');
  assert.equal(watch.state.market.entries.length, 4);
  const monitor = new TrendMonitor();
  monitor.select('S3_warning');
  monitor.showAll = true;
  monitor.expandedId = 'sh600003';
  monitor.analysisId = 'sh600256';
  monitor.back();
  assert.equal(monitor.analysisId, '');
  assert.equal(monitor.expandedId, 'sh600003');
  monitor.back();
  assert.equal(monitor.expandedId, '');
  monitor.back();
  assert.equal(monitor.showAll, false);
  monitor.back();
  assert.equal(monitor.category, '');
  assert.equal(monitor.back(), false);
});

test('legacy discovery defaults migrate once, preserving pauses and subsequent opt-outs', t => {
  const { watch, service, config } = fixture(t);
  for (const enabled of [true, false]) {
    watch.save({ ...watch.state, enabled, version: undefined, discovery: false, completed: '2026-12-17' });
    const migrated = service();
    assert.equal(migrated.state.enabled, enabled);
    assert.equal(migrated.state.discovery, true);
    if (enabled) assert.equal(migrated.state.completed, '');
    assert.equal(migrated.sync({ ...config, enabled, revision: migrated.state.revision })[0], 200);
    assert.equal(service().state.discovery, false);
  }
});

test('explicit pause survives fresh phone sync', async t => {
  const { watch, config } = fixture(t);
  watch.sync({ ...config, enabled: false, discovery: true });
  await new TrendMonitor().sync('A', [{ id: 'sh600256' }], async input => watch.sync(input)[1]);
  assert.equal(watch.state.enabled, false);
  assert.equal(watch.state.revision, 1);
});

test('stale index, invalid symbols, failures and a late result after disable create no false signals', async t => {
  const { watch, config, feed, clock } = fixture(t);
  for (const symbols of [['usGOOG'], ['sh588000'], ['sz002837', 'sz002837'], ['--day'], Array(21).fill('sz300224')]) {
    assert.equal(watch.sync({ ...config, symbols })[0], 400);
  }
  watch.sync(config);
  clock.time = '2026-12-18T15:31:00+08:00';
  watch.scan = async () => ({ skipped: true, date: '2026-12-17' });
  await watch.tick();
  assert.equal(watch.state.date, '');
  assert.equal(feed.state.cards.length, 0);
  clock.time = '2026-12-18T16:32:00+08:00';
  watch.scan = async () => { throw new Error('network'); };
  await watch.tick();
  assert.ok(watch.state.error);
  assert.equal(feed.state.cards.length, 1);
  clock.time = '2026-12-18T17:32:00+08:00';
  let resolve;
  watch.scan = () => new Promise(done => { resolve = done; });
  const pending = watch.tick();
  watch.sync({ ...config, enabled: false, revision: 1 });
  resolve({ date: '2026-12-18', rows: [], candidates: [] });
  await pending;
  assert.equal(watch.state.date, '');
  assert.equal(feed.state.cards.length, 1);
});

test('phone sync filters ETFs and US, keeps order local, avoids a stale host reply and prepares AI context', async t => {
  const { watch } = fixture(t);
  const monitor = new TrendMonitor();
  const rows = ['sz002837','sh588000','usNVDA','sh603039'].map(id => ({ id }));
  assert.deepEqual(trendSymbols(rows), ['sh603039','sz002837']);
  const request = async input => watch.sync(input)[1];
  await monitor.sync('A', rows, request);
  assert.deepEqual(watch.state.symbols, ['sh603039','sz002837']);
  assert.equal(watch.state.discovery, true);
  await monitor.sync('A', rows, request, 'discovery', false);
  await monitor.sync('A', [...rows].reverse(), request);
  assert.equal(watch.state.revision, 2);
  assert.equal(watch.state.discovery, false);
  assert.equal(rows[0].id, 'sz002837');
  await monitor.sync('A', rows.slice(1), request);
  assert.deepEqual(watch.state.symbols, ['sh603039']);
  const pending = monitor.sync('A', rows, request);
  monitor.reset();
  await pending;
  assert.equal(monitor.snapshot, undefined);
  const prompt = trendQuestion({ id: 'sz002837', name: '测试', group: 'S2_watch', label: '回调观察',
    history: [{date:'2026-12-17', label:'趋势健康'}], reason:'等待确认' }, '2026-12-18');
  assert.match(prompt, /sz002837.*V10/s);
  assert.match(prompt, /2026-12-18.*S2_watch.*等待确认.*2026-12-17.*趋势健康/s);
});
