import {
  ActionDraftItem,
  ActionTaskItem,
  formatLocalDate,
  formatLocalDateTime,
  parseDueTimestamp,
  ActionQuadrant,
  ALL_QUADRANTS,
  quadrantColorHex,
  quadrantShortLabel,
  quadrantTintHex,
  quickDuePresets,
  QuickDatePreset,
} from '../ActionTasks';
import { PiGoPageStore } from '../model/PiGoPageStore';
import { themedCardSurface } from '../Immersive';

@ComponentV2
export struct ActionDraftOverlay {
  @Param @Require store: PiGoPageStore;
  @Local private expandedOwnerId: string = '';
  @Local private expandedDateId: string = '';

  aboutToAppear(): void {
    const state = this.store.actionTasks.state;
    if (state.editingTaskId && state.editDate) this.expandedDateId = state.editingTaskId;
  }

  private hasLinkedCalendar(): boolean {
    const state = this.store.actionTasks.state;
    return !!state.editingTaskId && state.tasks.some((task: ActionTaskItem): boolean =>
      task.id === state.editingTaskId && (task.addToCalendar || !!task.calendarEventId));
  }

  private async confirmDelete(): Promise<void> {
    const id = this.store.actionTasks.state.editingTaskId;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: '删除待办？',
        message: this.store.actionTasks.state.draftItems[0].title +
          (this.hasLinkedCalendar() ? '\n关联的系统日程也将删除。' : ''),
        buttons: [{ text: '取消', color: $r('app.color.pigo_text') },
          { text: '删除', color: $r('app.color.pigo_error') }]
      });
      if (result.index === 1 && id === this.store.actionTasks.state.editingTaskId) {
        await this.store.actionTasks.deleteEditingTask();
      }
    } catch { /* Dismissed. */ }
  }

  private chooseDate(item: ActionDraftItem): void {
    this.store.dismissKeyboard();
    this.getUIContext().showDatePickerDialog({
      selected: new Date(parseDueTimestamp(item.dueAt) || Date.now() + 3600000),
      showTime: true,
      useMilitaryTime: true,
      onDateAccept: (value: Date) => {
        this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
          localId: cur.localId, title: cur.title, plan: cur.plan, quadrant: cur.quadrant,
          owner: cur.owner, dueAt: formatLocalDateTime(value), remindAt: cur.remindAt,
          addToCalendar: cur.addToCalendar,
        }));
      }
    });
  }

  private quickDate(offset: number): string {
    const date = new Date();
    date.setDate(date.getDate() + offset);
    return formatLocalDate(date);
  }

  private updateQuick(title: string, due: string, calendar: boolean): void {
    const state = this.store.actionTasks.state;
    this.store.actionTasks.updateDraftItem(state.draftItems[0].localId, (item: ActionDraftItem): ActionDraftItem => ({
      localId: item.localId, title: title, plan: item.plan, quadrant: item.quadrant,
      owner: item.owner, dueAt: due, remindAt: item.remindAt, addToCalendar: calendar,
    }));
  }

  @Builder
  quickDay(label: string, offset: number) {
    Button(label).height(38).fontSize(14)
      .fontColor(this.store.actionTasks.state.draftItems[0].dueAt === this.quickDate(offset)
        ? this.store.accent() : $r('app.color.pigo_text'))
      .backgroundColor(this.store.actionTasks.state.draftItems[0].dueAt === this.quickDate(offset)
        ? this.store.accentTint() : $r('app.color.pigo_control'))
      .onClick(() => {
        const item = this.store.actionTasks.state.draftItems[0];
        const due = this.quickDate(offset);
        this.updateQuick(item.title, item.dueAt === due ? '' : due, item.addToCalendar);
      })
  }

  @Builder
  quickForm() {
    Column({ space: 16 }) {
      TextInput({ text: this.store.actionTasks.state.draftItems[0].title, placeholder: '要做什么？' })
        .id('todo-quick-title').defaultFocus(true).fontFamily($r('app.string.reading_font')).fontSize(21).fontWeight(FontWeight.Medium)
        .backgroundColor(Color.Transparent).padding(0).height(56).maxLength(120)
        .fontColor($r('app.color.pigo_text')).placeholderColor($r('app.color.pigo_muted'))
        .enterKeyType(EnterKeyType.Done)
        .onAppear(() => { this.getUIContext().getFocusController().requestFocus('todo-quick-title'); })
        .onChange((value: string) => {
          const item = this.store.actionTasks.state.draftItems[0];
          this.updateQuick(value, item.dueAt, item.addToCalendar);
        })
        .onSubmit(() => { void this.store.actionTasks.commitDraft(); })
      Row({ space: 8 }) {
        this.quickDay('今天', 0)
        this.quickDay('明天', 1)
        Button('选日期').height(38).fontSize(14).fontColor($r('app.color.pigo_text'))
          .backgroundColor($r('app.color.pigo_control')).onClick(() => { this.chooseDate(this.store.actionTasks.state.draftItems[0]); })
      }
      if (this.store.actionTasks.state.draftItems[0].dueAt) {
        Row({ space: 10 }) {
          Text(this.store.actionTasks.state.draftItems[0].dueAt + ' · 写入日历').fontSize(14).fontColor($r('app.color.pigo_text'))
          Toggle({ type: ToggleType.Switch, isOn: this.store.actionTasks.state.draftItems[0].addToCalendar })
            .selectedColor(this.store.accent()).onChange((enabled: boolean) => {
              const item = this.store.actionTasks.state.draftItems[0];
              this.updateQuick(item.title, item.dueAt, enabled);
            })
        }
      }
      Button('更多选项 · AI 拆解').height(40).padding(0).fontSize(14).fontColor(this.store.accent())
        .backgroundColor(Color.Transparent).onClick(() => { this.store.actionTasks.state.quickEntry = false; })
    }.width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start)
      .padding({ left: 22, right: 22, top: 12 }).enabled(!this.store.actionTasks.state.saving)
  }

  private calendarCount(): number {
    return this.store.actionTasks.state.draftItems.filter((item: ActionDraftItem): boolean =>
      item.title.trim().length > 0 && !!item.dueAt.trim() && item.addToCalendar).length;
  }

  private validCount(): number {
    return this.store.actionTasks.state.draftItems.filter((item: ActionDraftItem): boolean =>
      item.title.trim().length > 0).length;
  }

  private isEditMode(): boolean {
    return this.store.actionTasks.state.editingTaskId.length > 0;
  }

  private commitLabel(): string {
    if (this.store.actionTasks.state.saving) return '保存中…';
    if (this.store.actionTasks.state.quickEntry) return '保存';
    if (this.isEditMode()) return '保存修改';
    if (this.store.actionTasks.pendingDraft()) return '重试原提交';
    const total = this.validCount();
    const cal = this.calendarCount();
    if (cal > 0) return `保存 (${total} 条 · ${cal} 条入日程)`;
    return `保存 (${total} 条)`;
  }

  @Builder
  draftItemCard(item: ActionDraftItem, index: number) {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Text(`#${index + 1}`).fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_muted'))
        Row({ space: 4 }) {
          ForEach(ALL_QUADRANTS, (q: ActionQuadrant) => {
            Button(quadrantShortLabel(q), { type: ButtonType.Normal })
              .height(26)
              .padding({ left: 7, right: 7 })
              .borderRadius(8)
              .fontSize(12)
              .fontWeight(item.quadrant === q ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(item.quadrant === q ? $r('app.color.pigo_panel') : quadrantColorHex(q, this.store.darkMode))
              .backgroundColor(item.quadrant === q
                ? quadrantColorHex(q, this.store.darkMode)
                : quadrantTintHex(q, this.store.darkMode))
              .onClick(() => {
                this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
                  localId: cur.localId,
                  title: cur.title,
                  plan: cur.plan,
                  owner: cur.owner,
                  quadrant: q,
                  dueAt: cur.dueAt,
                  remindAt: cur.remindAt,
                  addToCalendar: cur.addToCalendar,
                }));
              })
          }, (q: ActionQuadrant) => q)
        }.layoutWeight(1)
        if (!this.isEditMode()) {
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.trash')).fontSize(15).fontColor([$r('app.color.pigo_muted')])
          }.width(28).height(28).padding(0).borderRadius(8).backgroundColor(Color.Transparent)
            .accessibilityText('删除事项')
            .onClick(() => { this.store.actionTasks.removeDraftItem(item.localId); })
        }
      }.width('100%').alignItems(VerticalAlign.Center)

      TextInput({ text: item.title, placeholder: '事项标题（具体可交付结果）' })
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.pigo_text'))
        .placeholderColor($r('app.color.pigo_muted'))
        .backgroundColor($r('app.color.pigo_control'))
        .borderRadius(10)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .onChange((value: string) => {
          this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
            localId: cur.localId,
            title: value,
            plan: cur.plan,
            owner: cur.owner,
            quadrant: cur.quadrant,
            dueAt: cur.dueAt,
            remindAt: cur.remindAt,
            addToCalendar: cur.addToCalendar,
          }));
        })

      TextArea({ text: item.plan, placeholder: '行动计划 / 下一步动作（可选）' })
        .fontSize(13)
        .fontColor($r('app.color.pigo_text'))
        .placeholderColor($r('app.color.pigo_muted'))
        .backgroundColor($r('app.color.pigo_control'))
        .borderRadius(10)
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .constraintSize({ minHeight: this.isEditMode() ? 96 : 42, maxHeight: this.isEditMode() ? 220 : 96 })
        .onChange((value: string) => {
          this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
            localId: cur.localId,
            title: cur.title,
            plan: value,
            owner: cur.owner,
            quadrant: cur.quadrant,
            dueAt: cur.dueAt,
            remindAt: cur.remindAt,
            addToCalendar: cur.addToCalendar,
          }));
        })

      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.person')).fontSize(13).fontColor([this.store.accent()])
            Text(item.owner || '我').fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.pigo_text')).maxLines(1)
          }
        }.height(30).padding({ left: 10, right: 10 }).borderRadius(15)
          .backgroundColor($r('app.color.pigo_control'))
          .onClick(() => {
            this.expandedDateId = '';
            this.expandedOwnerId = this.expandedOwnerId === item.localId ? '' : item.localId;
          })

        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.clock')).fontSize(13).fontColor([this.store.accent()])
            Text(item.dueAt || '设截止日期').fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.pigo_text')).maxLines(1)
          }
        }.height(30).padding({ left: 10, right: 10 }).borderRadius(15)
          .backgroundColor($r('app.color.pigo_control'))
          .onClick(() => {
            this.expandedOwnerId = '';
            this.expandedDateId = this.expandedDateId === item.localId ? '' : item.localId;
          })

        Blank().layoutWeight(1)

        if (item.dueAt.trim()) {
          Row({ space: 4 }) {
            Text('日程').fontSize(12).fontColor($r('app.color.pigo_muted'))
            Toggle({ type: ToggleType.Switch, isOn: item.addToCalendar })
              .selectedColor(this.store.accent())
              .onChange((isOn: boolean) => {
                this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
                  localId: cur.localId,
                  title: cur.title,
                  plan: cur.plan,
                  owner: cur.owner,
                  quadrant: cur.quadrant,
                  dueAt: cur.dueAt,
                  remindAt: cur.remindAt,
                  addToCalendar: isOn,
                }));
              })
          }.alignItems(VerticalAlign.Center)
        }
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.hasLinkedCalendar() && (!item.addToCalendar || !item.dueAt.trim())) {
        Text('保存后将删除关联的系统日程').fontSize(12).fontColor($r('app.color.pigo_error'))
      }

      if (this.expandedOwnerId === item.localId) {
        Column({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.store.actionTasks.state.ownersList, (owner: string) => {
              Button(owner, { type: ButtonType.Normal })
                .height(28)
                .padding({ left: 10, right: 10 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(14)
                .fontSize(12)
                .fontColor(item.owner === owner ? this.store.accentForeground() : $r('app.color.pigo_text'))
                .backgroundColor(item.owner === owner ? this.store.accent() : $r('app.color.pigo_control'))
                .onClick(() => {
                  this.store.actionTasks.setDraftOwner(item.localId, owner);
                  this.expandedOwnerId = '';
                })
            }, (owner: string) => owner)
          }.width('100%')
          TextInput({ text: item.owner, placeholder: '或输入其他责任人' })
            .fontSize(13)
            .fontColor($r('app.color.pigo_text'))
            .backgroundColor($r('app.color.pigo_control'))
            .borderRadius(8)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .onChange((value: string) => {
              this.store.actionTasks.setDraftOwner(item.localId, value);
            })
        }.width('100%').padding(10).borderRadius(10).backgroundColor($r('app.color.pigo_panel'))
      }

      if (this.expandedDateId === item.localId) {
        Column({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            Button('选择日期和时间').height(28).fontSize(12).margin({ right: 6, bottom: 6 })
              .fontColor(this.store.accent()).backgroundColor(this.store.accentTint())
              .onClick(() => { this.chooseDate(item); })
            ForEach(quickDuePresets(), (preset: QuickDatePreset) => {
              Button(preset.label, { type: ButtonType.Normal })
                .height(28)
                .padding({ left: 10, right: 10 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(14)
                .fontSize(12)
                .fontColor(item.dueAt === preset.value ? this.store.accentForeground() : $r('app.color.pigo_text'))
                .backgroundColor(item.dueAt === preset.value ? this.store.accent() : $r('app.color.pigo_control'))
                .onClick(() => {
                  this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
                    localId: cur.localId,
                    title: cur.title,
                    plan: cur.plan,
                    owner: cur.owner,
                    quadrant: cur.quadrant,
                    dueAt: preset.value,
                    remindAt: cur.remindAt,
                    addToCalendar: cur.addToCalendar,
                  }));
                  this.expandedDateId = '';
                })
            }, (preset: QuickDatePreset) => preset.label)
          }.width('100%')
          TextInput({ text: item.dueAt, placeholder: '格式如 2026-12-03 18:00' })
            .fontSize(13)
            .fontColor($r('app.color.pigo_text'))
            .backgroundColor($r('app.color.pigo_control'))
            .borderRadius(8)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .onChange((value: string) => {
              this.store.actionTasks.updateDraftItem(item.localId, (cur: ActionDraftItem): ActionDraftItem => ({
                localId: cur.localId,
                title: cur.title,
                plan: cur.plan,
                owner: cur.owner,
                quadrant: cur.quadrant,
                dueAt: value,
                remindAt: cur.remindAt,
                addToCalendar: cur.addToCalendar,
              }));
            })
        }.width('100%').padding(10).borderRadius(10).backgroundColor($r('app.color.pigo_panel'))
      }
    }.width('100%').padding(13).alignItems(HorizontalAlign.Start)
      .attributeModifier(themedCardSurface(this.store.darkMode, this.store.themeId))
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([$r('app.color.pigo_text')])
        }.width(36).height(36).padding(0).borderRadius(18)
          .backgroundColor($r('app.color.pigo_control'))
          .accessibilityText('关闭草案')
          .onClick(() => { this.store.actionTasks.closeDraft(); })
        Column({ space: 2 }) {
          Text(this.store.actionTasks.state.draftTitle || '行动事项草案')
            .fontFamily($r('app.string.reading_font')).fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.pigo_text')).maxLines(1)
          Text(this.store.actionTasks.state.quickEntry ? '输入标题即可保存' : '设置优先级、责任人和截止日期')
            .fontSize(12).fontColor($r('app.color.pigo_muted')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.store.actionTasks.state.quickEntry) {
          Button('保存').fontSize(14).height(36).backgroundColor(this.store.accent())
            .fontColor(this.store.accentForeground()).enabled(this.validCount() > 0 && !this.store.actionTasks.state.saving)
            .onClick(() => { void this.store.actionTasks.commitDraft(); })
        } else if (!this.isEditMode()) {
          Button('+ 新增', { type: ButtonType.Normal })
            .height(32).padding({ left: 10, right: 10 }).borderRadius(16)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.store.accent())
            .backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { this.store.actionTasks.addBlankDraftItem(); })
        }
      }.width('100%')
        .padding({ left: 16, right: 16, top: this.store.statusBarHeight + 12, bottom: 12 })
        .alignItems(VerticalAlign.Center)

      if (this.store.actionTasks.state.quickEntry) {
        if (this.store.actionTasks.state.draftError) {
          Text(this.store.actionTasks.state.draftError).fontSize(13).fontColor($r('app.color.pigo_error'))
        }
        this.quickForm()
      } else {
        if (!this.isEditMode()) {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              TextInput({ text: this.store.actionTasks.state.aiSentence, placeholder: '一句话让 AI 拆成多条事项…' })
                .layoutWeight(1)
                .fontSize(13)
                .fontColor($r('app.color.pigo_text'))
                .placeholderColor($r('app.color.pigo_muted'))
                .backgroundColor($r('app.color.pigo_control'))
                .borderRadius(10)
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .enabled(!this.store.actionTasks.state.aiDecomposing && !this.store.actionTasks.state.saving)
                .onChange((value: string) => {
                  this.store.actionTasks.state.aiSentence = value;
                  if (this.store.actionTasks.state.aiError) this.store.actionTasks.state.aiError = '';
                })
                .onSubmit(() => { void this.store.actionTasks.decomposeDraft(); })
              Button({ type: ButtonType.Normal }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.wand_and_stars')).fontSize(14).fontColor([this.store.accent()])
                  Text(this.store.actionTasks.state.aiDecomposing ? '拆解中…' : 'AI 拆解')
                    .fontSize(12).fontWeight(FontWeight.Medium)
                    .fontColor(this.store.accent()).maxLines(1)
                }
              }.height(36).padding({ left: 11, right: 11 }).borderRadius(18)
                .backgroundColor(this.store.accentTint())
                .enabled(!this.store.actionTasks.state.aiDecomposing && !this.store.actionTasks.state.saving)
                .accessibilityText('AI 一句话拆解')
                .onClick(() => { void this.store.actionTasks.decomposeDraft(); })
            }.width('100%').alignItems(VerticalAlign.Center)

            if (this.store.actionTasks.state.aiError) {
              Text(this.store.actionTasks.state.aiError)
                .fontSize(12).fontColor($r('app.color.pigo_error')).width('100%')
            }
            if (this.store.actionTasks.state.aiNotice) {
              Text(this.store.actionTasks.state.aiNotice)
                .fontSize(12).fontColor(this.store.accent()).width('100%')
            }
          }.width('100%').padding({ left: 16, right: 16, bottom: 8 })
        }

        if (this.store.actionTasks.state.draftError) {
          Text(this.store.actionTasks.state.draftError)
            .fontSize(13).fontColor($r('app.color.pigo_error'))
            .width('100%').padding({ left: 16, right: 16, bottom: 8 })
        }

        List({ space: 10 }) {
          if (!this.isEditMode() && this.store.actionTasks.state.draftItems.length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.wand_and_stars')).fontSize(28).fontColor([this.store.accent()])
                Text('一句话让 AI 拆成多条事项').fontSize(14).fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.pigo_text'))
                Text('或点右上角「+ 新增」手动填写').fontSize(12)
                  .fontColor($r('app.color.pigo_muted'))
              }.width('100%').padding({ top: 48, bottom: 32 })
                .alignItems(HorizontalAlign.Center)
            }
          }
          ForEach(this.store.actionTasks.state.draftItems, (item: ActionDraftItem, index: number) => {
            ListItem() {
              this.draftItemCard(item, index)
            }
          }, (item: ActionDraftItem) => item.localId)
        }.width('100%').layoutWeight(1)
          .padding({ left: 16, right: 16, top: 4, bottom: 16 })
          .edgeEffect(EdgeEffect.Spring)

        if (this.isEditMode()) {
          Row({ space: 8 }) {
            Button('+1天', { type: ButtonType.Normal })
              .height(32).padding({ left: 12, right: 12 }).borderRadius(10)
              .fontSize(12).fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
              .onClick(() => { void this.store.actionTasks.postponeEditingTask(1); })
            Button('+3天', { type: ButtonType.Normal })
              .height(32).padding({ left: 12, right: 12 }).borderRadius(10)
              .fontSize(12).fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
              .onClick(() => { void this.store.actionTasks.postponeEditingTask(3); })
            Blank().layoutWeight(1)
            Button('进会话跟进', { type: ButtonType.Normal })
              .height(32).padding({ left: 12, right: 12 }).borderRadius(10)
              .fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(this.store.accent()).backgroundColor($r('app.color.pigo_control'))
              .onClick(() => { void this.store.actionTasks.followUpEditingTask(); })
          }.width('100%').padding({ left: 16, right: 16, top: 6, bottom: 4 })
        }

        Row({ space: 10 }) {
          if (this.isEditMode()) {
            Button('删除', { type: ButtonType.Normal })
              .width(88)
              .height(46)
              .borderRadius(14)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.pigo_error'))
              .backgroundColor($r('app.color.pigo_control'))
              .enabled(!this.store.actionTasks.state.saving)
              .onClick(() => { void this.confirmDelete(); })
          }
          Button(this.commitLabel(), { type: ButtonType.Normal })
            .layoutWeight(1)
            .height(46)
            .borderRadius(14)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.store.accentForeground())
            .backgroundColor(this.store.accent())
            .enabled(!this.store.actionTasks.state.saving && (this.store.actionTasks.pendingDraft() || this.validCount() > 0))
            .onClick(() => { void this.store.actionTasks.commitDraft(); })
        }.width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: this.store.bottomPad() + 12 })
          .backgroundColor(this.store.themeCanvas())
          .border({ width: { top: 0.5 }, color: $r('app.color.pigo_line') })
      }
    }.width('100%').height('100%').backgroundColor(this.store.themeCanvas())
  }
}
