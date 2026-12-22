import type { TrendCategory } from '../model/TrendMonitor';
import { marketRows, TREND_CATEGORIES } from '../model/TrendMonitor';
import type { TrendCandidate, TrendCheck, TrendRow } from '../model/PiGoTypes';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { changeText, WatchRow } from '../model/StockWatch';

@ComponentV2
struct TrendCandles {
  @Param @Require row: TrendRow;
  @Param @Require dark: boolean;
  @Param @Require date: string;
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  private extreme(high: boolean): number {
    const bars = this.row.bars ?? [];
    const prices = bars.map((bar: number[]): number => bar[high ? 1 : 2]);
    return high ? Math.max(...prices) : Math.min(...prices);
  }

  @Monitor('row', 'dark')
  paint(): void {
    const bars = this.row.bars ?? [];
    const ctx = this.ctx;
    if (!bars.length || !ctx.width || !ctx.height) return;
    const top = this.extreme(true);
    const bottom = this.extreme(false);
    const step = ctx.width / bars.length;
    const y = (price: number): number => top === bottom ? ctx.height / 2 :
      4 + (top - price) * (ctx.height - 8) / (top - bottom);
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    ctx.fillStyle = this.dark ? '#40FFFFFF' : '#22000000';
    for (let i = 0; i < 3; i++) ctx.fillRect(0, 4 + (ctx.height - 8) * i / 2, ctx.width, 0.6);
    for (let i = 0; i < bars.length; i++) {
      const bar = bars[i];
      const x = (i + 0.5) * step;
      ctx.fillStyle = bar[3] >= bar[0] ? (this.dark ? '#FF6868' : '#C83033') : (this.dark ? '#30CE82' : '#00885A');
      ctx.fillRect(x - 0.5, y(bar[1]), 1, Math.max(1, y(bar[2]) - y(bar[1])));
      ctx.fillRect(x - step * 0.32, Math.min(y(bar[0]), y(bar[3])), step * 0.64, Math.max(1, Math.abs(y(bar[0]) - y(bar[3]))));
    }
  }

  build() {
    Column({ space: 4 }) {
      Row() {
        Text('日 K · 前复权').fontSize(12).fontColor($r('app.color.pigo_muted'))
        Blank()
        Text('高 ' + this.extreme(true).toFixed(2) + '    低 ' + this.extreme(false).toFixed(2))
          .fontSize(12).fontFeature('"tnum" 1').fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      Canvas(this.ctx).width('100%').height(104).onReady(() => { this.paint(); }).onSizeChange(() => { this.paint(); })
        .accessibilityText('最近 ' + (this.row.bars?.length ?? 0) + ' 个交易日的日 K 线')
      Row() {
        Text(this.row.start ?? '').fontSize(11).fontColor($r('app.color.pigo_muted'))
        Blank()
        Text(this.date).fontSize(11).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
    }.width('100%').padding({ top: 8, bottom: 8 })
  }
}

@ComponentV2
export struct TrendEvidence {
  @Param @Require row: TrendRow;
  @Param @Require store: PiGoPageStore;
  @Param chart: boolean = false;

  build() {
    Column({ space: 6 }) {
      if (this.chart && this.row.bars?.length) {
        TrendCandles({ row: this.row, dark: this.store.darkMode, date: this.store.trend.snapshot?.date ?? '' })
      }
      if (this.row.checks?.length) {
        Text('精选条件核对').width('100%').fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text')).margin({ top: 4 })
        ForEach(this.row.checks, (check: TrendCheck) => {
          Row({ space: 6 }) {
            Text(check.passed ? '✓' : '×').width(15).fontSize(15).textAlign(TextAlign.Center)
              .accessibilityText(check.passed ? '通过' : '未通过')
              .fontColor(check.passed ? this.store.accent() : $r('app.color.pigo_warning'))
            Text(check.text).fontSize(13).lineHeight(20).layoutWeight(1).fontColor($r('app.color.pigo_text'))
          }.width('100%').alignItems(VerticalAlign.Top)
        }, (check: TrendCheck): string => check.text + check.passed)
      }
    }.width('100%')
  }
}

@ComponentV2
export struct TrendOpportunities {
  @Param @Require store: PiGoPageStore;
  @Param adding: string = '';
  @Event onAdd: (stock: TrendCandidate) => void = () => {};
  @Local private asking: string = '';
  @Local private askError: string = '';

  private entries(): TrendRow[] {
    return this.store.trend.snapshot?.market?.entries ?? [];
  }

  private count(key: string): number {
    return this.entries().filter((row: TrendRow): boolean => row.group === key).length;
  }

  private rows(): TrendRow[] {
    return marketRows(this.entries(), this.store.trend.category);
  }

  private watched(id: string): boolean {
    return this.store.stockWatch.rows.some((r: WatchRow): boolean => r.id === id);
  }

  private selected(): TrendCategory | undefined {
    return TREND_CATEGORIES.find((c: TrendCategory): boolean => this.store.trend.category === c.key);
  }

  private hint(): string {
    const selected = this.selected();
    if (selected) return this.count(selected.key) ? selected.hint : '本次扫描没有符合「' + selected.label + '」的股票。';
    if (this.count('S1_actionable')) return '点股票看入选理由，加入自选后持续跟踪。';
    if (this.rows().length) return '暂无开仓候选，点股票看还差哪些条件。';
    return '本次没有开仓候选或观察机会。点「高位预警」查看风险。';
  }

  private async ask(id: string): Promise<void> {
    if (this.asking) return;
    this.asking = id;
    this.askError = '';
    try {
      if (!await this.store.askTrend(id)) this.askError = id;
    } catch {
      this.askError = id;
    } finally {
      this.asking = '';
    }
  }

  @Builder
  categoryButton(category: TrendCategory) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 4 }) {
        Text(String(this.count(category.key))).fontSize(20).fontWeight(FontWeight.Medium).fontFeature('"tnum" 1')
          .fontColor(category.key === 'S3_warning' && this.count(category.key) ? $r('app.color.pigo_warning') :
            this.store.trend.category === category.key ? this.store.accent() : $r('app.color.pigo_text'))
        Text(category.label).fontSize(12).fontColor(this.store.trend.category === category.key ?
          this.store.accent() : $r('app.color.pigo_muted'))
      }.padding({ top: 7, bottom: 7 }).width('100%')
    }.id('trend-group-' + category.key).layoutWeight(1).padding(0).borderRadius(6)
      .constraintSize({ minHeight: 60 }).backgroundColor(this.store.trend.category === category.key ?
        $r('app.color.pigo_control') : Color.Transparent)
      .accessibilityText(category.label + ' ' + this.count(category.key) + ' 只')
      .onClick(() => { this.store.trend.select(this.store.trend.category === category.key ? '' : category.key); })
  }

  @Builder
  stock(item: TrendRow) {
    Column() {
      Row({ space: 6 }) {
        Column({ space: 3 }) {
          Text(item.name + '  ' + item.id.slice(2)).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text')).width('100%')
          Text(item.label + ' · ' + item.score + ' 分').fontSize(12).width('100%')
            .fontColor(item.group === 'S3_warning' ? $r('app.color.pigo_warning') : this.store.accent())
        }.layoutWeight(1).constraintSize({ minHeight: 48 }).justifyContent(FlexAlign.Center)
        if (this.watched(item.id)) {
          Text('已自选').fontSize(13).fontColor($r('app.color.pigo_muted'))
        } else {
          Button(this.adding === item.id ? '添加中' : '加入自选').fontSize(13).height(42).padding({ left: 7, right: 7 })
            .id('trend-add-' + item.id).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
            .enabled(!this.adding && !this.store.trend.busy).onClick(() => { this.onAdd(item); })
        }
      }.width('100%')
      Text(item.reason).fontSize(13).lineHeight(20).width('100%').fontColor($r('app.color.pigo_muted'))
      if (this.store.trend.expandedId === item.id) {
        Row({ space: 8 }) {
          Text('收盘 ' + item.close + ' 元').fontSize(14).fontColor($r('app.color.pigo_text'))
          if (item.change !== undefined) {
            Text(changeText(item.change)).fontSize(13).fontColor($r('app.color.pigo_muted'))
          }
          Blank()
          Button(this.asking === item.id ? '打开中' : '问 AI').fontSize(14).height(42).fontColor(this.store.accent())
            .id('trend-ask-' + item.id).backgroundColor(Color.Transparent).enabled(!this.asking)
            .onClick(() => { void this.ask(item.id); })
        }.width('100%')
        if (this.askError === item.id) {
          Text('请检查配对电脑与共享工作区').fontSize(12).width('100%').fontColor($r('app.color.pigo_warning'))
        }
        TrendEvidence({ row: item, store: this.store, chart: true })
        if (!this.watched(item.id)) {
          Button(this.adding === item.id ? '添加中' : '加入自选，持续跟踪').height(42).fontSize(14).margin({ top: 10 })
            .fontColor(this.store.accent()).backgroundColor($r('app.color.pigo_control')).width('100%')
            .enabled(!this.adding && !this.store.trend.busy).onClick(() => { this.onAdd(item); })
        }
        Button('收起详情').fontSize(13).height(40).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
          .onClick(() => { this.store.trend.expandedId = ''; })
      }
    }.id('trend-item-' + item.id).width('100%').padding({ top: 6, bottom: 10 })
      .border({ width: { top: 0.5 }, color: $r('app.color.pigo_line') })
      .onClick(() => { this.store.trend.expandedId = this.store.trend.expandedId === item.id ? '' : item.id; })
  }

  build() {
    Column() {
      Row({ space: 3 }) {
        ForEach(TREND_CATEGORIES, (category: TrendCategory) => {
          this.categoryButton(category)
        }, (category: TrendCategory): string => category.key)
      }.width('100%')
      Text(this.hint()).fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted'))
        .width('100%').margin({ top: 6, bottom: 6 })
      if (this.rows().length || this.store.trend.category) {
        Row({ space: 6 }) {
          Text(this.selected()?.label ?? '值得关注').fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text')).layoutWeight(1)
          if (this.store.trend.category) {
            Button('返回概览').height(40).fontSize(13).padding({ left: 5, right: 5 }).backgroundColor(Color.Transparent)
              .fontColor(this.store.accent()).onClick(() => { this.store.trend.select(''); })
          }
          if (this.rows().length > 3) {
            Button(this.store.trend.showAll ? '收起' : '查看全部 ' + this.rows().length + ' 只').height(40).fontSize(13)
              .id('trend-more').padding({ left: 5, right: 5 }).backgroundColor(Color.Transparent).fontColor(this.store.accent())
              .onClick(() => { this.store.trend.expandedId = ''; this.store.trend.showAll = !this.store.trend.showAll; })
          }
        }.width('100%').constraintSize({ minHeight: 40 })
        ForEach(this.store.trend.showAll ? this.rows() : this.rows().slice(0, 3), (item: TrendRow) => {
          this.stock(item)
        }, (item: TrendRow): string => item.id + JSON.stringify(item))
      }
    }.width('100%')
  }
}
