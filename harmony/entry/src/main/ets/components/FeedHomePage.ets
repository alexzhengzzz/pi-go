import { curves } from '@kit.ArkUI';
import { canvasFadeStops } from '../Appearance';
import { glassCardSurface } from '../Immersive';
import {
  AI_VIEW_TABS,
  FEED_CHANNEL_TABS,
  FEED_HOME_TABS,
  FEED_UNDO_WINDOW_MS,
  FEED_VIEW_TABS,
  FeedChannelTab,
  FeedHomeTab,
  FeedHomeTabId,
  FeedViewTab,
  FeedViewTabId
} from '../model/FeedController';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { ActiveLiveCard, FeedCard } from '../model/PiGoTypes';
import { ActionBoardView } from './ActionBoardView';
import { CardParticleDissolve } from './CardParticleDissolve';
import { FeedCardItem, FeedFocusCard, FeedSkeletonCard } from './FeedCardItem';
import {
  feedCardAccentHex,
  feedColors,
  feedDayGroupKey,
  feedDayGroupLabel,
  isFeedCardUnread
} from './FeedTokens';
import { headerSymbol } from './HeaderSymbol';

interface FeedStreamEntry {
  kind: 'header' | 'card';
  key: string;
  label: string;
  card?: FeedCard;
  groupFirst: boolean;
  groupLast: boolean;
}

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
    .shadow({ radius: 18, offsetY: 5, color: '#38000000' })
  }
}

@ComponentV2
struct FeedLiveFallbackBanner {
  @Param @Require live: ActiveLiveCard;
  @Param @Require darkMode: boolean;
  @Param motionEnabled: boolean = true;
  @Event onOpen: () => void = () => {};
  @Local private pulse: boolean = false;
  private timerId: number = -1;

  aboutToAppear(): void {
    if (!this.motionEnabled) return;
    this.timerId = setInterval(() => {
      this.pulse = !this.pulse;
    }, 1100);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Blank()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(feedColors(this.darkMode).up)
          .opacity(this.motionEnabled && this.pulse ? 0.35 : 1)
          .animation(this.motionEnabled ? { duration: 900, curve: Curve.EaseInOut } : { duration: 0 })
        Text('实况跟踪')
          .fontSize(11.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(feedColors(this.darkMode).up)
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([$r('app.color.pigo_muted')])
          .accessibilityLevel('no')
      }.width('100%')

      Text(this.live.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.pigo_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.live.summary && this.live.summary !== this.live.title) {
        Text(this.live.summary)
          .fontSize(12.5)
          .fontColor(feedColors(this.darkMode).unreadSummary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .id('feed-live-spotlight')
    .width('100%')
    .padding({ left: 15, right: 14, top: 11, bottom: 11 })
    .borderRadius(16)
    .backgroundColor(feedColors(this.darkMode).spotlightBg)
    .border({ width: 1, radius: 16, color: feedColors(this.darkMode).spotlightBorder })
    .shadow({ radius: 12, offsetY: 3, color: feedColors(this.darkMode).spotlightShadow })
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
    this.store.feed.saveScrollOffset(
      this.store.feed.state.activeChannel,
      this.currentScrollY,
      this.store.feed.state.activeViewTab
    );
  }

  private isCompactMode(): boolean {
    return this.store.feed.state.activeHomeTab === 'info' && this.store.feed.state.activeChannel === 'info';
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

  private primaryFocusColor(): string {
    return feedColors(this.store.darkMode).unreadPip;
  }

  private liveMatchesActiveChannel(live: ActiveLiveCard): boolean {
    if (this.store.feed.state.activeHomeTab === 'todo') return false;
    const ch = this.store.feed.state.activeChannel;
    if (ch === 'info') return live.channel === 'stock' || live.channel === 'daily';
    if (ch === 'ai') return live.channel === 'agent';
    return ch === live.channel;
  }

  private focusCard(): FeedCard | undefined {
    if (this.store.feed.state.activeHomeTab === 'todo') return undefined;
    if (this.store.feed.state.activeViewTab === 'starred') return undefined;
    const cards = this.displayedCards();
    if (cards.length === 0) return undefined;
    const live = this.store.feed.state.activeLiveCard;
    if (live && this.liveMatchesActiveChannel(live)) {
      const matched = cards.find((item: FeedCard): boolean => item.id === live.id && this.isUnread(item));
      if (matched) return matched;
    }
    if (this.store.feed.state.activeChannel === 'info') {
      return cards.find((item: FeedCard): boolean =>
        this.isUnread(item) && (item.priority === 'live_view' || item.priority === 'urgent'));
    }
    return undefined;
  }

  private shouldShowFallbackLive(): boolean {
    if (this.store.feed.state.activeHomeTab === 'todo') return false;
    if (this.store.feed.state.activeViewTab === 'starred') return false;
    const live = this.store.feed.state.activeLiveCard;
    if (!live || !this.liveMatchesActiveChannel(live)) return false;
    return this.focusCard() === undefined;
  }

  private streamEntries(): FeedStreamEntry[] {
    const allCards = this.displayedCards();
    const spotlight = this.focusCard();
    const filtered = spotlight
      ? allCards.filter((item: FeedCard): boolean => item.id !== spotlight.id)
      : allCards;
    const entries: FeedStreamEntry[] = [];
    for (let i = 0; i < filtered.length; i++) {
      const card = filtered[i];
      const dayKey = feedDayGroupKey(card.created_at);
      const prevKey = i > 0 ? feedDayGroupKey(filtered[i - 1].created_at) : '';
      const nextKey = i + 1 < filtered.length ? feedDayGroupKey(filtered[i + 1].created_at) : '';
      const isFirst = i === 0 || dayKey !== prevKey;
      const isLast = i + 1 === filtered.length || dayKey !== nextKey;
      if (isFirst) {
        entries.push({
          kind: 'header',
          key: `hdr:${dayKey}:${card.id}`,
          label: feedDayGroupLabel(dayKey),
          groupFirst: false,
          groupLast: false
        });
      }
      entries.push({
        kind: 'card',
        key: `${card.id}:${card.updated_at ?? card.created_at}:${card.read_at ? 1 : 0}:${card.starred ? 1 : 0}:${isFirst ? 1 : 0}:${isLast ? 1 : 0}:${this.isCompactMode() ? 'c' : 'r'}`,
        label: '',
        card: card,
        groupFirst: isFirst,
        groupLast: isLast
      });
    }
    return entries;
  }

  private restoreScrollOffset(targetOffset: number): void {
    this.currentScrollY = targetOffset;
    this.showScrollTop = targetOffset > 260;
    this.store.feed.setScrolledDown(targetOffset > 140);
    if (this.scrollRestoreTimer !== -1) clearTimeout(this.scrollRestoreTimer);
    this.scrollRestoreTimer = setTimeout(() => {
      this.scrollRestoreTimer = -1;
      try {
        if (targetOffset <= 0) {
          this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
        } else {
          this.listScroller.scrollTo({ xOffset: 0, yOffset: targetOffset, animation: false });
        }
      } catch {}
    }, 32);
  }

  private selectChannelWithScroll(tabId: string): void {
    const prevChannel = this.store.feed.state.activeChannel;
    const viewTab = this.store.feed.state.activeViewTab;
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
    this.store.feed.saveScrollOffset(prevChannel, this.currentScrollY, viewTab);
    this.store.feed.selectChannel(tabId);
    this.restoreScrollOffset(this.store.feed.scrollOffsetFor(tabId, viewTab));
  }

  private selectViewTabWithScroll(tabId: FeedViewTabId): void {
    const channel = this.store.feed.state.activeChannel;
    const prevViewTab = this.store.feed.state.activeViewTab;
    if (prevViewTab === tabId) {
      if (this.currentScrollY > 40) {
        this.scrollToTop();
      } else {
        this.store.feed.selectViewTab(tabId);
      }
      return;
    }
    try {
      this.listScroller.closeAllSwipeActions();
    } catch {}
    this.store.feed.saveScrollOffset(channel, this.currentScrollY, prevViewTab);
    this.store.feed.selectViewTab(tabId);
    this.restoreScrollOffset(this.store.feed.scrollOffsetFor(channel, tabId));
  }

  private selectHomeTabWithScroll(tabId: FeedHomeTabId): void {
    const prevTab = this.store.feed.state.activeHomeTab;
    const prevChannel = this.store.feed.state.activeChannel;
    const viewTab = this.store.feed.state.activeViewTab;
    if (prevTab === tabId) {
      if (tabId === 'todo') {
        void this.store.actionTasks.syncAll();
      } else if (this.currentScrollY > 40) {
        this.scrollToTop();
      } else {
        this.store.feed.selectHomeTab(tabId);
      }
      return;
    }
    if (prevTab !== 'todo') {
      try {
        this.listScroller.closeAllSwipeActions();
      } catch {}
      this.store.feed.saveScrollOffset(prevChannel, this.currentScrollY, viewTab);
    }
    this.store.feed.selectHomeTab(tabId);
    if (tabId === 'todo') {
      this.showScrollTop = false;
      this.currentScrollY = 0;
      this.store.feed.setScrolledDown(false);
      void this.store.actionTasks.syncAll();
    } else {
      const nextChannel = this.store.feed.state.activeChannel;
      this.restoreScrollOffset(this.store.feed.scrollOffsetFor(nextChannel, viewTab));
    }
  }

  private homeTabSymbol(tabId: FeedHomeTabId, active: boolean): Resource {
    if (tabId === 'info') {
      return active ? $r('sys.symbol.bell_fill') : $r('sys.symbol.bell');
    }
    if (tabId === 'ai') {
      return $r('sys.symbol.wand_and_stars');
    }
    return active ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle');
  }

  private homeTabBadge(tabId: FeedHomeTabId): number {
    if (tabId === 'todo') return this.store.actionTasks.openTaskCount();
    return this.store.feed.homeTabBadgeCount(tabId);
  }

  private homeTabIconColor(tabId: FeedHomeTabId, active: boolean): ResourceColor {
    const colors = feedColors(this.store.darkMode);
    if (!active) return colors.tabInactiveText;
    if (tabId === 'info') return colors.unreadPip;
    if (tabId === 'todo') return this.store.accent();
    return colors.tabActiveText;
  }

  private viewTabLabel(tabId: FeedViewTabId): string {
    if (tabId === 'unread') return '未读';
    if (tabId === 'starred') return '收藏';
    if (tabId === 'running') return '运行中';
    if (tabId === 'done') return '已完成';
    return '全部';
  }

  private viewFilterMenu(): MenuElement[] {
    return FEED_VIEW_TABS.map((tab: FeedViewTab): MenuElement => ({
      value: this.store.feed.state.activeViewTab === tab.id ? `✓ ${tab.label}` : tab.label,
      action: (): void => {
        this.selectViewTabWithScroll(tab.id);
      }
    }));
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

  private headerTitle(): string {
    if (!this.store.isPaired) return 'Pi Go';
    const tab = this.store.feed.state.activeHomeTab;
    if (tab === 'ai') return 'AI';
    if (tab === 'todo') return '待办';
    return '资讯';
  }

  private headerSubtitle(): string {
    if (!this.store.isPaired) return '安静、专注的个人推送流';
    const base = this.store.computerTitle();
    const tab = this.store.feed.state.activeHomeTab;
    if (tab === 'todo') {
      const openCount = this.store.actionTasks.openTaskCount();
      return openCount > 0 ? `${openCount} 项待跟进` : '全部已闭环';
    }
    const unread = this.store.feed.homeTabBadgeCount(tab);
    if (unread > 0) return `${base} · ${unread} 条待阅`;
    return `${base} · 全部已阅`;
  }

  @Builder
  cardSwipeStart(card: FeedCard) {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Normal }) {
        Column({ space: 2 }) {
          SymbolGlyph(this.isUnread(card) ? $r('sys.symbol.checkmark_circle') : $r('sys.symbol.circle'))
            .fontSize(16)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text(this.isUnread(card) ? '已读' : '未读')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-read-${card.id}`)
      .width(60)
      .height('92%')
      .padding(0)
      .borderRadius(12)
      .backgroundColor(feedColors(this.store.darkMode).swipeReadBg)
      .accessibilityText(this.isUnread(card) ? `标为已读 ${card.title}` : `标为未读 ${card.title}`)
      .onClick(() => {
        try {
          this.listScroller.closeAllSwipeActions();
        } catch {}
        void this.store.feed.markRead(card.id, this.isUnread(card), true);
      })

      Button({ type: ButtonType.Normal }) {
        Column({ space: 2 }) {
          SymbolGlyph(card.starred ? $r('sys.symbol.star') : $r('sys.symbol.star_fill'))
            .fontSize(16)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text(card.starred ? '取消' : '收藏')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-swipe-star-${card.id}`)
      .width(60)
      .height('92%')
      .padding(0)
      .borderRadius(12)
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
    .alignItems(VerticalAlign.Center)
    .padding({ right: 8 })
  }

  @Builder
  cardSwipeDelete(card: FeedCard) {
    Row() {
      Button({ type: ButtonType.Normal }) {
        Column({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(16)
            .fontColor([Color.White])
            .accessibilityLevel('no')
          Text('删除')
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
        }.justifyContent(FlexAlign.Center)
      }
      .id(`feed-delete-${card.id}`)
      .width(64)
      .height('92%')
      .padding(0)
      .borderRadius(12)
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
    .alignItems(VerticalAlign.Center)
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
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Column({ space: 2 }) {
          Text(this.headerTitle())
            .fontSize(23)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.pigo_text'))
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

        if (this.store.isPaired && this.store.feed.state.activeHomeTab === 'todo') {
          Button({ type: ButtonType.Normal }) {
            headerSymbol(
              this.store.actionTasks.state.showCompleted ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle'),
              this.store.actionTasks.state.showCompleted ? this.store.accent() : $r('app.color.pigo_muted'),
              19
            )
          }
          .id('feed-todo-toggle-done')
          .width(40).height(40).padding(0).borderRadius(12)
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
          .accessibilityText(this.store.actionTasks.state.showCompleted ? '隐藏已闭环' : '显示已闭环')
          .onClick(() => {
            const nextShow = !this.store.actionTasks.state.showCompleted;
            this.store.actionTasks.state.showCompleted = nextShow;
            if (!nextShow) {
              this.store.actionTasks.clearRecentlyDone();
            }
          })

          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.plus'), this.store.accent(), 20)
          }
          .id('feed-todo-new')
          .width(40).height(40).padding(0).borderRadius(12)
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
          .accessibilityText('新建待办')
          .onClick(() => {
            this.store.actionTasks.openManualDraft(this.store.session.workspaceCwd);
          })
        } else if (this.store.isPaired && this.store.feed.currentChannelUnreadCount() > 0) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.checkmark_circle'), $r('app.color.pigo_muted'), 19)
          }
          .id('feed-mark-all-read')
          .width(40).height(40).padding(0).borderRadius(12)
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
          .accessibilityText('全部标为已读')
          .onClick(() => { void this.store.feed.markAllRead(); })
        }

        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.gearshape'), $r('app.color.pigo_muted'), 19)
        }
        .id('feed-open-settings')
        .width(40).height(40).padding(0).borderRadius(12)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
        .accessibilityText('设置')
        .onClick(() => { this.store.openMine(); })
      }.width('100%')

      if (this.store.isPaired && this.store.feed.state.activeHomeTab === 'info') {
        this.channelStrip()
      } else if (this.store.isPaired && this.store.feed.state.activeHomeTab === 'ai') {
        this.aiFilterStrip()
      }
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: this.store.statusBarHeight + 8,
      bottom: 6
    })
    .linearGradient({
      direction: GradientDirection.Bottom,
      colors: canvasFadeStops(this.store.themeCanvas())
    })
  }

  @Builder
  channelStrip() {
    Row({ space: 8 }) {
      Scroll() {
        Row({ space: 4 }) {
          ForEach(FEED_CHANNEL_TABS, (tab: FeedChannelTab) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 4 }) {
                Text(tab.label)
                  .fontSize(13)
                  .fontWeight(this.store.feed.state.activeChannel === tab.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.store.feed.state.activeChannel === tab.id
                    ? feedColors(this.store.darkMode).tabActiveText
                    : feedColors(this.store.darkMode).tabInactiveText)
                if (this.store.feed.channelBadgeCount(tab.id) > 0) {
                  Text(this.store.feed.channelBadgeCount(tab.id) > 99 ? '99+' : `${this.store.feed.channelBadgeCount(tab.id)}`)
                    .fontSize(11)
                    .fontWeight(this.store.feed.state.activeChannel === tab.id ? FontWeight.Bold : FontWeight.Normal)
                    .fontFeature('"tnum" 1')
                    .fontColor(this.store.feed.state.activeChannel === tab.id
                      ? feedColors(this.store.darkMode).tabActiveText
                      : feedColors(this.store.darkMode).tabCountText)
                }
              }.padding({ left: 10, right: 10 })
            }
            .id(`feed-channel-${tab.id}`)
            .height(30)
            .padding(0)
            .borderRadius(9)
            .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
            .backgroundColor(this.store.feed.state.activeChannel === tab.id
              ? feedColors(this.store.darkMode).tabActiveBg
              : Color.Transparent)
            .accessibilitySelected(this.store.feed.state.activeChannel === tab.id)
            .animation(this.store.themeMotionEnabled ? { duration: 150, curve: Curve.EaseOut } : { duration: 0 })
            .onClick(() => { this.selectChannelWithScroll(tab.id); })
          }, (tab: FeedChannelTab): string => `${tab.id}:${this.store.feed.state.activeChannel === tab.id ? 1 : 0}:${this.store.feed.channelBadgeCount(tab.id)}`)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .align(Alignment.Start)
      .layoutWeight(1)

      Button({ type: ButtonType.Normal }) {
        Row({ space: 4 }) {
          Text(this.viewTabLabel(this.store.feed.state.activeViewTab))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.store.feed.state.activeViewTab === 'starred'
              ? feedColors(this.store.darkMode).star
              : this.store.feed.state.activeViewTab === 'unread'
                ? feedColors(this.store.darkMode).unreadPip
                : feedColors(this.store.darkMode).tabInactiveText)
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(10.5)
            .fontColor([feedColors(this.store.darkMode).tabInactiveText])
            .accessibilityLevel('no')
        }.padding({ left: 9, right: 8 })
      }
      .id('feed-view-filter')
      .height(28)
      .padding(0)
      .borderRadius(9)
      .responseRegion({ x: -4, y: -8, width: '100%', height: 44 })
      .backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
      .accessibilityText(`筛选：${this.viewTabLabel(this.store.feed.state.activeViewTab)}`)
      .bindMenu(this.viewFilterMenu())
    }
    .width('100%')
    .padding({ bottom: 7 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.5 }, color: feedColors(this.store.darkMode).hairline })
  }

  @Builder
  aiFilterStrip() {
    Row({ space: 4 }) {
      ForEach(AI_VIEW_TABS, (tab: FeedViewTab) => {
        Button({ type: ButtonType.Normal }) {
          Text(tab.label)
            .fontSize(13)
            .fontWeight(this.store.feed.state.activeViewTab === tab.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.store.feed.state.activeViewTab === tab.id
              ? feedColors(this.store.darkMode).tabActiveText
              : feedColors(this.store.darkMode).tabInactiveText)
            .padding({ left: 10, right: 10 })
        }
        .id(`feed-view-tab-${tab.id}`)
        .height(30)
        .padding(0)
        .borderRadius(9)
        .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
        .backgroundColor(this.store.feed.state.activeViewTab === tab.id
          ? feedColors(this.store.darkMode).tabActiveBg
          : Color.Transparent)
        .accessibilitySelected(this.store.feed.state.activeViewTab === tab.id)
        .animation(this.store.themeMotionEnabled ? { duration: 150, curve: Curve.EaseOut } : { duration: 0 })
        .onClick(() => { this.selectViewTabWithScroll(tab.id); })
      }, (tab: FeedViewTab): string => `${tab.id}:${this.store.feed.state.activeViewTab === tab.id ? 1 : 0}`)
    }
    .width('100%')
    .padding({ bottom: 7 })
    .border({ width: { bottom: 0.5 }, color: feedColors(this.store.darkMode).hairline })
  }

  @Builder
  sectionKicker(label: string, trailing: string = '') {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_muted'))
      Blank().layoutWeight(1)
      if (trailing) {
        Text(trailing)
          .fontSize(11)
          .fontColor(feedColors(this.store.darkMode).readMeta)
      }
    }
    .width('100%')
    .padding({ left: 3, right: 3, top: 8, bottom: 6 })
  }

  @Builder
  unpairedWelcome() {
    Column({ space: 14 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.bell_fill')).fontSize(28).fontColor([$r('app.color.pigo_text')]).accessibilityLevel('no')
      }.width(60).height(60).borderRadius(18).backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
      Text('欢迎使用 Pi Go').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_text'))
      Text('连接你的电脑后，重要异动信号、每日精读日报与后台任务动态会安静汇聚于此。')
        .fontSize(13.5).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(21)
        .constraintSize({ maxWidth: 300 })
      Row({ space: 12 }) {
        Button('连接电脑', { type: ButtonType.Normal })
          .id('feed-connect-computer')
          .height(42).padding({ left: 22, right: 22 }).borderRadius(12)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.pigo_text')).fontColor(this.store.themeCanvas())
          .onClick(() => { this.store.openComputers(); })
        Button('设置', { type: ButtonType.Normal })
          .height(42).padding({ left: 18, right: 18 }).borderRadius(12)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .onClick(() => { this.store.openMine(); })
      }
    }
    .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(24)
  }

  private emptyStateTitle(): string {
    if (this.store.feed.state.error) return this.store.feed.state.error;
    const viewTab = this.store.feed.state.activeViewTab;
    const ch = this.store.feed.state.activeChannel;
    if (ch === 'ai' && viewTab === 'running') return '当前没有正在运行的 AI 任务';
    if (ch === 'ai' && viewTab === 'done') return '还没有已完成的 AI 任务';
    if (viewTab === 'unread') {
      if (ch === 'ai') return 'AI 任务均已阅毕';
      return ch === 'info' ? '所有资讯均已阅毕' : '当前频道均已阅毕';
    }
    if (viewTab === 'starred') {
      if (ch === 'ai') return '还没有收藏的 AI 任务';
      return ch === 'info' ? '还没有收藏的资讯' : '当前频道暂无收藏';
    }
    if (ch === 'stock') return '暂无盯盘异动推送';
    if (ch === 'daily') return '暂无日报推送';
    if (ch === 'ai') return '暂无 AI 任务动态';
    return '暂无资讯推送';
  }

  private emptyStateBody(): string {
    if (this.store.feed.state.activeChannel === 'ai' && this.store.feed.state.activeViewTab === 'running') {
      return '在电脑上或从手机发起 AI 任务后，运行中的任务会实时出现在这里。';
    }
    if (this.store.feed.state.activeChannel === 'ai' && this.store.feed.state.activeViewTab === 'done') {
      return '已完成的 AI 任务运行结果会出现在这里。';
    }
    if (this.store.feed.state.activeViewTab === 'unread') return '此刻没有需要分心的未读消息，点击下方可查看全部历史记录。';
    if (this.store.feed.state.activeViewTab === 'starred') return '在列表右滑卡片或进入详情页点亮星标，即可沉淀到这里。';
    return '通过电脑端脚本或 pi-go push 推送的内容会实时出现在这里。';
  }

  private emptyStateSymbol(): Resource {
    if (this.store.feed.state.activeChannel === 'ai' && this.store.feed.state.activeViewTab === 'running') {
      return $r('sys.symbol.timer');
    }
    if (this.store.feed.state.activeChannel === 'ai' && this.store.feed.state.activeViewTab === 'done') {
      return $r('sys.symbol.checkmark_circle');
    }
    if (this.store.feed.state.activeViewTab === 'unread') return $r('sys.symbol.checkmark_circle');
    if (this.store.feed.state.activeViewTab === 'starred') return $r('sys.symbol.star');
    if (this.store.feed.state.activeChannel === 'daily') return $r('sys.symbol.doc');
    if (this.store.feed.state.activeChannel === 'ai') return $r('sys.symbol.wand_and_stars');
    return $r('sys.symbol.bell');
  }

  @Builder
  emptyFeedState() {
    Column({ space: 12 }) {
      Stack() {
        SymbolGlyph(this.emptyStateSymbol())
          .fontSize(24)
          .fontColor([$r('app.color.pigo_muted')])
          .accessibilityLevel('no')
      }.width(52).height(52).borderRadius(16).backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
      Text(this.emptyStateTitle())
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).textAlign(TextAlign.Center)
      Text(this.emptyStateBody())
        .fontSize(13).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(20)
        .constraintSize({ maxWidth: 270 })
      Row({ space: 10 }) {
        if (this.store.feed.state.activeHomeTab === 'ai') {
          if (this.store.feed.state.activeViewTab === 'running') {
            Button('查看已完成', { type: ButtonType.Normal })
              .height(38).padding({ left: 16, right: 16 }).borderRadius(10)
              .fontSize(13).fontWeight(FontWeight.Medium)
              .backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
              .fontColor($r('app.color.pigo_text'))
              .onClick(() => { this.selectViewTabWithScroll('done'); })
          }
        } else if (this.store.feed.state.activeViewTab !== 'all') {
          Button('查看全部', { type: ButtonType.Normal })
            .height(38).padding({ left: 16, right: 16 }).borderRadius(10)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
            .fontColor($r('app.color.pigo_text'))
            .onClick(() => { this.selectViewTabWithScroll('all'); })
        } else if (this.store.feed.state.activeHomeTab === 'info' && this.store.feed.state.activeChannel !== 'info') {
          Button('切换到全部', { type: ButtonType.Normal })
            .height(38).padding({ left: 16, right: 16 }).borderRadius(10)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(feedColors(this.store.darkMode).tabActiveBg)
            .fontColor($r('app.color.pigo_text'))
            .onClick(() => { this.selectChannelWithScroll('info'); })
        }
        Button('刷新', { type: ButtonType.Normal })
          .height(38).padding({ left: 16, right: 16 }).borderRadius(10)
          .fontSize(13).fontWeight(FontWeight.Medium)
          .backgroundColor(Color.Transparent)
          .border({ width: 0.5, radius: 10, color: feedColors(this.store.darkMode).hairline })
          .fontColor($r('app.color.pigo_muted'))
          .onClick(() => { void this.store.feed.refresh(false); })
      }
    }.width('100%').padding({ top: 72, left: 24, right: 24, bottom: 100 }).alignItems(HorizontalAlign.Center)
  }

  @Builder
  floatingHomeTabs() {
    Row({ space: 4 }) {
      ForEach(FEED_HOME_TABS, (tab: FeedHomeTab) => {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph(this.homeTabSymbol(tab.id, this.store.feed.state.activeHomeTab === tab.id))
              .fontSize(14)
              .fontColor([this.homeTabIconColor(tab.id, this.store.feed.state.activeHomeTab === tab.id)])
              .accessibilityLevel('no')
            Text(tab.label)
              .fontSize(13)
              .fontWeight(this.store.feed.state.activeHomeTab === tab.id ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.store.feed.state.activeHomeTab === tab.id
                ? feedColors(this.store.darkMode).tabActiveText
                : feedColors(this.store.darkMode).tabInactiveText)
            if (this.homeTabBadge(tab.id) > 0) {
              Text(this.homeTabBadge(tab.id) > 99 ? '99+' : `${this.homeTabBadge(tab.id)}`)
                .fontSize(10.5)
                .fontWeight(FontWeight.Bold)
                .fontFeature('"tnum" 1')
                .fontColor(this.store.feed.state.activeHomeTab === tab.id
                  ? feedColors(this.store.darkMode).tabActiveText
                  : feedColors(this.store.darkMode).tabCountText)
            }
          }
          .padding({ left: 15, right: 15 })
          .justifyContent(FlexAlign.Center)
        }
        .id(`feed-home-tab-${tab.id}`)
        .height(38)
        .padding(0)
        .borderRadius(19)
        .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
        .backgroundColor(this.store.feed.state.activeHomeTab === tab.id
          ? feedColors(this.store.darkMode).tabActiveBg
          : Color.Transparent)
        .accessibilitySelected(this.store.feed.state.activeHomeTab === tab.id)
        .accessibilityText(tab.label)
        .animation(this.store.themeMotionEnabled ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
        .onClick(() => { this.selectHomeTabWithScroll(tab.id); })
      }, (tab: FeedHomeTab): string => `${tab.id}:${this.store.feed.state.activeHomeTab === tab.id ? 1 : 0}:${this.homeTabBadge(tab.id)}:${this.store.darkMode ? 1 : 0}`)
    }
    .id('feed-floating-tabs')
    .padding({ left: 5, right: 5, top: 4, bottom: 4 })
    .borderRadius(24)
    .backgroundColor(feedColors(this.store.darkMode).capsuleBg)
    .backdropBlur(32)
    .border({ width: 1, radius: 24, color: feedColors(this.store.darkMode).capsuleBorder })
    .shadow({ radius: 20, offsetY: 6, color: feedColors(this.store.darkMode).capsuleShadow })
  }

  @Builder
  floatingThumbOverlays() {
    Column({ space: 10 }) {
      if (this.store.feed.state.activeHomeTab !== 'todo' && (this.showScrollTop || this.store.feed.state.newArrivalCount > 0)) {
        Row() {
          Blank().layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              if (this.store.feed.state.newArrivalCount > 0) {
                Blank()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(this.primaryFocusColor())
              }
              SymbolGlyph($r('sys.symbol.arrow_up'))
                .fontSize(13.5)
                .fontColor([$r('app.color.pigo_text')])
                .accessibilityLevel('no')
              if (this.store.feed.state.newArrivalCount > 0) {
                Text(`${this.store.feed.state.newArrivalCount} 条新推送`)
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature('"tnum" 1')
                  .fontColor($r('app.color.pigo_text'))
              }
            }
            .padding({ left: this.store.feed.state.newArrivalCount > 0 ? 12 : 0, right: this.store.feed.state.newArrivalCount > 0 ? 12 : 0 })
            .justifyContent(FlexAlign.Center)
          }
          .id('feed-scroll-top')
          .height(40)
          .constraintSize({ minWidth: 40 })
          .padding(0)
          .borderRadius(20)
          .backgroundColor(Color.Transparent)
          .attributeModifier(glassCardSurface(this.store.darkMode, 20, true))
          .accessibilityText(this.store.feed.state.newArrivalCount > 0 ? `回到顶部查看 ${this.store.feed.state.newArrivalCount} 条新推送` : '回到顶部')
          .onClick(() => { this.scrollToTop(); })
        }
        .width('100%')
        .transition(
          TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }))
            .animation(this.store.themeMotionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.85) } : { duration: 100 })
        )
      }

      if (this.store.feed.state.activeHomeTab !== 'todo' && this.store.feed.state.undoCard) {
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

      if (!this.store.loading) {
        this.floatingHomeTabs()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 16, right: 16, bottom: this.store.bottomPad() + 14 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        this.topHeader()
        if (this.store.loading) {
          Column({ space: 10 }) {
            LoadingProgress().width(28).height(28).color($r('app.color.pigo_muted'))
            Text('正在读取配置…').fontSize(13).fontColor($r('app.color.pigo_muted'))
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        } else if (!this.store.isPaired) {
          this.unpairedWelcome()
        } else if (this.store.feed.state.activeHomeTab === 'todo') {
          Column() {
            ActionBoardView({ store: this.store, embedded: true })
          }
          .width('100%')
          .layoutWeight(1)
        } else {
          Refresh({ refreshing: this.store.feed.state.refreshing }) {
            List({ space: this.isCompactMode() ? 0 : 9, scroller: this.listScroller }) {
              if (this.focusCard()) {
                ListItem() {
                  this.sectionKicker('此刻焦点', this.focusCard()!.priority === 'live_view' ? '实时更新' : '')
                }
                ListItem() {
                  Column() {
                    Column() {
                      FeedFocusCard({
                        card: this.focusCard()!,
                        darkMode: this.store.darkMode,
                        themeId: this.store.themeId,
                        motionEnabled: this.store.themeMotionEnabled,
                        onOpen: (): void => { void this.store.feed.openCard(this.focusCard()!); },
                        onToggleStar: (): void => { void this.store.feed.toggleStar(this.focusCard()!); }
                      })
                    }
                    .width('100%')
                    .opacity(this.store.feed.isDeleting(this.focusCard()!.id) ? 0 : 1)
                    .scale(this.store.feed.isDeleting(this.focusCard()!.id)
                      ? (this.store.themeMotionEnabled ? { x: 0.96, y: 0.96 } : { x: 1, y: 1 })
                      : { x: 1, y: 1 })
                    .animation({ duration: this.store.themeMotionEnabled ? 220 : 120, curve: Curve.EaseIn })
                    .hitTestBehavior(this.store.feed.isDeleting(this.focusCard()!.id) ? HitTestMode.None : HitTestMode.Default)
                  }
                  .width('100%')
                  .margin({ bottom: 6 })
                  .overlay(this.cardParticleOverlay(this.focusCard()!))
                }
                .swipeAction({
                  start: this.store.feed.isDeleting(this.focusCard()!.id) ? undefined : () => { this.cardSwipeStart(this.focusCard()!); },
                  end: this.store.feed.isDeleting(this.focusCard()!.id) ? undefined : () => { this.cardSwipeDelete(this.focusCard()!); },
                  edgeEffect: SwipeEdgeEffect.None
                })
              } else if (this.shouldShowFallbackLive()) {
                ListItem() {
                  Column() {
                    this.sectionKicker('此刻焦点', '实时更新')
                    FeedLiveFallbackBanner({
                      live: this.store.feed.state.activeLiveCard!,
                      darkMode: this.store.darkMode,
                      motionEnabled: this.store.themeMotionEnabled,
                      onOpen: (): void => {
                        if (this.store.feed.state.activeLiveCard) {
                          void this.store.feed.openCardById(this.store.feed.state.activeLiveCard.id);
                        }
                      }
                    })
                  }.width('100%').margin({ bottom: 6 })
                }
              }

              if (this.store.feed.state.showSkeleton && this.displayedCards().length === 0) {
                ListItem() {
                  Column({ space: 9 }) {
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                    FeedSkeletonCard({ darkMode: this.store.darkMode, themeId: this.store.themeId, motionEnabled: this.store.themeMotionEnabled, compact: this.isCompactMode() })
                  }.width('100%').padding({ top: 6 })
                }
              } else if (!this.store.feed.state.loading && this.displayedCards().length === 0) {
                ListItem() {
                  this.emptyFeedState()
                }
              } else {
                ForEach(this.streamEntries(), (entry: FeedStreamEntry) => {
                  if (entry.kind === 'header') {
                    ListItem() {
                      this.sectionKicker(entry.label)
                    }
                  } else if (entry.card) {
                    ListItem() {
                      Column() {
                        Column() {
                          FeedCardItem({
                            card: entry.card!,
                            darkMode: this.store.darkMode,
                            themeId: this.store.themeId,
                            compact: this.isCompactMode(),
                            groupFirst: entry.groupFirst,
                            groupLast: entry.groupLast,
                            motionEnabled: this.store.themeMotionEnabled,
                            onOpen: (): void => { void this.store.feed.openCard(entry.card!); },
                            onToggleStar: (): void => { void this.store.feed.toggleStar(entry.card!); },
                            onLoadImage: (imgIndex: number, url: string): Promise<string> =>
                              this.store.feed.loadCardImage(entry.card!.id, imgIndex, url),
                            onOpenImage: (source: string, label: string): void => {
                              this.store.fileController.showChatImage(source, label);
                            }
                          })
                        }
                        .width('100%')
                        .opacity(this.store.feed.isDeleting(entry.card!.id) ? 0 : 1)
                        .scale(this.store.feed.isDeleting(entry.card!.id)
                          ? (this.store.themeMotionEnabled ? { x: 0.96, y: 0.96 } : { x: 1, y: 1 })
                          : { x: 1, y: 1 })
                        .translate({ x: this.store.feed.isDeleting(entry.card!.id) && this.store.themeMotionEnabled ? -12 : 0 })
                        .animation({ duration: this.store.themeMotionEnabled ? 220 : 120, curve: Curve.EaseIn })
                        .hitTestBehavior(this.store.feed.isDeleting(entry.card!.id) ? HitTestMode.None : HitTestMode.Default)
                      }
                      .width('100%')
                      .margin({ bottom: (this.isCompactMode() && entry.groupLast) ? 6 : 0 })
                      .overlay(this.cardParticleOverlay(entry.card!))
                    }
                    .swipeAction({
                      start: this.store.feed.isDeleting(entry.card!.id) ? undefined : () => { this.cardSwipeStart(entry.card!); },
                      end: this.store.feed.isDeleting(entry.card!.id) ? undefined : () => { this.cardSwipeDelete(entry.card!); },
                      edgeEffect: SwipeEdgeEffect.None
                    })
                  }
                }, (entry: FeedStreamEntry): string => entry.key)

                if (this.store.feed.state.loadingMore) {
                  ListItem() {
                    Row({ space: 8 }) {
                      LoadingProgress().width(16).height(16).color($r('app.color.pigo_muted'))
                      Text('加载更多…').fontSize(12).fontColor($r('app.color.pigo_muted'))
                    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 12, bottom: 16 })
                  }
                } else if (!this.store.feed.state.nextCursor && this.displayedCards().length > 4) {
                  ListItem() {
                    Row({ space: 8 }) {
                      Blank().width(20).height(0.5).backgroundColor(feedColors(this.store.darkMode).hairline)
                      Text('已无更多').fontSize(11).fontColor(feedColors(this.store.darkMode).readMeta)
                      Blank().width(20).height(0.5).backgroundColor(feedColors(this.store.darkMode).hairline)
                    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 14, bottom: 18 })
                  }
                }
              }
            }
            .width('100%')
            .height('100%')
            .padding({ left: 16, right: 16, top: 2 })
            .contentEndOffset(this.store.bottomPad() + 88)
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
