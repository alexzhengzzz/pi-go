import { fileIo } from '@kit.CoreFileKit';
import { vibrator } from '@kit.SensorServiceKit';
import type { common } from '@kit.AbilityKit';
import type { preferences } from '@kit.ArkData';
import type { UIContext } from '@kit.ArkUI';
import { replySpeechText } from '../ChatContent';
import { computerGroups } from '../ComputerGroups';
import type { ComputerGroup } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import { liveActivity } from '../LiveActivity';
import type { LiveActivitySnapshot } from '../LiveActivity';
import { ReplySpeech, replySpeechSupported } from '../ReplySpeech';
import type { PiGoClient } from './PiGoClient';
import { BridgeFailure } from './PiGoTypes';
import type {
  ActiveLiveCard,
  BridgeEndpoint,
  BridgeReply,
  FeedCard,
  FeedCardAction,
  FeedUnreadCounts,
  Payload
} from './PiGoTypes';

export type FeedHomeTabId = 'info' | 'ai' | 'todo';

export interface FeedHomeTab {
  id: FeedHomeTabId;
  label: string;
}

export const FEED_HOME_TABS: FeedHomeTab[] = [
  { id: 'info', label: '资讯' },
  { id: 'ai', label: 'AI' },
  { id: 'todo', label: '待办' }
];

export interface FeedChannelTab {
  id: string;
  label: string;
}

export const FEED_CHANNEL_TABS: FeedChannelTab[] = [
  { id: 'info', label: '全部' },
  { id: 'stock', label: '盯盘' },
  { id: 'daily', label: '日报' }
];

export type FeedViewTabId = 'unread' | 'all' | 'starred' | 'running' | 'done';

export interface FeedViewTab {
  id: FeedViewTabId;
  label: string;
}

export const FEED_VIEW_TABS: FeedViewTab[] = [
  { id: 'unread', label: '未读' },
  { id: 'all', label: '全部' },
  { id: 'starred', label: '收藏' }
];

// AI 首页不用 未读|全部|收藏，而是按运行状态划分：运行中 = live_view 卡片，
// 已完成 = 其余（运行结果/定时任务/警报）。
export const AI_VIEW_TABS: FeedViewTab[] = [
  { id: 'running', label: '运行中' },
  { id: 'done', label: '已完成' }
];

export type FeedActionStatus = 'idle' | 'running' | 'queued' | 'completed' | 'error';

const FEED_CACHE_KEY = 'feed_cards_cache_v3';
const FEED_PREFS_KEY = 'feed_ui_prefs_v3';
const FEED_V2_PREFS_KEY = 'feed_ui_prefs_v2';
const FEED_LEGACY_PREFS_KEY = 'feed_ui_prefs_v1';
const FEED_PENDING_DELETES_KEY = 'feed_pending_deletes_v1';
const LOADING_FLICKER_DELAY_MS = 180;
export const FEED_UNDO_WINDOW_MS = 3500;

interface FeedCacheBlob {
  cards: FeedCard[];
  unreadCounts: FeedUnreadCounts;
}

interface FeedUiPrefs {
  activeHomeTab?: FeedHomeTabId;
  activeInfoChannel?: string;
  activeChannel?: string;
  activeViewTab?: FeedViewTabId;
}

export interface FeedCardOrigin {
  companion: Companion;
  endpoint: BridgeEndpoint;
  computerName: string;
}

interface PendingUndoEntry {
  card: FeedCard;
  origin?: FeedCardOrigin;
  timer: number;
}

interface PendingDeleteRecord {
  card: FeedCard;
  origin?: FeedCardOrigin;
}

interface DeleteEndpointPlan {
  endpoints: BridgeEndpoint[];
  knownOwner: boolean;
}

interface StoredPendingDeleteRecord {
  card: FeedCard;
  originAddress?: string;
  originComputerId?: string;
  originComputerName?: string;
}

interface ComputerFeedBatch {
  cards: FeedCard[];
  origin: FeedCardOrigin;
  unreadCounts?: FeedUnreadCounts;
  activeLive?: ActiveLiveCard;
  nextCursor: string;
}

export interface FeedHost {
  isPaired: () => boolean;
  visible: () => boolean;
  base: () => string;
  endpoint: () => BridgeEndpoint;
  computers: () => Companion[];
  scheduleEndpoint: (computer: Companion) => BridgeEndpoint;
  scheduleComputerName: (computer: Companion) => string;
  switchToComputer: (computer: Companion) => void;
  client: () => PiGoClient;
  liveViewsEnabled: () => boolean;
  takeoverConsoleOpen: () => boolean;
  themeMotionEnabled?: () => boolean;
  settings: () => preferences.Preferences | undefined;
  saveSetting: (key: string, value: string | boolean) => Promise<void>;
  request: (path: string, input?: Payload, endpoint?: BridgeEndpoint) => Promise<BridgeReply>;
  getUIContext: () => UIContext;
  onUnauthorized: () => void;
}

function emptyUnreadCounts(): FeedUnreadCounts {
  return { all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: 0 };
}

function cloneUnreadCounts(source: FeedUnreadCounts): FeedUnreadCounts {
  return {
    all: source.all,
    stock: source.stock,
    daily: source.daily,
    agent: source.agent,
    system: source.system,
    starred: source.starred
  };
}

function addUnreadCounts(target: FeedUnreadCounts, delta: FeedUnreadCounts): void {
  target.all += delta.all;
  target.stock += delta.stock;
  target.daily += delta.daily;
  target.agent += delta.agent;
  target.system += delta.system;
  target.starred += delta.starred;
}

function isValidHomeTab(tab: string): boolean {
  return tab === 'info' || tab === 'ai' || tab === 'todo';
}

function isValidInfoChannel(channel: string): boolean {
  return channel === 'info' || channel === 'stock' || channel === 'daily';
}

function isValidViewTab(tab: string): boolean {
  return tab === 'unread' || tab === 'all' || tab === 'starred' || tab === 'running' || tab === 'done';
}

// View tabs are per-home-tab: the AI tab owns running/done, the info tab owns
// unread/all/starred. Switching between them maps the stored tab to a valid
// one for the target channel.
function normalizeViewTabForChannel(channel: string, viewTab: FeedViewTabId): FeedViewTabId {
  if (channel === 'ai') return viewTab === 'running' || viewTab === 'done' ? viewTab : 'running';
  return viewTab === 'running' || viewTab === 'done' ? 'unread' : viewTab;
}

function cardMatchesChannel(card: FeedCard, channel: string): boolean {
  if (channel === 'all') return true;
  if (channel === 'info') return card.channel === 'stock' || card.channel === 'daily';
  if (channel === 'ai') return card.channel === 'agent';
  if (channel === 'starred') return card.starred === true;
  return card.channel === channel;
}

// Stale live_view cards (a worker that died before retracting its run card)
// must not linger in 运行中 on the phone either.
const LIVE_RUN_TTL_MS = 30 * 60 * 1000;

function isFreshLiveRun(card: FeedCard): boolean {
  return (card.updated_at ?? card.created_at ?? 0) > Date.now() - LIVE_RUN_TTL_MS;
}

function cardMatchesViewTab(card: FeedCard, viewTab: FeedViewTabId, channel: string): boolean {
  if (channel === 'ai') {
    if (viewTab === 'running') return card.priority === 'live_view' && isFreshLiveRun(card);
    if (viewTab === 'done') return card.priority !== 'live_view';
    // Legacy ids (unread/all/starred) keep their old semantics on the AI tab.
  }
  if (viewTab === 'unread') return card.read_at === null || card.read_at === undefined;
  if (viewTab === 'starred') return card.starred === true;
  return true;
}

function cardMatchesSlice(card: FeedCard, channel: string, viewTab: FeedViewTabId): boolean {
  return cardMatchesChannel(card, channel) && cardMatchesViewTab(card, viewTab, channel);
}

function feedSliceKey(channel: string, viewTab: FeedViewTabId): string {
  return viewTab === 'all' ? channel : `${channel}:${viewTab}`;
}

function parseSliceChannel(key: string): string {
  const idx = key.indexOf(':');
  return idx >= 0 ? key.slice(0, idx) : key;
}

function parseSliceViewTab(key: string): FeedViewTabId {
  const idx = key.indexOf(':');
  if (idx < 0) return 'all';
  const raw = key.slice(idx + 1);
  if (raw === 'unread' || raw === 'starred' || raw === 'running' || raw === 'done') return raw;
  return 'all';
}

function sortCardsDesc(cards: FeedCard[]): FeedCard[] {
  const copy = cards.slice();
  copy.sort((a: FeedCard, b: FeedCard): number => (b.created_at - a.created_at) || b.id.localeCompare(a.id));
  return copy;
}

function cloneCard(
  card: FeedCard,
  readAt?: number | null,
  starred?: boolean,
  markdown?: string,
  title?: string,
  summary?: string,
  updatedAt?: number,
  tags?: string[]
): FeedCard {
  return {
    id: card.id,
    channel: card.channel,
    priority: card.priority,
    card_type: card.card_type,
    title: title !== undefined ? title : card.title,
    summary: summary !== undefined ? summary : card.summary,
    markdown: markdown !== undefined ? markdown : card.markdown,
    markdown_preview: card.markdown_preview,
    has_markdown: card.has_markdown,
    images: card.images,
    image_urls: card.image_urls,
    tags: tags !== undefined ? tags : card.tags,
    dedup_key: card.dedup_key,
    cooldown_sec: card.cooldown_sec,
    actions: card.actions,
    session_ref: card.session_ref,
    created_at: card.created_at,
    updated_at: updatedAt !== undefined ? updatedAt : card.updated_at,
    read_at: readAt !== undefined ? readAt : card.read_at,
    starred: starred !== undefined ? starred : card.starred,
    suppressed_count: card.suppressed_count
  };
}

@ObservedV2
export class FeedState {
  @Trace activeHomeTab: FeedHomeTabId = 'info';
  @Trace activeInfoChannel: string = 'info';
  @Trace activeChannel: string = 'info';
  @Trace activeViewTab: FeedViewTabId = 'unread';
  @Trace cards: FeedCard[] = [];
  @Trace nextCursor: string = '';
  @Trace loading: boolean = false;
  @Trace showSkeleton: boolean = false;
  @Trace refreshing: boolean = false;
  @Trace loadingMore: boolean = false;
  @Trace error: string = '';
  @Trace lastSyncedAt: number = 0;
  @Trace newArrivalCount: number = 0;
  @Trace unreadCounts: FeedUnreadCounts = emptyUnreadCounts();
  @Trace activeLiveCard?: ActiveLiveCard = undefined;
  @Trace activeCard?: FeedCard = undefined;
  @Trace detailLoading: boolean = false;
  @Trace showDetailSkeleton: boolean = false;
  @Trace detailError: string = '';
  @Trace runningActionId: string = '';
  @Trace lastActionId: string = '';
  @Trace actionStatus: FeedActionStatus = 'idle';
  @Trace actionNotice: string = '';
  @Trace speakingCardId: string = '';
  @Trace deletingCardIds: string[] = [];
  @Trace undoCard?: FeedCard = undefined;
  @Trace undoTitle: string = '';
  @Trace undoSeq: number = 0;
}

/**
 * Unified multi-computer Feed controller powered solely by `/api/feed/*`.
 * Aggregates all paired computers in parallel, provides per-channel SWR caching,
 * optimistic read/star updates, anti-flicker loading states, and undo-first deletion.
 */
export class FeedController {
  readonly state: FeedState = new FeedState();
  private readonly host: FeedHost;
  private readonly speech: ReplySpeech = new ReplySpeech(true);
  private listSeq: number = 0;
  private detailSeq: number = 0;
  private cardOrigins: Map<string, FeedCardOrigin> = new Map();
  private computerCursors: Map<string, string> = new Map();
  private activeOrigins: Map<string, FeedCardOrigin> = new Map();
  private readonly channelCache: Map<string, FeedCard[]> = new Map();
  private readonly channelScrollOffsets: Map<string, number> = new Map();
  private readonly downloadedImages: Map<string, string> = new Map();
  private readonly pendingDeleteIds: Set<string> = new Set();
  private readonly pendingDeleteSnapshots: Map<string, FeedCard> = new Map();
  private readonly pendingDeletions: Map<string, PendingDeleteRecord> = new Map();
  private readonly inFlightDeleteIds: Set<string> = new Set();
  private readonly failedDeleteIds: Set<string> = new Set();
  private readonly deleteAnimTimers: Map<string, number> = new Map();
  private pendingUndo?: PendingUndoEntry = undefined;
  private skeletonTimer: number = -1;
  private detailSkeletonTimer: number = -1;
  private scrolledDown: boolean = false;

  constructor(host: FeedHost) {
    this.host = host;
  }

  private motionEnabled(): boolean {
    return this.host.themeMotionEnabled ? this.host.themeMotionEnabled() : true;
  }

  private triggerHaptic(kind: 'tick' | 'soft' | 'confirm' = 'soft'): void {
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
    } catch { /* Ignore devices without haptic feedback. */ }
  }

  private clearSkeletonTimer(): void {
    if (this.skeletonTimer !== -1) {
      clearTimeout(this.skeletonTimer);
      this.skeletonTimer = -1;
    }
    this.state.showSkeleton = false;
  }

  private armSkeletonTimer(seq: number): void {
    this.clearSkeletonTimer();
    this.skeletonTimer = setTimeout(() => {
      this.skeletonTimer = -1;
      if (seq === this.listSeq && this.state.loading && this.state.cards.length === 0) {
        this.state.showSkeleton = true;
      }
    }, LOADING_FLICKER_DELAY_MS);
  }

  private clearDetailSkeletonTimer(): void {
    if (this.detailSkeletonTimer !== -1) {
      clearTimeout(this.detailSkeletonTimer);
      this.detailSkeletonTimer = -1;
    }
    this.state.showDetailSkeleton = false;
  }

  private armDetailSkeletonTimer(seq: number): void {
    this.clearDetailSkeletonTimer();
    this.detailSkeletonTimer = setTimeout(() => {
      this.detailSkeletonTimer = -1;
      if (seq === this.detailSeq && this.state.detailLoading && !this.state.activeCard?.markdown) {
        this.state.showDetailSkeleton = true;
      }
    }, LOADING_FLICKER_DELAY_MS);
  }

  private deriveChannelSlice(channel: string, viewTab: FeedViewTabId = this.state.activeViewTab): FeedCard[] {
    const key = feedSliceKey(channel, viewTab);
    const direct = this.channelCache.get(key);
    if (direct) {
      return direct.filter((item: FeedCard): boolean =>
        !this.pendingDeleteIds.has(item.id) && cardMatchesSlice(item, channel, viewTab));
    }
    if (viewTab !== 'all') {
      const channelAll = this.channelCache.get(channel);
      if (channelAll) {
        return channelAll.filter((item: FeedCard): boolean =>
          !this.pendingDeleteIds.has(item.id) && cardMatchesSlice(item, channel, viewTab));
      }
    }
    const all = this.channelCache.get('all');
    if (all) {
      return all.filter((item: FeedCard): boolean =>
        !this.pendingDeleteIds.has(item.id) && cardMatchesSlice(item, channel, viewTab));
    }
    return [];
  }

  private persistUiPrefs(): void {
    const prefs: FeedUiPrefs = {
      activeHomeTab: this.state.activeHomeTab,
      activeInfoChannel: this.state.activeInfoChannel,
      activeChannel: this.state.activeChannel,
      activeViewTab: this.state.activeViewTab
    };
    void this.host.saveSetting(FEED_PREFS_KEY, JSON.stringify(prefs)).catch(() => {});
  }

  private compactCard(card: FeedCard): FeedCard {
    return {
      id: card.id,
      channel: card.channel,
      priority: card.priority,
      card_type: card.card_type,
      title: card.title,
      summary: card.summary,
      markdown_preview: card.markdown_preview,
      has_markdown: card.has_markdown,
      images: card.images,
      image_urls: card.image_urls,
      tags: card.tags,
      dedup_key: card.dedup_key,
      actions: card.actions,
      session_ref: card.session_ref,
      created_at: card.created_at,
      updated_at: card.updated_at,
      read_at: card.read_at,
      starred: card.starred
    };
  }

  private persistPendingDeletes(): void {
    const records: StoredPendingDeleteRecord[] = [];
    this.pendingDeletions.forEach((entry: PendingDeleteRecord): void => {
      records.push({
        card: this.compactCard(entry.card),
        originAddress: entry.origin?.companion.address ?? entry.origin?.endpoint.address,
        originComputerId: entry.origin?.companion.computerId,
        originComputerName: entry.origin?.computerName
      });
    });
    void this.host.saveSetting(FEED_PENDING_DELETES_KEY, JSON.stringify(records)).catch(() => {});
  }

  private resolvePendingDeleteOrigin(record: StoredPendingDeleteRecord): FeedCardOrigin | undefined {
    const computers = this.host.computers();
    let companion = record.originAddress
      ? computers.find((item: Companion): boolean => item.address === record.originAddress)
      : undefined;
    if (!companion && record.originComputerId) {
      companion = computers.find((item: Companion): boolean => item.computerId === record.originComputerId);
    }
    if (!companion) return undefined;
    return {
      companion: companion,
      endpoint: this.host.scheduleEndpoint(companion),
      computerName: record.originComputerName ?? this.host.scheduleComputerName(companion)
    };
  }

  private restorePendingDeletes(): void {
    const store = this.host.settings();
    if (!store) return;
    try {
      const raw = store.getSync(FEED_PENDING_DELETES_KEY, '') as string;
      if (!raw) return;
      const parsed = JSON.parse(raw) as StoredPendingDeleteRecord[];
      if (!Array.isArray(parsed)) return;
      for (const record of parsed) {
        if (!record?.card?.id) continue;
        const origin = this.resolvePendingDeleteOrigin(record);
        this.pendingDeletions.set(record.card.id, { card: record.card, origin: origin });
        this.pendingDeleteIds.add(record.card.id);
      }
    } catch { /* Ignore corrupted pending-delete state and keep the normal cache. */ }
    this.retryPendingDeletes();
  }

  restoreCache(_address: string = ''): void {
    const store = this.host.settings();
    if (!store) return;
    this.restorePendingDeletes();
    try {
      const rawPrefs = store.getSync(FEED_PREFS_KEY, '') as string;
      if (rawPrefs) {
        const parsedPrefs = JSON.parse(rawPrefs) as FeedUiPrefs;
        if (parsedPrefs && typeof parsedPrefs.activeInfoChannel === 'string' && isValidInfoChannel(parsedPrefs.activeInfoChannel)) {
          this.state.activeInfoChannel = parsedPrefs.activeInfoChannel;
        }
        if (parsedPrefs && typeof parsedPrefs.activeHomeTab === 'string' && isValidHomeTab(parsedPrefs.activeHomeTab)) {
          this.state.activeHomeTab = parsedPrefs.activeHomeTab as FeedHomeTabId;
        }
        if (parsedPrefs && typeof parsedPrefs.activeViewTab === 'string' && isValidViewTab(parsedPrefs.activeViewTab)) {
          this.state.activeViewTab = parsedPrefs.activeViewTab as FeedViewTabId;
        }
        this.state.activeChannel = this.state.activeHomeTab === 'ai' ? 'ai' : this.state.activeInfoChannel;
        this.state.activeViewTab = normalizeViewTabForChannel(this.state.activeChannel, this.state.activeViewTab);
      } else {
        const rawV2 = store.getSync(FEED_V2_PREFS_KEY, '') as string;
        const rawLegacy = rawV2 || (store.getSync(FEED_LEGACY_PREFS_KEY, '') as string);
        if (rawLegacy) {
          const parsedLegacy = JSON.parse(rawLegacy) as FeedUiPrefs;
          if (parsedLegacy && typeof parsedLegacy.activeChannel === 'string') {
            if (parsedLegacy.activeChannel === 'starred') {
              this.state.activeHomeTab = 'info';
              this.state.activeInfoChannel = 'info';
              this.state.activeChannel = 'info';
              this.state.activeViewTab = 'starred';
            } else if (parsedLegacy.activeChannel === 'agent' || parsedLegacy.activeChannel === 'ai') {
              this.state.activeHomeTab = 'ai';
              this.state.activeChannel = 'ai';
            } else if (parsedLegacy.activeChannel === 'stock' || parsedLegacy.activeChannel === 'daily') {
              this.state.activeHomeTab = 'info';
              this.state.activeInfoChannel = parsedLegacy.activeChannel;
              this.state.activeChannel = parsedLegacy.activeChannel;
            } else {
              this.state.activeHomeTab = 'info';
              this.state.activeInfoChannel = 'info';
              this.state.activeChannel = 'info';
            }
          }
          if (rawV2 && parsedLegacy && typeof parsedLegacy.activeViewTab === 'string' && isValidViewTab(parsedLegacy.activeViewTab)) {
            this.state.activeViewTab = parsedLegacy.activeViewTab as FeedViewTabId;
          }
          this.state.activeViewTab = normalizeViewTabForChannel(this.state.activeChannel, this.state.activeViewTab);
        }
      }
    } catch { /* Ignore corrupted feed prefs. */ }
    try {
      const raw = store.getSync(FEED_CACHE_KEY, '') as string;
      if (!raw) return;
      const parsed = JSON.parse(raw) as FeedCacheBlob;
      if (parsed && Array.isArray(parsed.cards)) {
        const cachedAll = parsed.cards.slice(0, 60)
          .filter((card: FeedCard): boolean => !this.pendingDeleteIds.has(card.id));
        this.channelCache.set('all', cachedAll);
        if (this.state.cards.length === 0) {
          this.state.cards = this.deriveChannelSlice(this.state.activeChannel, this.state.activeViewTab);
        }
        if (parsed.unreadCounts) this.state.unreadCounts = parsed.unreadCounts;
      }
    } catch { /* Ignore corrupted local feed cache. */ }
  }

  private persistCache(): void {
    const source = (this.state.activeChannel === 'all' && this.state.activeViewTab === 'all')
      ? this.state.cards
      : (this.channelCache.get('all') ?? this.state.cards);
    const compact: FeedCard[] = source.slice(0, 50).map((card: FeedCard): FeedCard => this.compactCard(card));
    const blob: FeedCacheBlob = {
      cards: compact,
      unreadCounts: this.state.unreadCounts
    };
    void this.host.saveSetting(FEED_CACHE_KEY, JSON.stringify(blob)).catch(() => {});
  }

  resetForComputerSwitch(_nextAddress: string): void {
    this.flushPendingDeletes();
    this.stopSpeech();
    this.clearDeleteTimers();
    this.clearSkeletonTimer();
    this.clearDetailSkeletonTimer();
    this.listSeq += 1;
    this.detailSeq += 1;
    this.state.activeCard = undefined;
    this.state.detailLoading = false;
    this.state.showDetailSkeleton = false;
    this.state.detailError = '';
    this.state.runningActionId = '';
    this.state.lastActionId = '';
    this.state.actionStatus = 'idle';
    this.state.actionNotice = '';
    this.state.error = '';
    this.state.newArrivalCount = 0;
    this.state.deletingCardIds = [];
    this.pendingDeleteSnapshots.clear();
    this.failedDeleteIds.clear();
    this.channelCache.clear();
    this.channelScrollOffsets.clear();
    this.downloadedImages.clear();
  }

  cardOwner(cardId: string): Companion | undefined {
    return this.cardOrigins.get(cardId)?.companion;
  }

  saveScrollOffset(channel: string, yOffset: number, viewTab: FeedViewTabId = this.state.activeViewTab): void {
    this.channelScrollOffsets.set(feedSliceKey(channel, viewTab), Math.max(0, yOffset));
  }

  scrollOffsetFor(channel: string, viewTab: FeedViewTabId = this.state.activeViewTab): number {
    return this.channelScrollOffsets.get(feedSliceKey(channel, viewTab)) ?? 0;
  }

  setScrolledDown(down: boolean): void {
    this.scrolledDown = down;
    if (!down && this.state.newArrivalCount > 0) {
      this.state.newArrivalCount = 0;
    }
  }

  clearNewArrivals(): void {
    this.state.newArrivalCount = 0;
  }

  displayedCards(): FeedCard[] {
    const channel = this.state.activeChannel;
    const viewTab = this.state.activeViewTab;
    return this.state.cards.filter((card: FeedCard): boolean => cardMatchesSlice(card, channel, viewTab));
  }

  selectHomeTab(tabId: FeedHomeTabId): void {
    this.triggerHaptic('tick');
    if (this.state.activeHomeTab === tabId) {
      if (tabId !== 'todo') {
        void this.refresh(true);
      }
      return;
    }
    this.state.activeHomeTab = tabId;
    if (tabId === 'todo') {
      this.persistUiPrefs();
      return;
    }
    const nextChannel = tabId === 'ai' ? 'ai' : this.state.activeInfoChannel;
    this.state.activeChannel = nextChannel;
    this.state.activeViewTab = normalizeViewTabForChannel(nextChannel, this.state.activeViewTab);
    this.state.nextCursor = '';
    this.state.error = '';
    this.state.newArrivalCount = 0;
    this.state.cards = this.deriveChannelSlice(nextChannel, this.state.activeViewTab);
    this.persistUiPrefs();
    void this.refresh(false);
  }

  homeTabBadgeCount(tabId: FeedHomeTabId): number {
    if (tabId === 'info') return this.channelBadgeCount('info');
    if (tabId === 'ai') return this.channelBadgeCount('ai');
    return 0;
  }

  selectViewTab(viewTab: FeedViewTabId): void {
    this.triggerHaptic('tick');
    if (this.state.activeViewTab === viewTab) {
      void this.refresh(true);
      return;
    }
    this.state.activeViewTab = viewTab;
    this.state.nextCursor = '';
    this.state.error = '';
    this.state.newArrivalCount = 0;
    this.state.cards = this.deriveChannelSlice(this.state.activeChannel, viewTab);
    this.persistUiPrefs();
    void this.refresh(false);
  }

  private buildListPath(channel: string, viewTab: FeedViewTabId, cursor: string = '', limit: number = 60): string {
    const parts: string[] = [`limit=${limit}`];
    if (channel && channel !== 'all') {
      const apiChannel = channel === 'ai' ? 'agent' : channel;
      parts.push(`channel=${encodeURIComponent(apiChannel)}`);
    }
    if (viewTab === 'unread') {
      parts.push('unread_only=1');
    } else if (viewTab === 'starred') {
      parts.push('starred=1');
    }
    if (cursor) parts.push(`cursor=${encodeURIComponent(cursor)}`);
    return `/api/feed?${parts.join('&')}`;
  }

  channelBadgeCount(channel: string): number {
    const counts = this.state.unreadCounts;
    if (channel === 'all') return counts.all;
    if (channel === 'info') return counts.stock + counts.daily;
    if (channel === 'stock') return counts.stock;
    if (channel === 'daily') return counts.daily;
    if (channel === 'ai') return counts.agent;
    if (channel === 'agent') return counts.agent;
    if (channel === 'starred') return counts.starred;
    return 0;
  }

  currentChannelUnreadCount(): number {
    if (this.state.activeHomeTab === 'todo') return 0;
    if (this.state.activeViewTab === 'starred') {
      return this.displayedCards().filter((card: FeedCard): boolean => card.read_at === null || card.read_at === undefined).length;
    }
    return this.channelBadgeCount(this.state.activeChannel);
  }

  selectChannel(channel: string): void {
    this.triggerHaptic('tick');
    const normalized = channel === 'agent' ? 'ai' : (channel === 'all' ? 'info' : channel);
    if (normalized === 'ai') {
      this.selectHomeTab('ai');
      return;
    }
    const target = isValidInfoChannel(normalized) ? normalized : 'info';
    if (this.state.activeHomeTab === 'info' && this.state.activeChannel === target) {
      void this.refresh(true);
      return;
    }
    this.state.activeHomeTab = 'info';
    this.state.activeInfoChannel = target;
    this.state.activeChannel = target;
    this.state.nextCursor = '';
    this.state.error = '';
    this.state.newArrivalCount = 0;
    this.state.cards = this.deriveChannelSlice(target, this.state.activeViewTab);
    this.persistUiPrefs();
    void this.refresh(false);
  }

  private orderedGroupConnections(group: ComputerGroup): Companion[] {
    const activeAddr = this.host.base();
    const list = group.connections.slice();
    list.sort((a: Companion, b: Companion): number => {
      if (a.address === activeAddr) return -1;
      if (b.address === activeAddr) return 1;
      return 0;
    });
    return list;
  }

  private tagCardWithComputer(card: FeedCard, computerName: string, multiComputer: boolean): FeedCard {
    if (!multiComputer || !computerName) return card;
    const tags = (card.tags ?? []).slice();
    if (!tags.includes(computerName)) tags.push(computerName);
    return cloneCard(card, undefined, undefined, undefined, undefined, undefined, undefined, tags);
  }

  private async fetchGroupFeed(
    group: ComputerGroup,
    channel: string,
    viewTab: FeedViewTabId,
    multiComputer: boolean
  ): Promise<ComputerFeedBatch | undefined> {
    const connections = this.orderedGroupConnections(group);
    const path = this.buildListPath(channel, viewTab, '', 60);
    for (const record of connections) {
      const endpoint = this.host.scheduleEndpoint(record);
      const computerName = this.host.scheduleComputerName(record);
      try {
        let reply: BridgeReply | undefined = undefined;
        let fallbackNeeded = false;
        try {
          reply = await this.host.request(path, undefined, endpoint);
        } catch (firstError) {
          if ((channel === 'info' || channel === 'ai') && firstError instanceof BridgeFailure && firstError.status === 400) {
            fallbackNeeded = true;
          } else if (firstError instanceof BridgeFailure && firstError.status === 401 && record.address === this.host.base()) {
            this.host.onUnauthorized();
            return undefined;
          } else {
            continue;
          }
        }
        if (fallbackNeeded || !reply) {
          const fallbackPath = this.buildListPath('all', viewTab, '', 60);
          reply = await this.host.request(fallbackPath, undefined, endpoint);
        }
        const origin: FeedCardOrigin = {
          companion: record,
          endpoint: endpoint,
          computerName: computerName
        };
        const rawCards = Array.isArray(reply.cards) ? reply.cards : [];
        const cards = rawCards
          .filter((card: FeedCard): boolean => cardMatchesChannel(card, channel))
          .map((card: FeedCard): FeedCard => this.tagCardWithComputer(card, computerName, multiComputer));
        return {
          cards: cards,
          origin: origin,
          unreadCounts: reply.unread_counts,
          activeLive: reply.active_live_card ?? undefined,
          nextCursor: typeof reply.next_cursor === 'string' ? reply.next_cursor : ''
        };
      } catch (error) {
        if (error instanceof BridgeFailure && error.status === 401 && record.address === this.host.base()) {
          this.host.onUnauthorized();
          return undefined;
        }
        // Try next connection (LAN -> Tailscale -> Remote) in the same computer group.
      }
    }
    return undefined;
  }

  async refresh(silent: boolean = false): Promise<void> {
    if (!this.host.isPaired()) {
      this.state.loading = false;
      this.state.refreshing = false;
      this.clearSkeletonTimer();
      return;
    }
    const seq = ++this.listSeq;
    const channel = this.state.activeChannel;
    const viewTab = this.state.activeViewTab;
    const sliceKey = feedSliceKey(channel, viewTab);
    this.retryPendingDeletes();
    const prevTopCreatedAt = this.state.cards.length > 0 ? this.state.cards[0].created_at : 0;
    const prevIds = new Set<string>(this.state.cards.map((item: FeedCard): string => item.id));

    if (silent) {
      this.state.refreshing = true;
    } else if (this.state.cards.length === 0) {
      this.state.loading = true;
      this.armSkeletonTimer(seq);
    } else {
      this.state.refreshing = true;
    }
    this.state.error = '';

    const groups = computerGroups(this.host.computers());
    const multiComputer = groups.length > 1;
    try {
      const batches = await Promise.all(
        groups.map((group: ComputerGroup): Promise<ComputerFeedBatch | undefined> =>
          this.fetchGroupFeed(group, channel, viewTab, multiComputer)
        )
      );
      if (seq !== this.listSeq) return;

      const merged: FeedCard[] = [];
      const seenIds = new Set<string>();
      const origins = new Map<string, FeedCardOrigin>();
      const cursors = new Map<string, string>();
      const activeOrigins = new Map<string, FeedCardOrigin>();
      const totalUnread = emptyUnreadCounts();
      let liveCard: ActiveLiveCard | undefined = undefined;
      let anyReachable = false;

      for (const batch of batches) {
        if (!batch) continue;
        anyReachable = true;
        activeOrigins.set(batch.origin.endpoint.address, batch.origin);
        if (batch.nextCursor) cursors.set(batch.origin.endpoint.address, batch.nextCursor);
        if (batch.unreadCounts) addUnreadCounts(totalUnread, batch.unreadCounts);
        if (batch.activeLive && !this.pendingDeleteIds.has(batch.activeLive.id) &&
          (!liveCard || batch.activeLive.updated_at > liveCard.updated_at)) {
          liveCard = batch.activeLive;
        }
        for (const card of batch.cards) {
          if (seenIds.has(card.id)) continue;
          if (this.pendingDeleteIds.has(card.id) || this.isDeleting(card.id)) {
            seenIds.add(card.id);
            const isUnread = card.read_at === null || card.read_at === undefined;
            if (isUnread) {
              totalUnread.all = Math.max(0, totalUnread.all - 1);
              if (card.channel === 'stock') totalUnread.stock = Math.max(0, totalUnread.stock - 1);
              else if (card.channel === 'daily') totalUnread.daily = Math.max(0, totalUnread.daily - 1);
              else if (card.channel === 'agent') totalUnread.agent = Math.max(0, totalUnread.agent - 1);
              else if (card.channel === 'system') totalUnread.system = Math.max(0, totalUnread.system - 1);
            }
            if (card.starred === true) {
              totalUnread.starred = Math.max(0, totalUnread.starred - 1);
            }
            continue;
          }
          seenIds.add(card.id);
          merged.push(card);
          origins.set(card.id, batch.origin);
        }
      }

      if (!anyReachable && this.state.cards.length === 0) {
        this.state.error = '暂时无法连接已配对电脑，请确认电脑端已升级并下拉重试。';
      } else if (anyReachable) {
        const sortedAll = sortCardsDesc(merged);
        const sorted = viewTab === 'all'
          ? sortedAll
          : sortedAll.filter((card: FeedCard): boolean => cardMatchesViewTab(card, viewTab, channel));
        if (this.scrolledDown && prevTopCreatedAt > 0) {
          let arrived = 0;
          for (const item of sorted) {
            if (!prevIds.has(item.id) && item.created_at > prevTopCreatedAt) arrived += 1;
          }
          if (arrived > 0) {
            this.state.newArrivalCount = Math.min(99, this.state.newArrivalCount + arrived);
          }
        }
        this.state.cards = sorted;
        this.channelCache.set(sliceKey, sorted);
        this.cardOrigins = origins;
        this.computerCursors = cursors;
        this.activeOrigins = activeOrigins;
        this.state.nextCursor = cursors.size > 0 ? 'more' : '';
        this.state.unreadCounts = totalUnread;
        this.state.activeLiveCard = liveCard;
        this.state.lastSyncedAt = Date.now();
        this.persistCache();
        this.syncFeedLiveActivity();
      }
    } finally {
      if (seq === this.listSeq) {
        this.state.loading = false;
        this.state.refreshing = false;
        this.clearSkeletonTimer();
      }
    }
  }

  async loadMore(): Promise<void> {
    if (!this.host.isPaired() || this.state.loading || this.state.loadingMore || this.computerCursors.size === 0) {
      return;
    }
    const seq = this.listSeq;
    const channel = this.state.activeChannel;
    const viewTab = this.state.activeViewTab;
    const sliceKey = feedSliceKey(channel, viewTab);
    const multiComputer = this.activeOrigins.size > 1;
    this.state.loadingMore = true;
    try {
      const entries: [string, string][] = Array.from(this.computerCursors.entries());
      const nextCards: FeedCard[] = [];
      const seen = new Set<string>(this.state.cards.map((item: FeedCard): string => item.id));
      const tasks = entries.map(async (entry: [string, string]): Promise<void> => {
        const address = entry[0];
        const cursor = entry[1];
        const origin = this.activeOrigins.get(address);
        if (!origin) return;
        try {
          const reply: BridgeReply = await this.host.request(this.buildListPath(channel, viewTab, cursor, 40), undefined, origin.endpoint);
          if (seq !== this.listSeq) return;
          const incoming = Array.isArray(reply.cards) ? reply.cards : [];
          for (const raw of incoming) {
            if (!seen.has(raw.id) && !this.pendingDeleteIds.has(raw.id)) {
              seen.add(raw.id);
              const tagged = this.tagCardWithComputer(raw, origin.computerName, multiComputer);
              if (cardMatchesViewTab(tagged, viewTab, channel)) {
                nextCards.push(tagged);
              }
              this.cardOrigins.set(raw.id, origin);
            }
          }
          if (typeof reply.next_cursor === 'string' && reply.next_cursor) {
            this.computerCursors.set(address, reply.next_cursor);
          } else {
            this.computerCursors.delete(address);
          }
        } catch {}
      });
      await Promise.all(tasks);
      if (seq !== this.listSeq) return;
      if (nextCards.length > 0) {
        const combined = sortCardsDesc(this.state.cards.concat(nextCards));
        this.state.cards = combined;
        this.channelCache.set(sliceKey, combined);
      }
      this.state.nextCursor = this.computerCursors.size > 0 ? 'more' : '';
    } finally {
      if (seq === this.listSeq) this.state.loadingMore = false;
    }
  }

  async openCard(card: FeedCard): Promise<void> {
    this.stopSpeech();
    this.state.activeCard = card;
    this.state.detailError = '';
    this.state.actionNotice = '';
    this.state.actionStatus = 'idle';
    this.state.lastActionId = '';
    this.state.runningActionId = '';
    await this.loadCardDetail(card.id, true);
  }

  async openCardById(cardId: string): Promise<void> {
    if (!cardId) return;
    this.stopSpeech();
    const existing = this.state.cards.find((item: FeedCard): boolean => item.id === cardId)
      ?? this.channelCache.get('all')?.find((item: FeedCard): boolean => item.id === cardId);
    if (existing) {
      this.state.activeCard = existing;
    } else {
      this.state.activeCard = {
        id: cardId,
        channel: 'system',
        priority: 'normal',
        card_type: 'status',
        title: '正在加载卡片…',
        summary: '',
        created_at: Date.now(),
        read_at: null,
        starred: false
      };
    }
    this.state.detailError = '';
    this.state.actionNotice = '';
    this.state.actionStatus = 'idle';
    this.state.lastActionId = '';
    this.state.runningActionId = '';
    await this.loadCardDetail(cardId, true);
  }

  private async loadCardDetail(cardId: string, autoMarkRead: boolean): Promise<void> {
    const seq = ++this.detailSeq;
    const origin = this.cardOrigins.get(cardId);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    this.state.detailLoading = true;
    this.armDetailSkeletonTimer(seq);
    try {
      const reply: BridgeReply = await this.host.request(`/api/feed/${encodeURIComponent(cardId)}`, undefined, endpoint);
      if (seq !== this.detailSeq) return;
      if (reply.card) {
        this.state.activeCard = reply.card;
        this.patchCardEverywhere(reply.card);
        if (autoMarkRead && (reply.card.read_at === null || reply.card.read_at === undefined)) {
          void this.markRead(reply.card.id, true, false);
        }
      }
    } catch (error) {
      if (seq !== this.detailSeq) return;
      this.state.detailError = error instanceof BridgeFailure && error.status === 404
        ? '该卡片已被清理或不存在。'
        : '暂时无法加载完整正文，当前显示缓存摘要。';
    } finally {
      if (seq === this.detailSeq) {
        this.state.detailLoading = false;
        this.clearDetailSkeletonTimer();
      }
    }
  }

  closeDetail(): void {
    this.stopSpeech();
    this.clearDetailSkeletonTimer();
    this.detailSeq += 1;
    this.state.activeCard = undefined;
    this.state.detailLoading = false;
    this.state.detailError = '';
    this.state.runningActionId = '';
    this.state.lastActionId = '';
    this.state.actionStatus = 'idle';
    this.state.actionNotice = '';
  }

  private patchCardInArray(list: FeedCard[], updated: FeedCard): FeedCard[] | undefined {
    const index = list.findIndex((item: FeedCard): boolean => item.id === updated.id);
    if (index === -1) return undefined;
    const prev = list[index];
    const next = list.slice();
    next[index] = cloneCard(
      prev,
      updated.read_at,
      updated.starred,
      updated.markdown ?? prev.markdown,
      updated.title,
      updated.summary,
      updated.updated_at ?? prev.updated_at
    );
    return next;
  }

  private patchCardEverywhere(updated: FeedCard): void {
    const nextVisible = this.patchCardInArray(this.state.cards, updated);
    if (nextVisible) this.state.cards = nextVisible;
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      const patched = this.patchCardInArray(cached, updated);
      if (patched) this.channelCache.set(key, patched);
    });
  }

  private removeCardFromCaches(cardId: string): void {
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      if (cached.some((item: FeedCard): boolean => item.id === cardId)) {
        this.channelCache.set(key, cached.filter((item: FeedCard): boolean => item.id !== cardId));
      }
    });
  }

  private restoreCardToCaches(card: FeedCard): void {
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      const keyChannel = parseSliceChannel(key);
      const keyView = parseSliceViewTab(key);
      if (cardMatchesSlice(card, keyChannel, keyView) && !cached.some((item: FeedCard): boolean => item.id === card.id)) {
        this.channelCache.set(key, sortCardsDesc(cached.concat([card])));
      }
    });
  }

  private syncCardIntoFilteredCaches(card: FeedCard): void {
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      const keyChannel = parseSliceChannel(key);
      const keyView = parseSliceViewTab(key);
      if (keyView === 'all') return;
      const matches = cardMatchesSlice(card, keyChannel, keyView);
      const exists = cached.some((item: FeedCard): boolean => item.id === card.id);
      if (matches && !exists) {
        this.channelCache.set(key, sortCardsDesc(cached.concat([card])));
      } else if (!matches && exists) {
        this.channelCache.set(key, cached.filter((item: FeedCard): boolean => item.id !== card.id));
      }
    });
  }

  private adjustUnreadDelta(card: FeedCard, delta: number): void {
    const next: FeedUnreadCounts = {
      all: Math.max(0, this.state.unreadCounts.all + delta),
      stock: Math.max(0, this.state.unreadCounts.stock + (card.channel === 'stock' ? delta : 0)),
      daily: Math.max(0, this.state.unreadCounts.daily + (card.channel === 'daily' ? delta : 0)),
      agent: Math.max(0, this.state.unreadCounts.agent + (card.channel === 'agent' ? delta : 0)),
      system: Math.max(0, this.state.unreadCounts.system + (card.channel === 'system' ? delta : 0)),
      starred: this.state.unreadCounts.starred
    };
    this.state.unreadCounts = next;
  }

  async markRead(cardId: string, read: boolean = true, withFeedback: boolean = true): Promise<void> {
    if (!this.host.isPaired() || !cardId) return;
    const existing = this.state.cards.find((item: FeedCard): boolean => item.id === cardId)
      ?? (this.state.activeCard?.id === cardId ? this.state.activeCard : undefined);
    const wasUnread = existing ? (existing.read_at === null || existing.read_at === undefined) : false;
    const prevCounts = cloneUnreadCounts(this.state.unreadCounts);
    const prevLive = this.state.activeLiveCard;
    const removedFromUnreadTab = read && this.state.activeViewTab === 'unread';

    if (withFeedback) this.triggerHaptic('tick');

    // Optimistic update (< 16ms)
    if (existing) {
      const optimistic = cloneCard(existing, read ? Date.now() : null);
      this.patchCardEverywhere(optimistic);
      this.syncCardIntoFilteredCaches(optimistic);
      if (removedFromUnreadTab) {
        this.state.cards = this.state.cards.filter((item: FeedCard): boolean => item.id !== cardId);
        this.channelCache.set(feedSliceKey(this.state.activeChannel, 'unread'), this.state.cards);
      }
      if (this.state.activeCard?.id === cardId) this.state.activeCard = optimistic;
      if (read && wasUnread) this.adjustUnreadDelta(optimistic, -1);
      else if (!read && !wasUnread) this.adjustUnreadDelta(optimistic, 1);
      if (read && this.state.activeLiveCard?.id === cardId) {
        this.state.activeLiveCard = undefined;
        this.syncFeedLiveActivity();
      }
      this.persistCache();
    }

    const origin = this.cardOrigins.get(cardId);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    try {
      const reply: BridgeReply = await this.host.request(`/api/feed/${encodeURIComponent(cardId)}/read`, { read: read }, endpoint);
      if (reply.card) {
        this.patchCardEverywhere(reply.card);
        this.syncCardIntoFilteredCaches(reply.card);
        if (this.state.activeCard?.id === cardId) this.state.activeCard = reply.card;
      }
      this.persistCache();
    } catch {
      // Rollback optimistic update on failure
      if (existing) {
        this.patchCardEverywhere(existing);
        this.syncCardIntoFilteredCaches(existing);
        if (removedFromUnreadTab && this.state.activeViewTab === 'unread' &&
          !this.state.cards.some((item: FeedCard): boolean => item.id === existing.id)) {
          this.state.cards = sortCardsDesc(this.state.cards.concat([existing]));
          this.channelCache.set(feedSliceKey(this.state.activeChannel, 'unread'), this.state.cards);
        }
        if (this.state.activeCard?.id === cardId) this.state.activeCard = existing;
        this.state.unreadCounts = prevCounts;
        this.state.activeLiveCard = prevLive;
        this.syncFeedLiveActivity();
        this.persistCache();
      }
      if (withFeedback) this.toast('更新已读状态失败');
    }
  }

  async markAllRead(): Promise<void> {
    if (!this.host.isPaired()) return;
    this.triggerHaptic('confirm');
    const channel = this.state.activeChannel;
    const viewTab = this.state.activeViewTab;
    const sliceKey = feedSliceKey(channel, viewTab);
    const now = Date.now();
    const unreadInView = this.state.cards.filter((card: FeedCard): boolean => card.read_at === null || card.read_at === undefined);

    // Optimistic local mark-all-read across active list & all channel caches
    const marked = this.state.cards.map((card: FeedCard): FeedCard => (
      card.read_at ? card : cloneCard(card, now)
    ));
    if (viewTab === 'unread') {
      this.state.cards = [];
      this.channelCache.set(sliceKey, []);
    } else {
      this.state.cards = marked;
      this.channelCache.set(sliceKey, marked);
    }
    const affectedIds = new Set<string>(marked.map((card: FeedCard): string => card.id));
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      if (key === sliceKey) return;
      const keyView = parseSliceViewTab(key);
      const updated = cached.map((card: FeedCard): FeedCard => {
        if (card.read_at) return card;
        if (viewTab === 'starred') {
          if (affectedIds.has(card.id) || (card.starred === true && cardMatchesChannel(card, channel))) {
            return cloneCard(card, now);
          }
          return card;
        }
        if (channel === 'all' || affectedIds.has(card.id) || cardMatchesChannel(card, channel)) {
          return cloneCard(card, now);
        }
        return card;
      });
      this.channelCache.set(
        key,
        keyView === 'unread'
          ? updated.filter((card: FeedCard): boolean => card.read_at === null || card.read_at === undefined)
          : updated
      );
    });
    for (const card of marked) {
      if (card.read_at === now) this.syncCardIntoFilteredCaches(card);
    }

    if (viewTab === 'starred') {
      let stockDec = 0;
      let dailyDec = 0;
      let agentDec = 0;
      let systemDec = 0;
      for (const card of this.state.cards) {
        if (card.read_at === now) {
          if (card.channel === 'stock') stockDec += 1;
          else if (card.channel === 'daily') dailyDec += 1;
          else if (card.channel === 'agent') agentDec += 1;
          else systemDec += 1;
        }
      }
      const totalDec = stockDec + dailyDec + agentDec + systemDec;
      if (totalDec > 0) {
        this.state.unreadCounts = {
          all: Math.max(0, this.state.unreadCounts.all - totalDec),
          stock: Math.max(0, this.state.unreadCounts.stock - stockDec),
          daily: Math.max(0, this.state.unreadCounts.daily - dailyDec),
          agent: Math.max(0, this.state.unreadCounts.agent - agentDec),
          system: Math.max(0, this.state.unreadCounts.system - systemDec),
          starred: this.state.unreadCounts.starred
        };
      }
    } else if (channel === 'all') {
      this.state.unreadCounts = {
        all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: this.state.unreadCounts.starred
      };
    } else if (channel === 'info') {
      const dec = this.state.unreadCounts.stock + this.state.unreadCounts.daily;
      this.state.unreadCounts = {
        all: Math.max(0, this.state.unreadCounts.all - dec),
        stock: 0,
        daily: 0,
        agent: this.state.unreadCounts.agent,
        system: this.state.unreadCounts.system,
        starred: this.state.unreadCounts.starred
      };
    } else if (channel === 'ai') {
      const dec = this.state.unreadCounts.agent;
      this.state.unreadCounts = {
        all: Math.max(0, this.state.unreadCounts.all - dec),
        stock: this.state.unreadCounts.stock,
        daily: this.state.unreadCounts.daily,
        agent: 0,
        system: this.state.unreadCounts.system,
        starred: this.state.unreadCounts.starred
      };
    } else if (channel === 'stock' || channel === 'daily' || channel === 'agent') {
      const prevChannelCount = this.channelBadgeCount(channel);
      this.state.unreadCounts = {
        all: Math.max(0, this.state.unreadCounts.all - prevChannelCount),
        stock: channel === 'stock' ? 0 : this.state.unreadCounts.stock,
        daily: channel === 'daily' ? 0 : this.state.unreadCounts.daily,
        agent: channel === 'agent' ? 0 : this.state.unreadCounts.agent,
        system: this.state.unreadCounts.system,
        starred: this.state.unreadCounts.starred
      };
    }
    if (viewTab !== 'starred' || (this.state.activeLiveCard && affectedIds.has(this.state.activeLiveCard.id))) {
      this.state.activeLiveCard = undefined;
      this.syncFeedLiveActivity();
    }
    this.persistCache();
    this.toast('已全部标为已读');

    if (viewTab === 'starred' && channel !== 'all') {
      await Promise.all(unreadInView.map(async (card: FeedCard): Promise<void> => {
        const origin = this.cardOrigins.get(card.id);
        const endpoint = origin ? origin.endpoint : this.host.endpoint();
        try {
          await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/read`, { read: true }, endpoint);
        } catch {}
      }));
      return;
    }

    const remoteChannel = viewTab === 'starred' ? 'starred' : (channel === 'ai' ? 'agent' : channel);
    const targets: FeedCardOrigin[] = Array.from(this.activeOrigins.values());
    if (targets.length === 0) {
      const fallback = this.host.computers().find((item: Companion): boolean => item.address === this.host.base());
      if (fallback) {
        targets.push({
          companion: fallback,
          endpoint: this.host.scheduleEndpoint(fallback),
          computerName: this.host.scheduleComputerName(fallback)
        });
      }
    }
    const totalUnread = emptyUnreadCounts();
    let anyCounts = false;
    await Promise.all(targets.map(async (origin: FeedCardOrigin): Promise<void> => {
      try {
        let reply: BridgeReply | undefined = undefined;
        let fallbackNeeded = false;
        try {
          reply = await this.host.request('/api/feed/read-all', { channel: remoteChannel }, origin.endpoint);
        } catch (firstError) {
          if ((remoteChannel === 'info' || remoteChannel === 'ai') && firstError instanceof BridgeFailure && firstError.status === 400) {
            fallbackNeeded = true;
          } else {
            return;
          }
        }
        if (fallbackNeeded) {
          const subChannels = remoteChannel === 'info' ? ['stock', 'daily'] : ['agent', 'system'];
          for (const sub of subChannels) {
            reply = await this.host.request('/api/feed/read-all', { channel: sub }, origin.endpoint);
          }
        }
        if (reply?.unread_counts) {
          addUnreadCounts(totalUnread, reply.unread_counts);
          anyCounts = true;
        }
      } catch {}
    }));
    if (anyCounts) {
      this.state.unreadCounts = totalUnread;
      this.persistCache();
    }
  }

  async toggleStar(card: FeedCard): Promise<void> {
    if (!this.host.isPaired() || !card.id) return;
    const prevStarred = card.starred === true;
    const nextStarred = !prevStarred;
    const prevCounts = cloneUnreadCounts(this.state.unreadCounts);
    const prevActiveCard = this.state.activeCard?.id === card.id ? this.state.activeCard : undefined;
    const removedFromStarredTab = !nextStarred && this.state.activeViewTab === 'starred';

    this.triggerHaptic('soft');

    // Optimistic update (< 16ms)
    const optimistic = cloneCard(card, undefined, nextStarred);
    this.patchCardEverywhere(optimistic);
    this.syncCardIntoFilteredCaches(optimistic);
    if (this.state.activeCard?.id === card.id) this.state.activeCard = optimistic;
    this.state.unreadCounts = {
      all: this.state.unreadCounts.all,
      stock: this.state.unreadCounts.stock,
      daily: this.state.unreadCounts.daily,
      agent: this.state.unreadCounts.agent,
      system: this.state.unreadCounts.system,
      starred: Math.max(0, this.state.unreadCounts.starred + (nextStarred ? 1 : -1))
    };
    if (removedFromStarredTab) {
      this.state.cards = this.state.cards.filter((item: FeedCard): boolean => item.id !== card.id);
      this.channelCache.set(feedSliceKey(this.state.activeChannel, 'starred'), this.state.cards);
    }
    this.persistCache();

    const origin = this.cardOrigins.get(card.id);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    try {
      const reply: BridgeReply = await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/star`, { starred: nextStarred }, endpoint);
      if (reply.card) {
        this.patchCardEverywhere(reply.card);
        this.syncCardIntoFilteredCaches(reply.card);
        if (this.state.activeCard?.id === card.id) this.state.activeCard = reply.card;
      }
      this.persistCache();
    } catch {
      // Rollback optimistic update on failure
      this.patchCardEverywhere(card);
      this.syncCardIntoFilteredCaches(card);
      if (prevActiveCard && this.state.activeCard?.id === card.id) this.state.activeCard = prevActiveCard;
      if (removedFromStarredTab && this.state.activeViewTab === 'starred' &&
        !this.state.cards.some((item: FeedCard): boolean => item.id === card.id)) {
        this.state.cards = sortCardsDesc(this.state.cards.concat([card]));
        this.channelCache.set(feedSliceKey(this.state.activeChannel, 'starred'), this.state.cards);
      }
      this.state.unreadCounts = prevCounts;
      this.persistCache();
      this.toast('更新收藏失败');
    }
  }

  isDeleting(cardId: string): boolean {
    return this.state.deletingCardIds.includes(cardId);
  }

  private clearDeleteTimer(cardId: string): void {
    const timer = this.deleteAnimTimers.get(cardId);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.deleteAnimTimers.delete(cardId);
    }
  }

  private clearDeleteTimers(): void {
    this.deleteAnimTimers.forEach((timer: number): void => {
      clearTimeout(timer);
    });
    this.deleteAnimTimers.clear();
  }

  private applyCardRemovalDelta(card: FeedCard, sign: number): void {
    const isUnread = card.read_at === null || card.read_at === undefined;
    const unreadDelta = isUnread ? sign : 0;
    const starDelta = card.starred === true ? sign : 0;
    this.state.unreadCounts = {
      all: Math.max(0, this.state.unreadCounts.all + unreadDelta),
      stock: Math.max(0, this.state.unreadCounts.stock + (card.channel === 'stock' ? unreadDelta : 0)),
      daily: Math.max(0, this.state.unreadCounts.daily + (card.channel === 'daily' ? unreadDelta : 0)),
      agent: Math.max(0, this.state.unreadCounts.agent + (card.channel === 'agent' ? unreadDelta : 0)),
      system: Math.max(0, this.state.unreadCounts.system + (card.channel === 'system' ? unreadDelta : 0)),
      starred: Math.max(0, this.state.unreadCounts.starred + starDelta)
    };
  }

  deleteCard(card: FeedCard, animate: boolean = true): void {
    if (!this.host.isPaired() || !card.id) return;
    if (this.pendingDeleteIds.has(card.id) || this.isDeleting(card.id)) return;
    this.flushPendingUndo();
    if (this.state.speakingCardId === card.id) this.stopSpeech();
    if (this.state.activeCard?.id === card.id) this.closeDetail();
    this.triggerHaptic('confirm');

    this.pendingDeleteIds.add(card.id);
    this.pendingDeleteSnapshots.set(card.id, card);
    this.pendingDeletions.set(card.id, { card: card, origin: this.cardOrigins.get(card.id) });
    this.persistPendingDeletes();
    this.failedDeleteIds.delete(card.id);

    const inList = this.state.cards.some((item: FeedCard): boolean => item.id === card.id);
    if (animate && inList) {
      this.state.deletingCardIds = this.state.deletingCardIds.concat([card.id]);
      this.clearDeleteTimer(card.id);
      const timeoutMs = this.motionEnabled() ? 650 : 190;
      const timer = setTimeout(() => {
        this.deleteAnimTimers.delete(card.id);
        this.finishDeleteAnimation(card.id);
      }, timeoutMs);
      this.deleteAnimTimers.set(card.id, timer);
    } else {
      this.finishDeleteAnimation(card.id);
    }
  }

  finishDeleteAnimation(cardId: string, commitImmediately: boolean = false): void {
    this.clearDeleteTimer(cardId);
    if (this.state.deletingCardIds.includes(cardId)) {
      this.state.deletingCardIds = this.state.deletingCardIds.filter((id: string): boolean => id !== cardId);
    }
    if (this.failedDeleteIds.has(cardId)) {
      this.failedDeleteIds.delete(cardId);
      return;
    }
    const removedCard = this.state.cards.find((item: FeedCard): boolean => item.id === cardId)
      ?? this.pendingDeleteSnapshots.get(cardId)
      ?? this.pendingDeletions.get(cardId)?.card;
    this.pendingDeleteSnapshots.delete(cardId);
    if (!removedCard) return;

    const nextCards = this.state.cards.filter((item: FeedCard): boolean => item.id !== cardId);
    if (!commitImmediately && this.motionEnabled()) {
      try {
        this.host.getUIContext().animateTo({ duration: 260, curve: Curve.Friction }, () => {
          this.state.cards = nextCards;
        });
      } catch {
        this.state.cards = nextCards;
      }
    } else {
      this.state.cards = nextCards;
    }
    this.removeCardFromCaches(cardId);
    this.applyCardRemovalDelta(removedCard, -1);
    if (this.state.activeLiveCard?.id === cardId) {
      this.state.activeLiveCard = undefined;
      this.syncFeedLiveActivity();
    }
    this.persistCache();

    const origin = this.pendingDeletions.get(cardId)?.origin ?? this.cardOrigins.get(cardId);
    if (commitImmediately) {
      if (this.pendingUndo?.card.id === cardId) {
        clearTimeout(this.pendingUndo.timer);
        this.pendingUndo = undefined;
        this.state.undoCard = undefined;
        this.state.undoTitle = '';
      }
      void this.commitDeleteRemote(removedCard, origin);
      return;
    }

    // Hold remote deletion in a 3.5s undo window (Undo over Confirm)
    const timer = setTimeout(() => {
      if (this.pendingUndo?.card.id === cardId) {
        this.flushPendingUndo();
      }
    }, FEED_UNDO_WINDOW_MS);
    this.pendingUndo = { card: removedCard, origin: origin, timer: timer };
    this.state.undoCard = removedCard;
    this.state.undoTitle = removedCard.title;
    this.state.undoSeq += 1;
  }

  undoDelete(): void {
    const entry = this.pendingUndo;
    if (!entry) return;
    clearTimeout(entry.timer);
    this.pendingUndo = undefined;
    this.state.undoCard = undefined;
    this.state.undoTitle = '';
    this.pendingDeleteIds.delete(entry.card.id);
    this.pendingDeletions.delete(entry.card.id);
    this.persistPendingDeletes();
    if (entry.origin) {
      this.cardOrigins.set(entry.card.id, entry.origin);
    }
    this.restoreCardToCaches(entry.card);
    if (cardMatchesSlice(entry.card, this.state.activeChannel, this.state.activeViewTab) &&
      !this.state.cards.some((item: FeedCard): boolean => item.id === entry.card.id)) {
      const restored = sortCardsDesc(this.state.cards.concat([entry.card]));
      if (this.motionEnabled()) {
        try {
          this.host.getUIContext().animateTo({ duration: 240, curve: Curve.FastOutSlowIn }, () => {
            this.state.cards = restored;
          });
        } catch {
          this.state.cards = restored;
        }
      } else {
        this.state.cards = restored;
      }
    }
    this.applyCardRemovalDelta(entry.card, 1);
    this.persistCache();
    this.triggerHaptic('soft');
  }

  flushPendingUndo(): void {
    const entry = this.pendingUndo;
    if (!entry) return;
    clearTimeout(entry.timer);
    this.pendingUndo = undefined;
    this.state.undoCard = undefined;
    this.state.undoTitle = '';
    void this.commitDeleteRemote(entry.card, entry.origin);
  }

  flushPendingDeletes(): void {
    const animating = this.state.deletingCardIds.slice();
    for (const cardId of animating) {
      this.finishDeleteAnimation(cardId, true);
    }
    this.flushPendingUndo();
    this.retryPendingDeletes();
  }

  retryPendingDeletes(): void {
    if (!this.host.isPaired() || this.pendingDeletions.size === 0) return;
    this.pendingDeletions.forEach((entry: PendingDeleteRecord, cardId: string): void => {
      if (this.pendingUndo?.card.id === cardId) return;
      if (this.isDeleting(cardId)) return;
      if (this.inFlightDeleteIds.has(cardId)) return;
      const origin = entry.origin ?? this.cardOrigins.get(cardId);
      void this.commitDeleteRemote(entry.card, origin);
    });
  }

  private clearPendingDelete(cardId: string): void {
    this.cardOrigins.delete(cardId);
    this.pendingDeleteIds.delete(cardId);
    this.pendingDeletions.delete(cardId);
    this.persistPendingDeletes();
    this.persistCache();
  }

  private collectDeleteEndpoints(cardId: string, savedOrigin?: FeedCardOrigin): DeleteEndpointPlan {
    const endpoints: BridgeEndpoint[] = [];
    const seenAddresses = new Set<string>();
    const addEndpoint = (endpoint?: BridgeEndpoint): void => {
      if (!endpoint || !endpoint.address || seenAddresses.has(endpoint.address)) return;
      seenAddresses.add(endpoint.address);
      endpoints.push(endpoint);
    };

    const groups = computerGroups(this.host.computers());
    const origin = savedOrigin ?? this.pendingDeletions.get(cardId)?.origin ?? this.cardOrigins.get(cardId);
    if (origin) {
      addEndpoint(origin.endpoint);
      const ownerGroup = groups.find((group: ComputerGroup): boolean =>
        group.connections.some((item: Companion): boolean =>
          item.address === origin.companion.address ||
          (!!origin.companion.computerId && item.computerId === origin.companion.computerId)
        )
      );
      if (ownerGroup) {
        for (const conn of this.orderedGroupConnections(ownerGroup)) {
          addEndpoint(this.host.scheduleEndpoint(conn));
        }
      }
      return { endpoints: endpoints, knownOwner: true };
    }

    addEndpoint(this.host.endpoint());
    this.activeOrigins.forEach((activeOrigin: FeedCardOrigin): void => {
      addEndpoint(activeOrigin.endpoint);
    });
    for (const group of groups) {
      for (const conn of this.orderedGroupConnections(group)) {
        addEndpoint(this.host.scheduleEndpoint(conn));
      }
    }
    return { endpoints: endpoints, knownOwner: groups.length <= 1 };
  }

  private async commitDeleteRemote(card: FeedCard, savedOrigin?: FeedCardOrigin): Promise<void> {
    if (!this.pendingDeleteIds.has(card.id) || this.inFlightDeleteIds.has(card.id)) return;
    const plan = this.collectDeleteEndpoints(card.id, savedOrigin);
    if (plan.endpoints.length === 0) return;

    this.inFlightDeleteIds.add(card.id);
    let sawNotFound = false;
    let sawFailure = false;
    try {
      for (const endpoint of plan.endpoints) {
        if (!this.pendingDeleteIds.has(card.id)) return;
        try {
          await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/delete`, {}, endpoint);
          this.clearPendingDelete(card.id);
          return;
        } catch (error) {
          if (error instanceof BridgeFailure && error.status === 404 && error.message === 'card_not_found') {
            sawNotFound = true;
            if (plan.knownOwner) {
              this.clearPendingDelete(card.id);
              return;
            }
            continue;
          }
          if (error instanceof BridgeFailure && error.status === 401 && endpoint.address === this.host.base()) {
            this.host.onUnauthorized();
            return;
          }
          sawFailure = true;
        }
      }
      if (!sawFailure && sawNotFound) {
        this.clearPendingDelete(card.id);
      }
    } finally {
      this.inFlightDeleteIds.delete(card.id);
    }
  }

  clearActionNotice(): void {
    this.state.actionNotice = '';
    if (this.state.actionStatus !== 'running') {
      this.state.actionStatus = 'idle';
    }
  }

  async triggerAction(card: FeedCard, action: FeedCardAction): Promise<void> {
    if (!this.host.isPaired() || this.state.runningActionId) return;
    const origin = this.cardOrigins.get(card.id);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    this.triggerHaptic('soft');
    this.state.runningActionId = action.id;
    this.state.lastActionId = action.id;
    this.state.actionStatus = 'running';
    this.state.actionNotice = `正在电脑端执行「${action.label}」…`;
    try {
      const reply: BridgeReply = await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/action`, {
        action_id: action.id,
        action_key: action.action_key
      }, endpoint);
      this.triggerHaptic('confirm');
      if (reply.completed === true) {
        this.state.actionStatus = 'completed';
        this.state.actionNotice = `已完成「${action.label}」`;
      } else {
        this.state.actionStatus = 'queued';
        this.state.actionNotice = `已触发「${action.label}」，结果稍后将作为新卡片推送到信息流`;
      }
    } catch (error) {
      this.triggerHaptic('soft');
      const code = error instanceof BridgeFailure ? error.message : '';
      const message = code === 'action_not_whitelisted'
        ? '该动作未在电脑端白名单中配置（~/.pi-go/feed-actions.json）'
        : code === 'action_already_running'
          ? '该动作正在执行中，请稍候…'
          : '触发动作失败，请检查电脑端连接';
      this.state.actionStatus = 'error';
      this.state.actionNotice = message;
    } finally {
      this.state.runningActionId = '';
    }
  }

  async loadCardImage(cardId: string, index: number, url: string): Promise<string> {
    if (/^https?:\/\//i.test(url)) return url;
    const origin = this.cardOrigins.get(cardId);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    const key = `${endpoint.address}|${cardId}|${index}`;
    const existing = this.downloadedImages.get(key);
    if (existing) {
      try {
        if (fileIo.accessSync(existing)) return existing;
      } catch {}
    }
    const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) throw new Error('context_unavailable');
    const safeName = `${cardId.replace(/[^a-zA-Z0-9_-]/g, '')}_${index}.img`;
    const targetPath = `${context.cacheDir}/feed_${safeName}`;
    await this.host.client().downloadFeedImage(endpoint, url, targetPath);
    this.downloadedImages.set(key, targetPath);
    return targetPath;
  }

  speechSupported(): boolean {
    return replySpeechSupported();
  }

  toggleSpeech(card: FeedCard): void {
    if (!replySpeechSupported()) {
      this.toast('当前设备暂不支持系统语音朗读');
      return;
    }
    this.triggerHaptic('tick');
    if (this.state.speakingCardId === card.id) {
      this.stopSpeech();
      return;
    }
    const source = `${card.title}。${card.markdown || card.summary}`;
    const spoken = replySpeechText(source).trim();
    if (!spoken) {
      this.toast('当前卡片没有可朗读的正文');
      return;
    }
    this.state.speakingCardId = card.id;
    void this.speech.play(spoken, (failed: boolean): void => {
      if (this.state.speakingCardId === card.id) {
        this.state.speakingCardId = '';
        if (failed) this.toast('语音朗读中断');
      }
    });
  }

  stopSpeech(): void {
    this.state.speakingCardId = '';
    this.speech.stop();
  }

  dispose(): void {
    this.flushPendingDeletes();
    this.clearDeleteTimers();
    this.clearSkeletonTimer();
    this.clearDetailSkeletonTimer();
    this.state.speakingCardId = '';
    this.speech.dispose();
  }

  syncFeedLiveActivity(): void {
    if (this.host.takeoverConsoleOpen()) return;
    const live = this.state.activeLiveCard;
    if (!this.host.liveViewsEnabled() || !this.host.isPaired() || !live) {
      liveActivity.sync(undefined);
      return;
    }
    const snapshot: LiveActivitySnapshot = {
      sessionId: live.id,
      cardId: live.id,
      address: this.host.base(),
      state: live.channel === 'stock' ? '盯盘异动' : '实时状态',
      foreground: this.host.visible(),
      title: live.title,
      summary: live.summary,
      badge: live.channel === 'stock' ? '盯盘' : 'LIVE',
      progress: 65
    };
    const context = this.host.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    liveActivity.sync(snapshot, context);
  }

  private toast(message: string): void {
    try {
      this.host.getUIContext().getPromptAction().showToast({ message: message });
    } catch {}
  }
}
