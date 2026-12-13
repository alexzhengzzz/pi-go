import type { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import type { UIContext } from '@kit.ArkUI';
import { validCompanion } from '../CompanionCheck';
import { computerGroupId } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import {
  aiTaskDecomposeSystemPrompt,
  findTaskDraftBlock,
  isSelfOwner,
  normalizeQuadrant,
  parseActionTaskDraft,
  shiftDueDate,
} from '../ActionTasks';
import type { ActionDraftItem, ActionQuadrant, ActionTaskItem } from '../ActionTasks';
import { addTaskToHarmonyCalendar } from '../CalendarSync';
import { buildPendingTaskFollowUpPrompt, isPendingDecisionPlan } from '../DecisionCards';
import type { WidgetTaskToggle } from '../InboxWidget';
import type { BridgeEndpoint, BridgeReply, Payload, TaskWireItem } from './PiGoTypes';
import { aiQuickChat, aiQuickErrorText } from './AiQuickClient';

const LOCAL_TASKS_KEY = 'action_tasks_local_v1';
const LOCAL_OWNERS_KEY = 'action_owners_local_v1';
const LOCAL_MIGRATED_KEY = 'action_tasks_migrated_v1';
const TASK_LIMIT = 500;

const QUADRANT_ORDER: Record<string, number> = {
  'Q1': 0,
  'Q2': 1,
  'Q3': 2,
  'Q4': 3,
};

export interface ActionTaskHost {
  computers: () => Companion[];
  residentComputerId: () => string;
  foregroundComputerId: () => string;
  workspaceCwd: () => string;
  currentId: () => string;
  readSetting: (key: string) => string;
  saveSetting: (key: string, value: string) => Promise<void>;
  scheduleEndpoint: (computer: Companion) => BridgeEndpoint;
  scheduleComputerName: (computer: Companion) => string;
  request: (path: string, input?: Payload, endpoint?: BridgeEndpoint) => Promise<BridgeReply>;
  getUIContext: () => UIContext;
  openFollowUpSession: (computer: Companion, cwd: string, prompt: string) => Promise<boolean>;
  celebrate: () => void;
  publishWidgets?: () => void;
}

@ObservedV2
export class ActionTaskState {
  @Trace tasks: ActionTaskItem[] = [];
  @Trace loading: boolean = false;
  @Trace saving: boolean = false;
  @Trace error: string = '';
  @Trace notice: string = '';
  @Trace undoTaskId: string = '';
  @Trace recentlyDoneIds: string[] = [];
  @Trace postCommitBanner: string = '';
  @Trace showCompleted: boolean = false;
  @Trace draftVisible: boolean = false;
  @Trace draftTitle: string = '';
  @Trace draftCwd: string = '';
  @Trace draftComputerId: string = '';
  @Trace draftComputerName: string = '';
  @Trace draftSessionId: string = '';
  @Trace draftKey: string = '';
  @Trace editingTaskId: string = '';
  @Trace draftItems: ActionDraftItem[] = [];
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

  private loadLocal(): void {
    if (this.localLoaded) return;
    this.localLoaded = true;
    try {
      const rawTasks = this.host.readSetting(LOCAL_TASKS_KEY);
      if (rawTasks) {
        const parsed = JSON.parse(rawTasks) as ActionTaskItem[];
        if (Array.isArray(parsed)) {
          this.state.tasks = this.sortTasks(parsed.filter((t: ActionTaskItem): boolean => !!t && !!t.id && !!t.title));
        }
      }
    } catch {
      this.state.tasks = [];
    }
    try {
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
    this.state.ownersList = [...this.owners];
  }

  private async persistTasks(next: ActionTaskItem[]): Promise<void> {
    const sorted = this.sortTasks(next).slice(0, TASK_LIMIT);
    this.state.tasks = sorted;
    await this.host.saveSetting(LOCAL_TASKS_KEY, JSON.stringify(sorted));
    this.host.publishWidgets?.();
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
      if (!toggle) return t;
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
    await this.persistTasks(next);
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

  openTaskCount(): number {
    return this.state.tasks.filter((t: ActionTaskItem): boolean => t.status !== 'done').length;
  }

  pendingDraft(): boolean {
    return false;
  }

  async syncAll(): Promise<void> {
    this.loadLocal();
    this.state.error = '';
    // Best-effort fetch team owners (and one-time import if local store was empty) from paired computers.
    const computers = this.host.computers().filter((c: Companion): boolean => validCompanion(c));
    if (!computers.length) return;
    const alreadyMigrated = this.host.readSetting(LOCAL_MIGRATED_KEY) === '1';
    const shouldImport = !alreadyMigrated && this.state.tasks.length === 0;
    const imported: ActionTaskItem[] = [];
    let ownersChanged = false;

    for (const computer of computers) {
      try {
        const reply = await this.host.request('/tasks/sync', {}, this.host.scheduleEndpoint(computer));
        if (!reply || reply.error) continue;
        if (reply.ownersByCwd) {
          const cwds = Object.keys(reply.ownersByCwd);
          for (const cwd of cwds) {
            const list = reply.ownersByCwd[cwd];
            if (Array.isArray(list) && this.mergeOwners(list)) ownersChanged = true;
          }
        }
        if (shouldImport && Array.isArray(reply.tasks) && reply.tasks.length > 0) {
          const cid = computerGroupId(computer);
          const cname = this.host.scheduleComputerName(computer);
          for (const wire of reply.tasks) {
            imported.push(this.fromWire(wire, cid, cname));
          }
        }
      } catch {
        // Offline computers never block phone-local tasks.
      }
    }

    if (ownersChanged) {
      await this.persistOwners().catch(() => {});
    }
    if (shouldImport && imported.length > 0) {
      await this.persistTasks(imported).catch(() => {});
      await this.host.saveSetting(LOCAL_MIGRATED_KEY, '1').catch(() => {});
    } else if (!alreadyMigrated && this.state.tasks.length > 0) {
      await this.host.saveSetting(LOCAL_MIGRATED_KEY, '1').catch(() => {});
    }
  }

  private fromWire(raw: TaskWireItem, computerId: string, computerName: string): ActionTaskItem {
    const owner = (raw.owner ?? '我').trim() || '我';
    return {
      id: raw.id,
      title: raw.title,
      plan: (raw.plan ?? '').trim(),
      owner: owner,
      quadrant: normalizeQuadrant(raw.quadrant),
      dueAt: (raw.dueAt ?? '').trim(),
      remindAt: (raw.remindAt ?? '').trim(),
      addToCalendar: raw.addToCalendar === true,
      calendarEventId: (raw.calendarEventId ?? '').trim(),
      calendarSynced: raw.calendarSynced === true || !!(raw.calendarEventId ?? '').trim(),
      status: raw.status === 'done' ? 'done' : 'open',
      sourceSessionId: (raw.sourceSessionId ?? '').trim(),
      cwd: (raw.cwd ?? '').trim(),
      createdAt: raw.createdAt ?? Date.now(),
      updatedAt: raw.updatedAt ?? Date.now(),
      completedAt: raw.completedAt ?? 0,
      computerId: computerId,
      computerName: computerName,
    };
  }

  openDraft(rawJson: string, cwd: string, sessionId: string): void {
    this.loadLocal();
    if (this.state.saving) return;
    const parsed = parseActionTaskDraft(rawJson);
    if (!parsed) return;
    const computerId = this.host.foregroundComputerId();
    const resolvedCwd = cwd || this.host.workspaceCwd();
    this.state.draftTitle = parsed.title;
    this.state.draftCwd = resolvedCwd;
    this.state.draftComputerId = computerId;
    this.state.draftComputerName = this.computerName(computerId);
    this.state.draftSessionId = sessionId || this.host.currentId();
    this.state.draftKey = util.generateRandomUUID();
    this.state.editingTaskId = '';
    this.editingTask = undefined;
    this.state.draftItems = parsed.items;
    this.state.draftError = '';
    this.state.aiSentence = '';
    this.state.aiDecomposing = false;
    this.state.aiError = '';
    this.state.aiNotice = '';
    this.state.ownersList = [...this.owners];
    this.state.draftVisible = true;
  }

  openManualDraft(cwd: string): void {
    this.loadLocal();
    if (this.state.saving) return;
    const computerId = this.host.foregroundComputerId();
    const activeWorkspace = cwd || this.host.workspaceCwd();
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

  openTaskEditor(item: ActionTaskItem): void {
    this.loadLocal();
    if (this.state.saving) return;
    this.editingTask = item;
    this.state.editingTaskId = item.id;
    this.state.draftTitle = '事项详情与编辑';
    this.state.draftCwd = item.cwd;
    this.state.draftComputerId = item.computerId;
    this.state.draftComputerName = item.computerName || this.computerName(item.computerId);
    this.state.draftSessionId = item.sourceSessionId;
    this.state.draftKey = `edit:${item.id}`;
    this.state.draftItems = [{
      localId: item.id,
      title: item.title,
      plan: item.plan,
      owner: item.owner,
      quadrant: item.quadrant,
      dueAt: item.dueAt,
      remindAt: item.remindAt,
      addToCalendar: item.addToCalendar,
    }];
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
    this.state.draftItems = this.state.draftItems.concat([next]);
  }

  removeDraftItem(localId: string): void {
    this.state.draftItems = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.localId !== localId);
  }

  updateDraftItem(localId: string, updater: (item: ActionDraftItem) => ActionDraftItem): void {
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
      const additions: ActionDraftItem[] = [];
      for (let i = 0; i < parsed.items.length && additions.length < 50; i++) {
        const item = parsed.items[i];
        const title = item.title.trim();
        if (!title || existing.has(title)) continue;
        existing.add(title);
        additions.push({
          localId: `ai-${stamp}-${additions.length + 1}`,
          title: item.title,
          plan: item.plan,
          owner: item.owner,
          quadrant: item.quadrant,
          dueAt: item.dueAt,
          remindAt: item.remindAt,
          addToCalendar: item.addToCalendar,
        });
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
    if (this.state.editingTaskId && this.editingTask) {
      await this.saveEditedTask();
      return;
    }
    const valid = this.state.draftItems.filter((item: ActionDraftItem): boolean => item.title.trim().length > 0);
    if (!valid.length || valid.length > 50) {
      this.state.draftError = '请至少填写 1 条事项标题';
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
          addToCalendar: item.addToCalendar,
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

      let calendarSynced = 0;
      let calendarError = '';
      const abilityCtx = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (abilityCtx) {
        for (const task of created) {
          if (!task.addToCalendar) continue;
          const cal = await addTaskToHarmonyCalendar(abilityCtx, task);
          if (cal.ok && cal.eventId) {
            task.calendarEventId = cal.eventId;
            task.calendarSynced = true;
            calendarSynced += 1;
          } else if (cal.error && !calendarError) {
            calendarError = cal.error;
          }
        }
      }

      if (ownersChanged) await this.persistOwners();
      await this.persistTasks(created.concat(this.state.tasks));
      await this.host.saveSetting(LOCAL_MIGRATED_KEY, '1').catch(() => {});

      this.state.draftVisible = false;
      this.state.postCommitBanner = `已落盘 ${created.length} 条事项`;
      this.state.notice = calendarSynced > 0
        ? `已保存 ${created.length} 条事项，并写入 ${calendarSynced} 条系统日程`
        : (calendarError ? `已保存 ${created.length} 条事项（${calendarError}）` : `已保存 ${created.length} 条事项`);
      this.host.celebrate();
    } catch {
      this.state.draftError = '本机保存失败，请重试';
    } finally {
      this.state.saving = false;
    }
  }

  private async saveEditedTask(): Promise<void> {
    const target = this.editingTask;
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
        remindAt: edited.remindAt.trim().slice(0, 40),
        addToCalendar: edited.addToCalendar,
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
      let calendarError = '';
      if (updated.addToCalendar) {
        const abilityCtx = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
        if (abilityCtx) {
          // Reconcile on every edit so legacy false-positive sync badges can be repaired by saving once.
          const cal = await addTaskToHarmonyCalendar(abilityCtx, updated);
          if (cal.ok && cal.eventId) {
            updated.calendarEventId = cal.eventId;
            updated.calendarSynced = true;
          } else {
            updated.calendarSynced = false;
            calendarError = cal.error || '写入日历失败';
          }
        } else {
          calendarError = '无法连接系统日历';
        }
      }
      const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem =>
        t.id === target.id ? updated : t);
      await this.persistTasks(next);
      this.state.draftVisible = false;
      this.state.editingTaskId = '';
      this.editingTask = undefined;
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
      this.state.notice = '已删除事项';
    } finally {
      this.state.saving = false;
    }
  }

  clearNotice(): void {
    this.state.notice = '';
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
    await this.persistTasks(next);
    if (nextStatus === 'done') {
      if (!this.state.recentlyDoneIds.includes(current.id)) {
        this.state.recentlyDoneIds = this.state.recentlyDoneIds.concat([current.id]);
      }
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

  async postponeTask(item: ActionTaskItem, days: number): Promise<void> {
    const nextDue = shiftDueDate(item.dueAt, days);
    const now = Date.now();
    const next = this.state.tasks.map((t: ActionTaskItem): ActionTaskItem => {
      if (t.id !== item.id) return t;
      return {
        id: t.id,
        title: t.title,
        plan: t.plan,
        owner: t.owner,
        quadrant: t.quadrant,
        dueAt: nextDue,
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
    await this.persistTasks(next);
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
    await this.persistTasks(next);
  }

  async syncSingleToCalendar(item: ActionTaskItem): Promise<void> {
    const abilityCtx = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!abilityCtx) return;
    const cal = await addTaskToHarmonyCalendar(abilityCtx, item);
    if (!cal.ok) {
      this.state.notice = cal.error || '写入日历失败';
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
        calendarEventId: cal.eventId,
        calendarSynced: true,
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
    await this.persistTasks(next);
    this.state.notice = '已写入系统日历';
  }

  async deleteTask(item: ActionTaskItem): Promise<void> {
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
