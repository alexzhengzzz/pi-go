import { fileIo } from '@kit.CoreFileKit';
import { vibrator } from '@kit.SensorServiceKit';
import type { common } from '@kit.AbilityKit';
import type { preferences } from '@kit.ArkData';
import type { UIContext } from '@kit.ArkUI';
import { replySpeechText } from '../ChatContent';
import { computerGroups, ComputerGroup } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import { LiveActivitySnapshot, liveActivity } from '../LiveActivity';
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

export interface FeedChannelTab {
  id: string;
  label: string;
}

export const FEED_CHANNEL_TABS: FeedChannelTab[] = [
  { id: 'all', label: '全部' },
  { id: 'stock', label: '盯盘' },
  { id: 'daily', label: '日报' },
  { id: 'agent', label: '任务' },
  { id: 'starred', label: '收藏' }
];

export type FeedActionStatus = 'idle' | 'running' | 'queued' | 'completed' | 'error';

const FEED_CACHE_KEY = 'feed_cards_cache_v3';
const FEED_PREFS_KEY = 'feed_ui_prefs_v1';
const LOADING_FLICKER_DELAY_MS = 180;
export const FEED_UNDO_WINDOW_MS = 3500;

interface FeedCacheBlob {
  cards: FeedCard[];
  unreadCounts: FeedUnreadCounts;
}

interface FeedUiPrefs {
  activeChannel?: string;
  unreadOnly?: boolean;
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

function isValidChannel(channel: string): boolean {
  return FEED_CHANNEL_TABS.some((tab: FeedChannelTab): boolean => tab.id === channel);
}

function cardMatchesChannel(card: FeedCard, channel: string): boolean {
  if (channel === 'all') return true;
  if (channel === 'starred') return card.starred === true;
  return card.channel === channel;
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
  @Trace activeChannel: string = 'all';
  @Trace unreadOnly: boolean = false;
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

  private deriveChannelSlice(channel: string): FeedCard[] {
    const direct = this.channelCache.get(channel);
    if (direct) {
      return direct.filter((item: FeedCard): boolean => !this.pendingDeleteIds.has(item.id));
    }
    const all = this.channelCache.get('all');
    if (all) {
      return all.filter((item: FeedCard): boolean => !this.pendingDeleteIds.has(item.id) && cardMatchesChannel(item, channel));
    }
    return [];
  }

  private persistUiPrefs(): void {
    const prefs: FeedUiPrefs = {
      activeChannel: this.state.activeChannel,
      unreadOnly: this.state.unreadOnly
    };
    void this.host.saveSetting(FEED_PREFS_KEY, JSON.stringify(prefs)).catch(() => {});
  }

  restoreCache(_address: string = ''): void {
    const store = this.host.settings();
    if (!store) return;
    try {
      const rawPrefs = store.getSync(FEED_PREFS_KEY, '') as string;
      if (rawPrefs) {
        const parsedPrefs = JSON.parse(rawPrefs) as FeedUiPrefs;
        if (parsedPrefs && typeof parsedPrefs.activeChannel === 'string' && isValidChannel(parsedPrefs.activeChannel)) {
          this.state.activeChannel = parsedPrefs.activeChannel;
        }
        if (parsedPrefs && typeof parsedPrefs.unreadOnly === 'boolean') {
          this.state.unreadOnly = parsedPrefs.unreadOnly;
        }
      }
    } catch { /* Ignore corrupted feed prefs. */ }
    try {
      const raw = store.getSync(FEED_CACHE_KEY, '') as string;
      if (!raw) return;
      const parsed = JSON.parse(raw) as FeedCacheBlob;
      if (parsed && Array.isArray(parsed.cards)) {
        const cachedAll = parsed.cards.slice(0, 60);
        this.channelCache.set('all', cachedAll);
        if (this.state.cards.length === 0) {
          this.state.cards = this.deriveChannelSlice(this.state.activeChannel);
        }
        if (parsed.unreadCounts) this.state.unreadCounts = parsed.unreadCounts;
      }
    } catch { /* Ignore corrupted local feed cache. */ }
  }

  private persistCache(): void {
    const source = this.state.activeChannel === 'all' ? this.state.cards : (this.channelCache.get('all') ?? this.state.cards);
    const compact: FeedCard[] = source.slice(0, 50).map((card: FeedCard): FeedCard => ({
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
    }));
    const blob: FeedCacheBlob = {
      cards: compact,
      unreadCounts: this.state.unreadCounts
    };
    void this.host.saveSetting(FEED_CACHE_KEY, JSON.stringify(blob)).catch(() => {});
  }

  resetForComputerSwitch(_nextAddress: string): void {
    this.flushPendingUndo();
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
    this.pendingDeleteIds.clear();
    this.pendingDeleteSnapshots.clear();
    this.failedDeleteIds.clear();
    this.channelCache.clear();
    this.channelScrollOffsets.clear();
    this.downloadedImages.clear();
  }

  cardOwner(cardId: string): Companion | undefined {
    return this.cardOrigins.get(cardId)?.companion;
  }

  saveScrollOffset(channel: string, yOffset: number): void {
    this.channelScrollOffsets.set(channel, Math.max(0, yOffset));
  }

  scrollOffsetFor(channel: string): number {
    return this.channelScrollOffsets.get(channel) ?? 0;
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
    if (!this.state.unreadOnly) return this.state.cards;
    return this.state.cards.filter((card: FeedCard): boolean => card.read_at === null || card.read_at === undefined);
  }

  toggleUnreadOnly(): void {
    this.triggerHaptic('tick');
    this.state.unreadOnly = !this.state.unreadOnly;
    this.persistUiPrefs();
  }

  setUnreadOnly(enabled: boolean): void {
    if (this.state.unreadOnly === enabled) return;
    this.triggerHaptic('tick');
    this.state.unreadOnly = enabled;
    this.persistUiPrefs();
  }

  private buildListPath(channel: string, cursor: string = '', limit: number = 60): string {
    const parts: string[] = [`limit=${limit}`];
    if (channel === 'starred') {
      parts.push('starred=1');
    } else if (channel && channel !== 'all') {
      parts.push(`channel=${encodeURIComponent(channel)}`);
    }
    if (cursor) parts.push(`cursor=${encodeURIComponent(cursor)}`);
    return `/api/feed?${parts.join('&')}`;
  }

  channelBadgeCount(channel: string): number {
    const counts = this.state.unreadCounts;
    if (channel === 'all') return counts.all;
    if (channel === 'stock') return counts.stock;
    if (channel === 'daily') return counts.daily;
    if (channel === 'agent') return counts.agent;
    if (channel === 'starred') return counts.starred;
    return 0;
  }

  currentChannelUnreadCount(): number {
    const channel = this.state.activeChannel;
    if (channel === 'starred') {
      return this.state.cards.filter((card: FeedCard): boolean => card.read_at === null || card.read_at === undefined).length;
    }
    return this.channelBadgeCount(channel);
  }

  selectChannel(channel: string): void {
    this.triggerHaptic('tick');
    if (this.state.activeChannel === channel) {
      void this.refresh(true);
      return;
    }
    this.state.activeChannel = channel;
    this.state.nextCursor = '';
    this.state.error = '';
    this.state.newArrivalCount = 0;
    this.state.cards = this.deriveChannelSlice(channel);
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

  private async fetchGroupFeed(group: ComputerGroup, channel: string, multiComputer: boolean): Promise<ComputerFeedBatch | undefined> {
    const connections = this.orderedGroupConnections(group);
    const path = this.buildListPath(channel, '', 60);
    for (const record of connections) {
      const endpoint = this.host.scheduleEndpoint(record);
      const computerName = this.host.scheduleComputerName(record);
      try {
        const reply: BridgeReply = await this.host.request(path, undefined, endpoint);
        const origin: FeedCardOrigin = {
          companion: record,
          endpoint: endpoint,
          computerName: computerName
        };
        const rawCards = Array.isArray(reply.cards) ? reply.cards : [];
        const cards = rawCards.map((card: FeedCard): FeedCard => this.tagCardWithComputer(card, computerName, multiComputer));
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
          this.fetchGroupFeed(group, channel, multiComputer)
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
          if (seenIds.has(card.id) || this.pendingDeleteIds.has(card.id) || this.isDeleting(card.id)) continue;
          seenIds.add(card.id);
          merged.push(card);
          origins.set(card.id, batch.origin);
        }
      }

      if (!anyReachable && this.state.cards.length === 0) {
        this.state.error = '暂时无法连接已配对电脑，请确认电脑端已升级并下拉重试。';
      } else if (anyReachable) {
        const sorted = sortCardsDesc(merged);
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
        this.channelCache.set(channel, sorted);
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
          const reply: BridgeReply = await this.host.request(this.buildListPath(channel, cursor, 40), undefined, origin.endpoint);
          if (seq !== this.listSeq) return;
          const incoming = Array.isArray(reply.cards) ? reply.cards : [];
          for (const raw of incoming) {
            if (!seen.has(raw.id) && !this.pendingDeleteIds.has(raw.id)) {
              seen.add(raw.id);
              nextCards.push(this.tagCardWithComputer(raw, origin.computerName, multiComputer));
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
        this.channelCache.set(channel, combined);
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
      if (cardMatchesChannel(card, key) && !cached.some((item: FeedCard): boolean => item.id === card.id)) {
        this.channelCache.set(key, sortCardsDesc(cached.concat([card])));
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

    if (withFeedback) this.triggerHaptic('tick');

    // Optimistic update (< 16ms)
    if (existing) {
      const optimistic = cloneCard(existing, read ? Date.now() : null);
      this.patchCardEverywhere(optimistic);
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
        if (this.state.activeCard?.id === cardId) this.state.activeCard = reply.card;
      }
      this.persistCache();
    } catch {
      // Rollback optimistic update on failure
      if (existing) {
        this.patchCardEverywhere(existing);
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
    const now = Date.now();

    // Optimistic local mark-all-read across active list & all channel caches
    const marked = this.state.cards.map((card: FeedCard): FeedCard => (
      card.read_at ? card : cloneCard(card, now)
    ));
    this.state.cards = marked;
    this.channelCache.set(channel, marked);
    const affectedIds = new Set<string>(marked.map((card: FeedCard): string => card.id));
    this.channelCache.forEach((cached: FeedCard[], key: string): void => {
      if (key === channel) return;
      this.channelCache.set(key, cached.map((card: FeedCard): FeedCard => {
        if (card.read_at) return card;
        if (channel === 'all' || affectedIds.has(card.id) || cardMatchesChannel(card, channel)) {
          return cloneCard(card, now);
        }
        return card;
      }));
    });
    if (channel === 'all') {
      this.state.unreadCounts = {
        all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: this.state.unreadCounts.starred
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
    } else if (channel === 'starred') {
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
    }
    this.state.activeLiveCard = undefined;
    this.syncFeedLiveActivity();
    this.persistCache();
    this.toast('已全部标为已读');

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
        const reply: BridgeReply = await this.host.request('/api/feed/read-all', { channel: channel }, origin.endpoint);
        if (reply.unread_counts) {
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
    const removedFromStarredTab = !nextStarred && this.state.activeChannel === 'starred';

    this.triggerHaptic('soft');

    // Optimistic update (< 16ms)
    const optimistic = cloneCard(card, undefined, nextStarred);
    this.patchCardEverywhere(optimistic);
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
      this.channelCache.set('starred', this.state.cards);
    } else if (nextStarred) {
      const starredCached = this.channelCache.get('starred');
      if (starredCached && !starredCached.some((item: FeedCard): boolean => item.id === card.id)) {
        this.channelCache.set('starred', sortCardsDesc(starredCached.concat([optimistic])));
      }
    } else {
      const starredCached = this.channelCache.get('starred');
      if (starredCached) {
        this.channelCache.set('starred', starredCached.filter((item: FeedCard): boolean => item.id !== card.id));
      }
    }
    this.persistCache();

    const origin = this.cardOrigins.get(card.id);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    try {
      const reply: BridgeReply = await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/star`, { starred: nextStarred }, endpoint);
      if (reply.card) {
        this.patchCardEverywhere(reply.card);
        if (this.state.activeCard?.id === card.id) this.state.activeCard = reply.card;
      }
      this.persistCache();
    } catch {
      // Rollback optimistic update on failure
      this.patchCardEverywhere(card);
      if (prevActiveCard && this.state.activeCard?.id === card.id) this.state.activeCard = prevActiveCard;
      if (removedFromStarredTab && this.state.activeChannel === 'starred') {
        this.state.cards = sortCardsDesc(this.state.cards.concat([card]));
        this.channelCache.set('starred', this.state.cards);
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

  finishDeleteAnimation(cardId: string): void {
    this.clearDeleteTimer(cardId);
    if (this.state.deletingCardIds.includes(cardId)) {
      this.state.deletingCardIds = this.state.deletingCardIds.filter((id: string): boolean => id !== cardId);
    }
    if (this.failedDeleteIds.has(cardId)) {
      this.failedDeleteIds.delete(cardId);
      return;
    }
    const removedCard = this.state.cards.find((item: FeedCard): boolean => item.id === cardId)
      ?? this.pendingDeleteSnapshots.get(cardId);
    this.pendingDeleteSnapshots.delete(cardId);
    if (!removedCard) return;

    const nextCards = this.state.cards.filter((item: FeedCard): boolean => item.id !== cardId);
    if (this.motionEnabled()) {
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

    // Hold remote deletion in a 3.5s undo window (Undo over Confirm)
    const origin = this.cardOrigins.get(cardId);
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
    if (entry.origin) {
      this.cardOrigins.set(entry.card.id, entry.origin);
    }
    this.restoreCardToCaches(entry.card);
    if (cardMatchesChannel(entry.card, this.state.activeChannel) &&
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

  private async commitDeleteRemote(card: FeedCard, savedOrigin?: FeedCardOrigin): Promise<void> {
    const origin = savedOrigin ?? this.cardOrigins.get(card.id);
    const endpoint = origin ? origin.endpoint : this.host.endpoint();
    try {
      await this.host.request(`/api/feed/${encodeURIComponent(card.id)}/delete`, {}, endpoint);
      this.cardOrigins.delete(card.id);
      this.pendingDeleteIds.delete(card.id);
      this.persistCache();
    } catch (error) {
      if (error instanceof BridgeFailure && error.status === 404) {
        this.cardOrigins.delete(card.id);
        this.pendingDeleteIds.delete(card.id);
        this.persistCache();
        return;
      }
      const wasRemoved = !this.state.cards.some((item: FeedCard): boolean => item.id === card.id);
      this.failedDeleteIds.add(card.id);
      this.pendingDeleteIds.delete(card.id);
      this.clearDeleteTimer(card.id);
      if (this.state.deletingCardIds.includes(card.id)) {
        this.state.deletingCardIds = this.state.deletingCardIds.filter((id: string): boolean => id !== card.id);
      }
      if (wasRemoved) {
        if (origin) this.cardOrigins.set(card.id, origin);
        this.restoreCardToCaches(card);
        if (cardMatchesChannel(card, this.state.activeChannel)) {
          this.state.cards = sortCardsDesc(this.state.cards.concat([card]));
        }
        this.applyCardRemovalDelta(card, 1);
        this.persistCache();
      }
      this.toast('删除失败，请检查电脑端连接');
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
    this.flushPendingUndo();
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
