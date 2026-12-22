import { usageStats } from './UsageStats';
import type { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import type { UIContext } from '@kit.ArkUI';
import { validCompanion } from '../CompanionCheck';
import { computerGroupId } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import {
  aiTaskDecomposeSystemPrompt,
  findTaskDraftBlock,
  formatLocalDateTime,
  isSelfOwner,
  parseActionTaskDraft,
  parseDueTimestamp,
  shiftDueDate,
} from '../ActionTasks';
import type { ActionDraftItem, ActionQuadrant, ActionTaskItem } from '../ActionTasks';
import { overdueToday, planToday } from '../TodayAgenda';
import { readTodayAgenda, syncTaskCalendar } from '../CalendarSync';
import { buildPendingTaskFollowUpPrompt, isPendingDecisionPlan } from '../DecisionCards';
import type { WidgetTaskToggle } from '../InboxWidget';
import { aiQuickChat, aiQuickErrorText } from './AiQuickClient';

const LOCAL_TASKS_KEY = 'action_tasks_local_v1';
const LOCAL_OWNERS_KEY = 'action_owners_local_v1';
const TASK_LIMIT = 500;

const QUADRANT_ORDER: Record<string, number> = {
  'Q1': 0,
  'Q2': 1,
  'Q3': 2,
  'Q4': 3,
};

export interface ActionTaskHost {
  computers: () => Companion[];
  foregroundComputerId: () => string;
  workspaceCwd: () => string;
  currentId: () => string;
  readSetting: (key: string) => string;
  saveSetting: (key: string, value: string) => Promise<void>;
  scheduleComputerName: (computer: Companion) => string;
  getUIContext: () => UIContext;
  openFollowUpSession: (computer: Companion, cwd: string, prompt: string) => Promise<boolean>;
  celebrate: () => void;
  publishWidgets?: () => void;
}

// ForEach retains the row by localId. Keep the same observed object for the
// lifetime of the draft so the editor and its picker always see the same fields.
@ObservedV2
class EditableDraftItem implements ActionDraftItem {
  readonly localId: string;
  @Trace title: string = '';
  @Trace plan: string = '';
  @Trace owner: string = '';
  @Trace quadrant: ActionQuadrant = 'Q2';
  @Trace dueAt: string = '';
  @Trace remindAt: string = '';
  @Trace addToCalendar: boolean = false;

  constructor(item: ActionDraftItem) {
    this.localId = item.localId;
    this.update(item);
  }

  update(item: ActionDraftItem): void {
    this.title = item.title;
    this.plan = item.plan;
    this.owner = item.owner;
    this.quadrant = item.quadrant;
    this.dueAt = item.dueAt;
    this.remindAt = item.remindAt;
    this.addToCalendar = item.addToCalendar;
  }
}

@ObservedV2
export class ActionTaskState {
  @Trace tasks: ActionTaskItem[] = [];
  @Trace saving: boolean = false;
  @Trace arranging: boolean = false;
  @Trace error: string = '';
  @Trace notice: string = '';
  @Trace undoTaskId: string = '';
  @Trace locateTaskId: string = '';
  @Trace recentlyDoneIds: string[] = [];
  @Trace postCommitBanner: string = '';
  @Trace boardView: string = 'time';
  @Trace boardNow: number = Date.now();
  @Trace quickEntry: boolean = false;
  @Trace editDate: boolean = false;
  @Trace showCompleted: boolean = false;
  @Trace draftVisible: boolean = false;
  @Trace draftTitle: string = '';
  @Trace draftCwd: string = '';
  @Trace draftComputerId: string = '';
  @Trace draftComputerName: string = '';
  @Trace draftSessionId: string = '';
  @Trace draftKey: string = '';
  @Trace editingTaskId: string = '';
  @Trace draftItems: EditableDraftItem[] = [];
  @Trace pendingCommit: boolean = false;
  @Trace draftError: string = '';
  @Trace ownersList: string[] = ['我'];
  @Trace aiSentence: string = '';
  @Trace aiDecomposing: boolean = false;
  @Trace aiError: string = '';
  @Trace aiNotice: string = '';
}

export class ActionTaskController {
  readonly state: ActionTaskState = new ActionTaskState();
  private readonly host: ActionTaskHost;
  private editingTask?: ActionTaskItem;
  private owners: string[] = ['我'];
  private localLoaded: boolean = false;

  constructor(host: ActionTaskHost) {
    this.host = host;
  }

  restorePending(): void {
    this.loadLocal();
    this.host.publishWidgets?.();
  }

  // An empty list is authoritative too, including after deleting the last task.
  private loadLocal(): void {
    if (this.localLoaded) return;
    this.localLoaded = true;
    try {
      const rawTasks = this.host.readSetting(LOCAL_TASKS_KEY);
      if (rawTasks) {
        const parsed = JSON.parse(rawTasks) as ActionTaskItem[];
        if (!Array.isArray(parsed) || parsed.some((t: ActionTaskItem): boolean => !t || !t.id || !t.title)) {
          throw new Error('invalid_local_tasks');
        }
        this.state.tasks = this.sortTasks(parsed);
      }
    } catch {
      this.localLoaded = false;
      this.state.error = '本机待办读取失败，已暂停写入以保护原数据';
      return;
    }
    try {
      const view = this.host.readSetting('action_board_view');
      if (view === 'owner' || view === 'quadrant') this.state.boardView = view;
      const rawOwners = this.host.readSetting(LOCAL_OWNERS_KEY);
      if (rawOwners) {
        const parsed = JSON.parse(rawOwners) as string[];
        if (Array.isArray(parsed)) {
          this.mergeOwners(parsed);
        }
      }
    } catch {
      this.owners = ['我'];
    }
    this.state.error = '';
    this.state.ownersList = [...this.owners];
  }

  private async persistTasks(next: ActionTaskItem[]): Promise<void> {
    if (!this.localLoaded) throw new Error('local_tasks_unavailable');
    const previous = this.state.tasks;
    this.state.tasks = this.sortTasks(next);
    const pending = this.state.tasks;
    try {
      await this.host.saveSetting(LOCAL_TASKS_KEY, JSON.stringify(pending));
      if (this.state.tasks === pending) this.state.error = '';
    } catch (error) {
      if (this.state.tasks === pending) {
        this.state.tasks = previous;
        this.state.error = '本机保存失败，请重试';
      }
      throw error as Error;
    }
    this.host.publishWidgets?.();
  }

  // All mutations replace the changed rows. Commit their IDs before touching
  // CalendarKit so a failed local save cannot leave an untracked new event.
  private async saveWithCalendar(next: ActionTaskItem[]): Promise<string> {
    const previous = new Set<ActionTaskItem>(this.state.tasks);
    const changes = next.filter((task: ActionTaskItem): boolean => task.addToCalendar && !previous.has(task));
    for (const task of changes) task.calendarSynced = false;
    await this.persistTasks(next);
    if (!changes.length) return '';
    const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    let error = '';
    let saved = false;
    for (const task of changes) {
      if (!this.state.tasks.includes(task)) continue;
      if (!context) {
        error = '无法连接系统日历';
        break;
      }
      const result = await syncTaskCalendar(context, task);
      // Never apply a late reply to a newer edit or resurrect a deleted row.
      if (!this.state.tasks.includes(task)) continue;
      if (result.ok) {
        task.calendarEventId = result.eventId;
        task.calendarSynced = true;
        saved = true;
      } else if (!error) {
        error = result.error;
      }
    }
    if (saved) {
      try {
        await this.persistTasks(this.state.tasks);
      } catch {
        for (const task of changes) task.calendarSynced = false;
        error = '日程已写入，同步状态保存失败，请重新保存待办';
      }
    }
    if (error) this.state.error = error;
    return error;
  }

  // Keep the local link intact on permission or deletion errors so the user
  // can retry without having to find the event manually.
  private async unlinkCalendar(task: ActionTaskItem): Promise<string> {
    if (!task.addToCalendar && !task.calendarEventId) return '';
    const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) return '无法连接系统日历';
    // Persist the pending state first. If the final local save fails after
    // removal, the old row must not claim its calendar link is still valid.
    if (task.calendarSynced) {
      task.calendarSynced = false;
      try {
        await this.persistTasks(this.state.tasks);
      } catch {
        task.calendarSynced = true;
        return '本机保存失败，请重试';
      }
    }
    const result = await syncTaskCalendar(context, task, true);
    return result.error;
  }

  openTaskById(taskId: string): boolean {
    this.loadLocal();
    if (!taskId) return false;
    const item = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === taskId);
    if (!item) return false;
    this.openTaskEditor(item);
    return true;
  }

  async applyWidgetToggles(toggles: WidgetTaskToggle[]): Promise<boolean> {
    this.loadLocal();
    if (!toggles.length) return false;
    const toggleMap = new Map<string, WidgetTaskToggle>();
    for (const toggle of toggles) {
      if (toggle && toggle.taskId) toggleMap.set(toggle.taskId, toggle);
    }
    if (toggleMap.size === 0) return false;
    let changed = false;
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
      const toggle = toggleMap.get(t.id);
      if (!toggle || toggle.toggledAt < t.updatedAt) return t;
      const nextStatus = toggle.done ? 'done' : 'open';
      if (t.status === nextStatus) return t;
      changed = true;
      const ts = toggle.toggledAt || Date.now();
      return {
        id: t.id,
        title: t.title,
        plan: t.plan,
        owner: t.owner,
        quadrant: t.quadrant,
        dueAt: t.dueAt,
        remindAt: t.remindAt,
        addToCalendar: t.addToCalendar,
        calendarEventId: t.calendarEventId,
        calendarSynced: t.calendarSynced,
        status: nextStatus,
        sourceSessionId: t.sourceSessionId,
        cwd: t.cwd,
        createdAt: t.createdAt,
        updatedAt: ts,
        completedAt: nextStatus === 'done' ? ts : 0,
        computerId: t.computerId,
        computerName: t.computerName,
      };
    });
    if (!changed) {
      this.host.publishWidgets?.();
      return false;
    }
    await this.saveWithCalendar(next);
    return true;
  }

  private async persistOwners(): Promise<void> {
    this.state.ownersList = [...this.owners];
    await this.host.saveSetting(LOCAL_OWNERS_KEY, JSON.stringify(this.owners));
  }

  private mergeOwners(incoming: string[]): boolean {
    let changed = false;
    if (!this.owners.includes('我')) {
      this.owners.unshift('我');
      changed = true;
    }
    for (const raw of incoming) {
      const name = typeof raw === 'string' ? raw.trim().slice(0, 40) : '';
      if (name && !this.owners.includes(name)) {
        this.owners.push(name);
        changed = true;
      }
      if (this.owners.length >= 64) break;
    }
    return changed;
  }

  private sortTasks(items: ActionTaskItem[]): ActionTaskItem[] {
    return [...items].sort((a: ActionTaskItem, b: ActionTaskItem): number => {
      const doneDiff = (a.status === 'done' ? 1 : 0) - (b.status === 'done' ? 1 : 0);
      if (doneDiff !== 0) return doneDiff;
      const qDiff = (QUADRANT_ORDER[a.quadrant] ?? 9) - (QUADRANT_ORDER[b.quadrant] ?? 9);
      if (qDiff !== 0) return qDiff;
      const dueA = a.dueAt || '9999-12-31';
      const dueB = b.dueAt || '9999-12-31';
      if (dueA !== dueB) return dueA.localeCompare(dueB);
      return (b.updatedAt || 0) - (a.updatedAt || 0);
    });
  }

  private computerName(computerId: string): string {
    if (!computerId) return '';
    const computer = this.host.computers().find((c: Companion): boolean =>
      validCompanion(c) && computerGroupId(c) === computerId);
    return computer ? this.host.scheduleComputerName(computer) : '';
  }

  // Historical imports can repeat the same task ID. Use one row per identity
  // without rewriting local storage or merging unrelated tasks with equal titles.
  boardTasks(): ActionTaskItem[] {
    const unique = new Map<string, ActionTaskItem>();
    for (const task of this.state.tasks) {
      const prior = unique.get(task.id);
      if (!prior || task.updatedAt > prior.updatedAt) unique.set(task.id, task);
    }
    return Array.from(unique.values());
  }

  openTaskCount(): number {
    return this.boardTasks().filter((t: ActionTaskItem): boolean => t.status !== 'done').length;
  }

  pendingDraft(): boolean {
    return false;
  }

  openDraft(rawJson: string, cwd: string, sessionId: string): void {
    this.loadLocal();
    if (this.state.saving) return;
    const parsed = parseActionTaskDraft(rawJson);
    if (!parsed) return;
    const computerId = this.host.foregroundComputerId();
    const resolvedCwd = cwd || this.host.workspaceCwd();
    this.state.quickEntry = false;
    this.state.draftTitle = parsed.title;
    this.state.draftCwd = resolvedCwd;
    this.state.draftComputerId = computerId;
    this.state.draftComputerName = this.computerName(computerId);
    this.state.draftSessionId = sessionId || this.host.currentId();
    this.state.draftKey = util.generateRandomUUID();
    this.state.editingTaskId = '';
    this.editingTask = undefined;
    this.state.draftItems = parsed.items.map((item: ActionDraftItem) => new EditableDraftItem(item));
    this.state.draftError = '';
    this.state.aiSentence = '';
    this.state.aiDecomposing = false;
    this.state.aiError = '';
    this.state.aiNotice = '';
    this.state.ownersList = [...this.owners];
    this.state.draftVisible = true;
  }

  async selectBoardView(view: string): Promise<void> {
    this.state.boardView = view;
    try {
      await this.host.saveSetting('action_board_view', view);
    } catch {
      this.state.error = '无法记住视图偏好';
    }
  }

  openQuickDraft(cwd: string): void {
    if (this.state.saving) return;
    this.openManualDraft(cwd);
    this.state.draftTitle = '新建待办';
    this.state.quickEntry = true;
    this.addBlankDraftItem();
  }

  openManualDraft(cwd: string): void {
    this.loadLocal();
    if (this.state.saving) return;
    const computerId = this.host.foregroundComputerId();
    const activeWorkspace = cwd || this.host.workspaceCwd();
    this.state.quickEntry = false;
    this.state.draftTitle = '新建行动事项';
    this.state.draftCwd = activeWorkspace;
    this.state.draftComputerId = computerId;
    this.state.draftComputerName = this.computerName(computerId);
    this.state.draftSessionId = this.host.currentId();
    this.state.draftKey = util.generateRandomUUID();
    this.state.editingTaskId = '';
    this.editingTask = undefined;
    // 新建草案默认空列表：AI 拆解从 #1 开始编号；手填点右上角「+ 新增」。
    this.state.draftItems = [];
    this.state.draftError = '';
    this.state.aiSentence = '';
    this.state.aiDecomposing = false;
    this.state.aiError = '';
    this.state.aiNotice = '';
    this.state.ownersList = [...this.owners];
    this.state.draftVisible = true;
  }

  openTaskEditor(item: ActionTaskItem, editDate: boolean = false): void {
    this.loadLocal();
    if (this.state.saving) return;
    this.state.quickEntry = false;
    this.state.editDate = editDate;
    this.editingTask = item;
    this.state.editingTaskId = item.id;
    this.state.draftTitle = '事项详情与编辑';
    this.state.draftCwd = item.cwd;
    this.state.draftComputerId = item.computerId;
    this.state.draftComputerName = item.computerName || this.computerName(item.computerId);
    this.state.draftSessionId = item.sourceSessionId;
    this.state.draftKey = `edit:${item.id}`;
    this.state.draftItems = [new EditableDraftItem({
      localId: item.id,
      title: item.title,
      plan: item.plan,
      owner: item.owner,
      quadrant: item.quadrant,
      dueAt: item.dueAt,
      remindAt: item.remindAt,
      addToCalendar: item.addToCalendar,
    })];
    this.state.draftError = '';
    this.state.aiSentence = '';
    this.state.aiDecomposing = false;
    this.state.aiError = '';
    this.state.aiNotice = '';
    this.state.ownersList = [...this.owners];
    this.state.draftVisible = true;
  }

  closeDraft(): void {
    if (this.state.saving) return;
    this.state.draftVisible = false;
    this.state.editingTaskId = '';
    this.editingTask = undefined;
    this.state.draftError = '';
    this.state.aiDecomposing = false;
    this.state.aiError = '';
    this.state.aiNotice = '';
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
    this.state.draftItems = this.state.draftItems.concat([new EditableDraftItem(next)]);
  }

  removeDraftItem(localId: string): void {
    this.state.draftItems = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.localId !== localId);
  }

  updateDraftItem(localId: string, updater: (item: ActionDraftItem) => ActionDraftItem): void {
    const item = this.state.draftItems.find((draft: EditableDraftItem): boolean => draft.localId === localId);
    if (item) item.update(updater(item));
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

  // 「一句话 AI 拆解」：手机直连大模型，把 aiSentence 拆成 pigo-tasks 草案，
  // 去重后追加到当前草案列表；失败只写 aiError，不动已有条目。
  async decomposeDraft(): Promise<void> {
    this.loadLocal();
    if (this.state.saving || this.state.aiDecomposing) return;
    if (this.state.editingTaskId) return;
    const sentence = this.state.aiSentence.trim().slice(0, 2000);
    if (!sentence) {
      this.state.aiError = '请先输入一句话再拆解';
      return;
    }
    this.state.aiDecomposing = true;
    this.state.aiError = '';
    this.state.aiNotice = '';
    try {
      const reply = await aiQuickChat(aiTaskDecomposeSystemPrompt(), sentence);
      const blockText = findTaskDraftBlock(reply);
      const parsed = parseActionTaskDraft(blockText || reply);
      if (!parsed) {
        this.state.aiError = 'AI 返回格式异常，可直接手填或重试';
        return;
      }
      const existing = new Set<string>();
      for (const item of this.state.draftItems) {
        existing.add(item.title.trim());
      }
      const stamp = Date.now();
      const additions: EditableDraftItem[] = [];
      for (let i = 0; i < parsed.items.length && additions.length < 50; i++) {
        const item = parsed.items[i];
        const title = item.title.trim();
        if (!title || existing.has(title)) continue;
        existing.add(title);
        additions.push(new EditableDraftItem({
          localId: `ai-${stamp}-${additions.length + 1}`,
          title: item.title,
          plan: item.plan,
          owner: item.owner,
          quadrant: item.quadrant,
          dueAt: item.dueAt,
          remindAt: item.remindAt,
          addToCalendar: item.addToCalendar,
        }));
      }
      if (!additions.length) {
        this.state.aiError = 'AI 拆出的内容与已有条目重复';
        return;
      }
      let ownersChanged = false;
      for (const addition of additions) {
        if (this.mergeOwners([addition.owner])) ownersChanged = true;
      }
      if (ownersChanged) await this.persistOwners().catch(() => {});
      this.state.draftItems = this.state.draftItems.concat(additions);
      usageStats.record('decompose');
      this.state.aiSentence = '';
      this.state.aiNotice = `AI 拆出 ${additions.length} 条，点选修改后确认落盘`;
    } catch (error) {
      this.state.aiError = aiQuickErrorText(error as Error);
    } finally {
      this.state.aiDecomposing = false;
    }
  }

  async commitDraft(): Promise<void> {
    this.loadLocal();
    if (this.state.saving) return;
    if (this.state.draftItems.some((item: ActionDraftItem): boolean =>
      !!item.title.trim() && !!item.dueAt.trim() && parseDueTimestamp(item.dueAt) <= 0)) {
      this.state.draftError = '请输入有效的截止日期，如 2026-12-25 或 2026-12-25 08:00';
      return;
    }
    if (this.state.editingTaskId && this.editingTask) {
      await this.saveEditedTask();
      return;
    }
    const valid = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.title.trim().length > 0);
    if (!valid.length || valid.length > 50) {
      this.state.draftError = '请至少填写 1 条事项标题';
      return;
    }

    if (!this.localLoaded) {
      this.state.draftError = this.state.error;
      return;
    }
    if (this.state.tasks.length + valid.length > TASK_LIMIT) {
      this.state.draftError = `本机最多保存 ${TASK_LIMIT} 条事项，请先清理已完成的事项`;
      return;
    }

    this.state.saving = true;
    this.state.draftError = '';
    try {
      const now = Date.now();
      const created: ActionTaskItem[] = [];
      let ownersChanged = false;
      for (const item of valid) {
        const owner = item.owner.trim().slice(0, 40) || '我';
        if (this.mergeOwners([owner])) ownersChanged = true;
        const task: ActionTaskItem = {
          id: util.generateRandomUUID().replace(/-/g, '').slice(0, 16),
          title: item.title.trim().slice(0, 120),
          plan: item.plan.trim().slice(0, 1000),
          owner: owner,
          quadrant: item.quadrant,
          dueAt: item.dueAt.trim().slice(0, 40),
          remindAt: item.remindAt.trim().slice(0, 40),
          addToCalendar: item.addToCalendar && item.dueAt.trim().length > 0,
          calendarEventId: '',
          calendarSynced: false,
          status: 'open',
          sourceSessionId: this.state.draftSessionId,
          cwd: this.state.draftCwd,
          createdAt: now,
          updatedAt: now,
          completedAt: 0,
          computerId: this.state.draftComputerId,
          computerName: this.state.draftComputerName,
        };
        created.push(task);
      }

      if (ownersChanged) await this.persistOwners();
      const calendarError = await this.saveWithCalendar(created.concat(this.state.tasks));
      usageStats.record('create');
      const calendarSynced = created.filter((task: ActionTaskItem): boolean => task.calendarSynced).length;

      this.state.draftVisible = false;
      this.clearNotice();
      this.state.locateTaskId = created.length === 1 ? created[0].id : '';
      this.state.postCommitBanner = created.length === 1 && !created[0].dueAt
        ? '已加入未排期' : `已保存 ${created.length} 条待办`;
      this.state.notice = calendarError ? `已保存 ${created.length} 条事项（${calendarError}）` :
        (calendarSynced > 0 ? `已保存 ${created.length} 条事项，并写入 ${calendarSynced} 条系统日程` :
          this.state.postCommitBanner);
      this.host.celebrate();
    } catch {
      this.state.draftError = '本机保存失败，请重试';
    } finally {
      this.state.saving = false;
    }
  }

  private async saveEditedTask(): Promise<void> {
    const target = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === this.state.editingTaskId);
    const edited = this.state.draftItems[0];
    if (!target || !edited || !edited.title.trim()) {
      this.state.draftError = '请填写事项标题';
      return;
    }
    this.state.saving = true;
    this.state.draftError = '';
    try {
      const owner = edited.owner.trim().slice(0, 40) || '我';
      if (this.mergeOwners([owner])) await this.persistOwners();
      const updated: ActionTaskItem = {
        id: target.id,
        title: edited.title.trim().slice(0, 120),
        plan: edited.plan.trim().slice(0, 1000),
        owner: owner,
        quadrant: edited.quadrant,
        dueAt: edited.dueAt.trim().slice(0, 40),
        remindAt: edited.dueAt.trim() === target.dueAt ? edited.remindAt.trim().slice(0, 40) : '',
        addToCalendar: edited.addToCalendar && edited.dueAt.trim().length > 0,
        calendarEventId: target.calendarEventId,
        calendarSynced: target.calendarSynced,
        status: target.status,
        sourceSessionId: target.sourceSessionId,
        cwd: target.cwd,
        createdAt: target.createdAt,
        updatedAt: Date.now(),
        completedAt: target.completedAt,
        computerId: target.computerId,
        computerName: target.computerName,
      };
      if (!updated.addToCalendar) {
        const error = await this.unlinkCalendar(target);
        if (error) {
          this.state.draftError = error;
          return;
        }
        updated.calendarEventId = '';
        updated.calendarSynced = false;
      }
      const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem =>
        t.id === target.id ? updated : t);
      const calendarError = await this.saveWithCalendar(next);
      this.state.draftVisible = false;
      this.state.editingTaskId = '';
      this.editingTask = undefined;
      this.clearNotice();
      this.state.notice = calendarError ? `已保存事项修改（${calendarError}）` : '已保存事项修改';
    } catch {
      this.state.draftError = '保存失败，请重试';
    } finally {
      this.state.saving = false;
    }
  }

  async followUpEditingTask(): Promise<void> {
    const target = this.editingTask;
    if (!target || this.state.saving) return;
    this.state.draftVisible = false;
    this.state.editingTaskId = '';
    this.editingTask = undefined;
    await this.followUp(target);
  }

  async postponeEditingTask(days: number): Promise<void> {
    const target = this.editingTask;
    const edited = this.state.draftItems[0];
    if (!target || !edited || this.state.saving) return;
    const nextDue = shiftDueDate(edited.dueAt, days);
    this.updateDraftItem(edited.localId, (cur: ActionDraftItem): ActionDraftItem => ({
      localId: cur.localId,
      title: cur.title,
      plan: cur.plan,
      owner: cur.owner,
      quadrant: cur.quadrant,
      dueAt: nextDue,
      remindAt: cur.remindAt,
      addToCalendar: cur.addToCalendar,
    }));
  }

  async deleteEditingTask(): Promise<void> {
    const target = this.editingTask;
    if (!target || this.state.saving) return;
    this.state.saving = true;
    try {
      await this.deleteTask(target);
      this.state.draftVisible = false;
      this.state.editingTaskId = '';
      this.editingTask = undefined;
      this.clearNotice();
      this.state.notice = '已删除事项';
    } catch (error) {
      this.state.draftError = error instanceof Error ? error.message : '删除失败，请重试';
    } finally {
      this.state.saving = false;
    }
  }

  clearNotice(): void {
    this.state.notice = '';
    this.state.locateTaskId = '';
    this.state.undoTaskId = '';
  }

  clearRecentlyDone(): void {
    if (this.state.recentlyDoneIds.length > 0) {
      this.state.recentlyDoneIds = [];
    }
  }

  async undoLastDone(): Promise<void> {
    const taskId = this.state.undoTaskId;
    if (!taskId) return;
    const current = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === taskId);
    this.clearNotice();
    if (!current || current.status !== 'done') return;
    await this.toggleDone(current);
  }

  async toggleDone(item: ActionTaskItem): Promise<void> {
    this.loadLocal();
    const current = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === item.id);
    if (!current) return;
    const now = Date.now();
    const nextStatus = current.status === 'done' ? 'open' : 'done';
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
      if (t.id !== current.id) return t;
      return {
        id: t.id,
        title: t.title,
        plan: t.plan,
        owner: t.owner,
        quadrant: t.quadrant,
        dueAt: t.dueAt,
        remindAt: t.remindAt,
        addToCalendar: t.addToCalendar,
        calendarEventId: t.calendarEventId,
        calendarSynced: t.calendarSynced,
        status: nextStatus,
        sourceSessionId: t.sourceSessionId,
        cwd: t.cwd,
        createdAt: t.createdAt,
        updatedAt: now,
        completedAt: nextStatus === 'done' ? now : 0,
        computerId: t.computerId,
        computerName: t.computerName,
      };
    });
    if (nextStatus === 'done' && !this.state.recentlyDoneIds.includes(current.id)) {
      this.state.recentlyDoneIds = this.state.recentlyDoneIds.concat([current.id]);
    }
    try {
      await this.saveWithCalendar(next);
    } catch {
      this.state.recentlyDoneIds = this.state.recentlyDoneIds.filter((id: string): boolean => id !== current.id);
      return;
    }
    if (nextStatus === 'done') {
      usageStats.record('done');
      this.clearNotice();
      this.state.undoTaskId = current.id;
      this.state.notice = `已闭环「${current.title}」`;
      this.host.celebrate();
    } else {
      if (this.state.recentlyDoneIds.includes(current.id)) {
        this.state.recentlyDoneIds = this.state.recentlyDoneIds.filter((id: string): boolean => id !== current.id);
      }
      if (this.state.undoTaskId === current.id) {
        this.clearNotice();
      }
    }
  }

  private rescheduled(t: ActionTaskItem, nextDue: string, now: number): ActionTaskItem {
    return {
      id: t.id,
      title: t.title,
      plan: t.plan,
      owner: t.owner,
      quadrant: t.quadrant,
      dueAt: nextDue,
      remindAt: '',
      addToCalendar: t.addToCalendar,
      calendarEventId: t.calendarEventId,
      calendarSynced: t.calendarSynced,
      status: t.status,
      sourceSessionId: t.sourceSessionId,
      cwd: t.cwd,
      createdAt: t.createdAt,
      updatedAt: now,
      completedAt: t.completedAt,
      computerId: t.computerId,
      computerName: t.computerName,
    };
  }

  async arrangeToday(taskId: string = ''): Promise<void> {
    this.loadLocal();
    if (!this.localLoaded || this.state.arranging || this.state.saving || this.state.draftVisible) return;
    const started = Date.now();
    const targets = overdueToday(this.boardTasks(), started).filter((t: ActionTaskItem): boolean =>
      !taskId || t.id === taskId);
    if (!targets.length) return;
    this.state.arranging = true;
    this.state.saving = true;
    this.clearNotice();
    this.state.error = '';
    try {
      const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (!context) throw new Error('无法连接系统日历');
      const busy = await readTodayAgenda(context, started);
      const now = Date.now();
      if (now >= new Date(started).setHours(24, 0, 0, 0) || now < started) {
        throw new Error('日期已变化，请重新安排');
      }
      const tasks = this.boardTasks();
      const pending = targets.filter((t: ActionTaskItem): boolean => tasks.includes(t));
      if (!pending.length) return;
      const slots = planToday(tasks, pending.length, busy, now);
      if (!slots.length) {
        this.state.error = '今天已没有可提醒的时间，已保留原日期';
        return;
      }
      const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
        const index = pending.indexOf(t);
        if (index < 0) return t;
        const slot = slots[index];
        const updated = this.rescheduled(t, formatLocalDateTime(new Date(slot.end)), now);
        updated.addToCalendar = true;
        updated.remindAt = formatLocalDateTime(new Date(slot.start));
        return updated;
      });
      await this.saveWithCalendar(next);
      this.state.boardNow = Date.now();
    } catch (e) {
      this.state.error = this.state.error || (e instanceof Error ? e.message : '读取日历失败，未修改待办');
    } finally {
      this.state.saving = false;
      this.state.arranging = false;
    }
  }

  async postponeTask(item: ActionTaskItem, days: number): Promise<void> {
    const current = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === item.id);
    if (!current) return;
    const nextDue = shiftDueDate(current.dueAt, days);
    const now = Date.now();
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem =>
      t.id === item.id ? this.rescheduled(t, nextDue, now) : t);
    await this.saveWithCalendar(next);
    this.clearNotice();
    this.state.notice = `已延期至 ${nextDue}`;
  }

  async updateQuadrant(item: ActionTaskItem, quadrant: ActionQuadrant): Promise<void> {
    const now = Date.now();
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
      if (t.id !== item.id) return t;
      return {
        id: t.id,
        title: t.title,
        plan: t.plan,
        owner: t.owner,
        quadrant: quadrant,
        dueAt: t.dueAt,
        remindAt: t.remindAt,
        addToCalendar: t.addToCalendar,
        calendarEventId: t.calendarEventId,
        calendarSynced: t.calendarSynced,
        status: t.status,
        sourceSessionId: t.sourceSessionId,
        cwd: t.cwd,
        createdAt: t.createdAt,
        updatedAt: now,
        completedAt: t.completedAt,
        computerId: t.computerId,
        computerName: t.computerName,
      };
    });
    await this.saveWithCalendar(next);
  }

  async syncSingleToCalendar(item: ActionTaskItem): Promise<void> {
    const current = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === item.id);
    if (!current || parseDueTimestamp(current.dueAt) <= 0) {
      this.state.notice = '请先设置有效的截止日期';
      return;
    }
    const now = Date.now();
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
      if (t.id !== item.id) return t;
      return {
        id: t.id,
        title: t.title,
        plan: t.plan,
        owner: t.owner,
        quadrant: t.quadrant,
        dueAt: t.dueAt,
        remindAt: t.remindAt,
        addToCalendar: true,
        calendarEventId: t.calendarEventId,
        calendarSynced: false,
        status: t.status,
        sourceSessionId: t.sourceSessionId,
        cwd: t.cwd,
        createdAt: t.createdAt,
        updatedAt: now,
        completedAt: t.completedAt,
        computerId: t.computerId,
        computerName: t.computerName,
      };
    });
    const error = await this.saveWithCalendar(next);
    this.clearNotice();
    this.state.notice = error || '已写入系统日历';
  }

  async deleteTask(item: ActionTaskItem): Promise<void> {
    const current = this.state.tasks.find((t: ActionTaskItem): boolean => t.id === item.id);
    if (!current) return;
    const error = await this.unlinkCalendar(current);
    if (error) throw new Error(error);
    const next = this.state.tasks.filter((t: ActionTaskItem): boolean => t.id !== item.id);
    if (this.state.recentlyDoneIds.includes(item.id)) {
      this.state.recentlyDoneIds = this.state.recentlyDoneIds.filter((id: string): boolean => id !== item.id);
    }
    if (this.state.undoTaskId === item.id) {
      this.clearNotice();
    }
    await this.persistTasks(next);
  }

  async followUp(item: ActionTaskItem): Promise<void> {
    const cwd = item.cwd || this.host.workspaceCwd();
    const cid = item.computerId || this.host.foregroundComputerId();
    const computer = this.host.computers().find((c: Companion): boolean =>
      validCompanion(c) && computerGroupId(c) === cid);
    if (!cwd || !computer) {
      this.clearNotice();
      this.state.notice = '请先连接电脑并打开工作区后再进会话跟进';
      return;
    }
    const planLine = item.plan ? `\n行动计划：${item.plan}` : '';
    const prompt = isPendingDecisionPlan(item.plan)
      ? buildPendingTaskFollowUpPrompt(item.title, item.quadrant, item.owner, item.dueAt, item.plan)
      : `请跟进事项「${item.title}」（${item.quadrant}，责任人：${item.owner}，闭环时间：${item.dueAt || '待定'}）。${planLine}\n请帮我梳理当前卡点或准备催办话术。`;
    await this.host.openFollowUpSession(computer, cwd, prompt);
  }
}
