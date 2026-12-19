import type { FeedCard } from './PiGoTypes';

// These are display rows for ordinary feed paragraphs. Markdown tables,
// quotes, fenced code and images are handled by the regular block parser.
export interface FeedReadingRow {
  kind: 'text' | 'heading' | 'field' | 'item' | 'signal' | 'story';
  text: string;
  marker?: string;
  meta?: string;
  detail?: string;
}

function comparable(text: string): string {
  return text.replace(/[#*_\x60>~\-\s]/g, '');
}

export function feedDetailBody(card: FeedCard): string {
  const body = card.markdown || card.summary || card.title;
  const first = /^\s*#{1,6}[ \t]+([^\r\n]+)\r?\n/.exec(body);
  if (first && first[1].trim().replace(/^\*\*(.+)\*\*$/, '$1') === card.title.trim()) {
    return body.slice(first[0].length).trimStart();
  }
  return body;
}

export function showFeedSummary(card: FeedCard): boolean {
  if (!card.markdown || !card.summary || card.summary === card.title || card.summary.length > 180) return false;
  const start = comparable(card.summary).slice(0, 24);
  if (!start) return false;
  return !comparable(card.markdown.slice(0, 512)).startsWith(start) &&
    !comparable(feedDetailBody(card).slice(0, 512)).startsWith(start);
}

function sourceLinks(text: string): string {
  if (!/^(?:来源链接|来源|参考链接|原文链接)[：:]\s*https?:\/\//.test(text)) return text;
  return text.replace(/https?:\/\/([^\s\/；，。<>]+)[^\s；，。<>]*/g, (url: string, host: string): string =>
    `[${host.replace(/^www\./, '')}](<${url}>)`);
}

export function feedReadingRows(paragraph: string): FeedReadingRow[] {
  const rows: FeedReadingRow[] = [];
  const lines = paragraph.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    // Some older reports contain a control byte in place of a label.
    const line = raw.replace(/^(\s*•\s*)\x01[：:]\s*/, '$1').replace(/[\x00-\x08\x0B-\x1F\x7F]/g, '').trim();
    if (!line || line === '•') continue;
    const section = /^【([^】]{1,16})】\s*(.*)$/.exec(line);
    if (section && !section[2]) {
      rows.push({ kind: 'heading', text: section[1] });
      continue;
    }
    if (section && section[1].length <= 4) {
      rows.push({ kind: 'field', marker: section[1], text: section[2] });
      continue;
    }
    if (/^■\s+/.test(line)) {
      rows.push({ kind: 'heading', text: line.slice(1).trim() });
      continue;
    }
    const story = /^(\d+[.)])\s+(.+?)\s+｜\s+(来源[：:].+?)\s+｜\s+要点[：:]\s*(.+)$/.exec(line);
    if (story) {
      rows.push({ kind: 'story', marker: story[1], text: story[2], meta: story[3], detail: story[4] });
      continue;
    }
    const item = /^([•☐☑▸]|\d+[.)])\s+(.+)$/.exec(line);
    if (item) {
      rows.push({ kind: item[1] === '▸' ? 'signal' : 'item', marker: item[1], text: sourceLinks(item[2]) });
      continue;
    }
    const last = rows[rows.length - 1];
    if (last && last.kind === 'signal' && /^\s/.test(raw)) {
      last.detail = last.detail ? last.detail + '\n' + line : line;
      continue;
    }
    // Reflow indented list continuations and soft wraps inside a Chinese
    // sentence. A Markdown hard break, label or sentence end starts a new row.
    if (last && (last.kind === 'text' || (last.kind === 'item' && /^\s/.test(raw))) &&
      !/ {2}$/.test(lines[i - 1]) && /[\u3400-\u9fff，、]$/.test(last.text) &&
      /^[\u3400-\u9fff]/.test(line) && !/^[^：:]{1,8}[：:]/.test(line)) {
      last.text += line;
    } else {
      rows.push({ kind: 'text', text: sourceLinks(line) });
    }
  }
  return rows;
}
