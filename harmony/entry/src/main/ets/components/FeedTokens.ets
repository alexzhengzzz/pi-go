import { vibrator } from '@kit.SensorServiceKit';
import { themeStyle } from '../Appearance';
import { FeedCard } from '../model/PiGoTypes';

export type FeedHapticKind = 'tick' | 'soft' | 'confirm';

export interface FeedChannelPalette {
  main: string;
  soft: string;
  border: string;
  onMain: string;
}

export interface FeedSemanticColors {
  up: string;
  upSoft: string;
  upBorder: string;
  down: string;
  downSoft: string;
  downBorder: string;
  urgent: string;
  urgentSoft: string;
  urgentBorder: string;
  star: string;
  starSoft: string;
  starBorder: string;
  readTitle: string;
  readSummary: string;
  unreadSummary: string;
  hairline: string;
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
  up: '#E11D48',
  upSoft: '#FFF0F3',
  upBorder: '#FECDD3',
  down: '#059669',
  downSoft: '#ECFDF5',
  downBorder: '#A7F3D0',
  urgent: '#EA580C',
  urgentSoft: '#FFF7ED',
  urgentBorder: '#FED7AA',
  star: '#D97706',
  starSoft: '#FFFBEB',
  starBorder: '#FDE68A',
  readTitle: '#273242',
  readSummary: '#526072',
  unreadSummary: '#3E4C5E',
  hairline: '#1417212D',
  skeleton: '#141E293B',
  skeletonPulse: '#241E293B',
  swipeReadBg: '#2563EB',
  swipeStarBg: '#D97706',
  swipeDeleteBg: '#DC2626',
  undoBg: '#F017202B',
  undoBorder: '#30FFFFFF',
  undoText: '#F8FAFC',
  undoMuted: '#CBD5E1',
  undoAction: '#60A5FA',
  undoTrack: '#2CFFFFFF'
};

const DARK_FEED_COLORS: FeedSemanticColors = {
  up: '#FB7185',
  upSoft: '#2E3B1822',
  upBorder: '#66FB7185',
  down: '#34D399',
  downSoft: '#28123328',
  downBorder: '#5834D399',
  urgent: '#FB923C',
  urgentSoft: '#2E3D2212',
  urgentBorder: '#5EFB923C',
  star: '#FBBF24',
  starSoft: '#2E3B2B10',
  starBorder: '#5CFBBF24',
  readTitle: '#D1DAE6',
  readSummary: '#94A3B8',
  unreadSummary: '#B8C4D4',
  hairline: '#1EFFFFFF',
  skeleton: '#18FFFFFF',
  skeletonPulse: '#2AFFFFFF',
  swipeReadBg: '#3B82F6',
  swipeStarBg: '#D97706',
  swipeDeleteBg: '#DC2626',
  undoBg: '#F4202938',
  undoBorder: '#3CD8E8FA',
  undoText: '#F8FAFC',
  undoMuted: '#A8B7C9',
  undoAction: '#60A5FA',
  undoTrack: '#28FFFFFF'
};

const LIGHT_CHANNEL_ALL: FeedChannelPalette = {
  main: '#2563EB',
  soft: '#EFF6FF',
  border: '#BFDBFE',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_ALL: FeedChannelPalette = {
  main: '#60A5FA',
  soft: '#2A1E3A5F',
  border: '#5A60A5FA',
  onMain: '#0B1220'
};

const LIGHT_CHANNEL_STOCK: FeedChannelPalette = {
  main: '#E11D48',
  soft: '#FFF1F2',
  border: '#FECDD3',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_STOCK: FeedChannelPalette = {
  main: '#FB7185',
  soft: '#30431824',
  border: '#5EFB7185',
  onMain: '#220A10'
};

const LIGHT_CHANNEL_DAILY: FeedChannelPalette = {
  main: '#2563EB',
  soft: '#EFF6FF',
  border: '#BFDBFE',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_DAILY: FeedChannelPalette = {
  main: '#60A5FA',
  soft: '#2E182D4F',
  border: '#5E60A5FA',
  onMain: '#0B1628'
};

const LIGHT_CHANNEL_AGENT: FeedChannelPalette = {
  main: '#7C3AED',
  soft: '#F5F3FF',
  border: '#DDD6FE',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_AGENT: FeedChannelPalette = {
  main: '#A78BFA',
  soft: '#302A1D4D',
  border: '#5EA78BFA',
  onMain: '#180E2E'
};

const LIGHT_CHANNEL_STARRED: FeedChannelPalette = {
  main: '#D97706',
  soft: '#FFFBEB',
  border: '#FDE68A',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_STARRED: FeedChannelPalette = {
  main: '#FBBF24',
  soft: '#303D2B0E',
  border: '#5EFBBF24',
  onMain: '#231604'
};

const LIGHT_CHANNEL_SYSTEM: FeedChannelPalette = {
  main: '#0D9488',
  soft: '#F0FDFA',
  border: '#99F6E4',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_SYSTEM: FeedChannelPalette = {
  main: '#2DD4BF',
  soft: '#2E113330',
  border: '#5E2DD4BF',
  onMain: '#06201D'
};

export function feedColors(darkMode: boolean): FeedSemanticColors {
  return darkMode ? DARK_FEED_COLORS : LIGHT_FEED_COLORS;
}

export function feedChannelPalette(channel: string, darkMode: boolean): FeedChannelPalette {
  if (channel === 'stock') return darkMode ? DARK_CHANNEL_STOCK : LIGHT_CHANNEL_STOCK;
  if (channel === 'daily') return darkMode ? DARK_CHANNEL_DAILY : LIGHT_CHANNEL_DAILY;
  if (channel === 'agent') return darkMode ? DARK_CHANNEL_AGENT : LIGHT_CHANNEL_AGENT;
  if (channel === 'starred') return darkMode ? DARK_CHANNEL_STARRED : LIGHT_CHANNEL_STARRED;
  if (channel === 'all') return darkMode ? DARK_CHANNEL_ALL : LIGHT_CHANNEL_ALL;
  return darkMode ? DARK_CHANNEL_SYSTEM : LIGHT_CHANNEL_SYSTEM;
}

export function feedChannelSymbol(channel: string): Resource {
  if (channel === 'stock') return $r('sys.symbol.arrow_up');
  if (channel === 'daily') return $r('sys.symbol.doc');
  if (channel === 'agent') return $r('sys.symbol.code_square');
  if (channel === 'starred') return $r('sys.symbol.star_fill');
  return $r('sys.symbol.bell_fill');
}

export function feedRadii(themeId: string): FeedConcentricRadii {
  const outer = themeStyle(themeId).cardRadius;
  return {
    outer: outer,
    inner: Math.max(8, outer - 6),
    badge: Math.max(5, Math.min(8, Math.round(outer * 0.42))),
    media: Math.max(8, outer - 5),
    toolbar: Math.max(12, Math.min(18, outer))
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
  if (card.channel === 'agent') return '任务';
  return '系统';
}

export function feedChannelLabel(channel: string): string {
  if (channel === 'stock') return '盯盘';
  if (channel === 'daily') return '日报';
  if (channel === 'agent') return '任务';
  if (channel === 'starred') return '收藏';
  return '系统';
}

export function feedCardAccentHex(card: FeedCard, darkMode: boolean): string {
  const colors = feedColors(darkMode);
  if (card.card_type === 'signal' || card.channel === 'stock') {
    const change = feedExtractChange(card);
    if (change.direction === 'down') return colors.down;
    if (change.direction === 'up' || card.priority === 'live_view') return colors.up;
    if (card.priority === 'urgent') return colors.urgent;
    return feedChannelPalette('stock', darkMode).main;
  }
  if (card.priority === 'live_view') return colors.up;
  if (card.priority === 'urgent') return colors.urgent;
  return feedChannelPalette(card.channel, darkMode).main;
}

export function feedReadTimeLabel(card: FeedCard): string {
  const text = (card.markdown || card.markdown_preview || card.summary || '').trim();
  const length = text.length;
  if (length < 80) return '';
  if (card.has_markdown && !card.markdown) {
    return '含长文';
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
