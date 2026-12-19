import { curves } from '@kit.ArkUI';
import { ChatImage } from '../ChatImage';
import { feedListSummary, feedListTitle } from '../model/FeedPreview';
import { FeedCard } from '../model/PiGoTypes';
import {
  FeedChangeMetric,
  FeedConcentricRadii,
  FeedSemanticColors,
  feedChannelLabel,
  feedColors,
  feedCompactDate,
  feedExtractChange,
  feedGroupSurfaceBg,
  feedProviderLabel,
  feedRadii,
  feedWorkspaceShortName,
  feedRelativeTime,
  isFeedCardUnread
} from './FeedTokens';

const TOUCH_SLOP_VP = 12;

@ComponentV2
export struct FeedFocusCard {
  @Param @Require card: FeedCard;
  @Param @Require darkMode: boolean;
  @Param @Require themeId: string;
  @Param motionEnabled: boolean = true;
  @Event onOpen: () => void = () => {};
  @Event onToggleStar: () => void = () => {};

  @Local private pressed: boolean = false;
  @Local private starPop: boolean = false;
  @Local private pulse: boolean = false;
  private touchStartX: number = 0;
  private touchStartY: number = 0;
  private starPopTimer: number = -1;
  private pulseTimer: number = -1;

  aboutToAppear(): void {
    if (this.motionEnabled && this.card.priority === 'live_view') {
      this.pulseTimer = setInterval(() => {
        this.pulse = !this.pulse;
      }, 1100);
    }
  }

  aboutToDisappear(): void {
    if (this.starPopTimer !== -1) {
      clearTimeout(this.starPopTimer);
      this.starPopTimer = -1;
    }
    if (this.pulseTimer !== -1) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
  }

  private colors(): FeedSemanticColors {
    return feedColors(this.darkMode);
  }

  private changeMetric(): FeedChangeMetric {
    return feedExtractChange(this.card);
  }

  private kickerColor(): string {
    if (this.card.priority === 'live_view') return this.colors().unreadPip;
    if (this.card.priority === 'urgent') return this.colors().urgent;
    return this.colors().unreadPip;
  }

  private kickerText(): string {
    const src = this.card.channel === 'agent' ? feedProviderLabel(this.card) : feedChannelLabel(this.card.channel);
    const time = feedRelativeTime(this.card.updated_at ?? this.card.created_at);
    const head = this.card.priority === 'live_view' ? '实况异动' : '优先关注';
    return time ? `${head} · ${src} · ${time}` : `${head} · ${src}`;
  }

  private summaryLine(): string {
    const base = feedListSummary(this.card);
    const extras: string[] = [];
    if (this.card.session_ref && this.card.session_ref.session_id) {
      extras.push('可接管会话');
    } else if (this.card.actions && this.card.actions.length > 0) {
      extras.push(`${this.card.actions.length} 个快捷动作`);
    }
    if (base && extras.length > 0) return `${base} · ${extras.join(' · ')}`;
    if (base) return base;
    if (extras.length > 0) return extras.join(' · ');
    return '点击查看完整分析与上下文';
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

  private triggerStar(): void {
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

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Blank()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.kickerColor())
          .opacity(this.motionEnabled && this.card.priority === 'live_view' && this.pulse ? 0.35 : 1)
          .animation(this.motionEnabled ? { duration: 900, curve: Curve.EaseInOut } : { duration: 0 })

        Text(this.kickerText())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontFeature('"tnum" 1')
          .fontColor(this.kickerColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.card.channel === 'stock' && this.changeMetric().text) {
          Text(this.changeMetric().text)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontFeature('"tnum" 1')
            .fontColor(this.changeMetric().direction === 'down' ? this.colors().down : this.colors().up)
        }

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(this.card.starred ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(15)
            .fontColor([this.card.starred ? this.colors().star : $r('app.color.pigo_muted')])
            .scale(this.starPop ? { x: 1.24, y: 1.24 } : { x: 1, y: 1 })
            .animation(this.motionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.72) } : { duration: 0 })
            .accessibilityLevel('no')
        }
        .width(22)
        .height(22)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -11, y: -11, width: 44, height: 44 })
        .accessibilityText(this.card.starred ? '取消收藏' : '收藏')
        .onClick(() => { this.triggerStar(); })
      }.width('100%')

      Text(feedListTitle(this.card)).fontFamily($r('app.string.reading_font'))
        .fontSize(20).letterSpacing(0.2)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text'))
        .lineHeight(27).lineBreakStrategy(LineBreakStrategy.BALANCED)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Text(this.summaryLine()).fontFamily($r('app.string.reading_font'))
        .fontSize(15)
        .fontColor(this.colors().unreadSummary)
        .lineHeight(23)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .id('feed-focus-spotlight')
    .width('100%')
    .padding({ left: 15, right: 14, top: 12, bottom: 12 })
    .alignItems(HorizontalAlign.Start)
    .borderRadius(feedRadii(this.themeId).outer)
    .backgroundColor(this.colors().spotlightBg)
    .border({ width: 1, radius: feedRadii(this.themeId).outer, color: this.colors().spotlightBorder })
    .opacity(this.pressed ? 0.94 : 1)
    .scale(this.motionEnabled && this.pressed ? { x: 0.988, y: 0.988 } : { x: 1, y: 1 })
    .animation(this.motionEnabled
      ? { curve: curves.responsiveSpringMotion(0.24, 0.88) }
      : { duration: 80, curve: Curve.EaseOut })
    .onTouch((event: TouchEvent) => { this.handleTouch(event); })
    .onClick(() => {
      this.pressed = false;
      this.onOpen();
    })
  }
}

@ComponentV2
export struct FeedCardItem {
  @Param @Require card: FeedCard;
  @Param @Require darkMode: boolean;
  @Param @Require themeId: string;
  @Param compact: boolean = false;
  @Param groupFirst: boolean = true;
  @Param groupLast: boolean = true;
  @Param motionEnabled: boolean = true;
  @Event onOpen: () => void = () => {};
  @Event onToggleStar: () => void = () => {};
  @Event onSession: () => void = () => {};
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

  private radii(): FeedConcentricRadii {
    return feedRadii(this.themeId);
  }

  private unread(): boolean {
    return isFeedCardUnread(this.card);
  }

  private changeMetric(): FeedChangeMetric {
    return feedExtractChange(this.card);
  }

  private pipColor(): string {
    if (this.card.priority === 'live_view') return this.colors().unreadPip;
    if (this.card.priority === 'urgent') return this.colors().urgent;
    return this.colors().unreadPip;
  }

  private sourceLabel(): string {
    if (this.card.channel === 'agent') return feedProviderLabel(this.card);
    return feedChannelLabel(this.card.channel);
  }

  private metaLineText(): string {
    const parts: string[] = [this.sourceLabel()];
    if (this.card.channel === 'agent') {
      const workspace = feedWorkspaceShortName(this.card.session_ref?.workspace);
      if (workspace) parts.push(workspace);
    }
    const time = (!this.compact && this.card.card_type === 'digest')
      ? feedCompactDate(this.card.created_at)
      : feedRelativeTime(this.card.updated_at ?? this.card.created_at);
    if (time) parts.push(time);
    if (this.compact && this.card.image_urls?.length) parts.push('含图');
    return parts.join(' · ');
  }

  private summaryText(): string {
    return feedListSummary(this.card);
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

  private summaryColor(): ResourceColor {
    return this.unread() ? this.colors().unreadSummary : this.colors().readSummary;
  }

  private metaColor(): ResourceColor {
    return $r('app.color.pigo_muted');
  }

  private metricColor(): string {
    return this.changeMetric().direction === 'down' ? this.colors().down : this.colors().up;
  }

  private topCorner(): number {
    if (!this.compact) return this.radii().outer;
    return this.groupFirst ? this.radii().outer : 0;
  }

  private bottomCorner(): number {
    if (!this.compact) return this.radii().outer;
    return this.groupLast ? this.radii().outer : 0;
  }

  @Builder
  quietMetaRow() {
    Row({ space: 6 }) {
      if (this.unread()) {
        Blank()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.pipColor())
      }

      if (this.card.priority === 'live_view' || this.card.priority === 'urgent') {
        Text(this.card.priority === 'live_view' ? (this.card.channel === 'agent' ? '运行中' : '实况') : '紧急')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pipColor())
      }

      Text(this.metaLineText())
        .fontSize(12)
        .fontFeature('"tnum" 1')
        .fontWeight(this.unread() ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.metaColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.card.channel === 'stock' && this.changeMetric().text) {
        Text(this.changeMetric().text)
          .fontSize(12)
          .fontWeight(this.unread() ? FontWeight.Medium : FontWeight.Normal)
          .fontFeature('"tnum" 1')
          .fontColor(this.metricColor())
      }

      if (this.card.channel === 'agent' && this.card.session_ref?.session_id) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.message')).fontSize(13).fontColor([this.colors().unreadPip])
            Text(this.card.priority === 'live_view' ? '接管' : '跟进')
              .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.colors().unreadPip)
          }
        }.height(26).padding({ left: 8, right: 8 }).borderRadius(8)
          .responseRegion({ x: 0, y: -9, width: '100%', height: 44 })
          .backgroundColor(this.colors().tabActiveBg).accessibilityText('进入关联会话')
          .onClick(() => { this.onSession(); })
      }
      if (this.card.channel !== 'agent' || this.card.starred) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(this.card.starred ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(15)
            .fontColor([this.card.starred ? this.colors().star : $r('app.color.pigo_muted')])
            .scale(this.starPop ? { x: 1.24, y: 1.24 } : { x: 1, y: 1 })
            .animation(this.motionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.72) } : { duration: 0 })
            .accessibilityLevel('no')
        }
        .width(20)
        .height(20)
        .padding(0)
        .borderRadius(10)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -12, y: -12, width: 44, height: 44 })
        .accessibilityText(this.card.starred ? '取消收藏' : '收藏')
        .onClick(() => { this.triggerStarToggle(); })
      }
    }.width('100%')
  }

  @Builder
  compactCardBody() {
    Column({ space: 0 }) {
      Column({ space: 4 }) {
        this.quietMetaRow()

        Text(feedListTitle(this.card)).fontFamily($r('app.string.reading_font'))
          .fontSize(17)
          .fontWeight(this.unread() ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.unread() ? $r('app.color.pigo_text') : this.colors().readTitle)
          .lineHeight(24).lineBreakStrategy(LineBreakStrategy.BALANCED)
          .wordBreak(WordBreak.BREAK_WORD)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (this.summaryText()) {
          Text(this.summaryText()).fontFamily($r('app.string.reading_font'))
            .fontSize(14)
            .fontColor(this.summaryColor())
            .lineHeight(21)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 15, right: 14, top: 11, bottom: 11 })
      .alignItems(HorizontalAlign.Start)

      if (!this.groupLast) {
        Row() {
          Blank()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.colors().rowDivider)
        }
        .width('100%')
        .padding({ left: 15, right: 14 })
      }
    }.width('100%')
  }

  @Builder
  largeCardBody() {
    Column({ space: 5 }) {
      this.quietMetaRow()

      Text(feedListTitle(this.card)).fontFamily($r('app.string.reading_font'))
        .fontSize(18)
        .fontWeight(this.unread() ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.unread() ? $r('app.color.pigo_text') : this.colors().readTitle)
        .lineHeight(25).lineBreakStrategy(LineBreakStrategy.BALANCED)
        .maxLines(this.card.channel === 'agent' && this.summaryText() ? 1 : 2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')

      if (this.summaryText()) {
        Text(this.summaryText()).fontFamily($r('app.string.reading_font'))
          .fontSize(14)
          .fontColor(this.summaryColor())
          .lineHeight(21)
          .maxLines(this.card.channel === 'agent' ? 2 : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_WORD)
          .width('100%')
      }

      if (this.card.image_urls && this.card.image_urls.length > 0) {
        Column() {
          ChatImage({
            label: this.card.channel === 'stock' ? '行情图' : '附图',
            remoteUrl: /^https?:\/\//i.test(this.card.image_urls[0]) ? this.card.image_urls[0] : '',
            load: (): Promise<string> => this.onLoadImage(0, this.card.image_urls![0]),
            open: (source: string, label: string): void => { this.onOpenImage(source, label); }
          })
        }
        .width('100%')
        .opacity(this.unread() ? 1 : 0.72)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 15, top: 13, bottom: 13 })
    .alignItems(HorizontalAlign.Start)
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
    .backgroundColor(feedGroupSurfaceBg(this.themeId, this.darkMode))
    .borderRadius({
      topLeft: this.topCorner(),
      topRight: this.topCorner(),
      bottomLeft: this.bottomCorner(),
      bottomRight: this.bottomCorner()
    })
    .border({
      width: {
        top: (!this.compact || this.groupFirst) ? 1 : 0,
        bottom: (!this.compact || this.groupLast) ? 1 : 0,
        left: 1,
        right: 1
      },
      color: this.colors().groupBorder,
      radius: {
        topLeft: this.topCorner(),
        topRight: this.topCorner(),
        bottomLeft: this.bottomCorner(),
        bottomRight: this.bottomCorner()
      }
    })
    .opacity(this.pressed ? 0.88 : 1)
    .scale(this.motionEnabled && !this.compact && this.pressed ? { x: 0.99, y: 0.99 } : { x: 1, y: 1 })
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
    }, 820);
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
        Blank().width(76).height(12).borderRadius(4).backgroundColor(this.fill())
        Blank().layoutWeight(1)
        Blank().width(32).height(12).borderRadius(4).backgroundColor(this.fill())
      }.width('100%')

      Blank().width('80%').height(15).borderRadius(5).backgroundColor(this.fill())
      Blank().width('62%').height(12).borderRadius(4).backgroundColor(this.fill())
      if (!this.compact) {
        Blank().width('44%').height(12).borderRadius(4).backgroundColor(this.fill())
      }
    }
    .width('100%')
    .constraintSize({ minHeight: this.compact ? 76 : 112 })
    .padding({ left: 16, right: 15, top: 13, bottom: 13 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(feedGroupSurfaceBg(this.themeId, this.darkMode))
    .borderRadius(feedRadii(this.themeId).outer)
    .border({ width: 1, radius: feedRadii(this.themeId).outer, color: feedColors(this.darkMode).groupBorder })
    .animation(this.motionEnabled ? { duration: 720, curve: Curve.EaseInOut } : { duration: 0 })
  }
}
