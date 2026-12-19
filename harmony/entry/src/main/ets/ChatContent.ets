import { feedReadingRows, FeedReadingRow } from './model/FeedReading';
import { ChatImage } from './ChatImage';
import {
  ActionDraftItem,
  ActionTaskDraft,
  isTaskDraftLanguage,
  parseActionTaskDraft,
  quadrantColorHex,
  quadrantShortLabel,
  quadrantTintHex,
} from './ActionTasks';
import {
  DecisionCard,
  DecisionItem,
  DecisionOption,
  formatDecisionFollowUpPrompt,
  formatDecisionReply,
  isDecisionCardLanguage,
  parseDecisionCard,
} from './DecisionCards';

const TABLE_COLUMN_WIDTH = 144;

interface ContentBlock {
  kind: string;
  text: string;
  level?: number;
  language?: string;
  closed?: boolean;
  target?: string;
  rows?: string[][];
}

interface InlinePart {
  kind: string;
  text: string;
  target?: string;
}

// Shared destinations for links and images, including quoted titles and paths with spaces in angle brackets.
const DESTINATION = /!?\[([^\[\]\n]*)\]\(\s*(?:<([^>\n]+)>|((?:[^()\s]|\([^()\n]*\))+))(?:\s+["'][^\n]*?["'])?\s*\)/;
const INLINE = new RegExp('\\\\[\\\\`*_~!\\[\\]#|>+.-]|(`+)([^\\n]+?)\\1(?!`)|' +
  DESTINATION.source + '|\\*\\*([^*\\n]+)\\*\\*|__([^_\\n]+)__|~~([^~\\n]+)~~|\\*([^*\\n]+)\\*|\\b_([^_\\n]+)_\\b', 'g');

function inlineParts(value: string, feedReading: boolean = false): InlinePart[] {
  const parts: InlinePart[] = [];
  const matcher = new RegExp(INLINE.source, 'g');
  let cursor = 0;
  let match = matcher.exec(value);
  while (match) {
    if (match.index > cursor) parts.push({ kind: 'text', text: value.slice(cursor, match.index) });
    if (match[0].startsWith('\\')) parts.push({ kind: 'text', text: match[0].slice(1) });
    else if (match[1]) parts.push({ kind: 'code', text: match[2] });
    else if (match[4] || match[5]) {
      parts.push({ kind: match[0].startsWith('!') ? 'image' : 'link', text: match[3], target: match[4] ?? match[5] });
    } else if (match[6] || match[7]) {
      const bold = match[6] ?? match[7];
      const link = feedReading && bold.startsWith('[') ? DESTINATION.exec(bold) : null;
      if (link && link[0] === bold) {
        parts.push({ kind: 'link', text: link[1], target: link[2] ?? link[3] });
      } else parts.push({ kind: 'bold', text: bold });
    } else if (match[8]) parts.push({ kind: 'strike', text: match[8] });
    else parts.push({ kind: 'italic', text: match[9] ?? match[10] });
    cursor = matcher.lastIndex;
    match = matcher.exec(value);
  }
  if (cursor < value.length) parts.push({ kind: 'text', text: value.slice(cursor) });
  return parts;
}

function tableCells(line: string): string[] {
  return line.trim().replace(/^\|/, '').replace(/(?<!\\)\|$/, '').split(/(?<!\\)\|/)
    .map((cell: string): string => cell.trim());
}

export function replySpeechText(source: string): string {
  return contentBlocks(source).map((block: ContentBlock): string => {
    if (block.kind === 'code' && (isTaskDraftLanguage(block.language) || isDecisionCardLanguage(block.language))) return '';
    if (block.kind === 'code') return block.text;
    if (block.rows) {
      return block.rows.map((row: string[]): string =>
        row.map((cell: string): string => speechInline(cell)).join('，')).join('\n');
    }
    return speechInline(block.text);
  }).filter((line: string): boolean => !!line.trim()).join('\n').trim();
}

function speechInline(text: string): string {
  return inlineParts(text).map((part: InlinePart): string => part.text).join('')
    .replace(/^[ \t]*(?:[•☑☐]|\d+[.)])[ \t]+/gm, '');
}

function appendParagraph(blocks: ContentBlock[], text: string): void {
  if (!text) return;
  // Keep inline code and escaped image syntax literal.
  const matcher = new RegExp(INLINE.source, 'g');
  let cursor = 0;
  let match = matcher.exec(text);
  while (match) {
    if (match[0].startsWith('![') && (match[4] || match[5])) {
      if (match.index > cursor && text.slice(cursor, match.index).trim()) {
        blocks.push({ kind: 'paragraph', text: text.slice(cursor, match.index).trimEnd() });
      }
      blocks.push({ kind: 'image', text: match[3] || '图片', target: match[4] ?? match[5] });
      cursor = matcher.lastIndex;
    }
    match = matcher.exec(text);
  }
  if (text.slice(cursor).trim()) blocks.push({ kind: 'paragraph', text: cursor ? text.slice(cursor).trimStart() : text });
}

// Parse presentation syntax into native ArkUI views. HTML remains plain text.
function contentBlocks(source: string): ContentBlock[] {
  const blocks: ContentBlock[] = [];
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  let paragraph: string[] = [];
  let fence = '';
  let language = '';
  for (let index = 0; index < lines.length; index++) {
    const line = lines[index];
    if (fence) {
      const close = /^ {0,3}(`{3,}|~{3,})\s*$/.exec(line);
      if (close && close[1][0] === fence[0] && close[1].length >= fence.length) {
        blocks.push({ kind: 'code', text: paragraph.join('\n'), language: language, closed: true });
        paragraph = [];
        fence = '';
      } else paragraph.push(line);
      continue;
    }
    const start = /^ {0,3}(`{3,}|~{3,})\s*([^\s`~]*).*$/.exec(line);
    const heading = /^ {0,3}(#{1,6})[ \t]+(.+)$/.exec(line);
    const quote = /^ {0,3}>\s?(.*)$/.exec(line);
    const divider = /^ {0,3}(?:(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,})$/.test(line);
    const header = line.includes('|') ? tableCells(line) : [];
    const separator = header.length > 1 && index + 1 < lines.length ? tableCells(lines[index + 1]) : [];
    const table = separator.length === header.length && header.length > 1 &&
      separator.every((cell: string): boolean => /^:?-{3,}:?$/.test(cell));
    if (start || heading || quote || divider || table || !line.trim()) {
      appendParagraph(blocks, paragraph.join('\n'));
      paragraph = [];
      if (start) {
        fence = start[1];
        language = start[2];
      } else if (heading) blocks.push({
        kind: 'heading',
        level: heading[1].length,
        text: heading[2].replace(/[ \t]+#+[ \t]*$/, '').trimEnd()
      });
      else if (quote) {
        const quoted = [quote[1]];
        while (index + 1 < lines.length) {
          const next = /^ {0,3}>\s?(.*)$/.exec(lines[index + 1]);
          if (!next) break;
          quoted.push(next[1]);
          index++;
        }
        blocks.push({ kind: 'quote', text: quoted.join('\n') });
      } else if (divider) blocks.push({ kind: 'divider', text: '' });
      else if (table) {
        const tableStart = index;
        const rows = [header];
        index++;
        while (index + 1 < lines.length && lines[index + 1].includes('|')) {
          const cells = tableCells(lines[index + 1]);
          if (cells.length !== header.length) break;
          rows.push(cells);
          index++;
        }
        blocks.push({ kind: 'table', text: lines.slice(tableStart, index + 1).join('\n'), rows: rows });
      }
      continue;
    }
    paragraph.push(line.replace(/^(\s*)[-*+]\s+\[([ xX])\]\s+/, (_match: string, indent: string, checked: string): string =>
      `${indent}${checked === ' ' ? '☐' : '☑'} `).replace(/^(\s*)[-*+]\s+/, '$1• '));
  }
  if (fence) blocks.push({ kind: 'code', text: paragraph.join('\n'), language: language, closed: false });
  else appendParagraph(blocks, paragraph.join('\n'));
  return blocks;
}

@ComponentV2
export struct ChatContent {
  @Param text: string = '';
  @Param feedReading: boolean = false;
  @Param @Require accent: string;
  @Param @Require accentForeground: string;
  @Param codeBg: string = '';
  @Param codeBorder: string = '';
  @Param codeHeaderBg: string = '';
  @Param codeRadius: number = 12;
  @Param allowLandscape: boolean = false;
  @Param darkMode: boolean = false;
  @Local private contentWidth: number = 0;
  @Local private inlineSelections: Record<string, string> = {};
  @Local private inlineCollapsedIds: string[] = [];
  @Event loadImage: (target: string) => Promise<string> = async (): Promise<string> => '';
  @Event openImage: (source: string, label: string) => void = () => {};
  @Event openLink: (target: string) => void = () => {};
  @Event openLandscape: (source: string) => void = () => {};
  @Event copyCode?: (value: string) => void;
  @Event openTaskDraft?: (rawJson: string) => void;
  @Event openDecisionCard?: (rawJson: string) => void;
  @Event submitDecision?: (text: string, sendNow: boolean) => void;

  private inlineKey(rawJson: string, itemId: string): string {
    return `${rawJson.length}:${itemId}`;
  }

  private inlineSelected(rawJson: string, itemId: string): string {
    return this.inlineSelections[this.inlineKey(rawJson, itemId)] ?? '';
  }

  private setInlineSelected(rawJson: string, itemId: string, optionKey: string): void {
    const next: Record<string, string> = {};
    for (const key of Object.keys(this.inlineSelections)) {
      next[key] = this.inlineSelections[key];
    }
    next[this.inlineKey(rawJson, itemId)] = optionKey;
    this.inlineSelections = next;
  }

  private isInlineExpanded(key: string): boolean {
    return !this.inlineCollapsedIds.includes(key);
  }

  private toggleInlineExpanded(key: string): void {
    if (this.isInlineExpanded(key)) {
      this.inlineCollapsedIds = this.inlineCollapsedIds.concat([key]);
    } else {
      this.inlineCollapsedIds = this.inlineCollapsedIds.filter((id: string): boolean => id !== key);
    }
  }

  private itemHasDetails(item: DecisionItem): boolean {
    if (item.thinking.length > 0 || item.assumptions.length > 0 || item.firstStep.length > 0) return true;
    return item.options.some((opt: DecisionOption): boolean =>
      opt.reason.length > 0 || opt.tradeoff.length > 0 || opt.whyNot.length > 0);
  }

  @Builder
  inlineDecisionCard(card: DecisionCard, rawJson: string) {
    Column({ space: 12 }) {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text('决策卡').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.accent)
          Blank().layoutWeight(1)
          if (this.openDecisionCard) {
            Button('全屏精读', { type: ButtonType.Normal })
              .height(26).padding({ left: 10, right: 10 }).borderRadius(8)
              .fontSize(12).fontColor(this.accent).backgroundColor($r('app.color.pigo_control'))
              .onClick(() => { this.openDecisionCard?.(rawJson); })
          }
        }.width('100%').alignItems(VerticalAlign.Center)

        Text(card.items[0].topic).fontFamily($r('app.string.reading_font')).fontSize(16).fontWeight(FontWeight.Medium).lineHeight(23)
          .fontColor($r('app.color.pigo_text')).width('100%')

        if (card.items[0].context) {
          Text(card.items[0].context).fontSize(13).lineHeight(20)
            .fontColor($r('app.color.pigo_muted')).width('100%')
        }
      }.width('100%').alignItems(HorizontalAlign.Start)

      if (this.isInlineExpanded(this.inlineKey(rawJson, card.items[0].id)) &&
          (card.items[0].thinking || card.items[0].assumptions || card.items[0].firstStep)) {
        Column({ space: 8 }) {
          Text(card.items[0].preferred ? `推荐方案 ${card.items[0].preferred} · 核心推演` : '综合推演与判断依据')
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.accent)
          if (card.items[0].thinking) {
            Text(card.items[0].thinking).fontSize(13.5).lineHeight(21).fontColor($r('app.color.pigo_text')).width('100%')
          }
          if (card.items[0].assumptions) {
            Text(`改判条件：${card.items[0].assumptions}`).fontSize(13).lineHeight(20)
              .fontColor($r('app.color.pigo_muted')).width('100%')
          }
          if (card.items[0].firstStep) {
            Text(`第一步：${card.items[0].firstStep}`).fontSize(13).lineHeight(20)
              .fontColor($r('app.color.pigo_text')).width('100%')
          }
        }.width('100%').padding(12).borderRadius(10)
          .backgroundColor($r('app.color.pigo_control'))
          .border({ width: { left: 3 }, color: this.accent })
          .alignItems(HorizontalAlign.Start)
      }

      Column({ space: 9 }) {
        ForEach(card.items[0].options, (opt: DecisionOption) => {
          Column({ space: 7 }) {
            Row({ space: 8 }) {
              Text(`方案 ${opt.key}`).fontSize(12).fontWeight(FontWeight.Medium)
                .fontColor(this.inlineSelected(rawJson, card.items[0].id) === opt.key ? this.accent : $r('app.color.pigo_muted'))
              if (card.items[0].preferred === opt.key) {
                Text('推荐').fontSize(11).fontWeight(FontWeight.Medium)
                  .fontColor(this.accent).backgroundColor($r('app.color.pigo_panel'))
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 }).borderRadius(6)
              }
              Blank().layoutWeight(1)
              SymbolGlyph(this.inlineSelected(rawJson, card.items[0].id) === opt.key
                ? $r('sys.symbol.checkmark_circle_fill')
                : $r('sys.symbol.circle'))
                .fontSize(19)
                .fontColor([this.inlineSelected(rawJson, card.items[0].id) === opt.key ? this.accent : $r('app.color.pigo_muted')])
            }.width('100%').alignItems(VerticalAlign.Center)

            Text(opt.label).fontFamily($r('app.string.reading_font')).fontSize(14.5).fontWeight(FontWeight.Medium).lineHeight(21)
              .fontColor($r('app.color.pigo_text')).width('100%')

            if (opt.summary) {
              Text(opt.summary).fontSize(13).lineHeight(20)
                .fontColor($r('app.color.pigo_muted')).width('100%')
            }
            if (this.isInlineExpanded(this.inlineKey(rawJson, card.items[0].id)) &&
                (opt.reason || opt.tradeoff || opt.whyNot)) {
              Column({ space: 6 }) {
                Divider().color($r('app.color.pigo_line')).opacity(0.6)
                if (opt.reason) {
                  Text(`收益依据：${opt.reason}`).fontSize(13).lineHeight(20)
                    .fontColor($r('app.color.pigo_text')).width('100%')
                }
                if (opt.tradeoff) {
                  Text(`代价风险：${opt.tradeoff}`).fontSize(13).lineHeight(20)
                    .fontColor($r('app.color.pigo_muted')).width('100%')
                }
                if (opt.whyNot) {
                  Text(`局限：${opt.whyNot}`).fontSize(13).lineHeight(19)
                    .fontColor($r('app.color.pigo_muted')).width('100%')
                }
              }.width('100%').padding({ top: 3 }).alignItems(HorizontalAlign.Start)
            }
          }.width('100%').padding(12).borderRadius(12)
            .backgroundColor($r('app.color.pigo_control'))
            .border({
              width: this.inlineSelected(rawJson, card.items[0].id) === opt.key ? 1.5 : 0.5,
              color: this.inlineSelected(rawJson, card.items[0].id) === opt.key ? this.accent : $r('app.color.pigo_line'),
            })
            .alignItems(HorizontalAlign.Start)
            .onClick(() => { this.setInlineSelected(rawJson, card.items[0].id, opt.key); })
        }, (opt: DecisionOption) => `${card.items[0].id}-${opt.key}-${opt.label}`)

        Row({ space: 8 }) {
          Text('暂缓拍板 · 先带回看板过两天决定').fontSize(13)
            .fontWeight(this.inlineSelected(rawJson, card.items[0].id) === '' ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.inlineSelected(rawJson, card.items[0].id) === '' ? $r('app.color.pigo_text') : $r('app.color.pigo_muted'))
            .layoutWeight(1)
          SymbolGlyph(this.inlineSelected(rawJson, card.items[0].id) === ''
            ? $r('sys.symbol.checkmark_circle_fill')
            : $r('sys.symbol.circle'))
            .fontSize(18)
            .fontColor([this.inlineSelected(rawJson, card.items[0].id) === '' ? '#D97706' : $r('app.color.pigo_muted')])
        }.width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 }).borderRadius(10)
          .backgroundColor($r('app.color.pigo_control'))
          .border({
            width: this.inlineSelected(rawJson, card.items[0].id) === '' ? 1 : 0.5,
            color: this.inlineSelected(rawJson, card.items[0].id) === '' ? '#D97706' : $r('app.color.pigo_line'),
          })
          .onClick(() => { this.setInlineSelected(rawJson, card.items[0].id, ''); })
      }.width('100%')

      Row({ space: 8 }) {
        if (this.itemHasDetails(card.items[0])) {
          Button(this.isInlineExpanded(this.inlineKey(rawJson, card.items[0].id)) ? '收起论证' : '展开论证', { type: ButtonType.Normal })
            .height(32).padding({ left: 11, right: 11 }).borderRadius(9)
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.accent).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { this.toggleInlineExpanded(this.inlineKey(rawJson, card.items[0].id)); })
        }
        Blank().layoutWeight(1)
        Button('追问论证', { type: ButtonType.Normal })
          .height(32).padding({ left: 11, right: 11 }).borderRadius(9)
          .fontSize(12).fontColor($r('app.color.pigo_muted')).backgroundColor($r('app.color.pigo_control'))
          .onClick(() => { this.submitDecision?.(formatDecisionFollowUpPrompt(card.items[0]), false); })
      }.width('100%').alignItems(VerticalAlign.Center)

      if (this.submitDecision) {
        Row({ space: 8 }) {
          Button('带入输入框', { type: ButtonType.Normal })
            .height(40).padding({ left: 14, right: 14 }).borderRadius(11)
            .fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.pigo_text')).backgroundColor($r('app.color.pigo_control'))
            .onClick(() => {
              const sel: Record<string, string> = {};
              sel[card.items[0].id] = this.inlineSelected(rawJson, card.items[0].id);
              this.submitDecision?.(formatDecisionReply(card, sel), false);
            })
          Button(this.inlineSelected(rawJson, card.items[0].id)
            ? `确认选 ${this.inlineSelected(rawJson, card.items[0].id)} 并发送`
            : '暂缓并发送', { type: ButtonType.Normal })
            .layoutWeight(1).height(40).borderRadius(11)
            .fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.accentForeground).backgroundColor(this.accent)
            .onClick(() => {
              const sel: Record<string, string> = {};
              sel[card.items[0].id] = this.inlineSelected(rawJson, card.items[0].id);
              this.submitDecision?.(formatDecisionReply(card, sel), true);
            })
        }.width('100%')
      }
    }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
      .borderRadius(this.codeRadius)
      .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
  }

  @Builder
  decisionSummaryCard(card: DecisionCard, rawJson: string) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(card.title).fontFamily($r('app.string.reading_font')).fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text')).layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${card.items.length} 项待决策`).fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.accent)
      }.width('100%').alignItems(VerticalAlign.Center)

      Column({ space: 10 }) {
        ForEach(card.items.slice(0, 3), (item: DecisionItem, idx: number) => {
          Column({ space: 4 }) {
            Text(`${idx + 1}. ${item.topic}`).fontSize(14).fontWeight(FontWeight.Medium).lineHeight(20)
              .fontColor($r('app.color.pigo_text')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(item.options.map((opt: DecisionOption): string =>
              item.preferred === opt.key ? `方案${opt.key}(推荐): ${opt.label}` : `方案${opt.key}: ${opt.label}`
            ).join('  ·  '))
              .fontSize(12).lineHeight(18).fontColor($r('app.color.pigo_muted'))
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }.width('100%').padding(10).borderRadius(10)
            .backgroundColor($r('app.color.pigo_control'))
            .alignItems(HorizontalAlign.Start)
        }, (item: DecisionItem) => `${item.id}-${item.topic}`)

        if (card.items.length > 3) {
          Text(`还有 ${card.items.length - 3} 项待决策...`).fontSize(12).fontColor($r('app.color.pigo_muted'))
        }
      }.width('100%')

      if (this.openDecisionCard) {
        Button(`展开逐项拍板 (${card.items.length} 项)`, { type: ButtonType.Normal })
          .width('100%').height(40).borderRadius(11)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.accentForeground).backgroundColor(this.accent)
          .onClick(() => { this.openDecisionCard?.(rawJson); })
      }
    }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
      .borderRadius(this.codeRadius)
      .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
  }

  @Builder
  taskDraftCard(draft: ActionTaskDraft, rawJson: string) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(draft.title).fontFamily($r('app.string.reading_font')).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_text')).layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${draft.items.length} 条待办`).fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.accent)
      }.width('100%').alignItems(VerticalAlign.Center)

      Column({ space: 6 }) {
        ForEach(draft.items.slice(0, 4), (item: ActionDraftItem) => {
          Row({ space: 6 }) {
            Text(quadrantShortLabel(item.quadrant)).fontSize(10).fontWeight(FontWeight.Medium)
              .fontColor(quadrantColorHex(item.quadrant, this.darkMode))
              .backgroundColor(quadrantTintHex(item.quadrant, this.darkMode))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(5)
            Text(item.title).fontFamily($r('app.string.reading_font')).fontSize(13).fontColor($r('app.color.pigo_text'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Text(item.owner).fontSize(11).fontColor($r('app.color.pigo_muted')).maxLines(1)
          }.width('100%').alignItems(VerticalAlign.Center)
        }, (item: ActionDraftItem) => item.localId)
        if (draft.items.length > 4) {
          Text(`还有 ${draft.items.length - 4} 条事项...`).fontSize(12).fontColor($r('app.color.pigo_muted'))
        }
      }.width('100%')

      if (this.openTaskDraft) {
        Button(`编辑并落盘 (${draft.items.length} 条)`, { type: ButtonType.Normal })
          .width('100%').height(38).borderRadius(10)
          .fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.accentForeground).backgroundColor(this.accent)
          .onClick(() => { this.openTaskDraft?.(rawJson); })
      }
    }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
      .borderRadius(this.codeRadius)
      .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
  }

  @Builder
  inlineText(value: string, heading: boolean, tableCell: boolean = false, headingLevel: number = 0) {
    Text() {
      ForEach(inlineParts(value, this.feedReading), (part: InlinePart) => {
        if (part.kind === 'code') {
          Span(part.text).fontFamily('monospace').fontSize(14)
            .textBackgroundStyle({ color: $r('app.color.pigo_control'), radius: 4 })
        } else if (part.kind === 'link' || part.kind === 'image') {
          Span(part.text || part.target || '').fontColor(this.accent).decoration({ type: this.feedReading && heading ? TextDecorationType.None : TextDecorationType.Underline })
            .onClick(() => { if (part.target) this.openLink(part.target); })
        } else {
          Span(part.text).fontWeight(part.kind === 'bold' ? FontWeight.Bold : (heading ? FontWeight.Medium : FontWeight.Normal))
            .fontStyle(part.kind === 'italic' ? FontStyle.Italic : FontStyle.Normal)
            .decoration({ type: part.kind === 'strike' ? TextDecorationType.LineThrough : TextDecorationType.None })
        }
      }, (part: InlinePart, index: number) => `${index}-${part.kind}-${part.text}-${part.target ?? ''}`)
    }.fontFamily($r('app.string.reading_font'))
      .fontSize(heading ? (headingLevel === 1 ? 21 : headingLevel === 2 ? 19 : 17) : 16)
      .fontColor($r('app.color.pigo_text'))
      .lineHeight(heading ? (headingLevel === 1 ? 29 : headingLevel === 2 ? 27 : 25) : 26)
      .lineBreakStrategy(!this.feedReading || tableCell ? LineBreakStrategy.GREEDY :
        (heading ? LineBreakStrategy.BALANCED : LineBreakStrategy.HIGH_QUALITY))
      .wordBreak(tableCell ? WordBreak.BREAK_ALL : WordBreak.BREAK_WORD).copyOption(CopyOptions.LocalDevice).width('100%')
      // Text 的选中文字拖拽由系统管理；自定义 onDragStart 会与选区手势冲突。
      .draggable(true)
  }

  @Builder
  feedParagraph(text: string) {
    Column({ space: 7 }) {
      ForEach(feedReadingRows(text), (row: FeedReadingRow) => {
        if (row.kind === 'heading') {
          this.inlineText(row.text, true, false, 2)
        } else if (row.kind === 'text') {
          this.inlineText(row.text, false)
        } else {
          Row({ space: 7 }) {
            Text(row.marker)
              .fontSize(row.kind === 'field' ? 14 : 15)
              .fontWeight(FontWeight.Medium)
              .fontColor(row.kind === 'item' ? $r('app.color.pigo_muted') : this.accent)
              .lineHeight(26)
              .constraintSize({ minWidth: row.kind === 'field' ? 60 : 9 })
            Column({ space: 4 }) {
              this.inlineText(row.text, row.kind === 'story' || row.kind === 'signal', false, 3)
              if (row.meta) {
                Text(row.meta).fontSize(13).lineHeight(20).fontColor($r('app.color.pigo_muted'))
                  .wordBreak(WordBreak.BREAK_WORD).width('100%').copyOption(CopyOptions.LocalDevice)
              }
              if (row.detail) {
                this.inlineText(row.detail, false)
              }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Top)
        }
      }, (row: FeedReadingRow, index: number): string => `${index}-${row.kind}-${row.marker}-${row.text}-${row.meta}-${row.detail}`)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  table(rows: string[][], source: string) {
    Column({ space: 6 }) {
      if (this.allowLandscape && this.contentWidth > 0 && rows[0].length * TABLE_COLUMN_WIDTH > this.contentWidth) {
        Row() {
          Button('横屏查看', { type: ButtonType.Normal }).fontSize(13).height(34).borderRadius(8)
            .backgroundColor($r('app.color.pigo_control')).fontColor($r('app.color.pigo_text'))
            .onClick(() => { this.openLandscape(source); })
        }.width('100%').justifyContent(FlexAlign.End)
      }
      Scroll() {
        Column() {
          ForEach(rows, (row: string[], rowIndex: number) => {
            Row() {
              ForEach(row, (cell: string) => {
                Column() {
                  this.inlineText(cell, rowIndex === 0, true)
                }.width(TABLE_COLUMN_WIDTH).flexShrink(0).padding({ left: 8, right: 8, top: 4, bottom: 4 })
              }, (cell: string, index: number) => `${index}-${cell}`)
            }.width('100%').backgroundColor(rowIndex === 0 ? $r('app.color.pigo_control') : $r('app.color.pigo_panel'))
              .border({ width: { bottom: 1 }, color: $r('app.color.pigo_line') })
          }, (row: string[], index: number) => `${index}-${JSON.stringify(row)}`)
        }.width(rows[0].length * TABLE_COLUMN_WIDTH).alignItems(HorizontalAlign.Start)
          .padding({ bottom: 6 })
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.On).width('100%').align(Alignment.TopStart)
    }.width('100%')
  }

  @Builder
  invalidStructuredCard(notice: string, rawText: string) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(notice).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.pigo_muted')).layoutWeight(1)
        if (this.copyCode && rawText) {
          Button('复制原文', { type: ButtonType.Normal })
            .height(28).padding({ left: 10, right: 10 }).borderRadius(7)
            .fontSize(12).fontColor($r('app.color.pigo_text'))
            .backgroundColor($r('app.color.pigo_control'))
            .onClick(() => { this.copyCode?.(rawText); })
        }
      }.width('100%').alignItems(VerticalAlign.Center)
      if (rawText.trim()) {
        Text(rawText.trim()).fontSize(13).fontFamily('monospace').lineHeight(20)
          .fontColor($r('app.color.pigo_text')).wordBreak(WordBreak.BREAK_ALL)
          .copyOption(CopyOptions.LocalDevice).width('100%')
      }
    }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
      .borderRadius(this.codeRadius)
      .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
  }

  build() {
    Column({ space: 12 }) {
      ForEach(contentBlocks(this.text), (block: ContentBlock) => {
        if (block.kind === 'code' && isTaskDraftLanguage(block.language)) {
          if (parseActionTaskDraft(block.text)) {
            this.taskDraftCard(parseActionTaskDraft(block.text)!, block.text)
          } else if (block.closed) {
            this.invalidStructuredCard('待办草案格式未识别，可复制原始内容或让 AI 按标准 JSON 重新输出', block.text)
          } else {
            Row({ space: 8 }) {
              Text('正在整理行动事项草案...').fontSize(13).fontColor($r('app.color.pigo_muted'))
            }.width('100%').padding(12).borderRadius(this.codeRadius)
              .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
              .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
          }
        } else if (block.kind === 'code' && isDecisionCardLanguage(block.language)) {
          if (parseDecisionCard(block.text)) {
            if (parseDecisionCard(block.text)!.items.length === 1 && this.submitDecision) {
              this.inlineDecisionCard(parseDecisionCard(block.text)!, block.text)
            } else {
              this.decisionSummaryCard(parseDecisionCard(block.text)!, block.text)
            }
          } else if (block.closed) {
            this.invalidStructuredCard('决策卡格式未识别，可复制原始内容或让 AI 按标准 JSON 重新输出', block.text)
          } else {
            Row({ space: 8 }) {
              Text('正在整理决策分支...').fontSize(13).fontColor($r('app.color.pigo_muted'))
            }.width('100%').padding(12).borderRadius(this.codeRadius)
              .backgroundColor(this.codeBg || $r('app.color.pigo_panel'))
              .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
          }
        } else if (block.kind === 'code') {
          Column() {
            if (block.language || this.copyCode) {
              Row() {
                Text(block.language || '代码').fontSize(12).fontWeight(FontWeight.Medium)
                  .fontColor(block.language ? this.accent : $r('app.color.pigo_muted')).layoutWeight(1)
                if (this.copyCode && block.text) {
                  Button({ type: ButtonType.Normal }) {
                    SymbolGlyph($r('sys.symbol.rectangle_on_rectangle')).fontSize(15)
                      .fontColor([$r('app.color.pigo_muted')])
                  }.width(30).height(28).padding(0).borderRadius(7).backgroundColor(Color.Transparent)
                    .accessibilityText('复制代码')
                    .onClick(() => { this.copyCode?.(block.text); })
                }
              }.width('100%').padding({ left: 12, right: 8, top: 6, bottom: 6 })
                .backgroundColor(this.codeHeaderBg || $r('app.color.pigo_control'))
                .border({ width: { bottom: 0.5 }, color: this.codeBorder || $r('app.color.pigo_line') })
            }
            Text(block.text).fontSize(14).fontFamily('monospace').lineHeight(22).fontColor($r('app.color.pigo_text'))
              .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice).width('100%').draggable(true)
              .padding({ left: 12, right: 12, top: 10, bottom: 12 })
          }.alignItems(HorizontalAlign.Start).width('100%').clip(true)
            .backgroundColor(this.codeBg || $r('app.color.pigo_panel')).borderRadius(this.codeRadius)
            .border({ width: 1, radius: this.codeRadius, color: this.codeBorder || $r('app.color.pigo_line') })
        } else if (block.kind === 'image' && block.target) {
          ChatImage({
            label: block.text,
            remoteUrl: /^https?:\/\/[^\s]+$/i.test(block.target) ? block.target : '',
            load: (): Promise<string> => this.loadImage(block.target ?? ''),
            open: (source: string, label: string) => { this.openImage(source, label); }
          })
        } else if (block.kind === 'table' && block.rows) {
          this.table(block.rows, block.text)
        } else if (block.kind === 'divider') {
          Divider().color($r('app.color.pigo_line'))
        } else if (block.kind === 'quote') {
          Column() {
            this.inlineText(block.text, false)
          }.padding({ left: 12 }).width('100%')
            .border({ width: { left: 3 }, color: this.accent })
        } else if (this.feedReading && block.kind === 'paragraph') {
          this.feedParagraph(block.text)
        } else {
          this.inlineText(block.text, block.kind === 'heading', false, block.level ?? 2)
        }
      }, (block: ContentBlock, index: number) =>
        `${index}-${block.kind}-${block.level ?? 0}-${block.closed ? 1 : 0}-${block.text}-${block.language ?? ''}-${block.target ?? ''}`)
    }.width('100%').alignItems(HorizontalAlign.Start)
      .onAreaChange((_: Area, area: Area) => {
        this.contentWidth = Number(area.width);
      })
  }
}
