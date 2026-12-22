import { usageStats } from '../model/UsageStats';
import { preferences } from '@kit.ArkData';
import { startRiverAudio, stopRiverAudio, setRiverMix } from 'libriver.so';
import { CATEGORIES, DURATIONS, Meditation, migrateMix, PRESETS, SceneMix, SOUNDS, soundLabel, SoundCategory, SoundPreset } from '../model/Meditation';
import { MeditationNotebook } from './MeditationNotebook';
import { MeditationAnimation, panelOffset, SceneSwipe } from './MeditationAnimation';

class ScenePanel {
  readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  scenery?: MeditationAnimation;
  index: number = -1;

  render(index: number, dt: number): void {
    if (!this.scenery || index !== this.index) {
      this.index = index;
      this.scenery = new MeditationAnimation(PRESETS[index].name);
    }
    if (dt > 0) this.scenery.step(dt);
    this.scenery.draw(this.ctx);
  }
}

@ComponentV2
export struct MeditationScene {
  @Param @Require meditation: Meditation;
  @Param topInset: number = 36;
  @Param bottomInset: number = 0;
  @Param active: boolean = true;
  @Param motion: boolean = true;
  @Param dark: boolean = false;
  @Local private areaWidth: number = 360;
  @Local private areaHeight: number = 760;
  @Local private mix: SceneMix = new SceneMix();
  @Local private audioFailed: boolean = false;
  @Local private detailed: boolean = false;
  private prefs?: preferences.Preferences;
  private playing: boolean = false;
  private readonly panels: ScenePanel[] = [new ScenePanel(), new ScenePanel(), new ScenePanel()];
  @Local private center: number = 0;
  @Local private slide: number = 0;
  private settling: boolean = false;
  private transitionId: number = 0;
  private ready: boolean = false;
  private timer: number = -1;
  private clockTimer: number = -1;
  private fadeTimer: number = -1;
  private lastFrame: number = 0;
  private time: number = 0;
  private breathStart: number = 0;
  private readonly swipe: SceneSwipe = new SceneSwipe();

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context) {
      void this.meditation.connect(context);
      try {
        this.prefs = preferences.getPreferencesSync(context, { name: 'pigo_river' });
        const saved = this.prefs.hasSync('sceneMix') ? this.prefs.getSync('sceneMix', []) as number[] :
          migrateMix(this.prefs.getSync('mix', []) as number[]);
        this.mix.restore(this.prefs.getSync('scene', '') as string, saved, this.prefs.getSync('muted', true) !== false);
        if (this.meditation.stage === 'home') {
          const minutes = this.prefs.getSync('minutes', 5) as number;
          this.meditation.minutes = DURATIONS.includes(minutes) ? minutes : 5;
          this.meditation.guided = this.prefs.getSync('guided', true) !== false;
        }
      } catch { /* Local sound preferences are optional. */ }
    }
  }

  aboutToDisappear(): void {
    this.meditation.background();
    this.clearClock();
    this.ready = false;
    this.stop();
    this.meditation.mixer = false;
    if (this.meditation.stage === 'watch' || this.meditation.stage === 'breathe') this.meditation.stage = 'home';
  }

  private clearClock(): void {
    if (this.clockTimer !== -1) clearInterval(this.clockTimer);
    this.clockTimer = -1;
  }

  private advanceClock(): void {
    const now = Date.now();
    if (this.meditation.tick(now)) void this.meditation.finish(now);
  }

  @Monitor('active', 'meditation.stage')
  private syncClock(): void {
    this.clearClock();
    if (!this.active) {
      this.meditation.background();
    } else if (this.meditation.stage === 'running') {
      this.advanceClock();
      if (this.meditation.stage === 'running') {
        this.clockTimer = setInterval(() => { this.advanceClock(); }, 100);
      }
    }
  }

  private resetSlide(): void {
    this.swipe.cancel();
    this.transitionId++;
    this.settling = false;
    this.slide = 0;
  }

  private stop(): void {
    this.resetSlide();
    if (this.timer !== -1) clearInterval(this.timer);
    this.timer = -1;
    this.panels[this.center].scenery?.release(true);
    this.stopSound();
  }

  private stopSound(): void {
    if (this.fadeTimer !== -1) clearTimeout(this.fadeTimer);
    this.fadeTimer = -1;
    if (this.playing) stopRiverAudio();
    this.playing = false;
  }

  private fadeSound(): void {
    if (!this.playing || this.fadeTimer !== -1) return;
    setRiverMix(new Array<number>(SOUNDS.length + 2).fill(0));
    this.fadeTimer = setTimeout(() => { this.stopSound(); }, 500);
  }

  private syncSound(): void {
    if (this.meditation.stage === 'record' && !this.mix.muted) {
      this.mix.muted = true;
      this.saveMix();
    }
    if (!this.active) { this.stopSound(); return; }
    if (this.mix.muted || this.meditation.stage === 'paused' ||
      !this.mix.levels.some((n: number): boolean => n > 0)) {
      this.audioFailed = false;
      this.fadeSound();
      return;
    }
    // The last two native channels were reserved for raft speed and paddle strokes.
    if (this.fadeTimer !== -1) {
      clearTimeout(this.fadeTimer);
      this.fadeTimer = -1;
    }
    const mix = this.mix.levels.map((level: number): number => level / 100);
    mix.push(0, 0);
    setRiverMix(mix);
    if (!this.playing) this.playing = startRiverAudio();
    this.audioFailed = !this.playing;
  }

  private saveMix(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('scene', this.mix.current().name);
      this.prefs.putSync('muted', this.mix.muted);
      this.prefs.putSync('sceneMix', this.mix.levels);
      this.prefs.putSync('minutes', this.meditation.minutes);
      this.prefs.putSync('guided', this.meditation.guided);
      void this.prefs.flush().catch((): void => {});
    } catch { /* Keep the live mix even if the preferences cannot be written. */ }
  }

  @Monitor('active', 'motion', 'meditation.stage', 'meditation.mixer')
  private syncAnimation(): void {
    if (!this.ready || !this.active) {
      this.stop();
      return;
    }
    this.resetSlide();
    if (this.meditation.mixer || !this.motion) this.panels[this.center].scenery?.release(true);
    this.syncSound();
    if (this.timer !== -1) clearInterval(this.timer);
    this.timer = -1;
    if (this.notebook() || this.meditation.stage === 'paused') return;
    this.lastFrame = Date.now();
    this.frame();
    if (!this.meditation.mixer && (this.motion || this.meditation.stage === 'breathe')) {
      this.timer = setInterval(() => this.frame(), this.motion ? 42 : 100);
    }
  }

  private frame(): void {
    const now = Date.now();
    const dt = Math.max(0, (now - this.lastFrame) / 1000);
    this.time += dt;
    this.lastFrame = now;
    if (this.meditation.stage === 'breathe') {
      this.meditation.elapsed = Math.floor((this.time - this.breathStart) * 10);
    }
    if (this.motion || this.timer === -1) {
      for (let i = 0; i < this.panels.length; i++) {
        const offset = panelOffset(i, this.center);
        if (offset === 0 || offset * this.slide < 0 || (this.settling && this.slide === 0)) {
          this.panels[i].render(this.sceneIndex(i), this.motion ? Math.min(.15, dt) : 0);
        }
      }
    }
  }

  private sceneIndex(panel: number): number {
    return (this.mix.index + panelOffset(panel, this.center) + PRESETS.length) % PRESETS.length;
  }

  private selectScene(index: number): void {
    this.resetSlide();
    const previous = this.mix.index;
    this.mix.select(index);
    if (this.mix.index !== previous) usageStats.record('scene');
    if (this.ready) {
      for (let i = 0; i < this.panels.length; i++) {
        const index = this.sceneIndex(i);
        if (this.panels[i].index !== index) this.panels[i].render(index, 0);
      }
    }
    this.syncSound();
    this.saveMix();
  }

  private settle(direction: number): void {
    if (this.settling) return;
    this.swipe.cancel();
    if (!this.motion) {
      if (direction !== 0) this.selectScene(this.mix.index + direction);
      return;
    }
    if (direction === 0 && this.slide === 0) return;
    const id = ++this.transitionId;
    this.settling = true;
    const duration = direction === 0 ? 240 : Math.round(220 + 160 * Math.abs(direction + this.slide));
    this.getUIContext().animateTo({
      duration, curve: Curve.Friction,
      onFinish: () => {
        if (id !== this.transitionId) return;
        this.settling = false;
        if (direction !== 0) {
          this.center = (this.center + direction + 3) % 3;
          this.selectScene(this.mix.index + direction);
        }
      }
    }, () => { this.slide = -direction; });
  }

  private interact(event: TouchEvent): void {
    const panel = this.panels[this.center];
    const scenery = panel.scenery;
    const ctx = panel.ctx;
    if (!this.ready || !this.active || this.meditation.mixer || this.settling || !scenery ||
      this.meditation.stage === 'running' || this.meditation.stage === 'paused' ||
      ctx.width <= 0 || ctx.height <= 0) return;
    if (event.type === TouchType.Cancel || event.touches.length > 1) {
      scenery.release(true);
      this.settle(0);
    } else if (event.type === TouchType.Up) {
      const point = event.changedTouches[0];
      const direction = point ? this.swipe.end(point.x * 1000 / ctx.width, point.y * 1000 / ctx.height, Date.now()) : 0;
      scenery.release(!this.motion || direction !== 0);
      this.settle(direction);
    } else if (event.touches.length === 1) {
      const point = event.touches[0];
      const x = point.x * 1000 / ctx.width;
      const y = point.y * 1000 / ctx.height;
      const down = event.type === TouchType.Down;
      if (down) this.swipe.begin(x, y, Date.now());
      else {
        const offset = this.swipe.move(x, y, Date.now());
        if (this.motion) this.slide = offset;
      }
      if (this.slide === 0) scenery.touch(x, y, down);
    }
    if (!this.motion && panel.scenery === scenery) scenery.draw(ctx);
  }

  private ink(): string {
    return this.dark ? '#D8E3D6' : '#345349';
  }

  private paper(): string {
    return this.dark ? '#1C302E' : '#FAF9F1';
  }

  private available(): number {
    return Math.max(0, this.areaHeight - this.topInset - this.bottomInset - (this.homeLayout() ? 74 : 0));
  }

  private homeLayout(): boolean {
    return this.meditation.stage === 'home' || this.meditation.stage === 'setup';
  }

  private notebook(): boolean {
    return this.meditation.writing() || this.meditation.stage === 'history';
  }

  private timed(): boolean {
    return this.meditation.stage === 'running' || this.meditation.stage === 'paused';
  }

  private gap(): number {
    return Math.min(54, this.available() * .072);
  }

  private compact(): boolean {
    return this.available() < 440 && this.areaWidth > 510;
  }

  private diameter(): number {
    if (this.compact()) return Math.max(48, Math.min(this.areaWidth - 288, this.available() * .8));
    const reserved = this.homeLayout() || this.timed() ? 250 : 142;
    return Math.max(48, Math.min(470, this.areaWidth * .8, this.available() - 2 * this.gap() - reserved));
  }

  @Builder
  arrow(direction: number) {
    Button({ type: ButtonType.Circle }) {
      Image($r('app.media.ic_chevron')).width(22).height(22).fillColor(this.ink())
        .rotate({ angle: direction < 0 ? 90 : -90 }).opacity(.7)
    }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
      .id(direction < 0 ? 'scene-prev' : 'scene-next')
      .accessibilityText(direction < 0 ? '上一个场景' : '下一个场景')
      .onClick(() => { this.settle(direction); })
  }

  @Builder
  titleRow() {
    Column({ space: 4 }) {
      Row({ space: 12 }) {
        this.arrow(-1)
        Row({ space: 6 }) {
          Text(this.mix.current().name).fontFamily($r('app.string.reading_font')).letterSpacing(6)
            .fontSize(26).fontColor(this.ink())
          Image($r('app.media.ic_lotus')).width(16).height(19).padding(2)
            .fillColor('#FCF3D9').backgroundColor('#AE5740').borderRadius(3)
        }
        this.arrow(1)
      }
      Text(this.mix.current().hint + ' · 左右滑动换景').fontSize(13).letterSpacing(1).fontColor(this.ink()).opacity(.76)
    }.height(68).opacity(this.meditation.stage === 'home' ? 1 : 0)
      .animation({ duration: this.motion ? 350 : 0 })
      .hitTestBehavior(this.meditation.stage === 'home' ? HitTestMode.Default : HitTestMode.BLOCK_DESCENDANTS)
      .accessibilityLevel(this.meditation.stage === 'home' ? 'auto' : 'no-hide-descendants')
  }

  private ringScale(): number {
    return this.motion ? 1.075 + (this.meditation.breathScale() - .68) * .38 : 1.1;
  }

  @Builder
  scenePanel(panel: number) {
    Stack() {
      Stack() {
        Image($rawfile(PRESETS[this.sceneIndex(panel)].art)).width('100%').height('100%').objectFit(ImageFit.Cover)
        Canvas(this.panels[panel].ctx).width('100%').height('100%')
          .onReady(() => {
            this.panels[panel].render(this.sceneIndex(panel), 0);
            if (panel === this.center) {
              this.ready = true;
              this.syncClock();
              this.syncAnimation();
            }
          })
      }.width('100%').height('100%')
        // The artwork travels a little slower than the moving edge.
        .translate({ x: -.18 * (panelOffset(panel, this.center) + this.slide) * this.diameter() })
    }.width('100%').height('100%').clip(true)
      .translate({ x: (panelOffset(panel, this.center) + this.slide) * this.diameter() })
      .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
  }

  @Builder
  pond() {
    Stack() {
      if (this.meditation.stage === 'breathe' || (this.meditation.stage === 'running' && this.meditation.guided)) {
        Column().width(this.diameter()).height(this.diameter())
          .backgroundColor(this.dark ? '#244DE6BB' : '#1837977B')
          .border({ width: 3.2, radius: this.diameter() / 2, color: this.dark ? '#9FF4D2' : '#287964' })
          .borderRadius(this.diameter() / 2)
          .shadow({ radius: 10, color: this.dark ? '#8064F7BA' : '#6044AD8A' })
          .scale({ x: this.ringScale(), y: this.ringScale() })
          .opacity(this.motion ? this.meditation.breathScale() : (this.meditation.elapsed % 100 < 40 ? 1 : .62))
          .animation({ duration: this.motion ? 110 : 0, curve: Curve.Linear })
          .hitTestBehavior(HitTestMode.None)
      }
      Stack() {
        this.scenePanel(0)
        this.scenePanel(1)
        this.scenePanel(2)
      }.width(this.diameter()).height(this.diameter()).borderRadius(this.diameter() / 2).clip(true)
        .onTouch((event: TouchEvent) => { this.interact(event); })
        .hitTestBehavior(HitTestMode.Block)
        .opacity(this.dark ? .81 : 1)
        .shadow({ radius: 20, offsetY: 7, color: '#18345E49' })
    }.width(this.diameter() + 14).height(this.diameter() + 14)
      .border({ width: .8, radius: this.diameter() / 2 + 7, color: this.dark ? '#57736B' : '#A9B6A0' })
      .id('meditation-pond').accessibilityText(this.mix.current().name + '，' + this.mix.current().hint + '，左右滑动换景')
  }

  private toolLabel(id: string): string {
    if (id === 'river-mix') return this.audioFailed ? '重试' : (this.mix.muted ? '声音' : '伴音中');
    return id === 'pond-breathe' ? '呼吸' : '清屏';
  }

  @Builder
  tool(icon: Resource, id: string) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 6 }) {
        Image(icon).width(21).height(21)
        Text(this.toolLabel(id)).fontSize(13).fontColor(this.ink()).letterSpacing(1)
      }
    }.id(id).accessibilityText(this.toolLabel(id)).height(60).width(68).padding(0).borderRadius(20)
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        if (id === 'river-mix') {
          this.detailed = false;
          this.meditation.mixer = true;
          usageStats.record('mix');
        } else if (id === 'pond-breathe') {
          this.breathStart = this.time;
          this.meditation.elapsed = 0;
          this.meditation.stage = 'breathe';
          usageStats.record('breathe');
        } else {
          this.meditation.stage = 'watch';
        }
      })
  }

  @Builder
  controls() {
    Stack() {
      if (this.meditation.stage === 'home' && !this.compact() && this.gap() >= 32 &&
        !this.mix.muted && !this.audioFailed) {
        Text(soundLabel(this.mix.levels, false)).fontSize(12).fontColor(this.ink()).opacity(.78)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: this.diameter() }).translate({ y: -30 - this.gap() / 2 })
          .hitTestBehavior(HitTestMode.None)
      }
      Row({ space: 18 }) {
        this.tool($r('app.media.ic_pond_sound'), 'river-mix')
        this.tool($r('app.media.ic_pond_breathe'), 'pond-breathe')
        this.tool($r('app.media.ic_pond_focus'), 'pond-watch')
      }.opacity(this.meditation.stage === 'home' ? 1 : 0)
        .animation({ duration: this.motion ? 350 : 0 })
        .hitTestBehavior(this.meditation.stage === 'home' ? HitTestMode.Default : HitTestMode.BLOCK_DESCENDANTS)
        .accessibilityLevel(this.meditation.stage === 'home' ? 'auto' : 'no-hide-descendants')
      if (this.meditation.stage === 'breathe') {
        Text(this.meditation.elapsed % 100 < 40 ? '吸气' : '呼气')
          .fontFamily($r('app.string.reading_font')).fontSize(20).fontColor(this.ink()).letterSpacing(5)
          .opacity(this.motion ? this.meditation.breathScale() : 1)
      }
    }.height(60)
  }

  @Builder
  presetRow(start: number) {
    Row({ space: 4 }) {
      ForEach(PRESETS.slice(start, start + 5), (p: SoundPreset, i: number) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 4 }) {
            Image($rawfile(p.art)).width(38).height(38).borderRadius(19).objectFit(ImageFit.Cover)
            Text(p.name).fontSize(13).fontColor(this.mix.index === start + i ? '#FCF9EB' : this.ink())
          }
        }.layoutWeight(1).height(72).padding(0).borderRadius(16)
          .backgroundColor(this.mix.index === start + i ? '#426E61' : Color.Transparent)
          .id(`scene-preset-${start + i}`).accessibilityText(p.name + '，' + soundLabel(p.levels, false))
          .accessibilitySelected(this.mix.index === start + i)
          .onClick(() => { this.selectScene(start + i); })
      }, (p: SoundPreset): string => p.name)
    }.width('100%')
  }

  @Builder
  track(index: number) {
    Row({ space: 8 }) {
      Text(SOUNDS[index]).fontSize(14).width(64).fontColor(this.ink())
      Slider({ value: this.mix.levels[index], min: 0, max: 100, step: 1 })
        .id(`river-track-${index}`).layoutWeight(1).height(44)
        .selectedColor('#689887').trackColor('#3983A18D').blockColor(this.ink())
        .blockSize({ width: 15, height: 15 }).accessibilityText(SOUNDS[index])
        .onChange((value: number, mode: SliderChangeMode) => {
          this.mix.setLevel(index, value);
          this.syncSound();
          if (mode !== SliderChangeMode.Moving) this.saveMix();
        })
      Text(`${this.mix.levels[index]}%`).fontSize(12).fontColor(this.ink()).width(36).textAlign(TextAlign.End)
    }.width('100%')
  }

  @Builder
  mixer() {
    Column({ space: 14 }) {
      Row() {
        Text(this.mix.current().name + ' · 自然声').fontSize(19).fontColor(this.ink()).fontFamily($r('app.string.reading_font'))
        Blank()
        Button(this.audioFailed ? '重试' : (this.mix.muted ? '播放' : '静音'))
          .id('river-mute').height(40).fontSize(14).backgroundColor('#1883A18D').fontColor(this.ink())
          .onClick(() => {
            if (this.mix.muted || this.audioFailed) this.mix.play();
            else this.mix.muted = true;
            this.syncSound();
            this.saveMix();
          })
      }.width('100%')
      Column({ space: 4 }) {
        this.presetRow(0)
        this.presetRow(5)
      }.width('100%')
      Text(soundLabel(this.mix.levels, false)).fontSize(13).fontColor(this.ink()).opacity(.84)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center)
      if (this.detailed) {
        Scroll() {
          Column() {
            Button('恢复' + this.mix.current().name + '预设').height(40).fontSize(14)
              .backgroundColor('#1883A18D').fontColor(this.ink()).id('scene-reset')
              .onClick(() => { this.selectScene(this.mix.index); })
            ForEach(CATEGORIES, (category: SoundCategory) => {
              Text(category.name).fontColor(this.ink()).fontSize(13).opacity(.72).margin({ top: 12 })
              ForEach(category.tracks, (index: number) => { this.track(index) }, (i: number): string => i.toString())
            }, (category: SoundCategory): string => category.name)
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.height(Math.min(320, this.areaHeight * .36)).scrollBar(BarState.Auto)
      }
      Row({ space: 10 }) {
        Button(this.detailed ? '收起' : '自定义').height(44).layoutWeight(1).fontSize(15)
          .backgroundColor(Color.Transparent).fontColor(this.ink()).id('pond-custom')
          .onClick(() => { this.detailed = !this.detailed; })
        Button('完成').id('river-mix-done').layoutWeight(1).height(44).fontSize(15)
          .backgroundColor('#426E61').fontColor('#FCF9EB')
          .onClick(() => { this.meditation.mixer = false; })
      }.width('100%')
    }.width('100%').padding(20).borderRadius(24).backgroundColor(this.paper())
  }

  private openSetup(): void {
    if (this.meditation.error && !this.meditation.ready) {
      const context = this.getUIContext().getHostContext();
      if (context) void this.meditation.connect(context);
    } else if (this.meditation.ready) {
      this.meditation.stage = 'setup';
    }
  }

  @Builder
  launch() {
    Button(this.meditation.error || (this.meditation.minutes ? '冥想 ' + this.meditation.minutes + ' 分钟' : '自由冥想'))
      .id('meditation-setup').height(46).width(224).fontSize(16).fontColor('#FCF9EB')
      .backgroundColor('#426E61').enabled(this.meditation.ready || !!this.meditation.error)
      .onClick(() => { this.openSetup(); })
  }

  @Builder
  setup() {
    Column({ space: 16 }) {
      Row() {
        Text('冥想时间').fontFamily($r('app.string.reading_font')).fontSize(22).fontColor(this.ink())
        Blank()
        Button('取消').height(44).fontSize(14).fontColor(this.ink()).backgroundColor(Color.Transparent)
          .onClick(() => { this.meditation.back(); })
      }.width('100%')
      Image($rawfile(this.mix.current().art)).width(100).height(100).borderRadius(50).objectFit(ImageFit.Cover)
      Row({ space: 5 }) {
        ForEach(DURATIONS, (value: number) => {
          Button(value ? value + ' 分' : '自由').id('meditation-minutes-' + value)
            .height(44).layoutWeight(1).fontSize(14).padding(0)
            .backgroundColor(this.meditation.minutes === value ? '#426E61' : '#2083A18D')
            .fontColor(this.meditation.minutes === value ? '#FCF9EB' : this.ink())
            .accessibilitySelected(this.meditation.minutes === value)
            .onClick(() => { this.meditation.minutes = value; this.saveMix(); })
        }, (value: number): string => value.toString())
      }.width('100%')
      Row({ space: 10 }) {
        Text('声音').fontSize(16).fontColor(this.ink())
        Text(this.mix.current().name + ' · ' + soundLabel(this.mix.levels, this.mix.muted))
          .fontSize(14).fontColor(this.ink()).opacity(.8).textAlign(TextAlign.End)
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Image($r('app.media.ic_chevron')).width(16).height(16).fillColor(this.ink()).rotate({ angle: -90 })
      }.width('100%').constraintSize({ minHeight: 44 }).id('meditation-setup-sound')
        .onClick(() => { this.detailed = false; this.meditation.mixer = true; usageStats.record('mix'); })
      Row() {
        Text('呼吸引导').fontSize(16).fontColor(this.ink())
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.meditation.guided }).selectedColor('#426E61')
          .id('meditation-guidance').accessibilityText('呼吸引导')
          .onChange((enabled: boolean) => { this.meditation.guided = enabled; this.saveMix(); })
      }.width('100%').height(44)
      Button('开始冥想').id('meditation-start').width('100%').height(48).fontSize(16)
        .backgroundColor('#426E61').fontColor('#FCF9EB')
        .onClick(() => {
          this.meditation.start(Date.now(), this.mix.current().name, soundLabel(this.mix.levels, this.mix.muted || this.audioFailed));
        })
    }.padding(20).width('100%').borderRadius(24).backgroundColor(this.paper())
  }

  @Builder
  timerControls() {
    Column({ space: 8 }) {
      Text(this.meditation.timerText()).fontSize(34).fontWeight(FontWeight.Medium).fontColor(this.ink()).id('meditation-clock')
      if (this.meditation.stage === 'running') {
        Text(this.meditation.guided ? (this.meditation.elapsed % 100 < 40 ? '吸气' : '呼气') : '自由呼吸')
          .fontFamily($r('app.string.reading_font')).fontSize(18).letterSpacing(4).fontColor(this.ink())
        Button('暂停').height(46).width(152).backgroundColor('#2083A18D').fontColor(this.ink())
          .id('meditation-pause').onClick(() => { this.meditation.pause(Date.now()); })
      } else {
        Text(this.meditation.recovered ? '上次冥想已暂停' : '已暂停').fontSize(15).fontColor(this.ink())
        Row({ space: 8 }) {
          Button('继续').height(46).fontSize(15).width(92).backgroundColor('#426E61').fontColor('#FCF9EB')
            .id('meditation-resume').onClick(() => { this.meditation.resume(Date.now()); })
          Button('结束并记录').height(46).fontSize(15).width(116).backgroundColor('#2083A18D').fontColor(this.ink())
            .id('meditation-finish').onClick(() => { void this.meditation.finish(Date.now()); })
        }
        Button('放弃本次').height(44).fontSize(14).fontColor(this.ink()).backgroundColor(Color.Transparent)
          .id('meditation-abandon').onClick(() => { this.meditation.confirm = 'abandon'; })
      }
      if (this.meditation.error) {
        Text(this.meditation.error).fontSize(13).fontColor(this.ink())
      }
    }.width(244).enabled(!this.meditation.saving)
  }

  @Builder
  organizer() {
    Column({ space: 14 }) {
      Text(this.meditation.proposal ? '整理预览' : 'AI 整理')
        .fontFamily($r('app.string.reading_font')).fontSize(20).fontColor(this.ink())
      if (this.meditation.organizing) {
        LoadingProgress().width(28).height(28).color(this.ink())
        Text('正在整理随记…').fontSize(15).fontColor(this.ink())
      } else if (this.meditation.proposal) {
        if (this.meditation.proposal === this.meditation.note.trim()) {
          Text('整理结果与原文相同。').fontSize(15).fontColor(this.ink())
        } else {
          Text(this.meditation.proposal).width('100%').fontSize(16).lineHeight(26).fontColor(this.ink())
          Button('采用并继续编辑').id('meditation-ai-apply').height(46).width('100%')
            .backgroundColor('#426E61').fontColor('#FCF9EB')
            .onClick(() => { this.meditation.applyProposal(); })
        }
      } else {
        if (this.meditation.organizeError) {
          Text(this.meditation.organizeError).fontSize(14).fontColor(this.dark ? '#FFC5B6' : '#9F432F')
        }
        Text('仅将这篇随记的正文发送至阿里云百炼，帮你理顺语句、分段。预览后由你决定是否采用。')
          .fontSize(15).lineHeight(24).fontColor(this.ink())
        Button(this.meditation.organizeError ? '重新发送并整理' : '发送并整理')
          .id('meditation-ai-send').width('100%').height(46).backgroundColor('#426E61').fontColor('#FCF9EB')
          .onClick(() => { void this.meditation.organize(); })
      }
      Button(this.meditation.proposal ? '保留原文' : '返回编辑').id('meditation-ai-dismiss')
        .width('100%').height(44).backgroundColor('#2083A18D').fontColor(this.ink())
        .onClick(() => { this.meditation.back(); })
    }.padding(20).width('100%').borderRadius(24).backgroundColor(this.paper())
  }

  @Builder
  confirmation() {
    Column({ space: 12 }) {
      Text(this.meditation.confirm === 'leave' ? '保存这次修改吗？' :
        (this.meditation.confirm === 'abandon' ? '放弃本次冥想？' : '删除这次冥想和随记？'))
        .fontFamily($r('app.string.reading_font')).fontSize(20).fontColor(this.ink()).margin({ bottom: 6 })
      if (this.meditation.confirm === 'leave') {
        Button('保存离开').width('100%').height(46).backgroundColor('#426E61').fontColor('#FCF9EB')
          .onClick(() => { void this.meditation.closeEntry(); })
      }
      Button(this.meditation.confirm === 'leave' ? '继续写' : '取消')
        .width('100%').height(44).backgroundColor('#2083A18D').fontColor(this.ink())
        .onClick(() => { this.meditation.confirm = ''; })
      Button(this.meditation.confirm === 'leave' ? '放弃修改' :
        (this.meditation.confirm === 'abandon' ? '确认放弃' : '确认删除'))
        .id('meditation-confirm-discard').height(44).backgroundColor(Color.Transparent)
        .fontColor(this.dark ? '#FFC5B6' : '#9F432F')
        .onClick(() => {
          if (this.meditation.confirm === 'leave') void this.meditation.closeEntry(true);
          else void this.meditation.remove();
        })
    }.padding(20).width('100%').borderRadius(24).backgroundColor(this.paper())
  }

  @Builder
  scenery() {
    if (this.compact()) {
      Row({ space: 24 }) {
        this.pond()
        if (this.timed()) {
          this.timerControls()
        } else if (this.meditation.stage !== 'watch') {
          Column({ space: 8 }) {
            if (this.homeLayout()) {
              this.titleRow()
            }
            this.controls()
            if (this.homeLayout()) {
              this.launch()
            }
          }
        }
      }.translate({ y: (this.topInset - this.bottomInset - (this.homeLayout() ? 74 : 0)) / 2 })
        .hitTestBehavior(HitTestMode.None)
    } else {
      Column({ space: this.gap() }) {
        if (!this.timed()) {
          this.titleRow()
        }
        this.pond()
        if (this.timed()) {
          this.timerControls()
        } else {
          Column({ space: 12 }) {
            this.controls()
            if (this.homeLayout()) {
              this.launch()
            }
          }
        }
      }.width('100%')
        .translate({ y: (this.topInset - this.bottomInset - (this.homeLayout() ? 42 : 0)) / 2 })
        .animation({ duration: this.motion ? 460 : 0, curve: Curve.EaseInOut })
        .hitTestBehavior(HitTestMode.None)
    }
    if (this.meditation.stage === 'home') {
      Button('记录').id('meditation-history').height(44).fontSize(15).fontColor(this.ink())
        .backgroundColor(Color.Transparent).position({ right: 10, top: this.topInset + 4 })
        .enabled(this.meditation.ready).onClick(() => { void this.meditation.showHistory(); })
    }
  }

  build() {
    Stack() {
      if (this.meditation.stage === 'watch' || this.meditation.stage === 'breathe') {
        Column().width('100%').height('100%').id('pond-exit')
          .accessibilityText('轻点圈外退出').onClick(() => { this.meditation.back(); })
      }
      Stack() {
        this.scenery()
      }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
        .visibility(this.notebook() ? Visibility.Hidden : Visibility.Visible)
      if (this.notebook()) {
        Column() {
          MeditationNotebook({ meditation: this.meditation, ink: this.ink(), paper: this.paper(),
            topInset: this.topInset, bottomInset: this.bottomInset, dark: this.dark })
        }.width('100%').height('100%').backgroundColor(this.paper())
      }
      if (this.meditation.mixer || this.meditation.stage === 'setup' || this.meditation.confirm !== '') {
        Column().width('100%').height('100%').backgroundColor('#66152B26')
          .onClick(() => { this.meditation.back(); })
        Scroll() {
          if (this.meditation.mixer) {
            this.mixer()
          } else if (this.meditation.stage === 'setup') {
            this.setup()
          } else if (this.meditation.confirm === 'organize') {
            this.organizer()
          } else {
            this.confirmation()
          }
        }.width('92%').constraintSize({ maxWidth: 384, maxHeight: '85%' }).scrollBar(BarState.Off)
      }
    }.width('100%').height('100%')
      .linearGradient({ direction: GradientDirection.Bottom, colors: [
        [this.paper(), 0], [this.dark ? '#112826' : this.mix.current().tint, 1]
      ] })
      .animation({ duration: this.motion ? 350 : 0, curve: Curve.EaseOut })
      .onAreaChange((_oldArea: Area, area: Area) => {
        this.areaWidth = Number(area.width);
        this.areaHeight = Number(area.height);
      })
  }
}
