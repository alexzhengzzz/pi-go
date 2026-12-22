import { PiGoPageStore } from '../model/PiGoPageStore';
import { themedCardSurface } from '../Immersive';
import { SakuraPetals } from './SakuraPetals';
import { DeepSeaScene } from './DeepSeaScene';
import { InkScene } from './InkScene';
import { SaharaScene } from './SaharaScene';
import { SunsetScene } from './SunsetScene';
import { Companion } from '../CredentialVault';
import {
  APPEARANCE_MODES,
  AppearanceMode,
  PURE_COLOR_PRESETS,
  PURE_THEME_PREFIX,
  PureColorPreset,
  THEME_STYLES,
  ThemePalette,
  ThemeStyle,
  appearanceMode,
  isCustomPureTheme,
  isPureTheme,
  pureColorHue,
  pureSwatchForHue,
  pureThemeIdFromHue,
  themePalette,
  themeStyle
} from '../Appearance';
import { HuaweiProfile } from '../HuaweiProfile';
import { CloudComputer } from '../AccountSync';
import { connectionLabel } from '../CompanionCheck';
import { ComputerGroup, computerGroups, computerGroupTitle } from '../ComputerGroups';
import { parentPageTransition, subPageTransition } from './PageTransitions';
import { UsageView } from './UsageView';
import { TaskPanel } from './TaskPanel';

@Extend(Button)
function chatAction() {
  .backgroundColor($r('app.color.pigo_control'))
  .fontColor($r('app.color.pigo_text'))
  .fontSize(14)
  .fontWeight(FontWeight.Medium)
  .borderRadius(8)
}

@ComponentV2
export struct SettingsView {
  @Param @Require store: PiGoPageStore;
  @Param active: boolean = true;

  private online(address: string): boolean {
    if (this.store.takeoverConsoleOpen && this.store.base === address) return this.store.session.reachable;
    return this.store.feed.state.onlineAddresses.includes(address);
  }

  private groupOnline(group: ComputerGroup): boolean {
    return group.connections.some((record: Companion): boolean => this.online(record.address));
  }

  private connectionSummary(): string {
    const groups = computerGroups(this.store.computers);
    const count = groups.filter((group: ComputerGroup): boolean => this.groupOnline(group)).length;
    return `${count} / ${groups.length} 台在线`;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.store.minePage === 'computers') {
        Scroll() {
          Column({ space: 12 }) {
            if (!this.store.addingComputer) {
              this.computerList()
              this.cloudComputerList()
            }
            if (this.store.addingComputer || !this.store.computers.length) {
              this.pairingForm()
            } else {
              Button('添加电脑').chatAction().id('add-computer').width('100%').height(46)
                .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
                .enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
                .onClick(() => { this.store.addComputerConnection(); })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).transition(subPageTransition(this.store.themeMotionEnabled))
      } else if (this.store.minePage === 'theme') {
        Scroll() {
          Column({ space: 12 }) {
            this.themeSettings()
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).transition(subPageTransition(this.store.themeMotionEnabled))
      } else if (this.store.minePage === 'automation') {
        if (this.store.isPaired) {
          Column() {
            TaskPanel({ store: this.store })
          }.width('100%').height('100%').transition(subPageTransition(this.store.themeMotionEnabled))
        } else {
          Column({ space: 14 }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.clock')).fontSize(28).fontColor([this.store.accent()])
            }.width(56).height(56).borderRadius(16).backgroundColor(this.store.accentTint())
            Text('请先配对电脑').fontFamily($r('app.string.reading_font')).fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
            Text('配对并连接电脑后，即可在此管理定时任务与提醒源。')
              .fontSize(14).fontColor($r('app.color.pigo_muted')).textAlign(TextAlign.Center).lineHeight(22)
              .constraintSize({ maxWidth: 300 })
            Button('去配对电脑').chatAction().id('automation-pair-computer').height(44).padding({ left: 22, right: 22 })
              .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
              .onClick(() => { this.store.openComputers(); })
          }.width('100%').height('100%').justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
            .padding({ left: 24, right: 24, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
            .transition(subPageTransition(this.store.themeMotionEnabled))
        }
      } else if (this.store.minePage === 'notifications') {
        Scroll() {
          Column({ space: 12 }) {
            this.systemPushSettings()
            this.liveViewSettings()
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).transition(subPageTransition(this.store.themeMotionEnabled))
      } else if (this.store.minePage === 'usage') {
        UsageView({ store: this.store }).transition(subPageTransition(this.store.themeMotionEnabled))
      } else if (this.store.minePage === 'advanced') {
        Scroll() {
          Column({ space: 12 }) {
            this.advancedSettings()
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).transition(subPageTransition(this.store.themeMotionEnabled))
      } else {
        Scroll() {
          Column() {
            this.profileCard()
            this.mineEntry('computers', '电脑管理', this.store.isPaired ?
              this.connectionSummary() :
              (this.store.computers.length ? `${computerGroups(this.store.computers).length} 台电脑` : '配对并连接电脑'))
            this.mineEntry('automation', '自动化设置', this.store.isPaired ? '定时任务、提醒源' : '请先配对电脑')
            this.mineEntry('theme', '系统主题', `${themeStyle(this.store.themeId).label} · ${appearanceMode(this.store.modeId).label}`)
            this.mineEntry('notifications', '通知', '系统推送、任务实况窗')
            this.mineEntry('usage', '使用统计', this.store.usage.enabled ? '本机使用次数与活跃天数' : '已停止记录')
            this.mineEntry('advanced', '高级', '会话接管控制台与连接策略')
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: this.store.topContentClearance(), bottom: this.store.bottomContentClearance() })
        }.width('100%').height('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring).transition(parentPageTransition(this.store.themeMotionEnabled))
      }
    }.layoutWeight(1).width('100%')
  }
  @Builder
  advancedSettings() {
    Column({ space: 14 }) {
      Column({ space: 4 }) {
        Text('会话接管控制台').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        Text('按需唤醒完整的多工作区侧边栏与任意 CLI（pi / codex / agy）双向接管界面。退出后自动释放会话长连接。')
          .fontSize(13).fontColor($r('app.color.pigo_muted')).lineHeight(20)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Button('打开会话接管控制台').chatAction().id('open-takeover-console').width('100%').height(46)
        .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
        .onClick(() => { this.store.enterTakeoverConsole(); })
      Text('提示：也可在首页顶部标题长按 1 秒快速进入，或在带会话引用的卡片详情右上角菜单中「接管此会话」。')
        .fontSize(12).fontColor($r('app.color.pigo_muted')).lineHeight(18)
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  @Builder
  computerConnection(record: Companion, group: ComputerGroup) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 10 }) {
            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(connectionLabel(record))
                  .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
                if (this.online(record.address)) {
                  Text('已连接').fontSize(11).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_success'))
                } else if (this.store.isPaired && this.store.base === record.address && !this.groupOnline(group)) {
                  Text(this.store.feed.state.offlineNames.length ? '正在重连' : '连接中')
                    .fontSize(11).fontColor($r('app.color.pigo_warning'))
                }
              }
              Text(record.address.split('://')[1]).fontSize(12).fontColor($r('app.color.pigo_muted'))
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (this.store.isPaired && this.store.base === record.address) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.store.accent()])
            }
          }.width('100%')
        }.id(`computer-${record.address}`).accessibilityText(`${connectionLabel(record)} ${record.address.split('://')[1]}`)
          .accessibilitySelected(this.store.isPaired && this.store.base === record.address)
          .layoutWeight(1).padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .backgroundColor(this.store.isPaired && this.store.base === record.address ? this.store.accentTint() : $r('app.color.pigo_control'))
          .border({ width: this.store.isPaired && this.store.base === record.address ? 1 : 0, radius: 12, color: this.store.accent() })
          .enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
          .onClick(() => {
            if (!this.store.isPaired || this.store.base !== record.address) this.store.chooseComputer(record);
          })
        if (this.store.removeTarget === record.address) {
          Button('确认移除').chatAction().id('confirm-remove').height(40).enabled(!this.store.session.busy)
            .backgroundColor($r('app.color.pigo_error_panel')).fontColor($r('app.color.pigo_error'))
            .onClick(() => { this.store.removeComputer(record.address); })
          Button('取消').chatAction().height(40).enabled(!this.store.session.busy).onClick(() => { this.store.removeTarget = ''; })
        } else {
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.ic_more')).width(18).height(18).fillColor($r('app.color.pigo_muted'))
          }.id(`remove-${record.address}`).width(40).height(44).padding(0).borderRadius(12)
            .backgroundColor(Color.Transparent)
            .accessibilityText('连接操作')
            .enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
            .bindMenu(this.store.computerConnectionMenu(record))
        }
      }.width('100%')
      if (this.store.moveConnectionAddress === record.address) {
        Column({ space: 6 }) {
          Text('将此连接归到哪台电脑？').fontSize(13).fontColor($r('app.color.pigo_muted')).width('100%')
          ForEach(computerGroups(this.store.computers).filter((other: ComputerGroup): boolean => other.id !== group.id),
            (other: ComputerGroup) => {
              Button(computerGroupTitle(other)).chatAction().id(`move-to-${other.id}`).width('100%').height(40)
                .onClick(() => { this.store.assignComputerConnection(record.address, other); })
            }, (other: ComputerGroup) => `${other.id}|${other.name}`)
          if (group.connections.length > 1) {
            Button('设为独立电脑').chatAction().id('separate-connection').width('100%').height(40)
              .onClick(() => { this.store.assignComputerConnection(record.address); })
          }
          Button('取消').chatAction().width('100%').height(38).onClick(() => { this.store.closeComputerEditors(); })
        }.width('100%').padding(10).borderRadius(12).backgroundColor($r('app.color.launch_background'))
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  private computerMenu(group: ComputerGroup): MenuElement[] {
    return [
      { value: '修改备注', action: () => {
        this.store.closeComputerEditors();
        this.store.computerNameDraft = group.name;
        this.store.renameComputerId = group.id;
      } },
      { value: this.store.residentComputerId === group.id ? '取消常驻' : '设为常驻电脑',
        action: () => { void this.store.setResidentComputer(group.id); } }
    ];
  }

  @Builder
  computerList() {
    ForEach(computerGroups(this.store.computers), (group: ComputerGroup) => {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.computer')).fontSize(20).fontColor([this.store.accent()])
          Row({ space: 6 }) {
            Text(computerGroupTitle(group)).fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
            if (this.store.isPaired) {
              Blank().width(6).height(6).borderRadius(3)
                .backgroundColor(this.groupOnline(group) ? $r('app.color.pigo_success') : $r('app.color.pigo_warning'))
                .accessibilityText(this.groupOnline(group) ? '已连接' : '未连接')
            }
            if (this.store.residentComputerId === group.id) {
              Text('常驻').fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.store.accent())
                .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(5).backgroundColor(this.store.accentTint())
            }
          }.layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(18).fontColor([$r('app.color.pigo_text')])
          }.id(`add-connection-${group.id}`).width(36).height(36).padding(0).borderRadius(10)
            .backgroundColor($r('app.color.pigo_control'))
            .accessibilityText(`为${computerGroupTitle(group)}添加连接`)
            .enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
            .onClick(() => { this.store.addComputerConnection(group.id); })
          Button({ type: ButtonType.Normal }) {
            Image($r('app.media.ic_more')).width(18).height(18).fillColor($r('app.color.pigo_muted'))
          }.id(`computer-menu-${group.id}`).width(36).height(36).padding(0).borderRadius(10)
            .backgroundColor(Color.Transparent).accessibilityText(`${computerGroupTitle(group)}设置`)
            .enabled(!this.store.session.busy && !this.store.removeTarget)
            .bindMenu(this.computerMenu(group))
        }.width('100%')
        if (this.store.renameComputerId === group.id) {
          TextInput({ placeholder: '电脑备注名', text: this.store.computerNameDraft }).id('computer-name-input')
            .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
            .placeholderColor($r('app.color.pigo_muted'))
            .maxLength(40).onChange((value: string) => { this.store.computerNameDraft = value; }).width('100%')
          Row({ space: 8 }) {
            Button('保存').chatAction().id('save-computer-name').height(38)
              .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
              .onClick(() => { this.store.saveComputerName(group.id); })
            Button('取消').chatAction().height(38).onClick(() => { this.store.closeComputerEditors(); this.store.dismissKeyboard(); })
          }.width('100%')
        }
        ForEach(group.connections, (record: Companion) => {
          this.computerConnection(record, group)
        }, (record: Companion) => record.address)
      }.width('100%').padding(14).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    }, (group: ComputerGroup) => `${group.id}|${group.name}|${group.connections.map((record: Companion): string => record.address).join('|')}`)
    if (this.store.removeTarget) {
      Text(this.store.accountSync.state.huaweiProfile ? '移除手机上的配对和账号列表中的连接记录。' : '移除手机上的这条配对记录。')
        .fontSize(12).fontColor($r('app.color.pigo_muted')).width('100%')
    }
  }
  @Builder
  cloudComputerList() {
    if (this.cloudOnlyComputers().length) {
      Text('从账号恢复的连接').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).width('100%')
      ForEach(this.cloudOnlyComputers(), (computer: CloudComputer) => {
        Column({ space: 8 }) {
          Text(`${computer.mode === 'tailscale' ? 'Tailscale' : computer.mode === 'usb' ? 'USB' : computer.mode === 'lan' ? '局域网' : '公网'} · ${computer.address.split('://')[1]}`)
            .fontSize(15).fontColor($r('app.color.pigo_text')).width('100%')
          Row({ space: 8 }) {
            if (this.store.removeTarget === computer.address) {
              Button('从账号移除').chatAction().enabled(!this.store.session.busy)
                .backgroundColor($r('app.color.pigo_error_panel')).fontColor($r('app.color.pigo_error'))
                .onClick(() => { this.store.removeCloudComputer(computer); })
              Button('取消').chatAction().onClick(() => { this.store.removeTarget = ''; })
            } else {
              Button('在本机配对').chatAction().backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
                .enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
                .onClick(() => { this.store.restoreCloudComputer(computer); })
              Button('移除').chatAction().enabled(!this.store.session.busy && !this.store.removeTarget)
                .onClick(() => { this.store.removeTarget = computer.address; })
            }
          }.width('100%')
        }.width('100%').padding(14).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
      }, (computer: CloudComputer) => computer.address)
    }
  }
  @Builder
  pairingForm() {
    Column({ space: 14 }) {
      if (this.store.pairingComputerId) {
        Text(this.pairingComputerTitle()).fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text')).width('100%')
      }
      if (this.store.restoringComputer) {
        Text('请从这台电脑获取新的配对码或配对包。')
          .fontSize(14).fontColor($r('app.color.pigo_text')).width('100%')
      }
      Row({ space: 4 }) {
        Button('USB', { type: ButtonType.Normal }).chatAction().id('usb-transport').layoutWeight(1).height(38).borderRadius(10)
          .accessibilitySelected(this.store.pairingMode === 'usb')
          .backgroundColor(this.store.pairingMode === 'usb' ? this.store.accent() : Color.Transparent)
          .fontColor(this.store.pairingMode === 'usb' ? this.store.accentForeground() : $r('app.color.pigo_muted'))
          .onClick(() => { this.store.selectPairingMode('usb'); })
        Button('局域网', { type: ButtonType.Normal }).chatAction().id('transport').layoutWeight(1).height(38).borderRadius(10)
          .accessibilitySelected(this.store.pairingMode === 'lan')
          .backgroundColor(this.store.pairingMode === 'lan' ? this.store.accent() : Color.Transparent)
          .fontColor(this.store.pairingMode === 'lan' ? this.store.accentForeground() : $r('app.color.pigo_muted'))
          .onClick(() => { this.store.selectPairingMode('lan'); })
        Button('Tailscale', { type: ButtonType.Normal }).chatAction().id('tailscale-transport').layoutWeight(1.5).height(38).borderRadius(10)
          .accessibilitySelected(this.store.pairingMode === 'tailscale')
          .backgroundColor(this.store.pairingMode === 'tailscale' ? this.store.accent() : Color.Transparent)
          .fontColor(this.store.pairingMode === 'tailscale' ? this.store.accentForeground() : $r('app.color.pigo_muted'))
          .onClick(() => { this.store.selectPairingMode('tailscale'); })
        Button('公网', { type: ButtonType.Normal }).chatAction().id('remote-transport').layoutWeight(1).height(38).borderRadius(10)
          .accessibilitySelected(this.store.pairingMode === 'remote')
          .backgroundColor(this.store.pairingMode === 'remote' ? this.store.accent() : Color.Transparent)
          .fontColor(this.store.pairingMode === 'remote' ? this.store.accentForeground() : $r('app.color.pigo_muted'))
          .onClick(() => { this.store.selectPairingMode('remote'); })
      }.width('100%').padding(4).borderRadius(14).backgroundColor($r('app.color.pigo_control'))
        .enabled(!this.store.session.busy && !this.store.removeTarget)
      if (this.store.pairingMode !== 'usb') {
        Text(this.store.pairingMode === 'tailscale' ? '连接 MeshArc 后，输入电脑的 Tailscale 地址和 6 位配对码，也可以扫码。' :
          this.store.pairingMode === 'remote' ? '扫描 Pi Go.app「公网」二维码，或输入公网地址与 6 位配对码。' :
          '扫描 Pi Go.app「局域网」二维码，或直接输入 6 位配对码。').fontSize(14).fontColor($r('app.color.pigo_muted')).width('100%')
        Row({ space: 8 }) {
          Button('扫码配对').chatAction().id(`${this.store.pairingMode}-scan`)
            .layoutWeight(1).height(42)
            .enabled(!this.store.session.busy && !this.store.removeTarget).onClick(() => { void this.store.scanPairingBundle(); })
          if (this.store.pairingMode === 'lan') {
            Button('发现电脑').chatAction().id('lan-discover').height(42)
              .enabled(!this.store.session.busy && !this.store.removeTarget).onClick(() => { void this.store.findLanCompanions(); })
          }
        }.width('100%')
        if (this.store.lanCandidates.length) {
          Text('附近电脑（点击选择）').fontSize(12).fontColor($r('app.color.pigo_muted')).width('100%')
          Scroll() {
            Column({ space: 6 }) {
              ForEach(this.store.lanCandidates, (candidate: string) => {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: 8 }) {
                    Text(candidate.replace(/^https:\/\//, '')).fontSize(14).fontColor($r('app.color.pigo_text')).layoutWeight(1)
                    if (this.store.appState.address === candidate) {
                      SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([this.store.accent()])
                    }
                  }.width('100%')
                }.width('100%').padding({ left: 12, right: 12, top: 8, bottom: 8 }).borderRadius(10)
                  .backgroundColor(this.store.appState.address === candidate ? this.store.accentTint() : $r('app.color.pigo_control'))
                  .border({ width: this.store.appState.address === candidate ? 1 : 0, radius: 10, color: this.store.accent() })
                  .onClick(() => {
                    this.store.appState.address = candidate;
                    this.store.pairingBundle = '';
                  })
              }, (candidate: string) => candidate)
            }.width('100%')
          }.constraintSize({ maxHeight: 120 }).width('100%').scrollBar(BarState.Off)
        }
        TextInput({
          placeholder: this.store.pairingMode === 'tailscale' ? 'Tailscale 地址（如 100.64.0.1:18983）' :
            this.store.pairingMode === 'remote' ? '公网地址（如 IP:端口）' : '电脑地址（如 192.168.1.50:18981）',
          text: this.store.appState.address
        })
          .id(`${this.store.pairingMode}-address`)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .placeholderColor($r('app.color.pigo_muted'))
          .onChange((value: string) => {
            this.store.appState.address = value;
            this.store.pairingBundle = '';
          }).width('100%')
        TextInput({ placeholder: '输入 6 位数字配对码', text: this.store.ticket })
          .id(`${this.store.pairingMode}-code`)
          .type(InputType.Number).maxLength(6)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .placeholderColor($r('app.color.pigo_muted'))
          .onChange((value: string) => {
            this.store.ticket = value;
            this.store.pairingBundle = '';
          }).width('100%')
      } else {
        Text('用 USB 连接电脑并允许调试，再在 Pi Go.app 选择「USB」并点「连接手机」。').fontSize(14).fontColor($r('app.color.pigo_muted')).width('100%')
        TextInput({ placeholder: 'USB 地址', text: this.store.appState.address }).id('address')
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .placeholderColor($r('app.color.pigo_muted'))
          .onChange((value: string) => { this.store.appState.address = value; }).width('100%')
        TextInput({ placeholder: '6 位配对码或一次性票据', text: this.store.ticket }).id('ticket').type(InputType.Password)
          .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
          .placeholderColor($r('app.color.pigo_muted'))
          .onChange((value: string) => { this.store.ticket = value; }).width('100%')
      }
      Button('配对并连接').chatAction().id('pair').enabled(!this.store.session.busy && !this.store.session.openingSession && !this.store.removeTarget)
        .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground()).width('100%').height(46)
        .onClick(() => { void this.store.pair(); })
    }.padding(16).width('100%').attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  @Builder
  profileCard() {
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        Stack() {
          if (this.store.accountSync.state.huaweiProfile?.avatar && !this.store.avatarUnavailable) {
            Image(this.store.accountSync.state.huaweiProfile.avatar).width(50).height(50).objectFit(ImageFit.Cover)
              .onError(() => { this.store.avatarUnavailable = true; })
          } else {
            SymbolGlyph($r('sys.symbol.person')).fontSize(24).fontColor([this.store.accent()])
          }
        }.width(50).height(50).backgroundColor(this.store.accentTint()).borderRadius(25).clip(true)
        Column({ space: 4 }) {
          Text(this.store.accountSync.state.huaweiProfile?.name || '个人资料').fontFamily($r('app.string.reading_font')).fontSize(20).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.store.accountSync.state.huaweiProfile ? '华为账号已登录' : '华为账号未登录').fontSize(13).fontColor($r('app.color.pigo_muted'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.store.accountSync.state.huaweiProfile) {
          Button(this.store.accountSync.state.accountBusy ? '请稍候…' : '退出', { type: ButtonType.Normal })
            .id('huawei-signout').height(34).padding({ left: 12, right: 12 }).borderRadius(10)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(Color.Transparent).fontColor($r('app.color.pigo_muted'))
            .enabled(!this.store.accountSync.state.accountBusy)
            .onClick(() => { void this.store.accountSync.signOutHuawei(); })
        }
      }.width('100%')
      if (!this.store.accountSync.state.huaweiProfile) {
        Button(this.store.accountSync.state.accountBusy ? '请稍候…' : '使用华为账号登录')
          .chatAction().id('huawei-account').width('100%').height(44).enabled(!this.store.accountSync.state.accountBusy)
          .backgroundColor(this.store.accent()).fontColor(this.store.accentForeground())
          .onClick(() => { void this.store.accountSync.signInHuawei(); })
      }
      if (this.store.accountSync.state.accountNotice) {
        Text(this.store.accountSync.state.accountNotice).fontSize(13).fontColor($r('app.color.pigo_warning')).width('100%')
      }
      if (this.store.accountSync.state.huaweiProfile) {
        Divider().color($r('app.color.pigo_line'))
        Row({ space: 10 }) {
          Text(this.store.accountSync.state.cloudSyncStatus || '通过华为云空间同步电脑列表和主题偏好。')
            .fontSize(13).fontColor($r('app.color.pigo_muted')).layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Button(this.store.accountSync.state.cloudSyncBusy ? '同步中…' : '立即同步').chatAction().id('sync-account-settings')
            .height(34).fontSize(13).padding({ left: 12, right: 12 })
            .enabled(!this.store.accountSync.state.cloudSyncBusy && !this.store.accountSync.state.accountBusy)
            .onClick(() => { this.store.accountSync.scheduleCloudSync(0); })
        }.width('100%')
      }
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  @Builder
  mineEntry(page: string, label: string, summary: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Stack() {
          if (page === 'computers') {
            SymbolGlyph($r('sys.symbol.computer')).fontSize(21).fontColor([this.store.accent()])
          } else if (page === 'automation') {
            SymbolGlyph($r('sys.symbol.clock')).fontSize(21).fontColor([this.store.accent()])
          } else if (page === 'notifications') {
            SymbolGlyph($r('sys.symbol.bell')).fontSize(21).fontColor([this.store.accent()])
          } else if (page === 'usage') {
            Row({ space: 3 }) {
              Blank().width(4).height(10).borderRadius(2).backgroundColor(this.store.accent())
              Blank().width(4).height(20).borderRadius(2).backgroundColor(this.store.accent())
              Blank().width(4).height(15).borderRadius(2).backgroundColor(this.store.accent())
            }.alignItems(VerticalAlign.Bottom).accessibilityLevel('no')
          } else if (page === 'theme') {
            Row() {
              Blank().width(9).height(18).backgroundColor(this.store.accent())
            }.width(20).height(20).borderRadius(10).clip(true)
              .border({ width: 1.5, color: this.store.accent() }).accessibilityLevel('no')
          } else {
            SymbolGlyph($r('sys.symbol.gearshape')).fontSize(21).fontColor([this.store.accent()])
          }
        }.width(32).height(40)
        Column({ space: 4 }) {
          Text(label).fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
          Row({ space: 6 }) {
            Text(summary).fontSize(13).fontColor($r('app.color.pigo_muted')).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
            if (page === 'computers' && this.store.isPaired && this.online(this.store.base)) {
              Blank().width(6).height(6).borderRadius(3).backgroundColor($r('app.color.pigo_success'))
            }
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(15).fontColor([$r('app.color.pigo_muted')])
      }.width('100%').padding({ top: 14, bottom: 14, left: 6, right: 10 })
    }.id(`mine-${page}`).width('100%').padding(0)
      .accessibilityText(`${label}，${summary}${page === 'computers' && this.store.isPaired && this.online(this.store.base) ? '，已连接' : ''}`)
      .backgroundColor(Color.Transparent).borderRadius(0)
      .border({ width: { bottom: 0.5 }, color: $r('app.color.pigo_line') })
      .onClick(() => {
        if (page === 'automation') this.store.openAutomation();
        else this.store.minePage = page;
      })
  }
  @Builder
  themePreviewCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('效果预览').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_muted')).layoutWeight(1)
        Text(`${themeStyle(this.store.themeId).label} · ${themeStyle(this.store.themeId).styleTag}`)
          .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.store.accent())
      }.width('100%')
      Stack() {
        if (!isPureTheme(this.store.themeId)) {
          Column()
            .width('100%').height('100%')
            .radialGradient({
              center: ['15%', '12%'],
              radius: '82%',
              colors: [[this.activePalette().auraTop, 0], ['#00000000', 1]]
            })
          Column()
            .width('100%').height('100%')
            .radialGradient({
              center: ['88%', '88%'],
              radius: '78%',
              colors: [[this.activePalette().auraBottom, 0], ['#00000000', 1]]
            })
          if (this.store.themeId === 'graphite') {
            if (this.store.themeMotionEnabled) {
              InkScene({ darkMode: this.store.darkMode, compact: true, active: this.active && this.store.minePage === 'theme' })
            } else {
              Image($rawfile(this.store.darkMode ? 'ink_dark.jpg' : 'ink_light.jpg'))
                .width('100%').height('100%').objectFit(ImageFit.Cover).opacity(this.store.darkMode ? 0.78 : 0.85)
            }
          } else if (this.store.themeId === 'sunset') {
            if (this.store.themeMotionEnabled) {
              SunsetScene({ darkMode: this.store.darkMode, compact: true, active: this.active && this.store.minePage === 'theme' })
            } else {
              Image($rawfile(this.store.darkMode ? 'sunset_dark.jpg' : 'sunset_light.jpg'))
                .width('100%').height('100%').objectFit(ImageFit.Cover).opacity(this.store.darkMode ? 0.78 : 0.85)
            }
          } else if (this.store.themeId === 'jellyfish') {
            if (this.store.themeMotionEnabled) {
              DeepSeaScene({ darkMode: this.store.darkMode, compact: true, active: this.active && this.store.minePage === 'theme' })
            } else {
              Image($rawfile(this.store.darkMode ? 'jellyfish_dark.jpg' : 'jellyfish_light.jpg'))
                .width('100%').height('100%').objectFit(ImageFit.Cover).opacity(this.store.darkMode ? 0.78 : 0.85)
            }
          } else if (this.store.themeId === 'sahara') {
            if (this.store.themeMotionEnabled) {
              SaharaScene({ darkMode: this.store.darkMode, compact: true, active: this.active && this.store.minePage === 'theme' })
            } else {
              Image($rawfile(this.store.darkMode ? 'sahara_dark.jpg' : 'sahara_light.jpg'))
                .width('100%').height('100%').objectFit(ImageFit.Cover).opacity(this.store.darkMode ? 0.78 : 0.85)
            }
          } else {
            Image($rawfile(this.store.darkMode ? 'sakura_dark.jpg' : 'sakura_light.jpg'))
              .width('100%').height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.store.darkMode ? 0.72 : 0.78)
            if (this.store.themeMotionEnabled && this.active && this.store.minePage === 'theme') SakuraPetals({ darkMode: this.store.darkMode, compact: true })
          }
        }
        Column({ space: 8 }) {
          Row() {
            Text(this.store.themeId === 'sakura'
              ? '今天也要像樱花一样元气满满 ✿'
              : (isPureTheme(this.store.themeId) ? '淡雅纯色，专注当前对话' : '帮我切换到一个更有氛围的主题'))
              .fontFamily($r('app.string.reading_font')).fontSize(14).fontColor($r('app.color.pigo_text'))
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .backgroundColor(themeStyle(this.store.themeId).bubble === 'gradient' ? Color.Transparent : this.activePalette().bubbleStart)
              .linearGradient(themeStyle(this.store.themeId).bubble === 'gradient' ? {
                angle: 135,
                colors: [[this.activePalette().bubbleStart, 0], [this.activePalette().bubbleEnd, 1]]
              } : undefined)
              .borderRadius({
                topLeft: themeStyle(this.store.themeId).bubbleRadius,
                topRight: Math.max(4, Math.round(themeStyle(this.store.themeId).bubbleRadius * 0.35)),
                bottomLeft: themeStyle(this.store.themeId).bubbleRadius,
                bottomRight: themeStyle(this.store.themeId).bubbleRadius
              })
              .border({
                width: themeStyle(this.store.themeId).bubble === 'outline' ? 1.2 : (this.store.themeId === 'sakura' ? 1 : 0.6),
                radius: {
                  topLeft: themeStyle(this.store.themeId).bubbleRadius,
                  topRight: Math.max(4, Math.round(themeStyle(this.store.themeId).bubbleRadius * 0.35)),
                  bottomLeft: themeStyle(this.store.themeId).bubbleRadius,
                  bottomRight: themeStyle(this.store.themeId).bubbleRadius
                },
                color: this.activePalette().bubbleBorder
              })
              .shadow(this.store.themeId === 'sakura'
                ? { radius: 10, offsetY: 2, color: this.store.darkMode ? '#33FF7EB3' : '#2CE86A98' }
                : undefined)
          }.width('100%').justifyContent(FlexAlign.End)
          Column() {
            Row() {
              Text('ts').fontSize(10).fontWeight(FontWeight.Medium).fontColor(this.store.accent()).layoutWeight(1)
              Text(themeStyle(this.store.themeId).subtitle).fontSize(10).fontColor($r('app.color.pigo_muted'))
            }.width('100%').padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .backgroundColor(this.activePalette().codeHeaderBg)
              .border({ width: { bottom: 0.5 }, color: this.activePalette().codeBorder })
            Row({ space: 8 }) {
              Text(`theme = "${themeStyle(this.store.themeId).id}"`)
                .fontSize(12).fontFamily('monospace').fontColor($r('app.color.pigo_text')).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('发送').fontSize(11).fontWeight(FontWeight.Medium).fontColor(this.store.accentForeground())
                .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                .backgroundColor(this.store.accent()).borderRadius(Math.min(10, themeStyle(this.store.themeId).codeRadius))
            }.width('100%').alignItems(VerticalAlign.Center).padding({ left: 10, right: 8, top: 7, bottom: 7 })
          }.width('100%').clip(true)
            .backgroundColor(this.activePalette().codeBg)
            .borderRadius(themeStyle(this.store.themeId).codeRadius)
            .border({ width: 1, radius: themeStyle(this.store.themeId).codeRadius, color: this.activePalette().codeBorder })
        }.width('100%').padding(12)
      }.width('100%').clip(true)
        .backgroundColor(this.activePalette().canvas)
        .borderRadius(themeStyle(this.store.themeId).cardRadius)
        .border({ width: 1, radius: themeStyle(this.store.themeId).cardRadius, color: this.activePalette().cardBorder })
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  @Builder
  themeOption(style: ThemeStyle) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 0 }) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Column()
            .width('100%').height('100%')
            .radialGradient({
              center: ['18%', '15%'],
              radius: '90%',
              colors: [[this.paletteFor(style).auraTop, 0], ['#00000000', 1]]
            })
          Column()
            .width('100%').height('100%')
            .radialGradient({
              center: ['86%', '88%'],
              radius: '85%',
              colors: [[this.paletteFor(style).auraBottom, 0], ['#00000000', 1]]
            })
          if (style.id === 'sakura') {
            Image($rawfile(this.store.darkMode ? 'sakura_dark.jpg' : 'sakura_light.jpg'))
              .width('100%').height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.store.darkMode ? 0.78 : 0.85)
          } else if (style.id === 'graphite') {
            Image($rawfile(this.store.darkMode ? 'ink_dark.jpg' : 'ink_light.jpg'))
              .width('100%').height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.store.darkMode ? 0.80 : 0.88)
          } else if (style.id === 'sunset') {
            Image($rawfile(this.store.darkMode ? 'sunset_dark.jpg' : 'sunset_light.jpg'))
              .width('100%').height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.store.darkMode ? 0.82 : 0.90)
          } else {
            Image($rawfile(`${style.id}_${this.store.darkMode ? 'dark' : 'light'}.jpg`))
              .width('100%').height('100%')
              .objectFit(ImageFit.Cover)
              .opacity(this.store.darkMode ? 0.82 : 0.90)
          }
          Column({ space: 5 }) {
            Row() {
              Blank().width(44).height(13)
                .backgroundColor(style.bubble === 'gradient' ? Color.Transparent : this.paletteFor(style).bubbleStart)
                .linearGradient(style.bubble === 'gradient' ? {
                  angle: 135,
                  colors: [[this.paletteFor(style).bubbleStart, 0], [this.paletteFor(style).bubbleEnd, 1]]
                } : undefined)
                .borderRadius(Math.min(7, Math.round(style.bubbleRadius * 0.45)))
                .border({
                  width: style.bubble === 'outline' ? 1 : 0.5,
                  radius: Math.min(7, Math.round(style.bubbleRadius * 0.45)),
                  color: this.paletteFor(style).bubbleBorder
                })
            }.width('100%').justifyContent(FlexAlign.End)
            Row({ space: 5 }) {
              Blank().width(14).height(14).borderRadius(7).backgroundColor(this.paletteFor(style).accent)
              Column({ space: 3 }) {
                Blank().width('72%').height(4).borderRadius(2).backgroundColor(this.paletteFor(style).codeBorder)
                Blank().width('48%').height(4).borderRadius(2).backgroundColor(this.paletteFor(style).codeHeaderBg)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%').padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .backgroundColor(this.paletteFor(style).codeBg)
              .borderRadius(Math.min(8, style.codeRadius))
              .border({ width: 0.6, radius: Math.min(8, style.codeRadius), color: this.paletteFor(style).codeBorder })
          }.width('100%').height('100%').padding(8).justifyContent(FlexAlign.SpaceBetween)
          if (this.store.themeId === style.id) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(17)
              .fontColor([this.paletteFor(style).accent])
              .margin({ top: 6, right: 6 })
          }
        }.width('100%').height(62).clip(true)
          .backgroundColor(this.paletteFor(style).canvas)
          .border({ width: { bottom: 0.5 }, color: this.paletteFor(style).cardBorder })
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(style.label).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Text(style.styleTag).fontSize(10).fontWeight(FontWeight.Medium)
              .fontColor(this.paletteFor(style).accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.paletteFor(style).accentTint)
              .borderRadius(6)
          }.width('100%').alignItems(VerticalAlign.Center)
          Text(style.subtitle).fontSize(11).fontColor($r('app.color.pigo_muted'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.width('100%').padding({ left: 10, right: 10, top: 8, bottom: 9 }).alignItems(HorizontalAlign.Start)
      }.width('100%')
    }.id(`theme-${style.id}`).width('100%').padding(0).clip(true).borderRadius(16)
      .accessibilitySelected(this.store.themeId === style.id)
      .backgroundColor(this.store.themeId === style.id ? this.paletteFor(style).accentTint : this.paletteFor(style).cardBg)
      .border({
        width: this.store.themeId === style.id ? 1.8 : 1,
        radius: 14,
        color: this.store.themeId === style.id ? this.paletteFor(style).accent : this.paletteFor(style).cardBorder
      })
      .onClick(() => { this.store.selectTheme(style.id); })
  }
  @Builder
  pureColorSwatch(preset: PureColorPreset) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 5 }) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(34).height(34).borderRadius(17)
            .backgroundColor(this.store.darkMode ? preset.swatchDark : preset.swatchLight)
            .border({
              width: this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}` ? 2 : 1,
              radius: 17,
              color: this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}`
                ? (this.store.darkMode ? preset.dark.accent : preset.light.accent)
                : (this.store.darkMode ? preset.dark.cardBorder : preset.light.cardBorder)
            })
          if (this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}`) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14)
              .fontColor([this.store.darkMode ? preset.dark.accent : preset.light.accent])
          }
        }.width(38).height(38)
        Text(preset.label)
          .fontSize(12)
          .fontWeight(this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}` ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}` ? $r('app.color.pigo_text') : $r('app.color.pigo_muted'))
          .maxLines(1)
      }.width('100%').padding({ top: 4, bottom: 4 }).alignItems(HorizontalAlign.Center)
    }.id(`theme-pure-${preset.id}`).layoutWeight(1).padding(0).borderRadius(12)
      .backgroundColor(this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}` ? this.store.accentTint() : Color.Transparent)
      .accessibilitySelected(this.store.themeId === `${PURE_THEME_PREFIX}${preset.id}`)
      .onClick(() => { this.store.selectTheme(`${PURE_THEME_PREFIX}${preset.id}`); })
  }
  @Builder
  pureThemeSection() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text('纯色素雅').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
            Text('基本款').fontSize(10).fontWeight(FontWeight.Medium)
              .fontColor(this.store.accent())
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.store.accentTint())
              .borderRadius(6)
          }
          Text('淡雅低饱和纯色，无壁纸干扰，支持自由选色').fontSize(12).fontColor($r('app.color.pigo_muted'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (isPureTheme(this.store.themeId)) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(19)
            .fontColor([this.store.accent()])
        }
      }.width('100%').alignItems(VerticalAlign.Center)
      Row({ space: 4 }) {
        ForEach(PURE_COLOR_PRESETS.slice(0, 5), (preset: PureColorPreset) => {
          this.pureColorSwatch(preset)
        }, (preset: PureColorPreset) => preset.id)
      }.width('100%')
      Row({ space: 4 }) {
        ForEach(PURE_COLOR_PRESETS.slice(5, 10), (preset: PureColorPreset) => {
          this.pureColorSwatch(preset)
        }, (preset: PureColorPreset) => preset.id)
      }.width('100%')
      Divider().color($r('app.color.pigo_line'))
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text('自由选色').fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
          Text(isCustomPureTheme(this.store.themeId) ? `色相 ${pureColorHue(this.store.themeId)}°` : '拖动调节淡雅色相')
            .fontSize(12).fontColor($r('app.color.pigo_muted')).layoutWeight(1)
          Blank()
            .width(18).height(18).borderRadius(9)
            .backgroundColor(pureSwatchForHue(pureColorHue(this.store.themeId), this.store.darkMode))
            .border({ width: 1.5, radius: 9, color: this.store.accent() })
        }.width('100%').alignItems(VerticalAlign.Center)
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%').height(10).borderRadius(5)
            .linearGradient({
              angle: 90,
              colors: this.pureHueSpectrumStops()
            })
            .border({ width: 0.5, radius: 5, color: this.activePalette().cardBorder })
          Slider({
            value: pureColorHue(this.store.themeId),
            min: 0,
            max: 359,
            step: 1,
            style: SliderStyle.OutSet
          })
            .id('theme-pure-hue-slider')
            .width('100%')
            .trackThickness(10)
            .trackColor(Color.Transparent)
            .selectedColor(Color.Transparent)
            .blockColor(this.store.darkMode ? '#F4F6FA' : '#FFFFFF')
            .blockBorderColor(this.store.accent())
            .blockBorderWidth(2)
            .onChange((value: number, mode: SliderChangeMode) => {
              const commit = mode === SliderChangeMode.End || mode === SliderChangeMode.Click;
              this.store.selectTheme(pureThemeIdFromHue(value), commit);
            })
        }.width('100%').height(32)
      }.width('100%')
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  @Builder
  themeSettings() {
    Column({ space: 10 }) {
      Text('显示模式').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).width('100%')
      Row({ space: 4 }) {
        ForEach(APPEARANCE_MODES, (mode: AppearanceMode) => {
          Button(mode.label, { type: ButtonType.Normal }).chatAction().layoutWeight(1).height(38).padding(4).borderRadius(10)
            .id(`appearance-${mode.id}`).accessibilitySelected(this.store.modeId === mode.id)
            .backgroundColor(this.store.modeId === mode.id ? this.store.accent() : Color.Transparent)
            .fontColor(this.store.modeId === mode.id ? this.store.accentForeground() : $r('app.color.pigo_muted'))
            .onClick(() => { this.store.selectAppearanceMode(mode); })
        }, (mode: AppearanceMode) => mode.id)
      }.width('100%').padding(4).borderRadius(14).backgroundColor($r('app.color.pigo_control'))
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text('动态主题效果').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        Text(isPureTheme(this.store.themeId)
          ? '仅在风格主题下生效'
          : '开启微风动效与轻点互动，关闭后切换为省电静态壁纸').fontSize(13).fontColor($r('app.color.pigo_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({ type: ToggleType.Switch, isOn: this.store.themeMotionEnabled })
        .id('theme-motion-setting').selectedColor(this.store.accent()).accessibilityText('动态主题效果')
        .onChange((enabled: boolean) => { void this.store.setThemeMotionEnabled(enabled); })
    }.width('100%').padding(14).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    this.themePreviewCard()
    this.pureThemeSection()
    Column({ space: 10 }) {
      Row() {
        Text('精选风格主题').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).layoutWeight(1)
        Text(`${THEME_STYLES.length} 款`).fontSize(13).fontColor($r('app.color.pigo_muted'))
      }.width('100%')
      ForEach(THEME_STYLES, (style: ThemeStyle) => {
        this.themeOption(style)
      }, (style: ThemeStyle) => style.id)
    }.width('100%').padding(16).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
    if (this.store.appearanceNotice) Text(this.store.appearanceNotice).fontSize(13).fontColor($r('app.color.pigo_warning'))
  }
  @Builder
  systemPushSettings() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text('系统推送').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        Text(this.store.runCenter.state.pushStatus || '通过系统通知接收任务结果、待处理请求和工作区提醒')
          .fontSize(13).fontColor($r('app.color.pigo_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.store.runCenter.state.pushSaving) LoadingProgress().width(16).height(16).color(this.store.accent())
      Toggle({ type: ToggleType.Switch, isOn: this.store.runCenter.state.pushEnabled })
        .id('inbox-push-toggle').selectedColor(this.store.accent()).accessibilityText('系统推送')
        .enabled(!this.store.runCenter.state.pushSaving)
        .onChange((enabled: boolean) => { void this.store.runCenter.setPushEnabled(enabled); })
    }.width('100%').padding(14).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  @Builder
  liveViewSettings() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text('任务实况窗').fontFamily($r('app.string.reading_font')).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text'))
        Text(this.liveViewSummary()).fontSize(13).fontColor($r('app.color.pigo_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Toggle({ type: ToggleType.Switch, isOn: this.store.liveViewsEnabled })
        .id('live-view-setting').selectedColor(this.store.accent()).accessibilityText('任务实况窗')
        .onChange((enabled: boolean) => { void this.store.setLiveViewsEnabled(enabled); })
    }.width('100%').padding(14).attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }
  private pureHueSpectrumStops(): [ResourceColor, number][] {
    return [
      [pureSwatchForHue(0, this.store.darkMode), 0],
      [pureSwatchForHue(60, this.store.darkMode), 0.17],
      [pureSwatchForHue(120, this.store.darkMode), 0.33],
      [pureSwatchForHue(180, this.store.darkMode), 0.5],
      [pureSwatchForHue(240, this.store.darkMode), 0.67],
      [pureSwatchForHue(300, this.store.darkMode), 0.83],
      [pureSwatchForHue(359, this.store.darkMode), 1]
    ];
  }
  private paletteFor(style: ThemeStyle): ThemePalette {
    return this.store.darkMode ? style.dark : style.light;
  }
  private activePalette(): ThemePalette {
    return themePalette(this.store.themeId, this.store.darkMode);
  }
  private cloudOnlyComputers(): CloudComputer[] {
    return this.store.accountSync.state.cloudComputers.filter((row: CloudComputer): boolean =>
      !this.store.computers.some((local: Companion): boolean => local.address === row.address));
  }
  private pairingComputerTitle(): string {
    const group = computerGroups(this.store.computers).find((item: ComputerGroup): boolean => item.id === this.store.pairingComputerId);
    return group ? computerGroupTitle(group) : '';
  }
  private liveViewSummary(): string {
    if (this.store.liveViewStatus === 'rights') return '当前设备或应用版本暂无实况窗权益';
    if (this.store.liveViewStatus === 'disabled') return '系统实况窗开关未开启，请在系统应用设置中开启';
    if (this.store.liveViewStatus === 'error') return '实况窗暂时不可用，将在运行期间自动重试';
    return '在状态栏、锁屏和通知中心显示从手机发起的任务状态';
  }
}
