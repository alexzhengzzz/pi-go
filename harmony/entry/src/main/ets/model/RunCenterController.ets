import type { common } from '@kit.AbilityKit';
import type { preferences } from '@kit.ArkData';
import type { UIContext } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import type { AppUiState } from '../AppUiState';
import { validCompanion } from '../CompanionCheck';
import { computerGroupId } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import { pushDeviceId } from '../RunResults';
import type { InboxRun, RunEvent, RunFile } from '../RunResults';
import type { BridgeEndpoint, BridgeReply, Payload } from './PiGoTypes';

export interface RunCenterHost {
  appState: AppUiState;
  computers: () => Companion[];
  epoch: () => number;
  workspaceCwd: () => string;
  currentId: () => string;
  visible: () => boolean;
  isPaired: () => boolean;
  reachable: () => boolean;
  base: () => string;
  loading: () => boolean;
  busy: () => boolean;
  openingSession: () => boolean;
  endpoint: () => BridgeEndpoint;
  whenRestored: () => Promise<void>;
  draftKey: (id: string) => string;
  request: (path: string, input?: Payload, endpoint?: BridgeEndpoint) => Promise<BridgeReply>;
  publishWidgets: () => void;
  scheduleEndpoint: (computer: Companion) => BridgeEndpoint;
  scheduleComputerName: (computer: Companion) => string;
  saveSetting: (key: string, value: string | boolean) => Promise<void>;
  openNotifiedSession: (target: Companion, id: string, pendingId: string, eventId: string) => Promise<boolean>;
  openAlertForAi?: (target: Companion, run: RunEvent) => Promise<boolean>;
  showScheduleInbox: () => void;
  dismissKeyboard: () => void;
  getUIContext: () => UIContext;
  openReferencedFile: (cwd: string, path: string, lookupName: boolean) => Promise<void>;
  celebrate: () => void;
}

export interface AlertSourcePref {
  source: string;
  computerId?: string;
  muted: boolean;
  defaultAgent: string;
}

export interface AlertSourceSummary {
  source: string;
  count: number;
  unreadCount: number;
  latestAt: number;
  latestTitle: string;
  muted: boolean;
  defaultAgent: string;
}

@ObservedV2
export class RunCenterState {
  @Trace inboxRuns: InboxRun[] = [];
  @Trace inboxCleaning: boolean = false;
  @Trace pushEnabled: boolean = false;
  @Trace pushSaving: boolean = false;
  @Trace pushStatus: string = '';
  @Trace sessionRuns: RunEvent[] = [];
  @Trace sessionRunKey: string = '';
  @Trace reviewedRun?: RunEvent = undefined;
  @Trace reviewedFile?: RunFile = undefined;
  @Trace reviewPatch: string = '';
  @Trace reviewLoading: boolean = false;
  @Trace reviewError: string = '';
  @Trace alertSourcePrefs: AlertSourcePref[] = [];
}

export class RunCenterController {
  readonly state: RunCenterState = new RunCenterState();
  private openingPush: boolean = false;
  private pushToken: string = '';
  private pushTokenRequest?: Promise<string>;
  private nextPushTokenAttempt: number = 0;
  private runRead: string[] = [];
  private dismissedInboxRuns: Set<string> = new Set<string>();
  private runSyncTimer: number = -1;
  private runSyncing: boolean = false;
  private pushRegistrations: Map<string, string> = new Map<string, string>();
  private reviewRequest: number = 0;
  private readonly observedRuns: Set<string> = new Set<string>();

  private readonly host: RunCenterHost;

  constructor(host: RunCenterHost) {
    this.host = host;
  }

  close(): void {
    this.stopRunSync();
  }

  sessionChanged(): void {
    this.state.reviewedRun = undefined;
    this.state.reviewedFile = undefined;
    this.reviewRequest += 1;
    this.queueRunSync(0);
  }

  forgetPushRegistration(address: string): void {
    this.pushRegistrations.delete(address);
  }

  clearObservedRuns(): void {
    this.observedRuns.clear();
  }

  reconcileObservedRuns(idleIds: string[], runningIds: string[], selected: string): void {
    const idle = new Set<string>(idleIds);
    const current = this.host.currentId();
    for (const id of this.observedRuns.keys()) {
      if (id === current || id === selected || runningIds.includes(id)) continue;
      if (idle.has(id)) this.observeRun(id, false);
      else this.observedRuns.delete(id);
    }
  }

  restoreSettings(settings: preferences.Preferences): void {
    this.state.pushEnabled = settings.getSync('run_push_enabled', false) === true;
    const runRead = JSON.parse(settings.getSync('run_inbox_read', '[]') as string) as string[];
    if (Array.isArray(runRead)) this.runRead = runRead.slice(0, 240);
    try {
      const dismissed = JSON.parse(settings.getSync('run_inbox_dismissed', '[]') as string) as string[];
      if (Array.isArray(dismissed)) {
        this.dismissedInboxRuns = new Set<string>(dismissed.filter((id: string): boolean => typeof id === 'string'));
      }
    } catch { /* Ignore an invalid dismissal list. */ }
    try {
      const prefs = JSON.parse(settings.getSync('alert_source_prefs', '[]') as string) as AlertSourcePref[];
      if (Array.isArray(prefs)) {
        this.state.alertSourcePrefs = prefs
          .filter((item: AlertSourcePref): boolean => typeof item?.source === 'string' && item.source.trim().length > 0)
          .map((item: AlertSourcePref): AlertSourcePref => ({
            source: item.source.trim(),
            computerId: typeof item.computerId === 'string' ? item.computerId : undefined,
            muted: item.muted === true,
            defaultAgent: typeof item.defaultAgent === 'string' ? item.defaultAgent.trim() : ''
          }));
      }
    } catch { /* Ignore invalid alert source preferences. */ }
  }

  queueRunSync(delay: number): void {
    this.stopRunSync();
    if (!this.host.visible()) return;
    this.runSyncTimer = setTimeout(() => { void this.syncRunCenter(); }, delay);
  }

  stopRunSync(): void {
    if (this.runSyncTimer !== -1) clearTimeout(this.runSyncTimer);
    this.runSyncTimer = -1;
  }

  private async syncRunCenter(): Promise<void> {
    if (!this.host.visible() || this.runSyncing) return;
    this.runSyncing = true;
    const computers = this.host.computers().filter((item: Companion): boolean => validCompanion(item));
    const session = this.host.currentId();
    const key = this.host.draftKey(session);
    const endpoint = this.host.endpoint();
    try {
      const inbox = Promise.all(computers.map((computer: Companion): Promise<boolean> => this.syncRunInbox(computer)));
      const results = this.host.visible() && session && this.host.isPaired() && this.host.reachable() ?
        this.syncRunResults(endpoint, session, key) : undefined;
      const synced = await inbox;
      await results;
      if (this.host.visible()) {
        this.state.inboxRuns = this.state.inboxRuns.filter((row: InboxRun): boolean =>
          this.host.computers().some((computer: Companion): boolean => computer.address === row.address));
        if (synced.some((ready: boolean): boolean => ready) || !this.host.computers().length) {
          this.host.publishWidgets();
        }
      }
    } finally {
      this.runSyncing = false;
      this.queueRunSync(9000);
    }
  }

  private async syncRunInbox(computer: Companion): Promise<boolean> {
    const endpoint = this.host.scheduleEndpoint(computer);
    try {
      const result = await this.host.request('/runs/inbox', undefined, endpoint);
      if (!this.host.computers().some((item: Companion): boolean =>
        item.address === computer.address && item.token === computer.token)) return false;
      if (!this.host.visible()) return false;
      const rows = (result.runEvents ?? []).filter((run: RunEvent): boolean =>
        run.status === 'waiting' || !this.dismissedInboxRuns.has(run.id)).map((run: RunEvent): InboxRun => ({
        run: run, address: computer.address, computer: this.host.scheduleComputerName(computer),
        unread: run.status === 'waiting' || !this.runRead.includes(run.id)
      }));
      this.state.inboxRuns = this.state.inboxRuns.filter((row: InboxRun): boolean => row.address !== computer.address).concat(rows);
      await this.syncPushRegistration(computer, result.pushAvailable === true, result.pushError).catch((): void => {});
      return true;
    } catch { return false; }
  }

  async syncRunResults(endpoint: BridgeEndpoint, session: string, key: string): Promise<void> {
    try {
      const result = await this.host.request('/runs/results?session=' + encodeURIComponent(session), undefined, endpoint);
      if (key !== this.host.draftKey(this.host.currentId()) || endpoint.token !== this.host.endpoint().token) return;
      const rows = (result.runEvents ?? []).filter((row: RunEvent): boolean => row.cwd === this.host.workspaceCwd());
      if (key !== this.state.sessionRunKey || rows.length !== this.state.sessionRuns.length ||
          rows.some((row: RunEvent, index: number): boolean => row.id !== this.state.sessionRuns[index].id)) {
        this.state.sessionRunKey = key;
        this.state.sessionRuns = rows;
      }
    } catch { /* Old bridges can still display the session transcript. */ }
  }

  private inboxSessionKey(row: InboxRun): string {
    if (!row.run.sessionId) return '';
    const companion = this.host.computers().find((item: Companion): boolean => item.address === row.address);
    const group = companion ? computerGroupId(companion) : row.address;
    return `${group}:${row.run.sessionId}`;
  }

  alertSourceKey(run: RunEvent): string {
    return run.source?.trim() || 'local';
  }

  private findAlertSourcePref(source: string, computerId: string): AlertSourcePref | undefined {
    const key = source.trim() || 'local';
    return this.state.alertSourcePrefs.find((item: AlertSourcePref): boolean =>
      item.source === key && (item.computerId ?? '') === computerId) ??
      this.state.alertSourcePrefs.find((item: AlertSourcePref): boolean => item.source === key && !item.computerId);
  }

  isAlertSourceMuted(source: string, computerId: string = ''): boolean {
    return this.findAlertSourcePref(source, computerId)?.muted === true;
  }

  alertSourceDefaultAgent(source: string, computerId: string = ''): string {
    return this.findAlertSourcePref(source, computerId)?.defaultAgent ?? '';
  }

  private updateAlertSourcePref(source: string, muted: boolean, defaultAgent: string, computerId: string): void {
    const key = source.trim() || 'local';
    const next = this.state.alertSourcePrefs.filter((item: AlertSourcePref): boolean =>
      item.source !== key || (item.computerId ?? '') !== computerId);
    if (computerId || muted || defaultAgent) {
      next.push({ source: key, computerId: computerId || undefined, muted: muted, defaultAgent: defaultAgent });
    }
    this.state.alertSourcePrefs = next;
    void this.host.saveSetting('alert_source_prefs', JSON.stringify(next)).catch(() => {});
    this.host.publishWidgets();
  }

  setAlertSourceMuted(source: string, muted: boolean, computerId: string = ''): void {
    this.updateAlertSourcePref(source, muted, this.alertSourceDefaultAgent(source, computerId), computerId);
    if (this.state.pushEnabled) this.queueRunSync(0);
  }

  setAlertSourceAgent(source: string, agent: string, computerId: string = ''): void {
    this.updateAlertSourcePref(source, this.isAlertSourceMuted(source, computerId), agent.trim(), computerId);
  }

  private inboxComputerId(row: InboxRun): string {
    const computer = this.host.computers().find((item: Companion): boolean => item.address === row.address);
    return computer ? computerGroupId(computer) : '';
  }

  private dedupedInboxRuns(): InboxRun[] {
    const byId = new Map<string, InboxRun>();
    for (const row of this.state.inboxRuns) {
      if (!byId.has(row.run.id) || row.address === this.host.base()) byId.set(row.run.id, row);
    }
    const records = new Map<string, InboxRun>();
    for (const row of byId.values()) {
      const sessionKey = row.run.status === 'waiting' ? '' : this.inboxSessionKey(row);
      const key = row.run.status === 'waiting' ? `waiting:${row.run.id}` :
        (sessionKey ? `session:${sessionKey}` : `run:${row.run.id}`);
      const existing = records.get(key);
      if (!existing) {
        records.set(key, row);
        continue;
      }
      const nextTime = row.run.finishedAt ?? 0;
      const prevTime = existing.run.finishedAt ?? 0;
      if (nextTime > prevTime || (nextTime === prevTime && row.address === this.host.base())) {
        records.set(key, row);
      }
    }
    return Array.from(records.values()).sort((a: InboxRun, b: InboxRun): number =>
      Number(b.run.status === 'waiting') - Number(a.run.status === 'waiting') || b.run.finishedAt - a.run.finishedAt);
  }

  displayedInboxRuns(includeMuted: boolean = false): InboxRun[] {
    const all = this.dedupedInboxRuns();
    if (includeMuted) return all;
    return all.filter((row: InboxRun): boolean =>
      row.run.status !== 'alert' || !this.isAlertSourceMuted(this.alertSourceKey(row.run), this.inboxComputerId(row)));
  }

  alertSources(computerId: string): AlertSourceSummary[] {
    const grouped = new Map<string, AlertSourceSummary>();
    for (const pref of this.state.alertSourcePrefs) {
      if ((pref.computerId ?? '') !== computerId) continue;
      grouped.set(pref.source, {
        source: pref.source,
        count: 0,
        unreadCount: 0,
        latestAt: 0,
        latestTitle: '',
        muted: pref.muted,
        defaultAgent: pref.defaultAgent
      });
    }
    for (const row of this.dedupedInboxRuns()) {
      if (row.run.status !== 'alert' || this.inboxComputerId(row) !== computerId) continue;
      const key = this.alertSourceKey(row.run);
      const existing = grouped.get(key);
      if (!existing) {
        grouped.set(key, {
          source: key,
          count: 1,
          unreadCount: row.unread ? 1 : 0,
          latestAt: row.run.finishedAt ?? 0,
          latestTitle: row.run.title || row.run.body || '',
          muted: this.isAlertSourceMuted(key, computerId),
          defaultAgent: this.alertSourceDefaultAgent(key, computerId)
        });
      } else {
        existing.count += 1;
        if (row.unread) existing.unreadCount += 1;
        if ((row.run.finishedAt ?? 0) >= existing.latestAt) {
          existing.latestAt = row.run.finishedAt ?? 0;
          existing.latestTitle = row.run.title || row.run.body || existing.latestTitle;
        }
      }
    }
    return Array.from(grouped.values()).sort((a: AlertSourceSummary, b: AlertSourceSummary): number =>
      b.latestAt - a.latestAt || a.source.localeCompare(b.source));
  }

  alertsForSource(source: string, computerId: string): InboxRun[] {
    const key = source.trim() || 'local';
    return this.dedupedInboxRuns()
      .filter((row: InboxRun): boolean =>
        row.run.status === 'alert' && this.alertSourceKey(row.run) === key && this.inboxComputerId(row) === computerId);
  }

  async dismissInboxRuns(ids: string[]): Promise<boolean> {
    if (this.state.inboxCleaning) return false;
    const selected = new Set<string>(ids);
    const dismissedSessions = new Set<string>();
    for (const row of this.state.inboxRuns) {
      if (row.run.status !== 'waiting' && selected.has(row.run.id)) {
        const sessionKey = this.inboxSessionKey(row);
        if (sessionKey) dismissedSessions.add(sessionKey);
      }
    }
    const dismissed = new Set<string>(this.dismissedInboxRuns);
    const alertDeletions: InboxRun[] = [];
    for (const row of this.state.inboxRuns) {
      if (row.run.status === 'waiting') continue;
      const sessionKey = this.inboxSessionKey(row);
      if (selected.has(row.run.id) || (sessionKey && dismissedSessions.has(sessionKey))) {
        dismissed.add(row.run.id);
        if (row.run.status === 'alert') alertDeletions.push(row);
      }
    }
    this.state.inboxCleaning = true;
    try {
      await this.host.saveSetting('run_inbox_dismissed', JSON.stringify(Array.from(dismissed)));
      this.dismissedInboxRuns = dismissed;
      this.state.inboxRuns = this.state.inboxRuns.filter((row: InboxRun): boolean =>
        row.run.status === 'waiting' || !dismissed.has(row.run.id));
      for (const row of alertDeletions) {
        const computer = this.host.computers().find((item: Companion): boolean => item.address === row.address && validCompanion(item));
        if (computer) {
          void this.host.request('/alerts/delete', { id: row.run.id }, this.host.scheduleEndpoint(computer)).catch((): void => {});
        }
      }
      return true;
    } catch {
      this.host.getUIContext().getPromptAction().showToast({ message: '暂时无法保存删除记录，请重试。' });
      return false;
    } finally {
      this.state.inboxCleaning = false;
    }
  }

  async ensurePushRegistered(): Promise<void> {
    if (!this.state.pushEnabled || !this.host.isPaired() || !this.host.visible()) return;
    const active = this.host.computers().find((item: Companion): boolean => item.address === this.host.base());
    if (!active) return;
    await this.syncPushRegistration(active, true).catch((): void => {});
  }

  private async syncPushRegistration(computer: Companion, available: boolean, pushError?: string): Promise<void> {
    const endpoint = this.host.scheduleEndpoint(computer);
    if (!available) {
      this.pushRegistrations.delete(computer.address);
      if (this.state.pushEnabled && computer.address === this.host.base()) this.state.pushStatus = '这台电脑尚未配置 Push Kit';
      return;
    }
    if (this.state.pushEnabled && !this.pushToken) {
      if (!this.pushTokenRequest && Date.now() >= this.nextPushTokenAttempt) {
        this.nextPushTokenAttempt = Date.now() + 60_000;
        this.pushTokenRequest = pushService.getToken().finally(() => { this.pushTokenRequest = undefined; });
      }
      try { this.pushToken = await this.pushTokenRequest ?? ''; }
      catch {
        if (computer.address === this.host.base()) this.state.pushStatus = '未能获取推送令牌，请检查应用的 Push Kit 权益';
        return;
      }
      if (this.state.pushEnabled && !this.pushToken) return;
    }
    const enabled = this.state.pushEnabled;
    const group = computerGroupId(computer);
    const mutedSources = enabled ? Array.from(new Set<string>(this.state.alertSourcePrefs
      .filter((item: AlertSourcePref): boolean => item.muted && this.isAlertSourceMuted(item.source, group))
      .map((item: AlertSourcePref): string => item.source))).sort() : [];
    const registered = JSON.stringify([computer.token, enabled ? this.pushToken : '', mutedSources]);
    if (this.pushRegistrations.get(computer.address) === registered) {
      if (enabled && computer.address === this.host.base()) {
        this.state.pushStatus = pushError ? `Push Kit 发送失败（${pushError}）` : '当前电脑已注册系统推送';
      }
      return;
    }
    const response = await this.host.request('/runs/push', enabled ? {
      enabled: true, token: this.pushToken, device: pushDeviceId(computer.token), mutedSources: mutedSources
    } : { enabled: false }, endpoint);
    if (enabled !== this.state.pushEnabled) return;
    if (!enabled || response.pushAvailable === true) {
      this.pushRegistrations.set(computer.address, registered);
    }
    if (computer.address === this.host.base() && enabled) {
      this.state.pushStatus = !response.pushAvailable ? '这台电脑尚未配置 Push Kit' :
        pushError ? `Push Kit 发送失败（${pushError}）` : '当前电脑已注册系统推送';
    }
  }

  async setPushEnabled(enabled: boolean): Promise<void> {
    if (this.state.pushSaving) return;
    this.state.pushSaving = true;
    try {
      if (enabled && !(await notificationManager.isNotificationEnabled())) {
        const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext;
        await notificationManager.requestEnableNotification(context);
        if (!(await notificationManager.isNotificationEnabled())) throw new Error('notifications_disabled');
      }
      await this.host.saveSetting('run_push_enabled', enabled);
      this.state.pushEnabled = enabled;
      this.nextPushTokenAttempt = 0;
      this.state.pushStatus = enabled ? '正在连接电脑以启用系统推送…' : '';
      this.pushRegistrations.clear();
      this.queueRunSync(0);
    } catch {
      this.state.pushStatus = enabled ? '请在系统设置中允许 Pi Go 通知后重试' : '未能保存通知设置';
    } finally { this.state.pushSaving = false; }
  }

  markRunRead(id: string): void {
    this.runRead = [id].concat(this.runRead.filter((value: string): boolean => value !== id)).slice(0, 240);
    this.state.inboxRuns = this.state.inboxRuns.map((row: InboxRun): InboxRun => row.run.id === id ? {
      run: row.run, address: row.address, computer: row.computer, unread: false
    } : row);
    void this.host.saveSetting('run_inbox_read', JSON.stringify(this.runRead)).catch(() => {});
    this.host.publishWidgets();
  }

  async openInboxRun(row: InboxRun): Promise<void> {
    if (row.run.status === 'alert') {
      if (!row.run.cwd || !this.host.openAlertForAi) {
        this.markRunRead(row.run.id);
        return;
      }
      const target = this.host.computers().find((item: Companion): boolean => item.address === row.address && validCompanion(item));
      if (!target || !await this.host.openAlertForAi(target, row.run)) return;
      this.markRunRead(row.run.id);
      return;
    }
    const target = this.host.computers().find((item: Companion): boolean => item.address === row.address && validCompanion(item));
    if (!target || !await this.host.openNotifiedSession(target, row.run.sessionId, row.run.pendingId ?? '', row.run.id)) return;
    this.markRunRead(row.run.id);
  }

  async consumePushLaunch(): Promise<void> {
    if (!this.host.appState.pushLaunchEvent || this.openingPush) return;
    this.openingPush = true;
    try {
      await this.host.whenRestored();
      for (let attempt = 0; attempt < 40 && this.host.appState.pushLaunchEvent; attempt++) {
        if (this.host.visible() && !this.host.loading() && !this.host.busy() && !this.host.openingSession()) {
          const event = this.host.appState.pushLaunchEvent;
          const device = this.host.appState.pushLaunchDevice;
          const session = this.host.appState.pushLaunchSession;
          const pending = this.host.appState.pushLaunchPending;
          this.host.appState.pushLaunchEvent = '';
          const target = this.host.computers().find((item: Companion): boolean =>
            validCompanion(item) && pushDeviceId(item.token) === device);
          let opened = false;
          if (target && session) {
            const alternatives = this.host.computers().filter((item: Companion): boolean =>
              item.address !== target.address && computerGroupId(item) === computerGroupId(target) && validCompanion(item));
            for (const connection of [target].concat(alternatives)) {
              if (await this.host.openNotifiedSession(connection, session, pending, event)) {
                opened = true;
                break;
              }
            }
          }
          if (opened) this.markRunRead(event);
          else this.host.showScheduleInbox();
          if (!this.host.appState.pushLaunchEvent) return;
        }
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 300); });
      }
    } finally { this.openingPush = false; }
  }

  openRunResult(run: RunEvent): void {
    if (run.sessionId !== this.host.currentId()) return;
    this.host.dismissKeyboard();
    this.state.reviewedRun = run;
    this.state.reviewedFile = undefined;
    this.state.reviewError = '';
  }

  backFromRunResult(): void {
    this.reviewRequest += 1;
    if (this.state.reviewedFile) this.state.reviewedFile = undefined;
    else this.state.reviewedRun = undefined;
    this.state.reviewPatch = '';
    this.state.reviewLoading = false;
    this.state.reviewError = '';
  }

  async openRunDiff(file: RunFile): Promise<void> {
    const run = this.state.reviewedRun;
    if (!run || run.sessionId !== this.host.currentId()) return;
    const request = ++this.reviewRequest;
    const epoch = this.host.epoch();
    this.state.reviewedFile = file;
    this.state.reviewPatch = '';
    this.state.reviewError = '';
    this.state.reviewLoading = true;
    try {
      const response = await this.host.request('/runs/diff?session=' + encodeURIComponent(run.sessionId) +
        '&run=' + encodeURIComponent(run.id) + '&path=' + encodeURIComponent(file.path));
      if (request !== this.reviewRequest || epoch !== this.host.epoch()) return;
      if (!response.text) throw new Error('diff_unavailable');
      this.state.reviewPatch = response.text;
    } catch {
      if (request === this.reviewRequest && epoch === this.host.epoch()) this.state.reviewError = '暂时无法读取本轮 Diff。';
    } finally {
      if (request === this.reviewRequest) this.state.reviewLoading = false;
    }
  }

  async openRunArtifact(file: RunFile): Promise<void> {
    const run = this.state.reviewedRun;
    if (!run || run.sessionId !== this.host.currentId()) return;
    this.state.reviewedRun = undefined;
    await this.host.openReferencedFile(run.cwd, file.path, false);
  }

  observeRun(id: string, active: boolean, stopped: boolean = false): void {
    if (!id) return;
    if (active) {
      if (this.host.visible()) this.observedRuns.add(id);
    } else if (this.observedRuns.delete(id) && this.host.visible() && !stopped) {
      this.host.celebrate();
    }
  }
}
