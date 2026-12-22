import {
  ActionQuadrant,
  ActionTaskItem,
  ALL_QUADRANTS,
  formatDueShort,
  taskTimeGroups,
  isTaskOverdue,
  quadrantColorHex,
  quadrantHint,
  quadrantShortLabel,
  quadrantTitle,
  quadrantTintHex,
} from '../ActionTasks';
import { taskStartReminder } from '../TodayAgenda';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { SectionTab } from './SectionTab';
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
  groupKey: string;
  first: boolean;
  last: boolean;
  task?: ActionTaskItem;
  quadrant?: ActionQuadrant;
}

@ComponentV2
export struct ActionBoardView {
  @Param @Require store: PiGoPageStore;
  @Param embedded: boolean = false;
  @Local private collapsed: string[] = [];
  private listScroller: Scroller = new Scroller();
  private locateTimer: number = -1;
  private clockTimer: number = -1;
  private recentTimer: number = -1;

  aboutToAppear(): void {
    this.store.actionTasks.state.boardNow = Date.now();
    this.clockTimer = setInterval(() => { this.store.actionTasks.state.boardNow = Date.now(); }, 30000);
  }

  aboutToDisappear(): void {
    clearInterval(this.clockTimer);
    clearTimeout(this.locateTimer);
    clearTimeout(this.recentTimer);
    this.store.actionTasks.clearRecentlyDone();
  }

  private async toggleTask(item: ActionTaskItem): Promise<void> {
    await this.store.actionTasks.toggleDone(item);
    clearTimeout(this.recentTimer);
    if (this.store.actionTasks.state.recentlyDoneIds.length) {
      this.recentTimer = setTimeout(() => { this.store.actionTasks.clearRecentlyDone(); }, 3500);
    }
  }

  @Local private selectedQuadrant: string = '';
  @Local private refreshing: boolean = false;
  @Local private dragTaskId: string = '';
  @Local private dropQuadrant: string = '';

  private visibleTasks(): ActionTaskItem[] {
    const recent = this.store.actionTasks.state.recentlyDoneIds;
    return this.store.actionTasks.boardTasks().filter((t: ActionTaskItem): boolean =>
      t.status !== 'done' || recent.includes(t.id));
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
    if (this.store.actionTasks.state.boardView === 'quadrant') {
      const targetQuadrants: ActionQuadrant[] = this.selectedQuadrant
        ? [this.selectedQuadrant as ActionQuadrant]
        : ALL_QUADRANTS;
      for (const q of targetQuadrants) {
        const subset = items.filter((t: ActionTaskItem): boolean => t.quadrant === q);
        if (subset.length > 0) {
          out.push({
            key: `q:${q}`,
            title: `${quadrantTitle(q)}`,
            accentColor: quadrantColorHex(q, this.store.darkMode),
            items: subset,
            quadrant: q,
          });
        }
      }
      return out;
    }

    if (this.store.actionTasks.state.boardView === 'owner') {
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
          accentColor: '',
          items: subset,
        });
      }
      return out;
    }

    for (const bucket of taskTimeGroups(items, this.store.actionTasks.state.boardNow)) {
      out.push({
        key: bucket.key, title: bucket.title, items: bucket.items,
        accentColor: '',
      });
    }
    return out;
  }

  private boardRows(): BoardRow[] {
    const rows: BoardRow[] = [];
    const groups = this.groups();
    if (this.store.actionTasks.state.showCompleted) {
      const recent = this.store.actionTasks.state.recentlyDoneIds;
      const done = this.store.actionTasks.boardTasks().filter((item: ActionTaskItem): boolean =>
        item.status === 'done' && !recent.includes(item.id) &&
        (!this.selectedQuadrant || item.quadrant === this.selectedQuadrant))
        .sort((a: ActionTaskItem, b: ActionTaskItem): number => b.completedAt - a.completedAt);
      if (done.length) groups.push({ key: 'done', title: '已完成', items: done, accentColor: '' });
    }
    for (const group of groups) {
      const folded = this.collapsed.includes(group.key);
      const count = group.items.filter((item: ActionTaskItem): boolean =>
        group.key === 'done' || item.status !== 'done').length;
      rows.push({
        key: `h:${group.key}:${count}:${folded}:${group.accentColor}`,
        kind: 'header',
        title: group.title,
        accentColor: group.accentColor,
        count: count,
        groupKey: group.key, first: false, last: false,
        quadrant: group.quadrant,
      });
      if (folded) continue;
      for (const item of group.items) {
        const first = item === group.items[0];
        const last = item === group.items[group.items.length - 1];
        rows.push({
          key: `t:${first}:${last}:${group.key}:${item.id}:${item.updatedAt}:${item.status}:${item.quadrant}:${item.dueAt}:${item.calendarSynced}:${item.title}:${item.owner}`,
          kind: 'task',
          title: '',
          accentColor: group.accentColor,
          count: 0,
          groupKey: group.key, first: first, last: last,
          task: item,
        });
      }
    }
    return rows;
  }

  private locateSavedTask(): void {
    const id = this.store.actionTasks.state.locateTaskId;
    if (!id) return;
    this.selectedQuadrant = '';
    const group = this.groups().find((g: TaskGroup): boolean =>
      g.items.some((task: ActionTaskItem): boolean => task.id === id));
    if (group) this.collapsed = this.collapsed.filter((key: string): boolean => key !== group.key);
    this.store.actionTasks.clearNotice();
    clearTimeout(this.locateTimer);
    this.locateTimer = setTimeout(() => {
      const index = this.boardRows().findIndex((row: BoardRow): boolean => row.task?.id === id);
      const state = this.store.actionTasks.state;
      const offset = 1 + (state.error ? 1 : 0) + (state.boardView === 'quadrant' ? 1 : 0);
      if (index >= 0) this.listScroller.scrollToIndex(index + offset, this.store.themeMotionEnabled, ScrollAlign.CENTER);
    }, 50);
  }

  private async arrangeToday(taskId: string = ''): Promise<void> {
    await this.store.actionTasks.arrangeToday(taskId);
    this.collapsed = this.collapsed.filter((key: string): boolean => key !== 'today');
  }

  private async triggerRefresh(): Promise<void> {
    this.refreshing = true;
    this.store.actionTasks.clearRecentlyDone();
    try {
      await this.store.reconcileWidgetToggles();
    } finally {
      this.refreshing = false;
    }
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
    this.store.actionTasks.clearNotice();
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
      Blank().width(8).height(8).borderRadius(4).backgroundColor(quadrantColorHex(item.quadrant, this.store.darkMode))
      Text(item.title).fontFamily($r('app.string.reading_font'))
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 200 })
    }
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(12)
    .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    .border({ width: 1, color: quadrantColorHex(item.quadrant, this.store.darkMode) })
  }

  @Builder
  segmentButton(id: string, label: string) {
    SectionTab({
      tabId: `todo-view-${id}`, label: label, selected: this.store.actionTasks.state.boardView === id,
      accent: this.store.accent(),
      onSelect: (): void => {
        void this.store.actionTasks.selectBoardView(id);
        if (id !== 'quadrant') this.selectedQuadrant = '';
      }
    }).layoutWeight(1)
  }

  @Builder
  matrixCell(q: ActionQuadrant) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Blank().width(7).height(7).borderRadius(4).backgroundColor(quadrantColorHex(q, this.store.darkMode))
        Text(quadrantShortLabel(q))
          .fontFamily($r('app.string.reading_font')).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text'))
          .layoutWeight(1)
          .maxLines(1)
        Text(`${this.tasksInQuadrant(q).length}`)
          .fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.tasksInQuadrant(q).length > 0 ? quadrantColorHex(q, this.store.darkMode) : $r('app.color.pigo_muted'))
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(9)
          .backgroundColor(quadrantTintHex(q, this.store.darkMode))
      }.width('100%').alignItems(VerticalAlign.Center)

      Text(this.dragTaskId ? '松手即可移入该象限' : quadrantHint(q))
        .fontSize(12)
        .fontColor(this.dragTaskId ? quadrantColorHex(q, this.store.darkMode) : $r('app.color.pigo_muted'))
        .opacity(0.85)
        .width('100%')

      if (this.tasksInQuadrant(q).length === 0) {
        Text(this.dragTaskId ? '拖到这里' : '空闲')
          .fontSize(12)
          .fontColor(this.dragTaskId ? quadrantColorHex(q, this.store.darkMode) : $r('app.color.pigo_muted'))
          .opacity(this.dragTaskId ? 1 : 0.85)
          .padding({ top: 5, bottom: 4 })
          .width('100%')
      } else {
        Column({ space: 6 }) {
          ForEach(this.tasksInQuadrant(q).slice(0, 1), (item: ActionTaskItem) => {
            Row({ space: 6 }) {
              Blank().width(4).height(4).borderRadius(2)
                .backgroundColor(item.status === 'done' ? $r('app.color.pigo_success') : quadrantColorHex(q, this.store.darkMode))
              Text(item.title).fontFamily($r('app.string.reading_font'))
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
        }.width('100%').padding({ top: 4 })
      }
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 98 })
    .padding(12)
    .borderRadius(16)
    .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    .border({
      width: this.dropQuadrant === q ? 2 : (this.selectedQuadrant === q ? 1.5 : (this.dragTaskId ? 1 : 0.5)),
      color: this.dropQuadrant === q || this.selectedQuadrant === q || this.dragTaskId
        ? quadrantColorHex(q, this.store.darkMode)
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
    }.width('100%').padding({ top: 12, bottom: 6 })
  }

  @Builder
  taskSwipeActions(item: ActionTaskItem) {
    Row({ space: 6 }) {
      if (item.status !== 'done') {
        if (isTaskOverdue(item.dueAt, this.store.actionTasks.state.boardNow)) {
          Button('排今天').width(68).height('100%').padding(0)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accent()).backgroundColor(this.store.accentTint()).borderRadius(14)
            .enabled(!this.store.actionTasks.state.saving)
            .onClick(() => { void this.arrangeToday(item.id); })
        }
        Button('+1天').width(62).height('100%').padding(0)
          .fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.store.accentForeground()).backgroundColor(this.store.accent()).borderRadius(14)
          .onClick(() => { void this.store.actionTasks.postponeTask(item, 1); })
      }
      Button(item.status === 'done' ? '详情' : '改期').width(62).height('100%').padding(0)
        .fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control')).borderRadius(14)
        .onClick(() => { this.store.actionTasks.openTaskEditor(item, item.status !== 'done'); })
    }.padding({ left: 6 })
  }

  private metadata(item: ActionTaskItem): string {
    const parts: string[] = [];
    const now = this.store.actionTasks.state.boardNow;
    if (item.dueAt) {
      const late = item.status !== 'done' && isTaskOverdue(item.dueAt, now);
      if (item.status !== 'done' && item.calendarSynced && taskStartReminder(item)) {
        parts.push(formatDueShort(item.remindAt, now) + ' 提醒', item.dueAt.slice(-5) + ' 截止');
      } else {
        parts.push((late && this.store.actionTasks.state.boardView !== 'time' ? '逾期 ' : '') +
          formatDueShort(item.dueAt, now));
      }
    }
    if (isPendingDecisionPlan(item.plan) && item.status !== 'done') parts.push('待决策');
    if (item.owner && item.owner !== '我' && (this.store.actionTasks.state.boardView !== 'owner' ||
      item.status === 'done')) parts.push(item.owner);
    return parts.join(' · ');
  }

  @Builder
  taskRow(item: ActionTaskItem, first: boolean, last: boolean) {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph(item.status === 'done' ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
          .fontSize(22)
          .fontColor([item.status === 'done' ? $r('app.color.pigo_success') : $r('app.color.pigo_muted')])
      }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(item.status === 'done' ? '重新打开事项' : '标记完成')
        .onClick(() => { void this.toggleTask(item); })

      Column({ space: 5 }) {
        Text(item.title).fontFamily($r('app.string.reading_font'))
          .fontSize(17).lineHeight(24).lineBreakStrategy(LineBreakStrategy.BALANCED).fontWeight(FontWeight.Medium)
          .fontColor(item.status === 'done' ? $r('app.color.pigo_muted') : $r('app.color.pigo_text'))
          .decoration({ type: item.status === 'done' ? TextDecorationType.LineThrough : TextDecorationType.None })
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        if (this.metadata(item)) {
          Text(this.metadata(item)).fontSize(12)
            .fontColor(item.status !== 'done' && isTaskOverdue(item.dueAt, this.store.actionTasks.state.boardNow)
              ? $r('app.color.pigo_error') : $r('app.color.pigo_muted'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        .onClick(() => { this.store.actionTasks.openTaskEditor(item); })

      if (item.status !== 'done') {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.message')).fontSize(16).fontColor([this.store.accent()])
        }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('进会话跟进')
          .onClick(() => { void this.store.actionTasks.followUp(item); })
      }
    }.width('100%').padding({ top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.store.palette().cardBg)
      .borderRadius({
        topLeft: first ? 8 : 0, topRight: first ? 8 : 0,
        bottomLeft: last ? 8 : 0, bottomRight: last ? 8 : 0
      })
      .border({ width: { bottom: last ? 0 : 0.5 }, color: $r('app.color.pigo_line') })
      .opacity(this.dragTaskId === item.id ? 0.35 : 1)
      .draggable(this.store.actionTasks.state.boardView === 'quadrant')
      .onDragStart((event: DragEvent) => this.taskDragInfo(item, event))
      .onDragEnd(() => { this.endTaskDrag(); })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Refresh({ refreshing: $$this.refreshing }) {
        List({ space: 0, scroller: this.listScroller }) {
          ListItem() {
            Row() {
              this.segmentButton('time', '按时间')
              this.segmentButton('quadrant', '四象限')
              this.segmentButton('owner', '责任人')
            }.width('100%')
          }

          if (this.store.actionTasks.state.error) {
            ListItem() {
              Text(this.store.actionTasks.state.error).fontSize(12).fontColor($r('app.color.pigo_error'))
                .width('100%').padding({ left: 4, right: 4, top: 8 })
            }
          }

          if (this.store.actionTasks.state.boardView === 'quadrant') {
            ListItem() {
              this.quadrantMatrix()
            }
            if (this.selectedQuadrant) {
              ListItem() {
                Button('查看全部').height(36).fontSize(13).fontColor(this.store.accent())
                  .backgroundColor(Color.Transparent).onClick(() => { this.selectedQuadrant = ''; })
              }
            }
          }

          if (this.boardRows().length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                Text(this.selectedQuadrant ? '该象限暂无事项' : '暂无待跟进事项')
                  .fontFamily($r('app.string.reading_font')).fontSize(19).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
                Text('点右上角「+」新建待办，事项保存在本机。')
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
                    if (row.quadrant) {
                      Blank().width(4).height(13).borderRadius(2).backgroundColor(row.accentColor)
                    }
                    Text(row.title).fontFamily($r('app.string.reading_font')).fontSize(16).fontWeight(FontWeight.Medium).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .fontColor(row.groupKey === 'overdue' ? $r('app.color.pigo_error') : this.store.accent())
                    Text(`${row.count}`).fontSize(13).fontFeature('"tnum" 1').fontColor($r('app.color.pigo_muted'))
                    Divider().layoutWeight(1).margin({ left: 6, right: 6 }).color($r('app.color.pigo_line'))
                    if (row.groupKey === 'overdue' && row.count > 0) {
                      Button(this.store.actionTasks.state.arranging ? '查找空档中…' : '安排到今天')
                        .id('todo-arrange-today').height(32).padding({ left: 12, right: 12 })
                        .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.store.accent())
                        .backgroundColor(this.store.accentTint()).enabled(!this.store.actionTasks.state.saving)
                        .accessibilityText('安排逾期待办到今天并开启系统日历提醒')
                        .onClick(() => { void this.arrangeToday(); })
                    }
                    SymbolGlyph(this.collapsed.includes(row.groupKey) ? $r('sys.symbol.chevron_right') :
                      $r('sys.symbol.chevron_down')).fontSize(12).fontColor([$r('app.color.pigo_muted')])
                  }.width('100%').constraintSize({ minHeight: 44 }).padding({ left: 4, right: 12 })
                    .onClick(() => {
                      this.collapsed = this.collapsed.includes(row.groupKey)
                        ? this.collapsed.filter((key: string): boolean => key !== row.groupKey)
                        : this.collapsed.concat([row.groupKey]);
                    })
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
                  this.taskRow(row.task, row.first, row.last)
                }.swipeAction({ end: this.taskSwipeActions(row.task), edgeEffect: SwipeEdgeEffect.None })
              }
            }, (row: BoardRow) => row.key)
          }
        }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
          .contentStartOffset(this.embedded ? 4 : (this.store.topContentClearance() + 6))
          .contentEndOffset(this.embedded ? (this.store.bottomPad() + 72) : (this.store.bottomContentClearance() + 80))
          .padding({ left: 16, right: 16 })
      }.width('100%').height('100%').onRefreshing(() => { void this.triggerRefresh(); })
      if (this.store.actionTasks.state.notice) {
        Row({ space: 8 }) {
          Text(this.store.actionTasks.state.notice).fontSize(12).fontColor(this.store.accent()).layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.store.actionTasks.state.locateTaskId) {
            Button('定位').height(36).fontSize(13).fontColor(this.store.accent())
              .backgroundColor(this.store.accentTint()).onClick(() => { this.locateSavedTask(); })
          }
          if (this.store.actionTasks.state.undoTaskId) {
            Button('撤销', { type: ButtonType.Normal })
              .height(36).padding({ left: 10, right: 10 }).borderRadius(8)
              .fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(this.store.accentForeground())
              .backgroundColor(this.store.accent())
              .onClick(() => { void this.store.actionTasks.undoLastDone(); })
          }
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor([$r('app.color.pigo_muted')])
          }.width(36).height(36).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('关闭提示')
            .onClick(() => { this.store.actionTasks.clearNotice(); })
        }.width('100%').padding(8).alignItems(VerticalAlign.Center)
          .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
          .margin({ bottom: this.embedded ? this.store.bottomPad() + 8 : this.store.bottomContentClearance() + 8 })
      }
    }.width('100%').height('100%')
  }
}
