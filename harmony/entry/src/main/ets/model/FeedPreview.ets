import type { FeedCard } from './PiGoTypes';

// Only format the list preview. Detail, copy and speech keep the original text.
function plainPreview(text: string): string {
  return text.replace(/[\x00-\x08\x0B-\x1F\x7F]/g, '')
    .replace(/\|(?:\s*:?-{3,}:?\s*\|)+/g, ' ')
    .replace(/\s+\|\s+/g, ' · ')
    .replace(/!\[[^\]]*\]\([^)]+\)/g, ' ')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/(^|\s)#{1,6}\s+/g, '$1')
    .replace(/\*\*|~~|`+/g, '')
    .replace(/\s+/g, ' ').trim();
}

export function feedListTitle(card: FeedCard): string {
  const title = card.title.trim();
  if (card.channel === 'agent') {
    const skill = /^<skill\s+[^>]*?name=["']([^"']+)["']/.exec(title);
    if (skill) return skill[1] + (card.priority === 'live_view' ? ' · 运行中' : '');
  }
  return plainPreview(title) || title;
}

export function feedListSummary(card: FeedCard): string {
  const title = feedListTitle(card);
  const sources = card.card_type === 'digest'
    ? [card.markdown_preview || '', card.summary] : [card.summary, card.markdown_preview || ''];
  for (const source of sources) {
    let line = plainPreview(source || '');
    if (line === title) continue;
    if (title && line.startsWith(title) && /^[\s·|｜:：—]/.test(line.slice(title.length))) {
      line = line.slice(title.length).replace(/^[\s·|｜:：—]+/, '');
    }
    if (card.channel === 'stock') {
      const field = /^【([^】]+)】\s*([^【]+)/.exec(line);
      if (field) return field[2].trim();
    }
    if (card.channel === 'daily') {
      line = line.replace(/^今日一句话概览\s+/, '');
    }
    if (line) return line;
  }
  return (card.tags || []).slice(0, 3).map((tag: string): string => `#${tag}`).join('  ');
}
