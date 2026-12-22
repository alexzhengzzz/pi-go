import { themedCardSurface } from '../Immersive';
import type { DailyUsage, UsageReport } from '../model/UsageStats';
import { PiGoPageStore } from '../model/PiGoPageStore';

const PLOT_HEIGHT = 120;

function dateLabel(date: number): string {
  return `${Math.floor(date / 100) % 100}/${date % 100}`;
}

@ComponentV2
export struct UsageChart {
  @Param @Require store: PiGoPageStore;
  @Param @Require report: UsageReport;
  @Local private selectedDate: number = 0;

  @Computed
  get selected(): DailyUsage | undefined {
    return this.report.daily.find((day: DailyUsage): boolean => day.date === this.selectedDate);
  }

  @Computed
  get ceiling(): number {
    const peak = this.report.daily.reduce((max: number, day: DailyUsage): number =>
      Math.max(max, day.visits + day.operations), 0);
    const step = peak > 40 ? 10 : peak > 10 ? 5 : 1;
    return Math.max(1, Math.ceil(peak / (2 * step))) * 2 * step;
  }

  @Monitor('report')
  private resetSelection(): void {
    this.selectedDate = 0;
  }

  private operationColor(): string {
    return this.store.darkMode ? '#F3B26C' : '#D18034';
  }

  @Builder
  metric(title: string, count: number, color: string) {
    Row({ space: 6 }) {
      Row().width(9).height(9).borderRadius(3).backgroundColor(color)
      Text(title).fontSize(13).fontColor($r('app.color.pigo_muted'))
      Text(`${count} 次`).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        .fontFeature('"tnum" 1')
    }
  }

  @Builder
  today() {
    Row({ space: 20 }) {
      Stack() {
        DataPanel({ values: [this.report.visits, this.report.operations], max: this.report.visits + this.report.operations,
          type: DataPanelType.Circle })
          .width('100%').height('100%').strokeWidth(12).closeEffect(true)
          .valueColors([this.store.accent(), this.operationColor()]).accessibilityLevel('no')
        Column({ space: 2 }) {
          Text(`${this.report.visits + this.report.operations}`).fontSize(24).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text'))
          Text('今日记录').fontSize(12).fontColor($r('app.color.pigo_muted'))
        }
      }.width(116).height(116)
      Column({ space: 15 }) {
        this.metric('页面访问', this.report.visits, this.store.accent())
        this.metric('功能操作', this.report.operations, this.operationColor())
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }.width('100%').id('usage-today-chart')
  }

  @Builder
  plot() {
    Row({ space: 6 }) {
      Column() {
        Text(`${this.ceiling}`).fontSize(11).fontColor($r('app.color.pigo_muted'))
        Text(`${this.ceiling / 2}`).fontSize(11).fontColor($r('app.color.pigo_muted'))
        Text('0').fontSize(11).fontColor($r('app.color.pigo_muted'))
      }.height(PLOT_HEIGHT + 14).alignItems(HorizontalAlign.End).justifyContent(FlexAlign.SpaceBetween)
      Stack() {
        Column() {
          Divider().color($r('app.color.pigo_line'))
          Divider().color($r('app.color.pigo_line'))
          Divider().color($r('app.color.pigo_line'))
        }.width('100%').height(PLOT_HEIGHT).justifyContent(FlexAlign.SpaceBetween)
        Row() {
          ForEach(this.report.daily, (day: DailyUsage) => {
            Stack({ alignContent: Alignment.Bottom }) {
              Column() {
                Row().width('100%').height(PLOT_HEIGHT * day.operations / this.ceiling).backgroundColor(this.operationColor())
                Row().width('100%').height(PLOT_HEIGHT * day.visits / this.ceiling).backgroundColor(this.store.accent())
              }.width(this.report.daily.length === 7 ? '56%' : '72%')
                .borderRadius({ topLeft: 3, topRight: 3 }).clip(true)
                .opacity(!this.selected || this.selectedDate === day.date ? 1 : 0.4)
            }.height(PLOT_HEIGHT).layoutWeight(1).id(`usage-day-${day.date}`)
              .backgroundColor(this.selectedDate === day.date ? this.store.accentTint() : Color.Transparent)
              .accessibilityText(`${dateLabel(day.date)}，页面访问 ${day.visits} 次，功能操作 ${day.operations} 次`)
              .accessibilitySelected(this.selectedDate === day.date)
              .onClick(() => { this.selectedDate = this.selectedDate === day.date ? 0 : day.date; })
          }, (day: DailyUsage): string => `${day.date}-${day.visits}-${day.operations}`)
        }.width('100%').height(PLOT_HEIGHT)
      }.layoutWeight(1)
    }.width('100%')
    Row() {
      if (this.report.daily.length === 7) {
        ForEach(this.report.daily, (day: DailyUsage) => {
          Text(dateLabel(day.date)).fontSize(11).maxLines(1).textAlign(TextAlign.Center).layoutWeight(1)
            .fontColor(this.selectedDate === day.date ? this.store.accent() : $r('app.color.pigo_muted'))
        }, (day: DailyUsage): string => day.date.toString())
      } else {
        ForEach([0, 10, 20, 29], (index: number) => {
          Text(dateLabel(this.report.daily[index].date)).fontSize(11).fontColor($r('app.color.pigo_muted'))
        }, (index: number): string => this.report.daily[index].date.toString())
      }
    }.width('100%').padding({ left: 20 }).justifyContent(FlexAlign.SpaceBetween)
  }

  @Builder
  trend() {
    Row() {
      Text('每日趋势').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text')).layoutWeight(1)
      Text(`活跃 ${this.report.activeDays} 天`).fontSize(13).fontColor($r('app.color.pigo_muted'))
    }.width('100%')
    Row() {
      this.metric('页面访问', this.report.visits, this.store.accent())
      this.metric('功能操作', this.report.operations, this.operationColor())
    }.width('100%').justifyContent(FlexAlign.SpaceBetween)
    Column() {
      this.plot()
    }.width('100%').id('usage-daily-chart')
    Text(this.selected ? `${dateLabel(this.selected.date)}  ·  访问 ${this.selected.visits} 次  ·  操作 ${this.selected.operations} 次` :
      '点按柱形查看当日次数').id('usage-day-detail').width('100%').textAlign(TextAlign.Center)
      .fontSize(12).fontColor(this.selected ? this.store.accent() : $r('app.color.pigo_muted'))
  }

  build() {
    Column({ space: 14 }) {
      if (this.report.daily.length === 1) {
        this.today()
      } else {
        this.trend()
      }
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
}
