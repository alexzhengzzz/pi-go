import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { AI_VIEW_TABS, FEED_CHANNEL_TABS, FEED_HOME_TABS, FEED_VIEW_TABS, FeedController } = await import(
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

test('home tabs expose info/ai/todo and info channels expose all/stock/daily with unread default', () => {
  assert.deepEqual(FEED_HOME_TABS.map((t) => [t.id, t.label]), [
    ['info', '资讯'],
    ['ai', 'AI'],
    ['todo', '待办'],
  ]);
  assert.deepEqual(FEED_CHANNEL_TABS.map((t) => [t.id, t.label]), [
    ['info', '全部'],
    ['stock', '盯盘'],
    ['daily', '日报'],
  ]);
  assert.deepEqual(FEED_VIEW_TABS.map((t) => [t.id, t.label]), [
    ['unread', '未读'],
    ['all', '全部'],
    ['starred', '收藏'],
  ]);
  const shared = { settings: new Map(), requests: [], remoteCards: [] };
  const controller = new FeedController(makeHost(shared));
  assert.equal(controller.state.activeHomeTab, 'info');
  assert.equal(controller.state.activeChannel, 'info');
  assert.equal(controller.state.activeViewTab, 'unread');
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

  // Default home tab is 资讯 (info = stock + daily) with 未读 filter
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

  // Switch filter to 收藏 on 日报
  controller.selectViewTab('starred');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_4']);

  // Switch back to 未读 on 日报 and mark all read
  controller.selectViewTab('unread');
  await controller.refresh(false);
  assert.deepEqual(controller.displayedCards().map((c) => c.id), ['card_4']);
  await controller.markAllRead();
  assert.deepEqual(controller.displayedCards(), []);

  // Switch bottom home tab to AI -> view tab normalizes to 运行中; card_5 is a
  // normal (finished) card, so 运行中 is empty until a live_view card exists.
  controller.selectHomeTab('ai');
  await controller.refresh(false);
  assert.equal(controller.state.activeHomeTab, 'ai');
  assert.equal(controller.state.activeChannel, 'ai');
  assert.equal(controller.state.activeViewTab, 'running');
  assert.deepEqual(controller.displayedCards().map((c) => c.id), []);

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
  assert.equal(c3.state.activeViewTab, 'unread');
});

test('AI home tab replaces 未读|全部|收藏 with 运行中|已完成 and filters by live_view', async (t) => {
  assert.deepEqual(AI_VIEW_TABS.map((tab) => [tab.id, tab.label]), [
    ['running', '运行中'],
    ['done', '已完成'],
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

  // The AI tab never asks the host for unread_only/starred filtering: both
  // states are client-side slices over the full agent channel.
  const aiRequests = shared.requests.filter((r) => r.path.startsWith('/api/feed?') && r.path.includes('channel=agent'));
  assert.equal(aiRequests.length > 0, true);
  assert.equal(aiRequests.some((r) => r.path.includes('unread_only=1') || r.path.includes('starred=1')), false);

  // Leaving the AI tab maps running/done back onto the info-tab tabs.
  controller.selectHomeTab('info');
  assert.equal(controller.state.activeViewTab, 'unread');

  // Persisted running/done restore correctly.
  const sharedRestored = {
    settings: new Map(shared.settings),
    requests: [],
    remoteCards: [],
  };
  const saved = JSON.parse(sharedRestored.settings.get('feed_ui_prefs_v3'));
  assert.equal(saved.activeHomeTab, 'info');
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
