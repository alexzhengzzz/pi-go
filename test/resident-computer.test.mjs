import assert from 'node:assert/strict';
import { mkdtempSync, realpathSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import './harmony-modules.mjs';
const { ComputerWorkspace, workbenchComputers } = await import('../harmony/entry/src/main/ets/model/ComputerWorkspace.ets');
const { BridgeFailure } = await import('../harmony/entry/src/main/ets/model/PiGoTypes.ets');
const { ScheduleController } = await import('../harmony/entry/src/main/ets/model/ScheduleController.ets');
import { ScheduleService } from '../host/daemon/schedules.mjs';

const laptop = { address: 'https://laptop', token: 'local', computerId: 'laptop' };
const mini = { address: 'https://mini', token: 'resident', computerId: 'mini' };
const alternate = { ...mini, address: 'https://mini-public' };
const primary = { id: 'laptop', name: 'Laptop', connections: [laptop] };
const resident = { id: 'mini', name: 'Mini', connections: [mini, alternate] };

test('computer groups stay distinct and a slow resident does not block primary refresh', async () => {
  assert.deepEqual(workbenchComputers([resident, primary], 'laptop', 'mini'), [primary, resident]);
  assert.deepEqual(workbenchComputers([resident, primary], 'mini', 'mini'), [resident]);
  const workspace = new ComputerWorkspace();
  const snapshots = new Map();
  const publish = (snapshot) => snapshots.set(snapshot.computerId, snapshot);
  const fresh = async (connection, path) => path.startsWith('/sessions') ?
    { workspaces: [{ cwd: '/same-path', name: connection.computerId }] } :
    { jobs: [{ id: 'same-id', name: connection.computerId }], source: connection.computerId };
  await workspace.refresh(resident, undefined, fresh, () => true, [], publish);
  const initial = snapshots.get('mini');

  const { promise: network, reject } = Promise.withResolvers();
  let calls = 0;
  const offline = workspace.refresh(resident, initial, async () => {
    calls++;
    return network;
  }, () => true, [], publish);
  await workspace.refresh(primary, undefined, fresh, () => true, [], publish);
  assert.equal(snapshots.get('laptop').jobs[0].name, 'laptop');
  assert.equal(calls, 2);
  reject(new Error('timeout'));
  await offline;
  assert.equal(snapshots.get('mini').online, false);
  assert.equal(snapshots.get('mini').catalogAt, initial.catalogAt);
  assert.deepEqual(snapshots.get('mini').jobs, initial.jobs);
  assert.equal(snapshots.get('laptop').online, true);

  await workspace.refresh(resident, snapshots.get('mini'), async (connection, path) => {
    if (connection === mini) throw new Error('still down');
    return fresh(connection, path);
  }, () => true, [], publish);
  assert.equal(snapshots.get('mini').address, alternate.address);
  assert.equal(snapshots.get('mini').online, true);
});

test('lost manual-run response survives app restart and reconciles without another execution', async (t) => {
  const cwd = realpathSync(mkdtempSync(join(tmpdir(), 'pigo-resident-')));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const executions = [];
  function service(name) {
    return new ScheduleService(join(cwd, name), {
      registry: { list: () => [{ path: cwd }] },
      runtimes: {
        start: () => ({
          awaitReady: async () => ({ sessionId: name }),
          runScheduledPrompt: async () => { executions.push(name); return { output: 'done' }; }
        }),
        stop: async () => {}
      }
    });
  }
  const mainService = service('laptop');
  const miniService = service('mini');
  const create = { operation: 'create', cwd, name: 'Digest', prompt: 'Run digest', kind: 'interval', interval: 60, catchUp: 0 };
  const [, main] = mainService.update(create);
  const [, remote] = miniService.update(create);
  const storage = new Map();
  let submitted;
  let loseResponse = true;
  const { promise: lostReply, reject } = Promise.withResolvers();
  const toasts = [];
  const host = {
    computers: () => [laptop, mini],
    recoverySource: (id) => id === 'mini' ? miniService.state.source : mainService.state.source,
    computerTarget: (id) => [laptop, mini].find((row) => row.computerId === id),
    scheduleEndpoint: (computer) => computer,
    saveSetting: async (key, value) => { storage.set(key, value); },
    visible: () => false,
    getUIContext: () => ({ getPromptAction: () => ({ showToast: ({ message }) => toasts.push(message) }) }),
    request: async (path, payload, computer) => {
      assert.equal(path, '/schedules/update');
      const scheduler = computer === mini ? miniService : mainService;
      const input = { ...payload, version: payload.scheduleVersion };
      assert.ok(JSON.parse(storage.get('schedule_pending_manual')).some((row) => row.requestId === input.requestId));
      const [status, reply] = scheduler.update(input);
      assert.equal(status, 200);
      if (computer === mini && loseResponse) {
        submitted = input;
        return lostReply;
      }
      return reply;
    }
  };
  const controller = new ScheduleController(host);
  const residentRequest = controller.updateSchedule('run', remote.job, 'mini');
  await new Promise(setImmediate);
  assert.ok(submitted);
  await controller.updateSchedule('run', main.job, 'laptop');
  assert.deepEqual(executions, ['mini', 'laptop']);
  reject(new BridgeFailure(409, 'desktop_handoff_unconfirmed'));
  await residentRequest;
  assert.equal(controller.manualRunPending('mini', remote.job.id), true);
  assert.match(toasts.at(-1), /待确认/);

  const restored = new ScheduleController(host);
  restored.restoreSettings({ getSync: (key, fallback) => storage.get(key) ?? fallback });
  await restored.updateSchedule('run', remote.job, 'mini');
  assert.deepEqual(executions, ['mini', 'laptop']);

  const runId = restored.pendingManualIds('mini')[0];
  assert.equal(miniService.update({ cwd, operation: 'delete-run', id: runId })[0], 200);
  const reopened = service('mini');
  const receipt = reopened.snapshot([cwd], true, [], restored.pendingManualIds('mini'));
  assert.deepEqual(receipt.runs, []);
  assert.deepEqual(receipt.manualRunReceipts, [runId]);
  assert.deepEqual(reopened.update(submitted), [200, { accepted: true }]);
  assert.equal(reopened.update({ ...submitted, source: 'other-host' })[0], 409);
  assert.equal(restored.canRetryManualRun('mini', remote.job.id), true);
  loseResponse = false;
  await restored.updateSchedule('run', remote.job, 'mini', true);
  assert.equal(restored.manualRunPending('mini', remote.job.id), false);

  const receiptOnly = new ScheduleController(host);
  receiptOnly.state.pendingManualRuns = [{ computerId: 'mini', jobId: remote.job.id, requestId: submitted.requestId }];
  receiptOnly.confirmComputerRuns('laptop', receipt);
  assert.equal(receiptOnly.manualRunPending('mini', remote.job.id), true);
  receiptOnly.confirmComputerRuns('mini', receipt);
  assert.equal(receiptOnly.manualRunPending('mini', remote.job.id), false);
  assert.deepEqual(executions, ['mini', 'laptop']);
});


test('retrying an unchanged schedule creation after dropping its response keeps one plan', async (t) => {
  const cwd = realpathSync(mkdtempSync(join(tmpdir(), 'pigo-resident-create-')));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const scheduler = new ScheduleService(join(cwd, 'schedules.json'), {
    registry: { list: () => [{ path: cwd }] },
    runtimes: {},
  });
  const requests = [];
  const controller = new ScheduleController({
    projects: () => [cwd],
    workspaceCwd: () => cwd,
    computerTarget: () => mini,
    scheduleEndpoint: (computer) => computer,
    visible: () => false,
    saveSetting: async () => {},
    request: async (_path, payload, computer) => {
      assert.equal(computer, mini);
      requests.push(payload.requestId);
      const [status, reply] = scheduler.update(payload);
      assert.equal(status, 200);
      if (requests.length === 1) throw new Error('lost response');
      return reply;
    },
  });
  controller.editSchedule(undefined, 'mini');
  Object.assign(controller.state, { scheduleName: 'Digest', schedulePrompt: 'Summarize work', scheduleKind: 'interval', scheduleWhen: '60' });
  await controller.updateSchedule('create');
  assert.equal(controller.state.schedulePage, 'editor');
  await controller.updateSchedule('create');
  assert.equal(controller.state.schedulePage, '');
  assert.equal(requests[0], requests[1]);
  assert.equal(scheduler.snapshot([cwd], true, []).jobs.length, 1);
});

test('workspace and schedule refresh prefer Tailscale even when the last route was LAN', async () => {
  const tail = { ...mini, address: 'https://100.70.0.1:18983' };
  const group = { ...resident, connections: [mini, tail] };
  const client = new ComputerWorkspace();
  let latest = { address: mini.address, scheduleAddress: mini.address, source: 'mini' };
  for (const online of [true, false, true]) {
    await client.refresh(group, latest, async connection => {
      if (!online && connection === tail) throw Error('network changed');
      return { source: 'mini' };
    }, () => true, [], snapshot => { latest = snapshot; });
    assert.equal(latest.address, online ? tail.address : mini.address);
    assert.equal(latest.scheduleAddress, latest.address);
  }
});
