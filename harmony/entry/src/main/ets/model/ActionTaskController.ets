import type { common } from '@kit.AbilityKit';
import type { UIContext } from '@kit.ArkUI';
import { validCompanion } from '../CompanionCheck';
import { computerGroupId, computerGroups } from '../ComputerGroups';
import type { ComputerGroup } from '../ComputerGroups';
import { util } from '@kit.ArkTS';
import type { Companion } from '../CredentialVault';
import {
  actionKey,
  isSelfOwner,
  normalizeQuadrant,
  parseActionTaskDraft,
  shiftDueDate,
} from '../ActionTasks';
import type { ActionDraftItem, ActionQuadrant, ActionTaskItem } from '../ActionTasks';
import { BridgeFailure } from './PiGoTypes';
import { addTaskToHarmonyCalendar } from '../CalendarSync';
import type { BridgeEndpoint, BridgeReply, Payload, TaskCommitItem, TaskPatch, TaskWireItem } from './PiGoTypes';

interface TaskSnapshot {
  computer: Companion;
  tasks: TaskWireItem[];
  owners: Record<string, string[]>;
  taskCommand: string;
}

interface PendingTaskCommit {
  computerId: string;
  cwd: string;
  sessionId: string;
  requestId: string;
  items: TaskCommitItem[];
}

const PENDING_TASK_COMMIT = 'action_pending_commit';

export interface ActionTaskHost {
  computers: () => Companion[];
  residentComputerId: () => string;
  workspaceCwd: () => string;
  currentId: () => string;
  foregroundComputerId: () => string;
  readSetting: (key: string) => string;
  saveSetting: (key: string, value: string) => Promise<void>;
  scheduleEndpoint: (computer: Companion) => BridgeEndpoint;
  scheduleComputerName: (computer: Companion) => string;
  request: (path: string, input?: Payload, endpoint?: BridgeEndpoint) => Promise<BridgeReply>;
  getUIContext: () => UIContext;
  openFollowUpSession: (computer: Companion, cwd: string, prompt: string) => Promise<boolean>;
  celebrate: () => void;
}

@ObservedV2
export class ActionTaskState {
  @Trace tasks: ActionTaskItem[] = [];
  @Trace loading: boolean = false;
  @Trace saving: boolean = false;
  @Trace error: string = '';
  @Trace notice: string = '';
  @Trace draftVisible: boolean = false;
  @Trace draftTitle: string = '';
  @Trace draftCwd: string = '';
  @Trace draftComputerId: string = '';
  @Trace draftComputerName: string = '';
  @Trace draftSessionId: string = '';
  @Trace draftKey: string = '';
  @Trace draftItems: ActionDraftItem[] = [];
  @Trace pendingCommit: boolean = false;
  @Trace draftError: string = '';
  @Trace ownersList: string[] = [];
}

export class ActionTaskController {
  readonly state: ActionTaskState = new ActionTaskState();
  private readonly host: ActionTaskHost;
  private readonly snapshots: Map<string, TaskSnapshot> = new Map<string, TaskSnapshot>();
  private readonly syncingCalendars: Set<string> = new Set<string>();
  private pending: PendingTaskCommit[] = [];
  private syncing: Promise<void> | undefined;
  private refreshRequested: boolean = false;

  constructor(host: ActionTaskHost) {
    this.host = host;
  }

  restorePending(): void {
    try {
      const raw = this.host.readSetting(PENDING_TASK_COMMIT);
      if (!raw) return;
      const pending = JSON.parse(raw) as PendingTaskCommit[];
      if (!Array.isArray(pending)) return;
      this.pending = pending.filter((entry: PendingTaskCommit): boolean =>
        !!entry && !!entry.computerId && !!entry.cwd && !!entry.requestId && Array.isArray(entry.items));
      this.state.pendingCommit = this.pending.length > 0;
    } catch { /* Ignore an unreadable local draft. */ }
  }

  private targetComputers(): ComputerGroup[] {
    const all = computerGroups(this.host.computers().filter((computer: Companion): boolean => validCompanion(computer)));
    const resident = this.host.residentComputerId();
    const foreground = this.host.foregroundComputerId();
    return resident ? all.filter((group: ComputerGroup): boolean => group.id === resident || group.id === foreground) : all;
  }

  private connectionsFor(computerId: string): Companion[] {
    const preferred = this.snapshots.get(computerId)?.computer.address;
    return this.host.computers().filter((computer: Companion): boolean =>
      validCompanion(computer) && computerGroupId(computer) === computerId)
      .sort((left: Companion, right: Companion): number =>
        Number(right.address === preferred) - Number(left.address === preferred));
  }

  private async requestTask(computerId: string, path: string, input: Payload): Promise<BridgeReply> {
    const connections = this.connectionsFor(computerId);
    let failure = new Error('task_computer_unavailable');
    for (const connection of connections) {
      try {
        return await this.host.request(path, input, this.host.scheduleEndpoint(connection));
      } catch (error) {
        failure = error as Error;
        if (failure instanceof BridgeFailure && failure.message !== 'desktop_handoff_required' &&
            failure.message !== 'desktop_handoff_unconfirmed') throw failure;
      }
    }
    throw failure;
  }

  private calendarKey(computerId: string, cwd: string, id: string): string {
    return actionKey(['calendar', computerId, cwd, id]);
  }

  private toActionTask(raw: TaskWireItem, computerId: string, computerName: string): ActionTaskItem {
    const owner = (raw.owner ?? '我').trim() || '我';
    const cwd = (raw.cwd ?? '').trim();
    const eventId = this.host.readSetting(this.calendarKey(computerId, cwd, raw.id));
    return {
      id: raw.id,
      title: raw.title,
      plan: (raw.plan ?? '').trim(),
      owner: owner,
      quadrant: normalizeQuadrant(raw.quadrant),
      dueAt: (raw.dueAt ?? '').trim(),
      remindAt: (raw.remindAt ?? '').trim(),
      addToCalendar: raw.addToCalendar === true,
      calendarEventId: eventId || (raw.calendarEventId ?? '').trim(),
      calendarSynced: raw.calendarSynced === true || !!raw.calendarEventId,
      status: raw.status === 'done' ? 'done' : 'open',
      sourceSessionId: (raw.sourceSessionId ?? '').trim(),
      cwd: cwd,
      createdAt: raw.createdAt ?? 0,
      updatedAt: raw.updatedAt ?? 0,
      completedAt: raw.completedAt ?? 0,
      computerId: computerId,
      computerName: computerName,
    };
  }

  ownersForWorkspace(computerId: string, cwd: string): string[] {
    const configured = this.snapshots.get(computerId)?.owners[cwd] ?? [];
    const existing = this.state.tasks.filter((task: ActionTaskItem): boolean =>
      task.computerId === computerId && task.cwd === cwd).map((task: ActionTaskItem): string => task.owner);
    return Array.from(new Set<string>(['我', ...configured, ...existing]));
  }

  openTaskCount(): number {
    return this.state.tasks.filter((t: ActionTaskItem): boolean => t.status !== 'done').length;
  }

  syncAll(): Promise<void> {
    this.refreshRequested = true;
    if (!this.syncing) {
      this.syncing = this.refreshTasks().finally(() => { this.syncing = undefined; });
    }
    return this.syncing;
  }

  private async refreshTasks(): Promise<void> {
    while (this.refreshRequested) {
      this.refreshRequested = false;
      this.state.loading = true;
      try {
        const groups = this.targetComputers();
        const ids = new Set<string>(groups.map((group: ComputerGroup): string => group.id));
        this.snapshots.forEach((_: TaskSnapshot, id: string): void => {
          if (!ids.has(id)) this.snapshots.delete(id);
        });
        this.publishTasks();
        const unavailable = await Promise.all(groups.map(async (group: ComputerGroup): Promise<string> => {
          const failure = await this.refreshComputer(group.id);
          this.publishTasks();
          return failure;
        }));
        const selected = this.targetComputers().map((group: ComputerGroup): string => group.id);
        if (selected.length !== ids.size || selected.some((id: string): boolean => !ids.has(id))) {
          this.refreshRequested = true;
          continue;
        }
        const offline = unavailable.filter((name: string): boolean => !!name);
        this.state.error = offline.length ? `事项同步失败（${offline.join('、')}） · 请稍后刷新` : '';
      } finally {
        this.state.loading = false;
      }
    }
  }

  private async refreshComputer(computerId: string): Promise<string> {
    const connections = this.connectionsFor(computerId);
    const previous = this.snapshots.get(computerId)?.computer;
    if (previous && !connections.some((computer: Companion): boolean =>
      computer.address === previous.address && computer.token === previous.token)) this.snapshots.delete(computerId);
    for (const computer of connections) {
      try {
        const snapshot = await this.readSnapshot(computer);
        if (!this.host.computers().some((current: Companion): boolean =>
          computerGroupId(current) === computerId && current.address === computer.address && current.token === computer.token)) {
          continue;
        }
        this.snapshots.set(computerId, snapshot);
        return '';
      } catch (error) {
        if (error instanceof BridgeFailure && error.status === 401 &&
          previous?.address === computer.address && previous?.token === computer.token) this.snapshots.delete(computerId);
      }
    }
    return connections.length ? this.host.scheduleComputerName(connections[0]) : computerId;
  }

  private async readSnapshot(computer: Companion): Promise<TaskSnapshot> {
    const endpoint = this.host.scheduleEndpoint(computer);
    const tasks: TaskWireItem[] = [];
    let owners: Record<string, string[]> = {};
    let taskCommand = '';
    let cursor = '';
    let restarted = false;
    const cursors = new Set<string>();
    while (true) {
      let reply: BridgeReply;
      try {
        reply = await this.host.request('/tasks/sync', { taskCursor: cursor }, endpoint);
      } catch (error) {
        if ((error as Error).message !== 'tasks_snapshot_changed' || restarted) throw error as Error;
        restarted = true;
        cursor = '';
        tasks.length = 0;
        owners = {};
        cursors.clear();
        continue;
      }
      if (!reply.tasks || reply.error) throw new Error(reply.error ?? 'invalid_tasks_snapshot');
      tasks.push(...reply.tasks);
      const pageOwners = reply.ownersByCwd ?? {};
      for (const cwd of Object.keys(pageOwners)) owners[cwd] = pageOwners[cwd];
      taskCommand = reply.taskCommand ?? taskCommand;
      if (!reply.nextTaskCursor) return { computer: computer, tasks: tasks, owners: owners, taskCommand: taskCommand };
      if (cursors.has(reply.nextTaskCursor)) throw new Error('invalid_task_cursor');
      cursors.add(reply.nextTaskCursor);
      cursor = reply.nextTaskCursor;
    }
  }

  private publishTasks(): void {
    const tasks: ActionTaskItem[] = [];
    for (const group of this.targetComputers()) {
      const snapshot = this.snapshots.get(group.id);
      if (!snapshot) continue;
      const name = this.host.scheduleComputerName(snapshot.computer);
      for (const raw of snapshot.tasks) tasks.push(this.toActionTask(raw, group.id, name));
    }
    this.state.tasks = tasks;
    this.state.ownersList = this.ownersForWorkspace(this.state.draftComputerId, this.state.draftCwd);
  }

  openDraft(rawJson: string, cwd: string, sessionId: string): void {
    if (this.state.saving) return;
    const parsed = parseActionTaskDraft(rawJson);
    if (!parsed) return;
    const computerId = this.host.foregroundComputerId();
    const resolvedCwd = cwd || this.host.workspaceCwd();
    const sourceSessionId = sessionId || this.host.currentId();
    this.state.draftTitle = parsed.title;
    this.state.draftCwd = resolvedCwd;
    this.state.draftComputerId = computerId;
    this.state.draftComputerName = this.computerName(computerId);
    this.state.draftSessionId = sourceSessionId;
    this.state.draftKey = actionKey(['draft', computerId, resolvedCwd, sourceSessionId, rawJson]);
    this.state.draftItems = parsed.items;
    this.state.draftError = '';
    this.state.ownersList = this.ownersForWorkspace(computerId, resolvedCwd);
    this.state.draftVisible = true;
    if (!this.snapshots.has(computerId)) void this.syncAll();
  }

  openManualDraft(cwd: string): void {
    if (this.state.saving) return;
    const foreground = this.host.foregroundComputerId();
    const activeWorkspace = cwd || this.host.workspaceCwd();
    if (!foreground || !activeWorkspace) {
      this.state.notice = '请先进入要保存事项的工作区';
      return;
    }
    this.state.draftTitle = '新建行动事项';
    this.state.draftCwd = activeWorkspace;
    this.state.draftComputerId = foreground;
    this.state.draftComputerName = this.computerName(foreground);
    this.state.draftSessionId = this.host.currentId();
    this.state.draftKey = util.generateRandomUUID();
    this.state.draftItems = [{
      localId: this.state.draftKey,
      title: '',
      plan: '',
      owner: '我',
      quadrant: 'Q1',
      dueAt: '',
      remindAt: '',
      addToCalendar: true,
    }];
    this.state.draftError = '';
    this.state.ownersList = this.ownersForWorkspace(this.state.draftComputerId, this.state.draftCwd);
    this.state.draftVisible = true;
  }

  private computerName(computerId: string): string {
    const computer = this.connectionsFor(computerId)[0];
    return computer ? this.host.scheduleComputerName(computer) : '';
  }

  closeDraft(): void {
    if (this.state.saving) return;
    this.state.draftVisible = false;
    this.state.draftError = '';
  }

  addBlankDraftItem(): void {
    const next: ActionDraftItem = {
      localId: `draft-${Date.now()}-${this.state.draftItems.length + 1}`,
      title: '',
      plan: '',
      owner: '我',
      quadrant: 'Q2',
      dueAt: '',
      remindAt: '',
      addToCalendar: true,
    };
    this.state.draftItems = this.state.draftItems.concat([next]);
  }

  removeDraftItem(localId: string): void {
    this.state.draftItems = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.localId !== localId);
  }

  updateDraftItem(
    localId: string,
    updater: (item: ActionDraftItem) => ActionDraftItem
  ): void {
    this.state.draftItems = this.state.draftItems.map((item: ActionDraftItem): ActionDraftItem =>
      item.localId === localId ? updater(item) : item);
  }

  setDraftOwner(localId: string, owner: string): void {
    const trimmed = owner.trim() || '我';
    this.updateDraftItem(localId, (item: ActionDraftItem): ActionDraftItem => ({
      localId: item.localId,
      title: item.title,
      plan: item.plan,
      owner: trimmed,
      quadrant: item.quadrant,
      dueAt: item.dueAt,
      remindAt: item.remindAt,
      addToCalendar: isSelfOwner(trimmed),
    }));
  }

  async commitDraft(): Promise<void> {
    if (this.state.saving) return;
    if (this.pendingDraft()) {
      await this.retryPendingCommit(this.state.draftKey);
      return;
    }
    const valid = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.title.trim().length > 0);
    if (!valid.length || valid.length > 50) {
      this.state.draftError = '每次提交 1 至 50 条有标题的事项';
      return;
    }
    if (!this.state.draftCwd || !this.state.draftComputerId) {
      this.state.draftError = '未定位到事项所属电脑和工作区';
      return;
    }
    const submission: PendingTaskCommit = {
      computerId: this.state.draftComputerId,
      cwd: this.state.draftCwd,
      sessionId: this.state.draftSessionId,
      requestId: this.state.draftKey,
      items: valid.map((item: ActionDraftItem): TaskCommitItem => ({
        title: item.title.trim().slice(0, 120),
        plan: item.plan.trim().slice(0, 1000),
        owner: item.owner.trim().slice(0, 40) || '我',
        quadrant: item.quadrant,
        dueAt: item.dueAt.trim().slice(0, 40),
        remindAt: item.remindAt.trim().slice(0, 40),
        addToCalendar: item.addToCalendar,
      })),
    };
    this.state.saving = true;
    this.state.draftError = '';
    try {
      await this.savePending(this.pending.concat([submission]));
      await this.sendCommit(submission);
    } catch {
      this.state.draftError = '无法保存待确认提交，请重试';
    } finally {
      this.state.saving = false;
    }
  }

  pendingDraft(): boolean {
    return this.state.pendingCommit && this.pending.some((entry: PendingTaskCommit): boolean =>
      entry.requestId === this.state.draftKey);
  }

  async retryPendingCommit(requestId: string = ''): Promise<void> {
    if (this.state.saving) return;
    const submissions = this.pending.filter((entry: PendingTaskCommit): boolean => !requestId || entry.requestId === requestId);
    if (!submissions.length) return;
    this.state.saving = true;
    try {
      for (const submission of submissions) await this.sendCommit(submission);
    } finally {
      this.state.saving = false;
    }
  }

  private async savePending(next: PendingTaskCommit[]): Promise<void> {
    await this.host.saveSetting(PENDING_TASK_COMMIT, JSON.stringify(next));
    this.pending = next;
    this.state.pendingCommit = this.pending.length > 0;
  }

  private async clearPendingCommit(submission: PendingTaskCommit): Promise<void> {
    await this.savePending(this.pending.filter((entry: PendingTaskCommit): boolean =>
      entry.requestId !== submission.requestId));
  }

  private async sendCommit(submission: PendingTaskCommit): Promise<void> {
    let reply: BridgeReply;
    try {
      reply = await this.requestTask(submission.computerId, '/tasks/commit-v2', {
        cwd: submission.cwd,
        sourceSessionId: submission.sessionId,
        requestId: submission.requestId,
        items: submission.items,
      });
      if (!reply.tasks || reply.error) throw new Error(reply.error ?? 'invalid_tasks_response');
    } catch (error) {
      const code = (error as Error).message;
      const rejected = ['invalid_tasks', 'tasks_capacity', 'tasks_request_changed'].includes(code);
      const blocked = ['workspace_not_allowed', 'tasks_store_invalid', 'tasks_store_unavailable',
        'tasks_unsupported', 'not_found'].includes(code);
      if (rejected) await this.clearPendingCommit(submission).catch(() => {});
      const message = rejected || blocked ? this.taskError(code) : '提交结果待确认，可重试原请求';
      this.state.draftError = message;
      this.state.notice = message;
      return;
    }

    const rows = reply.tasks ?? [];
    let calendarIssue = '';
    const boardPending = reply.boardPending === true;
    for (const wire of rows) {
      if (!wire.addToCalendar || wire.calendarEventId) continue;
      const task = this.toActionTask(wire, submission.computerId, '');
      const issue = await this.exportCalendar(task);
      if (issue) calendarIssue = issue;
    }
    let localPending = false;
    try { await this.clearPendingCommit(submission); } catch { localPending = true; }
    if (this.state.draftKey === submission.requestId) this.state.draftVisible = false;
    this.state.notice = `已保存 ${reply.committedCount ?? rows.length} 条事项` +
      (boardPending ? ' · Markdown 看板待更新' : '') +
      (calendarIssue ? ` · ${calendarIssue}` : '') +
      (localPending ? ' · 本机回执待清理' : '');
    this.host.celebrate();
    await this.syncAll();
  }

  private taskError(code: string): string {
    switch (code) {
      case 'invalid_tasks': return '事项格式无效，请检查草案';
      case 'tasks_store_invalid': return '电脑上的事项文件无法解析，已暂停写入';
      case 'tasks_store_unavailable': return '无法读取电脑上的事项文件';
      case 'tasks_capacity': return '工作区事项已达上限，请清理旧事项后重试';
      case 'tasks_request_changed': return '该草案已有一次提交，请刷新看板查看';
      case 'not_found':
      case 'tasks_unsupported': return '请升级电脑端 Pi Go 以提交事项';
      case 'workspace_not_allowed': return '该电脑上的工作区尚未共享';
      default: return '事项操作失败，请刷新后重试';
    }
  }

  private async updateTask(item: ActionTaskItem, patch: TaskPatch): Promise<BridgeReply> {
    return this.requestTask(item.computerId, '/tasks/update', { cwd: item.cwd, id: item.id, patch: patch });
  }

  private async applyTaskUpdate(item: ActionTaskItem, patch: TaskPatch, notice: string = ''): Promise<void> {
    try {
      const result = await this.updateTask(item, patch);
      if (patch.status === 'done') this.host.celebrate();
      this.state.notice = result.boardPending ? '事项已保存 · Markdown 看板待更新' : notice;
      await this.syncAll();
    } catch (error) {
      this.state.notice = this.taskError((error as Error).message);
    }
  }

  async toggleDone(item: ActionTaskItem): Promise<void> {
    await this.applyTaskUpdate(item, { status: item.status === 'done' ? 'open' : 'done' });
  }

  async postponeTask(item: ActionTaskItem, days: number): Promise<void> {
    const nextDue = shiftDueDate(item.dueAt, days);
    await this.applyTaskUpdate(item, { dueAt: nextDue }, `已延期至 ${nextDue}`);
  }

  async updateQuadrant(item: ActionTaskItem, quadrant: ActionQuadrant): Promise<void> {
    await this.applyTaskUpdate(item, { quadrant: quadrant });
  }

  private async exportCalendar(item: ActionTaskItem): Promise<string> {
    const key = this.calendarKey(item.computerId, item.cwd, item.id);
    if (this.syncingCalendars.has(key)) return '日历正在同步';
    this.syncingCalendars.add(key);
    try {
      let eventId = this.host.readSetting(key);
      if (!eventId) {
        const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
        if (!context) return '无法连接系统日历';
        const result = await addTaskToHarmonyCalendar(context, item, key);
        if (!result.ok) return result.error;
        eventId = result.eventId;
        await this.host.saveSetting(key, eventId);
      }
      if (!item.calendarSynced) {
        const reply = await this.updateTask(item, { addToCalendar: true, calendarSynced: true });
        if (!reply.task?.calendarSynced) return '日历已写入 · 电脑待确认';
        if (reply.boardPending) return '日历已写入 · Markdown 看板待更新';
      }
      return '';
    } catch {
      return '日历同步待确认，可从事项重试';
    } finally {
      this.syncingCalendars.delete(key);
    }
  }

  async syncSingleToCalendar(item: ActionTaskItem): Promise<void> {
    const issue = await this.exportCalendar(item);
    this.state.notice = issue || '本机日历已确认';
    await this.syncAll();
  }

  async deleteTask(item: ActionTaskItem): Promise<void> {
    try {
      const result = await this.requestTask(item.computerId, '/tasks/delete', { cwd: item.cwd, id: item.id });
      this.state.notice = result.boardPending ? '事项已删除 · Markdown 看板待更新' : '';
      await this.syncAll();
    } catch (error) {
      this.state.notice = this.taskError((error as Error).message);
    }
  }

  async followUp(item: ActionTaskItem): Promise<void> {
    const computer = this.connectionsFor(item.computerId)[0];
    const planLine = item.plan ? `\n行动计划：${item.plan}` : '';
    const taskCommand = this.snapshots.get(item.computerId)?.taskCommand || 'pigo-task';
    const prompt = `请跟进事项「${item.title}」（${item.quadrant}，责任人：${item.owner}，闭环时间：${item.dueAt || '待定'}）。${planLine}\n请帮我梳理当前卡点或准备催办话术。确认闭环后，从当前工作区运行 ${taskCommand} done ${item.id}。`;
    if (!computer || !await this.host.openFollowUpSession(computer, item.cwd, prompt)) {
      this.state.notice = '暂时无法在事项所属电脑上打开会话';
    }
  }
}
