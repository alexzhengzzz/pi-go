import { vibrator } from '@kit.SensorServiceKit';
import { isPureTheme, themePalette, themeStyle } from '../Appearance';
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
  spotlightShadow: string;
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
  up: '#D92D50',
  upSoft: '#FFF2F4',
  upBorder: '#FAD1D8',
  down: '#0D8A62',
  downSoft: '#EEFBF5',
  downBorder: '#BCEAD5',
  urgent: '#D95D16',
  urgentSoft: '#FFF6F0',
  urgentBorder: '#F9D8C2',
  star: '#C87A12',
  starSoft: '#FFFBEB',
  starBorder: '#F7E1A8',
  unreadPip: '#2B5FD9',
  readTitle: '#758294',
  readSummary: '#94A0B0',
  readMeta: '#9CA7B6',
  unreadSummary: '#465466',
  tabActiveBg: '#1217212D',
  tabActiveText: '#17212D',
  tabInactiveText: '#667487',
  tabCountText: '#8693A4',
  groupBg: '#F5FFFFFF',
  groupBorder: '#1417212D',
  spotlightBg: '#FCFFFFFF',
  spotlightBorder: '#1C17212D',
  spotlightShadow: '#0D17212D',
  readerBg: '#F8F7F4',
  editorialRule: '#2417212D',
  capsuleBg: '#EEFFFFFF',
  capsuleBorder: '#1A17212D',
  capsuleShadow: '#1617212D',
  hairline: '#1417212D',
  rowDivider: '#0F17212D',
  skeleton: '#101E293B',
  skeletonPulse: '#1E1E293B',
  swipeReadBg: '#3B6CB7',
  swipeStarBg: '#C47F1B',
  swipeDeleteBg: '#C83A3A',
  undoBg: '#F01A222D',
  undoBorder: '#2AFFFFFF',
  undoText: '#F8FAFC',
  undoMuted: '#CBD5E1',
  undoAction: '#7DB4FA',
  undoTrack: '#26FFFFFF'
};

const DARK_FEED_COLORS: FeedSemanticColors = {
  up: '#F47288',
  upSoft: '#293B1822',
  upBorder: '#54F47288',
  down: '#38C994',
  downSoft: '#24123328',
  downBorder: '#4C38C994',
  urgent: '#F59342',
  urgentSoft: '#293D2212',
  urgentBorder: '#52F59342',
  star: '#EEB634',
  starSoft: '#293B2B10',
  starBorder: '#50EEB634',
  unreadPip: '#67A3F8',
  readTitle: '#738091',
  readSummary: '#5D6979',
  readMeta: '#616D7E',
  unreadSummary: '#AEBACC',
  tabActiveBg: '#1FFFFFFF',
  tabActiveText: '#EFF3F8',
  tabInactiveText: '#8390A2',
  tabCountText: '#6C798B',
  groupBg: '#EB191D23',
  groupBorder: '#16FFFFFF',
  spotlightBg: '#F51E232B',
  spotlightBorder: '#24FFFFFF',
  spotlightShadow: '#38000000',
  readerBg: '#13161A',
  editorialRule: '#28FFFFFF',
  capsuleBg: '#EB1E232B',
  capsuleBorder: '#22FFFFFF',
  capsuleShadow: '#48000000',
  hairline: '#18FFFFFF',
  rowDivider: '#12FFFFFF',
  skeleton: '#14FFFFFF',
  skeletonPulse: '#22FFFFFF',
  swipeReadBg: '#3867AC',
  swipeStarBg: '#B87718',
  swipeDeleteBg: '#B83838',
  undoBg: '#F41F2632',
  undoBorder: '#30D8E8FA',
  undoText: '#F8FAFC',
  undoMuted: '#A8B7C9',
  undoAction: '#7DB4FA',
  undoTrack: '#24FFFFFF'
};

const LIGHT_CHANNEL_NEUTRAL: FeedChannelPalette = {
  main: '#334155',
  soft: '#F1F4F8',
  border: '#DCE2EA',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_NEUTRAL: FeedChannelPalette = {
  main: '#CBD5E1',
  soft: '#242B35',
  border: '#36404E',
  onMain: '#0F141C'
};

const LIGHT_CHANNEL_STOCK: FeedChannelPalette = {
  main: '#C8284B',
  soft: '#FDF2F4',
  border: '#F7D4DC',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_STOCK: FeedChannelPalette = {
  main: '#F47288',
  soft: '#2A3A1A23',
  border: '#4CF47288',
  onMain: '#220A10'
};

const LIGHT_CHANNEL_DAILY: FeedChannelPalette = {
  main: '#2E5BB8',
  soft: '#F0F5FC',
  border: '#D2E0F5',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_DAILY: FeedChannelPalette = {
  main: '#7AAEF8',
  soft: '#281A2C47',
  border: '#4C7AAEF8',
  onMain: '#0B1628'
};

const LIGHT_CHANNEL_AGENT: FeedChannelPalette = {
  main: '#475569',
  soft: '#F2F4F7',
  border: '#DCE1E8',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_AGENT: FeedChannelPalette = {
  main: '#B4C0D0',
  soft: '#252B34',
  border: '#3A4350',
  onMain: '#11161E'
};

const LIGHT_CHANNEL_STARRED: FeedChannelPalette = {
  main: '#B87010',
  soft: '#FDF8EC',
  border: '#F4E2B8',
  onMain: '#FFFFFF'
};
const DARK_CHANNEL_STARRED: FeedChannelPalette = {
  main: '#EEB634',
  soft: '#2A362812',
  border: '#4CEEB634',
  onMain: '#231604'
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

export function feedChannelPalette(channel: string, darkMode: boolean): FeedChannelPalette {
  if (channel === 'stock') return darkMode ? DARK_CHANNEL_STOCK : LIGHT_CHANNEL_STOCK;
  if (channel === 'daily') return darkMode ? DARK_CHANNEL_DAILY : LIGHT_CHANNEL_DAILY;
  if (channel === 'agent') return darkMode ? DARK_CHANNEL_AGENT : LIGHT_CHANNEL_AGENT;
  if (channel === 'starred') return darkMode ? DARK_CHANNEL_STARRED : LIGHT_CHANNEL_STARRED;
  return darkMode ? DARK_CHANNEL_NEUTRAL : LIGHT_CHANNEL_NEUTRAL;
}

export function feedChannelSymbol(channel: string): Resource {
  if (channel === 'stock') return $r('sys.symbol.arrow_up');
  if (channel === 'daily') return $r('sys.symbol.doc');
  if (channel === 'agent') return $r('sys.symbol.code_square');
  if (channel === 'starred') return $r('sys.symbol.star_fill');
  return $r('sys.symbol.bell_fill');
}

export function feedRadii(themeId: string): FeedConcentricRadii {
  const outer = Math.min(18, Math.max(14, themeStyle(themeId).cardRadius));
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
