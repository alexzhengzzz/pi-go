import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';
const { stockId, parseStockQuote, StockWatch, fetchStockQuote, changeText } =
  await import('../harmony/entry/src/main/ets/model/StockWatch.ets');

function payload(id, date = '20261218', points = ['0930 1.02 100', '0931 1.03 200']) {
  const fields = Array(35).fill('');
  fields[0] = id.startsWith('us') ? 'delay' : '1';
  fields[1] = '测试';
  fields[2] = id.slice(2) + (id.startsWith('us') ? '.OQ' : '');
  fields[3] = '1.030';
  fields[4] = '1.00';
  fields[30] = id.startsWith('us') ? '2026-12-18 16:00:02' : '20261218150501';
  fields[32] = '3.00';
  return JSON.stringify({ code: 0, data: { [id]: { qt: { [id]: fields }, data: { date, data: points } } } });
}

function storage() {
  const data = new Map();
  return {
    read: key => data.get(key) ?? '',
    write: async (key, value) => { data.set(key, value); }
  };
}

function mock(t, load) {
  let closed = 0;
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      request: async (url, options) => {
        assert.equal(options.usingCache, false);
        const parsed = new URL(url);
        return { responseCode: 200, result: await load(parsed.searchParams.get('code'), parsed.pathname) };
      },
      destroy: () => { closed++; }
    })
  };
  t.after(() => { delete globalThis.pigoTestHttp; });
  return () => closed;
}

test('watch input supports explicit indices, equities, ETFs and tickers, rejecting URL input', async () => {
  assert.equal(stockId(' 510300 '), 'sh510300');
  assert.equal(stockId('000001'), 'sz000001');
  assert.equal(stockId('SH000001'), 'sh000001');
  assert.equal(stockId('msft'), 'usMSFT');
  assert.equal(stockId('us:abc'), 'usABC');
  assert.equal(stockId('us:A&B'), '');
  await assert.rejects(fetchStockQuote('sh123456&code=usABC'), /symbol_invalid/);
});

test('mainland line omits lunch, after-hours and invalid data, preserves precision and breaks at date rollover', () => {
  const id = 'sh510300';
  const quote = parseStockQuote(id, payload(id, '20261218', [
    '0929 1.00', '0930 1.01', '0940 NaN', '0950 0', '1130 1.02', '1200 1.04',
    '1301 1.03', '1500 1.03', '1530 1.06'
  ]));
  assert.deepEqual(quote.minutes, [0, 120, 121, 240]);
  assert.deepEqual(quote.prices, [1.01, 1.02, 1.03, 1.03]);
  assert.equal(quote.price, '1.030');
  assert.equal(changeText(quote.change), '+3.00%');
  assert.deepEqual(parseStockQuote(id, payload(id, '20261217')).prices, []);
  assert.throws(() => parseStockQuote(id, '{"code":0,"data":{}}'));
  assert.throws(() => parseStockQuote(id, payload(id).replace('"1.030"', '"0"')));
});

test('US minutes use their own endpoint, date, time scale and delay label', async t => {
  const closed = mock(t, (id, path) => {
    assert.equal(path, '/appstock/app/UsMinute/query');
    return payload(id, '20261218', ['0930 1.02', '1200 1.01', '1600 1.03']);
  });
  const quote = await fetchStockQuote('usMSFT');
  assert.equal(quote.delayed, true);
  assert.equal(parseStockQuote('usMSFT', payload('usMSFT').replace('"delay"', '"200"')).delayed, false);
  assert.equal(quote.time, '16:00');
  assert.deepEqual(quote.minutes, [0, 150, 390]);
  assert.equal(closed(), 1);
});

test('watch preserves saved order, renders fresh rows independently and restores offline cache', async t => {
  const prefs = storage();
  const seed = () => '["sh510300","usMSFT","sh510300","bad"]';
  const w = new StockWatch();
  w.init(prefs, seed);
  let offline = false;
  const closed = mock(t, id => {
    if (offline && id === 'usMSFT') throw new Error('offline');
    return payload(id);
  });
  await w.refresh();
  assert.deepEqual(w.rows.map(r => r.id), ['sh510300', 'usMSFT']);
  assert.ok(w.rows.every(r => !r.stale && r.revision === 1));
  await w.save(w.rows.slice().reverse());
  const restored = new StockWatch();
  restored.init(prefs, seed);
  assert.equal(restored.rows[0].id, 'usMSFT');
  assert.equal(restored.rows[0].quote.price, '1.030');
  assert.ok(restored.rows.every(r => r.stale));
  offline = true;
  await restored.refresh();
  assert.ok(restored.rows[0].stale && !restored.rows[1].stale);
  assert.equal(closed(), 4);
  await restored.save([]);
  const empty = new StockWatch();
  empty.init(prefs, seed);
  assert.deepEqual(empty.rows, []);
});

test('leaving a page invalidates incomplete responses and stops queued requests', async t => {
  let release;
  const pending = new Promise(r => { release = r; });
  const closed = mock(t, async id => { await pending; return payload(id); });
  const w = new StockWatch();
  w.init(storage(), () => '["sh510300","usMSFT","sz000001","usIBM"]');
  const first = w.refresh();
  await w.refresh();
  w.stop();
  release();
  await first;
  assert.equal(closed(), 3);
  assert.equal(w.loading, false);
  assert.ok(w.rows.every(r => !r.quote));
});

test('empty local builds can add symbols and invalid edits leave the saved list intact', async () => {
  const w = new StockWatch();
  w.init(storage(), () => { throw new Error('missing optional rawfile'); });
  assert.deepEqual(w.rows, []);
  w.standalone = true;
  w.editing = true;
  const row = { id: 'sh510300', stale: true };
  await w.save([row]);
  assert.equal(w.editing, false);
  await assert.rejects(w.save([row, row]), /invalid_watchlist/);
  assert.deepEqual(w.rows, [row]);
  w.selected = row.id;
  assert.ok(w.back());
  assert.equal(w.selected, '');
  assert.ok(w.standalone);
  assert.ok(w.back());
  assert.equal(w.standalone, false);
  assert.ok(!w.back());
});

test('unchanged quotes avoid redraw and older snapshots never roll back the displayed price', async t => {
  const w = new StockWatch();
  w.init(storage(), () => '["sh510300"]');
  let old = false;
  mock(t, id => old ? payload(id).replace('20261218150501', '20261217150501') : payload(id));
  await w.refresh();
  const first = w.rows[0];
  await w.refresh();
  assert.equal(w.rows[0], first);
  old = true;
  await w.refresh();
  assert.ok(w.rows[0].stale);
  assert.equal(w.rows[0].quote.date, '20261218');
  assert.match(w.error, /缓存/);
});

test('overview shows all six, previews ten when longer, and restores expansion on detail back', async () => {
  const watch = new StockWatch();
  const ids = Array.from({ length: 12 }, (_, i) => 'sh' + (600000 + i));
  watch.init(storage(), () => JSON.stringify(ids.slice(0, 6)));
  assert.equal(watch.visibleRows().length, 6);
  await watch.save(ids.map(id => ({ id, stale: true })));
  assert.deepEqual(watch.visibleRows().map(r => r.id), ids.slice(0, 10));
  watch.expanded = true;
  assert.equal(watch.visibleRows().length, 12);
  watch.selected = ids[10];
  assert.deepEqual(watch.visibleRows().map(r => r.id), [ids[10]]);
  watch.back();
  assert.equal(watch.visibleRows().length, 12);
});

function marketPayload(id, status) {
  const data = JSON.parse(payload(id));
  data.data[id].qt.market = ['2026-12-19 13:13:28|' + status];
  return JSON.stringify(data);
}

test('market labels follow the exact exchange flag, independent of the date and delay on individual quotes', () => {
  const status = 'NEWUS_open_交易中|SH_close_已休市|SZ_close_已休市|US_close_已休市|USA_open_交易中';
  const watch = new StockWatch();
  watch.rows = ['sh510300', 'sz000001', 'usMSFT'].map(id =>
    ({ id, quote: parseStockQuote(id, marketPayload(id, status)), stale: false }));
  assert.equal(watch.marketSummary(), '腾讯行情  ·  沪深已收盘  ·  美股常规盘已收盘');
  assert.equal(parseStockQuote('sh510300', marketPayload('sh510300', 'SH_close_午间休市')).marketStatus, '午休中');
  assert.equal(parseStockQuote('sz000001', marketPayload('sz000001', 'SZ_close_未开盘')).marketStatus, '未开盘');
  const delayed = parseStockQuote('usMSFT', marketPayload('usMSFT', 'US_open_交易中'));
  assert.equal(delayed.delayed, true);
  assert.equal(delayed.marketStatus, '交易中');
  assert.equal(parseStockQuote('usMSFT', payload('usMSFT')).marketStatus, '');
});

test('cached and failed quotes cannot advertise a previous trading state', async t => {
  const watch = new StockWatch();
  const prefs = storage();
  const seed = () => '["sh510300","usMSFT"]';
  let offline = false;
  mock(t, id => {
    if (offline) throw new Error('offline');
    return marketPayload(id, 'SH_open_交易中|US_close_已收盘');
  });
  watch.init(prefs, seed);
  await watch.refresh();
  assert.match(watch.marketSummary(), /沪深交易中.*美股常规盘已收盘/);
  const restored = new StockWatch();
  restored.init(prefs, seed);
  assert.equal(restored.marketSummary(), '腾讯行情');
  offline = true;
  await watch.refresh();
  assert.equal(watch.marketSummary(), '腾讯行情');
});

test('refresh clock tracks only complete successes and survives a restart, partial failure, outage and recovery', async t => {
  const prefs = storage();
  const seed = () => '["sh510300","usMSFT"]';
  let mode = 'ok';
  mock(t, id => {
    if (mode === 'offline' || (mode === 'partial' && id === 'usMSFT')) throw new Error('offline');
    return payload(id);
  });
  let now = Date.now();
  t.mock.method(Date, 'now', () => now);
  const first = new StockWatch();
  first.init(prefs, seed);
  const refresh = first.refresh();
  assert.equal(first.refreshText(), '更新中…');
  await refresh;
  const stamp = first.lastCompleteAt;
  assert.equal(stamp, now);
  assert.match(first.refreshText(), /^刷新于 \d\d:\d\d:\d\d$/);
  const next = new StockWatch();
  next.init(prefs, seed);
  assert.equal(next.lastCompleteAt, stamp);
  mode = 'partial';
  now += 30000;
  await next.refresh();
  assert.equal(next.refreshText(), '部分更新失败');
  assert.match(next.failureText(), /上次全部更新 .*1 只显示缓存/);
  assert.equal(next.lastCompleteAt, stamp);
  mode = 'offline';
  now += 30000;
  await next.refresh();
  assert.equal(next.refreshText(), '更新失败');
  assert.equal(next.lastCompleteAt, stamp);
  assert.match(next.failureText(), /2 只显示缓存/);
  mode = 'ok';
  await next.refresh();
  assert.equal(next.lastCompleteAt, now);
  assert.equal(next.error, '');
  await next.save(next.rows.slice(0, 1));
  assert.equal(next.lastCompleteAt, 0);
});

test('first failure has no invented success time and older seconds within a minute cannot replace a quote', async t => {
  const watch = new StockWatch();
  watch.init(storage(), () => '["usMSFT"]');
  let second = 0;
  mock(t, id => {
    if (!second) throw new Error('offline');
    return payload(id).replace('16:00:02', '16:00:0' + second);
  });
  await watch.refresh();
  assert.equal(watch.refreshText(), '更新失败');
  assert.equal(watch.failureText(), '1 只暂无报价');
  second = 9;
  await watch.refresh();
  second = 2;
  await watch.refresh();
  assert.equal(watch.refreshText(), '更新失败');
  assert.equal(watch.rows[0].quote.quoteStamp, '20261218160009');
});

test('user-added trend candidate appends once, preserves original watch order and survives restart', async t => {
  const store = storage();
  const watch = new StockWatch();
  const seed = () => '["usNVDA","sh588000","sz002837"]';
  watch.init(store, seed);
  mock(t, id => id === 'sh600000' ? '{}' : payload(id));
  await assert.rejects(watch.addCandidate('sh600000'));
  assert.deepEqual(watch.rows.map(r => r.id), JSON.parse(seed()));
  await watch.addCandidate('sh600256');
  await watch.addCandidate('sh600256');
  const restored = new StockWatch();
  restored.init(store, seed);
  assert.deepEqual(restored.rows.map(r => r.id), [...JSON.parse(seed()), 'sh600256']);
});

test('extended session prices are labeled and isolated from the US regular session and the market status', () => {
  const body = JSON.parse(marketPayload('usMSFT', 'US_close_已休市'));
  const parsed = (tag, time, last = '1.04') => {
    body.data.usMSFT.pandata = { tag, time, last, pct: '0.97' };
    return parseStockQuote('usMSFT', JSON.stringify(body));
  };
  const after = parsed('after', '2026-12-18 20:01:00');
  assert.equal(after.extended.price, '1.04');
  assert.equal(after.extended.session, '盘后');
  assert.equal(after.price, '1.030');
  assert.equal(after.marketStatus, '已收盘');
  assert.equal(after.prices.length, 2);
  assert.equal(parsed('night', '2026-12-18 22:00:00').extended.session, '夜盘');
  assert.equal(parsed('pre', '2026-12-18 08:00:00').extended, undefined);
  assert.equal(parsed('unknown', '2026-12-18 20:00:00').extended, undefined);
  assert.equal(parsed('after', '2026-12-18 20:01:00', '0').extended, undefined);
  assert.equal(parseStockQuote('usMSFT', marketPayload('usMSFT', 'US_night_夜盘交易中')).marketStatus, '夜盘');
});
