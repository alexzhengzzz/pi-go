import { createHash, randomBytes } from 'node:crypto';
import {
  closeSync,
  fsyncSync,
  lstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  realpathSync,
  renameSync,
  statSync,
  unlinkSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, resolve } from 'node:path';

const quadrants = new Set(['Q1', 'Q2', 'Q3', 'Q4']);
const quadrantOrder = { Q1: 0, Q2: 1, Q3: 2, Q4: 3 };
const quadrantTitles = {
  Q1: 'Q1 · 重要且紧急（立即推进）',
  Q2: 'Q2 · 重要不紧急（排期推进）',
  Q3: 'Q3 · 不重要但紧急（快速委托/跟进）',
  Q4: 'Q4 · 不重要不紧急（暂缓/待定）',
};
const taskLimit = 500;
const batchLimit = 50;
const pageSize = 100;
const pageBytes = 512 * 1024;
const responseLimit = 1024 * 1024;
const digest = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');

export class TaskStoreError extends Error {}
const idPattern = /^[a-zA-Z0-9_-]{6,64}$/;

function cleanText(value, limit) {
  if (typeof value !== 'string') return '';
  return value.replace(/\r\n?/g, '\n').trim().slice(0, limit);
}

function cleanQuadrant(value) {
  const upper = typeof value === 'string' ? value.trim().toUpperCase() : '';
  return quadrants.has(upper) ? upper : 'Q2';
}

function cleanDateString(value) {
  const text = cleanText(value, 40);
  if (!text) return '';
  return text;
}

function cleanOwner(value) {
  return cleanText(value, 40) || '我';
}

function isSelfOwner(owner) {
  const normalized = cleanOwner(owner).toLowerCase();
  return normalized === '我' || normalized === '我自己' || normalized === 'me' || normalized === 'self';
}

function cleanOwnersList(list) {
  if (!Array.isArray(list)) return [];
  const out = [];
  for (const item of list) {
    const name = cleanText(item, 40);
    if (name && !out.includes(name)) out.push(name);
    if (out.length >= 64) break;
  }
  return out;
}

function cleanNotifiedKeys(list) {
  if (!Array.isArray(list)) return [];
  const out = [];
  for (const item of list) {
    const key = cleanText(item, 80);
    if (key && !out.includes(key)) out.push(key);
    if (out.length >= 32) break;
  }
  return out;
}

function resolveAllowedCwd(cwd, paths) {
  if (typeof cwd !== 'string' || !cwd.trim()) return undefined;
  let resolved;
  try {
    resolved = realpathSync(cwd);
    if (!statSync(resolved).isDirectory()) return undefined;
  } catch {
    return undefined;
  }
  if (!Array.isArray(paths) || !paths.includes(resolved)) return undefined;
  return resolved;
}

function atomicWrite(file, content) {
  mkdirSync(dirname(file), { recursive: true });
  const temporary = `${file}.${process.pid}.${randomBytes(4).toString('hex')}.tmp`;
  const fd = openSync(temporary, 'wx', 0o600);
  try {
    writeFileSync(fd, content, 'utf8');
    fsyncSync(fd);
    closeSync(fd);
    renameSync(temporary, file);
  } catch (error) {
    try { closeSync(fd); } catch {}
    try { unlinkSync(temporary); } catch {}
    throw error;
  }
}

function safeBoardPath(cwd, boardFile) {
  if (typeof boardFile !== 'string') return undefined;
  const rel = boardFile.trim();
  if (!rel || rel.startsWith('/') || rel.includes('..') || /[\u0000-\u001f\u007f\\]/.test(rel)) return undefined;
  const target = resolve(cwd, rel);
  if (!target.startsWith(`${cwd === '/' ? '' : cwd}/`)) return undefined;
  let parent = dirname(target);
  while (parent !== cwd) {
    try {
      if (realpathSync(parent) !== parent) return undefined;
      break;
    } catch (error) {
      if (error.code !== 'ENOENT') return undefined;
      parent = dirname(parent);
    }
  }
  return target;
}

function taskFile(cwd) {
  const directory = join(cwd, '.pi-go');
  const file = join(directory, 'tasks.json');
  try {
    if (!lstatSync(directory).isDirectory()) throw new TaskStoreError('tasks_store_unavailable');
    if (!lstatSync(file).isFile()) throw new TaskStoreError('tasks_store_unavailable');
  } catch (error) {
    if (error.code !== 'ENOENT') throw new TaskStoreError('tasks_store_unavailable');
  }
  return file;
}

function sortTasks(tasks) {
  return [...tasks].sort((a, b) => {
    const statusDiff = Number(a.status === 'done') - Number(b.status === 'done');
    if (statusDiff !== 0) return statusDiff;
    const qDiff = (quadrantOrder[a.quadrant] ?? 9) - (quadrantOrder[b.quadrant] ?? 9);
    if (qDiff !== 0) return qDiff;
    const dueA = a.dueAt || '9999-12-31';
    const dueB = b.dueAt || '9999-12-31';
    if (dueA !== dueB) return dueA.localeCompare(dueB);
    return (b.updatedAt ?? 0) - (a.updatedAt ?? 0);
  });
}

export function renderActionBoardMarkdown(tasks) {
  const openTasks = sortTasks(tasks.filter((t) => t.status !== 'done'));
  const doneTasks = tasks
    .filter((t) => t.status === 'done')
    .sort((a, b) => (b.completedAt || b.updatedAt || 0) - (a.completedAt || a.updatedAt || 0))
    .slice(0, 30);

  const lines = [
    '# 行动看板（四象限）',
    '',
    '> 由 Pi Go 自动同步维护（数据主源：`.pi-go/tasks.json`）。请勿手动修改 ID。',
    '',
    `- 进行中：**${openTasks.length}** 项 | 最近已闭环：**${doneTasks.length}** 项`,
    '',
  ];

  for (const q of ['Q1', 'Q2', 'Q3', 'Q4']) {
    const group = openTasks.filter((t) => t.quadrant === q);
    lines.push(`## ${quadrantTitles[q]}（${group.length}）`);
    lines.push('');
    if (group.length === 0) {
      lines.push('_暂无事项_');
      lines.push('');
      continue;
    }
    for (const item of group) {
      const due = item.dueAt ? ` | 闭环：${item.dueAt}` : '';
      const cal = (item.calendarSynced || item.calendarEventId) ? ' | 📅 已入日程' : '';
      lines.push(`- [ ] **${item.title}** — 责任人：\`${item.owner}\`${due}${cal} <!-- id:${item.id} -->`);
      if (item.plan) {
        for (const step of item.plan.split('\n').map((s) => s.trim()).filter(Boolean)) {
          lines.push(`  - ${step.replace(/^[-*]\s+/, '')}`);
        }
      }
    }
    lines.push('');
  }

  if (doneTasks.length > 0) {
    lines.push('## 已闭环（最近 30 条）');
    lines.push('');
    for (const item of doneTasks) {
      const due = item.dueAt ? ` | 原定：${item.dueAt}` : '';
      lines.push(`- [x] [${item.quadrant}] ~~${item.title}~~ — 责任人：\`${item.owner}\`${due} <!-- id:${item.id} -->`);
    }
    lines.push('');
  }

  return `${lines.join('\n')}\n`;
}

export class TaskService {
  constructor({ now = Date.now } = {}) {
    this.now = now;
  }

  readStore(cwd) {
    const file = taskFile(cwd);
    let parsed;
    try {
      parsed = JSON.parse(readFileSync(file, 'utf8'));
    } catch (error) {
      if (error.code === 'ENOENT') {
        return { boardFile: '', owners: this.readOwnersFile(cwd), tasks: [], receipts: {} };
      }
      throw new TaskStoreError(error instanceof SyntaxError ? 'tasks_store_invalid' : 'tasks_store_unavailable');
    }
    if (!parsed || (parsed.version !== undefined && parsed.version !== 1) || !Array.isArray(parsed.tasks)) {
      throw new TaskStoreError('tasks_store_invalid');
    }
    const tasks = parsed.tasks.map((raw, index) => this.normalizeStoredTask(raw, cwd, index));
    if (tasks.some((task) => !task) || new Set(tasks.map((task) => task.id)).size !== tasks.length) {
      throw new TaskStoreError('tasks_store_invalid');
    }
    const receipts = parsed.receipts ?? {};
    if (!receipts || typeof receipts !== 'object' || Array.isArray(receipts) ||
        Object.values(receipts).some((receipt) => !receipt || typeof receipt.fingerprint !== 'string' ||
          !Array.isArray(receipt.ids) || receipt.ids.some((id) => typeof id !== 'string' || !idPattern.test(id)))) {
      throw new TaskStoreError('tasks_store_invalid');
    }
    const owners = cleanOwnersList([
      ...(Array.isArray(parsed.owners) ? parsed.owners : []),
      ...this.readOwnersFile(cwd),
    ]);
    const boardFile = typeof parsed.boardFile === 'string' ? parsed.boardFile.trim() : '';
    return { boardFile, owners, tasks, receipts };
  }

  readOwnersFile(cwd) {
    try {
      const parsed = JSON.parse(readFileSync(join(cwd, '.pi-go', 'owners.json'), 'utf8'));
      const list = Array.isArray(parsed) ? parsed : parsed?.owners;
      return cleanOwnersList(list);
    } catch {
      return [];
    }
  }

  normalizeStoredTask(raw, cwd, index) {
    if (!raw || typeof raw !== 'object') return undefined;
    const title = cleanText(raw.title, 120);
    if (!title) return undefined;
    const id = typeof raw.id === 'string' && idPattern.test(raw.id)
      ? raw.id
      : digest([cwd, index, raw]).slice(0, 24);
    const owner = cleanOwner(raw.owner);
    const createdAt = typeof raw.createdAt === 'number' && Number.isFinite(raw.createdAt) ? raw.createdAt : 0;
    const updatedAt = typeof raw.updatedAt === 'number' && Number.isFinite(raw.updatedAt) ? raw.updatedAt : createdAt;
    const completedAt = typeof raw.completedAt === 'number' && Number.isFinite(raw.completedAt) ? raw.completedAt : 0;
    return {
      id,
      title,
      plan: cleanText(raw.plan, 1000),
      owner,
      quadrant: cleanQuadrant(raw.quadrant),
      dueAt: cleanDateString(raw.dueAt),
      remindAt: cleanDateString(raw.remindAt),
      addToCalendar: typeof raw.addToCalendar === 'boolean' ? raw.addToCalendar : isSelfOwner(owner),
      calendarEventId: cleanText(raw.calendarEventId, 128),
      calendarSynced: raw.calendarSynced === true || Boolean(cleanText(raw.calendarEventId, 128)),
      status: raw.status === 'done' ? 'done' : 'open',
      sourceSessionId: cleanText(raw.sourceSessionId, 128),
      cwd,
      createdAt,
      updatedAt,
      completedAt,
      notifiedKeys: cleanNotifiedKeys(raw.notifiedKeys),
    };
  }

  writeStore(cwd, store) {
    const file = taskFile(cwd);
    const payload = {
      version: 1,
      ...(store.boardFile ? { boardFile: store.boardFile } : {}),
      ...(store.owners?.length ? { owners: store.owners } : {}),
      tasks: store.tasks.map(({ cwd: _cwd, ...rest }) => rest),
      ...(Object.keys(store.receipts).length ? { receipts: store.receipts } : {}),
    };
    atomicWrite(file, `${JSON.stringify(payload, null, 2)}\n`);
    return this.writeBoard(cwd, store);
  }

  writeBoard(cwd, store) {
    const boardPath = safeBoardPath(cwd, store.boardFile);
    if (!store.boardFile) return {};
    if (!boardPath || boardPath === join(cwd, '.pi-go', 'tasks.json') ||
        boardPath === join(cwd, '.pi-go', 'owners.json')) return { boardPending: true };
    try {
      atomicWrite(boardPath, renderActionBoardMarkdown(store.tasks));
      return {};
    } catch {
      return { boardPending: true };
    }
  }

  snapshot(paths = []) {
    const allowed = Array.isArray(paths) ? [...new Set(paths.filter((p) => typeof p === 'string'))].sort() : [];
    const tasks = [];
    const ownersByCwd = {};
    for (const rawPath of allowed) {
      let cwd;
      try {
        cwd = realpathSync(rawPath);
        if (!statSync(cwd).isDirectory()) continue;
      } catch {
        continue;
      }
      const store = this.readStore(cwd);
      if (store.owners.length) ownersByCwd[cwd] = store.owners;
      for (const { notifiedKeys: _notifiedKeys, ...task } of store.tasks) tasks.push(task);
    }
    return { tasks: sortTasks(tasks), ownersByCwd };
  }

  sync(input, paths) {
    const snapshot = this.snapshot(paths);
    if (input.taskCursor === undefined) {
      return Buffer.byteLength(JSON.stringify(snapshot)) <= responseLimit
        ? [200, snapshot] : [409, { error: 'tasks_pagination_required' }];
    }
    if (typeof input.taskCursor !== 'string') return [400, { error: 'invalid_task_cursor' }];
    const revision = digest(snapshot);
    const owners = Object.entries(snapshot.ownersByCwd);
    const match = /^([a-f0-9]{64}):(\d{1,9})$/.exec(input.taskCursor);
    if (input.taskCursor !== '' && !match) return [400, { error: 'invalid_task_cursor' }];
    if (match && match[1] !== revision) return [409, { error: 'tasks_snapshot_changed' }];
    const start = match ? Number(match[2]) : 0;
    const total = Math.max(snapshot.tasks.length, owners.length);
    let end = start;
    let bytes = 0;
    while (end < Math.min(start + pageSize, total)) {
      bytes += Buffer.byteLength(JSON.stringify([snapshot.tasks[end], owners[end]]));
      if (bytes > pageBytes && end > start) break;
      end += 1;
    }
    return [200, {
      tasks: snapshot.tasks.slice(start, end),
      ownersByCwd: Object.fromEntries(owners.slice(start, end)),
      nextTaskCursor: end < total ? `${revision}:${end}` : undefined,
    }];
  }

  commit(input, paths = []) {
    if (!input || typeof input !== 'object') return [400, { error: 'invalid_tasks' }];
    const cwd = resolveAllowedCwd(input.cwd, paths);
    if (!cwd) return [403, { error: 'workspace_not_allowed' }];
    if (!Array.isArray(input.items) || input.items.length === 0 || input.items.length > batchLimit ||
        input.items.some((item) => !item || !cleanText(item.title, 120))) return [400, { error: 'invalid_tasks' }];
    const key = input.requestId;
    if (key !== undefined && (typeof key !== 'string' || !idPattern.test(key))) {
      return [400, { error: 'invalid_tasks' }];
    }

    const store = this.readStore(cwd);
    const now = this.now();
    const sourceSessionId = cleanText(input.sourceSessionId, 128);
    const receiptKey = key === undefined ? undefined : digest(key);
    const fingerprint = receiptKey === undefined ? undefined : digest([sourceSessionId, input.items]);
    const receipt = receiptKey === undefined ? undefined : store.receipts[receiptKey];
    if (receipt) {
      if (receipt.fingerprint !== fingerprint) return [409, { error: 'tasks_request_changed' }];
      const rows = new Map(store.tasks.map((task) => [task.id, task]));
      return [200, {
        tasks: receipt.ids.map((id) => rows.get(id)).filter(Boolean),
        committedCount: receipt.ids.length, total: store.tasks.length, ...this.writeBoard(cwd, store),
      }];
    }
    const committed = [];
    const nextTasks = [...store.tasks];

    for (const raw of input.items) {
      const title = cleanText(raw.title, 120);
      const owner = cleanOwner(raw.owner);
      const id = typeof raw.id === 'string' && idPattern.test(raw.id)
        ? raw.id
        : randomBytes(8).toString('hex');
      if (committed.some((task) => task.id === id)) return [400, { error: 'invalid_tasks' }];
      const existingIndex = nextTasks.findIndex((t) => t.id === id);
      const prev = existingIndex >= 0 ? nextTasks[existingIndex] : undefined;
      const status = raw.status === 'done' ? 'done' : (prev?.status ?? 'open');
      const task = {
        id,
        title,
        plan: cleanText(raw.plan, 1000),
        owner,
        quadrant: cleanQuadrant(raw.quadrant),
        dueAt: cleanDateString(raw.dueAt),
        remindAt: cleanDateString(raw.remindAt),
        addToCalendar: typeof raw.addToCalendar === 'boolean' ? raw.addToCalendar : isSelfOwner(owner),
        calendarEventId: prev?.calendarEventId ?? '',
        calendarSynced: prev?.calendarSynced ?? false,
        status,
        sourceSessionId: cleanText(raw.sourceSessionId, 128) || sourceSessionId || (prev?.sourceSessionId ?? ''),
        cwd,
        createdAt: prev?.createdAt ?? now,
        updatedAt: now,
        completedAt: status === 'done' ? (prev?.completedAt || now) : 0,
        notifiedKeys: prev?.notifiedKeys ?? [],
      };
      if (existingIndex >= 0) nextTasks[existingIndex] = task;
      else nextTasks.unshift(task);
      committed.push(task);
    }

    if (nextTasks.length > taskLimit && nextTasks.length > store.tasks.length) {
      return [409, { error: 'tasks_capacity' }];
    }
    store.tasks = nextTasks;
    if (receiptKey !== undefined) store.receipts[receiptKey] = { fingerprint, ids: committed.map((task) => task.id) };
    const board = this.writeStore(cwd, store);
    return [200, { tasks: committed, committedCount: committed.length, total: store.tasks.length, ...board }];
  }

  update(input, paths = []) {
    if (!input || typeof input !== 'object') return [400, { error: 'invalid_task' }];
    const cwd = resolveAllowedCwd(input.cwd, paths);
    if (!cwd) return [403, { error: 'workspace_not_allowed' }];
    const id = typeof input.id === 'string' ? input.id.trim() : '';
    if (!idPattern.test(id)) return [400, { error: 'invalid_task' }];
    const patch = input.patch && typeof input.patch === 'object' ? input.patch : input;

    const store = this.readStore(cwd);
    const index = store.tasks.findIndex((t) => t.id === id);
    if (index < 0) return [404, { error: 'task_not_found' }];

    const current = store.tasks[index];
    const now = this.now();
    const nextStatus = patch.status === 'done' ? 'done' : (patch.status === 'open' ? 'open' : current.status);
    const dueChanged = patch.dueAt !== undefined && cleanDateString(patch.dueAt) !== current.dueAt;
    const updated = {
      ...current,
      ...(patch.title !== undefined && cleanText(patch.title, 120) ? { title: cleanText(patch.title, 120) } : {}),
      ...(patch.plan !== undefined ? { plan: cleanText(patch.plan, 1000) } : {}),
      ...(patch.owner !== undefined ? { owner: cleanOwner(patch.owner) } : {}),
      ...(patch.quadrant !== undefined ? { quadrant: cleanQuadrant(patch.quadrant) } : {}),
      ...(patch.dueAt !== undefined ? { dueAt: cleanDateString(patch.dueAt) } : {}),
      ...(patch.remindAt !== undefined ? { remindAt: cleanDateString(patch.remindAt) } : {}),
      ...(typeof patch.addToCalendar === 'boolean' ? { addToCalendar: patch.addToCalendar } : {}),
      ...(patch.calendarEventId !== undefined ? { calendarEventId: cleanText(patch.calendarEventId, 128) } : {}),
      calendarSynced: current.calendarSynced || patch.calendarSynced === true || Boolean(cleanText(patch.calendarEventId, 128)),
      status: nextStatus,
      completedAt: nextStatus === 'done' ? (current.completedAt || now) : 0,
      notifiedKeys: patch.notifiedKeys !== undefined
        ? cleanNotifiedKeys(patch.notifiedKeys)
        : (dueChanged ? [] : current.notifiedKeys),
      updatedAt: now,
    };

    store.tasks[index] = updated;
    return [200, { task: updated, ...this.writeStore(cwd, store) }];
  }

  remove(input, paths = []) {
    if (!input || typeof input !== 'object') return [400, { error: 'invalid_task' }];
    const cwd = resolveAllowedCwd(input.cwd, paths);
    if (!cwd) return [403, { error: 'workspace_not_allowed' }];
    const id = typeof input.id === 'string' ? input.id.trim() : '';
    if (!idPattern.test(id)) return [400, { error: 'invalid_task' }];

    const store = this.readStore(cwd);
    const next = store.tasks.filter((t) => t.id !== id);
    if (next.length === store.tasks.length) return [200, { deleted: false, ...this.writeBoard(cwd, store) }];
    store.tasks = next;
    return [200, { deleted: true, ...this.writeStore(cwd, store) }];
  }
}
