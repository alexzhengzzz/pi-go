import { SessionWorkspaceMode } from '../model/SessionActions';
import { canvasFadeStops, themeStyle } from '../Appearance';
import { ChatContent } from '../ChatContent';
import { ChatImage } from '../ChatImage';
import { markdownWorkspacePath } from '../ChatPaths';
import { themedCardSurface, hasImmersiveMaterial, immersiveFloatingTabs, immersiveSheetMaterial, immersiveSurface } from '../Immersive';
import { DiffLine, RunEvent, RunFile, RunScreenshot } from '../RunResults';
import { ChatComposer } from './ChatComposer';
import { IncomingShareBanner, NewSessionDialog, PendingInteractionCard, ToolDetailsSheet } from './ChatDialogs';
import { CommandPaletteCard, VoiceFeedbackOverlay } from './ChatSubViews';
import { ChatTranscript } from './ChatTranscript';
import { MarkdownTableReaderPage, TextFilePreviewPage, WorkspaceFileEditor } from './FilePreviewPages';
import { headerSymbol } from './HeaderSymbol';
import { InboxFeedPanel } from './InboxFeedPanel';
import { ActionBoardView } from './ActionBoardView';
import { ActionDraftOverlay } from './ActionDraftOverlay';
import { DecisionOverlay } from './DecisionOverlay';
import { bannerTransition, drawerSlideTransition, modalFadeTransition, pageEdgeShadow, pagePushTransition, sheetSlideTransition, sheetTopShadow, subPageTransition } from './PageTransitions';
import { RunResultView } from './RunResultView';
import { ScheduleOverlay } from './ScheduleOverlay';
import { OfflineNotice, RunningSessionStrip, SessionSettings } from './SessionOverlays';
import { SessionSidebar } from './SessionSidebar';
import { SettingsView } from './SettingsView';
import { SakuraGirlHitZone, ThemeBackdrop } from './ThemeBackdrop';
import { WorkspaceFiles } from './WorkspaceFiles';
import { SHORT_WINDOW_HEIGHT } from '../model/PiGoConstants';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { BridgeReply, ChatMessage, CommandRow, LiveTool, ReceivedFilePreview, WorkspaceAction, WorkspaceRow } from '../model/PiGoTypes';
import { SessionViewState } from '../model/StreamSyncController';
import { panePath } from '../model/WindowConversation';

@Extend(Button)
function consoleChatAction() {
  .backgroundColor($r('app.color.pigo_control'))
  .fontColor($r('app.color.pigo_text'))
  .fontSize(14)
  .fontWeight(FontWeight.Medium)
  .borderRadius(12)
}

@Extend(Button)
function consoleHeaderAction() {
  .width(44).height(44).padding(0).borderRadius(22).backgroundColor(Color.Transparent)
}

@ComponentV2
struct ConsoleRootTabBarItem {
  @Param @Require store: PiGoPageStore;
  @Param @Require tab: string;

  @Computed
  get badgeCount(): number {
    if (this.tab === 'inbox') return this.store.inboxBadgeCount();
    if (this.tab === 'actions') return this.store.actionTasks.openTaskCount();
    return 0;
  }

  build() {
    Column({ space: 3 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Row() {
          SymbolGlyph(this.store.tabSymbol(this.tab, this.store.activeTab === this.tab)).fontSize(23)
            .fontColor([this.store.activeTab === this.tab ? this.store.accent() : $r('app.color.pigo_muted')])
            .accessibilityLevel('no')
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
        if (this.badgeCount > 0) {
          Text(this.badgeCount > 9 ? '9+' : `${this.badgeCount}`)
            .fontSize(9).fontWeight(FontWeight.Medium).fontColor(this.store.accentForeground())
            .textAlign(TextAlign.Center).constraintSize({ minWidth: 14 }).height(14)
            .padding({ left: 2, right: 2 }).backgroundColor(this.store.accent()).borderRadius(7)
        }
      }.width(48).height(25)
      Text(this.tab === 'inbox' ? '动态' : this.tab === 'actions' ? '事项' : '会话')
        .fontSize(11).fontWeight(this.store.activeTab === this.tab ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.store.activeTab === this.tab ? this.store.accent() : $r('app.color.pigo_muted'))
    }.id(`tab-${this.tab}`).width('100%').height('100%').justifyContent(FlexAlign.Center)
      .accessibilitySelected(this.store.activeTab === this.tab)
  }
}

/**
 * Full legacy session-takeover & workspace management console.
 * Preserved intact and awakened on demand via backdoor or card session_ref.
 */
@ComponentV2
export struct TakeoverConsolePage {
  @Param @Require store: PiGoPageStore;

  @Builder
  richChatText(text: string, cwd: string, documentPath: string = '', allowLandscape: boolean = true) {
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
  historyImages(count: number, sessionId: string, messageId: string, toolId: string = '') {
    ForEach(Array.from({ length: count }, (_: Object, index: number): number => index), (index: number) => {
      ChatImage({
        label: count === 1 ? '图片' : `图片 ${index + 1}`,
        load: (): Promise<string> => this.store.fileController.loadHistoryImage(sessionId, messageId, index, toolId),
        open: (source: string, label: string): void => { this.store.fileController.showChatImage(source, label); }
      })
    }, (index: number): string => `${sessionId}-${messageId}-${toolId}-${index}`)
  }

  @Builder
  exitConsoleButton() {
    Button({ type: ButtonType.Normal }) {
      headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 20)
    }.id('exit-takeover-console').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
      .accessibilityText('返回信息流').enabled(!this.store.session.busy)
      .onClick(() => { this.store.exitTakeoverConsole(); })
  }

  @Builder
  mineHeader() {
    Row({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
      }.id('mine-back').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
        .accessibilityText('返回').enabled(!this.store.session.busy).onClick(() => { this.store.mineBack(); })
      Text(this.store.minePage === 'theme' ? '系统主题' : this.store.minePage === 'computers' ?
        (this.store.addingComputer ? (this.store.pairingComputerId ? '添加连接' : '添加电脑') : '电脑管理') :
        this.store.minePage === 'automation' ? '自动化设置' :
        this.store.minePage === 'notifications' ? '通知' :
        this.store.minePage === 'usage' ? '使用统计' :
        this.store.minePage === 'advanced' ? '高级' : '我的')
        .fontSize(this.store.minePage ? 20 : 24).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).layoutWeight(1)
      if (this.store.minePage === 'automation' && this.store.isPaired) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.arrow_clockwise'), $r('app.color.pigo_text'), 19)
        }.id('schedule-refresh').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
          .accessibilityText('刷新自动化').enabled(!this.store.scheduleController.state.scheduleSaving)
          .onClick(() => {
            if (this.store.residentComputerId) this.store.queueComputerRefresh();
            else void this.store.scheduleController.loadScheduleJobs();
            this.store.runCenter.queueRunSync(0);
          })
      }
    }.width('100%').height(this.store.headerHeight())
  }

  @Builder
  inboxHeader() {
    Row({ space: 10 }) {
      this.exitConsoleButton()
      if (this.store.isPaired && !this.store.dockedSessions()) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.line_2_horizontal'), $r('app.color.pigo_text'), 20)
        }.id('inbox-history').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
          .accessibilityText('打开会话抽屉').enabled(!this.store.session.busy)
          .onClick(() => { this.store.setDrawer(true); })
      }
      Column({ space: 2 }) {
        Text('动态').fontSize(22).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        if (this.store.isPaired) {
          Text(this.store.inboxBadgeCount() > 0 ? `${this.store.inboxBadgeCount()} 条未读 · 接管控制台` : '接管控制台 · 下拉刷新')
            .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.store.isPaired) {
        Button({ type: ButtonType.Normal }) {
          Stack() {
            Image($r('app.media.ic_more')).width(20).height(20).fillColor($r('app.color.pigo_text'))
          }.width('100%').height('100%').accessibilityLevel('no-hide-descendants')
        }.id('inbox-more').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
          .accessibilityText('动态操作菜单').enabled(!this.store.session.busy)
          .bindMenu(this.store.inboxHeaderMenu())
      }
    }.width('100%').height(this.store.headerHeight())
  }

  @Builder
  inboxView() {
    InboxFeedPanel({ store: this.store })
  }

  @Builder
  actionsHeader() {
    Row({ space: 10 }) {
      this.exitConsoleButton()
      if (this.store.isPaired && !this.store.dockedSessions()) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.line_2_horizontal'), $r('app.color.pigo_text'), 20)
        }.id('actions-history').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
          .accessibilityText('打开会话抽屉').enabled(!this.store.session.busy)
          .onClick(() => { this.store.setDrawer(true); })
      }
      Column({ space: 2 }) {
        Text('事项').fontSize(22).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        if (this.store.isPaired) {
          Text(this.store.actionTasks.openTaskCount() > 0
            ? `${this.store.actionTasks.openTaskCount()} 项待跟进 · 下拉刷新`
            : '全部已闭环 · 下拉刷新')
            .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.store.isPaired) {
        Row({ space: 8 }) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol(
              this.store.actionTasks.state.showCompleted ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle'),
              this.store.actionTasks.state.showCompleted ? this.store.accent() : $r('app.color.pigo_text'),
              19
            )
          }.id('actions-toggle-done').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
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
          }.id('actions-new').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
            .accessibilityText('新建事项')
            .onClick(() => {
              this.store.actionTasks.openQuickDraft(this.store.session.workspaceCwd);
            })
        }
      }
    }.width('100%').height(this.store.headerHeight())
  }

  @Builder
  actionsView() {
    ActionBoardView({ store: this.store })
  }

  @Builder
  mineView() {
    SettingsView({ store: this.store, active: this.store.visible && this.store.showMine })
  }

  @Builder
  workspaceFiles() {
    WorkspaceFiles({
      bottomContentClearance: this.store.bottomContentClearance(),
      busy: this.store.session.busy,
      fileRoot: this.store.fileController.state.fileRoot,
      fileTreeIndex: this.store.fileController.state.fileTreeIndex,
      fileTreeRows: this.store.fileController.state.fileTreeRows,
      loadFileDirectory: (path: string, more?: boolean): Promise<void> => this.store.fileController.loadFileDirectory(path, more),
      openFile: (cwd: string, path: string, lookupName?: boolean): Promise<void> => this.store.fileController.openFile(cwd, path, lookupName),
      openingSession: this.store.session.openingSession,
      project: this.store.session.project,
      toggleFileDirectory: (path: string): Promise<void> => this.store.fileController.toggleFileDirectory(path),
      topContentClearance: this.store.topContentClearance(),
      accent: this.store.accent(),
      setFileTreeIndex: (index: number): void => { this.store.fileController.state.fileTreeIndex = index; }
    })
  }

  @Builder
  toolDetailImages() {
    if (this.store.toolCmd.state.selectedTool && this.store.toolCmd.state.selectedToolDetails?.imageCount) {
      this.historyImages(this.store.toolCmd.state.selectedToolDetails.imageCount, this.store.session.currentId, this.store.toolCmd.selectedToolMessageId, this.store.toolCmd.state.selectedTool.id)
    }
  }

  @Builder
  toolDetailsSheet() {
    ToolDetailsSheet({
      selectedTool: this.store.toolCmd.state.selectedTool,
      selectedToolDetails: this.store.toolCmd.state.selectedToolDetails,
      idle: this.store.session.idle,
      toolDetailError: this.store.toolCmd.state.toolDetailError,
      accent: this.store.accent(),
      icon: this.store.toolCmd.state.selectedTool ? this.store.toolCmd.toolIcon(this.store.toolCmd.state.selectedTool) : $r('sys.symbol.doc'),
      path: this.store.toolCmd.state.selectedTool ? this.store.toolCmd.toolFile(this.store.toolCmd.state.selectedTool) : '',
      openingFile: this.store.fileController.state.openingFile,
      openFile: (path: string): Promise<void> => this.store.fileController.openReferencedFile(this.store.session.workspaceCwd, path, false),
      copyText: (value: string): Promise<void> => this.store.copyText(value),
      loadToolDetails: (): Promise<void> => this.store.toolCmd.loadToolDetails(),
      images: (): void => this.toolDetailImages()
    })
  }

  @Builder
  chatHeader() {
    Row({ space: 8 }) {
      if (this.store.showFiles) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
        }.consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode)).accessibilityText('返回会话')
          .enabled(!this.store.session.busy && !this.store.session.openingSession)
          .onClick(() => { this.store.fileBack(); })
      } else if (this.store.session.showSettings) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
        }.consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode)).accessibilityText('返回会话').onClick(() => { this.store.session.showSettings = false; })
      } else {
        this.exitConsoleButton()
        if (!this.store.dockedSessions()) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.line_2_horizontal'), $r('app.color.pigo_text'), 20)
          }.id('history').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode))
            .accessibilityText('打开会话抽屉').enabled(!this.store.session.busy)
            .onClick(() => { this.store.setDrawer(true); })
        }
      }
      Column({ space: 3 }) {
        Text(this.store.showFiles ? '工作区文件' : this.store.session.showSettings ? '会话设置' : this.store.split.state.splitOpen ? '分屏会话' : this.store.chatTitle())
          .fontSize(this.store.showFiles || this.store.session.showSettings ? 20 : 17).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        if (!this.store.session.showSettings) {
          Row({ space: 6 }) {
            if (this.store.session.currentAgent && (this.store.agents.length > 1 || this.store.session.currentAgent !== 'pi')) {
              Text(this.store.session.currentAgent === 'pi' ? 'Pi' : this.store.session.currentAgent === 'codex' ? 'Codex' : this.store.session.currentAgent === 'agy' ? 'AGY' : this.store.session.currentAgent.toUpperCase())
                .fontSize(10).fontWeight(FontWeight.Medium).fontColor(this.store.accent())
                .padding({ left: 5, right: 5, top: 1, bottom: 1 }).borderRadius(5)
                .backgroundColor(this.store.accentTint())
            }
            Text(this.store.session.reachable ? (this.store.session.project ? `${this.store.session.project} · ${this.store.computerTitle()}` : this.store.computerTitle()) :
              `离线 · ${this.store.computerTitle()}`)
              .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
            Blank().width(7).height(7).borderRadius(4)
              .backgroundColor(this.store.session.reachable ? $r('app.color.pigo_success') : $r('app.color.pigo_warning'))
              .accessibilityText(this.store.session.reachable ? '电脑已连接' : '电脑离线')
          }.width('100%').onClick(() => { if (!this.store.dockedSessions()) this.store.setDrawer(true); })
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.store.showFiles) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.arrow_clockwise'), $r('app.color.pigo_text'), 19)
        }.id('file-refresh').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode)).accessibilityText('刷新工作区')
          .enabled(!this.store.session.busy && !this.store.session.openingSession && this.store.session.reachable)
          .onClick(() => { void this.store.fileController.loadFileDirectory(''); })
      } else if (!this.store.session.showSettings) {
        Row({ space: 6 }) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.square_and_pencil'), this.store.accent(), 19)
          }.id('new-task').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode)).accessibilityText('新建会话')
            .enabled(this.store.session.reachable && !this.store.session.busy && !this.store.session.openingSession && this.store.hostAvailable &&
              (this.store.projects.length > 0 || this.store.canCreateWorkspace || this.store.canOpenWorkspaceRecall()))
            .onClick(() => { this.store.openNewSession('', this.store.session.currentAgent); })
          Button({ type: ButtonType.Normal }) {
            Stack() {
              Image($r('app.media.ic_more')).width(20).height(20).fillColor($r('app.color.pigo_text'))
            }.width('100%').height('100%').accessibilityLevel('no-hide-descendants')
          }.id('session-settings').consoleHeaderAction().attributeModifier(immersiveSurface(this.store.darkMode)).accessibilityText('更多操作')
            .bindMenu(this.store.chatHeaderMenu())
        }
      }
    }.width('100%').height(this.store.headerHeight())
  }

  @Builder
  pageHeader() {
    Column() {
      if (this.store.showMine) {
        this.mineHeader()
      } else if (this.store.activeTab === 'inbox') {
        this.inboxHeader()
      } else if (this.store.activeTab === 'actions') {
        this.actionsHeader()
      } else {
        this.chatHeader()
      }
    }.width('100%').padding({ left: 16, right: 16, top: this.store.statusBarHeight + 8, bottom: 12 })
      .linearGradient({
        direction: GradientDirection.Bottom,
        colors: canvasFadeStops(this.store.themeCanvas())
      })
  }

  @Builder
  chatTranscript(state: SessionViewState, focused: boolean, inSplit: boolean) {
    ChatTranscript({
      base: this.store.base,
      busy: state.busy,
      closeMarkdownTableReader: (): void => this.store.fileController.closeMarkdownTableReader(),
      copyText: (value: string): Promise<void> => this.store.copyText(value),
      replyActionsEnabled: focused && state.reachable && state.idle && !state.queued && !state.busy && !state.openingSession && !state.pendingSend,
      forkReply: (messageId: string): void => {
        void this.store.sessionActions.requestAction('/fork', { id: state.currentId, messageId: messageId, history: state.syncMode !== 'legacy' });
      },
      regenerateReply: (messageId: string): void => {
        if (this.store.voiceComposer.state.speakingReply === messageId) this.store.voiceComposer.stopReplySpeech();
        void this.store.sessionActions.requestAction('/regenerate', { id: state.currentId, messageId: messageId });
      },
      speakingReply: focused ? this.store.voiceComposer.state.speakingReply : '',
      toggleReplySpeech: (message: ChatMessage): void => {
        if (focused) void this.store.voiceComposer.toggleReplySpeech(message);
        else void this.store.split.focusOtherPane().then((ready: boolean): void => {
          if (ready) void this.store.voiceComposer.toggleReplySpeech(message);
        });
      },
      currentId: state.currentId,
      darkMode: this.store.darkMode,
      dismissKeyboard: (): void => this.store.dismissKeyboard(),
      historyCursor: state.historyCursor,
      idle: state.idle,
      $liveThinkingOpen: (open: boolean): void => { state.liveThinkingOpen = open; },
      liveText: state.liveText || (!state.liveThinking ? state.pendingFinal?.text ?? '' : ''),
      liveThinking: state.liveThinking || (!state.liveText ? state.pendingFinal?.thinking ?? '' : ''),
      liveThinkingOpen: state.liveThinkingOpen,
      liveTools: state.liveTools,
      queued: state.queued,
      loadHistory: (): Promise<void> => (focused ? this.store.streamSync : this.store.split.otherStream).loadHistory(),
      loadHistoryImage: (sessionId: string, messageId: string, index: number, toolId: string): Promise<string> => focused ? this.store.fileController.loadHistoryImage(sessionId, messageId, index, toolId) :
        this.store.fileController.loadHistoryImage(sessionId, messageId, index, toolId, state.workspaceCwd,
          (path: string): Promise<BridgeReply> => this.store.request(panePath(path, sessionId, state.workspaceCwd, state.currentAgent))),
      loadMarkdownImage: (target: string, cwd: string, documentPath: string): Promise<string> => this.store.fileController.loadMarkdownImage(target, cwd, documentPath),
      loadingMessageText: state.loadingMessageText,
      messages: state.messages,
      runResults: focused && this.store.runCenter.state.sessionRunKey === this.store.streamSync.draftKey(state.currentId) ? this.store.runCenter.state.sessionRuns : [],
      openRunResult: (run: RunEvent): void => this.store.runCenter.openRunResult(run),
      openMarkdownLink: (target: string, cwd: string, documentPath: string): Promise<void> => this.store.fileController.openMarkdownLink(target, cwd, documentPath),
      openMarkdownTableReader: (source: string, cwd: string, documentPath: string): void => this.store.fileController.openMarkdownTableReader(source, cwd, documentPath),
      openReferencedFile: (cwd: string, path: string, lookupName: boolean): Promise<void> => this.store.fileController.openReferencedFile(cwd, path, lookupName),
      openToolDetails: (tool: LiveTool, messageId: string): void => {
        if (focused) this.store.toolCmd.openToolDetails(tool, messageId);
        else void this.store.split.focusOtherPane().then((ready: boolean): void => {
          if (ready) this.store.toolCmd.openToolDetails(tool, messageId);
        });
      },
      openTaskDraft: (rawJson: string, cwd: string): void => {
        this.store.actionTasks.openDraft(rawJson, cwd || state.workspaceCwd, state.currentId);
      },
      openDecisionCard: (rawJson: string): void => {
        if (focused) this.store.openDecisionCard(rawJson);
        else void this.store.split.focusOtherPane().then((ready: boolean): void => {
          if (ready) this.store.openDecisionCard(rawJson);
        });
      },
      submitDecision: (replyText: string, sendNow: boolean): void => {
        if (focused) this.store.submitDecision(replyText, sendNow);
        else void this.store.split.focusOtherPane().then((ready: boolean): void => {
          if (ready) this.store.submitDecision(replyText, sendNow);
        });
      },
      openingFile: this.store.fileController.state.openingFile,
      positionTranscript: (id: string, contentHeight: number): void => {
        if (focused) this.store.positionTranscript(id, contentHeight);
        else this.store.split.positionOtherTranscript(id, contentHeight);
      },
      queuedSteering: state.queuedSteering,
      optimisticMessages: state.optimisticMessages,
      reachable: state.reachable,
      showChatImage: (source: string, label: string): void => this.store.fileController.showChatImage(source, label),
      showFullReply: (messageId: string): Promise<void> => (focused ? this.store.streamSync : this.store.split.otherStream).showFullReply(messageId),
      thinkingOpenIds: state.thinkingOpenIds,
      toggleThinking: (id: string, open: boolean): void => this.store.toggleThinking(id, open, state),
      transcript: focused ? this.store.transcript : this.store.split.otherTranscript,
      transcriptFollow: state.transcriptFollow,
      $transcriptFollow: (follow: boolean): void => { state.transcriptFollow = follow; },
      workspaceCwd: state.workspaceCwd,
      emptyTranscript: inSplit ? this.emptySplitTranscript.bind(this) : this.emptyTranscript.bind(this),
      accent: this.store.accent(),
      accentTint: this.store.accentTint(),
      themeId: this.store.themeId,
      topPadding: inSplit || this.store.chatHasTopCards() ? 10 : this.store.topContentClearance(),
      bottomPadding: inSplit ? 10 : this.store.chatBottomClearance(),
      scrollBottomOffset: inSplit ? 8 : this.store.chatScrollBottomOffset(),
      readTranscriptHeight: (): number => focused ? this.store.transcriptContentHeight : this.store.split.otherTranscriptHeight,
      setTranscriptViewport: (height: number): void => { if (focused) this.store.transcriptViewport = height; }
    })
  }

  @Builder
  emptyTranscript() {
    this.welcome(true)
  }

  @Builder
  emptySplitTranscript() {
    Text('还没有消息').fontSize(13).fontColor($r('app.color.pigo_muted'))
      .width('100%').textAlign(TextAlign.Center).padding({ top: 16, bottom: 16 })
  }

  @Builder
  splitPane(state: SessionViewState, focused: boolean) {
    Column() {
      Row({ space: 4 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            Text(focused ? this.store.chatTitle() : this.store.split.state.otherId ? this.store.split.otherPaneTitle() : '选择第二个会话')
              .fontSize(14).fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(focused ? this.store.accent() : $r('app.color.pigo_text')).layoutWeight(1)
            if ((focused || this.store.split.state.otherId) && this.store.split.splitPaneStatus(state)) {
              Text(this.store.split.splitPaneStatus(state)).fontSize(11).maxLines(1)
                .fontColor(state.interaction || !state.reachable ? $r('app.color.pigo_warning') : this.store.accent())
            }
          }.width('100%')
        }.id(focused ? 'split-focused-title' : 'split-other-title').height(44).layoutWeight(1)
          .padding({ left: 12, right: 3 }).backgroundColor(Color.Transparent)
          .accessibilitySelected(focused)
          .enabled(!this.store.split.state.splitNavigating && !this.store.session.openingSession && !this.store.session.busy)
          .onClick(() => {
            if (focused) return;
            if (this.store.split.state.otherId) void this.store.split.focusOtherPane();
            else this.store.setDrawer(true);
          })
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.xmark'), $r('app.color.pigo_muted'), 17)
        }.id(focused ? 'split-close-focused' : 'split-close-other').width(44).height(44)
          .padding(0).backgroundColor(Color.Transparent).accessibilityText(focused ? '关闭当前会话面板' : '关闭另一会话面板')
          .enabled(!this.store.split.state.splitNavigating && !this.store.session.openingSession && !this.store.session.busy)
          .onClick(() => { void this.store.split.closeSplitPane(focused); })
      }.width('100%').backgroundColor(focused ? this.store.accentTint() : $r('app.color.pigo_control'))
      if ((focused && state.currentId) || (!focused && this.store.split.state.otherId && state.currentId)) {
        if (focused && state.interaction) {
          Scroll() {
            PendingInteractionCard({
              request: state.interaction,
              interactionDraft: state.interactionDraft,
              reachable: state.reachable,
              busy: state.busy,
              openingSession: state.openingSession,
              accent: this.store.accent(),
              accentForeground: this.store.accentForeground(),
              answerInteraction: (id: string, answer: string | boolean): Promise<void> => this.store.answerInteraction(id, answer),
              changeDraft: (id: string, value: string): void => { if (id === state.interaction?.id) state.interactionDraft = value; }
            })
          }.constraintSize({ maxHeight: 150 }).width('100%')
        }
        if (focused && state.pendingSend && !state.busy) {
          Row({ space: 8 }) {
            Button('核对发送').consoleChatAction().enabled(state.reachable).onClick(() => { void this.store.sessionActions.checkSend(); })
            Button('保留草稿').consoleChatAction().onClick(() => {
              this.store.chatState.unconfirmed.delete(this.store.streamSync.draftKey(state.currentId));
              state.pendingSend = undefined;
              state.status = '已保留草稿，未重发。';
            })
          }.width('100%').padding(6)
        }
        this.chatTranscript(state, focused, true)
      } else {
        Column() {
          if (focused || this.store.split.state.otherId) {
            Text(state.noSession || '等待会话连接').fontSize(13).fontColor($r('app.color.pigo_muted'))
              .textAlign(TextAlign.Center)
          } else {
            Button('从会话列表选择').consoleChatAction().id('choose-split-session')
              .onClick(() => { this.store.setDrawer(true); })
          }
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(12)
      }
    }.id(focused ? 'split-focused-pane' : 'split-other-pane').layoutWeight(1)
      .width(this.store.splitHorizontal() && !this.store.splitKeyboardCompact() ? undefined : '100%')
      .height(this.store.splitHorizontal() && !this.store.splitKeyboardCompact() ? '100%' : undefined)
      .borderRadius(12).border({ width: 1, color: focused ? this.store.accent() : $r('app.color.pigo_line') }).clip(true)
  }

  @Builder
  splitConversation() {
    Flex({ direction: this.store.splitHorizontal() && !this.store.splitKeyboardCompact() ? FlexDirection.Row : FlexDirection.Column }) {
      if (this.store.splitKeyboardCompact()) {
        this.splitPane(this.store.session, true)
      } else if (this.store.split.state.focusedPaneFirst) {
        this.splitPane(this.store.session, true)
        Blank().width(this.store.splitHorizontal() ? 8 : '100%').height(this.store.splitHorizontal() ? '100%' : 8)
        this.splitPane(this.store.split.state.otherSession, false)
      } else {
        this.splitPane(this.store.split.state.otherSession, false)
        Blank().width(this.store.splitHorizontal() ? 8 : '100%').height(this.store.splitHorizontal() ? '100%' : 8)
        this.splitPane(this.store.session, true)
      }
    }.id('split-conversation').width('100%').height('100%')
      .padding({ left: 8, right: 8, top: this.store.topContentClearance(), bottom: this.store.chatBottomClearance() })
  }

  @Builder
  singleConversation() {
    Column() {
      if (this.store.chatHasTopCards()) {
        Column({ space: 8 }) {
          if (this.store.backgroundRunning().length && this.store.activeTab === 'tasks' && !this.store.showFiles &&
            !this.store.session.showSettings && !this.store.session.noSession && this.store.session.currentId) {
            RunningSessionStrip({
              rows: this.store.runningSessionPills(),
              canOpen: this.store.session.reachable && !this.store.session.busy && !this.store.session.openingSession,
              openSession: (id: string): void => {
                if (id === this.store.session.currentId || this.store.session.openingSession) return;
                this.store.activeTab = 'tasks';
                void this.store.sessionActions.requestAction('/open', { id: id });
              }
            })
          }
          if (!this.store.session.reachable && !this.store.offlineDismissed) {
            OfflineNotice({
              compact: false,
              narrow: false,
              busy: this.store.session.busy,
              retry: (): void => { this.store.offlineDismissed = false; this.store.streamSync.schedule(0); },
              dismiss: (): void => { this.store.offlineDismissed = true; }
            })
          }
          if (this.store.session.interaction) {
            PendingInteractionCard({
              request: this.store.session.interaction,
              interactionDraft: this.store.session.interactionDraft,
              reachable: this.store.session.reachable,
              busy: this.store.session.busy,
              openingSession: this.store.session.openingSession,
              accent: this.store.accent(),
              accentForeground: this.store.accentForeground(),
              answerInteraction: (id: string, answer: string | boolean): Promise<void> => this.store.answerInteraction(id, answer),
              changeDraft: (id: string, value: string): void => { if (id === this.store.session.interaction?.id) this.store.session.interactionDraft = value; }
            })
          }
          if (this.store.session.pendingSend && !this.store.session.busy) {
            Row({ space: 8 }) {
              Button('核对发送').consoleChatAction().id('check-send').enabled(this.store.session.reachable).onClick(() => { void this.store.sessionActions.checkSend(); })
              Button('保留草稿').consoleChatAction().id('keep-draft').onClick(() => {
                this.store.chatState.unconfirmed.delete(this.store.streamSync.draftKey(this.store.session.currentId));
                this.store.session.pendingSend = undefined;
                this.store.session.status = '已保留草稿，未重发。';
              })
            }.width('100%')
          }
        }.width('100%').padding({ left: 16, right: 16, top: this.store.topContentClearance() })
      }
      this.chatTranscript(this.store.session, true, false)
    }.width('100%').height('100%')
  }

  @Builder
  chat() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.store.showFiles) {
        Column() {
          this.workspaceFiles()
        }.width('100%').height('100%').transition(subPageTransition())
      } else if (this.store.session.showSettings) {
        SessionSettings({
          renameDraft: this.store.session.renameDraft,
          busy: this.store.session.busy,
          reachable: this.store.session.reachable,
          modelLabel: this.store.session.modelLabel,
          models: this.store.session.models,
          selectedModel: this.store.session.selectedModel,
          selectedLevel: this.store.session.selectedLevel,
          idle: this.store.session.idle,
          queued: this.store.session.queued,
          sharingSession: this.store.shareController.state.sharingSession,
          darkMode: this.store.darkMode,
          hasSession: !!this.store.session.currentId,
          accent: this.store.accent(),
          accentForeground: this.store.accentForeground(),
          topContentClearance: this.store.topContentClearance(),
          bottomPad: this.store.bottomPad(),
          changeName: (value: string): void => { this.store.session.renameDraft = value; },
          rename: (): void => { void this.store.sessionActions.requestAction('/rename', { id: this.store.session.currentId, name: this.store.session.renameDraft.trim() }); },
          selectModel: (index: number): void => {
            this.store.session.selectedModel = index;
            const model = this.store.session.models[index];
            if (model && !model.levels.includes(this.store.session.selectedLevel)) this.store.session.selectedLevel = model.levels[0] ?? 'off';
          },
          selectLevel: (level: string): void => { this.store.session.selectedLevel = level; },
          applyModel: (): void => {
            const model = this.store.session.models[this.store.session.selectedModel];
            if (model) void this.store.sessionActions.requestAction('/model', { id: this.store.session.currentId, provider: model.provider,
              modelId: model.id, thinkingLevel: this.store.session.selectedLevel });
          },
          share: (): void => { void this.store.shareController.shareCurrentSession('session-share'); },
          thinkingLevelLabel: (level: string): string => this.store.toolCmd.thinkingLevelLabel(level)
        })
      } else if (this.store.session.noSession && !this.store.split.state.splitOpen) {
        Column() {
          this.welcome()
        }.width('100%').height('100%').transition(modalFadeTransition())
      } else {
        Stack({ alignContent: Alignment.Bottom }) {
          if (this.store.split.state.splitOpen) {
            this.splitConversation()
          } else {
            this.singleConversation()
          }
          Column({ space: 6 }) {
            if (this.store.toolCmd.state.commandPalette && this.store.toolCmd.commandPaletteActive()) {
              CommandPaletteCard({
                darkMode: this.store.darkMode,
                reachable: this.store.session.reachable,
                commandsLoading: this.store.toolCmd.state.commandsLoading,
                commandError: this.store.toolCmd.state.commandError,
                hasCommands: this.store.toolCmd.state.commandRows.length > 0,
                matches: this.store.toolCmd.commandMatches(),
                maxHeight: this.store.keyboardHeight || this.store.windowHeight < SHORT_WINDOW_HEIGHT ? 132 : 216,
                commandSourceLabel: (source: string): string => this.store.toolCmd.commandSourceLabel(source),
                reloadCommands: (): Promise<void> => this.store.toolCmd.loadCommands(),
                pickCommand: (row: CommandRow): void => this.store.toolCmd.pickCommand(row)
              })
            }
            if (this.store.showQuickActionsBar()) {
              this.quickActionsBar()
            }
            this.composer()
          }.width('100%').padding({
            left: 16,
            right: 16,
            bottom: this.store.composerBottomMargin()
          }).animation({ duration: 240, curve: Curve.FastOutSlowIn })
        }.width('100%').height('100%')
      }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  quickActionsBar() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.store.quickActions.state.items, (action: WorkspaceAction) => {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              SymbolGlyph(action.mode === 'send' ? $r('sys.symbol.wand_and_stars') : $r('sys.symbol.pencil_line'))
                .fontSize(13).fontColor([this.store.accent()])
              Text(action.label).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).maxLines(1)
            }.padding({ left: 12, right: 12 })
          }.id(`quick-action-${action.id}`).height(34).padding(0).borderRadius(17)
            .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
            .enabled(this.store.session.reachable && !this.store.session.busy && !this.store.session.openingSession)
            .onClick(() => { this.store.runQuickAction(action); })
        }, (action: WorkspaceAction) => `${action.id}:${action.label}:${action.mode}`)
      }.padding({ top: 2, bottom: 2 })
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
  }

  @Builder
  composer() {
    if (this.store.screenShareInSession()) {
      Row({ space: 8 }) {
        Text(this.store.screenShare.state === 0 ? '等待屏幕共享授权' :
          this.store.screenShare.state === 2 ? '屏幕共享已暂停' :
          !this.store.screenShare.connected ? '正在连接电脑端屏幕共享…' :
          this.store.screenVoice.state || (this.store.screenShare.hasFrame ? 'Pi 正在接收屏幕画面' : '共享已开启 · 切到要分享的应用'))
          .fontSize(13).fontColor($r('app.color.pigo_text')).layoutWeight(1)
        Button(this.store.screenVoice.state ? '关闭语音' : '开启语音').fontSize(13).height(36)
          .enabled(this.store.screenShare.connected)
          .onClick(() => { void this.store.toggleScreenVoice(); })
        Button('停止').fontSize(13).height(36).onClick(() => { this.store.screenShare.stop(); })
      }.width('100%').padding({ bottom: 6 })
    }
    ChatComposer({ store: this.store })
  }

  @LocalBuilder
  rootTabBar(tab: string) {
    ConsoleRootTabBarItem({ store: this.store, tab: tab })
  }

  @Builder
  welcome(inTranscript: boolean = false) {
    Column({ space: 12 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.code_square')).fontSize(31).fontColor([this.store.accent()])
      }.width(60).height(60).borderRadius(18).backgroundColor(this.store.accentTint()).accessibilityLevel('no')
      Text(!this.store.isPaired || this.store.loading ? '会话接管控制台' : inTranscript ? '开始新会话' : '选择一个会话')
        .fontSize(this.store.isPaired && !this.store.loading ? 24 : 28).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text')).textAlign(TextAlign.Center)
      Text(this.store.loading ? '正在读取已配对的电脑…' : !this.store.isPaired ? '配对电脑后，可在此接管 pi / codex / agy 任意 CLI 会话。' :
        this.store.session.noSession || (this.store.session.reachable ? '输入你的目标，或添加文件作为上下文。' : '电脑重新连接后即可发送消息。'))
        .fontSize(15).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(23)
        .constraintSize({ maxWidth: 320 })
      if (!this.store.loading && !this.store.isPaired) {
        Row({ space: 10 }) {
          Button('连接电脑').consoleChatAction().height(46).padding({ left: 24, right: 24 })
            .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground()).onClick(() => { this.store.openComputers(); })
          Button('返回信息流').consoleChatAction().height(46).padding({ left: 20, right: 20 })
            .onClick(() => { this.store.exitTakeoverConsole(); })
        }
      } else if (!this.store.loading && this.store.session.noSession && !this.store.dockedSessions()) {
        Button('打开会话列表').consoleChatAction().height(44).padding({ left: 18, right: 18 })
          .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground()).onClick(() => { this.store.setDrawer(true); })
      }
    }.width('100%').padding({ top: inTranscript && this.store.windowHeight >= SHORT_WINDOW_HEIGHT ? 36 : 8,
      bottom: inTranscript && this.store.windowHeight >= SHORT_WINDOW_HEIGHT ? 24 : 8, left: 16, right: 16 })
      .layoutWeight(inTranscript ? 0 : 1).justifyContent(FlexAlign.Center)
  }

  @Builder
  sessionDrawer() {
    SessionSidebar({ store: this.store })
  }

  @Builder
  sessionPaneHandle() {
    Stack() {
      Rect().width(4).height(44).radius(2)
        .fill(this.store.sessionPaneDragging ? this.store.accent() : $r('app.color.pigo_muted'))
    }.id('session-pane-resize').width(20).height('100%').offset({ x: this.store.sessionPaneWidth() - 10 })
      .accessibilityText('左右拖动调整任务侧边栏宽度')
      .gesture(PanGesture({ direction: PanDirection.Horizontal })
        .onActionStart(() => {
          this.store.sessionPaneDragStart = this.store.sessionPaneWidth();
          this.store.sessionPaneDragging = true;
        })
        .onActionUpdate((event: GestureEvent) => {
          this.store.preferredSessionPaneWidth = this.store.sessionPaneWidth(this.store.sessionPaneDragStart + event.offsetX);
        })
        .onActionEnd(() => { this.store.sessionPaneDragging = false; })
        .onActionCancel(() => { this.store.sessionPaneDragging = false; }))
      .onDisAppear(() => { this.store.sessionPaneDragging = false; })
  }

  @Builder
  statusNotice() {
    Row({ space: 8 }) {
      Text(this.store.session.status).fontColor($r('app.color.pigo_warning')).fontSize(13).layoutWeight(1)
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([$r('app.color.pigo_warning')])
      }.width(30).height(30).padding(0).borderRadius(8).backgroundColor(Color.Transparent)
        .accessibilityText('关闭提示').onClick(() => { this.store.session.status = ''; })
    }.width('100%').padding({ left: 12, right: 6, top: 8, bottom: 8 })
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId, true))
  }

  @Builder
  textPreviewMarkdown(preview: ReceivedFilePreview) {
    if (preview.text !== undefined) {
      this.richChatText(preview.text, preview.workspaceRoot ?? '', preview.workspacePath ?? '')
    }
  }

  @Builder
  tableReaderMarkdown(source: string, cwd: string, documentPath: string) {
    this.richChatText(source, cwd, documentPath, false)
  }

  @Builder
  mainNavigation() {
    Navigation() {
      Stack({ alignContent: Alignment.Bottom }) {
        if (!this.store.loading && this.store.showMine) {
          Column() {
            this.mineView()
          }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
            .transition(subPageTransition(this.store.themeMotionEnabled))
        } else {
          Tabs({ barPosition: BarPosition.End, index: this.store.activeTabIndex() }) {
            ForEach(this.store.rootTabs(), (tab: string) => {
              TabContent() {
                Column() {
                  if (this.store.loading) {
                    this.welcome()
                  } else if (!this.store.isPaired) {
                    this.welcome()
                  } else if (tab === 'inbox') {
                    this.inboxView()
                  } else if (tab === 'actions') {
                    this.actionsView()
                  } else {
                    this.chat()
                  }
                }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
              }.tabBar(this.rootTabBar(tab))
            }, (tab: string) => tab)
          }
          .width('100%').height('100%')
          .vertical(false).scrollable(false).animationDuration(0)
          .barOverlap(true)
          .barHeight(this.store.showRootBottomTabs() ? this.store.bottomTabsHeight() : 0)
          .barBackgroundColor(Color.Transparent)
          .attributeModifier(immersiveFloatingTabs(this.store.showRootBottomTabs(), this.store.bottomPad() + 8, this.store.darkMode))
          .onContentWillChange((_from: number, to: number): boolean => {
            const tab = this.store.rootTabs()[to];
            return !!tab && this.store.selectRootTab(tab);
          })
          .onTabBarClick((index: number) => {
            const tab = this.store.rootTabs()[index];
            if (tab && tab === this.store.activeTab) this.store.selectRootTab(tab);
          })
        }
        if (!this.store.loading && this.store.session.status) {
          Column() {
            this.statusNotice()
          }.width('100%').padding({
            left: 16,
            right: 16,
            bottom: (this.store.showRootBottomTabs() ? this.store.bottomTabsHeight() + 14 : 0) + this.store.bottomPad() + 8
          }).hitTestBehavior(HitTestMode.Transparent)
        }
      }.width('100%').height('100%')
    }.width('100%').height('100%').constraintSize({ maxWidth: (this.store.showMine && this.store.minePage !== 'automation') || this.store.session.showSettings ? 600 : 840 })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
      .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
      .title({ builder: this.pageHeader, height: this.store.headerHeight() + this.store.statusBarHeight + 20 }, {
        backgroundColor: Color.Transparent,
        barStyle: BarStyle.STACK
      })
      .hideTitleBar(this.store.loading || (!this.store.isPaired && !this.store.showMine))
  }

  @Builder
  scheduleOverlay() {
    ScheduleOverlay({
      store: this.store,
      resultMarkdown: (text: string, cwd: string): void => {
        this.richChatText(text, cwd)
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Row() {
        Blank().width(this.store.dockedSessions() ? this.store.sessionPaneWidth() : 0)
        Stack({ alignContent: Alignment.Bottom }) {
          ThemeBackdrop({
            themeId: this.store.themeId,
            darkMode: this.store.darkMode,
            dimmed: this.store.sakuraConversationFocus(),
            visible: this.store.visible,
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
          this.mainNavigation()
          if (this.store.sakuraGirlInteractive()) {
            Row() {
              SakuraGirlHitZone({
                bottomInset: this.store.session.noSession ? this.store.bottomContentClearance() : this.store.chatBottomClearance(),
                tap: (): void => this.store.toolCmd.tapSakuraGirl()
              })
            }.width('100%').justifyContent(FlexAlign.End).hitTestBehavior(HitTestMode.Transparent)
          }
        }.height('100%').layoutWeight(1)
          .onTouch((event: TouchEvent) => { this.store.toolCmd.observeThemeTap(event); })
          .onGestureJudgeBegin(() => this.store.dockedSessions() || this.store.showSessions || this.store.voiceComposer.holding() || this.store.voiceComposer.state.recording ||
            this.store.voiceComposer.state.voicePreparing || this.store.voiceComposer.state.voiceFinishing || !this.store.isPaired ||
            this.store.session.showSettings || this.store.showMine
            ? GestureJudgeResult.REJECT : GestureJudgeResult.CONTINUE)
          .gesture(PanGesture({ direction: PanDirection.Horizontal }).onActionEnd((event: GestureEvent) => { this.store.swipeDrawer(event); }))
      }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
        .clip(true)
        .accessibilityLevel(this.store.drawerOpen() || this.store.scheduleController.state.schedulePage ? 'no-hide-descendants' : 'auto')
      if (this.store.drawerOpen()) {
        Button({ type: ButtonType.Normal }).width('100%').height('100%').padding(0)
          .backgroundColor(this.store.darkMode ? '#52000000' : '#2E0F1722').borderRadius(0)
          .accessibilityText('关闭会话列表').onClick(() => { this.store.setDrawer(false); })
          .gesture(PanGesture({ direction: PanDirection.Horizontal }).onActionEnd((event: GestureEvent) => { this.store.swipeDrawer(event); }))
          .transition(modalFadeTransition())
      }
      if (this.store.dockedSessions()) {
        this.sessionDrawer()
      } else if (this.store.drawerOpen()) {
        Column() {
          this.sessionDrawer()
        }.height('100%').transition(drawerSlideTransition(this.store.themeMotionEnabled))
      }
      if (this.store.dockedSessions()) this.sessionPaneHandle()
      if (this.store.voiceComposer.state.recording || this.store.voiceComposer.state.voicePreparing || (this.store.voiceComposer.state.voiceFinishing && !this.store.voiceComposer.state.voiceCancelling) || this.store.voiceComposer.state.voiceHint) {
        VoiceFeedbackOverlay({ state: this.store.voiceComposer.state, darkMode: this.store.darkMode })
      }
      if (this.store.scheduleController.state.schedulePage) this.scheduleOverlay()
      if (this.store.fileController.state.editingPath) {
        Stack({ alignContent: Alignment.Top }) {
          WorkspaceFileEditor({
            editingPath: this.store.fileController.state.editingPath,
            fileText: this.store.fileController.state.fileText,
            fileOriginal: this.store.fileController.state.fileOriginal,
            busy: this.store.session.busy,
            reachable: this.store.session.reachable,
            editorNotice: this.store.fileController.state.editorNotice,
            darkMode: this.store.darkMode,
            headerHeight: this.store.headerHeight(),
            statusBarHeight: this.store.statusBarHeight,
            bottomPad: this.store.bottomPad(),
            accent: this.store.accent(),
            accentForeground: this.store.accentForeground(),
            back: (): void => this.store.fileController.returnToFilePreview(true),
            showPreview: (): void => this.store.fileController.previewDraft(),
            changeText: (text: string): void => { this.store.fileController.state.fileText = text; },
            saveFile: (): Promise<void> => this.store.fileController.saveFile()
          })
        }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
      }
      if (this.store.fileController.state.textFilePreview) {
        Stack({ alignContent: Alignment.Top }) {
          TextFilePreviewPage({
            preview: this.store.fileController.state.textFilePreview,
            busy: this.store.session.busy,
            savingPreview: this.store.fileController.state.savingPreview,
            canEdit: !this.store.fileController.state.editingPath,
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
            editPreview: (preview: ReceivedFilePreview): void => this.store.fileController.editPreview(preview),
            savePreviewLocally: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.savePreviewLocally(preview),
            reopenSystemPreview: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.reopenSystemPreview(preview),
            imagePreviewError: (preview: ReceivedFilePreview): Promise<void> => this.store.fileController.imagePreviewError(preview),
            changePreviewPage: (forward: boolean): void => this.store.fileController.changePreviewPage(forward),
            markdownBody: (preview: ReceivedFilePreview): void => this.textPreviewMarkdown(preview)
          })
        }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
      }
      if (this.store.fileController.state.markdownTableReader) {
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
      if (this.store.sessionActions.creation.showNewSession) {
        NewSessionDialog({
          openingSession: this.store.session.openingSession,
          busy: this.store.session.busy,
          reachable: this.store.session.reachable,
          newSessionFixedWorkspace: this.store.sessionActions.creation.newSessionFixedWorkspace,
          projects: this.store.projects,
          workspaces: this.store.workspaces,
          newSessionCwd: this.store.sessionActions.creation.newSessionCwd,
          canCreateWorkspace: this.store.canCreateWorkspace,
          canRecallWorkspace: this.store.canOpenWorkspaceRecall(),
          showWorkspaceRecall: this.store.showWorkspaceRecall,
          recallComputers: this.store.workbenchGroups(),
          recallComputerId: this.store.recallComputerId,
          recallWorkspaces: this.store.recallWorkspaces,
          recallLoading: this.store.recallLoading,
          recallError: this.store.recallError,
          openWorkspaceRecall: (): void => this.store.openWorkspaceRecall(),
          closeWorkspaceRecall: (): void => this.store.closeWorkspaceRecall(),
          selectRecallComputer: (id: string): void => { void this.store.loadWorkspaceRecall(id); },
          workspaceMode: this.store.sessionActions.creation.workspaceMode,
          newSpaceName: this.store.sessionActions.creation.newSpaceName,
          recalledWorkspace: this.store.sessionActions.creation.recalledWorkspace,
          selectMode: (mode: SessionWorkspaceMode): void => {
            this.store.sessionActions.creation.workspaceMode = mode;
            this.store.sessionActions.creation.newSessionError = '';
          },
          changeName: (name: string): void => {
            this.store.sessionActions.creation.newSpaceName = name;
            this.store.sessionActions.creation.newSessionError = '';
          },
          recallWorkspace: (workspace: WorkspaceRow): void => this.store.selectRecalledWorkspace(workspace),
          sessionLoading: this.store.sessionLoading,
          agents: this.store.agents,
          newSessionAgent: this.store.sessionActions.creation.newSessionAgent,
          newSessionError: this.store.sessionActions.creation.newSessionError,
          sessionCatalogFailed: this.store.sessionCatalogFailed,
          hostAvailable: this.store.hostAvailable,
          windowHeight: this.store.windowHeight,
          darkMode: this.store.darkMode,
          accent: this.store.accent(),
          accentForeground: this.store.accentForeground(),
          accentTint: this.store.accentTint(),
          canCreateSession: this.store.canCreateSession(),
          closeNewSession: (): void => this.store.closeNewSession(),
          selectWorkspace: (cwd: string): void => { this.store.sessionActions.creation.newSessionCwd = cwd; this.store.sessionActions.creation.newSessionError = ''; },
          refreshAgents: (): Promise<void> => this.store.loadSessions(),
          selectAgent: (agent: string): void => { this.store.sessionActions.creation.newSessionAgent = agent; this.store.sessionActions.creation.newSessionError = ''; },
          createSession: (): Promise<void> => this.store.sessionActions.createSession()
        })
      }
      if (this.store.actionTasks.state.postCommitBanner && this.store.activeTab !== 'actions' && !this.store.actionTasks.state.draftVisible) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(18).fontColor([this.store.accent()])
          Text(this.store.actionTasks.state.postCommitBanner)
            .fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).layoutWeight(1)
          Button('去查看 →', { type: ButtonType.Normal })
            .height(28).padding({ left: 10, right: 10 }).borderRadius(14)
            .fontSize(12).fontFamily($r('app.string.reading_font')).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accentForeground()).backgroundColor(this.store.accent())
            .onClick(() => {
              this.store.actionTasks.state.postCommitBanner = '';
              this.store.selectRootTab('actions');
            })
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(13).fontColor([$r('app.color.pigo_muted')])
          }.width(26).height(26).padding(0).backgroundColor(Color.Transparent)
            .onClick(() => { this.store.actionTasks.state.postCommitBanner = ''; })
        }.width('92%').padding({ left: 14, right: 10, top: 10, bottom: 10 })
          .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId, true))
          .margin({ top: this.store.statusBarHeight + this.store.headerHeight() + 8 })
          .transition(bannerTransition())
      }
      if (this.store.actionTasks.state.draftVisible) {
        ActionDraftOverlay({ store: this.store })
          .width('100%')
          .height('100%')
          .shadow(sheetTopShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(sheetSlideTransition(this.store.themeMotionEnabled))
      }
      if (this.store.activeDecisionCard) {
        DecisionOverlay({
          store: this.store,
          card: this.store.activeDecisionCard,
          close: (): void => { this.store.closeDecisionCard(); },
          submit: (replyText: string, sendNow: boolean): void => { this.store.submitDecision(replyText, sendNow); },
        })
          .width('100%')
          .height('100%')
          .shadow(pageEdgeShadow(this.store.darkMode))
          .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
          .transition(pagePushTransition(this.store.themeMotionEnabled))
      }
      if (this.store.runCenter.state.reviewedRun) {
        RunResultView({
          result: this.store.runCenter.state.reviewedRun, file: this.store.runCenter.state.reviewedFile, patch: this.store.runCenter.state.reviewPatch,
          loading: this.store.runCenter.state.reviewLoading, error: this.store.runCenter.state.reviewError,
          themeId: this.store.themeId, darkMode: this.store.darkMode, top: this.store.statusBarHeight, bottom: this.store.bottomPad(),
          back: (): void => this.store.runCenter.backFromRunResult(),
          openDiff: (file: RunFile): void => { void this.store.runCenter.openRunDiff(file); },
          openArtifact: (file: RunFile): void => { void this.store.runCenter.openRunArtifact(file); },
          loadScreenshot: (image: RunScreenshot): Promise<string> =>
            this.store.fileController.loadHistoryImage(this.store.runCenter.state.reviewedRun?.sessionId ?? '', image.messageId, 0, image.toolId),
          openScreenshot: (source: string, label: string): void => {
            this.store.runCenter.state.reviewedRun = undefined;
            this.store.fileController.showChatImage(source, label);
          },
          citeLine: (line: DiffLine): void => this.store.citeRunLine(line)
        })
      }
      if (this.store.shareController.showIncomingShare()) {
        Row() {
          IncomingShareBanner({
            incomingShare: this.store.appState.incomingShare,
            shareError: this.store.shareController.state.shareError,
            isPaired: this.store.isPaired,
            canAddShareToCurrent: this.store.canAddShareToCurrent(),
            sessionName: this.store.session.sessionName,
            project: this.store.session.project,
            shareTargetLocked: this.store.shareTargetLocked(),
            busy: this.store.session.busy,
            openingSession: this.store.session.openingSession,
            hasPendingSend: !!this.store.session.pendingSend,
            accent: this.store.accent(),
            accentForeground: this.store.accentForeground(),
            clearIncomingShare: (): void => this.store.shareController.clearIncomingShare(),
            chooseShareComputer: (): void => this.store.shareController.chooseShareComputer(),
            chooseShareSession: (): void => this.store.shareController.chooseShareSession(),
            addShareToDraft: (): void => this.store.shareController.addShareToDraft()
          })
        }.width('100%').justifyContent(FlexAlign.Center)
          .margin({ top: this.store.statusBarHeight + this.store.headerHeight() + 8 }).hitTestBehavior(HitTestMode.Transparent)
          .transition(bannerTransition())
      }
    }.width('100%').height('100%').padding({ left: this.store.leftInset, right: this.store.rightInset })
      .backgroundColor(this.store.themeCanvas())
      .clip(true)
      .bindSheet(this.store.toolCmd.state.showToolDetails, this.toolDetailsSheet(), {
        detents: ['65%', SheetSize.LARGE], dragBar: true, showClose: true,
        backgroundColor: hasImmersiveMaterial() ? undefined : $r('app.color.pigo_panel'),
        systemMaterial: immersiveSheetMaterial(),
        maskColor: '#52000000',
        onDisappear: () => { this.store.toolCmd.closeToolDetails(); }
      })
  }
}
