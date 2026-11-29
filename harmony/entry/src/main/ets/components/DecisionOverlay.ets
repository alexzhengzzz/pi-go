import {
  DecisionCard,
  DecisionItem,
  DecisionOption,
  formatDecisionFollowUpPrompt,
  formatDecisionReply,
} from '../DecisionCards';
import { themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';

@ComponentV2
export struct DecisionOverlay {
  @Param @Require store: PiGoPageStore;
  @Param @Require card: DecisionCard;
  @Event close: () => void = () => {};
  @Event submit: (text: string, sendNow: boolean) => void = () => {};

  @Local private selections: Record<string, string> = {};
  @Local private collapsedIds: string[] = [];

  private selectedKey(itemId: string): string {
    return this.selections[itemId] ?? '';
  }

  private setSelection(itemId: string, optionKey: string): void {
    const next: Record<string, string> = {};
    for (const key of Object.keys(this.selections)) {
      next[key] = this.selections[key];
    }
    next[itemId] = optionKey;
    this.selections = next;
  }

  private acceptAllPreferred(): void {
    const next: Record<string, string> = {};
    for (const key of Object.keys(this.selections)) {
      next[key] = this.selections[key];
    }
    for (const item of this.card.items) {
      if (item.preferred) {
        next[item.id] = item.preferred;
      }
    }
    this.selections = next;
  }

  private hasAnyPreferred(): boolean {
    return this.card.items.some((item: DecisionItem): boolean => item.preferred.length > 0);
  }

  private isExpanded(itemId: string): boolean {
    return !this.collapsedIds.includes(itemId);
  }

  private toggleExpanded(itemId: string): void {
    if (this.isExpanded(itemId)) {
      this.collapsedIds = this.collapsedIds.concat([itemId]);
    } else {
      this.collapsedIds = this.collapsedIds.filter((id: string): boolean => id !== itemId);
    }
  }

  private hasDetails(item: DecisionItem): boolean {
    if (item.thinking.length > 0 || item.assumptions.length > 0 || item.firstStep.length > 0) return true;
    return item.options.some((opt: DecisionOption): boolean =>
      opt.reason.length > 0 || opt.tradeoff.length > 0 || opt.whyNot.length > 0);
  }

  private decidedCount(): number {
    let count = 0;
    for (const item of this.card.items) {
      if (this.selectedKey(item.id).length > 0) count += 1;
    }
    return count;
  }

  private subtitleText(): string {
    const total = this.card.items.length;
    const decided = this.decidedCount();
    const deferred = total - decided;
    if (deferred === 0) return `已全部拍板 (${decided}/${total})`;
    if (decided === 0) return `${total} 项待拍板 · 未选的将暂缓带回看板`;
    return `已拍板 ${decided}/${total} · ${deferred} 项暂缓带回看板`;
  }

  @Builder
  analysisSection(item: DecisionItem) {
    if (item.thinking || item.assumptions || item.firstStep) {
      Column({ space: 10 }) {
        Text(item.preferred ? `推荐方案 ${item.preferred} · 核心推演` : '综合推演与判断依据')
          .fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.store.accent())

        if (item.thinking) {
          Text(item.thinking)
            .fontSize(14).lineHeight(22).fontColor($r('app.color.pigo_text')).width('100%')
        }

        if (item.assumptions) {
          Column({ space: 3 }) {
            Text('关键前提与改判条件')
              .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#D97706')
            Text(item.assumptions)
              .fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted')).width('100%')
          }.width('100%').padding({ top: 4 }).alignItems(HorizontalAlign.Start)
        }

        if (item.firstStep) {
          Column({ space: 3 }) {
            Text('拍板后第一步')
              .fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_success'))
            Text(item.firstStep)
              .fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_text')).width('100%')
          }.width('100%').padding({ top: 4 }).alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .padding(14)
      .borderRadius(12)
      .backgroundColor($r('app.color.pigo_panel'))
      .border({ width: { left: 3 }, color: this.store.accent() })
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  optionCard(item: DecisionItem, opt: DecisionOption) {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        Text(`方案 ${opt.key}`)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.selectedKey(item.id) === opt.key ? this.store.accent() : $r('app.color.pigo_muted'))
        if (item.preferred === opt.key) {
          Text('推荐')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.store.accent())
            .backgroundColor(this.store.accentTint())
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(6)
        }
        Blank().layoutWeight(1)
        SymbolGlyph(this.selectedKey(item.id) === opt.key
          ? $r('sys.symbol.checkmark_circle_fill')
          : $r('sys.symbol.circle'))
          .fontSize(20)
          .fontColor([this.selectedKey(item.id) === opt.key ? this.store.accent() : $r('app.color.pigo_muted')])
      }.width('100%').alignItems(VerticalAlign.Center)

      Text(opt.label)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .lineHeight(22)
        .fontColor($r('app.color.pigo_text'))
        .width('100%')

      if (opt.summary) {
        Text(opt.summary)
          .fontSize(13.5)
          .lineHeight(21)
          .fontColor($r('app.color.pigo_muted'))
          .width('100%')
      }

      if (this.isExpanded(item.id) && (opt.reason || opt.tradeoff || opt.whyNot)) {
        Column({ space: 8 }) {
          Divider().color($r('app.color.pigo_line')).opacity(0.6)
          if (opt.reason) {
            Column({ space: 2 }) {
              Text('收益与支撑依据')
                .fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_success'))
              Text(opt.reason)
                .fontSize(13.5).lineHeight(21).fontColor($r('app.color.pigo_text')).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)
          }
          if (opt.tradeoff) {
            Column({ space: 2 }) {
              Text('代价与核心风险')
                .fontSize(12).fontWeight(FontWeight.Bold).fontColor('#D97706')
              Text(opt.tradeoff)
                .fontSize(13.5).lineHeight(21).fontColor($r('app.color.pigo_muted')).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)
          }
          if (opt.whyNot) {
            Column({ space: 2 }) {
              Text('局限 / 未优先原因')
                .fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_muted'))
              Text(opt.whyNot)
                .fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted')).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start)
          }
        }.width('100%').padding({ top: 4 }).alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 14 })
    .borderRadius(14)
    .backgroundColor(this.selectedKey(item.id) === opt.key ? this.store.accentTint() : $r('app.color.pigo_control'))
    .border({
      width: this.selectedKey(item.id) === opt.key ? 1.5 : 0.5,
      color: this.selectedKey(item.id) === opt.key ? this.store.accent() : $r('app.color.pigo_line'),
    })
    .alignItems(HorizontalAlign.Start)
    .onClick(() => { this.setSelection(item.id, opt.key); })
  }

  @Builder
  decisionItemCard(item: DecisionItem, index: number) {
    Column({ space: 14 }) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text(`第 ${index + 1} 项`)
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_muted'))
          Blank().layoutWeight(1)
          Text(this.selectedKey(item.id) ? `已选方案 ${this.selectedKey(item.id)}` : '暂缓待定')
            .fontSize(11).fontWeight(FontWeight.Bold)
            .fontColor(this.selectedKey(item.id) ? this.store.accentForeground() : '#D97706')
            .backgroundColor(this.selectedKey(item.id) ? this.store.accent() : (this.store.darkMode ? '#3B2811' : '#FEF3E2'))
            .padding({ left: 9, right: 9, top: 3, bottom: 3 })
            .borderRadius(8)
        }.width('100%').alignItems(VerticalAlign.Center)

        Text(item.topic)
          .fontSize(17).fontWeight(FontWeight.Bold).lineHeight(24)
          .fontColor($r('app.color.pigo_text')).width('100%')

        if (item.context) {
          Text(item.context)
            .fontSize(13.5).lineHeight(21).fontColor($r('app.color.pigo_muted')).width('100%')
        }
      }.width('100%').alignItems(HorizontalAlign.Start)

      if (this.isExpanded(item.id)) {
        this.analysisSection(item)
      }

      Column({ space: 10 }) {
        ForEach(item.options, (opt: DecisionOption) => {
          this.optionCard(item, opt)
        }, (opt: DecisionOption) => `${item.id}-${opt.key}-${opt.label}`)

        Row({ space: 10 }) {
          Text('暂缓拍板 · 先带回看板过两天决定')
            .fontSize(13)
            .fontWeight(this.selectedKey(item.id) === '' ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selectedKey(item.id) === '' ? $r('app.color.pigo_text') : $r('app.color.pigo_muted'))
            .layoutWeight(1)
          SymbolGlyph(this.selectedKey(item.id) === ''
            ? $r('sys.symbol.checkmark_circle_fill')
            : $r('sys.symbol.circle'))
            .fontSize(19)
            .fontColor([this.selectedKey(item.id) === '' ? '#D97706' : $r('app.color.pigo_muted')])
        }
        .width('100%')
        .constraintSize({ minHeight: 44 })
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(12)
        .backgroundColor(this.selectedKey(item.id) === ''
          ? (this.store.darkMode ? '#3B2811' : '#FEF3E2')
          : $r('app.color.pigo_control'))
        .border({
          width: this.selectedKey(item.id) === '' ? 1 : 0.5,
          color: this.selectedKey(item.id) === '' ? '#D97706' : $r('app.color.pigo_line'),
        })
        .alignItems(VerticalAlign.Center)
        .onClick(() => { this.setSelection(item.id, ''); })
      }.width('100%')

      Row({ space: 10 }) {
        if (this.hasDetails(item)) {
          Button(this.isExpanded(item.id) ? '收起详细论证' : '展开详细论证', { type: ButtonType.Normal })
            .height(34).padding({ left: 12, right: 12 }).borderRadius(10)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accent())
            .backgroundColor(this.store.accentTint())
            .onClick(() => { this.toggleExpanded(item.id); })
        }
        Blank().layoutWeight(1)
        Button('追问论证', { type: ButtonType.Normal })
          .height(34).padding({ left: 12, right: 12 }).borderRadius(10)
          .fontSize(13).fontColor($r('app.color.pigo_muted'))
          .backgroundColor($r('app.color.pigo_control'))
          .onClick(() => {
            this.submit(formatDecisionFollowUpPrompt(item), false);
          })
      }.width('100%').alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([$r('app.color.pigo_text')])
        }.width(36).height(36).padding(0).borderRadius(18)
          .backgroundColor($r('app.color.pigo_control'))
          .accessibilityText('关闭决策卡')
          .onClick(() => { this.close(); })

        Column({ space: 3 }) {
          Text(this.card.title || '方案决策确认')
            .fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_text'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.subtitleText())
            .fontSize(12).fontColor($r('app.color.pigo_muted'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)

        if (this.hasAnyPreferred()) {
          Button('全选推荐', { type: ButtonType.Normal })
            .height(32).padding({ left: 12, right: 12 }).borderRadius(16)
            .fontSize(12).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accent())
            .backgroundColor(this.store.accentTint())
            .onClick(() => { this.acceptAllPreferred(); })
        }
      }.width('100%')
        .padding({ left: 16, right: 16, top: this.store.statusBarHeight + 12, bottom: 12 })
        .alignItems(VerticalAlign.Center)

      List({ space: 16 }) {
        ForEach(this.card.items, (item: DecisionItem, index: number) => {
          ListItem() {
            this.decisionItemCard(item, index)
          }
        }, (item: DecisionItem) => `${item.id}-${item.topic}`)
      }.width('100%').layoutWeight(1)
        .padding({ left: 16, right: 16, top: 6, bottom: 20 })
        .edgeEffect(EdgeEffect.Spring)

      Row({ space: 10 }) {
        Button('带入输入框', { type: ButtonType.Normal })
          .height(46)
          .padding({ left: 16, right: 16 })
          .borderRadius(14)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text'))
          .backgroundColor($r('app.color.pigo_control'))
          .onClick(() => {
            this.submit(formatDecisionReply(this.card, this.selections), false);
          })

        Button(`确认并发送 (${this.decidedCount()}/${this.card.items.length})`, { type: ButtonType.Normal })
          .layoutWeight(1)
          .height(46)
          .borderRadius(14)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.store.accentForeground())
          .backgroundColor(this.store.accent())
          .onClick(() => {
            this.submit(formatDecisionReply(this.card, this.selections), true);
          })
      }.width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: this.store.bottomPad() + 12 })
        .backgroundColor(this.store.themeCanvas())
        .border({ width: { top: 0.5 }, color: $r('app.color.pigo_line') })
    }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
  }
}
