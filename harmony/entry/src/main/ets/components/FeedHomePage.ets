import { curves } from '@kit.ArkUI';
import { canvasFadeStops } from '../Appearance';
import { glassCardSurface, immersiveSurface } from '../Immersive';
import { FEED_CHANNEL_TABS, FEED_UNDO_WINDOW_MS, FeedChannelTab } from '../model/FeedController';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { ActiveLiveCard, FeedCard } from '../model/PiGoTypes';
import { CardParticleDissolve } from './CardParticleDissolve';
import { FeedCardItem, FeedSkeletonCard } from './FeedCardItem';
import {
  feedCardAccentHex,
  feedChannelPalette,
  feedColors,
  feedDayGroupKey,
  feedDayGroupLabel,
  feedRadii,
  isFeedCardUnread
} from './FeedTokens';
import { headerSymbol } from './HeaderSymbol';

@ComponentV2
struct FeedUndoToast {
  @Param @Require title: string;
  @Param @Require seq: number;
  @Param @Require darkMode: boolean;
  @Param motionEnabled: boolean = true;
  @Event onUndo: () => void = () => {};
  @Local private progress: number = 1;
  private startTimer: number = -1;

  aboutToAppear(): void {
    this.restartBar();
  }

  aboutToDisappear(): void {
    if (this.startTimer !== -1) {
      clearTimeout(this.startTimer);
      this.startTimer = -1;
    }
  }

  @Monitor('seq')
  onSeqChanged(): void {
    this.restartBar();
  }

  private restartBar(): void {
    if (this.startTimer !== -1) {
      clearTimeout(this.startTimer);
      this.startTimer = -1;
    }
    this.progress = 1;
    if (!this.motionEnabled) return;
    this.startTimer = setTimeout(() => {
      this.startTimer = -1;
      this.progress = 0;
    }, 32);
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(14)
          .fontColor([feedColors(this.darkMode).undoMuted])
          .accessibilityLevel('no')
        Text(`已删除「${this.title}」`)
          .fontSize(13)
          .fontColor(feedColors(this.darkMode).undoText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Button({ type: ButtonType.Normal }) {
          Text('撤销')
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(feedColors(this.darkMode).undoAction)
            .padding({ left: 10, right: 10 })
        }
        .id('feed-undo-delete')
        .height(34)
        .padding(0)
        .borderRadius(10)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -6, y: -5, width: 64, height: 44 })
        .accessibilityText('撤销删除')
        .onClick(() => { this.onUndo(); })
      }
      .width('100%')
      .padding({ left: 14, right: 6, top: 8, bottom: 7 })

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(2)
          .backgroundColor(feedColors(this.darkMode).undoTrack)
        Row()
          .width(`${Math.round(this.progress * 100)}%`)
          .height(2)
          .backgroundColor(feedColors(this.darkMode).undoAction)
          .animation(this.motionEnabled && this.progress === 0
            ? { duration: FEED_UNDO_WINDOW_MS - 60, curve: Curve.Linear }
            : { duration: 0 })
      }
      .width('100%')
      .height(2)
    }
    .width('100%')
    .clip(true)
    .borderRadius(14)
    .backgroundColor(feedColors(this.darkMode).undoBg)
    .backdropBlur(28)
    .border({ width: 1, radius: 14, color: feedColors(this.darkMode).undoBorder })
    .shadow({ radius: 20, offsetY: 6, color: '#44000000' })
  }
}

@ComponentV2
struct FeedLiveSpotlight {
  @Param @Require live: ActiveLiveCard;
  @Param @Require darkMode: boolean;
  @Param @Require themeId: string;
  @Param motionEnabled: boolean = true;
  @Event onOpen: () => void = () => {};
  @Local private pulse: boolean = false;
  private timerId: number = -1;

  aboutToAppear(): void {
    if (!this.motionEnabled) return;
    this.timerId = setInterval(() => {
      this.pulse = !this.pulse;
    }, 900);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  build() {
    Row({ space: 10 }) {
      Row({ space: 4 }) {
        Blank()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor('#FFFFFF')
          .opacity(this.motionEnabled && this.pulse ? 0.35 : 1)
          .animation(this.motionEnabled ? { duration: 800, curve: Curve.EaseInOut } : { duration: 0 })
        Text('实况')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
      }
      .padding({ left: 7, right: 7, top: 3, bottom: 3 })
      .borderRadius(feedRadii(this.themeId).badge)
      .backgroundColor(feedColors(this.darkMode).up)

      Column({ space: 2 }) {
        Text(this.live.title)
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.pigo_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.live.summary && this.live.summary !== this.live.title) {
          Text(this.live.summary)
            .fontSize(11.5)
            .fontColor(feedColors(this.darkMode).unreadSummary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([feedColors(this.darkMode).up])
        .accessibilityLevel('no')
    }
    .id('feed-live-spotlight')
    .width('100%')
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .borderRadius(feedRadii(this.themeId).outer)
    .backgroundColor(feedColors(this.darkMode).upSoft)
    .border({ width: 1, radius: feedRadii(this.themeId).outer, color: feedColors(this.darkMode).upBorder })
    .accessibilityText(`实况推送 ${this.live.title}`)
    .onClick(() => { this.onOpen(); })
  }
}

@ComponentV2
export struct FeedHomePage {
  @Param @Require store: PiGoPageStore;
  private readonly listScroller: ListScroller = new ListScroller();
  @Local private showScrollTop: boolean = false;
  private currentScrollY: number = 0;
  private scrollRestoreTimer: number = -1;

  aboutToDisappear(): void {
    if (this.scrollRestoreTimer !== -1) {
      clearTimeout(this.scrollRestoreTimer);
      this.scrollRestoreTimer = -1;
    }
    this.store.feed.saveScrollOffset(this.store.feed.state.activeChannel, this.currentScrollY);
  }

  private isCompactMode(): boolean {
    return this.store.feed.state.activeChannel === 'all';
  }

  private displayedCards(): FeedCard[] {
    return this.store.feed.displayedCards();
  }

  private isUnread(card: FeedCard): boolean {
    return isFeedCardUnread(card);
  }

  private particleAccentHex(card: FeedCard): string {
    return feedCardAccentHex(card, this.store.darkMode);
  }

  private activeAccentColor(): string {
    return feedChannelPalette(this.store.feed.state.activeChannel, this.store.darkMode).main;
  }

  private activeAccentOnMain(): string {
    return feedChannelPalette(this.store.feed.state.activeChannel, this.store.darkMode).onMain;
  }

  private selectChannelWithScroll(tabId: string): void {
    const prevChannel = this.store.feed.state.activeChannel;
    if (prevChannel === tabId) {
      if (this.currentScrollY > 40) {
        this.scrollToTop();
      } else {
        this.store.feed.selectChannel(tabId);
      }
      return;
    }
    try {
      this.listScroller.closeAllSwipeActions();
    } catch {}
    this.store.feed.saveScrollOffset(prevChannel, this.currentScrollY);
    this.store.feed.selectChannel(tabId);
    const targetOffset = this.store.feed.scrollOffsetFor(tabId);
    this.currentScrollY = targetOffset;
    this.showScrollTop = targetOffset > 260;
    this.store.feed.setScrolledDown(targetOffset > 140);
    if (this.scrollRestoreTimer !== -1) clearTimeout(this.scrollRestoreTimer);
    this.scrollRestoreTimer = setTimeout(() => {
      this.scrollRestoreTimer = -1;
      try {
        this.listScroller.scrollTo({ xOffset: 0, yOffset: targetOffset, animation: false });
      } catch {}
    }, 16);
  }

  private scrollToTop(): void {
    this.store.feed.clearNewArrivals();
    this.showScrollTop = false;
    this.currentScrollY = 0;
    this.store.feed.setScrolledDown(false);
    try {
      this.listScroller.scrollToIndex(0, this.store.themeMotionEnabled, ScrollAlign.START);
    } catch {}
  }

  private dayHeaderForIndex(cards: FeedCard[], index: number): string {
    if (index < 0 || index >= cards.length) return '';
    const key = feedDayGroupKey(cards[index].created_at);
    if (index === 0) return feedDayGroupLabel(key);
    const prevKey = feedDayGroupKey(cards[index - 1].created_at);
    return key !== prevKey ? feedDayGroupLabel(key) : '';
  }

  private headerSubtitle(): string {
    if (!this.store.isPaired) return '个人定制推送信息流';
    const base = this.store.computerTitle();
    const unread = this.store.feed.state.unreadCounts.all;
    if (unread > 0) return `${base} · ${unread} 条未读`;
    return `${base} · 全部已读`;
  }

  @Builder
  cardSwipeStart(card: FeedCard) {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Normal }) {
        Column({ space: 3 }) {
          SymbolGlyph(this.isUnread(card) ? $r('sys.symbol.checkmark_circle') : $r('sys.symbol.circle'))
            .fontSize(17)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text(this.isUnread(card) ? '已读' : '未读')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-read-${card.id}`)
      .width(64)
      .height('100%')
      .padding(0)
      .borderRadius(feedRadii(this.store.themeId).outer)
      .backgroundColor(feedColors(this.store.darkMode).swipeReadBg)
      .accessibilityText(this.isUnread(card) ? `标为已读 ${card.title}` : `标为未读 ${card.title}`)
      .onClick(() => {
        try {
          this.listScroller.closeAllSwipeActions();
        } catch {}
        void this.store.feed.markRead(card.id, this.isUnread(card), true);
      })

      Button({ type: ButtonType.Normal }) {
        Column({ space: 3 }) {
          SymbolGlyph(card.starred ? $r('sys.symbol.star') : $r('sys.symbol.star_fill'))
            .fontSize(17)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text(card.starred ? '取消' : '收藏')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-swipe-star-${card.id}`)
      .width(64)
      .height('100%')
      .padding(0)
      .borderRadius(feedRadii(this.store.themeId).outer)
      .backgroundColor(feedColors(this.store.darkMode).swipeStarBg)
      .accessibilityText(card.starred ? `取消收藏 ${card.title}` : `收藏 ${card.title}`)
      .onClick(() => {
        try {
          this.listScroller.closeAllSwipeActions();
        } catch {}
        void this.store.feed.toggleStar(card);
      })
    }
    .height('100%')
    .padding({ right: 8 })
  }

  @Builder
  cardSwipeDelete(card: FeedCard) {
    Row() {
      Button({ type: ButtonType.Normal }) {
        Column({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(17)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text('删除')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-delete-${card.id}`)
      .width(70)
      .height('100%')
      .padding(0)
      .borderRadius(feedRadii(this.store.themeId).outer)
      .backgroundColor(feedColors(this.store.darkMode).swipeDeleteBg)
      .accessibilityText(`删除卡片 ${card.title}`)
      .onClick(() => {
        try {
          this.listScroller.closeAllSwipeActions();
        } catch {}
        this.store.feed.deleteCard(card, true);
      })
    }
    .height('100%')
    .padding({ left: 8 })
  }

  @Builder
  cardParticleOverlay(card: FeedCard) {
    if (this.store.feed.isDeleting(card.id)) {
      CardParticleDissolve({
        accentColor: this.particleAccentHex(card),
        darkMode: this.store.darkMode,
        motionEnabled: this.store.themeMotionEnabled,
        onFinished: () => {
          this.store.feed.finishDeleteAnimation(card.id);
        }
      })
    }
  }

  @Builder
  topHeader() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 7 }) {
            Text('Pi Go')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.pigo_text'))
            if (this.store.feed.state.activeLiveCard) {
              Row({ space: 3 }) {
                Blank().width(5).height(5).borderRadius(3).backgroundColor('#FFFFFF')
                Text('LIVE')
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(6)
              .backgroundColor(feedColors(this.store.darkMode).up)
              .onClick(() => {
                if (this.store.feed.state.activeLiveCard) {
                  void this.store.feed.openCardById(this.store.feed.state.activeLiveCard.id);
                }
              })
            }
          }
          Text(this.headerSubtitle())
            .fontSize(12)
            .fontFeature('"tnum" 1')
            .fontColor($r('app.color.pigo_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .id('feed-home-title')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .gesture(
          LongPressGesture({ repeat: false, duration: 1000 })
            .onAction(() => {
              this.store.enterTakeoverConsole(undefined, true);
            })
        )

        if (this.store.isPaired && this.store.feed.currentChannelUnreadCount() > 0) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.checkmark_circle'), this.activeAccentColor(), 20)
          }
          .id('feed-mark-all-read')
          .width(44).height(44).padding(0).borderRadius(22)
          .backgroundColor(Color.Transparent)
          .attributeModifier(immersiveSurface(this.store.darkMode))
          .accessibilityText('全部标为已读')
          .onClick(() => { void this.store.feed.markAllRead(); })
        }

        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.gearshape'), $r('app.color.pigo_text'), 20)
        }
        .id('feed-open-settings')
        .width(44).height(44).padding(0).borderRadius(22)
        .backgroundColor(Color.Transparent)
        .attributeModifier(immersiveSurface(this.store.darkMode))
        .accessibilityText('设置')
        .onClick(() => { this.store.openMine(); })
      }.width('100%')

      if (this.store.isPaired) {
        this.channelStrip()
      }
    }
    .width('100%')
    .padding({
      left: 14,
      right: 14,
      top: this.store.statusBarHeight + 8,
      bottom: 8
    })
    .linearGradient({
      direction: GradientDirection.Bottom,
      colors: canvasFadeStops(this.store.themeCanvas())
    })
  }

  @Builder
  channelStrip() {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(FEED_CHANNEL_TABS, (tab: FeedChannelTab) => {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              if (this.store.feed.state.activeChannel !== tab.id && tab.id !== 'all') {
                Blank()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(feedChannelPalette(tab.id, this.store.darkMode).main)
              }
              Text(tab.label)
                .fontSize(12.5)
                .fontWeight(this.store.feed.state.activeChannel === tab.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.store.feed.state.activeChannel === tab.id
                  ? feedChannelPalette(tab.id, this.store.darkMode).onMain
                  : $r('app.color.pigo_text'))
              if (this.store.feed.channelBadgeCount(tab.id) > 0) {
                Text(this.store.feed.channelBadgeCount(tab.id) > 99 ? '99+' : `${this.store.feed.channelBadgeCount(tab.id)}`)
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature('"tnum" 1')
                  .fontColor(this.store.feed.state.activeChannel === tab.id
                    ? feedChannelPalette(tab.id, this.store.darkMode).main
                    : feedChannelPalette(tab.id, this.store.darkMode).onMain)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(8)
                  .backgroundColor(this.store.feed.state.activeChannel === tab.id
                    ? feedChannelPalette(tab.id, this.store.darkMode).onMain
                    : feedChannelPalette(tab.id, this.store.darkMode).main)
              }
            }.padding({ left: 10, right: 10 })
          }
          .id(`feed-channel-${tab.id}`)
          .height(32)
          .padding(0)
          .borderRadius(16)
          .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
          .backgroundColor(this.store.feed.state.activeChannel === tab.id
            ? feedChannelPalette(tab.id, this.store.darkMode).main
            : Color.Transparent)
          .attributeModifier(this.store.feed.state.activeChannel === tab.id ? undefined : glassCardSurface(this.store.darkMode, 16))
          .accessibilitySelected(this.store.feed.state.activeChannel === tab.id)
          .animation(this.store.themeMotionEnabled ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
          .onClick(() => { this.selectChannelWithScroll(tab.id); })
        }, (tab: FeedChannelTab): string => `${tab.id}:${this.store.feed.state.activeChannel === tab.id ? 1 : 0}:${this.store.feed.channelBadgeCount(tab.id)}`)

        Blank()
          .width(1)
          .height(16)
          .margin({ left: 2, right: 2 })
          .backgroundColor(feedColors(this.store.darkMode).hairline)

        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            Blank()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.store.feed.state.unreadOnly
                ? this.activeAccentOnMain()
                : this.activeAccentColor())
            Text('未读')
              .fontSize(12.5)
              .fontWeight(this.store.feed.state.unreadOnly ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.store.feed.state.unreadOnly ? this.activeAccentOnMain() : $r('app.color.pigo_text'))
          }.padding({ left: 10, right: 10 })
        }
        .id('feed-filter-unread')
        .height(32)
        .padding(0)
        .borderRadius(16)
        .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
        .backgroundColor(this.store.feed.state.unreadOnly ? this.activeAccentColor() : Color.Transparent)
        .attributeModifier(this.store.feed.state.unreadOnly ? undefined : glassCardSurface(this.store.darkMode, 16))
        .accessibilitySelected(this.store.feed.state.unreadOnly)
        .accessibilityText('仅看未读')
        .animation(this.store.themeMotionEnabled ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
        .onClick(() => { this.store.feed.toggleUnreadOnly(); })
      }.padding({ top: 3, bottom: 3 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  @Builder
  daySectionHeader(label: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_muted'))
      Blank()
        .height(0.5)
        .layoutWeight(1)
        .backgroundColor(feedColors(this.store.darkMode).hairline)
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
  }

  @Builder
  unpairedWelcome() {
    Column({ space: 14 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.bell_fill')).fontSize(30).fontColor([this.activeAccentColor()]).accessibilityLevel('no')
      }.width(64).height(64).borderRadius(20).backgroundColor(feedChannelPalette('all', this.store.darkMode).soft)
      Text('欢迎使用 Pi Go').fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_text'))
      Text('连接你的电脑后，盯盘信号、每日日报与后台任务推送会汇聚在这里。')
        .fontSize(14).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(22)
        .constraintSize({ maxWidth: 300 })
      Row({ space: 12 }) {
        Button('连接电脑', { type: ButtonType.Normal })
          .id('feed-connect-computer')
          .height(44).padding({ left: 24, right: 24 }).borderRadius(12)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor(this.activeAccentColor()).fontColor(this.activeAccentOnMain())
          .onClick(() => { this.store.openComputers(); })
        Button('设置', { type: ButtonType.Normal })
          .height(44).padding({ left: 20, right: 20 }).borderRadius(12)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .onClick(() => { this.store.openMine(); })
      }
    }
    .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(24)
  }

  private emptyStateTitle(): string {
    if (this.store.feed.state.error) return this.store.feed.state.error;
    if (this.store.feed.state.unreadOnly) return '当前没有未读推送';
    const ch = this.store.feed.state.activeChannel;
    if (ch === 'starred') return '还没有收藏的卡片';
    if (ch === 'stock') return '暂无盯盘异动推送';
    if (ch === 'daily') return '暂无日报推送';
    if (ch === 'agent') return '暂无后台任务动态';
    return '当前频道暂无推送';
  }

  private emptyStateBody(): string {
    if (this.store.feed.state.unreadOnly) return '所有推送都已看完，点击下方可查看全部历史推送。';
    if (this.store.feed.state.activeChannel === 'starred') return '在卡片上轻点星标或右滑即可加入收藏，方便随时回看。';
    return '通过电脑端脚本或 pi-go push 推送的卡片会实时出现在这里。';
  }

  private emptyStateSymbol(): Resource {
    if (this.store.feed.state.unreadOnly) return $r('sys.symbol.checkmark_circle');
    if (this.store.feed.state.activeChannel === 'starred') return $r('sys.symbol.star');
    if (this.store.feed.state.activeChannel === 'daily') return $r('sys.symbol.doc');
    if (this.store.feed.state.activeChannel === 'agent') return $r('sys.symbol.code_square');
    return $r('sys.symbol.bell');
  }

  @Builder
  emptyFeedState() {
    Column({ space: 12 }) {
      Stack() {
        SymbolGlyph(this.emptyStateSymbol())
          .fontSize(26)
          .fontColor([this.activeAccentColor()])
          .accessibilityLevel('no')
      }.width(54).height(54).borderRadius(16).backgroundColor(feedChannelPalette(this.store.feed.state.activeChannel, this.store.darkMode).soft)
      Text(this.emptyStateTitle())
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).textAlign(TextAlign.Center)
      Text(this.emptyStateBody())
        .fontSize(13).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(20)
        .constraintSize({ maxWidth: 280 })
      Row({ space: 10 }) {
        if (this.store.feed.state.unreadOnly) {
          Button('查看全部推送', { type: ButtonType.Normal })
            .height(40).padding({ left: 18, right: 18 }).borderRadius(12)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(this.activeAccentColor()).fontColor(this.activeAccentOnMain())
            .onClick(() => { this.store.feed.setUnreadOnly(false); })
        } else if (this.store.feed.state.activeChannel !== 'all') {
          Button('切换到全部', { type: ButtonType.Normal })
            .height(40).padding({ left: 18, right: 18 }).borderRadius(12)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(this.activeAccentColor()).fontColor(this.activeAccentOnMain())
            .onClick(() => { this.selectChannelWithScroll('all'); })
        }
        Button('刷新', { type: ButtonType.Normal })
          .height(40).padding({ left: 18, right: 18 }).borderRadius(12)
          .fontSize(13).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .onClick(() => { void this.store.feed.refresh(false); })
      }
    }.width('100%').padding({ top: 68, left: 24, right: 24, bottom: 48 }).alignItems(HorizontalAlign.Center)
  }

  @Builder
  floatingThumbOverlays() {
    Column({ space: 10 }) {
      if (this.showScrollTop || this.store.feed.state.newArrivalCount > 0) {
        Row() {
          Blank().layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.arrow_up'))
                .fontSize(14)
                .fontColor([this.store.feed.state.newArrivalCount > 0 ? this.activeAccentOnMain() : $r('app.color.pigo_text')])
                .accessibilityLevel('no')
              if (this.store.feed.state.newArrivalCount > 0) {
                Text(`${this.store.feed.state.newArrivalCount} 条新推送`)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature('"tnum" 1')
                  .fontColor(this.activeAccentOnMain())
              }
            }
            .padding({ left: this.store.feed.state.newArrivalCount > 0 ? 12 : 0, right: this.store.feed.state.newArrivalCount > 0 ? 12 : 0 })
            .justifyContent(FlexAlign.Center)
          }
          .id('feed-scroll-top')
          .height(44)
          .constraintSize({ minWidth: 44 })
          .padding(0)
          .borderRadius(22)
          .backgroundColor(this.store.feed.state.newArrivalCount > 0 ? this.activeAccentColor() : Color.Transparent)
          .attributeModifier(this.store.feed.state.newArrivalCount > 0 ? undefined : glassCardSurface(this.store.darkMode, 22, true))
          .accessibilityText(this.store.feed.state.newArrivalCount > 0 ? `回到顶部查看 ${this.store.feed.state.newArrivalCount} 条新推送` : '回到顶部')
          .onClick(() => { this.scrollToTop(); })
        }
        .width('100%')
        .transition(
          TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }))
            .animation(this.store.themeMotionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.85) } : { duration: 100 })
        )
      }

      if (this.store.feed.state.undoCard) {
        FeedUndoToast({
          title: this.store.feed.state.undoTitle,
          seq: this.store.feed.state.undoSeq,
          darkMode: this.store.darkMode,
          motionEnabled: this.store.themeMotionEnabled,
          onUndo: (): void => { this.store.feed.undoDelete(); }
        })
          .transition(
            TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 18 }))
              .animation(this.store.themeMotionEnabled ? { curve: curves.responsiveSpringMotion(0.3, 0.86) } : { duration: 120 })
          )
      }
    }
    .width('100%')
    .padding({ left: 14, right: 14, bottom: this.store.bottomPad() + 14 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        this.topHeader()
        if (this.store.loading) {
          Column({ space: 10 }) {
            LoadingProgress().width(30).height(30).color(this.activeAccentColor())
            Text('正在读取配置…').fontSize(13).fontColor($r('app.color.pigo_muted'))
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        } else if (!this.store.isPaired) {
          this.unpairedWelcome()
        } else {
          Refresh({ refreshing: this.store.feed.state.refreshing }) {
            List({ space: this.isCompactMode() ? 7 : 10, scroller: this.listScroller }) {
              if (this.store.feed.state.activeLiveCard &&
                (this.store.feed.state.activeChannel === 'all' ||
                  this.store.feed.state.activeChannel === this.store.feed.state.activeLiveCard.channel)) {
                ListItem() {
                  FeedLiveSpotlight({
                    live: this.store.feed.state.activeLiveCard!,
                    darkMode: this.store.darkMode,
                    themeId: this.store.themeId,
                    motionEnabled: this.store.themeMotionEnabled,
                    onOpen: (): void => {
                      if (this.store.feed.state.activeLiveCard) {
                        void this.store.feed.openCardById(this.store.feed.state.activeLiveCard.id);
                      }
                    }
                  })
                }
              }

              if (this.store.feed.state.showSkeleton && this.displayedCards().length === 0) {
                ListItem() {
                  Column({ space: this.isCompactMode() ? 7 : 10 }) {
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                  }.width('100%').padding({ top: 4 })
                }
              } else if (!this.store.feed.state.loading && this.displayedCards().length === 0) {
                ListItem() {
                  this.emptyFeedState()
                }
              } else {
                ForEach(this.displayedCards(), (card: FeedCard, index: number) => {
                  ListItem() {
                    Column({ space: 0 }) {
                      if (this.dayHeaderForIndex(this.displayedCards(), index)) {
                        this.daySectionHeader(this.dayHeaderForIndex(this.displayedCards(), index))
                      }
                      Column() {
                        Column() {
                          FeedCardItem({
                            card: card,
                            darkMode: this.store.darkMode,
                            themeId: this.store.themeId,
                            compact: this.isCompactMode(),
                            motionEnabled: this.store.themeMotionEnabled,
                            onOpen: (): void => { void this.store.feed.openCard(card); },
                            onToggleStar: (): void => { void this.store.feed.toggleStar(card); },
                            onLoadImage: (imgIndex: number, url: string): Promise<string> =>
                              this.store.feed.loadCardImage(card.id, imgIndex, url),
                            onOpenImage: (source: string, label: string): void => {
                              this.store.fileController.showChatImage(source, label);
                            }
                          })
                        }
                        .width('100%')
                        .opacity(this.store.feed.isDeleting(card.id) ? 0 : 1)
                        .scale(this.store.feed.isDeleting(card.id)
                          ? (this.store.themeMotionEnabled ? { x: 0.96, y: 0.96 } : { x: 1, y: 1 })
                          : { x: 1, y: 1 })
                        .translate({ x: this.store.feed.isDeleting(card.id) && this.store.themeMotionEnabled ? -12 : 0 })
                        .animation({ duration: this.store.themeMotionEnabled ? 220 : 120, curve: Curve.EaseIn })
                        .hitTestBehavior(this.store.feed.isDeleting(card.id) ? HitTestMode.None : HitTestMode.Default)
                      }
                      .width('100%')
                      .overlay(this.cardParticleOverlay(card))
                    }.width('100%')
                  }
                  .swipeAction({
                    start: this.store.feed.isDeleting(card.id) ? undefined : () => { this.cardSwipeStart(card); },
                    end: this.store.feed.isDeleting(card.id) ? undefined : () => { this.cardSwipeDelete(card); },
                    edgeEffect: SwipeEdgeEffect.None
                  })
                }, (card: FeedCard, index: number): string =>
                  `${card.id}:${card.updated_at ?? card.created_at}:${card.read_at ? 1 : 0}:${card.starred ? 1 : 0}:${this.isCompactMode() ? 's' : 'l'}:${this.dayHeaderForIndex(this.displayedCards(), index)}`)

                if (this.store.feed.state.loadingMore) {
                  ListItem() {
                    Row({ space: 8 }) {
                      LoadingProgress().width(16).height(16).color(this.activeAccentColor())
                      Text('加载更多…').fontSize(12).fontColor($r('app.color.pigo_muted'))
                    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 10, bottom: 14 })
                  }
                } else if (!this.store.feed.state.nextCursor && this.displayedCards().length > 4) {
                  ListItem() {
                    Row({ space: 8 }) {
                      Blank().width(24).height(0.5).backgroundColor(feedColors(this.store.darkMode).hairline)
                      Text('已经到底了').fontSize(11.5).fontColor($r('app.color.pigo_muted'))
                      Blank().width(24).height(0.5).backgroundColor(feedColors(this.store.darkMode).hairline)
                    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 10, bottom: 16 })
                  }
                }
              }
            }
            .width('100%')
            .height('100%')
            .padding({ left: 14, right: 14, top: 2 })
            .contentEndOffset(this.store.bottomPad() + 28)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .onDidScroll(() => {
              const offset = this.listScroller.currentOffset();
              const y = offset ? Math.max(0, offset.yOffset) : 0;
              this.currentScrollY = y;
              const nextShow = y > 260;
              if (nextShow !== this.showScrollTop) this.showScrollTop = nextShow;
              this.store.feed.setScrolledDown(y > 140);
            })
            .onReachEnd(() => {
              void this.store.feed.loadMore();
            })
          }
          .width('100%')
          .layoutWeight(1)
          .onRefreshing(() => {
            void this.store.feed.refresh(true);
          })
        }
      }
      .width('100%')
      .height('100%')

      if (this.store.isPaired) {
        this.floatingThumbOverlays()
      }
    }
    .id('feed-home-page')
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: 720 })
  }
}
