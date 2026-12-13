import { curves } from '@kit.ArkUI';
import { ChatImage } from '../ChatImage';
import { themedCardSurface } from '../Immersive';
import { FeedCard } from '../model/PiGoTypes';
import {
  FeedChangeMetric,
  FeedChannelPalette,
  FeedConcentricRadii,
  FeedSemanticColors,
  feedCardAccentHex,
  feedChannelLabel,
  feedChannelPalette,
  feedChannelSymbol,
  feedColors,
  feedCompactDate,
  feedExtractChange,
  feedProviderLabel,
  feedRadii,
  feedReadTimeLabel,
  feedRelativeTime,
  isFeedCardUnread
} from './FeedTokens';

const TOUCH_SLOP_VP = 12;

@ComponentV2
export struct FeedCardItem {
  @Param @Require card: FeedCard;
  @Param @Require darkMode: boolean;
  @Param @Require themeId: string;
  @Param compact: boolean = false;
  @Param motionEnabled: boolean = true;
  @Event onOpen: () => void = () => {};
  @Event onToggleStar: () => void = () => {};
  @Event onLoadImage: (index: number, url: string) => Promise<string> = async (): Promise<string> => '';
  @Event onOpenImage: (source: string, label: string) => void = () => {};

  @Local private pressed: boolean = false;
  @Local private starPop: boolean = false;
  private touchStartX: number = 0;
  private touchStartY: number = 0;
  private starPopTimer: number = -1;

  aboutToDisappear(): void {
    if (this.starPopTimer !== -1) {
      clearTimeout(this.starPopTimer);
      this.starPopTimer = -1;
    }
  }

  private colors(): FeedSemanticColors {
    return feedColors(this.darkMode);
  }

  private palette(): FeedChannelPalette {
    return feedChannelPalette(this.card.channel, this.darkMode);
  }

  private radii(): FeedConcentricRadii {
    return feedRadii(this.themeId);
  }

  private unread(): boolean {
    return isFeedCardUnread(this.card);
  }

  private changeMetric(): FeedChangeMetric {
    return feedExtractChange(this.card);
  }

  private accentColor(): string {
    return feedCardAccentHex(this.card, this.darkMode);
  }

  private sourceLabel(): string {
    if (this.card.channel === 'agent') return feedProviderLabel(this.card);
    return feedChannelLabel(this.card.channel);
  }

  private summaryText(): string {
    if (this.card.card_type === 'digest') {
      return this.card.markdown_preview || this.card.summary || '点击查看日报完整内容';
    }
    if (this.card.summary && this.card.summary !== this.card.title) {
      return this.card.summary;
    }
    if (this.card.tags && this.card.tags.length > 0) {
      return this.card.tags.slice(0, 3).map((tag: string): string => `#${tag}`).join('  ');
    }
    return `${feedChannelLabel(this.card.channel)}推送 · 点击查看详情`;
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (event.touches.length > 0) {
        this.touchStartX = event.touches[0].x;
        this.touchStartY = event.touches[0].y;
      }
      this.pressed = true;
      return;
    }
    if (event.type === TouchType.Move) {
      if (this.pressed && event.touches.length > 0) {
        const dx = Math.abs(event.touches[0].x - this.touchStartX);
        const dy = Math.abs(event.touches[0].y - this.touchStartY);
        if (dx > TOUCH_SLOP_VP || dy > TOUCH_SLOP_VP) {
          this.pressed = false;
        }
      }
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.pressed = false;
    }
  }

  private triggerStarToggle(): void {
    if (this.motionEnabled) {
      this.starPop = true;
      if (this.starPopTimer !== -1) clearTimeout(this.starPopTimer);
      this.starPopTimer = setTimeout(() => {
        this.starPopTimer = -1;
        this.starPop = false;
      }, 220);
    }
    this.onToggleStar();
  }

  private titleColor(): ResourceColor {
    return this.unread() ? $r('app.color.pigo_text') : this.colors().readTitle;
  }

  private summaryColor(): ResourceColor {
    return this.unread() ? this.colors().unreadSummary : this.colors().readSummary;
  }

  @Builder
  leftAccentStripe() {
    Row() {
      Column() {
        Column()
          .width(3.5)
          .layoutWeight(1)
          .borderRadius(2)
          .backgroundColor(this.accentColor())
          .opacity(this.unread() ? 1 : 0.45)
      }
      .width(3.5)
      .height('100%')
      .padding({ top: 11, bottom: 11 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 5 })
    .justifyContent(FlexAlign.Start)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  channelBadge() {
    if (this.card.priority === 'live_view') {
      Row({ space: 4 }) {
        Blank().width(5).height(5).borderRadius(3).backgroundColor('#FFFFFF')
        Text('实况')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
      }
      .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
      .borderRadius(this.radii().badge)
      .backgroundColor(this.colors().up)
    } else if (this.card.priority === 'urgent') {
      Row({ space: 3 }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
          .fontSize(10.5)
          .fontColor(['#FFFFFF'])
          .accessibilityLevel('no')
        Text(`紧急 · ${this.sourceLabel()}`)
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
      }
      .padding({ left: 6, right: 7, top: 2.5, bottom: 2.5 })
      .borderRadius(this.radii().badge)
      .backgroundColor(this.colors().urgent)
    } else {
      Row({ space: 4 }) {
        SymbolGlyph(feedChannelSymbol(this.card.channel))
          .fontSize(10.5)
          .fontColor([this.palette().main])
          .accessibilityLevel('no')
        Text(this.sourceLabel())
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().main)
      }
      .padding({ left: 6, right: 7, top: 2.5, bottom: 2.5 })
      .borderRadius(this.radii().badge)
      .backgroundColor(this.palette().soft)
      .border({ width: 0.5, radius: this.radii().badge, color: this.palette().border })
    }
  }

  @Builder
  changePill() {
    if (this.changeMetric().text) {
      Row({ space: 2 }) {
        SymbolGlyph(this.changeMetric().direction === 'down' ? $r('sys.symbol.arrow_down') : $r('sys.symbol.arrow_up'))
          .fontSize(9)
          .fontColor([this.changeMetric().direction === 'down' ? this.colors().down : this.colors().up])
          .accessibilityLevel('no')
        Text(this.changeMetric().text)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontFeature('"tnum" 1')
          .fontColor(this.changeMetric().direction === 'down' ? this.colors().down : this.colors().up)
      }
      .padding({ left: 5, right: 6, top: 2, bottom: 2 })
      .borderRadius(this.radii().badge)
      .backgroundColor(this.changeMetric().direction === 'down' ? this.colors().downSoft : this.colors().upSoft)
      .border({
        width: 0.5,
        radius: this.radii().badge,
        color: this.changeMetric().direction === 'down' ? this.colors().downBorder : this.colors().upBorder
      })
    }
  }

  @Builder
  starButton() {
    Button({ type: ButtonType.Normal }) {
      SymbolGlyph(this.card.starred ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
        .fontSize(14.5)
        .fontColor([this.card.starred ? this.colors().star : $r('app.color.pigo_muted')])
        .scale(this.starPop ? { x: 1.28, y: 1.28 } : { x: 1, y: 1 })
        .animation(this.motionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.72) } : { duration: 0 })
        .accessibilityLevel('no')
    }
    .width(24)
    .height(24)
    .padding(0)
    .borderRadius(12)
    .backgroundColor(Color.Transparent)
    .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
    .accessibilityText(this.card.starred ? '取消收藏' : '收藏')
    .onClick(() => { this.triggerStarToggle(); })
  }

  @Builder
  compactCardBody() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        this.channelBadge()
        this.changePill()
        if (this.card.image_urls && this.card.image_urls.length > 0) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(12)
            .fontColor([this.palette().main])
            .accessibilityLevel('no')
        }
        Blank().layoutWeight(1)
        if (this.unread()) {
          Blank()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.accentColor())
        }
        Text(feedRelativeTime(this.card.updated_at ?? this.card.created_at))
          .fontSize(11)
          .fontFeature('"tnum" 1')
          .fontColor($r('app.color.pigo_muted'))
        this.starButton()
      }.width('100%')

      Text(this.card.title)
        .fontSize(15)
        .fontWeight(this.unread() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.titleColor())
        .lineHeight(20)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: 8 }) {
        Text(this.summaryText())
          .fontSize(12.5)
          .fontColor(this.summaryColor())
          .lineHeight(17)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.card.session_ref && this.card.session_ref.session_id) {
          Row({ space: 2 }) {
            SymbolGlyph($r('sys.symbol.computer'))
              .fontSize(10)
              .fontColor([this.palette().main])
              .accessibilityLevel('no')
            Text('接管')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().main)
          }
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(this.radii().badge)
          .backgroundColor(this.palette().soft)
        } else if (this.card.actions && this.card.actions.length > 0) {
          Row({ space: 2 }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(10)
              .fontColor([this.palette().main])
              .accessibilityLevel('no')
            Text(`${this.card.actions.length}`)
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontFeature('"tnum" 1')
              .fontColor(this.palette().main)
          }
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(this.radii().badge)
          .backgroundColor(this.palette().soft)
        }
      }.width('100%')
    }
    .width('100%')
    .constraintSize({ minHeight: 82 })
    .justifyContent(FlexAlign.SpaceBetween)
    .padding({ left: 15, right: 12, top: 10, bottom: 10 })
    .alignItems(HorizontalAlign.Start)
    .overlay(this.leftAccentStripe(), { align: Alignment.Start })
  }

  @Builder
  largeCardBody() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        this.channelBadge()
        this.changePill()
        if (feedReadTimeLabel(this.card)) {
          Text(feedReadTimeLabel(this.card))
            .fontSize(10.5)
            .fontFeature('"tnum" 1')
            .fontColor($r('app.color.pigo_muted'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(this.radii().badge)
            .backgroundColor($r('app.color.pigo_control'))
        }
        Blank().layoutWeight(1)
        if (this.unread()) {
          Blank()
            .width(7.5)
            .height(7.5)
            .borderRadius(4)
            .backgroundColor(this.accentColor())
        }
        Text(this.card.card_type === 'digest'
          ? feedCompactDate(this.card.created_at)
          : feedRelativeTime(this.card.updated_at ?? this.card.created_at))
          .fontSize(11)
          .fontFeature('"tnum" 1')
          .fontColor($r('app.color.pigo_muted'))
        this.starButton()
      }.width('100%')

      Text(this.card.title)
        .fontSize(16.5)
        .fontWeight(this.unread() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.titleColor())
        .lineHeight(23)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')

      Text(this.summaryText())
        .fontSize(13.5)
        .fontColor(this.summaryColor())
        .lineHeight(20)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')

      if (this.card.image_urls && this.card.image_urls.length > 0) {
        ChatImage({
          label: this.card.channel === 'stock' ? '行情图' : '附图',
          remoteUrl: /^https?:\/\//i.test(this.card.image_urls[0]) ? this.card.image_urls[0] : '',
          load: (): Promise<string> => this.onLoadImage(0, this.card.image_urls![0]),
          open: (source: string, label: string): void => { this.onOpenImage(source, label); }
        })
      }

      Row({ space: 6 }) {
        if (this.card.tags && this.card.tags.length > 0) {
          ForEach(this.card.tags.slice(0, 3), (tag: string) => {
            Text(`#${tag}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().main)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(this.radii().badge)
              .backgroundColor(this.palette().soft)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }, (tag: string): string => `${this.card.id}:ltag:${tag}`)
        }
        if (this.card.session_ref && this.card.session_ref.session_id) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.computer'))
              .fontSize(10.5)
              .fontColor([this.palette().main])
              .accessibilityLevel('no')
            Text('可接管')
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().main)
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(this.radii().badge)
          .backgroundColor(this.palette().soft)
        }
        if (this.card.actions && this.card.actions.length > 0) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(10.5)
              .fontColor([this.palette().main])
              .accessibilityLevel('no')
            Text(`${this.card.actions.length} 动作`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontFeature('"tnum" 1')
              .fontColor(this.palette().main)
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(this.radii().badge)
          .backgroundColor(this.palette().soft)
        }
        Blank().layoutWeight(1)
        Row({ space: 2 }) {
          Text('查看详情')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().main)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(10)
            .fontColor([this.palette().main])
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      .padding({ top: 7 })
      .border({ width: { top: 0.5 }, color: this.colors().hairline })
    }
    .width('100%')
    .constraintSize({ minHeight: 132 })
    .justifyContent(FlexAlign.SpaceBetween)
    .padding({ left: 16, right: 14, top: 12, bottom: 11 })
    .alignItems(HorizontalAlign.Start)
    .overlay(this.leftAccentStripe(), { align: Alignment.Start })
  }

  build() {
    Column() {
      if (this.compact) {
        this.compactCardBody()
      } else {
        this.largeCardBody()
      }
    }
    .width('100%')
    .clip(true)
    .attributeModifier(themedCardSurface(this.darkMode, this.themeId))
    .opacity(this.pressed ? 0.94 : 1)
    .scale(this.motionEnabled && this.pressed ? { x: 0.985, y: 0.985 } : { x: 1, y: 1 })
    .animation(this.motionEnabled
      ? { curve: curves.responsiveSpringMotion(0.24, 0.88) }
      : { duration: 80, curve: Curve.EaseOut })
    .onTouch((event: TouchEvent) => {
      this.handleTouch(event);
    })
    .onClick(() => {
      this.pressed = false;
      this.onOpen();
    })
  }
}

@ComponentV2
export struct FeedSkeletonCard {
  @Param @Require darkMode: boolean;
  @Param @Require themeId: string;
  @Param motionEnabled: boolean = true;
  @Param compact: boolean = false;
  @Local private pulse: boolean = false;
  private timerId: number = -1;

  aboutToAppear(): void {
    if (!this.motionEnabled) return;
    this.timerId = setInterval(() => {
      this.pulse = !this.pulse;
    }, 760);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private fill(): string {
    const colors = feedColors(this.darkMode);
    return this.pulse && this.motionEnabled ? colors.skeletonPulse : colors.skeleton;
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Blank().width(48).height(16).borderRadius(6).backgroundColor(this.fill())
        Blank().width(56).height(16).borderRadius(6).backgroundColor(this.fill())
        Blank().layoutWeight(1)
        Blank().width(36).height(12).borderRadius(4).backgroundColor(this.fill())
      }.width('100%')

      Blank().width('84%').height(16).borderRadius(6).backgroundColor(this.fill())
      Blank().width('66%').height(13).borderRadius(5).backgroundColor(this.fill())
      if (!this.compact) {
        Blank().width('48%').height(13).borderRadius(5).backgroundColor(this.fill())
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.compact ? 82 : 132 })
    .padding({ left: 15, right: 14, top: 12, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
    .attributeModifier(themedCardSurface(this.darkMode, this.themeId))
    .animation(this.motionEnabled ? { duration: 680, curve: Curve.EaseInOut } : { duration: 0 })
  }
}
