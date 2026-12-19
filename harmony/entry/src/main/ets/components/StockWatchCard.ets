import { util } from '@kit.ArkTS';
import { themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import {
  changeText, fetchStockQuote, stockId, stockLabel, StockQuote, StockWatch, WATCH_LIMIT, WATCH_PREVIEW_COUNT, WatchRow
} from '../model/StockWatch';
import { feedColors } from './FeedTokens';
import { headerSymbol } from './HeaderSymbol';

@ComponentV2
struct MinuteLine {
  @Param @Require quote: StockQuote;
  @Param @Require ink: string;
  @Param large: boolean = false;
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));

  @Monitor('quote', 'ink')
  paint(): void {
    const ctx = this.ctx;
    const width = ctx.width;
    const height = ctx.height;
    if (!width || !height) return;
    const q = this.quote;
    ctx.clearRect(0, 0, width, height);
    let min = q.previous;
    let max = q.previous;
    for (const p of q.prices) {
      min = Math.min(min, p);
      max = Math.max(max, p);
    }
    const y = (v: number): number => max === min ? height / 2 : 3 + (height - 6) * (max - v) / (max - min);
    const span = q.id.startsWith('us') ? 390 : 240;
    ctx.strokeStyle = this.ink;
    ctx.lineWidth = 1;
    ctx.globalAlpha = 0.36;
    ctx.setLineDash([3, 3]);
    ctx.beginPath();
    ctx.moveTo(0, y(q.previous));
    ctx.lineTo(width, y(q.previous));
    ctx.stroke();
    ctx.globalAlpha = 1;
    ctx.setLineDash([]);
    ctx.lineWidth = this.large ? 1.8 : 1.4;
    ctx.lineJoin = 'round';
    ctx.beginPath();
    for (let i = 0; i < q.prices.length; i++) {
      const x = 1 + (width - 2) * q.minutes[i] / span;
      if (i === 0) ctx.moveTo(x, y(q.prices[i]));
      else ctx.lineTo(x, y(q.prices[i]));
    }
    ctx.stroke();
    const last = q.prices.length - 1;
    if (last >= 0) {
      ctx.fillStyle = this.ink;
      ctx.beginPath();
      ctx.arc(1 + (width - 2) * q.minutes[last] / span, y(q.prices[last]), this.large ? 2.3 : 1.5, 0, 2 * Math.PI);
      ctx.fill();
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%').height(this.large ? 148 : 30)
      .onReady(() => { this.paint(); })
      .onSizeChange(() => { this.paint(); })
      .accessibilityLevel('no')
  }
}

@ComponentV2
struct WatchEditor {
  @Param @Require watch: StockWatch;
  @Param @Require accent: ResourceColor;
  @Local private draft: WatchRow[] = [];
  @Local private input: string = '';
  @Local private error: string = '';
  @Local private busy: boolean = false;

  aboutToAppear(): void {
    this.draft = this.watch.rows.slice();
  }

  private async add(): Promise<void> {
    const id = stockId(this.input);
    if (this.busy) return;
    if (!id) { this.error = '请输入六位沪深代码或美股代码'; return; }
    if (this.draft.length >= WATCH_LIMIT) { this.error = '最多添加 20 只'; return; }
    if (this.draft.some((r: WatchRow): boolean => r.id === id)) { this.error = '已在自选中'; return; }
    this.busy = true;
    this.error = '';
    try {
      const quote = await fetchStockQuote(id);
      this.draft = this.draft.concat([{ id, quote, stale: false }]);
      this.input = '';
    } catch {
      this.error = '未查到行情，请检查代码或网络';
    } finally {
      this.busy = false;
    }
  }

  private async save(): Promise<void> {
    if (this.busy) return;
    if (this.input.trim()) { this.error = '请先添加输入的代码，或清空输入框'; return; }
    this.busy = true;
    try {
      await this.watch.save(this.draft);
    } catch {
      this.error = '自选保存失败，请重试';
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text('长按拖动排序').fontSize(12).fontColor($r('app.color.pigo_muted')).layoutWeight(1)
        Button('取消').fontSize(14).height(40).fontColor($r('app.color.pigo_muted'))
          .backgroundColor(Color.Transparent).onClick(() => { this.watch.editing = false; })
        Button('保存').id('stock-save').fontSize(14).height(40).fontColor(this.accent)
          .backgroundColor(Color.Transparent).enabled(!this.busy).onClick(() => { void this.save(); })
      }.width('100%')
      Row({ space: 6 }) {
        TextInput({ text: this.input, placeholder: '沪深代码或美股代码' })
          .id('stock-input').layoutWeight(1).height(42).fontSize(14).borderRadius(8).maxLength(12)
          .enabled(!this.busy).onChange((v: string) => { this.input = v; this.error = ''; })
          .onSubmit(() => { void this.add(); })
        Button(this.busy ? '…' : '添加').height(42).borderRadius(8).fontSize(14)
          .backgroundColor($r('app.color.pigo_control')).fontColor(this.accent)
          .enabled(!this.busy).onClick(() => { void this.add(); })
      }.width('100%')
      if (this.error) {
        Text(this.error).fontSize(12).fontColor($r('app.color.pigo_warning')).width('100%')
      }
      if (this.draft.length) {
        List() {
          ForEach(this.draft, (row: WatchRow) => {
            ListItem() {
              Row({ space: 8 }) {
                Text('≡').fontSize(20).fontColor($r('app.color.pigo_muted'))
                Text(row.quote?.name ?? row.id.slice(2)).fontSize(14).fontColor($r('app.color.pigo_text'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                Text(stockLabel(row.id)).fontSize(11).fontColor($r('app.color.pigo_muted'))
                Button('移除').fontSize(13).fontColor($r('app.color.pigo_muted')).height(42)
                  .backgroundColor(Color.Transparent).enabled(!this.busy)
                  .onClick(() => { this.draft = this.draft.filter((r: WatchRow): boolean => r.id !== row.id); })
              }.height(46).width('100%')
            }
          }, (row: WatchRow): string => row.id)
          .onMove((from: number, to: number) => {
            const next = this.draft.slice();
            next.splice(to, 0, next.splice(from, 1)[0]);
            this.draft = next;
          })
        }.height(Math.min(this.draft.length, 6) * 46).width('100%')
          .divider({ strokeWidth: 0.5, color: $r('app.color.pigo_line') })
      }
    }.width('100%')
  }
}

@ComponentV2
export struct StockWatchCard {
  @Param @Require store: PiGoPageStore;
  @Param @Require active: boolean;
  @Param @Require watch: StockWatch;
  @Local private inView: boolean = false;
  private timer: number = -1;

  aboutToAppear(): void {
    const store = this.store;
    this.watch.init({
      read: (key: string): string => (store.settings?.getSync(key, '') ?? '') as string,
      write: (key: string, value: string): Promise<void> => store.saveSetting(key, value)
    }, (): string => {
      // Optional private build seed; the phone's saved list (including []) wins.
      const bytes = this.getUIContext().getHostContext()?.resourceManager.getRawFileContentSync('stock-watch.local.json');
      return bytes ? util.TextDecoder.create('utf-8').decodeToString(bytes) : '[]';
    });
  }

  aboutToDisappear(): void {
    this.pause();
    this.watch.selected = '';
    this.watch.editing = false;
  }

  private pause(): void {
    if (this.timer !== -1) clearInterval(this.timer);
    this.timer = -1;
    this.watch.stop();
  }

  @Monitor('inView', 'watch.editing', 'active')
  private syncPolling(): void {
    this.pause();
    if (!this.inView || !this.active || this.watch.editing) return;
    void this.watch.refresh();
    this.timer = setInterval(() => { void this.watch.refresh(); }, 30000);
  }

  private color(row: WatchRow): string {
    return this.changeColor(row.quote?.change ?? 0);
  }

  private changeColor(change: number): string {
    if (change > 0) return this.store.darkMode ? '#FF4D4F' : '#E60012';
    if (change < 0) return this.store.darkMode ? '#00C853' : '#009944';
    return feedColors(this.store.darkMode).readSummary;
  }

  private stamp(q: StockQuote): string {
    return q.date.slice(4, 6) + '/' + q.date.slice(6) + ' ' + q.time;
  }

  @Builder
  line(row: WatchRow, large: boolean) {
    if (row.quote && row.quote.prices.length > 0) {
      MinuteLine({ quote: row.quote, ink: this.color(row), large: large })
    } else {
      Text(large ? '暂无当日分时' : '—').fontSize(12).fontColor($r('app.color.pigo_muted'))
        .height(large ? 100 : 30).width('100%').textAlign(TextAlign.Center)
    }
  }

  @Builder
  ticker(row: WatchRow) {
    Row({ space: 5 }) {
      Column({ space: 3 }) {
        Text(row.quote?.name ?? row.id.slice(2)).fontSize(14).minFontSize(11).maxFontSize(14)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(stockLabel(row.id) + (row.stale && row.quote ? ' · 缓存' : row.quote?.delayed ? ' · 延迟' : ''))
          .fontSize(10.5).fontColor($r('app.color.pigo_muted')).maxLines(1)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1.55)
      Column() { this.line(row, false) }.layoutWeight(1)
      Text(row.quote?.price ?? '—').fontSize(14).minFontSize(11).maxFontSize(14).maxLines(1)
        .fontFeature('"tnum" 1').textAlign(TextAlign.End).fontColor($r('app.color.pigo_text')).layoutWeight(1)
      Text(row.quote ? changeText(row.quote.change) : this.watch.loading ? '…' : '暂无')
        .fontSize(13).minFontSize(10).maxFontSize(13).maxLines(1).fontWeight(FontWeight.Medium)
        .fontFeature('"tnum" 1').textAlign(TextAlign.End).fontColor(this.color(row))
        .padding({ left: 3, right: 5, top: 4, bottom: 4 }).borderRadius(5)
        .backgroundColor('#15' + this.color(row).slice(1)).layoutWeight(1.14)
    }.width('100%').height(56).id('stock-row-' + row.id)
      .border({ width: { top: 0.5 }, color: $r('app.color.pigo_line') })
      .onClick(() => { if (row.quote) this.watch.selected = row.id; })
  }

  @Builder
  detail(row: WatchRow, q: StockQuote) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(q.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(stockLabel(row.id)).fontSize(12).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      Row({ space: 10 }) {
        Text(q.price).fontSize(29).fontWeight(FontWeight.Medium).fontColor(this.color(row))
        Text(changeText(q.change)).fontSize(16).fontColor(this.color(row))
        Blank()
        Text('昨收 ' + q.previous).fontSize(12).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      this.line(row, true)
      Row() {
        Text('09:30').fontSize(11).fontColor($r('app.color.pigo_muted'))
        Blank()
        Text(row.id.startsWith('us') ? '常规盘 · 美东时间' : '北京时间')
          .fontSize(11).fontColor($r('app.color.pigo_muted'))
        Blank()
        Text(row.id.startsWith('us') ? '16:00' : '15:00').fontSize(11).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      Text('腾讯行情 · ' + this.stamp(q) + (q.delayed ? ' · 延迟报价' : '') + (row.stale ? ' · 缓存' : ''))
        .fontSize(11).fontColor($r('app.color.pigo_muted')).width('100%')
      if (q.extended) {
        Divider().color($r('app.color.pigo_line'))
        Row({ space: 8 }) {
          Text(q.extended.session + '报价').fontSize(13).fontColor($r('app.color.pigo_text'))
          Text(q.extended.price).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.changeColor(q.extended.change))
          Text(changeText(q.extended.change)).fontSize(13).fontColor(this.changeColor(q.extended.change))
          Blank()
          Text(q.extended.time.slice(5, 16).replace('-', '/') + ' 美东')
            .fontSize(11).minFontSize(9).maxFontSize(11).maxLines(1).fontColor($r('app.color.pigo_muted'))
        }.id('stock-extended-quote').width('100%')
      }
    }.width('100%').padding({ top: 7, bottom: 6 })
  }

  @Builder
  heading() {
    Row({ space: 4 }) {
      if (this.watch.selected) {
        Button('‹ 全部自选').id('stock-back').height(42).padding(0).fontSize(15)
          .fontColor(this.store.accent()).backgroundColor(Color.Transparent).onClick(() => { this.watch.back(); })
      } else {
        Text('自选行情').fontFamily($r('app.string.reading_font')).fontSize(16)
          .fontWeight(FontWeight.Medium).fontColor(this.store.accent())
      }
      if (!this.watch.editing && this.watch.rows.length) {
        Text(this.watch.refreshText()).id('stock-refresh-status')
          .fontSize(12).maxFontSize(12).minFontSize(10).fontFeature('"tnum" 1')
          .fontColor(this.watch.error && !this.watch.loading ? $r('app.color.pigo_warning') : $r('app.color.pigo_muted'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1).margin({ left: 5 })
      } else {
        Blank()
      }
      if (!this.watch.editing) {
        if (!this.watch.selected && this.watch.rows.length > WATCH_PREVIEW_COUNT) {
          Button(this.watch.expanded ? '收起 ⌃' : '全部 ' + this.watch.rows.length + ' 只 ⌄')
            .id('stock-expand').fontSize(13).height(42).padding({ left: 6, right: 6 })
            .fontColor(this.store.accent()).backgroundColor(Color.Transparent)
            .onClick(() => { this.watch.expanded = !this.watch.expanded; })
        }
        if (!this.watch.selected) {
          Button({ type: ButtonType.Normal }) {
            headerSymbol($r('sys.symbol.pencil_line'), this.store.accent(), 17)
          }.id('stock-edit').height(42).width(38).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('编辑自选').onClick(() => { this.watch.editing = true; })
        }
        Button({ type: ButtonType.Normal }) {
          if (this.watch.loading) {
            LoadingProgress().width(16).height(16).color(this.store.accent())
          } else {
            headerSymbol($r('sys.symbol.arrow_clockwise'), this.store.accent(), 16)
          }
        }.id('stock-refresh').height(42).width(38).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('刷新行情').onClick(() => { void this.watch.refresh(); })
      }
    }.width('100%').height(44)
  }

  build() {
    Column() {
      this.heading()
      Column() {
        if (this.watch.editing) {
          WatchEditor({ watch: this.watch, accent: this.store.accent() })
        } else if (!this.watch.rows.length) {
          Button('添加自选').fontSize(15).fontColor(this.store.accent()).height(48)
            .backgroundColor(Color.Transparent).onClick(() => { this.watch.editing = true; })
        } else {
          if (!this.watch.selected) {
            Row({ space: 5 }) {
              Text('证券').fontSize(11).fontColor($r('app.color.pigo_muted')).layoutWeight(1.55)
              Text('分时').fontSize(11).fontColor($r('app.color.pigo_muted')).layoutWeight(1).textAlign(TextAlign.Center)
              Text('最新价').fontSize(11).fontColor($r('app.color.pigo_muted')).layoutWeight(1).textAlign(TextAlign.End)
              Text('涨跌幅').fontSize(11).fontColor($r('app.color.pigo_muted')).layoutWeight(1.14).textAlign(TextAlign.End)
            }.width('100%').height(28)
          }
          ForEach(this.watch.visibleRows(), (row: WatchRow) => {
            if (this.watch.selected && row.quote) {
              this.detail(row, row.quote)
            } else {
              this.ticker(row)
            }
          }, (row: WatchRow): string => row.id + '-' + (row.revision ?? 0) + '-' + this.watch.selected)
          if (!this.watch.selected) {
            Text(this.watch.marketSummary()).id('stock-market-status')
              .width('100%').fontSize(11).fontColor($r('app.color.pigo_muted')).margin({ top: 4 })
          }
          if (this.watch.error && !this.watch.loading) {
            Text(this.watch.failureText()).id('stock-refresh-error').fontSize(12).fontColor($r('app.color.pigo_warning')).width('100%').margin({ top: 5 })
          }
        }
      }.width('100%').padding({ left: 12, right: 12, top: 5, bottom: 10 })
        .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    }.id('stock-watch').width('100%')
      .onVisibleAreaChange([0, 0.01], (visible: boolean, ratio: number) => { this.inView = visible && ratio > 0; })
  }
}
