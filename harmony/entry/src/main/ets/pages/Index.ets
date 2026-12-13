import { UIContext } from '@kit.ArkUI';
import { windowAppUiState } from '../AppUiState';
import { canvasFadeStops, themeStyle } from '../Appearance';
import { ChatContent } from '../ChatContent';
import { markdownWorkspacePath } from '../ChatPaths';
import { immersiveSurface } from '../Immersive';
import { ActionDraftOverlay } from '../components/ActionDraftOverlay';
import { FeedDetailPage } from '../components/FeedDetailPage';
import { FeedHomePage } from '../components/FeedHomePage';
import { MarkdownTableReaderPage, TextFilePreviewPage } from '../components/FilePreviewPages';
import { headerSymbol } from '../components/HeaderSymbol';
import { pagePushTransition, subPageTransition } from '../components/PageTransitions';
import { SettingsView } from '../components/SettingsView';
import { TakeoverConsolePage } from '../components/TakeoverConsolePage';
import { ThemeBackdrop } from '../components/ThemeBackdrop';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { ReceivedFilePreview } from '../model/PiGoTypes';

@Entry
@ComponentV2
struct Index {
  @Local private store: PiGoPageStore = new PiGoPageStore(windowAppUiState());

  onBackPress(): boolean { return this.store.onBackPress(); }

  aboutToAppear(): void {
    this.store.attachUIContext((): UIContext => this.getUIContext());
    this.store.aboutToAppear();
  }

  onPageShow(): void { this.store.onPageShow(); }
  onPageHide(): void { this.store.onPageHide(); }
  aboutToDisappear(): void { this.store.aboutToDisappear(); }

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
  textPreviewMarkdown() {
    if (this.store.fileController.state.textFilePreview?.text !== undefined) {
      this.richPreviewMarkdown(
        this.store.fileController.state.textFilePreview.text,
        this.store.fileController.state.textFilePreview.workspaceRoot ?? '',
        this.store.fileController.state.textFilePreview.workspacePath ?? ''
      )
    }
  }

  @Builder
  tableReaderMarkdown() {
    if (this.store.fileController.state.markdownTableReader) {
      this.richPreviewMarkdown(
        this.store.fileController.state.markdownTableReader.source,
        this.store.fileController.state.markdownTableReader.cwd,
        this.store.fileController.state.markdownTableReader.documentPath,
        false
      )
    }
  }

  @Builder
  feedSettingsHeader() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
      }
      .id('feed-mine-back')
      .width(44).height(44).padding(0).borderRadius(22).backgroundColor(Color.Transparent)
      .attributeModifier(immersiveSurface(this.store.darkMode))
      .accessibilityText('返回')
      .enabled(!this.store.session.busy)
      .onClick(() => { this.store.mineBack(); })

      Text(this.store.minePage === 'theme' ? '系统主题' :
        this.store.minePage === 'computers' ? (this.store.addingComputer ? (this.store.pairingComputerId ? '添加连接' : '添加电脑') : '电脑管理') :
        this.store.minePage === 'automation' ? '自动化设置' :
        this.store.minePage === 'notifications' ? '通知' :
        this.store.minePage === 'advanced' ? '高级' : '设置')
        .fontSize(this.store.minePage ? 20 : 24)
        .fontWeight(FontWeight.Bold)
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
      if (this.store.takeoverConsoleOpen) {
        TakeoverConsolePage({ store: this.store })
      } else {
        Stack({ alignContent: Alignment.Top }) {
          ThemeBackdrop({
            themeId: this.store.themeId,
            darkMode: this.store.darkMode,
            dimmed: true,
            visible: this.store.visible && !this.store.feed.state.activeCard,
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

          if (this.store.showMine) {
            Stack({ alignContent: Alignment.Top }) {
              Column() {
                SettingsView({ store: this.store, active: this.store.visible && this.store.showMine })
              }.width('100%').height('100%').constraintSize({ maxWidth: this.store.minePage === 'automation' ? 840 : 600 })
              this.feedSettingsHeader()
            }.width('100%').height('100%').transition(subPageTransition())
          } else if (this.store.feed.state.activeCard) {
            FeedDetailPage({ store: this.store }).transition(pagePushTransition())
          } else {
            FeedHomePage({ store: this.store })
          }

          if (this.store.actionTasks.state.draftVisible) {
            ActionDraftOverlay({ store: this.store })
          }

          if (this.store.fileController.state.textFilePreview) {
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
                markdownBody: (): void => this.textPreviewMarkdown()
              })
            }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
              .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
              .transition(pagePushTransition())
          }

          if (this.store.fileController.state.markdownTableReader) {
            MarkdownTableReaderPage({
              markdownRotationUnavailable: this.store.fileController.state.markdownRotationUnavailable,
              darkMode: this.store.darkMode,
              headerHeight: this.store.headerHeight(),
              statusBarHeight: this.store.statusBarHeight,
              bottomPad: this.store.bottomPad(),
              canvas: this.store.themeCanvas(),
              close: (): void => this.store.fileController.closeMarkdownTableReader(),
              markdownBody: (): void => this.tableReaderMarkdown()
            })
          }
        }
        .width('100%')
        .height('100%')
        .padding({ left: this.store.leftInset, right: this.store.rightInset })
        .backgroundColor(this.store.themeCanvas())
        .clip(true)
      }
    }
    .width('100%')
    .height('100%')
  }
}
