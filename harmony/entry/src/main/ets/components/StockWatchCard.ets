import { util } from '@kit.ArkTS';
import { themedCardSurface } from '../Immersive';
import { PiGoPageStore } from '../model/PiGoPageStore';
import {
  changeText, fetchStockQuote, stockId, stockLabel, StockQuote, StockWatch, WATCH_LIMIT, WATCH_PREVIEW_COUNT, WatchRow
} from '../model/StockWatch';
import { TrendCandidate, TrendChange, TrendRow } from '../model/PiGoTypes';
import { TrendEvidence, TrendOpportunities } from './TrendOpportunities';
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
  @Local private adding: string = '';
  @Local private addNotice: string = '';
  @Local private asking: boolean = false;
  @Local private askError: string = '';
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

  @Monitor('inView', 'watch.editing', 'active', 'store.base')
  private syncPolling(): void {
    this.pause();
    if (!this.inView || !this.active || this.watch.editing) return;
    this.addNotice = '';
    this.refresh();
    this.timer = setInterval(() => { this.refresh(); }, 30000);
  }

  private refresh(): void {
    void this.watch.refresh();
    this.store.syncTrend();
  }

  private async includeCandidate(stock: TrendCandidate): Promise<void> {
    if (this.adding) return;
    this.adding = stock.id;
    this.addNotice = '';
    try {
      await this.watch.addCandidate(stock.id);
      this.addNotice = stock.name + ' 已加入自选';
      this.refresh();
    } catch (error) {
      this.addNotice = (error as Error).message === 'watch_full' ? '最多添加 20 只' : '未添加，请检查行情或稍后重试';
    } finally {
      this.adding = '';
    }
  }

  private ownRows(): TrendRow[] {
    const rows: TrendRow[] = [];
    for (const stock of this.watch.rows) {
      const row = this.store.trend.row(stock.id);
      if (row) rows.push(row);
    }
    return rows;
  }

  private async ask(id: string): Promise<void> {
    if (this.asking) return;
    this.asking = true;
    this.askError = '';
    try {
      if (!await this.store.askTrend(id)) this.askError = '请检查电脑连接及共享工作区后重试';
    } catch {
      this.askError = '会话打开失败，请重试';
    } finally {
      this.asking = false;
    }
  }

  private trendLabel(row: WatchRow): string {
    const data = this.store.trend.snapshot;
    const item = this.store.trend.row(row.id);
    if (!item || !data || data.error || this.store.trend.notice || row.stale ||
      item.group === 'excluded' || item.group === 'unavailable') return '';
    const stamp = data.date.slice(5).replace('-', '/');
    return stamp + ' ' + item.label;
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
        if (this.trendLabel(row)) {
          Text(this.trendLabel(row)).fontSize(10.5).maxLines(1).minFontSize(9).maxFontSize(10.5)
            .fontColor(this.store.trend.row(row.id)?.group === 'S3_warning' ? $r('app.color.pigo_warning') : this.store.accent())
        }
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
      .onClick(() => { if (row.quote) { this.askError = ''; this.watch.selected = row.id; } })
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
  analysis(item: TrendRow) {
    Divider().color($r('app.color.pigo_line')).margin({ top: 6 })
    Row({ space: 6 }) {
      Text(item.label + (item.score !== undefined ? ' · ' + item.score + ' 分' : ''))
        .fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1)
        .fontColor(item.group === 'S3_warning' ? $r('app.color.pigo_warning') : $r('app.color.pigo_text'))
      Button(this.asking ? '打开中' : '问 AI').height(42).fontSize(14).id('trend-ask')
        .backgroundColor(Color.Transparent).fontColor(this.store.accent()).enabled(!this.asking)
        .onClick(() => { void this.ask(item.id); })
    }.width('100%')
    Text((this.store.trend.snapshot?.date ?? '') + ' 收盘 · 强趋势分析')
      .width('100%').fontSize(12).fontColor($r('app.color.pigo_muted'))
    Text(item.reason).width('100%').fontSize(14).lineHeight(22).fontColor($r('app.color.pigo_text')).margin({ top: 6 })
    if (item.ma10 !== undefined && item.close !== undefined) {
      Text('收盘 ' + item.close + ' 元    10 日线 ' + item.ma10 + ' 元').fontFeature('"tnum" 1')
        .width('100%').fontSize(12).fontColor($r('app.color.pigo_muted')).margin({ top: 5 })
    }
    if (item.checks?.length) {
      TrendEvidence({ row: item, store: this.store })
    }
    if (item.history.length > 0) {
      Text('最近状态').width('100%').fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text')).margin({ top: 12 })
      ForEach(item.history, (change: TrendChange) => {
        Text(change.date + '    ' + change.label).width('100%').fontSize(12).fontFeature('"tnum" 1')
          .fontColor($r('app.color.pigo_muted')).margin({ top: 5 })
      }, (change: TrendChange): string => change.date + change.group)
    }
    if (this.askError) {
      Text(this.askError).width('100%').fontSize(12).fontColor($r('app.color.pigo_warning'))
    }
  }

  @Builder
  option(key: string, label: string) {
    Row({ space: 8 }) {
      Text(label).layoutWeight(1).fontSize(14).fontColor($r('app.color.pigo_text'))
      Toggle({ type: ToggleType.Switch, isOn: this.checked(key) }).id('trend-' + key).accessibilityText(label)
        .selectedColor(this.store.accent()).enabled(!this.store.trend.busy)
        .onChange((next: boolean) => { this.store.syncTrend(key, next); })
    }.width('100%').constraintSize({ minHeight: 44 })
  }

  private checked(key: string): boolean {
    const state = this.store.trend.snapshot;
    if (!state) return false;
    if (key === 'enabled') return state.enabled;
    if (key === 'alerts') return state.alerts;
    if (key === 'digest') return state.digest;
    return state.discovery;
  }

  @Builder
  controls() {
    Text('沪深 A 股自选由配对电脑跟踪。电脑在线时，交易日北京时间 15:30 开始复盘。')
      .width('100%').fontSize(12).lineHeight(19).fontColor($r('app.color.pigo_muted'))
    this.option('enabled', '强趋势跟踪')
    if (this.store.trend.snapshot?.enabled) {
      this.option('alerts', '提醒自选变化与新增开仓候选')
      this.option('digest', '收盘复盘放入日报')
      this.option('discovery', '发现全市场机会')
      Text('点「加入自选」后持续跟踪。全市场只提醒新增开仓候选。').width('100%')
        .fontSize(12).lineHeight(19).fontColor($r('app.color.pigo_muted'))
    }
  }

  private status(): string {
    const data = this.store.trend.snapshot;
    if (!data) return this.store.trend.busy ? '正在同步' : '等待同步';
    if (this.store.trend.notice || data.error) return '更新未完成';
    if (!data.enabled) return '已暂停';
    if (data.running) return data.discovery ? '正在扫描全市场' : '正在分析自选';
    if (!data.date) return '等待收盘数据';
    return data.date.slice(5).replace('-', '/') + ' 收盘' +
      (data.discovery && data.market ? ' · 已扫描 ' + data.market.scanned + ' 只' : ' · 跟踪 ' + data.symbols.length + ' 只');
  }

  @Builder
  settings() {
    Divider().color($r('app.color.pigo_line')).margin({ top: 10 })
    Row({ space: 6 }) {
      Text('强趋势机会').fontFamily($r('app.string.reading_font')).fontSize(16)
        .fontWeight(FontWeight.Medium).fontColor(this.store.accent())
      Text(this.status()).fontSize(12).fontColor($r('app.color.pigo_muted')).layoutWeight(1).textAlign(TextAlign.End)
      Button({ type: ButtonType.Normal }) {
        headerSymbol($r('sys.symbol.gearshape'), this.store.trend.options ? this.store.accent() : $r('app.color.pigo_muted'), 17)
      }.height(42).width(40).padding(0).backgroundColor(Color.Transparent).id('trend-options')
        .accessibilityText('强趋势提醒设置').onClick(() => {
          this.store.trend.options = !this.store.trend.options;
          if (!this.store.trend.snapshot) this.store.syncTrend();
        })
    }.width('100%').constraintSize({ minHeight: 48 })
    if (this.store.trend.options && this.store.trend.snapshot) {
      this.controls()
      Button('完成').height(42).fontSize(14).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
        .onClick(() => { this.store.trend.options = false; })
    } else {
      if (this.store.trend.notice || this.store.trend.snapshot?.error) {
        Row() {
          Text(this.store.trend.snapshot?.date ? '上次结果 · ' + this.store.trend.snapshot?.date + ' 收盘' : '暂无收盘结果')
            .fontSize(13).layoutWeight(1).fontColor($r('app.color.pigo_warning'))
          Button('重新同步').height(42).fontSize(14).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
            .onClick(() => { this.store.syncTrend(); })
        }.width('100%')
      }
      if (this.store.trend.snapshot && !this.store.trend.snapshot?.enabled) {
        Button('开启强趋势跟踪').height(42).fontSize(14).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
          .onClick(() => { this.store.syncTrend('enabled', true); })
      } else if (this.store.trend.snapshot?.enabled) {
        if (this.store.trend.snapshot?.running) {
          Text(this.store.trend.snapshot?.date ? '更新中，下方为 ' + this.store.trend.snapshot?.date + ' 收盘结果。' :
            '扫描完成后会自动更新，离开页面也会继续。').width('100%').fontSize(13).fontColor($r('app.color.pigo_muted'))
        }
        if (this.store.trend.snapshot?.discovery && this.store.trend.snapshot?.market) {
          TrendOpportunities({ store: this.store, adding: this.adding,
            onAdd: (stock: TrendCandidate): void => { void this.includeCandidate(stock); } })
        } else if (!this.store.trend.snapshot?.discovery) {
          Button('查看全市场机会').height(42).fontSize(14).fontColor(this.store.accent()).backgroundColor(Color.Transparent)
            .onClick(() => { this.store.syncTrend('discovery', true); })
        } else if (!this.store.trend.snapshot?.running && !this.store.trend.snapshot?.error && !this.store.trend.notice) {
          Text('交易日 15:30 开始扫描，结果会显示在这里。').width('100%').fontSize(13).fontColor($r('app.color.pigo_muted'))
        }
        if (this.addNotice) {
          Text(this.addNotice).width('100%').fontSize(13).fontColor(this.store.accent()).margin({ top: 8, bottom: 8 })
        }
        if (this.ownRows().length) {
          Divider().color($r('app.color.pigo_line')).margin({ top: 8 })
          Text('我的自选分析 · ' + (this.store.trend.snapshot?.date ?? '')).width('100%')
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).margin({ top: 12, bottom: 4 })
          ForEach(this.ownRows(), (item: TrendRow) => {
            Row({ space: 6 }) {
              Text(item.name).layoutWeight(1).fontSize(14).fontColor($r('app.color.pigo_text'))
              Text(this.store.trend.analysisId === item.id ? '收起分析 ⌃' :
                item.label + (item.score === undefined ? '' : ' · ' + item.score + ' 分') + '  ⌄').fontSize(13)
                .fontColor(item.group === 'S3_warning' ? $r('app.color.pigo_warning') : this.store.accent())
            }.width('100%').constraintSize({ minHeight: 42 }).id('trend-watch-' + item.id)
              .onClick(() => {
                this.askError = '';
                this.store.trend.analysisId = this.store.trend.analysisId === item.id ? '' : item.id;
              })
            if (this.store.trend.analysisId === item.id) {
              this.analysis(item)
            }
          }, (item: TrendRow): string => JSON.stringify(item) + this.store.trend.snapshot?.date)
        }
      }
    }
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
          .accessibilityText('刷新行情').onClick(() => { this.refresh(); })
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
          }, (row: WatchRow): string => row.id + '-' + (row.revision ?? 0) + '-' + this.watch.selected + '-' + this.trendLabel(row))
          if (!this.watch.selected) {
            Text(this.watch.marketSummary()).id('stock-market-status')
              .width('100%').fontSize(11).fontColor($r('app.color.pigo_muted')).margin({ top: 4 })
          }
          if (this.watch.error && !this.watch.loading) {
            Text(this.watch.failureText()).id('stock-refresh-error').fontSize(12).fontColor($r('app.color.pigo_warning')).width('100%').margin({ top: 5 })
          }
        }
        if (!this.watch.editing && this.store.isPaired && !this.watch.standalone) {
          if (this.watch.selected && this.store.trend.row(this.watch.selected)) {
            ForEach([this.store.trend.row(this.watch.selected)!], (entry: TrendRow) => {
              this.analysis(entry)
            }, (entry: TrendRow): string => JSON.stringify(entry) + this.store.trend.snapshot?.date)
          } else if (!this.watch.selected) {
            this.settings()
          }
          if (this.store.trend.notice || this.store.trend.snapshot?.error) {
            Text(this.store.trend.notice || this.store.trend.snapshot?.error || '')
              .width('100%').fontSize(12).fontColor($r('app.color.pigo_warning')).margin({ top: 6 })
          }
        }
      }.width('100%').padding({ left: 12, right: 12, top: 5, bottom: 10 })
        .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    }.id('stock-watch').width('100%')
      .onVisibleAreaChange([0, 0.01], (visible: boolean, ratio: number) => { this.inView = visible && ratio > 0; })
  }
}
