import { AI_QUICK_USER_TEXT_LIMIT } from '../model/AiQuickClient';
import { clockText, dayTitle, Meditation, PRESETS, SoundPreset } from '../model/Meditation';
import { MeditationDay, MeditationEntry } from '../model/MeditationJournal';

const MOODS: string[] = ['平静', '轻松', '疲惫', '烦躁', '说不清'];

@ComponentV2
export struct MeditationNotebook {
  @Param @Require meditation: Meditation;
  @Param @Require ink: string;
  @Param @Require paper: string;
  @Param topInset: number = 0;
  @Param bottomInset: number = 0;
  @Param dark: boolean = false;
  private readonly now: number = Date.now();

  private artwork(name: string): string {
    return (PRESETS.find((s: SoundPreset): boolean => s.name === name) ?? PRESETS[0]).art;
  }

  private actionLabel(): string {
    if (this.meditation.saving) return '正在保存…';
    if (!this.meditation.saved) return '重试保存时长';
    if (this.meditation.stage === 'edit') return this.meditation.dirty() ? '保存修改' : '完成';
    return this.meditation.note.trim() || this.meditation.mood ? '保存随记' : '稍后再写';
  }

  private async save(): Promise<void> {
    if (!this.meditation.saved) {
      await this.meditation.saveDuration();
      return;
    }
    const fresh = this.meditation.stage === 'record';
    await this.meditation.closeEntry();
    if (fresh && this.meditation.stage === 'home') {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '已保存，可在「记录」中回看' });
      } catch { /* The window may already be in the background. */ }
    }
  }

  @Builder
  header() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_chevron')).width(22).height(22).rotate({ angle: 90 }).fillColor(this.ink)
      }.width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('返回')
        .id('meditation-notebook-back').onClick(() => { this.meditation.back(); })
      Text(this.meditation.stage === 'history' ? '静心记录' :
        (this.meditation.stage === 'edit' ? '编辑随记' : '冥想结束'))
        .fontFamily($r('app.string.reading_font')).fontSize(22).fontColor(this.ink).layoutWeight(1)
      if (this.meditation.stage === 'edit') {
        Button('删除').height(44).fontSize(14).fontColor(this.dark ? '#FFC5B6' : '#9F432F')
          .backgroundColor(Color.Transparent).id('meditation-delete')
          .onClick(() => { this.meditation.confirm = 'delete'; })
      }
    }.width('100%').padding({ left: 6, right: 10, bottom: 8 })
  }

  @Builder
  entryRow(item: MeditationEntry) {
    Row({ space: 12 }) {
      Image($rawfile(this.artwork(item.scene))).width(44).height(44).borderRadius(22).objectFit(ImageFit.Cover)
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Text(item.localStart.slice(-5) + '   ' + item.scene + ' · ' + clockText(item.seconds))
            .fontSize(15).fontColor(this.ink).layoutWeight(1)
          if (item.draft || item.mood || !item.note) {
            Text(item.draft ? '有草稿' : (item.mood || '补记')).fontSize(13).fontColor(this.ink).opacity(.8)
          }
        }.width('100%')
        if (item.note) {
          Text(item.note).fontSize(14).fontColor(this.ink).opacity(.78)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Image($r('app.media.ic_chevron')).width(16).height(16).fillColor(this.ink).rotate({ angle: -90 })
    }.width('100%').padding({ top: 14, bottom: 14 })
      .border({ width: { bottom: .6 }, color: '#3083A18D' })
      .id('meditation-entry-' + item.id)
      .onClick(() => { this.meditation.openEntry(item); })
  }

  @Builder
  history() {
    if (this.meditation.saving) {
      LoadingProgress().width(32).height(32).color(this.ink)
    } else if (this.meditation.error) {
      Text(this.meditation.error).fontColor(this.ink)
      Button('重试').onClick(() => { void this.meditation.showHistory(); })
    } else if (this.meditation.history.length === 0) {
      Column({ space: 18 }) {
        Image($r('app.media.ic_lotus')).width(40).height(40).fillColor(this.ink).opacity(.7)
        Text('第一次冥想结束后，记录会留在这里').fontSize(15).fontColor(this.ink)
        Button('去冥想').height(46).backgroundColor('#426E61').fontColor('#FCF9EB')
          .onClick(() => { this.meditation.stage = 'setup'; })
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
    } else {
      List() {
        ForEach(this.meditation.history, (day: MeditationDay) => {
          ListItem() {
            Row() {
              Text(dayTitle(day.date, this.now)).fontFamily($r('app.string.reading_font')).fontSize(19).fontColor(this.ink)
              Blank()
              Text('共 ' + clockText(day.seconds)).fontSize(13).fontColor(this.ink).opacity(.78)
            }.width('100%').padding({ top: 20, bottom: 6 })
          }
          ForEach(day.entries, (item: MeditationEntry) => {
            ListItem() { this.entryRow(item) }
          }, (item: MeditationEntry): string => item.id)
        }, (day: MeditationDay): string => day.date)
      }.width('100%').layoutWeight(1).padding({ left: 20, right: 20 })
    }
    Text('记录保存在本机，卸载或清除应用数据可能丢失。仅在确认 AI 整理时发送当篇正文。').fontSize(12).fontColor(this.ink)
      .opacity(.75).textAlign(TextAlign.Center).padding(16)
  }

  @Builder
  editorActions() {
    if (this.meditation.note.trim().length > AI_QUICK_USER_TEXT_LIMIT && !this.meditation.beforeOrganize) {
      Text(`AI 整理限 ${AI_QUICK_USER_TEXT_LIMIT} 字，仍可保存全文`).fontSize(13).fontColor(this.ink).opacity(.8)
    }
    Row({ space: 12 }) {
      if (this.meditation.beforeOrganize) {
        Button('撤销整理').id('meditation-ai-undo').height(48).fontSize(15).layoutWeight(2)
          .backgroundColor('#2083A18D').fontColor(this.ink)
          .enabled(!this.meditation.saving)
          .onClick(() => { this.meditation.undoOrganize(); })
      } else if (this.meditation.saved) {
        Button('AI 整理').id('meditation-ai').height(48).fontSize(15).layoutWeight(2)
          .backgroundColor('#2083A18D').fontColor(this.ink)
          .enabled(this.meditation.canOrganize())
          .onClick(() => {
            this.getUIContext().getFocusController().clearFocus();
            this.meditation.confirm = 'organize';
          })
      }
      Button(this.actionLabel()).height(48).layoutWeight(3).fontSize(16).id('meditation-save')
        .fontColor('#FCF9EB').backgroundColor('#426E61')
        .enabled(!this.meditation.saving).onClick(() => { void this.save(); })
    }.width('88%').margin({ top: 8, bottom: 12 })
  }

  @Builder
  editor(entry: MeditationEntry) {
    Scroll() {
      Column({ space: 16 }) {
        Image($rawfile(this.artwork(entry.scene))).width(90).height(90).borderRadius(45).objectFit(ImageFit.Cover)
        Column({ space: 6 }) {
          Text(entry.scene + ' · ' + clockText(entry.seconds) + (entry.guided ? ' · 呼吸引导' : ''))
            .fontColor(this.ink).fontSize(16)
          Text(entry.localStart + ' · ' + entry.sound).fontSize(13).fontColor(this.ink).opacity(.8)
            .textAlign(TextAlign.Center)
          if (this.meditation.stage === 'record') {
            Text(this.meditation.saved ? '时长已保存' : (this.meditation.saving ? '正在保存时长…' : '时长未保存'))
              .fontSize(13).fontColor(this.ink)
          } else if (entry.draft) {
            Text('已恢复草稿，放弃修改可保留原文').fontSize(13).fontColor(this.ink)
          }
        }
        Text('此刻，你感觉怎么样？').fontSize(21).fontFamily($r('app.string.reading_font'))
          .fontColor(this.ink).margin({ top: 8 })
        Row({ space: 5 }) {
          ForEach(MOODS, (mood: string) => {
            Button(mood).height(44).layoutWeight(1).padding(0).fontSize(14)
              .fontColor(this.meditation.mood === mood ? '#FCF9EB' : this.ink)
              .backgroundColor(this.meditation.mood === mood ? '#426E61' : '#2083A18D')
              .accessibilitySelected(this.meditation.mood === mood)
              .onClick(() => {
                this.meditation.change(this.meditation.note, this.meditation.mood === mood ? '' : mood);
              })
          }, (mood: string): string => mood)
        }.width('100%').enabled(this.meditation.saved && !this.meditation.saving)
        TextArea({ text: this.meditation.note, placeholder: '今天哪个瞬间，还留在心里？' })
          .id('meditation-note').fontSize(16).lineHeight(26).fontColor(this.ink)
          .backgroundColor('#1883A18D').borderRadius(18).padding(16).width('100%')
          .constraintSize({ minHeight: 160, maxHeight: 340 })
          .enabled(this.meditation.saved && !this.meditation.saving)
          .onChange((value: string) => { this.meditation.change(value, this.meditation.mood); })
      }.width('100%').padding({ left: 18, right: 18, top: 12, bottom: 16 })
    }.width('100%').layoutWeight(1).align(Alignment.Top)
    if (this.meditation.error) {
      Text(this.meditation.error).fontColor(this.dark ? '#FFC5B6' : '#9F432F').fontSize(14).padding(8)
    }
    this.editorActions()
  }

  build() {
    Column() {
      this.header()
      if (this.meditation.stage === 'history') {
        this.history()
      } else if (this.meditation.entry) {
        this.editor(this.meditation.entry!)
      }
    }.width('100%').constraintSize({ maxWidth: 600 }).height('100%')
      .padding({ top: this.topInset + 8, bottom: this.bottomInset }).backgroundColor(this.paper)
  }
}
