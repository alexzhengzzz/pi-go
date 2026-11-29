import type { WidgetActionParams, WidgetTaskItem } from '../InboxWidget';

interface MatrixBucket {
  key: string;
  label: string;
  tone: string;
  count: number;
  items: WidgetTaskItem[];
}

const storage = new LocalStorage();

@Entry(storage)
@Component
struct ActionQuadrantCard {
  @LocalStorageProp('dimension') dimension: number = 4;
  @LocalStorageProp('viewMode') @Watch('onViewModeSync') syncedMode: string = 'quadrant';
  @LocalStorageProp('openCount') openCount: number = 0;
  @LocalStorageProp('overdueCount') overdueCount: number = 0;
  @LocalStorageProp('q1Count') q1Count: number = 0;
  @LocalStorageProp('q2Count') q2Count: number = 0;
  @LocalStorageProp('q3Count') q3Count: number = 0;
  @LocalStorageProp('q4Count') q4Count: number = 0;
  @LocalStorageProp('tasksJson') tasksJson: string = '[]';
  @LocalStorageProp('q1Json') q1Json: string = '[]';
  @LocalStorageProp('q2Json') q2Json: string = '[]';
  @LocalStorageProp('q3Json') q3Json: string = '[]';
  @LocalStorageProp('q4Json') q4Json: string = '[]';
  @State viewMode: string = 'quadrant';

  aboutToAppear(): void {
    if (this.syncedMode === 'owner' || this.syncedMode === 'time' || this.syncedMode === 'quadrant') {
      this.viewMode = this.syncedMode;
    }
  }

  onViewModeSync(): void {
    if (this.syncedMode === 'owner' || this.syncedMode === 'time' || this.syncedMode === 'quadrant') {
      this.viewMode = this.syncedMode;
    }
  }

  private switchMode(mode: string): void {
    if (this.viewMode === mode) return;
    this.viewMode = mode;
    postCardAction(this, {
      action: 'message',
      params: {
        action: 'set_mode',
        mode: mode
      }
    });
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

  private parseItems(raw: string): WidgetTaskItem[] {
    if (!raw) return [];
    try {
      const parsed = JSON.parse(raw) as WidgetTaskItem[];
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  private toneColor(tone: string): Resource {
    if (tone === 'q1') return $r('app.color.widget_q1');
    if (tone === 'q2') return $r('app.color.widget_q2');
    if (tone === 'q3') return $r('app.color.widget_q3');
    return $r('app.color.widget_q4');
  }

  private toneSoftBg(tone: string): Resource {
    if (tone === 'q1') return $r('app.color.widget_q1_soft');
    if (tone === 'q2') return $r('app.color.widget_q2_soft');
    if (tone === 'q3') return $r('app.color.widget_q3_soft');
    return $r('app.color.widget_q4_soft');
  }

  private activeCount(items: WidgetTaskItem[]): number {
    return items.filter((item: WidgetTaskItem): boolean => !item.done).length;
  }

  private bucketAt(slot: number): MatrixBucket {
    if (this.viewMode === 'time') {
      const all = this.parseItems(this.tasksJson);
      const defs: Array<[string, string, string]> = [
        ['overdue', '已逾期', 'q1'],
        ['today', '今日闭环', 'q3'],
        ['week', '未来 7 天', 'q2'],
        ['later', '后续待定', 'q4'],
      ];
      const def = defs[slot] ?? defs[3];
      const subset = all.filter((item: WidgetTaskItem): boolean => item.dueBucket === def[0]);
      return {
        key: `time:${def[0]}`,
        label: def[1],
        tone: def[2],
        count: this.activeCount(subset),
        items: subset.slice(0, 3),
      };
    }

    if (this.viewMode === 'owner') {
      const all = this.parseItems(this.tasksJson);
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
      const owner = owners[slot];
      if (!owner) {
        return {
          key: `owner:empty:${slot}`,
          label: '其他责任人',
          tone: 'q4',
          count: 0,
          items: [],
        };
      }
      const subset = all.filter((item: WidgetTaskItem): boolean => (item.owner || '我') === owner);
      return {
        key: `owner:${owner}`,
        label: owner,
        tone: tones[slot] ?? 'q4',
        count: this.activeCount(subset),
        items: subset.slice(0, 3),
      };
    }

    if (slot === 0) {
      return { key: 'q:Q1', label: '重要紧急', tone: 'q1', count: this.q1Count, items: this.parseItems(this.q1Json) };
    }
    if (slot === 1) {
      return { key: 'q:Q2', label: '重要不急', tone: 'q2', count: this.q2Count, items: this.parseItems(this.q2Json) };
    }
    if (slot === 2) {
      return { key: 'q:Q3', label: '紧急不重', tone: 'q3', count: this.q3Count, items: this.parseItems(this.q3Json) };
    }
    return { key: 'q:Q4', label: '暂缓待定', tone: 'q4', count: this.q4Count, items: this.parseItems(this.q4Json) };
  }

  @Builder
  modeTab(mode: string, label: string, compact: boolean) {
    Text(label)
      .fontSize(compact ? 10 : 11)
      .fontWeight(this.viewMode === mode ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.viewMode === mode ? $r('app.color.widget_accent') : $r('app.color.widget_muted'))
      .backgroundColor(this.viewMode === mode ? $r('app.color.widget_accent_soft') : Color.Transparent)
      .padding({ left: compact ? 7 : 8, right: compact ? 7 : 8, top: compact ? 3 : 4, bottom: compact ? 3 : 4 })
      .borderRadius(7)
      .maxLines(1)
      .onClick(() => {
        this.switchMode(mode);
      })
  }

  @Builder
  compactTile(slot: number) {
    Column({ space: 3 }) {
      Row({ space: 5 }) {
        Blank()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.toneColor(this.bucketAt(slot).tone))
        Text(this.bucketAt(slot).label)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_ink'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${this.bucketAt(slot).count}`)
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.bucketAt(slot).count > 0 ? this.toneColor(this.bucketAt(slot).tone) : $r('app.color.widget_muted'))
          .backgroundColor(this.bucketAt(slot).count > 0 ? this.toneSoftBg(this.bucketAt(slot).tone) : Color.Transparent)
          .padding({ left: 5, right: 5, top: 0.5, bottom: 0.5 })
          .borderRadius(6)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.bucketAt(slot).items.length > 0) {
        Text(this.bucketAt(slot).items[0].title)
          .fontSize(11)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.bucketAt(slot).items[0].done ? $r('app.color.widget_muted') : $r('app.color.widget_secondary'))
          .decoration({ type: this.bucketAt(slot).items[0].done ? TextDecorationType.LineThrough : TextDecorationType.None })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .onClick(() => {
            const first = this.bucketAt(slot).items[0];
            if (first) this.openTask(first.id);
          })
      } else {
        Text('空闲')
          .fontSize(10.5)
          .fontColor($r('app.color.widget_muted'))
          .opacity(0.55)
          .width('100%')
      }
    }
    .layoutWeight(1)
    .height('100%')
    .padding({ left: 9, right: 9, top: 6, bottom: 6 })
    .borderRadius(11)
    .backgroundColor($r('app.color.widget_surface'))
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      this.openBoard();
    })
  }

  @Builder
  fullTile(slot: number) {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        Blank()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.toneColor(this.bucketAt(slot).tone))
        Text(this.bucketAt(slot).label)
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.widget_ink'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${this.bucketAt(slot).count}`)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.bucketAt(slot).count > 0 ? this.toneColor(this.bucketAt(slot).tone) : $r('app.color.widget_muted'))
          .backgroundColor(this.bucketAt(slot).count > 0 ? this.toneSoftBg(this.bucketAt(slot).tone) : Color.Transparent)
          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
          .borderRadius(7)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.bucketAt(slot).items.length === 0) {
        Column() {
          Text('暂无事项')
            .fontSize(11)
            .fontColor($r('app.color.widget_muted'))
            .opacity(0.55)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Column({ space: 5 }) {
          ForEach(this.bucketAt(slot).items, (item: WidgetTaskItem) => {
            Row({ space: 5 }) {
              Row() {
                if (item.done) {
                  Text('✓')
                    .fontSize(8)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Color.White)
                }
              }
              .width(13)
              .height(13)
              .borderRadius(7)
              .backgroundColor(item.done ? $r('app.color.widget_done') : Color.Transparent)
              .border({
                width: item.done ? 0 : 1.4,
                color: item.done ? Color.Transparent : this.toneColor(this.bucketAt(slot).tone)
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.toggleDone(item.id);
              })

              Text(item.title)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(item.done ? $r('app.color.widget_muted') : $r('app.color.widget_ink'))
                .decoration({ type: item.done ? TextDecorationType.LineThrough : TextDecorationType.None })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .onClick(() => {
                  this.openTask(item.id);
                })
            }
            .width('100%')
            .height(20)
            .alignItems(VerticalAlign.Center)
          }, (item: WidgetTaskItem) => `${this.viewMode}:${item.id}:${item.done}:${item.title}`)

          if (this.bucketAt(slot).count > 3) {
            Text(`+${this.bucketAt(slot).count - 3} 项`)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.toneColor(this.bucketAt(slot).tone))
              .padding({ left: 18 })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .padding(11)
    .borderRadius(14)
    .backgroundColor($r('app.color.widget_surface'))
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      this.openBoard();
    })
  }

  @Builder
  layout2x4() {
    Column({ space: 6 }) {
      Row({ space: 4 }) {
        Row({ space: 2 }) {
          this.modeTab('quadrant', '四象限', true)
          this.modeTab('owner', '责任人', true)
          this.modeTab('time', '时间', true)
        }
        .padding(2)
        .borderRadius(9)
        .backgroundColor($r('app.color.widget_surface'))

        Blank()

        Text(`${this.openCount} 项`)
          .fontSize(10.5)
          .fontColor(this.overdueCount > 0 ? $r('app.color.widget_q1') : $r('app.color.widget_muted'))
          .onClick(() => {
            this.openBoard();
          })

        Row() {
          Image($r('app.media.ic_plus'))
            .width(11)
            .height(11)
            .fillColor($r('app.color.widget_accent'))
        }
        .width(22)
        .height(22)
        .borderRadius(11)
        .backgroundColor($r('app.color.widget_accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openNewTask();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        this.compactTile(0)
        this.compactTile(1)
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 6 }) {
        this.compactTile(2)
        this.compactTile(3)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 9 })
  }

  @Builder
  layout4x4() {
    Column({ space: 9 }) {
      Row({ space: 6 }) {
        Row({ space: 2 }) {
          this.modeTab('quadrant', '四象限', false)
          this.modeTab('owner', '责任人', false)
          this.modeTab('time', '时间', false)
        }
        .padding(2)
        .borderRadius(10)
        .backgroundColor($r('app.color.widget_surface'))

        Blank()

        Text(this.overdueCount > 0 ? `${this.overdueCount} 逾期` : `${this.openCount} 待办`)
          .fontSize(11)
          .fontWeight(this.overdueCount > 0 ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.overdueCount > 0 ? $r('app.color.widget_q1') : $r('app.color.widget_muted'))
          .onClick(() => {
            this.openBoard();
          })

        Row() {
          Image($r('app.media.ic_plus'))
            .width(13)
            .height(13)
            .fillColor($r('app.color.widget_accent'))
        }
        .width(26)
        .height(26)
        .borderRadius(13)
        .backgroundColor($r('app.color.widget_accent_soft'))
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openNewTask();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        this.fullTile(0)
        this.fullTile(1)
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: 8 }) {
        this.fullTile(2)
        this.fullTile(3)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding(14)
  }

  build() {
    Column() {
      if (this.dimension === 4) {
        this.layout4x4()
      } else {
        this.layout2x4()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.widget_bg'))
    .accessibilityText(`Pi Go 事项看板，${this.openCount} 项待办`)
  }
}
