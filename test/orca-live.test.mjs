// OrcaLiveMonitor: reconciles the phone's 运行中 feed with Orca's agent state.
// Uses fake-orca.mjs plus a real FeedService on a temp file.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { chmod, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { FeedService } from '../host/daemon/feed.mjs';
import { OrcaLiveMonitor } from '../host/daemon/orca-live.mjs';

const fakeOrca = new URL('./fake-orca.mjs', import.meta.url).pathname;
const folderWorktreeId = 'folder:11111111-2222-3333-4444-555555555555';
const folderWorkspacePath = '/Users/fake/orca-workspace';

async function makeState(root, agents) {
  const orcaHome = join(root, 'orca-home');
  await mkdir(orcaHome, { recursive: true });
  await writeFile(join(orcaHome, 'state.json'), JSON.stringify({
    worktrees: [{ id: folderWorktreeId, path: folderWorkspacePath, displayName: 'folder-ws' }],
    agents, entries: {}, turns: {},
  }));
  return orcaHome;
}

function makeFeed(root, name) {
  // Match the monitor's wall clock so a newly pushed worker card is inside its 30-minute TTL.
  return new FeedService(join(root, `${name}.json`));
}

async function withEnvironment(agents, run) {
  const root = await mkdtemp('/private/tmp/pigo-orca-live-');
  const orcaHome = await makeState(root, agents);
  process.env.PIGO_ORCA_BIN = fakeOrca;
  process.env.PIGO_ORCA_FAKE_HOME = orcaHome;
  await chmod(fakeOrca, 0o755);
  const feed = makeFeed(root, 'feed');
  try {
    await run(feed, orcaHome, root);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
}

const chatId = '4b0e2f9a-3c1d-4e5f-8a9b-0c1d2e3f4a5b';

const liveCards = (feed) => {
  const [status, data] = feed.list({ channel: 'agent' });
  assert.equal(status, 200);
  return (data.cards ?? []).filter((card) => card.priority === 'live_view');
};

test('OrcaLiveMonitor pushes live_view cards for working agents and retracts them when they finish', { timeout: 30000 }, async () => {
  await withEnvironment([
    {
      orcaSessionId: chatId, kind: 'chat', agent: 'pi', state: 'working', hostId: 'local',
      worktreeId: folderWorktreeId, workspace: 'folder-ws', title: '运行中的任务',
      updatedAt: Date.now(),
    },
  ], async (feed, orcaHome) => {
    const monitor = new OrcaLiveMonitor({ feed, intervalMs: 3600_000 });
    await monitor.tick();
    const cards = liveCards(feed);
    assert.equal(cards.length, 1);
    assert.equal(cards[0].dedup_key, `run-live:orca:${chatId}`);
    assert.equal(cards[0].title, '运行中的任务');
    assert.match(cards[0].summary, /正在运行 · pi/);
    assert.deepEqual(cards[0].tags, ['run', 'orca', 'pi']);
    assert.equal(cards[0].card_type, 'status');
    // Tapping the card opens the session: session_ref must carry the real
    // workspace directory, not the Orca workspace display name.
    assert.equal(cards[0].session_ref?.provider, 'orca');
    assert.equal(cards[0].session_ref?.session_id, chatId);
    assert.equal(cards[0].session_ref?.workspace, folderWorkspacePath);

    // A second tick with the same state does not duplicate the card.
    await monitor.tick();
    assert.equal(liveCards(feed).length, 1);

    // The turn finishes -> state flips to done -> the card is retracted.
    const state = JSON.parse(await readFile(join(orcaHome, 'state.json'), 'utf8'));
    state.agents[0].state = 'done';
    await writeFile(join(orcaHome, 'state.json'), JSON.stringify(state));
    await monitor.tick();
    assert.equal(liveCards(feed).length, 0);
    monitor.stop();
  });
});

test('OrcaLiveMonitor clears stranded orca live cards but keeps worker-owned ones', { timeout: 30000 }, async () => {
  await withEnvironment([
    {
      orcaSessionId: chatId, kind: 'chat', agent: 'pi', state: 'done', hostId: 'local',
      worktreeId: folderWorktreeId, workspace: 'folder-ws', title: '已结束',
      updatedAt: Date.now(),
    },
  ], async (feed) => {
    // A stranded orca live card (e.g. a worker died mid-turn before this
    // deploy) and a live card owned by a pi worker: only the orca one is managed.
    feed.push({ channel: 'agent', priority: 'live_view', card_type: 'status', title: '残留卡',
      summary: '正在运行…', dedup_key: 'run-live:orca:ghost-session', cooldown_sec: 0 });
    feed.push({ channel: 'agent', priority: 'live_view', card_type: 'status', title: 'pi 运行卡',
      summary: '正在运行…', dedup_key: 'run-live:pi:worker-session', cooldown_sec: 0 });
    assert.equal(liveCards(feed).length, 2);

    const monitor = new OrcaLiveMonitor({ feed, intervalMs: 3600_000 });
    await monitor.tick();
    const cards = liveCards(feed);
    assert.equal(cards.length, 1);
    assert.equal(cards[0].dedup_key, 'run-live:pi:worker-session');
    monitor.stop();
  });
});

test('OrcaLiveMonitor tolerates transient CLI failures and clears cards only after a sustained outage', { timeout: 30000 }, async () => {
  await withEnvironment([
    {
      orcaSessionId: chatId, kind: 'chat', agent: 'pi', state: 'working', hostId: 'local',
      worktreeId: folderWorktreeId, workspace: 'folder-ws', title: '运行中的任务',
      updatedAt: Date.now(),
    },
  ], async (feed, orcaHome, root) => {
    const monitor = new OrcaLiveMonitor({ feed, intervalMs: 3600_000 });
    await monitor.tick();
    assert.equal(liveCards(feed).length, 1);

    // Orca briefly unreachable: cards stay put.
    process.env.PIGO_ORCA_BIN = join(root, 'missing-orca');
    await monitor.tick();
    await monitor.tick();
    assert.equal(liveCards(feed).length, 1);

    // Sustained outage (>= FAILURE_CLEAR_THRESHOLD): assume Orca is gone.
    await monitor.tick();
    await monitor.tick();
    await monitor.tick();
    await monitor.tick();
    assert.equal(liveCards(feed).length, 0);

    // Orca returns with the agent still working: the card comes back.
    process.env.PIGO_ORCA_BIN = fakeOrca;
    process.env.PIGO_ORCA_FAKE_HOME = orcaHome;
    await monitor.tick();
    assert.equal(liveCards(feed).length, 1);
    monitor.stop();
  });
});
