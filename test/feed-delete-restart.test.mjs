import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { FeedController } = await import('../harmony/entry/src/main/ets/model/FeedController.ets');

function makeCard(id = 'card_0123456789abcdef01234567') {
  return {
    id,
    channel: 'stock',
    priority: 'normal',
    card_type: 'signal',
    title: '待删除卡片',
    summary: '重启后不应恢复',
    markdown_preview: '重启后不应恢复',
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
      getSync: (key, fallback) => shared.settings.has(key) ? shared.settings.get(key) : fallback,
    }),
    saveSetting: async (key, value) => { shared.settings.set(key, value); },
    request: async (path) => {
      if (path.startsWith('/api/feed?')) {
        return {
          cards: shared.remoteCards,
          unread_counts: { all: shared.remoteCards.length, stock: shared.remoteCards.length, daily: 0, agent: 0, system: 0, starred: 0 },
          active_live_card: null,
          next_cursor: '',
        };
      }
      const match = /^\/api\/feed\/([^/]+)\/delete$/.exec(path);
      if (match) {
        const id = decodeURIComponent(match[1]);
        shared.deleteRequests.push(id);
        if (shared.deleteGate) await shared.deleteGate;
        shared.remoteCards = shared.remoteCards.filter((card) => card.id !== id);
        return { deleted: true, id };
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

async function waitFor(predicate, timeoutMs = 1000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (predicate()) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail('timed out waiting for deletion');
}

test('feed deletion survives an app restart during the undo window', async (t) => {
  const card = makeCard();
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  const host = makeHost(shared);
  const first = new FeedController(host);
  const restarted = new FeedController(host);
  t.after(() => {
    first.dispose();
    restarted.dispose();
  });

  first.restoreCache();
  await first.refresh(false);
  assert.deepEqual(first.state.cards.map((item) => item.id), [card.id]);

  first.deleteCard(card, false);
  assert.equal(first.state.cards.length, 0);
  assert.equal(shared.deleteRequests.length, 0, 'undo window initially defers the remote delete');
  const persisted = shared.settings.get('feed_pending_deletes_v1');
  assert.equal(JSON.parse(persisted)[0].card.id, card.id);
  assert.equal(persisted.includes('secret-token'), false, 'pairing credentials stay out of feed preferences');

  let releaseDelete;
  shared.deleteGate = new Promise((resolve) => { releaseDelete = resolve; });

  // Model a process crash: create a fresh controller without disposing the old one.
  restarted.restoreCache();
  assert.equal(restarted.state.cards.length, 0, 'the persisted tombstone filters the stale card cache');
  await restarted.refresh(false);
  assert.equal(restarted.state.cards.length, 0, 'an in-flight refresh cannot resurrect the deleted card');
  assert.deepEqual(shared.deleteRequests, [card.id], 'restart resumes the remote deletion');

  releaseDelete();
  await waitFor(() => shared.remoteCards.length === 0);
  await restarted.refresh(false);
  assert.equal(restarted.state.cards.length, 0);
});

test('undo restores the card and clears its persisted deletion', async (t) => {
  const card = makeCard('card_1123456789abcdef01234567');
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  const controller = new FeedController(makeHost(shared));
  t.after(() => controller.dispose());

  controller.restoreCache();
  await controller.refresh(false);
  controller.deleteCard(card, false);
  assert.equal(JSON.parse(shared.settings.get('feed_pending_deletes_v1')).length, 1);

  controller.undoDelete();
  assert.deepEqual(controller.state.cards.map((item) => item.id), [card.id]);
  assert.deepEqual(JSON.parse(shared.settings.get('feed_pending_deletes_v1')), []);
  assert.equal(shared.remoteCards.length, 1);
  assert.equal(shared.deleteRequests.length, 0);
});

test('hot restart retries a background-aborted deletion instead of resurrecting the card', async (t) => {
  const card = makeCard('card_2123456789abcdef01234567');
  let failDeletes = true;
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  const baseHost = makeHost(shared);
  const host = {
    ...baseHost,
    request: async (path, input, endpoint) => {
      if (path.endsWith('/delete') && failDeletes) {
        shared.deleteRequests.push(`fail:${card.id}`);
        throw new Error('background_socket_aborted');
      }
      return baseHost.request(path, input, endpoint);
    },
  };
  const controller = new FeedController(host);
  t.after(() => controller.dispose());

  controller.restoreCache();
  await controller.refresh(false);
  controller.deleteCard(card, false);
  assert.equal(controller.state.cards.length, 0);

  // App goes to background (onPageHide): flushes pending deletes, but OS aborts the socket.
  controller.flushPendingDeletes();
  await waitFor(() => shared.deleteRequests.length === 1);
  assert.equal(controller.state.cards.length, 0, 'failed background delete must not resurrect the card');
  assert.equal(JSON.parse(shared.settings.get('feed_pending_deletes_v1')).length, 1, 'tombstone stays persisted');

  // Hot restart (onPageShow -> refresh(true)): network is back; pending delete retries and succeeds.
  failDeletes = false;
  await controller.refresh(true);
  await waitFor(() => shared.remoteCards.length === 0);
  assert.equal(controller.state.cards.length, 0);
  assert.deepEqual(JSON.parse(shared.settings.get('feed_pending_deletes_v1')), []);
});

test('backgrounding during the dissolve animation commits the deletion and survives hot restart', async (t) => {
  const card = makeCard('card_3123456789abcdef01234567');
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  const controller = new FeedController(makeHost(shared));
  t.after(() => controller.dispose());

  controller.restoreCache();
  await controller.refresh(false);
  controller.deleteCard(card, true);
  assert.equal(controller.isDeleting(card.id), true);

  // User backgrounds immediately before the 440ms dissolve animation finishes.
  controller.flushPendingDeletes();
  assert.equal(controller.isDeleting(card.id), false);
  assert.equal(controller.state.cards.length, 0);
  await waitFor(() => shared.remoteCards.length === 0);
  await controller.refresh(true);
  assert.equal(controller.state.cards.length, 0);
});

test('deleting a cached card without known origin still commits after restart', async (t) => {
  const card = makeCard('card_4123456789abcdef01234567');
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  shared.settings.set('feed_cards_cache_v3', JSON.stringify({
    cards: [card],
    unreadCounts: { all: 1, stock: 0, daily: 0, agent: 1, system: 0, starred: 0 },
  }));

  const host = makeHost(shared);
  const first = new FeedController(host);
  const restarted = new FeedController(host);
  t.after(() => {
    first.dispose();
    restarted.dispose();
  });

  // Load from cache only (cardOrigins is empty), then delete immediately.
  first.restoreCache();
  assert.deepEqual(first.state.cards.map((item) => item.id), [card.id]);
  first.deleteCard(card, false);
  assert.equal(first.state.cards.length, 0);

  // Restart without flushing first: restored tombstone has no saved origin, yet must still delete remotely.
  restarted.restoreCache();
  await waitFor(() => shared.remoteCards.length === 0);
  await restarted.refresh(false);
  assert.equal(restarted.state.cards.length, 0);
  assert.deepEqual(JSON.parse(shared.settings.get('feed_pending_deletes_v1')), []);
});

test('404 not_found from an outdated daemon does not clear the pending delete tombstone', async (t) => {
  const { BridgeFailure } = await import('../harmony/entry/src/main/ets/model/PiGoTypes.ets');
  const card = makeCard('card_5123456789abcdef01234567');
  let outdatedDaemon = true;
  const shared = {
    settings: new Map(),
    remoteCards: [card],
    deleteRequests: [],
    deleteGate: undefined,
  };
  const baseHost = makeHost(shared);
  const host = {
    ...baseHost,
    request: async (path, input, endpoint) => {
      if (path.endsWith('/delete') && outdatedDaemon) {
        shared.deleteRequests.push(`not_found:${card.id}`);
        throw new BridgeFailure(404, 'not_found');
      }
      return baseHost.request(path, input, endpoint);
    },
  };
  const controller = new FeedController(host);
  t.after(() => controller.dispose());

  controller.restoreCache();
  await controller.refresh(false);
  controller.deleteCard(card, false);
  controller.flushPendingDeletes();
  await waitFor(() => shared.deleteRequests.length === 1);

  // Tombstone must remain so the card does not resurrect while daemon is outdated.
  assert.equal(JSON.parse(shared.settings.get('feed_pending_deletes_v1')).length, 1);
  await controller.refresh(true);
  assert.equal(controller.state.cards.length, 0);

  // Once daemon is upgraded, next refresh retries and deletes it for real.
  outdatedDaemon = false;
  await controller.refresh(true);
  await waitFor(() => shared.remoteCards.length === 0);
  assert.deepEqual(JSON.parse(shared.settings.get('feed_pending_deletes_v1')), []);
});
