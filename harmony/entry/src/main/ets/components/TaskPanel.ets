import { themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { AlertSourceSummary } from '../model/RunCenterController';
import { workspaceName } from '../model/SessionStore';
import { ScheduleJob, scheduleTime } from '../ScheduledRuns';
import { ComputerGroup, computerGroups, computerGroupTitle } from '../ComputerGroups';
import { ComputerSectionHeading } from './ComputerSectionHeading';
import { headerSymbol } from './HeaderSymbol';

@Extend(Button)
function chatAction() {
  .backgroundColor($r('app.color.pigo_control'))
  .fontColor($r('app.color.pigo_text'))
  .fontSize(14)
  .fontWeight(FontWeight.Medium)
  .borderRadius(12)
}

@ComponentV2
export struct TaskPanel {
  @Param @Require store: PiGoPageStore;
  @Local private showingSources: boolean = false;

  private agentLabel(agent: string): string {
    if (!agent) return '';
    if (agent === 'pi') return 'Pi';
    if (agent === 'codex') return 'Codex';
    if (agent === 'agy') return 'AGY';
    return agent.toUpperCase();
  }

  private sourceMenu(item: AlertSourceSummary, computerId: string): MenuElement[] {
    const menus: MenuElement[] = [
      {
        value: '查看历史与规则',
        action: () => { this.store.scheduleController.showAlertSourceHistory(item.source, computerId); }
      },
      {
        value: item.muted ? '取消静音' : '静音此来源',
        action: () => { this.store.runCenter.setAlertSourceMuted(item.source, !item.muted, computerId); }
      },
      {
        value: '默认 Agent：自动',
        action: () => { this.store.runCenter.setAlertSourceAgent(item.source, '', computerId); }
      }
    ];
    const known = this.store.agents.length ? this.store.agents.map((agent) => agent.id) : ['pi', 'codex', 'agy', 'dsh'];
    for (const id of known) {
      menus.push({
        value: `默认 Agent：${this.agentLabel(id)}`,
        action: () => { this.store.runCenter.setAlertSourceAgent(item.source, id, computerId); }
      });
    }
    return menus;
  }

  @Builder
  sectionButton(label: string, symbol: Resource, sources: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 7 }) {
        headerSymbol(symbol, this.showingSources === sources ? this.store.accent() : $r('app.color.pigo_muted'), 16)
        Text(label).fontSize(14).fontWeight(this.showingSources === sources ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.showingSources === sources ? this.store.accent() : $r('app.color.pigo_muted'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      }.width('100%').justifyContent(FlexAlign.Center).padding({ left: 6, right: 6 })
    }.id(sources ? 'automation-sources' : 'automation-schedules').layoutWeight(1).height(44).padding(0).borderRadius(12)
      .backgroundColor(this.showingSources === sources ? this.store.accentTint() : Color.Transparent)
      .accessibilityText(label).accessibilitySelected(this.showingSources === sources)
      .onClick(() => { this.showingSources = sources; })
  }

  @Builder
  scheduleGroups() {
    if (this.store.residentComputerId) {
      ForEach(this.store.workbenchGroups(), (group: ComputerGroup) => {
        this.scheduledTasksSection(computerGroupTitle(group), group.id)
      }, (group: ComputerGroup): string => `${group.id}:${computerGroupTitle(group)}`)
    } else {
      this.scheduledTasksSection(this.store.computerTitle())
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 4 }) {
        this.sectionButton('定时任务', $r('sys.symbol.clock'), false)
        this.sectionButton('提醒源', $r('sys.symbol.bell'), true)
      }.width('100%').padding(4).borderRadius(16).backgroundColor($r('app.color.pigo_control'))

      if (this.showingSources) {
        Scroll() {
          this.alertSourcesSection()
        }.width('100%').layoutWeight(1).align(Alignment.TopStart)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      } else {
        Scroll() {
          Column({ space: 12 }) {
            this.scheduleGroups()
          }.width('100%').padding({ bottom: this.store.bottomContentClearance() })
        }.width('100%').layoutWeight(1).align(Alignment.TopStart)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      }
    }.width('100%').constraintSize({ maxWidth: 680 }).layoutWeight(1)
      .padding({ left: 16, right: 16, top: this.store.topContentClearance() })
      .alignSelf(ItemAlign.Center)
  }

  private canManageSchedules(computerId: string): boolean {
    return computerId ? this.store.computerSnapshot(computerId)?.schedulesOnline === true :
      this.store.session.reachable && !this.store.scheduleController.state.scheduleListError;
  }

  private jobs(computerId: string): ScheduleJob[] {
    return computerId ? this.store.computerSnapshot(computerId)?.jobs ?? [] : this.store.scheduleController.state.scheduleJobs;
  }

  private workspaceCount(computerId: string): number {
    return computerId ? this.store.computerSnapshot(computerId)?.workspaces?.length ?? 0 : this.store.projects.length;
  }

  private canCreateSchedule(computerId: string): boolean {
    return this.canManageSchedules(computerId) && !this.store.scheduleController.state.scheduleSaving && this.workspaceCount(computerId) > 0;
  }

  private scheduleCount(computerId: string): string {
    const count = this.jobs(computerId).length;
    return count > 0 ? `${count} 个任务` : '';
  }

  private scheduleStatus(computerId: string): string {
    if (computerId) return this.store.computerStatus(computerId, true);
    if (!this.store.session.reachable) return '电脑离线';
    if (this.store.scheduleController.state.scheduleListError) return '任务同步失败';
    return this.store.scheduleController.state.scheduleLoaded ? '' : '正在同步任务';
  }

  @Builder
  scheduleActions(computerId: string) {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          headerSymbol($r('sys.symbol.plus'), this.store.accentForeground(), 15)
          Text('新建任务').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.store.accentForeground())
        }.width('100%').justifyContent(FlexAlign.Center)
      }.id(computerId ? `schedule-create-${computerId}` : 'schedule-create')
        .layoutWeight(1).height(44).padding(0).borderRadius(12).backgroundColor(this.store.accent())
        .accessibilityText('新建任务').enabled(this.canCreateSchedule(computerId))
        .onClick(() => { this.store.editComputerSchedule(computerId); })
      Button('运行历史').chatAction().id(computerId ? `schedule-history-${computerId}` : 'schedule-history')
        .layoutWeight(1).height(44).padding(0)
        .onClick(() => {
          this.store.scheduleController.state.scheduleHistoryComputer = computerId;
          this.store.scheduleController.state.scheduleError = '';
          this.store.scheduleController.state.schedulePage = 'history';
        })
    }.width('100%')
  }

  @Builder
  scheduledTasksSection(title: string, computerId: string = '') {
    Column({ space: 8 }) {
      ComputerSectionHeading({ title: title, resident: !!computerId && computerId === this.store.residentComputerId,
        connected: this.canManageSchedules(computerId) && (!!computerId || this.store.scheduleController.state.scheduleLoaded),
        status: this.scheduleStatus(computerId),
        accent: this.store.accent(), detail: this.scheduleCount(computerId),
        expanded: this.store.isComputerSectionExpanded('schedules', computerId || this.store.foregroundComputerId()),
        toggle: () => { this.store.toggleComputerSection('schedules', computerId || this.store.foregroundComputerId()); } })
      this.scheduleActions(computerId)
      this.scheduleNotice(computerId)
      if (this.jobs(computerId).length &&
        this.store.isComputerSectionExpanded('schedules', computerId || this.store.foregroundComputerId())) {
        this.scheduledTaskRows(computerId)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  @Builder
  scheduleNotice(computerId: string) {
    if (!computerId && this.store.scheduleController.state.scheduleListError) {
      Text(this.store.scheduleController.state.scheduleListError).fontSize(13).fontColor($r('app.color.pigo_error'))
    } else if (!this.canManageSchedules(computerId) && this.jobs(computerId).length > 0) {
      Text('显示上次连接时的定时任务').fontSize(13).fontColor($r('app.color.pigo_muted'))
    } else if (this.canManageSchedules(computerId) && (computerId || this.store.scheduleController.state.scheduleLoaded) &&
      !this.workspaceCount(computerId)) {
      Text('共享工作区后可创建定时任务。').fontSize(13).fontColor($r('app.color.pigo_muted'))
    }
  }

  @Builder
  scheduledTaskRows(computerId: string) {
    Column() {
      ForEach(this.jobs(computerId), (job: ScheduleJob) => {
        Divider().color($r('app.color.pigo_line'))
        Row({ space: 10 }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.clock')).fontSize(18)
              .fontColor([job.enabled ? this.store.accent() : $r('app.color.pigo_muted')])
          }.width(36).height(36).borderRadius(10)
            .backgroundColor(job.enabled ? this.store.accentTint() : $r('app.color.pigo_control'))
          Column({ space: 4 }) {
            Text(job.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(workspaceName(computerId ? this.store.computerSnapshot(computerId)?.workspaces ?? [] : this.store.workspaces, job.cwd))
              .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(!job.enabled ? '已暂停' : job.nextAt === null ? '已结束' : `下次 ${scheduleTime(job.nextAt)}`)
              .fontSize(12).fontColor(job.enabled && job.nextAt !== null ? this.store.accent() : $r('app.color.pigo_muted'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.store.scheduleController.manualRunPending(computerId || this.store.foregroundComputerId(), job.id)) {
              Text('运行结果待确认').fontSize(12).fontColor($r('app.color.pigo_warning'))
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.ic_more')).width(18).height(18).fillColor($r('app.color.pigo_muted'))
          }.id(computerId ? `schedule-operations-${computerId}-${job.id}` : `schedule-operations-${job.id}`).width(44).height(44).padding(0).borderRadius(10)
            .backgroundColor(Color.Transparent).accessibilityText('定时任务操作')
            .enabled(this.canManageSchedules(computerId) &&
              !this.store.scheduleController.state.savingComputers.includes(computerId || this.store.foregroundComputerId()))
            .bindMenu(this.store.scheduleJobMenu(job, computerId))
        }.width('100%').padding({ top: 10, bottom: 10 })
      }, (job: ScheduleJob) => `${job.id}:${job.version}:${job.nextAt}`)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private alertSourceComputers(): ComputerGroup[] {
    return computerGroups(this.store.computers).filter((group: ComputerGroup): boolean =>
      this.store.runCenter.alertSources(group.id).length > 0);
  }

  @Builder
  alertSourcesSection() {
    Column({ space: 12 }) {
      if (!this.alertSourceComputers().length) {
        Row({ space: 12 }) {
          Stack() {
            headerSymbol($r('sys.symbol.bell'), this.store.accent(), 18)
          }.width(38).height(38).borderRadius(11).backgroundColor(this.store.accentTint())
          Column({ space: 3 }) {
            Text('暂无提醒源').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
            Text('电脑脚本通过 pigo-notify --source 推送后会自动出现在这里。')
              .fontSize(12).fontColor($r('app.color.pigo_muted')).lineHeight(18)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').padding(13).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
      }
      ForEach(this.alertSourceComputers(), (group: ComputerGroup) => {
        Column() {
          ComputerSectionHeading({ title: computerGroupTitle(group),
            detail: `${this.store.runCenter.alertSources(group.id).length} 个来源`,
            expanded: this.store.isComputerSectionExpanded('alertSources', group.id),
            toggle: () => { this.store.toggleComputerSection('alertSources', group.id); } })
          if (this.store.isComputerSectionExpanded('alertSources', group.id)) {
            this.computerAlertSources(group.id)
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
          .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
      }, (group: ComputerGroup): string => `${group.id}:${computerGroupTitle(group)}`)
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: this.store.bottomContentClearance() })
  }

  @Builder
  computerAlertSources(computerId: string) {
    ForEach(this.store.runCenter.alertSources(computerId), (item: AlertSourceSummary) => {
      Divider().color($r('app.color.pigo_line'))
      Row({ space: 10 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 11 }) {
            Stack() {
              headerSymbol($r('sys.symbol.bell'), item.muted ? $r('app.color.pigo_muted') : this.store.accent(), 17)
            }.width(36).height(36).borderRadius(10)
              .backgroundColor(item.muted ? $r('app.color.pigo_control') : this.store.accentTint())
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text(item.source).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
                if (item.muted) {
                  Text('已静音').fontSize(10).fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.pigo_warning')).backgroundColor($r('app.color.pigo_warning_panel'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6)
                }
                if (item.defaultAgent) {
                  Text(this.agentLabel(item.defaultAgent)).fontSize(10).fontWeight(FontWeight.Medium)
                    .fontColor(this.store.accent()).backgroundColor(this.store.accentTint())
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6)
                }
              }.width('100%').alignItems(VerticalAlign.Center)
              Text(item.count > 0 ?
                `共 ${item.count} 条${item.latestAt ? ' · 最近 ' + scheduleTime(item.latestAt) : ''}` :
                '暂无历史记录')
                .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (item.latestTitle) {
                Text(item.latestTitle).fontSize(12).fontColor($r('app.color.pigo_text')).opacity(0.72)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').padding({ top: 10, bottom: 10 })
        }.id(`alert-source-${computerId}-${item.source}`).layoutWeight(1).padding(0).backgroundColor(Color.Transparent)
          .onClick(() => { this.store.scheduleController.showAlertSourceHistory(item.source, computerId); })
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.ic_more')).width(18).height(18).fillColor($r('app.color.pigo_muted'))
        }.id(`alert-source-menu-${computerId}-${item.source}`).width(44).height(44).padding(0).borderRadius(10)
          .backgroundColor(Color.Transparent).accessibilityText(`${item.source} 操作`)
          .bindMenu(this.sourceMenu(item, computerId))
      }.width('100%')
    }, (item: AlertSourceSummary) => `${item.source}:${item.count}:${item.muted}:${item.defaultAgent}:${item.latestAt}`)
  }
}
