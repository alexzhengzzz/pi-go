// Keep selection reactive when a list reuses the same tab row.
@ComponentV2
export struct SectionTab {
  @Param @Require tabId: string;
  @Param @Require label: string;
  @Param @Require selected: boolean;
  @Param @Require accent: ResourceColor;
  @Event onSelect: () => void = () => {};

  build() {
    Button(this.label, { type: ButtonType.Normal })
      .id(this.tabId).width('100%').height(44).padding(0).borderRadius(0)
      .fontSize(15).fontWeight(FontWeight.Medium)
      .fontColor(this.selected ? this.accent : $r('app.color.pigo_muted'))
      .backgroundColor(Color.Transparent)
      .border({ width: { bottom: this.selected ? 2 : 1 }, color: this.selected ? this.accent : $r('app.color.pigo_line') })
      .accessibilitySelected(this.selected)
      .onClick(() => { this.onSelect(); })
  }
}
