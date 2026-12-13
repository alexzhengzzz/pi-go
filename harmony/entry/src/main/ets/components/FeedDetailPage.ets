import { curves } from '@kit.ArkUI';
import { themeStyle } from '../Appearance';
import { ChatContent } from '../ChatContent';
import { ChatImage } from '../ChatImage';
import { glassCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { FeedCard, FeedCardAction } from '../model/PiGoTypes';
import { FeedSkeletonCard } from './FeedCardItem';
import {
  FeedChangeMetric,
  FeedChannelPalette,
  FeedSemanticColors,
  feedChannelLabel,
  feedChannelPalette,
  feedColors,
  feedCompactDate,
  feedExtractChange,
  feedGroupSurfaceBg,
  feedProviderLabel,
  feedReaderCanvas,
  feedReadTimeLabel,
  feedWorkspaceShortName,
  isFeedCardUnread
} from './FeedTokens';
import { headerSymbol } from './HeaderSymbol';

@ComponentV2
export struct FeedDetailPage {
  @Param @Require store: PiGoPageStore;
  private readonly bodyScroller: Scroller = new Scroller();
  @Local private stickyTitle: boolean = false;
  @Local private readProgress: number = 0;
  @Local private copiedRecently: boolean = false;
  @Local private starPop: boolean = false;
  private viewportHeight: number = 0;
  private contentHeight: number = 0;
  private copyTimer: number = -1;
  private starPopTimer: number = -1;

  aboutToDisappear(): void {
    if (this.copyTimer !== -1) {
      clearTimeout(this.copyTimer);
      this.copyTimer = -1;
    }
    if (this.starPopTimer !== -1) {
      clearTimeout(this.starPopTimer);
      this.starPopTimer = -1;
    }
  }

  private colors(): FeedSemanticColors {
    return feedColors(this.store.darkMode);
  }

  private channelPalette(card: FeedCard): FeedChannelPalette {
    return feedChannelPalette(card.channel, this.store.darkMode);
  }

  private readerBg(): string {
    return feedReaderCanvas(this.store.themeId, this.store.darkMode);
  }

  private detailMenu(card: FeedCard): MenuElement[] {
    const items: MenuElement[] = [];
    if (card.session_ref && card.session_ref.session_id) {
      items.push({
        value: '接管此会话',
        action: () => {
          this.store.enterTakeoverConsole(card.session_ref, false, this.store.feed.cardOwner(card.id));
        }
      });
    }
    items.push({
      value: '复制摘要',
      action: () => {
        void this.store.copyText(`${card.title}\n${card.summary}`);
      }
    });
    items.push({
      value: '复制全文',
      action: () => {
        void this.store.copyText(`${card.title}\n\n${card.markdown || card.summary}`);
      }
    });
    items.push({
      value: isFeedCardUnread(card) ? '标为已读' : '标为未读',
      action: () => {
        void this.store.feed.markRead(card.id, isFeedCardUnread(card), true);
      }
    });
    items.push({
      value: '删除卡片',
      action: () => {
        this.store.feed.deleteCard(card, true);
      }
    });
    return items;
  }

  private shouldShowSummary(card: FeedCard): boolean {
    if (!card.summary || card.summary === card.title) return false;
    const body = (card.markdown ?? '').trim();
    if (!body) return false;
    if (card.summary.length > 180) return false;
    const normSummary = card.summary.replace(/\s+/g, '');
    const normBody = body.replace(/[#*_`>~\-\s]/g, '');
    if (normSummary.length >= 12 && normBody.startsWith(normSummary.slice(0, Math.min(20, normSummary.length)))) {
      return false;
    }
    return true;
  }

  private editorialByline(card: FeedCard): string {
    const parts: string[] = [
      card.channel === 'agent' ? feedProviderLabel(card) : feedChannelLabel(card.channel)
    ];
    const time = feedCompactDate(card.updated_at ?? card.created_at);
    if (time) parts.push(time);
    const readTime = feedReadTimeLabel(card);
    if (readTime) parts.push(readTime);
    return parts.join(' · ');
  }

  private changeMetric(card: FeedCard): FeedChangeMetric {
    return feedExtractChange(card);
  }

  private updateScrollMetrics(): void {
    const offset = this.bodyScroller.currentOffset();
    const y = offset ? Math.max(0, offset.yOffset) : 0;
    const nextSticky = y >= 68;
    if (nextSticky !== this.stickyTitle) this.stickyTitle = nextSticky;
    const scrollable = Math.max(0, this.contentHeight - this.viewportHeight);
    if (scrollable > 36) {
      this.readProgress = Math.max(0, Math.min(1, y / scrollable));
    } else {
      this.readProgress = 0;
    }
  }

  private triggerCopy(card: FeedCard): void {
    void this.store.copyText(`${card.title}\n\n${card.markdown || card.summary}`);
    this.copiedRecently = true;
    if (this.copyTimer !== -1) clearTimeout(this.copyTimer);
    this.copyTimer = setTimeout(() => {
      this.copyTimer = -1;
      this.copiedRecently = false;
    }, 1500);
  }

  private triggerStar(card: FeedCard): void {
    if (this.store.themeMotionEnabled) {
      this.starPop = true;
      if (this.starPopTimer !== -1) clearTimeout(this.starPopTimer);
      this.starPopTimer = setTimeout(() => {
        this.starPopTimer = -1;
        this.starPop = false;
      }, 220);
    }
    void this.store.feed.toggleStar(card);
  }

  private actionNoticeIcon(): Resource {
    const status = this.store.feed.state.actionStatus;
    if (status === 'completed' || status === 'queued') return $r('sys.symbol.checkmark_circle_fill');
    if (status === 'error') return $r('sys.symbol.exclamationmark_circle');
    return $r('sys.symbol.wand_and_stars');
  }

  private actionNoticeColor(card: FeedCard): ResourceColor {
    const status = this.store.feed.state.actionStatus;
    if (status === 'completed' || status === 'queued') return this.colors().down;
    if (status === 'error') return this.colors().urgent;
    return this.channelPalette(card).main;
  }

  private bottomClearance(card: FeedCard): number {
    const hasActions = card.actions && card.actions.length > 0;
    return this.store.bottomPad() + (hasActions ? 124 : 82);
  }

  @Builder
  detailHeader(card: FeedCard) {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 20)
        }
        .id('feed-detail-back')
        .width(40).height(40).padding(0).borderRadius(12)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
        .accessibilityText('返回信息流')
        .onClick(() => { this.store.feed.closeDetail(); })

        Text(this.stickyTitle ? card.title : '')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .opacity(this.stickyTitle ? 1 : 0)
          .animation(this.store.themeMotionEnabled ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(card.starred ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(18)
            .fontColor([card.starred ? this.colors().star : $r('app.color.pigo_muted')])
            .scale(this.starPop ? { x: 1.24, y: 1.24 } : { x: 1, y: 1 })
            .animation(this.store.themeMotionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.72) } : { duration: 0 })
            .accessibilityLevel('no')
        }
        .id('feed-detail-star')
        .width(40).height(40).padding(0).borderRadius(12)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
        .accessibilityText(card.starred ? '取消收藏' : '收藏')
        .onClick(() => { this.triggerStar(card); })

        Button({ type: ButtonType.Normal }) {
          Stack() {
            Image($r('app.media.ic_more')).width(19).height(19).fillColor($r('app.color.pigo_muted'))
          }.width('100%').height('100%').accessibilityLevel('no-hide-descendants')
        }
        .id('feed-detail-more')
        .width(40).height(40).padding(0).borderRadius(12)
        .backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
        .accessibilityText('更多操作')
        .bindMenu(this.detailMenu(card))
      }
      .width('100%')
      .padding({
        left: 12,
        right: 12,
        top: this.store.statusBarHeight + 6,
        bottom: 6
      })

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(this.stickyTitle ? this.colors().hairline : Color.Transparent)
        Row()
          .width(`${Math.round(this.readProgress * 100)}%`)
          .height(1.5)
          .backgroundColor(this.colors().unreadPip)
          .opacity(this.readProgress > 0.02 ? 0.78 : 0)
      }
      .width('100%')
      .height(1.5)
    }
    .width('100%')
    .backgroundColor(this.readerBg())
  }

  @Builder
  sessionTakeoverCard(card: FeedCard) {
    if (card.session_ref && card.session_ref.session_id) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.computer'))
          .fontSize(15)
          .fontColor([$r('app.color.pigo_muted')])
          .accessibilityLevel('no')

        Text(`关联会话 · ${feedProviderLabel(card)} / ${feedWorkspaceShortName(card.session_ref.workspace) || card.session_ref.session_id}`)
          .fontSize(12.5)
          .fontColor($r('app.color.pigo_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Row({ space: 3 }) {
          Text('接管会话')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text'))
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([$r('app.color.pigo_muted')])
            .accessibilityLevel('no')
        }
      }
      .id('feed-detail-takeover-card')
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius(12)
      .backgroundColor(feedGroupSurfaceBg(this.store.themeId, this.store.darkMode))
      .border({ width: 1, radius: 12, color: this.colors().groupBorder })
      .accessibilityText('接管此电脑会话')
      .onClick(() => {
        this.store.enterTakeoverConsole(card.session_ref, false, this.store.feed.cardOwner(card.id));
      })
    }
  }

  @Builder
  floatingBottomBar(card: FeedCard) {
    Column({ space: 8 }) {
      if (this.store.feed.state.actionNotice) {
        Row({ space: 8 }) {
          SymbolGlyph(this.actionNoticeIcon())
            .fontSize(15)
            .fontColor([this.actionNoticeColor(card)])
            .accessibilityLevel('no')
          Text(this.store.feed.state.actionNotice)
            .fontSize(12)
            .fontColor($r('app.color.pigo_text'))
            .lineHeight(17)
            .layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor([$r('app.color.pigo_muted')]).accessibilityLevel('no')
          }
          .width(28).height(28).padding(0).backgroundColor(Color.Transparent)
          .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
          .accessibilityText('关闭提示')
          .onClick(() => { this.store.feed.clearActionNotice(); })
        }
        .width('100%')
        .constraintSize({ maxWidth: 440 })
        .padding({ left: 12, right: 6, top: 7, bottom: 7 })
        .attributeModifier(glassCardSurface(this.store.darkMode, 14, true))
      }

      if (card.actions && card.actions.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(card.actions, (action: FeedCardAction) => {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 5 }) {
                  if (this.store.feed.state.runningActionId === action.id) {
                    LoadingProgress().width(13).height(13).color($r('app.color.pigo_text'))
                  } else if (this.store.feed.state.lastActionId === action.id &&
                    (this.store.feed.state.actionStatus === 'completed' || this.store.feed.state.actionStatus === 'queued')) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(12)
                      .fontColor([this.colors().down])
                      .accessibilityLevel('no')
                  } else {
                    SymbolGlyph($r('sys.symbol.wand_and_stars'))
                      .fontSize(12)
                      .fontColor([$r('app.color.pigo_muted')])
                      .accessibilityLevel('no')
                  }
                  Text(action.label)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.pigo_text'))
                }.padding({ left: 13, right: 13 })
              }
              .id(`feed-action-${action.id}`)
              .height(34).padding(0).borderRadius(17)
              .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
              .backgroundColor(this.colors().capsuleBg)
              .backdropBlur(24)
              .border({ width: 1, radius: 17, color: this.colors().capsuleBorder })
              .opacity(this.store.feed.state.runningActionId && this.store.feed.state.runningActionId !== action.id ? 0.5 : 1)
              .enabled(!this.store.feed.state.runningActionId)
              .onClick(() => { void this.store.feed.triggerAction(card, action); })
            }, (action: FeedCardAction): string => `${card.id}:${action.id}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      }

      Row({ space: 2 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph(this.store.feed.state.speakingCardId === card.id ? $r('sys.symbol.pause_fill') : $r('sys.symbol.speaker_wave_2_fill'))
              .fontSize(14.5)
              .fontColor([this.store.feed.state.speakingCardId === card.id ? this.colors().unreadPip : $r('app.color.pigo_muted')])
              .accessibilityLevel('no')
            Text(this.store.feed.state.speakingCardId === card.id ? '停止' : '朗读')
              .fontSize(12.5)
              .fontWeight(this.store.feed.state.speakingCardId === card.id ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.store.feed.state.speakingCardId === card.id ? this.colors().unreadPip : $r('app.color.pigo_text'))
          }.padding({ left: 14, right: 14 })
        }
        .id('feed-detail-tts')
        .height(38)
        .padding(0)
        .borderRadius(19)
        .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
        .backgroundColor(this.store.feed.state.speakingCardId === card.id ? this.colors().tabActiveBg : Color.Transparent)
        .onClick(() => { this.store.feed.toggleSpeech(card); })

        Blank().width(1).height(14).backgroundColor(this.colors().hairline)

        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            if (this.copiedRecently) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(14)
                .fontColor([this.colors().down])
                .accessibilityLevel('no')
            } else {
              Image($r('app.media.ic_copy')).width(13.5).height(13.5).fillColor($r('app.color.pigo_muted'))
            }
            Text(this.copiedRecently ? '已复制' : '复制')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.copiedRecently ? this.colors().down : $r('app.color.pigo_text'))
          }.padding({ left: 14, right: 14 })
        }
        .id('feed-detail-copy')
        .height(38)
        .padding(0)
        .borderRadius(19)
        .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
        .backgroundColor(Color.Transparent)
        .onClick(() => { this.triggerCopy(card); })
      }
      .padding({ left: 4, right: 4, top: 2, bottom: 2 })
      .borderRadius(22)
      .backgroundColor(this.colors().capsuleBg)
      .backdropBlur(28)
      .border({ width: 1, radius: 22, color: this.colors().capsuleBorder })
      .shadow({ radius: 16, offsetY: 4, color: this.colors().capsuleShadow })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({
      left: 16,
      right: 16,
      bottom: this.store.bottomPad() + 10
    })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    if (this.store.feed.state.activeCard) {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          this.detailHeader(this.store.feed.state.activeCard)

          Scroll(this.bodyScroller) {
            Column({ space: 18 }) {
              Column({ space: 10 }) {
                Row({ space: 6 }) {
                  if (this.store.feed.state.activeCard.priority === 'live_view' ||
                    this.store.feed.state.activeCard.priority === 'urgent') {
                    Blank()
                      .width(6)
                      .height(6)
                      .borderRadius(3)
                      .backgroundColor(this.store.feed.state.activeCard.priority === 'live_view'
                        ? this.colors().up
                        : this.colors().urgent)
                    Text(this.store.feed.state.activeCard.priority === 'live_view' ? '实况' : '紧急')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.store.feed.state.activeCard.priority === 'live_view'
                        ? this.colors().up
                        : this.colors().urgent)
                    Text('·')
                      .fontSize(12)
                      .fontColor($r('app.color.pigo_muted'))
                  }

                  Text(this.editorialByline(this.store.feed.state.activeCard))
                    .fontSize(12)
                    .fontFeature('"tnum" 1')
                    .fontColor($r('app.color.pigo_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (this.changeMetric(this.store.feed.state.activeCard).text) {
                    Text(this.changeMetric(this.store.feed.state.activeCard).text)
                      .fontSize(13)
                      .fontWeight(FontWeight.Bold)
                      .fontFeature('"tnum" 1')
                      .fontColor(this.changeMetric(this.store.feed.state.activeCard).direction === 'down'
                        ? this.colors().down
                        : this.colors().up)
                  }
                }.width('100%')

                Text(this.store.feed.state.activeCard.title)
                  .fontSize(22.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.pigo_text'))
                  .lineHeight(32)
                  .wordBreak(WordBreak.BREAK_WORD)
                  .width('100%')

                if (this.shouldShowSummary(this.store.feed.state.activeCard)) {
                  Column() {
                    Text(this.store.feed.state.activeCard.summary)
                      .fontSize(14)
                      .fontColor(this.colors().unreadSummary)
                      .lineHeight(22)
                      .width('100%')
                  }
                  .width('100%')
                  .padding({ left: 12, top: 2, bottom: 2 })
                  .border({ width: { left: 2 }, color: this.colors().editorialRule })
                }
              }.width('100%').alignItems(HorizontalAlign.Start)

              Blank()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.colors().hairline)

              if (this.store.feed.state.detailError) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                    .fontSize(14)
                    .fontColor([$r('app.color.pigo_warning')])
                    .accessibilityLevel('no')
                  Text(this.store.feed.state.detailError)
                    .fontSize(12.5)
                    .fontColor($r('app.color.pigo_warning'))
                    .layoutWeight(1)
                }.width('100%')
              }

              if (this.store.feed.state.activeCard.image_urls && this.store.feed.state.activeCard.image_urls.length > 0) {
                Column({ space: 12 }) {
                  ForEach(this.store.feed.state.activeCard.image_urls, (url: string, index: number) => {
                    ChatImage({
                      label: this.store.feed.state.activeCard!.image_urls!.length === 1 ? '图片' : `图片 ${index + 1}`,
                      remoteUrl: /^https?:\/\//i.test(url) ? url : '',
                      load: (): Promise<string> => this.store.feed.loadCardImage(this.store.feed.state.activeCard!.id, index, url),
                      open: (source: string, label: string): void => { this.store.fileController.showChatImage(source, label); }
                    })
                  }, (url: string, index: number): string => `${this.store.feed.state.activeCard!.id}:img:${index}:${url}`)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }

              if (this.store.feed.state.showDetailSkeleton && !this.store.feed.state.activeCard.markdown) {
                FeedSkeletonCard({
                  darkMode: this.store.darkMode,
                  themeId: this.store.themeId,
                  motionEnabled: this.store.themeMotionEnabled
                })
              } else {
                Column() {
                  ChatContent({
                    text: this.store.feed.state.activeCard.markdown || this.store.feed.state.activeCard.summary || this.store.feed.state.activeCard.title,
                    accent: this.channelPalette(this.store.feed.state.activeCard).main,
                    codeBg: this.store.palette().codeBg,
                    codeBorder: this.store.palette().codeBorder,
                    codeHeaderBg: this.store.palette().codeHeaderBg,
                    codeRadius: themeStyle(this.store.themeId).codeRadius,
                    allowLandscape: true,
                    loadImage: (target: string): Promise<string> => this.store.fileController.loadMarkdownImage(
                      target, this.store.feed.state.activeCard?.session_ref?.workspace ?? '', ''
                    ),
                    openImage: (source: string, label: string): void => { this.store.fileController.showChatImage(source, label); },
                    openLink: (target: string): void => {
                      void this.store.fileController.openMarkdownLink(
                        target, this.store.feed.state.activeCard?.session_ref?.workspace ?? '', ''
                      );
                    },
                    openLandscape: (source: string): void => {
                      this.store.fileController.openMarkdownTableReader(
                        source, this.store.feed.state.activeCard?.session_ref?.workspace ?? '', ''
                      );
                    },
                    copyCode: (value: string): void => { void this.store.copyText(value); }
                  })
                }
                .width('100%')
              }

              if (this.store.feed.state.activeCard.tags && this.store.feed.state.activeCard.tags.length > 0) {
                Text(this.store.feed.state.activeCard.tags.slice(0, 5).map((tag: string): string => `#${tag}`).join('   '))
                  .fontSize(12)
                  .fontColor(this.colors().readMeta)
                  .lineHeight(18)
                  .width('100%')
                  .padding({ top: 4 })
              }

              this.sessionTakeoverCard(this.store.feed.state.activeCard)
            }
            .width('100%')
            .padding({
              left: 20,
              right: 20,
              top: 8,
              bottom: this.bottomClearance(this.store.feed.state.activeCard)
            })
            .alignItems(HorizontalAlign.Start)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const h = Number(newArea.height);
              if (h > 0) {
                this.contentHeight = h;
                this.updateScrollMetrics();
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const h = Number(newArea.height);
            if (h > 0) {
              this.viewportHeight = h;
              this.updateScrollMetrics();
            }
          })
          .onDidScroll(() => {
            this.updateScrollMetrics();
          })
        }
        .width('100%')
        .height('100%')

        this.floatingBottomBar(this.store.feed.state.activeCard)
      }
      .id('feed-detail-page')
      .width('100%')
      .height('100%')
      .backgroundColor(this.readerBg())
      .constraintSize({ maxWidth: 720 })
    }
  }
}
