import type { WidgetActionParams, WidgetTaskItem } from '../InboxWidget';

interface FilterChipItem {
  key: string;
  label: string;
  tone: string;
  count: number;
}

const storage = new LocalStorage();

@Entry(storage)
@Component
struct ActionTasksCard {
  @LocalStorageProp('dimension') dimension: number = 3;
  @LocalStorageProp('viewMode') @Watch('onViewModeSync') syncedMode: string = 'quadrant';
  @LocalStorageProp('openCount') openCount: number = 0;
  @LocalStorageProp('overdueCount') overdueCount: number = 0;
  @LocalStorageProp('todayCount') todayCount: number = 0;
  @LocalStorageProp('doneTodayCount') doneTodayCount: number = 0;
  @LocalStorageProp('q1Count') q1Count: number = 0;
  @LocalStorageProp('q2Count') q2Count: number = 0;
  @LocalStorageProp('q3Count') q3Count: number = 0;
  @LocalStorageProp('q4Count') q4Count: number = 0;
  @LocalStorageProp('dateLabel') dateLabel: string = '';
  @LocalStorageProp('tasksJson') tasksJson: string = '[]';
  @State viewMode: string = 'quadrant';
  @State selectedFilter: string = '';

  aboutToAppear(): void {
    if (this.syncedMode === 'owner' || this.syncedMode === 'time' || this.syncedMode === 'quadrant') {
      this.viewMode = this.syncedMode;
    }
  }

  onViewModeSync(): void {
    if (this.syncedMode === 'owner' || this.syncedMode === 'time' || this.syncedMode === 'quadrant') {
      this.viewMode = this.syncedMode;
      this.selectedFilter = '';
    }
  }

  private switchMode(mode: string): void {
    if (this.viewMode === mode) return;
    this.viewMode = mode;
    this.selectedFilter = '';
    postCardAction(this, {
      action: 'message',
      params: {
        action: 'set_mode',
        mode: mode
      }
    });
  }

  private cycleMode(): void {
    if (this.viewMode === 'quadrant') this.switchMode('owner');
    else if (this.viewMode === 'owner') this.switchMode('time');
    else this.switchMode('quadrant');
  }

  private toggleFilter(key: string): void {
    this.selectedFilter = this.selectedFilter === key ? '' : key;
  }

  private modeShortLabel(): string {
    if (this.viewMode === 'owner') return '责任人';
    if (this.viewMode === 'time') return '时间';
    return '四象限';
  }

  private allTasks(): WidgetTaskItem[] {
    if (!this.tasksJson) return [];
    try {
      const parsed = JSON.parse(this.tasksJson) as WidgetTaskItem[];
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  private activeCount(items: WidgetTaskItem[]): number {
    return items.filter((item: WidgetTaskItem): boolean => !item.done).length;
  }

  private filterChips(): FilterChipItem[] {
    const all = this.allTasks();
    if (this.viewMode === 'time') {
      const buckets: Array<[string, string, string]> = [
        ['overdue', '逾期', 'q1'],
        ['today', '今日', 'q3'],
        ['week', '7天', 'q2'],
        ['later', '后续', 'q4'],
      ];
      return buckets.map((b: [string, string, string]): FilterChipItem => ({
        key: b[0],
        label: b[1],
        tone: b[2],
        count: this.activeCount(all.filter((item: WidgetTaskItem): boolean => item.dueBucket === b[0])),
      }));
    }
    if (this.viewMode === 'owner') {
      const owners: string[] = [];
      for (const item of all) {
        const owner = item.owner || '我';
        if (!owners.includes(owner)) owners.push(owner);
      }
      owners.sort((a: string, b: string): number => {
        if (a === '我') return -1;
        if (b === '我') return 1;
        return a.localeCompare(b);
      });
      if (!owners.includes('我')) owners.unshift('我');
      const tones: string[] = ['q2', 'q1', 'q3', 'q4'];
      return owners.slice(0, 4).map((owner: string, idx: number): FilterChipItem => ({
        key: owner,
        label: owner.slice(0, 3),
        tone: tones[idx] ?? 'q4',
        count: this.activeCount(all.filter((item: WidgetTaskItem): boolean => (item.owner || '我') === owner)),
      }));
    }
    return [
      { key: 'Q1', label: '急重', tone: 'q1', count: this.q1Count },
      { key: 'Q2', label: '重要', tone: 'q2', count: this.q2Count },
      { key: 'Q3', label: '委托', tone: 'q3', count: this.q3Count },
      { key: 'Q4', label: '暂缓', tone: 'q4', count: this.q4Count },
    ];
  }

  private visibleTasks(): WidgetTaskItem[] {
    let list = [...this.allTasks()];
    if (this.viewMode === 'owner') {
      list.sort((a: WidgetTaskItem, b: WidgetTaskItem): number => {
        const oa = a.owner || '我';
        const ob = b.owner || '我';
        if (oa === ob) return 0;
        if (oa === '我') return -1;
        if (ob === '我') return 1;
        return oa.localeCompare(ob);
      });
      if (this.selectedFilter) {
        list = list.filter((item: WidgetTaskItem): boolean => (item.owner || '我') === this.selectedFilter);
      }
      return list;
    }
    if (this.viewMode === 'time') {
      const order: Record<string, number> = { 'overdue': 0, 'today': 1, 'week': 2, 'later': 3 };
      list.sort((a: WidgetTaskItem, b: WidgetTaskItem): number =>
        (order[a.dueBucket] ?? 9) - (order[b.dueBucket] ?? 9));
      if (this.selectedFilter) {
        list = list.filter((item: WidgetTaskItem): boolean => item.dueBucket === this.selectedFilter);
      }
      return list;
    }
    if (this.selectedFilter) {
      list = list.filter((item: WidgetTaskItem): boolean => item.quadrant === this.selectedFilter);
    }
    return list;
  }

  private route(params: WidgetActionParams): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: params
    });
  }

  private openBoard(): void {
    this.route({ destination: 'actions' });
  }

  private openTask(taskId: string): void {
    this.route({ destination: 'action_task', eventId: taskId });
  }

  private openNewTask(): void {
    this.route({ destination: 'new_action_task' });
  }

  private toggleDone(taskId: string): void {
    postCardAction(this, {
      action: 'message',
      params: {
        action: 'toggle_done',
        taskId: taskId
      }
    });
  }

  private toneColor(tone: string): Resource {
    if (tone === 'q1' || tone === 'Q1') return $r('app.color.widget_q1');
    if (tone === 'q2' || tone === 'Q2') return $r('app.color.widget_q2');
    if (tone === 'q3' || tone === 'Q3') return $r('app.color.widget_q3');
    return $r('app.color.widget_q4');
  }

  private toneSoftBg(tone: string): Resource {
    if (tone === 'q1' || tone === 'Q1') return $r('app.color.widget_q1_soft');
    if (tone === 'q2' || tone === 'Q2') return $r('app.color.widget_q2_soft');
    if (tone === 'q3' || tone === 'Q3') return $r('app.color.widget_q3_soft');
    return $r('app.color.widget_q4_soft');
  }

  private summarySubtitle(): string {
    if (this.overdueCount > 0) {
      return `${this.overdueCount} 项已逾期 · 共 ${this.openCount} 项`;
    }
    if (this.todayCount > 0) {
      return `今日 ${this.todayCount} 项 · 共 ${this.openCount} 项`;
    }
    if (this.openCount > 0) {
      return `${this.openCount} 项待跟进`;
    }
    return this.doneTodayCount > 0 ? `今日已闭环 ${this.doneTodayCount} 项` : '今日事今日毕';
  }

  @Builder
  modeTab(mode: string, label: string, compact: boolean) {
    Text(label)
      .fontSize(compact ? 10 : 11)
      .fontWeight(this.viewMode === mode ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.viewMode === mode ? $r('app.color.widget_accent') : $r('app.color.widget_muted'))
      .backgroundColor(this.viewMode === mode ? $r('app.color.widget_accent_soft') : Color.Transparent)
      .padding({ left: compact ? 6 : 8, right: compact ? 6 : 8, top: compact ? 2.5 : 3.5, bottom: compact ? 2.5 : 3.5 })
      .borderRadius(7)
      .maxLines(1)
      .onClick(() => {
        this.switchMode(mode);
      })
  }

  @Builder
  addButton(size: number) {
    Row() {
      Image($r('app.media.ic_plus'))
        .width(size * 0.5)
        .height(size * 0.5)
        .fillColor($r('app.color.widget_accent'))
    }
    .width(size)
    .height(size)
    .borderRadius(size / 2)
    .backgroundColor($r('app.color.widget_accent_soft'))
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.openNewTask();
    })
  }

  @Builder
  checkCircle(item: WidgetTaskItem, compact: boolean) {
    Row() {
      Row() {
        if (item.done) {
          Text('✓')
            .fontSize(compact ? 9 : 10)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
        }
      }
      .width(compact ? 15 : 17)
      .height(compact ? 15 : 17)
      .borderRadius(compact ? 8 : 9)
      .backgroundColor(item.done ? $r('app.color.widget_done') : Color.Transparent)
      .border({
        width: item.done ? 0 : 1.5,
        color: item.done ? Color.Transparent : this.toneColor(item.quadrant)
      })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(compact ? 22 : 24)
    .height(compact ? 22 : 24)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.toggleDone(item.id);
    })
  }

  @Builder
  dueBadge(item: WidgetTaskItem, compact: boolean) {
    if (item.dueLabel && !item.done) {
      if (item.dueTone === 'overdue') {
        Text(compact ? '逾期' : item.dueLabel)
          .fontSize(compact ? 9.5 : 10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_q1'))
          .backgroundColor($r('app.color.widget_q1_soft'))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .maxLines(1)
      } else if (item.dueTone === 'today') {
        Text(compact ? '今天' : item.dueLabel)
          .fontSize(compact ? 9.5 : 10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_accent'))
          .backgroundColor($r('app.color.widget_accent_soft'))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .maxLines(1)
      } else if (!compact) {
        Text(item.dueLabel)
          .fontSize(10.5)
          .fontColor($r('app.color.widget_muted'))
          .maxLines(1)
      }
    }
  }

  @Builder
  taskRow(item: WidgetTaskItem, compact: boolean, showDivider: boolean) {
    Column() {
      Row({ space: compact ? 6 : 8 }) {
        this.checkCircle(item, compact)
        Text(item.title)
          .fontSize(compact ? 12 : 13)
          .fontWeight(FontWeight.Medium)
          .fontColor(item.done ? $r('app.color.widget_muted') : $r('app.color.widget_ink'))
          .decoration({ type: item.done ? TextDecorationType.LineThrough : TextDecorationType.None })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .onClick(() => {
            this.openTask(item.id);
          })
        if (!compact && !item.done && (this.viewMode === 'owner' || (item.owner && item.owner !== '我'))) {
          Text(item.owner || '我')
            .fontSize(10)
            .fontWeight(this.viewMode === 'owner' ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.viewMode === 'owner' ? $r('app.color.widget_accent') : $r('app.color.widget_muted'))
            .backgroundColor(this.viewMode === 'owner' ? $r('app.color.widget_accent_soft') : $r('app.color.widget_surface'))
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(5)
            .maxLines(1)
        }
        this.dueBadge(item, compact)
      }
      .width('100%')
      .height(compact ? 29 : 33)
      .alignItems(VerticalAlign.Center)

      if (showDivider) {
        Row() {
          Blank().width(compact ? 28 : 32)
          Blank()
            .layoutWeight(1)
            .height(0.5)
            .backgroundColor($r('app.color.widget_divider'))
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  filterChip(chip: FilterChipItem) {
    Row({ space: 4 }) {
      Blank()
        .width(6)
        .height(6)
        .borderRadius(3)
        .backgroundColor(this.toneColor(chip.tone))
      Text(chip.label)
        .fontSize(10.5)
        .fontWeight(this.selectedFilter === chip.key ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedFilter === chip.key || chip.count > 0 ? this.toneColor(chip.tone) : $r('app.color.widget_muted'))
        .maxLines(1)
      Text(`${chip.count}`)
        .fontSize(10.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.selectedFilter === chip.key || chip.count > 0 ? this.toneColor(chip.tone) : $r('app.color.widget_muted'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(26)
    .borderRadius(8)
    .backgroundColor(this.selectedFilter === chip.key || chip.count > 0 ? this.toneSoftBg(chip.tone) : $r('app.color.widget_surface'))
    .border({
      width: this.selectedFilter === chip.key ? 1 : 0,
      color: this.selectedFilter === chip.key ? this.toneColor(chip.tone) : Color.Transparent
    })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.toggleFilter(chip.key);
    })
  }

  @Builder
  emptyState(compact: boolean) {
    Column({ space: compact ? 6 : 8 }) {
      Row() {
        Text('✓')
          .fontSize(compact ? 14 : 16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_done'))
      }
      .width(compact ? 28 : 34)
      .height(compact ? 28 : 34)
      .borderRadius(compact ? 14 : 17)
      .backgroundColor($r('app.color.widget_done_soft'))
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      Text(this.selectedFilter ? '该分组暂无事项' : (this.doneTodayCount > 0 ? '今日事项已清空' : '暂无待办事项'))
        .fontSize(compact ? 12.5 : 14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.widget_ink'))
      if (!compact) {
        Text(this.selectedFilter ? '再次点击标签可查看全部' : '轻点右上角 + 新建一条事项')
          .fontSize(11)
          .fontColor($r('app.color.widget_muted'))
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      if (this.selectedFilter) {
        this.selectedFilter = '';
      } else {
        this.openBoard();
      }
    })
  }

  @Builder
  layout2x2() {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        Text('事项')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_ink'))
          .onClick(() => {
            this.openBoard();
          })
        Text(this.modeShortLabel())
          .fontSize(9.5)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.widget_accent'))
          .backgroundColor($r('app.color.widget_accent_soft'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .borderRadius(6)
          .onClick(() => {
            this.cycleMode();
          })
        Blank()
        this.addButton(24)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.visibleTasks().length === 0) {
        this.emptyState(true)
      } else {
        Column() {
          ForEach(this.visibleTasks().slice(0, 3), (item: WidgetTaskItem, index: number) => {
            this.taskRow(item, true, index < Math.min(this.visibleTasks().length, 3) - 1)
          }, (item: WidgetTaskItem) => `${this.viewMode}:${item.id}:${item.done}:${item.quadrant}:${item.dueLabel}`)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .padding(13)
  }

  @Builder
  layout2x4() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text('事项')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_ink'))
          .onClick(() => {
            this.openBoard();
          })
        Row({ space: 2 }) {
          this.modeTab('quadrant', '四象限', true)
          this.modeTab('owner', '责任人', true)
          this.modeTab('time', '时间', true)
        }
        .padding(2)
        .borderRadius(9)
        .backgroundColor($r('app.color.widget_surface'))

        Blank()
        this.addButton(25)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.visibleTasks().length === 0) {
        this.emptyState(false)
      } else {
        Column() {
          ForEach(this.visibleTasks().slice(0, 3), (item: WidgetTaskItem, index: number) => {
            this.taskRow(item, false, index < Math.min(this.visibleTasks().length, 3) - 1)
          }, (item: WidgetTaskItem) => `${this.viewMode}:${item.id}:${item.done}:${item.quadrant}:${item.dueLabel}`)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 10 })
  }

  @Builder
  layout4x4() {
    Column({ space: 9 }) {
      Row({ space: 6 }) {
        Column({ space: 2 }) {
          Text('事项清单')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.widget_ink'))
          Text(this.dateLabel ? `${this.dateLabel} · ${this.summarySubtitle()}` : this.summarySubtitle())
            .fontSize(10.5)
            .fontColor(this.overdueCount > 0 ? $r('app.color.widget_q1') : $r('app.color.widget_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .onClick(() => {
          this.openBoard();
        })

        Row({ space: 2 }) {
          this.modeTab('quadrant', '象限', true)
          this.modeTab('owner', '责任', true)
          this.modeTab('time', '时间', true)
        }
        .padding(2)
        .borderRadius(9)
        .backgroundColor($r('app.color.widget_surface'))

        this.addButton(26)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        ForEach(this.filterChips(), (chip: FilterChipItem) => {
          this.filterChip(chip)
        }, (chip: FilterChipItem) => `${this.viewMode}:${chip.key}:${chip.count}:${this.selectedFilter}`)
      }
      .width('100%')

      if (this.visibleTasks().length === 0) {
        this.emptyState(false)
      } else {
        Column() {
          ForEach(this.visibleTasks().slice(0, 6), (item: WidgetTaskItem, index: number) => {
            this.taskRow(item, false, index < Math.min(this.visibleTasks().length, 6) - 1)
          }, (item: WidgetTaskItem) => `${this.viewMode}:${this.selectedFilter}:${item.id}:${item.done}:${item.quadrant}:${item.dueLabel}`)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)

        if (this.visibleTasks().length > 6) {
          Text(`还有 ${this.visibleTasks().length - 6} 项待跟进`)
            .fontSize(10.5)
            .fontColor($r('app.color.widget_muted'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.openBoard();
            })
        }
      }
    }
    .width('100%')
    .height('100%')
    .padding(15)
  }

  build() {
    Column() {
      if (this.dimension === 4) {
        this.layout4x4()
      } else if (this.dimension === 2) {
        this.layout2x2()
      } else {
        this.layout2x4()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.widget_bg'))
    .accessibilityText(`Pi Go 事项清单，${this.openCount} 项待跟进`)
  }
}
