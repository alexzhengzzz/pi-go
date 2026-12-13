import {
  ActionQuadrant,
  ActionTaskItem,
  ALL_QUADRANTS,
  formatDueShort,
  isTaskDueToday,
  isTaskDueWithinDays,
  isTaskOverdue,
  quadrantColorHex,
  quadrantHint,
  quadrantShortLabel,
  quadrantTitle,
  quadrantTintHex,
} from '../ActionTasks';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { themedCardSurface } from '../Immersive';
import { isPendingDecisionPlan } from '../DecisionCards';

interface TaskGroup {
  key: string;
  title: string;
  accentColor: string;
  items: ActionTaskItem[];
  quadrant?: ActionQuadrant;
}

interface BoardRow {
  key: string;
  kind: 'header' | 'task';
  title: string;
  accentColor: string;
  count: number;
  showResetFilter: boolean;
  task?: ActionTaskItem;
  quadrant?: ActionQuadrant;
}

@ComponentV2
export struct ActionBoardView {
  @Param @Require store: PiGoPageStore;
  @Param embedded: boolean = false;
  @Local private groupBy: string = 'quadrant';
  @Local private selectedQuadrant: string = '';
  @Local private refreshing: boolean = false;
  @Local private dragTaskId: string = '';
  @Local private dropQuadrant: string = '';

  aboutToAppear(): void {
    void this.store.actionTasks.syncAll();
  }

  private visibleTasks(): ActionTaskItem[] {
    const showDone = this.store.actionTasks.state.showCompleted;
    const recent = this.store.actionTasks.state.recentlyDoneIds;
    return this.store.actionTasks.state.tasks.filter((t: ActionTaskItem): boolean =>
      showDone || t.status !== 'done' || recent.includes(t.id));
  }

  private tasksInQuadrant(q: ActionQuadrant): ActionTaskItem[] {
    return this.visibleTasks().filter((t: ActionTaskItem): boolean => t.quadrant === q);
  }

  private toggleQuadrantFilter(q: ActionQuadrant): void {
    this.selectedQuadrant = this.selectedQuadrant === q ? '' : q;
  }

  private groups(): TaskGroup[] {
    const items = this.visibleTasks();
    const out: TaskGroup[] = [];
    if (this.groupBy === 'quadrant') {
      const targetQuadrants: ActionQuadrant[] = this.selectedQuadrant
        ? [this.selectedQuadrant as ActionQuadrant]
        : ALL_QUADRANTS;
      for (const q of targetQuadrants) {
        const subset = items.filter((t: ActionTaskItem): boolean => t.quadrant === q);
        if (subset.length > 0) {
          out.push({
            key: `q:${q}`,
            title: `${quadrantTitle(q)}`,
            accentColor: quadrantColorHex(q),
            items: subset,
            quadrant: q,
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
          title: owner,
          accentColor: owner === '我' ? this.store.accent() : '#6B7280',
          items: subset,
        });
      }
      return out;
    }

    const now = Date.now();
    const recent = this.store.actionTasks.state.recentlyDoneIds;
    const inActiveBucket = (t: ActionTaskItem): boolean => t.status !== 'done' || recent.includes(t.id);
    const overdue = items.filter((t: ActionTaskItem): boolean => inActiveBucket(t) && isTaskOverdue(t.dueAt, now));
    const today = items.filter((t: ActionTaskItem): boolean => inActiveBucket(t) && !isTaskOverdue(t.dueAt, now) && isTaskDueToday(t.dueAt, now));
    const week = items.filter((t: ActionTaskItem): boolean => inActiveBucket(t) && !isTaskOverdue(t.dueAt, now) && !isTaskDueToday(t.dueAt, now) && isTaskDueWithinDays(t.dueAt, 7, now));
    const later = items.filter((t: ActionTaskItem): boolean =>
      !overdue.includes(t) && !today.includes(t) && !week.includes(t));
    if (overdue.length) out.push({ key: 't:overdue', title: '已逾期', accentColor: '#D9383A', items: overdue });
    if (today.length) out.push({ key: 't:today', title: '今日闭环', accentColor: '#D97706', items: today });
    if (week.length) out.push({ key: 't:week', title: '未来 7 天', accentColor: '#2563EB', items: week });
    if (later.length) out.push({ key: 't:later', title: '后续 / 待定', accentColor: '#6B7280', items: later });
    return out;
  }

  private boardRows(): BoardRow[] {
    const rows: BoardRow[] = [];
    const groups = this.groups();
    for (let groupIndex = 0; groupIndex < groups.length; groupIndex++) {
      const group = groups[groupIndex];
      const showReset = !!this.selectedQuadrant && groupIndex === 0;
      rows.push({
        key: `h:${group.key}:${group.items.length}:${showReset ? 1 : 0}`,
        kind: 'header',
        title: group.title,
        accentColor: group.accentColor,
        count: group.items.length,
        showResetFilter: showReset,
        quadrant: group.quadrant,
      });
      for (const item of group.items) {
        rows.push({
          key: `t:${group.key}:${item.id}:${item.updatedAt}:${item.status}:${item.quadrant}:${item.dueAt}:${item.calendarSynced}:${item.title}:${item.owner}`,
          kind: 'task',
          title: '',
          accentColor: group.accentColor,
          count: 0,
          showResetFilter: false,
          task: item,
        });
      }
    }
    return rows;
  }

  private async triggerRefresh(): Promise<void> {
    this.refreshing = true;
    this.store.actionTasks.clearRecentlyDone();
    await this.store.actionTasks.syncAll();
    this.refreshing = false;
  }

  private beginTaskDrag(item: ActionTaskItem, event: DragEvent): void {
    const record = new unifiedDataChannel.PlainText();
    record.textContent = item.id;
    event.setData(new unifiedDataChannel.UnifiedData(record));
    this.dragTaskId = item.id;
    this.dropQuadrant = '';
  }

  private taskDragInfo(item: ActionTaskItem, event: DragEvent): DragItemInfo {
    this.beginTaskDrag(item, event);
    const info: DragItemInfo = { builder: (): void => { this.taskDragPreview(item) } };
    return info;
  }

  private endTaskDrag(): void {
    this.dragTaskId = '';
    this.dropQuadrant = '';
  }

  private dropTaskOnQuadrant(q: ActionQuadrant, event: DragEvent): void {
    this.dropQuadrant = '';
    let id = '';
    try {
      const records = event.getData().getRecords();
      if (records.length > 0) id = (records[0] as unifiedDataChannel.PlainText).textContent;
    } catch {
      return;
    }
    if (!id) return;
    const task = this.store.actionTasks.state.tasks.find((t: ActionTaskItem): boolean => t.id === id);
    if (!task || task.quadrant === q) return;
    void this.store.actionTasks.updateQuadrant(task, q);
    this.store.actionTasks.state.notice = `已移入「${quadrantTitle(q)}」`;
  }

  private headerDragEnter(row: BoardRow): void {
    const q = row.quadrant;
    if (q && this.dragTaskId) this.dropQuadrant = q;
  }

  private headerDragLeave(row: BoardRow): void {
    const q = row.quadrant;
    if (q && this.dropQuadrant === q) this.dropQuadrant = '';
  }

  private headerDrop(row: BoardRow, event: DragEvent): void {
    const q = row.quadrant;
    if (q) this.dropTaskOnQuadrant(q, event);
  }

  @Builder
  taskDragPreview(item: ActionTaskItem) {
    Row({ space: 8 }) {
      Blank().width(8).height(8).borderRadius(4).backgroundColor(quadrantColorHex(item.quadrant))
      Text(item.title)
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 200 })
    }
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(12)
    .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    .border({ width: 1, color: quadrantColorHex(item.quadrant) })
  }

  @Builder
  segmentButton(id: string, label: string) {
    Button(label, { type: ButtonType.Normal })
      .layoutWeight(1)
      .height(32)
      .borderRadius(9)
      .fontSize(13)
      .fontWeight(this.groupBy === id ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.groupBy === id ? this.store.accentForeground() : $r('app.color.pigo_muted'))
      .backgroundColor(this.groupBy === id ? this.store.accent() : Color.Transparent)
      .onClick(() => {
        this.groupBy = id;
        if (id !== 'quadrant') this.selectedQuadrant = '';
      })
  }

  @Builder
  matrixCell(q: ActionQuadrant) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Blank().width(7).height(7).borderRadius(4).backgroundColor(quadrantColorHex(q))
        Text(quadrantShortLabel(q))
          .fontSize(13).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.pigo_text'))
          .layoutWeight(1)
          .maxLines(1)
        Text(`${this.tasksInQuadrant(q).length}`)
          .fontSize(12).fontWeight(FontWeight.Bold)
          .fontColor(this.tasksInQuadrant(q).length > 0 ? quadrantColorHex(q) : $r('app.color.pigo_muted'))
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(9)
          .backgroundColor(quadrantTintHex(q, this.store.darkMode))
      }.width('100%').alignItems(VerticalAlign.Center)

      Text(this.dragTaskId ? '松手即可移入该象限' : quadrantHint(q))
        .fontSize(11)
        .fontColor(this.dragTaskId ? quadrantColorHex(q) : $r('app.color.pigo_muted'))
        .opacity(0.85)
        .width('100%')

      if (this.tasksInQuadrant(q).length === 0) {
        Text(this.dragTaskId ? '拖到这里' : '空闲')
          .fontSize(12)
          .fontColor(this.dragTaskId ? quadrantColorHex(q) : $r('app.color.pigo_muted'))
          .opacity(this.dragTaskId ? 0.9 : 0.45)
          .padding({ top: 14, bottom: 10 })
          .width('100%')
      } else {
        Column({ space: 6 }) {
          ForEach(this.tasksInQuadrant(q).slice(0, 4), (item: ActionTaskItem) => {
            Row({ space: 6 }) {
              Blank().width(4).height(4).borderRadius(2)
                .backgroundColor(item.status === 'done' ? $r('app.color.pigo_success') : quadrantColorHex(q))
              Text(item.title)
                .fontSize(12)
                .fontColor(item.status === 'done' ? $r('app.color.pigo_muted') : $r('app.color.pigo_text'))
                .decoration({ type: item.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(item.owner)
                .fontSize(10)
                .fontColor($r('app.color.pigo_muted'))
                .maxLines(1)
            }.width('100%').alignItems(VerticalAlign.Center)
              .padding({ top: 3, bottom: 3 })
              .opacity(this.dragTaskId === item.id ? 0.35 : 1)
              .draggable(true)
              .onDragStart((event: DragEvent) => this.taskDragInfo(item, event))
              .onDragEnd(() => { this.endTaskDrag(); })
              .onClick(() => { this.store.actionTasks.openTaskEditor(item); })
          }, (item: ActionTaskItem) => `${item.id}:${item.updatedAt}:${item.status}:${item.title}:${item.owner}`)
          if (this.tasksInQuadrant(q).length > 4) {
            Text(`还有 ${this.tasksInQuadrant(q).length - 4} 项`)
              .fontSize(10).fontColor(quadrantColorHex(q)).fontWeight(FontWeight.Medium)
              .width('100%')
          }
        }.width('100%').padding({ top: 4 })
      }
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 160 })
    .padding(12)
    .borderRadius(16)
    .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    .border({
      width: this.dropQuadrant === q ? 2 : (this.selectedQuadrant === q ? 1.5 : (this.dragTaskId ? 1 : 0.5)),
      color: this.dropQuadrant === q || this.selectedQuadrant === q || this.dragTaskId
        ? quadrantColorHex(q)
        : $r('app.color.pigo_line'),
      style: this.dragTaskId && this.dropQuadrant !== q ? BorderStyle.Dashed : BorderStyle.Solid,
    })
    .alignItems(HorizontalAlign.Start)
    .allowDrop([uniformTypeDescriptor.UniformDataType.PLAIN_TEXT])
    .onDragEnter(() => { if (this.dragTaskId) this.dropQuadrant = q; })
    .onDragLeave(() => { if (this.dropQuadrant === q) this.dropQuadrant = ''; })
    .onDrop((event: DragEvent) => { this.dropTaskOnQuadrant(q, event); })
    .onClick(() => { this.toggleQuadrantFilter(q); })
  }

  @Builder
  quadrantMatrix() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        this.matrixCell('Q1')
        this.matrixCell('Q2')
      }.width('100%').alignItems(VerticalAlign.Top)
      Row({ space: 10 }) {
        this.matrixCell('Q3')
        this.matrixCell('Q4')
      }.width('100%').alignItems(VerticalAlign.Top)
    }.width('100%').padding({ top: 4, bottom: 6 })
  }

  @Builder
  taskSwipeActions(item: ActionTaskItem) {
    Row({ space: 6 }) {
      if (item.status !== 'done') {
        Button('+1天').width(62).height('100%').padding(0)
          .fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.store.accentForeground()).backgroundColor(this.store.accent()).borderRadius(14)
          .onClick(() => { void this.store.actionTasks.postponeTask(item, 1); })
      }
      Button('删除').width(62).height('100%').padding(0)
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor(Color.White).backgroundColor($r('app.color.pigo_error')).borderRadius(14)
        .onClick(() => { void this.store.actionTasks.deleteTask(item); })
    }.padding({ left: 6 })
  }

  @Builder
  taskRow(item: ActionTaskItem) {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph(item.status === 'done' ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
          .fontSize(22)
          .fontColor([item.status === 'done' ? $r('app.color.pigo_success') : quadrantColorHex(item.quadrant)])
      }.width(30).height(30).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(item.status === 'done' ? '重新打开事项' : '标记已闭环')
        .onClick(() => { void this.store.actionTasks.toggleDone(item); })

      Column({ space: 5 }) {
        Row({ space: 8 }) {
          Text(item.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(item.status === 'done' ? $r('app.color.pigo_muted') : $r('app.color.pigo_text'))
            .decoration({ type: item.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.groupBy !== 'quadrant') {
            Text(quadrantShortLabel(item.quadrant))
              .fontSize(10).fontWeight(FontWeight.Medium)
              .fontColor(quadrantColorHex(item.quadrant))
              .backgroundColor(quadrantTintHex(item.quadrant, this.store.darkMode))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6)
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        if (item.plan) {
          Text(item.plan)
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.pigo_muted'))
            .opacity(0.85)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        Row({ space: 8 }) {
          Text(item.owner)
            .fontSize(11).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_muted'))
          Text('·').fontSize(11).fontColor($r('app.color.pigo_muted')).opacity(0.5)
          Text(formatDueShort(item.dueAt))
            .fontSize(11)
            .fontWeight(item.status !== 'done' && isTaskOverdue(item.dueAt) ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(item.status !== 'done' && isTaskOverdue(item.dueAt)
              ? $r('app.color.pigo_error')
              : $r('app.color.pigo_muted'))
          if (isPendingDecisionPlan(item.plan) && item.status !== 'done') {
            Text('待决策').fontSize(10).fontWeight(FontWeight.Medium).fontColor('#D97706')
              .padding({ left: 6, right: 6, top: 1, bottom: 1 }).borderRadius(5)
              .backgroundColor(this.store.darkMode ? '#3B2811' : '#FEF3E2')
          }
          if (item.calendarSynced) {
            Text('已入日程').fontSize(10).fontColor(this.store.accent())
              .padding({ left: 6, right: 6, top: 1, bottom: 1 }).borderRadius(5)
              .backgroundColor(this.store.accentTint())
          }
        }.width('100%').alignItems(VerticalAlign.Center)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .onClick(() => { this.store.actionTasks.openTaskEditor(item); })

      if (item.status !== 'done') {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.message')).fontSize(16).fontColor([this.store.accent()])
        }.width(34).height(34).padding(0).borderRadius(17)
          .backgroundColor(this.store.accentTint())
          .accessibilityText('进会话跟进')
          .onClick(() => { void this.store.actionTasks.followUp(item); })
      }
    }.width('100%').padding({ left: 14, right: 12, top: 13, bottom: 13 })
      .alignItems(VerticalAlign.Center)
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
      .opacity(this.dragTaskId === item.id ? 0.35 : 1)
      .draggable(true)
      .onDragStart((event: DragEvent) => this.taskDragInfo(item, event))
      .onDragEnd(() => { this.endTaskDrag(); })
  }

  build() {
    Refresh({ refreshing: $$this.refreshing }) {
      List({ space: 10 }) {
        ListItem() {
          Row({ space: 4 }) {
            this.segmentButton('quadrant', '四象限')
            this.segmentButton('owner', '责任人')
            this.segmentButton('time', '时间')
          }.width('100%').padding(3).borderRadius(12)
            .backgroundColor($r('app.color.pigo_control'))
        }

        if (this.store.actionTasks.state.notice) {
          ListItem() {
            Row({ space: 8 }) {
              Text(this.store.actionTasks.state.notice).fontSize(12).fontColor(this.store.accent()).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.store.actionTasks.state.undoTaskId) {
                Button('撤销', { type: ButtonType.Normal })
                  .height(24).padding({ left: 10, right: 10 }).borderRadius(8)
                  .fontSize(12).fontWeight(FontWeight.Medium)
                  .fontColor(this.store.accentForeground())
                  .backgroundColor(this.store.accent())
                  .onClick(() => { void this.store.actionTasks.undoLastDone(); })
              }
              Button({ type: ButtonType.Normal }) {
                SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor([$r('app.color.pigo_muted')])
              }.width(24).height(24).padding(0).backgroundColor(Color.Transparent)
                .onClick(() => { this.store.actionTasks.clearNotice(); })
            }.width('100%').padding({ left: 4, right: 4 }).alignItems(VerticalAlign.Center)
          }
        }

        if (this.store.actionTasks.state.error) {
          ListItem() {
            Text(this.store.actionTasks.state.error).fontSize(12).fontColor($r('app.color.pigo_error'))
              .width('100%').padding({ left: 4, right: 4 })
          }
        }

        if (this.groupBy === 'quadrant') {
          ListItem() {
            this.quadrantMatrix()
          }
        }

        if (this.boardRows().length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              Text(this.selectedQuadrant ? '该象限暂无事项' : '暂无待跟进事项')
                .fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
              Text('在 decisions 会话中聊完后点「拆解待办」，确认草案即可落盘到这里。')
                .fontSize(12).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center)
                .constraintSize({ maxWidth: 260 })
            }.width('100%').padding({ top: 32, bottom: 32 })
              .alignItems(HorizontalAlign.Center)
          }
        } else {
          ForEach(this.boardRows(), (row: BoardRow) => {
            if (row.kind === 'header') {
              ListItem() {
                Row({ space: 6 }) {
                  Blank().width(4).height(13).borderRadius(2).backgroundColor(row.accentColor)
                  Text(row.title).fontSize(13).fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.pigo_text'))
                  Text(`${row.count}`).fontSize(12).fontColor($r('app.color.pigo_muted'))
                  Blank().layoutWeight(1)
                  if (row.showResetFilter) {
                    Button('查看全部', { type: ButtonType.Normal })
                      .height(24).padding({ left: 8, right: 8 }).borderRadius(8)
                      .fontSize(11).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
                      .onClick(() => { this.selectedQuadrant = ''; })
                  }
                }.width('100%').padding({ top: 8, bottom: 2, left: 2, right: 2 })
                  .borderRadius(8)
                  .backgroundColor(row.quadrant && this.dropQuadrant === row.quadrant
                    ? quadrantTintHex(row.quadrant, this.store.darkMode)
                    : Color.Transparent)
                  .allowDrop(row.quadrant ? [uniformTypeDescriptor.UniformDataType.PLAIN_TEXT] : null)
                  .onDragEnter(() => { this.headerDragEnter(row); })
                  .onDragLeave(() => { this.headerDragLeave(row); })
                  .onDrop((event: DragEvent) => { this.headerDrop(row, event); })
              }
            } else if (row.task) {
              ListItem() {
                this.taskRow(row.task)
              }.swipeAction({ end: this.taskSwipeActions(row.task), edgeEffect: SwipeEdgeEffect.None })
            }
          }, (row: BoardRow) => row.key)
        }
      }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
        .contentStartOffset(this.embedded ? 6 : (this.store.topContentClearance() + 6))
        .contentEndOffset(this.embedded ? (this.store.bottomPad() + 88) : (this.store.bottomContentClearance() + 24))
        .padding({ left: 16, right: 16 })
    }.width('100%').height('100%').onRefreshing(() => { void this.triggerRefresh(); })
  }
}
