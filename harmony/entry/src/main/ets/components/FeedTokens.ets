import { vibrator } from '@kit.SensorServiceKit';
import { isPureTheme, themePalette, themeStyle } from '../Appearance';
import { FeedCard } from '../model/PiGoTypes';

export type FeedHapticKind = 'tick' | 'soft' | 'confirm';

export interface FeedSemanticColors {
  up: string;
  down: string;
  urgent: string;
  star: string;
  unreadPip: string;
  readTitle: string;
  readSummary: string;
  readMeta: string;
  unreadSummary: string;
  tabActiveBg: string;
  tabActiveText: string;
  tabInactiveText: string;
  tabCountText: string;
  groupBg: string;
  groupBorder: string;
  spotlightBg: string;
  spotlightBorder: string;
  readerBg: string;
  editorialRule: string;
  capsuleBg: string;
  capsuleBorder: string;
  capsuleShadow: string;
  hairline: string;
  rowDivider: string;
  skeleton: string;
  skeletonPulse: string;
  swipeReadBg: string;
  swipeStarBg: string;
  swipeDeleteBg: string;
  undoBg: string;
  undoBorder: string;
  undoText: string;
  undoMuted: string;
  undoAction: string;
  undoTrack: string;
}

export interface FeedConcentricRadii {
  outer: number;
  inner: number;
  badge: number;
  media: number;
  toolbar: number;
}

export interface FeedChangeMetric {
  text: string;
  direction: 'up' | 'down' | 'none';
}

const LIGHT_FEED_COLORS: FeedSemanticColors = {
  up: '#993E32',
  down: '#38634E',
  urgent: '#993E32',
  star: '#1B365D',
  unreadPip: '#1B365D',
  readTitle: '#504E49',
  readSummary: '#6B6A64',
  readMeta: '#6B6A64',
  unreadSummary: '#504E49',
  tabActiveBg: '#E4ECF5',
  tabActiveText: '#1B365D',
  tabInactiveText: '#504E49',
  tabCountText: '#6B6A64',
  groupBg: '#FAF9F5',
  groupBorder: '#E5E3D8',
  spotlightBg: '#FAF9F5',
  spotlightBorder: '#D0DCE9',
  readerBg: '#F5F4ED',
  editorialRule: '#1B365D',
  capsuleBg: '#FAF9F5',
  capsuleBorder: '#DBD8CB',
  capsuleShadow: '#10141413',
  hairline: '#E5E3D8',
  rowDivider: '#E5E3D8',
  skeleton: '#E8E6DC',
  skeletonPulse: '#DEDBD0',
  swipeReadBg: '#1B365D',
  swipeStarBg: '#504E49',
  swipeDeleteBg: '#993E32',
  undoBg: '#30302E',
  undoBorder: '#504E49',
  undoText: '#FAF9F5',
  undoMuted: '#D6D4C9',
  undoAction: '#ACCAEE',
  undoTrack: '#504E49'
};

const DARK_FEED_COLORS: FeedSemanticColors = {
  up: '#F2AAA0',
  down: '#9CCCAF',
  urgent: '#F2AAA0',
  star: '#ACCAEE',
  unreadPip: '#ACCAEE',
  readTitle: '#D6D4C9',
  readSummary: '#BDBBB1',
  readMeta: '#BDBBB1',
  unreadSummary: '#D6D4C9',
  tabActiveBg: '#253346',
  tabActiveText: '#ACCAEE',
  tabInactiveText: '#D6D4C9',
  tabCountText: '#BDBBB1',
  groupBg: '#21211F',
  groupBorder: '#3D3D3A',
  spotlightBg: '#21211F',
  spotlightBorder: '#384B65',
  readerBg: '#141413',
  editorialRule: '#ACCAEE',
  capsuleBg: '#21211F',
  capsuleBorder: '#504E49',
  capsuleShadow: '#18000000',
  hairline: '#3D3D3A',
  rowDivider: '#3D3D3A',
  skeleton: '#30302E',
  skeletonPulse: '#3D3D3A',
  swipeReadBg: '#2D5A8A',
  swipeStarBg: '#504E49',
  swipeDeleteBg: '#993E32',
  undoBg: '#30302E',
  undoBorder: '#504E49',
  undoText: '#FAF9F5',
  undoMuted: '#D6D4C9',
  undoAction: '#ACCAEE',
  undoTrack: '#504E49'
};

export function feedColors(darkMode: boolean): FeedSemanticColors {
  return darkMode ? DARK_FEED_COLORS : LIGHT_FEED_COLORS;
}

export function feedReaderCanvas(themeId: string, darkMode: boolean): string {
  if (isPureTheme(themeId)) {
    return themePalette(themeId, darkMode).canvas;
  }
  return feedColors(darkMode).readerBg;
}

export function feedGroupSurfaceBg(themeId: string, darkMode: boolean): string {
  if (isPureTheme(themeId)) {
    return themePalette(themeId, darkMode).cardBg;
  }
  return feedColors(darkMode).groupBg;
}

export function feedChannelSymbol(channel: string): Resource {
  if (channel === 'stock') return $r('sys.symbol.arrow_up');
  if (channel === 'daily') return $r('sys.symbol.doc');
  if (channel === 'agent') return $r('sys.symbol.code_square');
  if (channel === 'starred') return $r('sys.symbol.star_fill');
  return $r('sys.symbol.bell_fill');
}

export function feedRadii(themeId: string): FeedConcentricRadii {
  const outer = Math.min(18, themeStyle(themeId).cardRadius);
  return {
    outer: outer,
    inner: Math.max(8, outer - 5),
    badge: 6,
    media: Math.max(8, outer - 4),
    toolbar: 22
  };
}

export function feedHaptic(kind: FeedHapticKind = 'soft'): void {
  const effectId = kind === 'tick'
    ? 'haptic.clock.timer'
    : kind === 'confirm'
      ? 'haptic.effect.sharp'
      : 'haptic.effect.soft';
  try {
    vibrator.startVibration(
      { type: 'preset', effectId: effectId, count: 1 },
      { id: 0, usage: 'touch' }
    ).catch(() => {
      if (effectId !== 'haptic.effect.soft') {
        try {
          vibrator.startVibration(
            { type: 'preset', effectId: 'haptic.effect.soft', count: 1 },
            { id: 0, usage: 'touch' }
          ).catch(() => {});
        } catch {}
      }
    });
  } catch { /* Ignore devices without haptics. */ }
}

function padTwo(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

export function feedRelativeTime(ms: number): string {
  if (!ms || ms <= 0) return '';
  const now = Date.now();
  const diff = now - ms;
  if (diff < 60_000 && diff >= -60_000) return '刚刚';
  if (diff >= 60_000 && diff < 3_600_000) return `${Math.floor(diff / 60_000)}m前`;
  const date = new Date(ms);
  const current = new Date(now);
  const hm = `${padTwo(date.getHours())}:${padTwo(date.getMinutes())}`;
  if (date.getFullYear() === current.getFullYear() &&
    date.getMonth() === current.getMonth() &&
    date.getDate() === current.getDate()) {
    return hm;
  }
  if (date.getFullYear() === current.getFullYear()) {
    return `${padTwo(date.getMonth() + 1)}-${padTwo(date.getDate())} ${hm}`;
  }
  return `${date.getFullYear()}-${padTwo(date.getMonth() + 1)}-${padTwo(date.getDate())}`;
}

export function feedCompactDate(ms: number): string {
  if (!ms || ms <= 0) return '';
  const date = new Date(ms);
  return `${date.getMonth() + 1}月${date.getDate()}日 ${padTwo(date.getHours())}:${padTwo(date.getMinutes())}`;
}

export function feedFullTime(ms: number): string {
  if (!ms || ms <= 0) return '';
  const date = new Date(ms);
  return `${date.getFullYear()}-${padTwo(date.getMonth() + 1)}-${padTwo(date.getDate())} ${padTwo(date.getHours())}:${padTwo(date.getMinutes())}`;
}

export function feedDayGroupKey(ms: number): string {
  if (!ms || ms <= 0) return 'earlier';
  const now = new Date();
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const yesterdayStart = todayStart - 86_400_000;
  if (ms >= todayStart) return 'today';
  if (ms >= yesterdayStart) return 'yesterday';
  return 'earlier';
}

export function feedDayGroupLabel(key: string): string {
  if (key === 'today') return '今天';
  if (key === 'yesterday') return '昨天';
  return '更早';
}

export function feedExtractChange(card: FeedCard): FeedChangeMetric {
  const source = `${card.title} ${card.summary}`;
  const match = /([+-]\d+(?:\.\d+)?%)/.exec(source);
  if (!match) return { text: '', direction: 'none' };
  const text = match[1];
  return {
    text: text,
    direction: text.startsWith('-') ? 'down' : 'up'
  };
}

export function feedProviderLabel(card: FeedCard): string {
  const provider = card.session_ref?.provider ?? '';
  if (provider === 'codex') return 'CODEX';
  if (provider === 'agy') return 'AGY';
  if (provider === 'pi') return 'PI';
  if (provider === 'dsh') return 'DSH';
  if (card.channel === 'agent') return 'AI';
  return '系统';
}

export function feedChannelLabel(channel: string): string {
  if (channel === 'stock') return '盯盘';
  if (channel === 'daily') return '日报';
  if (channel === 'agent' || channel === 'ai') return 'AI';
  if (channel === 'info') return '资讯';
  if (channel === 'starred') return '收藏';
  return '系统';
}

export function feedCardAccentHex(card: FeedCard, darkMode: boolean): string {
  const colors = feedColors(darkMode);
  if (card.priority === 'live_view') return colors.up;
  if (card.priority === 'urgent') return colors.urgent;
  if (card.card_type === 'signal' || card.channel === 'stock') {
    const change = feedExtractChange(card);
    if (change.direction === 'down') return colors.down;
    if (change.direction === 'up') return colors.up;
  }
  return colors.unreadPip;
}

export function feedReadTimeLabel(card: FeedCard): string {
  const text = (card.markdown || card.markdown_preview || card.summary || '').trim();
  const length = text.length;
  if (length < 80) return '';
  if (card.has_markdown && !card.markdown) {
    return '长文';
  }
  const minutes = Math.max(1, Math.round(length / 360));
  return `约 ${minutes} 分钟`;
}

export function feedWorkspaceShortName(workspace?: string): string {
  if (!workspace) return '';
  const cleaned = workspace.replace(/\/+$/, '');
  const idx = cleaned.lastIndexOf('/');
  return idx >= 0 ? cleaned.slice(idx + 1) : cleaned;
}

export function isFeedCardUnread(card: FeedCard): boolean {
  return card.read_at === null || card.read_at === undefined;
}
