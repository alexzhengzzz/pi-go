// Persistent list of Pi Go workspaces. Closing a workspace removes its
// registration and stops its managed Pi runtimes while preserving its files.
import { createHash, randomBytes } from 'node:crypto';
import { closeSync, fsyncSync, lstatSync, mkdirSync, openSync, readFileSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';

const workspaceId = (path) => createHash('sha256').update(path).digest('hex').slice(0, 16);

const validWorkspace = (row) => typeof row?.id === 'string' && typeof row?.name === 'string' && typeof row?.path === 'string';

function load(file) {
  let raw;
  try { raw = readFileSync(file, 'utf8'); }
  catch (error) {
    if (error.code === 'ENOENT') return { workspaces: [], removed: [], closing: [] };
    throw new Error('workspace_registry_unavailable', { cause: error });
  }
  let value;
  try { value = JSON.parse(raw); }
  catch (error) { throw new Error('invalid_workspace_registry', { cause: error }); }
  const { workspaces, removed = [], closing = [] } = value ?? {};
  if (!Array.isArray(workspaces) || !workspaces.every(validWorkspace) ||
      !Array.isArray(removed) || !removed.every(validWorkspace) ||
      !Array.isArray(closing) || !closing.every((row) => typeof row?.path === 'string' &&
        typeof row.cwd === 'string' && typeof row.pauseSchedules === 'boolean' &&
        workspaces.some((workspace) => workspace.path === row.path))) {
    throw new Error('invalid_workspace_registry');
  }
  return { workspaces, removed, closing };
}

export class WorkspaceRegistry {
  constructor(file) {
    this.file = resolve(file);
    mkdirSync(dirname(this.file), { recursive: true, mode: 0o700 });
    const info = lstatSync(dirname(this.file));
    if (info.uid !== process.getuid() || (info.mode & 0o077)) throw new Error('unsafe_registry_directory');
    this.state = load(this.file);
  }

  save(state) {
    const next = `${this.file}.${process.pid}.${randomBytes(4).toString('hex')}.tmp`;
    const fd = openSync(next, 'wx', 0o600);
    try {
      writeFileSync(fd, JSON.stringify(state, null, 2));
      fsyncSync(fd);
      closeSync(fd);
      renameSync(next, this.file);
      this.state = state;
    } catch (error) {
      try { closeSync(fd); } catch {}
      try { unlinkSync(next); } catch {}
      throw error;
    }
  }

  list() { return this.state.workspaces.map((row) => ({ ...row })); }

  removed() { return this.state.removed.map((row) => ({ ...row })); }

  pendingClosures() { return this.state.closing.map((row) => ({ ...row })); }

  isClosing(cwd) { return this.state.closing.some((row) => row.cwd === cwd || row.path === cwd); }

  beginClose(path, cwd, pauseSchedules) {
    const existing = this.state.closing.find((row) => row.path === path);
    if (existing) return existing;
    const entry = { path, cwd, pauseSchedules };
    this.save({ ...this.state, closing: [...this.state.closing, entry] });
    return entry;
  }

  // Returns the workspace, or null when the path (or its realpath twin) is
  // already registered — callers map that onto workspace_exists / untrusted.
  create(name, path) {
    const resolved = resolve(path);
    if (this.state.workspaces.some((row) => resolve(row.path) === resolved)) return null;
    const row = { id: workspaceId(resolved), name, path: resolved, createdAt: new Date().toISOString() };
    this.save({ ...this.state, workspaces: [...this.state.workspaces, row],
      removed: this.state.removed.filter((workspace) => resolve(workspace.path) !== resolved) });
    return { ...row };
  }

  rename(id, name) {
    const row = this.state.workspaces.find((workspace) => workspace.id === id);
    if (!row) return undefined;
    const updated = { ...row, name };
    this.save({ ...this.state, workspaces: this.state.workspaces.map((workspace) => workspace === row ? updated : workspace) });
    return updated;
  }

  remove(path, cwd = path) {
    const resolved = resolve(path);
    const workspace = this.state.workspaces.find((row) => resolve(row.path) === resolved);
    if (!workspace) return false;
    const removedPath = resolve(cwd);
    this.save({
      ...this.state,
      closing: this.state.closing.filter((row) => row.path !== resolved),
      workspaces: this.state.workspaces.filter((row) => resolve(row.path) !== resolved),
      removed: [...this.state.removed.filter((row) => row.path !== removedPath), { ...workspace, path: removedPath }],
    });
    return true;
  }

  // Workspaces whose stored path matches the given realpath (symlinks resolve).
  async findByRealpath(cwd) {
    if (!cwd) return [];
    const { realpath } = await import('node:fs/promises');
    return (await Promise.all(this.state.workspaces.map(async (row) => {
      const path = await realpath(row.path).catch(() => undefined);
      return path === cwd ? { ...row } : undefined;
    }))).filter(Boolean);
  }
}
