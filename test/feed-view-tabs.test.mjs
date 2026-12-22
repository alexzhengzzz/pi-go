import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { AI_VIEW_TABS, FEED_CHANNEL_TABS, FEED_HOME_TABS, FeedController } = await import(
  '../harmony/entry/src/main/ets/model/FeedController.ets'
);

function makeCard(id, overrides = {}) {
  return {
    id,
    channel: 'stock',
    priority: 'normal',
    card_type: 'signal',
    title: `卡片 ${id}`,
    summary: '测试摘要',
    markdown_preview: '测试摘要',
    has_markdown: false,
    images: [],
    image_urls: [],
    tags: [],
    dedup_key: `dedup:${id}`,
    cooldown_sec: 0,
    actions: [],
    created_at: 1_797_150_000_000,
    updated_at: 1_797_150_000_000,
    read_at: null,
    starred: false,
    suppressed_count: 0,
    ...overrides,
  };
}

function makeHost(shared) {
  const companion = {
    address: 'http://127.0.0.1:18977',
    token: 'secret-token',
    computerId: 'computer-1',
    computerName: '测试电脑',
  };
  const endpoint = { address: companion.address, token: companion.token };
  return {
    isPaired: () => true,
    visible: () => false,
    base: () => companion.address,
    endpoint: () => endpoint,
    computers: () => [companion],
    scheduleEndpoint: () => endpoint,
    scheduleComputerName: () => companion.computerName,
    switchToComputer: () => {},
    client: () => { throw new Error('not_used'); },
    liveViewsEnabled: () => false,
    takeoverConsoleOpen: () => false,
    themeMotionEnabled: () => false,
    settings: () => ({
      getSync: (key, fallback) => (shared.settings.has(key) ? shared.settings.get(key) : fallback),
    }),
    saveSetting: async (key, value) => { shared.settings.set(key, value); },
    request: async (path, input) => {
      shared.requests.push({ path, input });
      if (path.startsWith('/api/feed?')) {
        const url = new URL(`http://localhost${path}`);
        const channel = url.searchParams.get('channel') ?? 'all';
        const starred = url.searchParams.get('starred') === '1';
        const unreadOnly = url.searchParams.get('unread_only') === '1';
        const cards = shared.remoteCards.filter((card) => {
          if (channel === 'info' && card.channel !== 'stock' && card.channel !== 'daily') return false;
          if (channel === 'ai' && card.channel !== 'agent') return false;
          if (channel !== 'all' && channel !== 'info' && channel !== 'ai' && card.channel !== channel) return false;
          if (starred && card.starred !== true) return false;
          if (unreadOnly && card.read_at !== null && card.read_at !== undefined) return false;
          return true;
        });
        const counts = { all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: 0 };
        for (const card of shared.remoteCards) {
          if (card.starred) counts.starred += 1;
          if (card.read_at === null || card.read_at === undefined) {
            counts.all += 1;
            if (counts[card.channel] !== undefined) counts[card.channel] += 1;
          }
        }
        return { cards, unread_counts: counts, active_live_card: null, next_cursor: '' };
      }
      if (path === '/api/feed/read-all') {
        const channel = input?.channel ?? 'all';
        for (const card of shared.remoteCards) {
          const matches = channel === 'all'
            ? true
            : channel === 'starred'
              ? card.starred
              : channel === 'info'
                ? (card.channel === 'stock' || card.channel === 'daily')
                : channel === 'ai'
                  ? (card.channel === 'agent')
                  : card.channel === channel;
          if (matches) {
            if (!card.read_at) card.read_at = Date.now();
          }
        }
        const counts = { all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: 0 };
        for (const card of shared.remoteCards) {
          if (card.starred) counts.starred += 1;
          if (card.read_at === null || card.read_at === undefined) {
            counts.all += 1;
            if (counts[card.channel] !== undefined) counts[card.channel] += 1;
          }
        }
        return { unread_counts: counts };
      }
      const readMatch = /^\/api\/feed\/([^/]+)\/read$/.exec(path);
      if (readMatch) {
        const id = decodeURIComponent(readMatch[1]);
        const target = shared.remoteCards.find((card) => card.id === id);
        if (target) target.read_at = input?.read ? Date.now() : null;
        return { card: target ? { ...target } : undefined };
      }
      const starMatch = /^\/api\/feed\/([^/]+)\/star$/.exec(path);
      if (starMatch) {
        const id = decodeURIComponent(starMatch[1]);
        const target = shared.remoteCards.find((card) => card.id === id);
        if (target) target.starred = Boolean(input?.starred);
        return { card: target ? { ...target } : undefined };
      }
      throw new Error(`unexpected_request:${path}`);
    },
    getUIContext: () => ({
      animateTo: (_options, update) => update(),
      getPromptAction: () => ({ showToast: () => {} }),
    }),
    onUnauthorized: () => {},
  };
}

test('home tabs expose info/ai/todo/meditation and info uses a single row with all content by default', () => {
  assert.deepEqual(FEED_HOME_TABS.map((t) => [t.id, t.label]), [
    ['info', '资讯'],
    ['ai', 'AI'],
    ['todo', '待办'],
    ['meditation', '静心'],
  ]);
  assert.deepEqual(FEED_CHANNEL_TABS.map((t) => [t.id, t.label]), [
    ['info', '综合'],
    ['stock', '盯盘'],
    ['daily', '日报'],
    ['starred', '收藏'],
  ]);
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const controller = new FeedController(makeHost(shared));
  assert.equal(controller.state.activeHomeTab, 'info');
  assert.equal(controller.state.activeChannel, 'info');
  assert.equal(controller.state.activeViewTab, 'all');
  controller.dispose();
});

test('FeedController separates 资讯 (stock+daily) from AI (agent+system) and combines with unread/all/starred', async (t) => {
  const shared = {
    settings: new Map(),
    requests: [],
    remoteCards: [
      makeCard('card_1', { channel: 'stock', read_at: null, starred: false, created_at: 500 }),
      makeCard('card_2', { channel: 'stock', read_at: 1000, starred: true, created_at: 400 }),
      makeCard('card_3', { channel: 'daily', read_at: 2000, starred: false, created_at: 300 }),
      makeCard('card_4', { channel: 'daily', read_at: null, starred: true, created_at: 200 }),
      makeCard('card_5', { channel: 'agent', read_at: null, starred: false, created_at: 150 }),
      makeCard('card_6', { channel: 'system', read_at: null, starred: false, created_at: 100 }),
    ],
  };
  const controller = new FeedController(makeHost(shared));
  t.after(() => controller.dispose());

  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map(c => c.id), ['card_1', 'card_2', 'card_3', 'card_4']);
  controller.selectViewTab('unread');
  await controller.refresh(false);
  assert.equal(controller.state.activeHomeTab, 'info');
  assert.equal(controller.state.activeViewTab, 'unread');
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_1', 'card_4']);
  assert.equal(controller.homeTabBadgeCount('info'), 2);
  assert.equal(controller.homeTabBadgeCount('ai'), 1);

  // Marking a card read inside 未读 removes it optimistically
  await controller.markRead('card_1', true, true);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_4']);

  // Switch filter to 全部 -> shows all 4 info cards (excludes agent/system)
  controller.selectViewTab('all');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_1', 'card_2', 'card_3', 'card_4']);

  // Switch info sub-channel to 日报 (daily)
  controller.selectChannel('daily');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_3', 'card_4']);

  const before = shared.requests.length;
  controller.selectChannel('starred');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(shared.requests.length - before, 1);
  assert.equal(controller.state.activeChannel, 'info');
  assert.deepEqual(controller.displayedCards().map(c => c.id), ['card_2', 'card_4']);
  controller.selectChannel('daily');
  assert.equal(controller.state.activeViewTab, 'all');
  controller.selectViewTab('unread');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_4']);
  await controller.markAllRead();
  assert.deepEqual(controller.displayedCards(), []);

  // Known unread items should open directly, even if no task is running.
  controller.selectHomeTab('ai');
  await controller.refresh(false);
  assert.equal(controller.state.activeHomeTab, 'ai');
  assert.equal(controller.state.activeChannel, 'ai');
  assert.equal(controller.state.activeViewTab, 'unread');
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_5']);
  assert.ok(shared.requests.some(r => r.path.includes('channel=agent') && r.path.includes('unread_only=1')));
  controller.selectViewTab('running');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards(), []);

  // 已完成 shows every agent card regardless of read state
  controller.selectViewTab('done');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_5']);

  // Mark all read in AI -> clears the AI unread badge; 已完成 keeps listing the card
  await controller.markAllRead();
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_5']);
  assert.equal(controller.homeTabBadgeCount('ai'), 0);

  // Switch to 待办 home tab -> remembers activeHomeTab = 'todo'
  controller.selectHomeTab('todo');
  assert.equal(controller.state.activeHomeTab, 'todo');

  // Switch back to 资讯 -> restores previously selected info sub-channel ('daily')
  controller.selectHomeTab('info');
  assert.equal(controller.state.activeHomeTab, 'info');
  assert.equal(controller.state.activeChannel, 'daily');
});

test('静心 is local, restores on relaunch and leaves both feed selections intact', (t) => {
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const feed = new FeedController(makeHost(shared));
  t.after(() => feed.dispose());
  feed.selectChannel('daily');
  feed.selectHomeTab('ai');
  feed.selectViewTab('done');
  const before = shared.requests.length;
  feed.selectHomeTab('meditation');
  feed.selectHomeTab('meditation');
  assert.equal(shared.requests.length, before);
  assert.equal(feed.currentChannelUnreadCount(), 0);
  assert.equal(feed.homeTabBadgeCount('meditation'), 0);
  const restored = new FeedController(makeHost(shared));
  t.after(() => restored.dispose());
  restored.restoreCache();
  assert.equal(restored.state.activeHomeTab, 'meditation');
  restored.selectHomeTab('ai');
  assert.equal(restored.state.activeViewTab, 'done');
  restored.selectHomeTab('info');
  assert.equal(restored.state.activeChannel, 'daily');
});

test('legacy prefs migrate starred, agent, and stock channels into 方案A home tabs', async (t) => {
  const sharedStarred = {
    settings: new Map([
      ['feed_ui_prefs_v1', JSON.stringify({ activeChannel: 'starred', unreadOnly: true })],
    ]),
    requests: [],
    remoteCards: [],
  };
  const c1 = new FeedController(makeHost(sharedStarred));
  t.after(() => c1.dispose());
  c1.restoreCache();
  assert.equal(c1.state.activeHomeTab, 'info');
  assert.equal(c1.state.activeChannel, 'info');
  assert.equal(c1.state.activeViewTab, 'starred');

  const sharedAgent = {
    settings: new Map([
      ['feed_ui_prefs_v2', JSON.stringify({ activeChannel: 'agent', activeViewTab: 'all' })],
    ]),
    requests: [],
    remoteCards: [],
  };
  const c2 = new FeedController(makeHost(sharedAgent));
  t.after(() => c2.dispose());
  c2.restoreCache();
  assert.equal(c2.state.activeHomeTab, 'ai');
  assert.equal(c2.state.activeChannel, 'ai');
  // Legacy view tabs normalize onto the AI tab's 运行中/已完成 pair
  assert.equal(c2.state.activeViewTab, 'running');

  const sharedStock = {
    settings: new Map([
      ['feed_ui_prefs_v1', JSON.stringify({ activeChannel: 'stock', activeViewTab: 'all' })],
    ]),
    requests: [],
    remoteCards: [],
  };
  const c3 = new FeedController(makeHost(sharedStock));
  t.after(() => c3.dispose());
  c3.restoreCache();
  assert.equal(c3.state.activeHomeTab, 'info');
  assert.equal(c3.state.activeChannel, 'stock');
  assert.equal(c3.state.activeViewTab, 'all');
});

test('AI inbox, live and results tabs keep distinct filters and persist per home', async (t) => {
  assert.deepEqual(AI_VIEW_TABS.map((tab) => [tab.id, tab.label]), [
    ['unread', '待阅'],
    ['running', '运行中'],
    ['done', '全部结果'],
  ]);
  const shared = {
    settings: new Map(),
    requests: [],
    remoteCards: [
      makeCard('live_1', { channel: 'agent', priority: 'live_view', read_at: null, created_at: Date.now(), updated_at: Date.now() }),
      makeCard('live_2', { channel: 'stock', priority: 'live_view', read_at: null, created_at: Date.now() }),
      makeCard('done_1', { channel: 'agent', priority: 'normal', read_at: null, created_at: 700 }),
      makeCard('done_2', { channel: 'agent', priority: 'urgent', read_at: 500, created_at: 600 }),
      makeCard('stale_live', { channel: 'agent', priority: 'live_view', read_at: null, created_at: 800 }),
      makeCard('sys_1', { channel: 'system', priority: 'normal', read_at: null, created_at: 500 }),
    ],
  };
  const controller = new FeedController(makeHost(shared));
  t.after(() => controller.dispose());

  // Stale info-tab view tabs normalize to 运行中 when entering the AI tab.
  controller.selectViewTab('starred');
  controller.selectHomeTab('ai');
  await controller.refresh(false);
  assert.equal(controller.state.activeViewTab, 'running');
  // 运行中 = live_view cards on the agent channel only
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['live_1']);

  controller.selectViewTab('done');
  await controller.refresh(false);
  // 已完成 = everything else on the agent channel; stale live cards are hidden
  // from both tabs until a reconcile removes them.
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['done_1', 'done_2']);

  // Running and result lists do not ask the host for unread_only/starred filtering: both
  // states are client-side slices over the full agent channel.
  const aiRequests = shared.requests.filter((r) => r.path.startsWith('/api/feed?') && r.path.includes('channel=agent'));
  assert.equal(aiRequests.length > 0, true);
  assert.equal(aiRequests.some((r) => r.path.includes('unread_only=1') || r.path.includes('starred=1')), false);

  controller.selectViewTab('unread');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map(c => c.id), ['live_1', 'done_1']);
  await controller.markRead('done_1');
  assert.deepEqual(controller.displayedCards().map(c => c.id), ['live_1']);
  controller.selectHomeTab('info');
  assert.equal(controller.state.activeViewTab, 'starred');

  // Persisted running/done restore correctly.
  const sharedRestored = {
    settings: new Map(shared.settings),
    requests: [],
    remoteCards: [],
  };
  const saved = JSON.parse(sharedRestored.settings.get('feed_ui_prefs_v3'));
  assert.equal(saved.activeHomeTab, 'info');
  const reopened = new FeedController(makeHost(sharedRestored));
  t.after(() => reopened.dispose());
  reopened.restoreCache();
  assert.equal(reopened.state.activeViewTab, 'starred');
  reopened.selectHomeTab('ai');
  assert.equal(reopened.state.activeViewTab, 'unread');
  reopened.selectViewTab('done');
  reopened.selectHomeTab('todo');
  reopened.selectHomeTab('info');
  assert.equal(reopened.state.activeViewTab, 'starred');
  reopened.selectHomeTab('ai');
  assert.equal(reopened.state.activeViewTab, 'done');
  const sharedAi = {
    settings: new Map([['feed_ui_prefs_v3', JSON.stringify({
      activeHomeTab: 'ai', activeInfoChannel: 'info', activeChannel: 'ai', activeViewTab: 'done',
    })]]),
    requests: [],
    remoteCards: [],
  };
  const restored = new FeedController(makeHost(sharedAi));
  t.after(() => restored.dispose());
  restored.restoreCache();
  assert.equal(restored.state.activeHomeTab, 'ai');
  assert.equal(restored.state.activeViewTab, 'done');
  // And a stale unread pref on the AI tab normalizes to running.
  const sharedStale = {
    settings: new Map([['feed_ui_prefs_v3', JSON.stringify({
      activeHomeTab: 'ai', activeInfoChannel: 'info', activeChannel: 'ai', activeViewTab: 'unread',
    })]]),
    requests: [],
    remoteCards: [],
  };
  const stale = new FeedController(makeHost(sharedStale));
  t.after(() => stale.dispose());
  stale.restoreCache();
  assert.equal(stale.state.activeViewTab, 'running');
});

test('feed previews strip duplicate headings and skill paths without changing source content', async () => {
  const { feedListTitle, feedListSummary } = await import('../harmony/entry/src/main/ets/model/FeedPreview.ets');
  const daily = makeCard('daily', { card_type: 'digest', title: '每日简报',
    markdown_preview: '# 每日简报\n**更新** 查看 [详情](https://example.com)' });
  const ai = makeCard('run', { channel: 'agent', title: '<skill name="demo" location="/private/folder">',
    summary: '**已完成**\n\n## 结果\n`demo`' });
  assert.equal(feedListSummary(daily), '更新 查看 详情');
  assert.equal(feedListTitle(ai), 'demo');
  assert.equal(feedListSummary(ai), '已完成 结果 demo');
  assert.equal(feedListSummary({ ...ai, summary: '结果 |---|---| 通过' }), '结果 通过');
  assert.equal(feedListSummary({ ...ai, title: '版本', summary: '版本号 1.2' }), '版本号 1.2');
  assert.match(ai.title, /private/);
  assert.match(daily.markdown_preview, /^#/);
});

test('info unread is temporary, switching channels clears it and a cold launch includes read cards', async t => {
  const shared = { settings: new Map(), requests: [], remoteCards: [
    makeCard('daily', { channel: 'daily', read_at: 100 }),
    makeCard('stock', { channel: 'stock', read_at: 200 }),
  ] };
  const controller = new FeedController(makeHost(shared));
  t.after(() => controller.dispose());
  controller.selectViewTab('unread');
  controller.selectChannel('stock');
  await controller.refresh(false);
  assert.equal(controller.state.activeViewTab, 'all');
  assert.deepEqual(controller.displayedCards().map(c => c.id), ['stock']);
  controller.selectViewTab('unread');
  const fresh = new FeedController(makeHost(shared));
  t.after(() => fresh.dispose());
  fresh.restoreCache();
  await fresh.refresh(false);
  assert.equal(fresh.state.activeChannel, 'stock');
  assert.equal(fresh.state.activeViewTab, 'all');
  assert.deepEqual(fresh.displayedCards().map(c => c.id), ['stock']);
});

test('both hosts prefer Tailscale, fall back independently, keep offline results and fail back', async t => {
  const host = makeHost({ settings: new Map(), requests: [], remoteCards: [] });
  const routes = [
    ['air', '192.168.1.8:18981'], ['mini', '192.168.1.9:18981'],
    ['air', '100.70.0.8:18983'], ['mini', '100.70.0.9:18983'],
  ].map(([computerId, address]) => ({ computerId, address: 'https://' + address, token: address }));
  host.computers = () => routes;
  host.base = () => routes[0].address;
  host.scheduleEndpoint = record => record;
  host.scheduleComputerName = record => record.computerId;
  const offline = new Set();
  const seen = [];
  host.request = async (path, _, route) => {
    seen.push(route.address);
    if (offline.has(route)) throw Error('offline');
    return { cards: [makeCard(route.computerId)] };
  };
  const c = new FeedController(host);
  t.after(() => c.dispose());
  await c.refresh();
  assert.deepEqual(seen, routes.slice(2).map(r => r.address));
  assert.deepEqual(c.state.onlineAddresses, seen);
  offline.add(routes[2]);
  await c.refresh();
  assert.equal(c.cardOwner('air'), routes[0]);
  assert.equal(c.cardOwner('mini'), routes[3]);
  offline.add(routes[0]);
  await c.refresh();
  assert.deepEqual(c.state.offlineNames, ['air']);
  assert.deepEqual(c.displayedCards().map(c => c.id).sort(), ['air', 'mini']);
  assert.equal(c.cardOwner('air'), routes[0]);
  offline.clear();
  await c.refresh();
  assert.equal(c.cardOwner('air'), routes[2]);
  assert.deepEqual(c.state.offlineNames, []);
});

test('foreground feed retries after network loss and cancels the timer when hidden', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const host = makeHost({ settings: new Map(), requests: [], remoteCards: [] });
  let requests = 0;
  host.visible = () => true;
  host.request = async () => {
    requests++;
    if (requests === 1) throw Error('network lost');
    return { cards: [makeCard('back')] };
  };
  const feed = new FeedController(host);
  t.after(() => feed.dispose());
  await feed.refresh();
  assert.equal(feed.state.offlineNames.length, 1);
  t.mock.timers.tick(2000);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(feed.displayedCards()[0].id, 'back');
  assert.deepEqual(feed.state.offlineNames, []);
  host.request = async () => { requests++; throw Error('offline'); };
  await feed.refresh();
  feed.stopReconnect();
  t.mock.timers.tick(60000);
  assert.equal(requests, 3);
});

for (const [channel, kind] of [['info', 'stock'], ['ai', 'agent']]) {
  test(channel + ' shows resident public fallback before the laptop responds and preserves read state', async t => {
    const host = makeHost({ settings: new Map(), requests: [], remoteCards: [] });
    const routes = [
      ['air', '100.70.0.8:18983'], ['mini', '192.168.1.9:18981'],
      ['mini', '100.70.0.9:18983'], ['mini', '8.8.8.8:18982'],
    ].map(([computerId, address]) => ({ computerId, address: 'https://' + address, token: address }));
    host.computers = () => routes;
    host.residentComputerId = () => 'mini';
    host.base = () => routes[1].address;
    host.scheduleEndpoint = record => record;
    host.scheduleComputerName = record => record.computerId;
    const seen = [];
    const laptop = Promise.withResolvers();
    host.request = async (path, _, route) => {
      if (!path.startsWith('/api/feed?')) return {};
      seen.push(route);
      if (route === routes[0]) return laptop.promise;
      if (route !== routes[3]) throw Error('unreachable');
      return { cards: [makeCard('mini', { channel: kind })] };
    };
    const feed = new FeedController(host);
    t.after(() => feed.dispose());
    feed.state.activeChannel = channel;
    const refresh = feed.refresh();
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(seen, [routes[2], routes[0], routes[3]]);
    assert.equal(feed.state.loading, false);
    assert.equal(feed.state.refreshing, false);
    assert.deepEqual(feed.state.offlineNames, []);
    assert.equal(feed.displayedCards()[0].id, 'mini');
    await feed.markRead('mini', true, false);
    laptop.resolve({ cards: [makeCard('air', { channel: kind })] });
    await refresh;
    assert.deepEqual(feed.displayedCards().map(c => c.id).sort(), ['air', 'mini']);
    assert.ok(feed.state.cards.find(c => c.id === 'mini').read_at);
  });
}

test('cold launch keeps both feed tabs with their paired owners and no stored tokens', async t => {
  const shared = { settings: new Map(), requests: [], remoteCards: [
    makeCard('news'), makeCard('result', { channel: 'agent' }),
  ] };
  const feed = new FeedController(makeHost(shared));
  t.after(() => feed.dispose());
  await feed.refresh();
  feed.selectHomeTab('ai');
  await new Promise(resolve => setImmediate(resolve));
  assert.ok(!shared.settings.get('feed_cards_cache_v3').includes('secret-token'));
  const restored = new FeedController(makeHost(shared));
  t.after(() => restored.dispose());
  restored.restoreCache();
  assert.deepEqual(restored.displayedCards().map(card => card.id), ['result']);
  assert.equal(restored.cardOwner('result').computerId, 'computer-1');
  restored.selectHomeTab('info');
  assert.deepEqual(restored.displayedCards().map(card => card.id), ['news']);
  const unpairedHost = makeHost(shared);
  unpairedHost.computers = () => [];
  const unpaired = new FeedController(unpairedHost);
  t.after(() => unpaired.dispose());
  unpaired.restoreCache();
  assert.deepEqual(unpaired.state.cards, []);
});

async function detailFixture(t) {
  const fs = await import('node:fs/promises');
  const { tmpdir } = await import('node:os');
  const filesDir = await fs.mkdtemp(tmpdir() + '/pigo-details-');
  const cacheDir = filesDir + '/pigo-feed-details-v1';
  const files = new Map();
  globalThis.pigoTestFiles = {
    OpenMode: { CREATE: 1, TRUNC: 2, WRITE_ONLY: 4 },
    listFile: fs.readdir, stat: fs.stat, rename: fs.rename, unlink: fs.unlink,
    access: path => fs.access(path).then(() => true, () => false),
    mkdir: path => fs.mkdir(path, { recursive: true }),
    readText: path => fs.readFile(path, 'utf8'),
    async open(path) {
      const file = await fs.open(path, 'w');
      files.set(file.fd, file);
      return file;
    },
    async write(fd, data) {
      return (await files.get(fd).write(new Uint8Array(data))).bytesWritten;
    },
    close: file => file.close(),
  };
  t.after(async () => {
    delete globalThis.pigoTestFiles;
    await fs.rm(filesDir, { recursive: true, force: true });
  });
  const card = makeCard('card_1', { has_markdown: true });
  const shared = { settings: new Map(), requests: [], remoteCards: [card] };
  const remote = { body: '手机全文 🐋'.repeat(5000), calls: 0, offline: false, downloads: 0 };
  function create(computerId = 'computer-1') {
    const host = makeHost(shared);
    host.computers()[0].computerId = computerId;
    host.getUIContext = () => ({ getHostContext: () => ({ filesDir, cacheDir: filesDir }) });
    host.client = () => ({
      async downloadFeedImage(endpoint, url, path) {
        remote.downloads++;
        await fs.writeFile(path, 'partial');
        if (remote.offline) throw Error('offline');
        await fs.writeFile(path, 'complete');
      },
    });
    const request = host.request;
    host.request = async (path, input) => {
      if (path === '/api/feed/card_1') {
        remote.calls++;
        if (remote.offline) throw Error('offline');
        return { card: { ...card, markdown: remote.body } };
      }
      const reply = await request(path, input);
      if (reply.card) reply.card.markdown = remote.body;
      return reply;
    };
    const controller = new FeedController(host);
    t.after(() => controller.dispose());
    return controller;
  }
  return { card, shared, remote, create, fs, cacheDir };
}

test('read push opens from the phone after list refresh, cold restart and notification launch', async t => {
  const { card, shared, remote, create, fs, cacheDir } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  await feed.openCard(feed.state.cards[0]);
  assert.ok(feed.state.activeCard.read_at);
  assert.equal(feed.state.activeCard.markdown, remote.body);
  assert.equal(remote.calls, 1);
  assert.equal(shared.settings.get('feed_cards_cache_v3').includes('手机全文'), false);
  const names = await fs.readdir(cacheDir);
  assert.equal(names.length, 1);
  assert.ok(!(await fs.readFile(cacheDir + '/' + names[0], 'utf8')).includes('secret-token'));
  feed.closeDetail();
  card.starred = true;
  const sync = feed.refresh(false);
  assert.equal(feed.state.refreshing, false);
  assert.equal(feed.state.showSkeleton, false);
  await sync;
  remote.offline = true;
  await feed.openCard(feed.state.cards[0]);
  assert.equal(feed.state.activeCard.starred, true);
  assert.equal(feed.state.activeCard.markdown, remote.body);
  const restart = create();
  restart.restoreCache();
  const opening = restart.openCardById(card.id);
  assert.equal(restart.state.detailLoading, false);
  await opening;
  assert.equal(restart.state.activeCard.markdown, remote.body);
  assert.equal(restart.state.detailError, '');
  assert.equal(remote.calls, 1);
  assert.equal(shared.requests.filter(r => r.path.endsWith('/read')).length, 1);
  const pull = restart.refresh(true);
  assert.equal(restart.state.refreshing, true);
  await pull;
});

test('cached body respects edits, paired computer and live status', async t => {
  const { card, remote, create } = await detailFixture(t);
  const feed = create();
  card.read_at = 123;
  await feed.refresh();
  await feed.openCardById(card.id);
  feed.closeDetail();
  card.updated_at++;
  remote.body = '更新后的正文';
  await feed.refresh();
  await feed.openCardById(card.id);
  assert.equal(feed.state.activeCard.markdown, remote.body);
  assert.equal(remote.calls, 2);
  const other = create('other');
  remote.body = '另一台电脑';
  await other.refresh();
  await other.openCardById(card.id);
  assert.equal(other.state.activeCard.markdown, remote.body);
  assert.equal(remote.calls, 3);
  card.priority = 'live_view';
  await other.refresh();
  await other.openCardById(card.id);
  await other.openCardById(card.id);
  assert.equal(remote.calls, 5);
});

test('corruption falls back to the server and a late local read cannot reopen a dismissed card', async t => {
  const { card, remote, create, fs, cacheDir } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  await feed.openCardById(card.id);
  const path = cacheDir + '/' + (await fs.readdir(cacheDir))[0];
  await fs.writeFile(path, '{');
  const restart = create();
  restart.restoreCache();
  await restart.openCardById(card.id);
  assert.equal(remote.calls, 2);
  assert.equal(restart.state.activeCard.markdown, remote.body);
  const another = create();
  another.restoreCache();
  const opening = another.openCardById(card.id);
  another.closeDetail();
  await opening;
  assert.equal(another.state.activeCard, undefined);
  assert.equal(remote.calls, 2);
});

test('a late list sync updates the open cached article without a second tap', async t => {
  const { card, remote, create } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  await feed.openCardById(card.id);
  const restart = create();
  restart.restoreCache();
  await restart.openCardById(card.id);
  assert.equal(remote.calls, 1);
  card.updated_at++;
  remote.body = '后台发现的新版本';
  await restart.refresh();
  await restart.details.writes;
  assert.equal(restart.state.activeCard.markdown, remote.body);
  assert.equal(remote.calls, 2);
});

test('only complete, current computer images are reused after restart', async t => {
  const { card, remote, create, fs } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  const url = '/api/feed/card_1/image/0';
  const first = await feed.loadCardImage(card.id, 0, url);
  const restart = create();
  restart.restoreCache();
  remote.offline = true;
  assert.equal(await restart.loadCardImage(card.id, 0, url), first);
  assert.equal(remote.downloads, 1);
  card.updated_at++;
  await restart.refresh();
  await assert.rejects(restart.loadCardImage(card.id, 0, url), /offline/);
  remote.offline = false;
  const updated = await restart.loadCardImage(card.id, 0, url);
  assert.notEqual(updated, first);
  assert.equal(await fs.readFile(updated, 'utf8'), 'complete');
  assert.equal(remote.downloads, 3);
});

test('saved details are bounded and undo preserves a copy until deletion commits', async t => {
  const { card, create, fs, cacheDir } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  await fs.mkdir(cacheDir);
  await Promise.all(Array.from({ length: 100 }, (_, i) => fs.writeFile(cacheDir + '/' + (1000000000000 + i) + '-old.json', '{}')));
  await feed.openCardById(card.id);
  const files = await fs.readdir(cacheDir);
  assert.equal(files.length, 100);
  assert.ok(!files.includes('1000000000000-old.json'));
  feed.deleteCard(feed.state.activeCard, false);
  feed.undoDelete();
  assert.ok(await feed.details.get('computer-1', card.id));
  feed.deleteCard(feed.state.cards[0], false);
  feed.host.request = async () => ({});
  feed.flushPendingUndo();
  await new Promise(resolve => setImmediate(resolve));
  await feed.details.writes;
  assert.equal(await feed.details.get('computer-1', card.id), undefined);
  assert.equal((await fs.readdir(cacheDir)).length, 99);
});

test('removing a computer disables local detail and image reads even with a warm list', async t => {
  const { card, create, remote } = await detailFixture(t);
  const feed = create();
  await feed.refresh();
  await feed.openCardById(card.id);
  feed.closeDetail();
  feed.host.computers = () => [];
  await feed.openCardById(card.id);
  assert.equal(feed.state.activeCard, undefined);
  assert.equal(remote.calls, 1);
  await assert.rejects(feed.loadCardImage(card.id, 0, '/image'), /computer_unavailable/);
});

test('all downloaded news survives AI traffic, an empty collection and a slow two-computer restart', async t => {
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const computers = ['laptop', 'resident'].map(computerId => ({
    computerId, address: 'https://' + computerId, token: 'pairing-secret',
  }));
  const responses = new Map(computers.map((computer, i) => [computer.computerId,
    Array.from({ length: i ? 46 : 2 }, (_, j) => makeCard(computer.computerId + j,
      { channel: j % 2 ? 'daily' : 'stock', read_at: j % 3 ? 100 : null }))]));
  let gate;
  function create() {
    const host = makeHost(shared);
    host.computers = () => computers;
    host.scheduleEndpoint = c => c;
    host.request = async (path, _, route) => {
      shared.requests.push(path);
      if (path.includes('channel=agent')) {
        return { cards: Array.from({ length: 28 }, (_, i) => makeCard('ai-' + i, { channel: 'agent' })) };
      }
      if (path.includes('starred=1')) return { cards: [] };
      if (gate && route.computerId === 'resident') return gate.promise;
      return { cards: responses.get(route.computerId) };
    };
    const feed = new FeedController(host);
    t.after(() => feed.dispose());
    return feed;
  }
  const feed = create();
  await feed.refresh();
  assert.equal(feed.displayedCards().length, 48);
  feed.selectHomeTab('ai');
  feed.selectViewTab('done');
  await feed.refresh();
  feed.selectChannel('starred');
  await feed.refresh();
  assert.equal(feed.displayedCards().length, 0);
  assert.ok(!shared.settings.get('feed_cards_cache_v3').includes('pairing-secret'));
  const restart = create();
  restart.restoreCache();
  assert.equal(restart.state.activeViewTab, 'all');
  assert.equal(restart.displayedCards().length, 48);
  assert.ok(restart.state.lastSyncedAt);
  const before = shared.requests.length;
  gate = Promise.withResolvers();
  const sync = restart.refresh();
  restart.syncVisibleFeed();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(restart.state.loading, false);
  assert.equal(restart.state.refreshing, false);
  assert.equal(restart.displayedCards().length, 48);
  assert.equal(shared.requests.length - before, 2);
  gate.reject(Error('offline'));
  await sync;
  assert.equal(restart.displayedCards().length, 48);
  restart.selectChannel('daily');
  assert.equal(restart.displayedCards().length, 24);
  restart.selectChannel('stock');
  assert.equal(restart.displayedCards().length, 24);
  restart.selectHomeTab('ai');
  assert.equal(restart.displayedCards().length, 28);
});

test('news pagination persists immediately and a first-page refresh cannot erase the tail', async t => {
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const cards = Array.from({ length: 130 }, (_, i) =>
    makeCard('news-' + i, { created_at: 200 - i, read_at: 100 }));
  const host = makeHost(shared);
  host.request = async path => {
    const params = new URL('http://localhost' + path).searchParams;
    const start = Number(params.get('cursor') || 0);
    const end = start + Number(params.get('limit'));
    return { cards: cards.slice(start, end), next_cursor: end < cards.length ? String(end) : null };
  };
  const feed = new FeedController(host);
  t.after(() => feed.dispose());
  await feed.refresh();
  await feed.loadMore();
  assert.equal(feed.displayedCards().length, 100);
  const restart = new FeedController(host);
  t.after(() => restart.dispose());
  restart.restoreCache();
  assert.equal(restart.displayedCards().length, 100);
  cards.unshift(makeCard('new', { created_at: 201 }));
  await restart.refresh();
  assert.equal(restart.displayedCards().length, 101);
  assert.equal(restart.displayedCards()[0].id, 'new');
  await restart.loadMore();
  assert.deepEqual(restart.displayedCards().map(c => c.id), cards.map(c => c.id));
  assert.equal(restart.state.nextCursor, '');
  cards.splice(1, 1);
  await restart.refresh(true);
  assert.equal(restart.displayedCards().length, 130);
  assert.equal(restart.displayedCards().some(c => c.id === 'news-0'), false);
});

test('a mixed legacy feed continues on its own cursor and never inserts AI into news', async t => {
  const { BridgeFailure } = await import('../harmony/entry/src/main/ets/model/PiGoTypes.ets');
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const host = makeHost(shared);
  host.visible = () => true;
  host.request = async path => {
    shared.requests.push(path);
    const params = new URL('http://localhost' + path).searchParams;
    if (params.has('channel')) throw new BridgeFailure(400, 'invalid_channel');
    const ai = makeCard('ai', { channel: 'agent' });
    if (!params.has('cursor')) return { cards: [makeCard('first', { created_at: 300 }), ai], next_cursor: 'mixed2' };
    if (params.get('cursor') === 'mixed2') return { cards: [ai], next_cursor: 'mixed3' };
    return { cards: [ai, makeCard('old', { created_at: 100 })] };
  };
  const feed = new FeedController(host);
  t.after(() => feed.dispose());
  await feed.refresh();
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(feed.displayedCards().map(c => c.id), ['first', 'old']);
  assert.equal(shared.requests.length, 4);
  await feed.refresh();
  assert.equal(shared.requests.length, 5, 'no repeat probe or prefetch once history is on the phone');
  assert.deepEqual(feed.displayedCards().map(c => c.id), ['first', 'old']);
});

test('news history resumes from the last saved page and later cold launches only fetch the head', async t => {
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const host = makeHost(shared);
  const calls = [];
  let interrupted = true;
  host.visible = () => true;
  host.request = async path => {
    const page = Number(new URL('http://localhost' + path).searchParams.get('cursor') || 1);
    calls.push(page);
    if (page === 3 && interrupted) throw Error('offline');
    return { cards: [makeCard('page-' + page, { created_at: 10 - page })],
      next_cursor: page < 5 ? String(page + 1) : null };
  };
  async function launch(expectedCount) {
    const feed = new FeedController(host);
    t.after(() => feed.dispose());
    feed.restoreCache();
    assert.equal(feed.displayedCards().length, expectedCount);
    await feed.refresh();
    await new Promise(resolve => setImmediate(resolve));
    return feed;
  }
  await launch(0);
  assert.deepEqual(calls.splice(0), [1, 2, 3]);
  interrupted = false;
  const resumed = await launch(2);
  assert.deepEqual(calls.splice(0), [1, 3, 4, 5]);
  assert.equal(resumed.displayedCards().length, 5);
  const restored = await launch(5);
  assert.deepEqual(calls, [1]);
  assert.equal(restored.displayedCards().length, 5);
  assert.equal(restored.state.nextCursor, '');
});

test('first tap displays inline body immediately and saves it for offline restart', async t => {
  const { card, create, shared, remote } = await detailFixture(t);
  card.markdown = remote.body = '首屏完整正文';
  const feed = create();
  await feed.refresh();
  assert.ok(shared.requests.some(r => r.path.includes('include_markdown=auto')));
  assert.equal(shared.requests.some(r => r.path.endsWith('/read')), false);
  remote.offline = true;
  // The list row was created from the compact snapshot before sync.
  const opened = feed.openCard({ ...card, markdown: undefined });
  assert.equal(feed.state.activeCard.markdown, remote.body);
  assert.equal(feed.state.detailLoading, false);
  await opened;
  assert.equal(shared.requests.filter(r => r.path.endsWith('/read')).length, 1);
  assert.equal(shared.settings.get('feed_cards_cache_v3').includes(remote.body), false);
  const restart = create();
  restart.restoreCache();
  await restart.openCardById(card.id);
  assert.equal(restart.state.activeCard.markdown, remote.body);
  assert.equal(remote.calls, 0);
});

test('slow preferred routes cannot block or overwrite the first usable feed', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const host = makeHost({ settings: new Map(), requests: [], remoteCards: [] });
  const routes = ['100.70.0.9:18983', '8.8.8.8:18982', '192.168.1.9:18981']
    .map(address => ({ computerId: 'mini', address: 'https://' + address, token: address }));
  const { BridgeFailure } = await import('../harmony/entry/src/main/ets/model/PiGoTypes.ets');
  const preferred = Promise.withResolvers();
  const remote = Promise.withResolvers();
  const seen = [];
  let revoked = false;
  host.visible = () => true;
  host.computers = () => routes;
  host.residentComputerId = () => 'mini';
  host.base = () => routes[0].address;
  host.onUnauthorized = () => { revoked = true; };
  host.scheduleEndpoint = record => record;
  host.request = async (_, __, record) => {
    seen.push(record);
    if (record === routes[0]) return preferred.promise;
    if (record === routes[1]) return remote.promise;
    return { cards: [makeCard('fresh')] };
  };
  const feed = new FeedController(host);
  t.after(() => feed.dispose());
  const refresh = feed.refresh();
  assert.deepEqual(seen, [routes[0]]);
  t.mock.timers.tick(100);
  t.mock.timers.tick(100);
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(seen, routes);
  assert.equal(feed.cardOwner('fresh'), routes[2]);
  await refresh;
  preferred.reject(new BridgeFailure(401, 'late'));
  remote.resolve({ cards: [makeCard('stale')] });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(revoked, false);
  assert.deepEqual(feed.state.cards.map(c => c.id), ['fresh']);
  t.mock.timers.tick(3000);
  assert.equal(seen.length, 3);
});
