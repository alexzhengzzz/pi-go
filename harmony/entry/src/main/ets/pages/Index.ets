import { registerReadingFont } from '../components/ReadingFont';
import { UIContext } from '@kit.ArkUI';
import { windowAppUiState } from '../AppUiState';
import { canvasFadeStops, themeStyle } from '../Appearance';
import { ChatContent } from '../ChatContent';
import { markdownWorkspacePath } from '../ChatPaths';
import { ActionDraftOverlay } from '../components/ActionDraftOverlay';
import { FeedDetailPage } from '../components/FeedDetailPage';
import { FeedHomePage } from '../components/FeedHomePage';
import { feedReaderCanvas } from '../components/FeedTokens';
import { MarkdownTableReaderPage, TextFilePreviewPage } from '../components/FilePreviewPages';
import { headerSymbol } from '../components/HeaderSymbol';
import { pageEdgeShadow, pageParallaxAnimation, pagePushTransition, sheetSlideTransition, sheetTopShadow } from '../components/PageTransitions';
import { SettingsView } from '../components/SettingsView';
import { TakeoverConsolePage } from '../components/TakeoverConsolePage';
import { ThemeBackdrop } from '../components/ThemeBackdrop';
import type { PageId } from '../model/UsageStats';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { ReceivedFilePreview } from '../model/PiGoTypes';

@Entry
@ComponentV2
struct Index {
  @Local private store: PiGoPageStore = new PiGoPageStore(windowAppUiState());

  onBackPress(): boolean { return this.store.onBackPress(); }

  aboutToAppear(): void {
    registerReadingFont(this.getUIContext());
    this.store.attachUIContext((): UIContext => this.getUIContext());
    this.store.aboutToAppear();
  }

  onPageShow(): void { this.store.onPageShow(); }
  onPageHide(): void { this.store.onPageHide(); }
  aboutToDisappear(): void { this.store.aboutToDisappear(); }

  // Only count settled foreground pages. Refreshes, filters within a page
  // and dismissing settings or a detail overlay are not new visits.
  @Monitor('usagePage')
  private onUsagePageChange(): void {
    if (!this.usagePage || this.store.showMine || this.store.actionTasks.state.draftVisible) return;
    if (!this.store.takeoverConsoleOpen && this.hasFeedPushedPage()) return;
    this.store.usage.record(this.usagePage);
  }

  @Computed
  get usagePage(): PageId | '' {
    if (!this.store.visible || this.store.loading) return '';
    if (this.store.takeoverConsoleOpen) return 'console';
    const feed = this.store.feed.state;
    if (feed.activeHomeTab === 'todo' || feed.activeHomeTab === 'meditation') return feed.activeHomeTab;
    if (!this.store.isPaired) return this.store.stockWatch.standalone ? 'stock' : '';
    if (feed.activeHomeTab === 'ai') return 'ai';
    if (feed.activeViewTab === 'starred') return 'starred';
    if (feed.activeChannel === 'stock' || feed.activeChannel === 'daily') return feed.activeChannel;
    return 'info';
  }

  @SyncMonitor('store.appState.meetingAction')
  private onMeetingAction(): void { this.store.onMeetingAction(); }

  @SyncMonitor('store.screenShare.state', 'store.screenShare.connected', 'store.screenVoice.state')
  private onMeetingState(): void { this.store.syncMeetingView(); }

  @SyncMonitor('store.appState.launchTicket')
  private onLaunchTicket(): void { this.store.onLaunchTicket(); }

  @SyncMonitor('store.appState.liveLaunchSession')
  private onLiveActivityLaunch(): void { this.store.onLiveActivityLaunch(); }

  @SyncMonitor('store.appState.liveLaunchCard')
  private onLiveCardLaunch(): void { this.store.onLiveCardLaunch(); }

  @SyncMonitor('store.session.currentId')
  private onRunSessionChanged(): void { this.store.onRunSessionChanged(); }

  @SyncMonitor('store.appState.pushLaunchEvent')
  private onPushLaunch(): void { this.store.onPushLaunch(); }

  @SyncMonitor('store.appState.pushLaunchCard')
  private onPushCardLaunch(): void { this.store.onPushCardLaunch(); }

  @SyncMonitor('store.appState.inboxFormLaunch')
  private onInboxFormLaunch(): void { this.store.onInboxFormLaunch(); }

  @SyncMonitor('store.appState.incomingShare')
  private onIncomingShare(): void { this.store.onIncomingShare(); }

  @SyncMonitor('store.appState.keyboardHeight')
  private onKeyboardChange(): void { this.store.onKeyboardChange(); }

  @SyncMonitor('store.appState.windowWidth')
  private onWindowWidthChange(): void { this.store.onWindowWidthChange(); }

  @SyncMonitor('store.appState.keyboardHeight', 'store.appState.windowWidth', 'store.appState.windowHeight')
  private onSplitViewportChange(): void { this.store.onSplitViewportChange(); }

  @SyncMonitor('store.session.currentId')
  private onFocusedSessionChange(): void {
    this.store.onFocusedSessionChange();
    this.store.quickActions.setWorkspace(this.store.session.workspaceCwd);
    if (this.store.takeoverConsoleOpen && this.store.session.workspaceCwd) {
      void this.store.loadWorkspaceActions(this.store.session.workspaceCwd, true);
    }
  }

  @SyncMonitor('store.session.workspaceCwd', 'store.session.reachable')
  private onWorkspaceActionsScopeChange(): void {
    this.store.quickActions.setWorkspace(this.store.session.workspaceCwd);
    if (this.store.takeoverConsoleOpen) {
      void this.store.loadWorkspaceActions(this.store.session.workspaceCwd);
    }
  }

  @SyncMonitor('store.sessions', 'store.expandedSpaces', 'store.sessionView', 'store.loadedView', 'store.projects', 'store.workspaces', 'store.workspacePages', 'store.sessionNextCursor')
  private updateSidebarRows(): void { this.store.updateSidebarRows(); }

  @Builder
  richPreviewMarkdown(text: string, cwd: string, documentPath: string = '', allowLandscape: boolean = true) {
    ChatContent({
      text: text,
      accent: this.store.accent(),
      accentForeground: this.store.accentForeground(),
      darkMode: this.store.darkMode,
      codeBg: this.store.palette().codeBg,
      codeBorder: this.store.palette().codeBorder,
      codeHeaderBg: this.store.palette().codeHeaderBg,
      codeRadius: themeStyle(this.store.themeId).codeRadius,
      allowLandscape: allowLandscape,
      loadImage: (target: string): Promise<string> => this.store.fileController.loadMarkdownImage(target, cwd, documentPath),
      openImage: (source: string, label: string): void => { this.store.fileController.showChatImage(source, label); },
      openLink: (target: string): void => {
        if (!allowLandscape && markdownWorkspacePath(target, cwd, documentPath)) this.store.fileController.closeMarkdownTableReader();
        void this.store.fileController.openMarkdownLink(target, cwd, documentPath);
      },
      openLandscape: (source: string): void => { this.store.fileController.openMarkdownTableReader(source, cwd, documentPath); },
      copyCode: (value: string): void => { void this.store.copyText(value); }
    })
  }

  @Builder
  textPreviewMarkdown(preview: ReceivedFilePreview) {
    if (preview.text !== undefined) {
      this.richPreviewMarkdown(
        preview.text,
        preview.workspaceRoot ?? '',
        preview.workspacePath ?? ''
      )
    }
  }

  @Builder
  tableReaderMarkdown(source: string, cwd: string, documentPath: string) {
    this.richPreviewMarkdown(source, cwd, documentPath, false)
  }

  private hasFeedPushedPage(): boolean {
    return this.store.takeoverConsoleOpen ||
      this.store.showMine ||
      !!this.store.feed.state.activeCard ||
      !!this.store.fileController.state.textFilePreview ||
      !!this.store.fileController.state.markdownTableReader;
  }

  private hasFeedOverlay(): boolean {
    return this.hasFeedPushedPage() || this.store.actionTasks.state.draftVisible;
  }

  @Builder
  feedSettingsHeader() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
      }
      .id('feed-mine-back')
      .width(44).height(44).padding(0).borderRadius(22).backgroundColor(Color.Transparent)
      .accessibilityText('返回')
      .enabled(!this.store.session.busy)
      .onClick(() => { this.store.mineBack(); })

      Text(this.store.minePage === 'theme' ? '系统主题' :
        this.store.minePage === 'computers' ? (this.store.addingComputer ? (this.store.pairingComputerId ? '添加连接' : '添加电脑') : '电脑管理') :
        this.store.minePage === 'automation' ? '自动化设置' :
        this.store.minePage === 'notifications' ? '通知' :
        this.store.minePage === 'usage' ? '使用统计' :
        this.store.minePage === 'advanced' ? '高级' : '设置')
        .fontFamily($r('app.string.reading_font'))
        .fontSize(this.store.minePage ? 22 : 26)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text'))
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: this.store.statusBarHeight + 8, bottom: 12 })
    .linearGradient({
      direction: GradientDirection.Bottom,
      colors: canvasFadeStops(this.store.themeCanvas())
    })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Stack({ alignContent: Alignment.Top }) {
        if (this.store.feed.state.activeHomeTab !== 'meditation' || this.store.loading) {
          ThemeBackdrop({
            themeId: this.store.themeId,
            darkMode: this.store.darkMode,
            dimmed: true,
            visible: this.store.visible && !this.hasFeedPushedPage(),
            motionEnabled: this.store.themeMotionEnabled,
            windowHeight: this.store.windowHeight,
            girlTapSeq: this.store.toolCmd.state.sakuraGirlTapSeq,
            celebrateSeq: this.store.toolCmd.state.sakuraCelebrateSeq,
            burstSeq: this.store.toolCmd.state.sakuraBurstSeq,
            burstKind: this.store.toolCmd.state.sakuraBurstKind,
            bloomSeq: this.store.toolCmd.state.sakuraBloomSeq,
            bloomX: this.store.toolCmd.state.sakuraBloomX,
            bloomY: this.store.toolCmd.state.sakuraBloomY
          })
        }

        Column() {
          FeedHomePage({ store: this.store })
        }
        .width('100%')
        .height('100%')
        .translate({ x: this.hasFeedPushedPage() && this.store.themeMotionEnabled ? -44 : 0 })
        .animation(this.store.themeMotionEnabled
          ? pageParallaxAnimation(this.hasFeedPushedPage())
          : { duration: 0 })
        .hitTestBehavior(this.hasFeedOverlay() ? HitTestMode.None : HitTestMode.Default)
        .accessibilityLevel(this.hasFeedOverlay() ? 'no-hide-descendants' : 'auto')

        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.store.darkMode ? '#4A000000' : '#18000000')
          .opacity(this.hasFeedOverlay() ? 1 : 0)
          .animation(this.store.themeMotionEnabled
            ? pageParallaxAnimation(this.hasFeedOverlay())
            : { duration: 0 })
          .hitTestBehavior(HitTestMode.None)

        if (!this.store.takeoverConsoleOpen && !this.store.showMine && this.store.feed.state.activeCard) {
          Stack({ alignContent: Alignment.Top }) {
            FeedDetailPage({ store: this.store })
          }
          .width('100%')
          .height('100%')
          .backgroundColor(feedReaderCanvas(this.store.themeId, this.store.darkMode))
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
        }

        if (!this.store.takeoverConsoleOpen && this.store.showMine) {
          Stack({ alignContent: Alignment.Top }) {
            Column() {
              SettingsView({ store: this.store, active: this.store.visible && this.store.showMine })
            }.width('100%').height('100%').constraintSize({ maxWidth: this.store.minePage === 'automation' ? 840 : 600 })
            this.feedSettingsHeader()
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.store.themeCanvas())
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
        }

        if (!this.store.takeoverConsoleOpen && this.store.actionTasks.state.draftVisible) {
          ActionDraftOverlay({ store: this.store })
            .width('100%')
            .height('100%')
            .shadow(sheetTopShadow(this.store.darkMode))
            .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
            .transition(sheetSlideTransition(this.store.themeMotionEnabled))
        }

        if (!this.store.takeoverConsoleOpen && this.store.fileController.state.textFilePreview) {
          Stack({ alignContent: Alignment.Top }) {
            TextFilePreviewPage({
              preview: this.store.fileController.state.textFilePreview,
              busy: this.store.session.busy,
              savingPreview: this.store.fileController.state.savingPreview,
              canEdit: false,
              previewNotice: this.store.fileController.state.previewNotice,
              previewScroller: this.store.previewScroller,
              pageNumber: this.store.fileController.previewPageNumber(),
              darkMode: this.store.darkMode,
              headerHeight: this.store.headerHeight(),
              statusBarHeight: this.store.statusBarHeight,
              bottomPad: this.store.bottomPad(),
              accent: this.store.accent(),
              accentForeground: this.store.accentForeground(),
              close: (): void => { this.store.fileController.state.textFilePreview = undefined; },
              editPreview: (_preview: ReceivedFilePreview): void => {},
              savePreviewLocally: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.savePreviewLocally(preview),
              reopenSystemPreview: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.reopenSystemPreview(preview),
              imagePreviewError: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.imagePreviewError(preview),
              changePreviewPage: (forward: boolean): void => this.store.fileController.changePreviewPage(forward),
              markdownBody: (preview: ReceivedFilePreview): void => this.textPreviewMarkdown(preview)
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.store.themeCanvas())
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
        }

        if (!this.store.takeoverConsoleOpen && this.store.fileController.state.markdownTableReader) {
          MarkdownTableReaderPage({
            source: this.store.fileController.state.markdownTableReader.source,
            cwd: this.store.fileController.state.markdownTableReader.cwd,
            documentPath: this.store.fileController.state.markdownTableReader.documentPath,
            markdownRotationUnavailable: this.store.fileController.state.markdownRotationUnavailable,
            darkMode: this.store.darkMode,
            motionEnabled: this.store.themeMotionEnabled,
            headerHeight: this.store.headerHeight(),
            statusBarHeight: this.store.statusBarHeight,
            bottomPad: this.store.bottomPad(),
            canvas: this.store.themeCanvas(),
            close: (): void => this.store.fileController.closeMarkdownTableReader(),
            markdownBody: (source: string, cwd: string, documentPath: string): void => this.tableReaderMarkdown(source, cwd, documentPath)
          })
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: this.store.leftInset, right: this.store.rightInset })
      .backgroundColor(this.store.themeCanvas())
      .clip(true)

      if (this.store.takeoverConsoleOpen) {
        TakeoverConsolePage({ store: this.store })
          .width('100%')
          .height('100%')
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
  }
}
