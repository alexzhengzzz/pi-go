@ComponentV2
export struct ComputerSectionHeading {
  @Param title: string = '';
  @Param resident: boolean = false;
  @Param connected: boolean = false;
  @Param status: string = '';
  @Param detail: string = '';
  @Param accent: ResourceColor = Color.Gray;
  @Param expanded?: boolean = undefined;
  @Event toggle: () => void = () => {};

  @Builder
  headingContent() {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Text(this.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.pigo_text'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        if (this.connected) {
          Blank().width(6).height(6).borderRadius(3).backgroundColor($r('app.color.pigo_success'))
            .accessibilityText('已连接')
        }
        if (this.resident) Text('常驻').fontSize(11).fontColor(this.accent).fontWeight(FontWeight.Medium)
      }.width('100%')
      if (this.status) {
        Row({ space: 5 }) {
          Blank().width(5).height(5).borderRadius(3).backgroundColor($r('app.color.pigo_muted'))
          Text(this.status).fontSize(11).fontColor($r('app.color.pigo_muted'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.expanded === undefined) {
      this.headingContent()
    } else {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          Column() {
            this.headingContent()
          }.layoutWeight(1)
          if (this.detail) {
            Text(this.detail).fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1)
          }
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(12).fontColor([$r('app.color.pigo_muted')])
            .rotate({ angle: this.expanded ? 0 : -90 })
        }.width('100%')
      }.width('100%').constraintSize({ minHeight: 44 }).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText([this.title, this.connected ? '已连接' : this.status, this.detail]
          .filter((text: string): boolean => !!text).join('，'))
        .accessibilityDescription(this.expanded ? '已展开' : '已折叠')
        .onClick(() => { this.toggle(); })
    }
  }
}
