import {
  ActionQuadrant,
  ActionTaskItem,
  ALL_QUADRANTS,
  formatDueShort,
  isTaskDueToday,
  isTaskDueWithinDays,
  isTaskOverdue,
  nextQuadrant,
  quadrantColorHex,
  quadrantTitle,
  quadrantTintHex,
} from '../ActionTasks';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { themedCardSurface } from '../Immersive';

interface TaskGroup {
  key: string;
  title: string;
  accentColor: string;
  items: ActionTaskItem[];
}

@ComponentV2
export struct ActionBoardView {
  @Param @Require store: PiGoPageStore;
  @Local private groupBy: string = 'quadrant';
  @Local private showDone: boolean = false;
  @Local private refreshing: boolean = false;

  aboutToAppear(): void {
    void this.store.actionTasks.syncAll();
  }

  private visibleTasks(): ActionTaskItem[] {
    return this.store.actionTasks.state.tasks.filter((t: ActionTaskItem): boolean =>
      this.showDone ? true : t.status !== 'done');
  }

  private groups(): TaskGroup[] {
    const items = this.visibleTasks();
    const out: TaskGroup[] = [];
    if (this.groupBy === 'quadrant') {
      for (const q of ALL_QUADRANTS) {
        const subset = items.filter((t: ActionTaskItem): boolean => t.quadrant === q);
        if (subset.length > 0) {
          out.push({
            key: `q:${q}`,
            title: `${quadrantTitle(q)}（${subset.length}）`,
            accentColor: quadrantColorHex(q),
            items: subset,
          });
        }
      }
      return out;
    }

    if (this.groupBy === 'owner') {
      const ownerOrder: string[] = [];
      for (const t of items) {
        if (!ownerOrder.includes(t.owner)) ownerOrder.push(t.owner);
      }
      ownerOrder.sort((a: string, b: string): number => {
        if (a === '我') return -1;
        if (b === '我') return 1;
        return a.localeCompare(b);
      });
      for (const owner of ownerOrder) {
        const subset = items.filter((t: ActionTaskItem): boolean => t.owner === owner);
        out.push({
          key: `owner:${owner}`,
          title: `${owner}（${subset.length}）`,
          accentColor: owner === '我' ? this.store.accent() : '#6B7280',
          items: subset,
        });
      }
      return out;
    }

    const now = Date.now();
    const overdue = items.filter((t: ActionTaskItem): boolean => t.status !== 'done' && isTaskOverdue(t.dueAt, now));
    const today = items.filter((t: ActionTaskItem): boolean => t.status !== 'done' && !isTaskOverdue(t.dueAt, now) && isTaskDueToday(t.dueAt, now));
    const week = items.filter((t: ActionTaskItem): boolean => t.status !== 'done' && !isTaskOverdue(t.dueAt, now) && !isTaskDueToday(t.dueAt, now) && isTaskDueWithinDays(t.dueAt, 7, now));
    const later = items.filter((t: ActionTaskItem): boolean =>
      !overdue.includes(t) && !today.includes(t) && !week.includes(t));
    if (overdue.length) out.push({ key: 't:overdue', title: `已逾期（${overdue.length}）`, accentColor: '#D9383A', items: overdue });
    if (today.length) out.push({ key: 't:today', title: `今日闭环（${today.length}）`, accentColor: '#D97706', items: today });
    if (week.length) out.push({ key: 't:week', title: `未来 7 天（${week.length}）`, accentColor: '#2563EB', items: week });
    if (later.length) out.push({ key: 't:later', title: `后续 / 待定（${later.length}）`, accentColor: '#6B7280', items: later });
    return out;
  }

  private async triggerRefresh(): Promise<void> {
    this.refreshing = true;
    await this.store.actionTasks.syncAll();
    this.refreshing = false;
  }

  @Builder
  modeChip(id: string, label: string) {
    Button(label, { type: ButtonType.Normal })
      .height(30)
      .padding({ left: 12, right: 12 })
      .borderRadius(15)
      .fontSize(12)
      .fontWeight(this.groupBy === id ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.groupBy === id ? this.store.accentForeground() : $r('app.color.pigo_text'))
      .backgroundColor(this.groupBy === id ? this.store.accent() : $r('app.color.pigo_control'))
      .onClick(() => { this.groupBy = id; })
  }

  @Builder
  taskDeleteAction(item: ActionTaskItem) {
    Button('删除').width(70).height('100%').padding(0)
      .fontColor(Color.White).backgroundColor($r('app.color.pigo_error')).borderRadius(14)
      .onClick(() => { void this.store.actionTasks.deleteTask(item); })
  }

  @Builder
  taskRow(item: ActionTaskItem) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(item.status === 'done' ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
            .fontSize(21)
            .fontColor([item.status === 'done' ? $r('app.color.pigo_success') : quadrantColorHex(item.quadrant)])
        }.width(28).height(28).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText(item.status === 'done' ? '重新打开事项' : '标记已闭环')
          .onClick(() => { void this.store.actionTasks.toggleDone(item); })

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(item.title)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(item.status === 'done' ? $r('app.color.pigo_muted') : $r('app.color.pigo_text'))
              .decoration({ type: item.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None })
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Button(item.quadrant, { type: ButtonType.Normal })
              .height(22).padding({ left: 7, right: 7 }).borderRadius(6)
              .fontSize(11).fontWeight(FontWeight.Bold)
              .fontColor(quadrantColorHex(item.quadrant))
              .backgroundColor(quadrantTintHex(item.quadrant, this.store.darkMode))
              .onClick(() => {
                void this.store.actionTasks.updateQuadrant(item, nextQuadrant(item.quadrant as ActionQuadrant));
              })
          }.width('100%').alignItems(VerticalAlign.Top)

          if (item.plan) {
            Text(item.plan)
              .fontSize(12)
              .lineHeight(18)
              .fontColor($r('app.color.pigo_muted'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          Row({ space: 6 }) {
            Text(item.owner)
              .fontSize(11).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.pigo_text'))
              .backgroundColor($r('app.color.pigo_control'))
              .padding({ left: 7, right: 7, top: 2, bottom: 2 }).borderRadius(6)
            Text(formatDueShort(item.dueAt))
              .fontSize(11)
              .fontWeight(item.status !== 'done' && isTaskOverdue(item.dueAt) ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(item.status !== 'done' && isTaskOverdue(item.dueAt)
                ? $r('app.color.pigo_error')
                : $r('app.color.pigo_muted'))
            if (item.calendarEventId) {
              Text('已入日程').fontSize(10).fontColor(this.store.accent())
                .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6)
                .backgroundColor($r('app.color.pigo_control'))
            }
            Blank().layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Center)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').alignItems(VerticalAlign.Top)

      if (item.status !== 'done') {
        Row({ space: 8 }) {
          Button('+1天', { type: ButtonType.Normal })
            .height(26).padding({ left: 9, right: 9 }).borderRadius(8)
            .fontSize(11).fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { void this.store.actionTasks.postponeTask(item, 1); })
          Button('+3天', { type: ButtonType.Normal })
            .height(26).padding({ left: 9, right: 9 }).borderRadius(8)
            .fontSize(11).fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { void this.store.actionTasks.postponeTask(item, 3); })
          if (!item.calendarEventId || !item.calendarSynced) {
            Button(item.calendarEventId ? '重试日历同步' : '入日程', { type: ButtonType.Normal })
              .height(26).padding({ left: 9, right: 9 }).borderRadius(8)
              .fontSize(11).fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
              .onClick(() => { void this.store.actionTasks.syncSingleToCalendar(item); })
          }
          Blank().layoutWeight(1)
          Button('进会话跟进', { type: ButtonType.Normal })
            .height(26).padding({ left: 10, right: 10 }).borderRadius(8)
            .fontSize(11).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accent()).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { void this.store.actionTasks.followUp(item); })
        }.width('100%').padding({ left: 38 })
      }
    }.width('100%').padding(12)
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        this.modeChip('quadrant', '四象限')
        this.modeChip('owner', '按责任人')
        this.modeChip('time', '按时间')
        Blank().layoutWeight(1)
        Button(this.showDone ? '隐藏已闭环' : '已闭环', { type: ButtonType.Normal })
          .height(30).padding({ left: 9, right: 9 }).borderRadius(15)
          .fontSize(11)
          .fontColor(this.showDone ? this.store.accent() : $r('app.color.pigo_muted'))
          .backgroundColor($r('app.color.pigo_control'))
          .onClick(() => { this.showDone = !this.showDone; })
        Button('+ 新建', { type: ButtonType.Normal })
          .height(30).padding({ left: 10, right: 10 }).borderRadius(15)
          .fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.store.accentForeground())
          .backgroundColor(this.store.accent())
          .onClick(() => { this.store.actionTasks.openManualDraft(this.store.session.workspaceCwd); })
      }.width('100%').padding({ left: 16, right: 16, top: 4 })

      if (this.store.actionTasks.state.pendingCommit) {
        Button('重试待确认提交', { type: ButtonType.Normal })
          .enabled(!this.store.actionTasks.state.saving)
          .onClick(() => { void this.store.actionTasks.retryPendingCommit(); })
      }
      if (this.store.actionTasks.state.notice) {
        Row({ space: 8 }) {
          Text(this.store.actionTasks.state.notice).fontSize(12).fontColor(this.store.accent()).layoutWeight(1)
          Button('关闭', { type: ButtonType.Normal }).height(24).padding({ left: 8, right: 8 }).borderRadius(8)
            .fontSize(11).fontColor($r('app.color.pigo_muted')).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { this.store.actionTasks.state.notice = ''; })
        }.width('100%').padding({ left: 16, right: 16 })
      }

      if (this.store.actionTasks.state.error) {
        Text(this.store.actionTasks.state.error).fontSize(12).fontColor($r('app.color.pigo_error'))
          .width('100%').padding({ left: 16, right: 16 })
      }

      Refresh({ refreshing: $$this.refreshing }) {
        List({ space: 10 }) {
          if (this.groups().length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                Text(this.store.actionTasks.state.loading ? '正在同步事项…' :
                  (this.store.actionTasks.state.error ? '暂时无法确认事项列表' : '暂无待跟进事项'))
                  .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
                if (!this.store.actionTasks.state.loading && !this.store.actionTasks.state.error) {
                  Text('在 decisions 会话中聊完后点「拆解待办」，确认草案即可落盘到这里。')
                    .fontSize(13).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center)
                }
              }.width('100%').padding({ top: 48, bottom: 48, left: 24, right: 24 })
                .alignItems(HorizontalAlign.Center)
            }
          } else {
            ForEach(this.groups(), (group: TaskGroup) => {
              ListItem() {
                Row({ space: 6 }) {
                  Blank().width(4).height(14).borderRadius(2).backgroundColor(group.accentColor)
                  Text(group.title).fontSize(13).fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.pigo_text'))
                }.width('100%').padding({ top: 6, bottom: 2 })
              }
              ForEach(group.items, (item: ActionTaskItem) => {
                ListItem() {
                  this.taskRow(item)
                }.swipeAction({ end: this.taskDeleteAction(item) })
              }, (item: ActionTaskItem) => JSON.stringify([item.computerId, item.cwd, item.id, item.updatedAt, item.calendarEventId, item.calendarSynced]))
            }, (group: TaskGroup) => `${group.key}:${group.items.length}`)
          }
        }.width('100%').height('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: this.store.bottomContentClearance() + 16 })
          .edgeEffect(EdgeEffect.Spring)
      }.layoutWeight(1).onRefreshing(() => { void this.triggerRefresh(); })
    }.width('100%').height('100%')
  }
}
