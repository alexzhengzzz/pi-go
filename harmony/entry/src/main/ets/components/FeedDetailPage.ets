import { curves } from '@kit.ArkUI';
import { canvasFadeStops, themeStyle } from '../Appearance';
import { ChatContent } from '../ChatContent';
import { ChatImage } from '../ChatImage';
import { glassCardSurface, immersiveSurface, themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { FeedCard, FeedCardAction } from '../model/PiGoTypes';
import { FeedSkeletonCard } from './FeedCardItem';
import {
  FeedChannelPalette,
  feedChannelLabel,
  feedChannelPalette,
  feedChannelSymbol,
  feedColors,
  feedExtractChange,
  feedFullTime,
  feedProviderLabel,
  feedRadii,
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

  private channelPalette(card: FeedCard): FeedChannelPalette {
    return feedChannelPalette(card.channel, this.store.darkMode);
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
    if (card.summary.length > 160) return false;
    const normSummary = card.summary.replace(/\s+/g, '');
    const normBody = body.replace(/[#*_`>~\-\s]/g, '');
    if (normSummary.length >= 12 && normBody.startsWith(normSummary.slice(0, Math.min(20, normSummary.length)))) {
      return false;
    }
    return true;
  }

  private updateScrollMetrics(): void {
    const offset = this.bodyScroller.currentOffset();
    const y = offset ? Math.max(0, offset.yOffset) : 0;
    const nextSticky = y >= 54;
    if (nextSticky !== this.stickyTitle) this.stickyTitle = nextSticky;
    const scrollable = Math.max(0, this.contentHeight - this.viewportHeight);
    if (scrollable > 24) {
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
    const colors = feedColors(this.store.darkMode);
    if (status === 'completed' || status === 'queued') return colors.down;
    if (status === 'error') return colors.urgent;
    return this.channelPalette(card).main;
  }

  @Builder
  detailHeader(card: FeedCard) {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          headerSymbol($r('sys.symbol.chevron_left'), $r('app.color.pigo_text'), 21)
        }
        .id('feed-detail-back')
        .width(44).height(44).padding(0).borderRadius(22)
        .backgroundColor(Color.Transparent)
        .attributeModifier(immersiveSurface(this.store.darkMode))
        .accessibilityText('返回信息流')
        .onClick(() => { this.store.feed.closeDetail(); })

        Column({ space: 2 }) {
          Text(this.stickyTitle ? card.title : feedChannelLabel(card.channel))
            .fontSize(this.stickyTitle ? 15.5 : 17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.pigo_text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.stickyTitle
            ? `${feedChannelLabel(card.channel)} · ${feedFullTime(card.updated_at ?? card.created_at)}`
            : feedFullTime(card.updated_at ?? card.created_at))
            .fontSize(11)
            .fontFeature('"tnum" 1')
            .fontColor($r('app.color.pigo_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .animation(this.store.themeMotionEnabled ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(card.starred ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(19)
            .fontColor([card.starred ? feedColors(this.store.darkMode).star : $r('app.color.pigo_text')])
            .scale(this.starPop ? { x: 1.26, y: 1.26 } : { x: 1, y: 1 })
            .animation(this.store.themeMotionEnabled ? { curve: curves.responsiveSpringMotion(0.28, 0.72) } : { duration: 0 })
            .accessibilityLevel('no')
        }
        .id('feed-detail-star')
        .width(44).height(44).padding(0).borderRadius(22)
        .backgroundColor(Color.Transparent)
        .attributeModifier(immersiveSurface(this.store.darkMode))
        .accessibilityText(card.starred ? '取消收藏' : '收藏')
        .onClick(() => { this.triggerStar(card); })

        Button({ type: ButtonType.Normal }) {
          Stack() {
            Image($r('app.media.ic_more')).width(20).height(20).fillColor($r('app.color.pigo_text'))
          }.width('100%').height('100%').accessibilityLevel('no-hide-descendants')
        }
        .id('feed-detail-more')
        .width(44).height(44).padding(0).borderRadius(22)
        .backgroundColor(Color.Transparent)
        .attributeModifier(immersiveSurface(this.store.darkMode))
        .accessibilityText('更多操作')
        .bindMenu(this.detailMenu(card))
      }
      .width('100%')
      .padding({
        left: 14,
        right: 14,
        top: this.store.statusBarHeight + 8,
        bottom: 9
      })

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(1.5)
          .backgroundColor(this.readProgress > 0.01 ? feedColors(this.store.darkMode).hairline : Color.Transparent)
        Row()
          .width(`${Math.round(this.readProgress * 100)}%`)
          .height(2)
          .backgroundColor(this.channelPalette(card).main)
          .opacity(this.readProgress > 0.01 ? 0.95 : 0)
      }
      .width('100%')
      .height(2)
    }
    .width('100%')
    .linearGradient({
      direction: GradientDirection.Bottom,
      colors: canvasFadeStops(this.store.themeCanvas())
    })
  }

  @Builder
  sessionTakeoverCard(card: FeedCard) {
    if (card.session_ref && card.session_ref.session_id) {
      Row({ space: 10 }) {
        Column() {
          Text(feedProviderLabel(card))
            .fontSize(9.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.channelPalette(card).main)
        }
        .width(44)
        .height(34)
        .borderRadius(feedRadii(this.store.themeId).inner)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.channelPalette(card).soft)
        .border({ width: 0.5, radius: feedRadii(this.store.themeId).inner, color: this.channelPalette(card).border })

        Column({ space: 2 }) {
          Text('关联电脑会话')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.pigo_text'))
          Text(feedWorkspaceShortName(card.session_ref.workspace) || card.session_ref.session_id)
            .fontSize(11.5)
            .fontColor($r('app.color.pigo_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)

        Row({ space: 3 }) {
          Text('接管')
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.channelPalette(card).main)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.channelPalette(card).main])
            .accessibilityLevel('no')
        }
      }
      .id('feed-detail-takeover-card')
      .width('100%')
      .padding({ left: 12, right: 14, top: 10, bottom: 10 })
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
      .accessibilityText('接管此电脑会话')
      .onClick(() => {
        this.store.enterTakeoverConsole(card.session_ref, false, this.store.feed.cardOwner(card.id));
      })
    }
  }

  @Builder
  bottomToolbar(card: FeedCard) {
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
        .padding({ left: 12, right: 6, top: 7, bottom: 7 })
        .attributeModifier(glassCardSurface(this.store.darkMode, 14, true))
      }

      if (card.actions && card.actions.length > 0) {
        Column({ space: 6 }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(11)
              .fontColor([this.channelPalette(card).main])
              .accessibilityLevel('no')
            Text('电脑端快捷动作 · 基于当前卡片上下文')
              .fontSize(11)
              .fontColor($r('app.color.pigo_muted'))
          }.width('100%').padding({ left: 2 })

          Scroll() {
            Row({ space: 8 }) {
              ForEach(card.actions, (action: FeedCardAction) => {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: 6 }) {
                    if (this.store.feed.state.runningActionId === action.id) {
                      LoadingProgress().width(14).height(14).color(this.channelPalette(card).onMain)
                    } else if (this.store.feed.state.lastActionId === action.id &&
                      (this.store.feed.state.actionStatus === 'completed' || this.store.feed.state.actionStatus === 'queued')) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(13)
                        .fontColor([this.channelPalette(card).onMain])
                        .accessibilityLevel('no')
                    } else {
                      SymbolGlyph($r('sys.symbol.wand_and_stars'))
                        .fontSize(13)
                        .fontColor([this.channelPalette(card).onMain])
                        .accessibilityLevel('no')
                    }
                    Text(action.label)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.channelPalette(card).onMain)
                  }.padding({ left: 14, right: 14 })
                }
                .id(`feed-action-${action.id}`)
                .height(40).padding(0).borderRadius(20)
                .responseRegion({ x: 0, y: -2, width: '100%', height: 44 })
                .backgroundColor(this.channelPalette(card).main)
                .opacity(this.store.feed.state.runningActionId && this.store.feed.state.runningActionId !== action.id ? 0.55 : 1)
                .enabled(!this.store.feed.state.runningActionId)
                .onClick(() => { void this.store.feed.triggerAction(card, action); })
              }, (action: FeedCardAction): string => `${card.id}:${action.id}`)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }.width('100%')
      }

      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            SymbolGlyph(this.store.feed.state.speakingCardId === card.id ? $r('sys.symbol.pause_fill') : $r('sys.symbol.speaker_wave_2_fill'))
              .fontSize(16)
              .fontColor([this.store.feed.state.speakingCardId === card.id ? this.channelPalette(card).onMain : this.channelPalette(card).main])
              .accessibilityLevel('no')
            Text(this.store.feed.state.speakingCardId === card.id ? '停止朗读' : '语音朗读')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.store.feed.state.speakingCardId === card.id ? this.channelPalette(card).onMain : $r('app.color.pigo_text'))
          }.justifyContent(FlexAlign.Center).width('100%')
        }
        .id('feed-detail-tts')
        .layoutWeight(1)
        .height(44)
        .padding(0)
        .borderRadius(feedRadii(this.store.themeId).toolbar)
        .backgroundColor(this.store.feed.state.speakingCardId === card.id ? this.channelPalette(card).main : Color.Transparent)
        .attributeModifier(this.store.feed.state.speakingCardId === card.id ? undefined : glassCardSurface(this.store.darkMode, 14))
        .onClick(() => { this.store.feed.toggleSpeech(card); })

        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            if (this.copiedRecently) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([feedColors(this.store.darkMode).down])
                .accessibilityLevel('no')
            } else {
              Image($r('app.media.ic_copy')).width(15).height(15).fillColor($r('app.color.pigo_text'))
            }
            Text(this.copiedRecently ? '已复制' : '复制全文')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.copiedRecently ? feedColors(this.store.darkMode).down : $r('app.color.pigo_text'))
          }.justifyContent(FlexAlign.Center).width('100%')
        }
        .id('feed-detail-copy')
        .layoutWeight(1)
        .height(44)
        .padding(0)
        .borderRadius(feedRadii(this.store.themeId).toolbar)
        .attributeModifier(glassCardSurface(this.store.darkMode, 14))
        .onClick(() => { this.triggerCopy(card); })

        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(isFeedCardUnread(card) ? $r('sys.symbol.checkmark_circle') : $r('sys.symbol.circle'))
            .fontSize(18)
            .fontColor([isFeedCardUnread(card) ? this.channelPalette(card).main : $r('app.color.pigo_muted')])
            .accessibilityLevel('no')
        }
        .id('feed-detail-read-toggle')
        .width(44)
        .height(44)
        .padding(0)
        .borderRadius(feedRadii(this.store.themeId).toolbar)
        .attributeModifier(glassCardSurface(this.store.darkMode, 14))
        .accessibilityText(isFeedCardUnread(card) ? '标为已读' : '标为未读')
        .onClick(() => { void this.store.feed.markRead(card.id, isFeedCardUnread(card), true); })
      }.width('100%')
    }
    .width('100%')
    .padding({
      left: 14,
      right: 14,
      top: 9,
      bottom: this.store.bottomPad() + 10
    })
    .border({ width: { top: 0.5 }, color: feedColors(this.store.darkMode).hairline })
  }

  build() {
    if (this.store.feed.state.activeCard) {
      Column() {
        this.detailHeader(this.store.feed.state.activeCard)

        Scroll(this.bodyScroller) {
          Column({ space: 12 }) {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                if (this.store.feed.state.activeCard.priority === 'live_view') {
                  Row({ space: 3 }) {
                    Blank().width(5).height(5).borderRadius(3).backgroundColor('#FFFFFF')
                    Text('实时盯盘')
                      .fontSize(10.5).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
                  }
                  .padding({ left: 7, right: 8, top: 3, bottom: 3 })
                  .borderRadius(feedRadii(this.store.themeId).badge)
                  .backgroundColor(feedColors(this.store.darkMode).up)
                } else if (this.store.feed.state.activeCard.priority === 'urgent') {
                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(11).fontColor(['#FFFFFF']).accessibilityLevel('no')
                    Text('紧急提醒')
                      .fontSize(10.5).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
                  }
                  .padding({ left: 6, right: 8, top: 3, bottom: 3 })
                  .borderRadius(feedRadii(this.store.themeId).badge)
                  .backgroundColor(feedColors(this.store.darkMode).urgent)
                } else {
                  Row({ space: 4 }) {
                    SymbolGlyph(feedChannelSymbol(this.store.feed.state.activeCard.channel))
                      .fontSize(10.5)
                      .fontColor([this.channelPalette(this.store.feed.state.activeCard).main])
                      .accessibilityLevel('no')
                    Text(feedChannelLabel(this.store.feed.state.activeCard.channel))
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.channelPalette(this.store.feed.state.activeCard).main)
                  }
                  .padding({ left: 7, right: 8, top: 3, bottom: 3 })
                  .borderRadius(feedRadii(this.store.themeId).badge)
                  .backgroundColor(this.channelPalette(this.store.feed.state.activeCard).soft)
                  .border({ width: 0.5, radius: feedRadii(this.store.themeId).badge, color: this.channelPalette(this.store.feed.state.activeCard).border })
                }

                if (feedExtractChange(this.store.feed.state.activeCard).text) {
                  Row({ space: 2 }) {
                    SymbolGlyph(feedExtractChange(this.store.feed.state.activeCard).direction === 'down'
                      ? $r('sys.symbol.arrow_down') : $r('sys.symbol.arrow_up'))
                      .fontSize(10)
                      .fontColor([feedExtractChange(this.store.feed.state.activeCard).direction === 'down'
                        ? feedColors(this.store.darkMode).down : feedColors(this.store.darkMode).up])
                      .accessibilityLevel('no')
                    Text(feedExtractChange(this.store.feed.state.activeCard).text)
                      .fontSize(11).fontWeight(FontWeight.Bold).fontFeature('"tnum" 1')
                      .fontColor(feedExtractChange(this.store.feed.state.activeCard).direction === 'down'
                        ? feedColors(this.store.darkMode).down : feedColors(this.store.darkMode).up)
                  }
                  .padding({ left: 6, right: 7, top: 3, bottom: 3 })
                  .borderRadius(feedRadii(this.store.themeId).badge)
                  .backgroundColor(feedExtractChange(this.store.feed.state.activeCard).direction === 'down'
                    ? feedColors(this.store.darkMode).downSoft : feedColors(this.store.darkMode).upSoft)
                }

                if (feedReadTimeLabel(this.store.feed.state.activeCard)) {
                  Text(feedReadTimeLabel(this.store.feed.state.activeCard))
                    .fontSize(11)
                    .fontFeature('"tnum" 1')
                    .fontColor($r('app.color.pigo_muted'))
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                    .borderRadius(feedRadii(this.store.themeId).badge)
                    .backgroundColor($r('app.color.pigo_control'))
                }

                if (this.store.feed.state.activeCard.tags) {
                  ForEach(this.store.feed.state.activeCard.tags.slice(0, 4), (tag: string) => {
                    Text(`#${tag}`)
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.channelPalette(this.store.feed.state.activeCard!).main)
                      .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                      .borderRadius(feedRadii(this.store.themeId).badge)
                      .backgroundColor(this.channelPalette(this.store.feed.state.activeCard!).soft)
                  }, (tag: string): string => `detail-tag:${tag}`)
                }
              }.width('100%')

              Text(this.store.feed.state.activeCard.title)
                .fontSize(21)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.pigo_text'))
                .lineHeight(29)
                .wordBreak(WordBreak.BREAK_WORD)
                .width('100%')

              if (this.shouldShowSummary(this.store.feed.state.activeCard)) {
                Column() {
                  Text(this.store.feed.state.activeCard.summary)
                    .fontSize(13.5)
                    .fontColor(feedColors(this.store.darkMode).unreadSummary)
                    .lineHeight(20)
                    .width('100%')
                }
                .width('100%')
                .padding({ left: 10, top: 2, bottom: 2 })
                .border({ width: { left: 2.5 }, color: this.channelPalette(this.store.feed.state.activeCard).main })
              }
            }.width('100%').alignItems(HorizontalAlign.Start)

            if (this.store.feed.state.detailError) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                  .fontSize(14)
                  .fontColor([$r('app.color.pigo_warning')])
                  .accessibilityLevel('no')
                Text(this.store.feed.state.detailError)
                  .fontSize(12)
                  .fontColor($r('app.color.pigo_warning'))
                  .layoutWeight(1)
              }.width('100%')
            }

            if (this.store.feed.state.activeCard.image_urls && this.store.feed.state.activeCard.image_urls.length > 0) {
              Column({ space: 10 }) {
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
              .padding(15)
              .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
            }

            this.sessionTakeoverCard(this.store.feed.state.activeCard)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 6, bottom: 22 })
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

        this.bottomToolbar(this.store.feed.state.activeCard)
      }
      .id('feed-detail-page')
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 720 })
    }
  }
}
