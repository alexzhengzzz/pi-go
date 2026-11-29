import test from 'node:test';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { localRequest } from '../host/bridge/local-ipc.mjs';
import { createDaemonHost } from '../host/daemon/host.mjs';
import { WorkspaceRegistry } from '../host/daemon/registry.mjs';
import { TaskService, renderActionBoardMarkdown } from '../host/daemon/tasks.mjs';

test('TaskService commits, syncs, updates, renders Obsidian board, and deletes tasks', () => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'pigo-tasks-')));
  try {
    mkdirSync(join(root, '.pi-go'), { recursive: true });
    writeFileSync(join(root, '.pi-go', 'tasks.json'), JSON.stringify({
      version: 1,
      boardFile: '08_Action_Board.md',
      owners: ['我', '田宇昕', '谢岷轩'],
      tasks: [],
    }));

    let clock = 1795900000000;
    const service = new TaskService({ now: () => ++clock });

    const [status, committed] = service.commit({
      cwd: root,
      sourceSessionId: 'sess-1',
      items: [
        {
          title: '确认 7.1 快切灰度回滚方案',
          plan: '1. 拉齐回滚开关\n2. 明确触发阈值',
          owner: '田宇昕',
          quadrant: 'Q1',
          dueAt: '2026-12-03 18:00',
        },
        {
          title: '准备 8.0 规划评审材料',
          plan: '整理四大方向对比',
          owner: '我',
          quadrant: 'Q2',
          dueAt: '2026-12-10 14:00',
        },
      ],
    }, [root]);

    assert.equal(status, 200);
    assert.equal(committed.tasks.length, 2);
    assert.equal(committed.tasks[0].addToCalendar, false);
    assert.equal(committed.tasks[1].addToCalendar, true);

    const snap = service.snapshot([root]);
    assert.equal(snap.tasks.length, 2);
    assert.equal(snap.tasks[0].quadrant, 'Q1');
    assert.deepEqual(snap.ownersByCwd[root], ['我', '田宇昕', '谢岷轩']);

    const board = readFileSync(join(root, '08_Action_Board.md'), 'utf8');
    assert.match(board, /Q1 · 重要且紧急/);
    assert.match(board, /确认 7\.1 快切灰度回滚方案/);
    assert.doesNotMatch(board, /📅 已入日程/);
    const [calendarStatus] = service.update({ cwd: root, id: committed.tasks[1].id, patch: { calendarSynced: true } }, [root]);
    assert.equal(calendarStatus, 200);
    assert.match(readFileSync(join(root, '08_Action_Board.md'), 'utf8'), /📅 已入日程/);

    const targetId = committed.tasks[0].id;
    const [updStatus, updated] = service.update({
      cwd: root,
      id: targetId,
      patch: { status: 'done', quadrant: 'Q2' },
    }, [root]);
    assert.equal(updStatus, 200);
    assert.equal(updated.task.status, 'done');
    assert.ok(updated.task.completedAt > 0);

    const boardAfterDone = readFileSync(join(root, '08_Action_Board.md'), 'utf8');
    assert.match(boardAfterDone, /已闭环/);

    const [delStatus, delData] = service.remove({ cwd: root, id: targetId }, [root]);
    assert.equal(delStatus, 200);
    assert.equal(delData.deleted, true);
    assert.equal(service.snapshot([root]).tasks.length, 1);

    const [forbidStatus] = service.commit({ cwd: root, items: [{ title: 'bad' }] }, []);
    assert.equal(forbidStatus, 403);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('renderActionBoardMarkdown groups tasks by quadrant cleanly', () => {
  const md = renderActionBoardMarkdown([
    { id: 't1', title: '紧急修复', plan: '定位根因', owner: '我', quadrant: 'Q1', dueAt: '2026-12-01', addToCalendar: true, status: 'open', updatedAt: 2 },
    { id: 't2', title: '已完成项', plan: '', owner: '张三', quadrant: 'Q3', dueAt: '2026-11-30', addToCalendar: false, status: 'done', completedAt: 3, updatedAt: 3 },
  ]);
  assert.match(md, /进行中：\*\*1\*\* 项/);
  assert.match(md, /紧急修复/);
  assert.match(md, /~~已完成项~~/);
});

function taskWorkspace(t) {
  const cwd = realpathSync(mkdtempSync(join(tmpdir(), 'pt-')));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  mkdirSync(join(cwd, '.pi-go'));
  return cwd;
}

test('damaged and full task stores are preserved verbatim', (t) => {
  const cwd = taskWorkspace(t);
  const file = join(cwd, '.pi-go', 'tasks.json');
  const service = new TaskService();
  const input = { cwd, items: [{ title: 'New work' }], requestId: 'request-123' };
  for (const broken of ['{"tasks": [', '{"version":2,"tasks":[]}', '{"tasks":[{}]}']) {
    writeFileSync(file, broken);
    assert.throws(() => service.snapshot([cwd]), /tasks_store_invalid/);
    assert.throws(() => service.commit(input, [cwd]), /tasks_store_invalid/);
    assert.equal(readFileSync(file, 'utf8'), broken);
  }

  const tasks = Array.from({ length: 500 }, (_, index) => ({ id: `task-${index}`, title: `Open ${index}` }));
  const full = JSON.stringify({ version: 1, tasks });
  writeFileSync(file, full);
  assert.deepEqual(service.commit(input, [cwd]), [409, { error: 'tasks_capacity' }]);
  assert.equal(readFileSync(file, 'utf8'), full);
});

test('task commit receipts survive daemon restart and task deletion', (t) => {
  const cwd = taskWorkspace(t);
  const payload = { cwd, requestId: 'lost-response', items: [{ title: 'Only once' }] };
  const [status, first] = new TaskService().commit(payload, [cwd]);
  assert.equal(status, 200);
  const reopened = new TaskService();
  assert.deepEqual(reopened.commit(payload, [cwd]), [200, first]);
  assert.equal(reopened.snapshot([cwd]).tasks.length, 1);
  assert.deepEqual(reopened.commit({ ...payload, items: [{ title: 'Changed' }] }, [cwd]),
    [409, { error: 'tasks_request_changed' }]);
  reopened.remove({ cwd, id: first.tasks[0].id }, [cwd]);
  const [, replay] = new TaskService().commit(payload, [cwd]);
  assert.deepEqual(replay.tasks, []);
  assert.equal(replay.committedCount, 1);
});

test('large snapshots stay below the IPC limit and invalidate cursors after changes', (t) => {
  const paths = [taskWorkspace(t), taskWorkspace(t)];
  for (const cwd of paths) {
    const tasks = Array.from({ length: 500 }, (_, index) => ({
      id: `task-${index}`, title: '事'.repeat(120), plan: '计'.repeat(1000),
    }));
    writeFileSync(join(cwd, '.pi-go', 'tasks.json'), JSON.stringify({ version: 1, tasks, owners: ['我'] }));
  }
  const service = new TaskService();
  assert.deepEqual(service.sync({}, paths), [409, { error: 'tasks_pagination_required' }]);
  const all = [];
  const owners = {};
  let cursor = '';
  do {
    const [status, page] = service.sync({ taskCursor: cursor }, paths);
    assert.equal(status, 200);
    assert.ok(Buffer.byteLength(JSON.stringify(page)) < 1024 * 1024);
    all.push(...page.tasks);
    Object.assign(owners, page.ownersByCwd);
    cursor = page.nextTaskCursor;
  } while (cursor);
  assert.equal(new Set(all.map(({ cwd, id }) => JSON.stringify([cwd, id]))).size, 1000);
  assert.deepEqual(Object.keys(owners).sort(), paths.slice().sort());
  const [, first] = service.sync({ taskCursor: '' }, paths);
  service.update({ cwd: paths[0], id: 'task-0', patch: { status: 'done' } }, paths);
  assert.deepEqual(service.sync({ taskCursor: first.nextTaskCursor }, paths), [409, { error: 'tasks_snapshot_changed' }]);
});

test('an unavailable Markdown projection leaves the authoritative task store intact', (t) => {
  const cwd = taskWorkspace(t);
  const file = join(cwd, '.pi-go', 'tasks.json');
  writeFileSync(file, JSON.stringify({ version: 1, tasks: [], boardFile: '.pi-go/tasks.json' }));
  const [status, result] = new TaskService().commit({ cwd, items: [{ title: 'Keep me' }] }, [cwd]);
  assert.equal(status, 200);
  assert.equal(result.boardPending, true);
  assert.equal(JSON.parse(readFileSync(file, 'utf8')).tasks[0].title, 'Keep me');
});

test('task writes and alerts remain available during handoff while close keeps its workspace exclusive', async (t) => {
  const cwd = taskWorkspace(t);
  const other = taskWorkspace(t);
  const ipc = mkdtempSync('/tmp/pigo-ipc-');
  t.after(() => rmSync(ipc, { recursive: true, force: true }));
  const priorIPC = process.env.PIGO_IPC_DIR;
  process.env.PIGO_IPC_DIR = ipc;
  t.after(() => {
    if (priorIPC === undefined) delete process.env.PIGO_IPC_DIR;
    else process.env.PIGO_IPC_DIR = priorIPC;
  });
  const registry = new WorkspaceRegistry(join(ipc, 'workspaces.json'));
  registry.create('Work', cwd);
  registry.create('Other', other);
  const started = Promise.withResolvers();
  const ready = Promise.withResolvers();
  const closing = Promise.withResolvers();
  const closed = Promise.withResolvers();
  const service = new TaskService();
  const host = createDaemonHost({
    registry,
    tasks: service,
    alerts: { emit: () => [200, { emitted: true }] },
    runtimes: {
      start: (path) => ({ awaitReady: async () => {
        if (path === cwd) { started.resolve(); return ready.promise; }
        return { sessionId: 'second' };
      } }),
      killFor: async () => { closing.resolve(); await closed.promise; },
    },
  });
  await new Promise((resolve) => host.server.listen(host.path, resolve));
  t.after(() => host.shutdown());
  const request = (route, body) => localRequest(host.path, 'POST', route, body);
  const opening = request('/new', { cwd, agent: 'codex' });
  await started.promise;
  try {
    const [alert, commit, otherOpen, close] = await Promise.all([
      request('/alerts/emit', { title: 'During handoff' }),
      request('/tasks/commit-v2', { cwd, paths: [cwd], requestId: 'request-123', items: [{ title: 'Work' }] }),
      request('/new', { cwd: other, agent: 'codex' }),
      request('/close-workspace', { cwd }),
    ]);
    assert.equal(alert.status, 200);
    assert.equal(commit.status, 200);
    assert.equal(otherOpen.status, 200);
    assert.equal(close.data.error, 'desktop_busy');
    const id = commit.data.tasks[0].id;
    const { stdout } = await promisify(execFile)(process.execPath, [
      new URL('../host/scripts/pigo-task.mjs', import.meta.url).pathname, 'done', id, '--cwd', cwd,
    ]);
    assert.equal(JSON.parse(stdout).task.status, 'done');
  } finally { ready.resolve({ sessionId: 'first' }); }
  assert.equal((await opening).status, 200);
  const close = request('/close-workspace', { cwd });
  await closing.promise;
  try {
    const refused = await request('/tasks/commit-v2', {
      cwd, paths: [cwd], requestId: 'request-456', items: [{ title: 'Too late' }],
    });
    assert.equal(refused.data.error, 'desktop_busy');
    assert.equal((await request('/alerts/emit', { title: 'During close' })).status, 200);
  } finally { closed.resolve(); }
  assert.equal((await close).status, 200);
  const result = await request('/tasks/sync', { paths: [cwd], taskCursor: '' });
  assert.deepEqual(result.data.tasks, []);
  assert.equal(service.snapshot([cwd]).tasks.length, 1);
});
