import { UsageChart } from './UsageChart';
import { themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import type { UsageReport, UsageRow } from '../model/UsageStats';

@ComponentV2
export struct UsageView {
  @Param @Require store: PiGoPageStore;
  @Local private span: number = 7;

  @Computed
  get report(): UsageReport {
    return this.store.usage.report(this.span);
  }

  private async confirmClear(): Promise<void> {
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: '清空使用统计？',
        message: '本机所有日期的统计记录都将删除，无法恢复。不会影响待办、会话或冥想记录。',
        buttons: [{ text: '取消', color: $r('app.color.pigo_text') }, { text: '清空', color: $r('app.color.pigo_error') }]
      });
      if (result.index === 1) this.store.usage.clear();
    } catch { /* Dismissed. */ }
  }

  @Builder
  breakdown(title: string, rows: UsageRow[]) {
    Column({ space: 14 }) {
      Row() {
        Text(title).fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text')).layoutWeight(1)
        Text('使用率').fontSize(13).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      ForEach(rows, (item: UsageRow) => {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text(item.label).fontSize(15).fontColor($r('app.color.pigo_text')).layoutWeight(1)
            Text(`${item.count} 次 · ${item.days} 天`).fontSize(13).fontColor($r('app.color.pigo_muted'))
            Text(`${item.rate}%`).fontSize(14).fontWeight(FontWeight.Medium).width(48).textAlign(TextAlign.End)
              .fontColor(item.rate ? this.store.accent() : $r('app.color.pigo_muted'))
          }.width('100%')
          Stack({ alignContent: Alignment.Start }) {
            Row().width(`${item.rate}%`).height(4).borderRadius(2).backgroundColor(this.store.accent())
          }.width('100%').height(4).borderRadius(2).backgroundColor($r('app.color.pigo_control')).accessibilityLevel('no')
        }.width('100%')
      }, (item: UsageRow): string => `${item.label}-${item.count}-${item.days}-${item.rate}`)
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 4 }) {
          ForEach([1, 7, 30], (span: number) => {
            Button(span === 1 ? '今天' : `近 ${span} 天`, { type: ButtonType.Normal })
              .id(`usage-span-${span}`).layoutWeight(1).height(40).padding(4).borderRadius(10).fontSize(14)
              .backgroundColor(this.span === span ? this.store.accent() : Color.Transparent)
              .fontColor(this.span === span ? this.store.accentForeground() : $r('app.color.pigo_text'))
              .accessibilitySelected(this.span === span)
              .onClick(() => { this.span = span; })
          }, (span: number): string => span.toString())
        }.width('100%').padding(4).borderRadius(14).backgroundColor($r('app.color.pigo_control'))

        if (this.report.activeDays > 0) {
          UsageChart({ store: this.store, report: this.report })
          Text('使用率按各功能使用天数占活跃天数的比例计算，同一天多次使用只计一天。')
            .width('100%').fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted'))
          this.breakdown('页面访问', this.report.pages)
          this.breakdown('功能操作', this.report.actions)
        } else {
          Text(this.store.usage.enabled ? '这段时间暂无记录，访问页面或使用功能后即可查看。' : '统计已关闭，这段时间暂无记录。')
            .width('100%').padding(20).fontSize(14).lineHeight(22).textAlign(TextAlign.Center).fontColor($r('app.color.pigo_muted'))
        }
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text('记录使用情况').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.store.usage.enabled })
              .id('usage-enabled').selectedColor(this.store.accent()).accessibilityText('记录使用情况')
              .onChange((enabled: boolean) => { this.store.usage.setEnabled(enabled); })
          }.width('100%')
          Text('仅在本机保留近 30 天的每日次数，不记录内容。关闭后停止统计，已有记录保留至到期。')
            .fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted'))
          if (this.store.usage.notice) {
            Text(this.store.usage.notice).fontSize(13).fontColor($r('app.color.pigo_error'))
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
          .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))

        Button('清空所有使用统计').id('usage-clear').width('100%').height(44).fontSize(15)
          .backgroundColor(Color.Transparent).fontColor($r('app.color.pigo_error'))
          .onClick(() => { void this.confirmClear(); })
      }.width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
    }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
  }
}
