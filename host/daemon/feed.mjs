import { execFile } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { closeSync, fsyncSync, lstatSync, openSync, readFileSync, realpathSync, renameSync, statSync, unlinkSync, writeFileSync } from 'node:fs';
import { extname, isAbsolute, join, resolve } from 'node:path';
import { stateDirectory } from '../bridge/session-metadata.mjs';

export const FEED_CHANNELS = new Set(['stock', 'daily', 'agent', 'system']);
const FEED_CHANNEL_GROUPS = new Map([
  ['info', new Set(['stock', 'daily'])],
  ['ai', new Set(['agent'])],
]);

function matchesChannelFilter(card, channel) {
  if (!channel || channel === 'all') return true;
  if (channel === 'starred') return card.starred === true;
  const group = FEED_CHANNEL_GROUPS.get(channel);
  if (group) return group.has(card.channel);
  return card.channel === channel;
}
export const FEED_PRIORITIES = new Set(['silent', 'normal', 'urgent', 'live_view']);
export const FEED_CARD_TYPES = new Set(['signal', 'digest', 'status']);
export const FEED_PROVIDERS = new Set(['pi', 'codex', 'agy', 'dsh', 'orca']);

const CARD_LIMIT = 500;
const CARD_ID_PATTERN = /^card_[a-f0-9]{16,48}$/;
const LIVE_VIEW_WINDOW_MS = 6 * 60 * 60 * 1000;
const MAX_IMAGE_BYTES = 8 * 1024 * 1024;
const MAX_ACTION_OUTPUT_BYTES = 256 * 1024;
const IMAGE_MIME = new Map([
  ['.png', 'image/png'],
  ['.jpg', 'image/jpeg'],
  ['.jpeg', 'image/jpeg'],
  ['.webp', 'image/webp'],
  ['.gif', 'image/gif'],
]);

function cleanText(value, limit) {
  if (typeof value !== 'string') return '';
  return value.replace(/\r\n?/g, '\n').trim().slice(0, limit);
}

function cleanSingleLine(value, limit) {
  if (typeof value !== 'string') return '';
  return value.replace(/\s+/g, ' ').trim().slice(0, limit);
}

function deriveSummary(markdown, limit = 180) {
  if (!markdown) return '';
  const plain = markdown
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/!\[([^\]]*)\]\([^)]+\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/^[#>*\-\s]+/gm, '')
    .replace(/[*_`~|]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  const chars = Array.from(plain);
  return chars.length > limit ? `${chars.slice(0, limit - 1).join('')}…` : plain;
}

function cleanTags(value) {
  if (!Array.isArray(value)) return [];
  const tags = [];
  for (const item of value) {
    const tag = cleanSingleLine(item, 48);
    if (tag && !tags.includes(tag)) tags.push(tag);
    if (tags.length >= 12) break;
  }
  return tags;
}

function cleanImages(value) {
  if (!Array.isArray(value)) return [];
  const images = [];
  for (const item of value) {
    if (typeof item !== 'string') continue;
    const target = item.trim();
    if (!target || target.length > 2048 || /[\u0000-\u001f\u007f]/.test(target)) continue;
    if (/^https?:\/\//i.test(target) || isAbsolute(target) || (!target.includes('..') && !target.startsWith('\\'))) {
      if (!images.includes(target)) images.push(target);
    }
    if (images.length >= 8) break;
  }
  return images;
}

function cleanActions(value) {
  if (!Array.isArray(value)) return [];
  const actions = [];
  const seen = new Set();
  for (const item of value) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
    const id = cleanSingleLine(item.id, 64);
    const label = cleanSingleLine(item.label, 48);
    const actionKey = cleanSingleLine(item.action_key, 80);
    if (!id || !/^[a-zA-Z0-9._:-]{1,64}$/.test(id) || !label || !actionKey || !/^[a-zA-Z0-9._:-]{1,80}$/.test(actionKey)) {
      continue;
    }
    if (seen.has(id)) continue;
    seen.add(id);
    const params = item.params && typeof item.params === 'object' && !Array.isArray(item.params)
      ? sanitizeParams(item.params) : {};
    actions.push({ id, label, action_key: actionKey, params });
    if (actions.length >= 6) break;
  }
  return actions;
}

function sanitizeParams(input) {
  try {
    const serialized = JSON.stringify(input);
    if (!serialized || Buffer.byteLength(serialized) > 4096) return {};
    return JSON.parse(serialized);
  } catch {
    return {};
  }
}

function cleanSessionRef(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return undefined;
  const provider = cleanSingleLine(value.provider, 16).toLowerCase();
  const sessionId = cleanSingleLine(value.session_id ?? value.sessionId, 200);
  const workspace = cleanSingleLine(value.workspace ?? value.cwd, 1024);
  if (!FEED_PROVIDERS.has(provider) || !sessionId || !/^[a-zA-Z0-9._:-]{1,200}$/.test(sessionId)) return undefined;
  if (workspace && /[\u0000-\u001f\u007f]/.test(workspace)) return undefined;
  return {
    provider,
    session_id: sessionId,
    ...(workspace ? { workspace } : {}),
  };
}

function defaultCardTypeFor(channel) {
  if (channel === 'stock') return 'signal';
  if (channel === 'daily') return 'digest';
  return 'status';
}

function imageUrlsFor(card) {
  return (card.images ?? []).map((entry, index) => (
    /^https?:\/\//i.test(entry) ? entry : `/api/feed/${card.id}/image/${index}`
  ));
}

// Edits replace the stored card object. Reuse its preview across list reads
// without retaining deleted cards or caching mutable read/star metadata.
const listPreviews = new WeakMap();
function listPreview(card) {
  let preview = listPreviews.get(card);
  if (preview === undefined) {
    preview = deriveSummary(card.markdown || card.summary, 240);
    listPreviews.set(card, preview);
  }
  return preview;
}

function publicCard(card, includeMarkdown = true) {
  const result = {
    id: card.id,
    channel: card.channel,
    priority: card.priority,
    card_type: card.card_type,
    title: card.title,
    summary: card.summary,
    ...(includeMarkdown ? { markdown: card.markdown } : {
      markdown_preview: listPreview(card),
      has_markdown: Boolean(card.markdown),
    }),
    images: card.images ?? [],
    image_urls: imageUrlsFor(card),
    tags: card.tags ?? [],
    ...(card.dedup_key ? { dedup_key: card.dedup_key } : {}),
    cooldown_sec: card.cooldown_sec ?? 0,
    actions: card.actions ?? [],
    ...(card.session_ref ? { session_ref: card.session_ref } : {}),
    created_at: card.created_at,
    updated_at: card.updated_at ?? card.created_at,
    read_at: card.read_at ?? null,
    starred: card.starred === true,
    ...(card.suppressed_count ? { suppressed_count: card.suppressed_count } : {}),
  };
  return result;
}

function readWhitelistFile(filePath) {
  try {
    const info = lstatSync(filePath);
    if (!info.isFile() || info.uid !== process.getuid() || (info.mode & 0o077) || info.size > 64 * 1024) {
      return undefined;
    }
    const parsed = JSON.parse(readFileSync(filePath, 'utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return undefined;
    const raw = parsed.actions && typeof parsed.actions === 'object' ? parsed.actions : parsed;
    return raw;
  } catch {
    return undefined;
  }
}

function parseActionSpec(entry) {
  if (!entry || typeof entry !== 'object' || Array.isArray(entry)) return undefined;
  if (typeof entry.command !== 'string' || !entry.command.trim() || entry.command.length > 512) return undefined;
  const args = Array.isArray(entry.args)
    ? entry.args.filter((arg) => typeof arg === 'string' && arg.length <= 2048).slice(0, 32)
    : [];
  const cwd = typeof entry.cwd === 'string' && entry.cwd.trim() ? entry.cwd.trim() : undefined;
  const timeoutSec = Number.isFinite(entry.timeout_sec)
    ? Math.min(Math.max(Math.floor(entry.timeout_sec), 5), 600)
    : 120;
  return { command: entry.command.trim(), args, cwd, timeoutMs: timeoutSec * 1000 };
}

function runWhitelistedCommand(spec, payload, envExtra) {
  return new Promise((resolveRun) => {
    const child = execFile(spec.command, spec.args, {
      cwd: spec.cwd,
      timeout: spec.timeoutMs,
      maxBuffer: MAX_ACTION_OUTPUT_BYTES,
      env: { ...process.env, ...envExtra },
    }, (error, stdout, stderr) => {
      resolveRun({
        ok: !error,
        code: error ? (typeof error.code === 'number' ? error.code : 1) : 0,
        killed: Boolean(error?.killed),
        message: error?.message ?? '',
        stdout: typeof stdout === 'string' ? stdout : '',
        stderr: typeof stderr === 'string' ? stderr : '',
      });
    });
    child.stdin?.on('error', () => {});
    try {
      child.stdin?.end(JSON.stringify(payload));
    } catch {}
  });
}

export class FeedService {
  constructor(file, options = {}) {
    this.file = file;
    this.now = options.now ?? Date.now;
    this.actionsFile = options.actionsFile ?? process.env.PIGO_FEED_ACTIONS_FILE ?? join(stateDirectory(), 'feed-actions.json');
    this.actionWhitelist = options.actionWhitelist;
    this.actionRunner = options.actionRunner ?? runWhitelistedCommand;
    this.onPush = options.onPush;
    this.activeActionRuns = new Set();
    try {
      this.state = JSON.parse(readFileSync(file, 'utf8'));
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
      this.state = { version: 1, cards: [] };
      this.save(this.state);
    }
    if (this.state.version !== 1 || !Array.isArray(this.state.cards)) {
      throw new Error('invalid_feed_store');
    }
  }

  save(state) {
    const temporary = `${this.file}.${process.pid}.${randomBytes(4).toString('hex')}.tmp`;
    const fd = openSync(temporary, 'wx', 0o600);
    try {
      writeFileSync(fd, JSON.stringify(state));
      fsyncSync(fd);
      closeSync(fd);
      renameSync(temporary, this.file);
      this.state = state;
    } catch (error) {
      try { closeSync(fd); } catch {}
      try { unlinkSync(temporary); } catch {}
      throw error;
    }
  }

  prune(cards) {
    if (cards.length <= CARD_LIMIT) return cards;
    const starred = cards.filter((c) => c.starred === true);
    const regular = cards.filter((c) => c.starred !== true);
    const keepRegular = Math.max(0, CARD_LIMIT - starred.length);
    const kept = [...starred, ...regular.slice(0, keepRegular)];
    kept.sort((a, b) => (b.created_at - a.created_at) || b.id.localeCompare(a.id));
    return kept.slice(0, Math.max(CARD_LIMIT, starred.length));
  }

  push(input) {
    if (!input || typeof input !== 'object' || Array.isArray(input)) {
      return [400, { error: 'invalid_feed_card' }];
    }
    const channel = input.channel === undefined ? 'system' : String(input.channel).trim().toLowerCase();
    if (!FEED_CHANNELS.has(channel)) return [400, { error: 'invalid_channel' }];

    const priority = input.priority === undefined ? 'normal' : String(input.priority).trim().toLowerCase();
    if (!FEED_PRIORITIES.has(priority)) return [400, { error: 'invalid_priority' }];

    const cardType = input.card_type === undefined
      ? defaultCardTypeFor(channel)
      : String(input.card_type).trim().toLowerCase();
    if (!FEED_CARD_TYPES.has(cardType)) return [400, { error: 'invalid_card_type' }];

    const title = cleanSingleLine(input.title, 160);
    if (!title) return [400, { error: 'invalid_title' }];

    const markdown = cleanText(input.markdown ?? input.body ?? '', 128 * 1024);
    const summary = cleanSingleLine(input.summary, 500) || deriveSummary(markdown, 180) || title;
    const images = cleanImages(input.images);
    const tags = cleanTags(input.tags);
    const dedupKey = cleanSingleLine(input.dedup_key ?? input.dedupeKey ?? '', 160);
    const hasCooldown = input.cooldown_sec !== undefined && input.cooldown_sec !== null;
    const cooldownSec = hasCooldown
      ? Math.min(Math.max(Math.floor(Number(input.cooldown_sec) || 0), 0), 7 * 86400)
      : (dedupKey ? 900 : 0);
    const actions = cleanActions(input.actions);
    const sessionRef = cleanSessionRef(input.session_ref);
    const now = this.now();
    const silentBackfill = input.silent_backfill === true;
    const createdAt = Number.isSafeInteger(input.created_at) && input.created_at > 0 ? input.created_at : now;

    if (dedupKey) {
      const deletedKeys = Array.isArray(this.state.deleted_dedup_keys) ? this.state.deleted_dedup_keys : [];
      if (deletedKeys.includes(dedupKey) && (silentBackfill || dedupKey.startsWith('agent-run:'))) {
        return [200, { deleted: true, deduplicated: true, pushed: false }];
      }
      const existingIndex = this.state.cards.findIndex((row) => row.dedup_key === dedupKey);
      if (existingIndex !== -1) {
        if (silentBackfill) {
          return [200, { card: publicCard(this.state.cards[existingIndex], true), deduplicated: true, pushed: false }];
        }
        const existing = this.state.cards[existingIndex];
        const effectiveCooldownSec = hasCooldown ? cooldownSec : (existing.cooldown_sec ?? 900);
        const lastPushedAt = existing.last_pushed_at ?? existing.created_at;
        if (effectiveCooldownSec > 0 && now - lastPushedAt < effectiveCooldownSec * 1000) {
          const updated = {
            ...existing,
            channel,
            priority,
            card_type: cardType,
            title,
            summary,
            markdown: markdown || existing.markdown,
            images: images.length ? images : existing.images,
            tags: tags.length ? tags : existing.tags,
            cooldown_sec: effectiveCooldownSec,
            actions: actions.length ? actions : existing.actions,
            ...(sessionRef ? { session_ref: sessionRef } : {}),
            updated_at: now,
            suppressed_count: (existing.suppressed_count ?? 0) + 1,
          };
          const cards = [...this.state.cards];
          cards[existingIndex] = updated;
          this.save({ ...this.state, cards });
          return [200, { card: publicCard(updated, true), deduplicated: true, pushed: false }];
        }
      }
    }

    const card = {
      id: `card_${randomBytes(12).toString('hex')}`,
      channel,
      priority,
      card_type: cardType,
      title,
      summary,
      markdown,
      images,
      tags,
      ...(dedupKey ? { dedup_key: dedupKey } : {}),
      cooldown_sec: cooldownSec,
      actions,
      ...(sessionRef ? { session_ref: sessionRef } : {}),
      created_at: createdAt,
      updated_at: createdAt,
      last_pushed_at: silentBackfill ? 0 : now,
      read_at: null,
      starred: false,
      suppressed_count: 0,
    };

    const cards = this.prune([card, ...this.state.cards].sort((a, b) => (b.created_at - a.created_at) || b.id.localeCompare(a.id)));
    const prevDeleted = Array.isArray(this.state.deleted_dedup_keys) ? this.state.deleted_dedup_keys : [];
    const nextDeleted = dedupKey && prevDeleted.includes(dedupKey)
      ? prevDeleted.filter((key) => key !== dedupKey)
      : prevDeleted;
    this.save({
      ...this.state,
      cards,
      ...(nextDeleted.length ? { deleted_dedup_keys: nextDeleted } : { deleted_dedup_keys: undefined }),
    });
    if (!silentBackfill && this.onPush) {
      try { this.onPush(card); } catch {}
    }
    return [200, { card: publicCard(card, true), deduplicated: false, pushed: !silentBackfill && priority !== 'silent' }];
  }

  backfill(items = []) {
    if (!Array.isArray(items) || items.length === 0) return 0;
    let added = 0;
    for (const item of items) {
      if (!item || typeof item !== 'object') continue;
      const [status, result] = this.push({ ...item, silent_backfill: true });
      if (status === 200 && result?.deduplicated === false) added += 1;
    }
    return added;
  }

  unreadCounts() {
    const counts = { all: 0, stock: 0, daily: 0, agent: 0, system: 0, starred: 0 };
    for (const card of this.state.cards) {
      if (card.starred === true) counts.starred += 1;
      if (card.read_at === null || card.read_at === undefined) {
        counts.all += 1;
        if (counts[card.channel] !== undefined) counts[card.channel] += 1;
      }
    }
    return counts;
  }

  activeLiveCard() {
    const cutoff = this.now() - LIVE_VIEW_WINDOW_MS;
    const match = this.state.cards.find((card) =>
      card.priority === 'live_view' &&
      (card.updated_at ?? card.created_at) >= cutoff &&
      (card.read_at === null || card.read_at === undefined)
    );
    if (!match) return null;
    return {
      id: match.id,
      channel: match.channel,
      card_type: match.card_type,
      title: match.title,
      summary: match.summary,
      tags: match.tags ?? [],
      created_at: match.created_at,
      updated_at: match.updated_at ?? match.created_at,
    };
  }

  list(query = {}) {
    const channel = typeof query.channel === 'string' ? query.channel.trim().toLowerCase() : 'all';
    if (channel && channel !== 'all' && !FEED_CHANNELS.has(channel) && !FEED_CHANNEL_GROUPS.has(channel)) {
      return [400, { error: 'invalid_channel' }];
    }
    const unreadOnly = query.unread_only === true || query.unread_only === '1' || query.unread_only === 'true';
    const readOnly = query.read_only === true || query.read_only === '1' || query.read_only === 'true';
    const starredOnly = query.starred === true || query.starred === '1' || query.starred === 'true';
    const includeMarkdown = query.include_markdown === true || query.include_markdown === '1';
    const limit = Math.min(Math.max(Math.floor(Number(query.limit ?? 20) || 20), 1), 100);
    const cursor = typeof query.cursor === 'string' ? query.cursor.trim() : '';

    const sorted = [...this.state.cards].sort((a, b) => (b.created_at - a.created_at) || b.id.localeCompare(a.id));
    const filtered = sorted.filter((card) => {
      if (!matchesChannelFilter(card, channel)) return false;
      if (unreadOnly && card.read_at !== null && card.read_at !== undefined) return false;
      if (readOnly && (card.read_at === null || card.read_at === undefined)) return false;
      if (starredOnly && card.starred !== true) return false;
      return true;
    });

    let startIndex = 0;
    if (cursor) {
      if (/^\d+$/.test(cursor)) {
        startIndex = Math.min(Number(cursor), filtered.length);
      } else {
        const sep = cursor.indexOf(':');
        if (sep > 0) {
          const ts = Number(cursor.slice(0, sep));
          const id = cursor.slice(sep + 1);
          if (Number.isFinite(ts) && id) {
            const idx = filtered.findIndex((card) =>
              card.created_at < ts || (card.created_at === ts && card.id.localeCompare(id) < 0)
            );
            startIndex = idx === -1 ? filtered.length : idx;
          }
        }
      }
    }

    const page = filtered.slice(startIndex, startIndex + limit);
    const hasMore = startIndex + limit < filtered.length;
    const last = page[page.length - 1];
    const nextCursor = hasMore && last ? `${last.created_at}:${last.id}` : null;

    // Keep previews for list rendering. Only attach whole bodies that fit,
    // accounting for UTF-8 and JSON escaping on the wire.
    let remaining = query.include_markdown === 'auto' && !cursor ? 64 * 1024 : 0;
    const cards = page.map((card) => {
      const row = publicCard(card, includeMarkdown);
      if (remaining && card.priority !== 'live_view' && typeof card.markdown === 'string' &&
          card.markdown.length <= remaining) {
        const bytes = Buffer.byteLength(JSON.stringify(card.markdown)) + ',"markdown":'.length;
        if (bytes <= remaining) {
          row.markdown = card.markdown;
          remaining -= bytes;
        }
      }
      return row;
    });
    return [200, {
      cards,
      next_cursor: nextCursor,
      total: filtered.length,
      unread_counts: this.unreadCounts(),
      active_live_card: this.activeLiveCard(),
    }];
  }

  detail(id) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const card = this.state.cards.find((row) => row.id === id);
    if (!card) return [404, { error: 'card_not_found' }];
    return [200, { card: publicCard(card, true) }];
  }

  markRead(id, read = true) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const index = this.state.cards.findIndex((row) => row.id === id);
    if (index === -1) return [404, { error: 'card_not_found' }];
    const existing = this.state.cards[index];
    const nextReadAt = read ? (existing.read_at ?? this.now()) : null;
    if (existing.read_at === nextReadAt) {
      return [200, { card: publicCard(existing, true), unread_counts: this.unreadCounts() }];
    }
    const updated = { ...existing, read_at: nextReadAt };
    const cards = [...this.state.cards];
    cards[index] = updated;
    this.save({ ...this.state, cards });
    return [200, { card: publicCard(updated, true), unread_counts: this.unreadCounts() }];
  }

  markAllRead(channel = 'all') {
    const normalized = typeof channel === 'string' && channel.trim() ? channel.trim().toLowerCase() : 'all';
    if (normalized !== 'all' && normalized !== 'starred' && !FEED_CHANNELS.has(normalized) && !FEED_CHANNEL_GROUPS.has(normalized)) {
      return [400, { error: 'invalid_channel' }];
    }
    const now = this.now();
    let updatedCount = 0;
    const cards = this.state.cards.map((card) => {
      const matchesChannel = matchesChannelFilter(card, normalized);
      if (!matchesChannel || (card.read_at !== null && card.read_at !== undefined)) return card;
      updatedCount += 1;
      return { ...card, read_at: now };
    });
    if (updatedCount > 0) this.save({ ...this.state, cards });
    return [200, { updated: updatedCount, unread_counts: this.unreadCounts() }];
  }

  toggleStar(id, starred) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const index = this.state.cards.findIndex((row) => row.id === id);
    if (index === -1) return [404, { error: 'card_not_found' }];
    const existing = this.state.cards[index];
    const nextStarred = typeof starred === 'boolean' ? starred : !(existing.starred === true);
    if (existing.starred === nextStarred) {
      return [200, { card: publicCard(existing, true), unread_counts: this.unreadCounts() }];
    }
    const updated = { ...existing, starred: nextStarred };
    const cards = [...this.state.cards];
    cards[index] = updated;
    this.save({ ...this.state, cards });
    return [200, { card: publicCard(updated, true), unread_counts: this.unreadCounts() }];
  }

  remove(id) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const index = this.state.cards.findIndex((row) => row.id === id);
    if (index === -1) return [404, { error: 'card_not_found' }];
    const removed = this.state.cards[index];
    const cards = this.state.cards.filter((row) => row.id !== id);
    let deletedKeys = Array.isArray(this.state.deleted_dedup_keys) ? [...this.state.deleted_dedup_keys] : [];
    if (removed.dedup_key) {
      deletedKeys = [removed.dedup_key, ...deletedKeys.filter((key) => key !== removed.dedup_key)].slice(0, CARD_LIMIT);
    }
    this.save({
      ...this.state,
      cards,
      ...(deletedKeys.length ? { deleted_dedup_keys: deletedKeys } : { deleted_dedup_keys: undefined }),
    });
    return [200, {
      deleted: true,
      id: removed.id,
      unread_counts: this.unreadCounts(),
      active_live_card: this.activeLiveCard(),
    }];
  }

  pushableEvents(sinceMs = 0) {
    const cutoff = Math.max(0, Number(sinceMs) || 0);
    return this.state.cards
      .filter((card) => card.priority !== 'silent' && (card.last_pushed_at ?? card.created_at) >= cutoff)
      .slice(0, 80)
      .map((card) => ({
        id: card.id,
        cardId: card.id,
        feedCard: true,
        channel: card.channel,
        priority: card.priority,
        cardType: card.card_type,
        title: card.title,
        summary: card.summary,
        body: card.summary,
        tags: card.tags ?? [],
        sessionId: card.session_ref?.session_id ?? '',
        cwd: card.session_ref?.workspace ?? '',
        provider: card.session_ref?.provider ?? '',
        status: card.priority === 'urgent' ? 'urgent' : card.priority === 'live_view' ? 'live_view' : 'feed',
        finishedAt: card.last_pushed_at ?? card.created_at,
      }));
  }

  resolveImage(id, indexInput) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const index = Number(indexInput);
    if (!Number.isInteger(index) || index < 0 || index >= 8) return [400, { error: 'invalid_image_index' }];
    const card = this.state.cards.find((row) => row.id === id);
    if (!card) return [404, { error: 'card_not_found' }];
    const entry = card.images?.[index];
    if (!entry || /^https?:\/\//i.test(entry)) return [404, { error: 'image_not_found' }];

    let candidate = entry;
    if (!isAbsolute(candidate)) {
      if (!card.session_ref?.workspace) return [404, { error: 'image_not_found' }];
      candidate = resolve(card.session_ref.workspace, candidate);
    }
    try {
      const resolved = realpathSync(candidate);
      const info = statSync(resolved);
      if (!info.isFile() || info.size <= 0 || info.size > MAX_IMAGE_BYTES) {
        return [404, { error: 'image_not_found' }];
      }
      const mime = IMAGE_MIME.get(extname(resolved).toLowerCase());
      if (!mime) return [415, { error: 'unsupported_image_type' }];
      return [200, { path: resolved, contentType: mime, size: info.size }];
    } catch {
      return [404, { error: 'image_not_found' }];
    }
  }

  loadWhitelist() {
    if (this.actionWhitelist && typeof this.actionWhitelist === 'object') {
      return this.actionWhitelist;
    }
    return readWhitelistFile(this.actionsFile) ?? {};
  }

  triggerAction(id, input = {}) {
    if (typeof id !== 'string' || !CARD_ID_PATTERN.test(id)) return [400, { error: 'invalid_card_id' }];
    const card = this.state.cards.find((row) => row.id === id);
    if (!card) return [404, { error: 'card_not_found' }];
    const requestedId = cleanSingleLine(input?.action_id ?? input?.id ?? '', 64);
    const requestedKey = cleanSingleLine(input?.action_key ?? '', 80);
    const action = (card.actions ?? []).find((entry) =>
      (requestedId && entry.id === requestedId) || (!requestedId && requestedKey && entry.action_key === requestedKey)
    );
    if (!action) return [404, { error: 'action_not_found' }];

    const mergedParams = {
      ...(action.params ?? {}),
      ...(input?.params && typeof input.params === 'object' && !Array.isArray(input.params) ? sanitizeParams(input.params) : {}),
    };

    // Built-in safe mute action for quick silence of noisy dedup keys.
    if (action.action_key === 'mute_dedup') {
      const muteSec = Math.min(Math.max(Number(mergedParams.cooldown_sec ?? 3600) || 3600, 60), 7 * 86400);
      const idx = this.state.cards.findIndex((row) => row.id === card.id);
      if (idx !== -1) {
        const updated = { ...this.state.cards[idx], cooldown_sec: muteSec, last_pushed_at: this.now(), read_at: this.now() };
        const cards = [...this.state.cards];
        cards[idx] = updated;
        this.save({ ...this.state, cards });
      }
      return [200, { accepted: true, completed: true, action_id: action.id, label: action.label, cooldown_sec: muteSec }];
    }

    const whitelist = this.loadWhitelist();
    const spec = parseActionSpec(whitelist[action.action_key]);
    if (!spec) return [403, { error: 'action_not_whitelisted' }];

    const runKey = `${card.id}:${action.id}`;
    if (this.activeActionRuns.has(runKey)) {
      return [409, { error: 'action_already_running' }];
    }
    const runId = `act_${randomBytes(8).toString('hex')}`;
    this.activeActionRuns.add(runKey);

    const payload = {
      run_id: runId,
      card: publicCard(card, true),
      action: { ...action, params: mergedParams },
      params: mergedParams,
    };
    const envExtra = {
      PIGO_CARD_ID: card.id,
      PIGO_CARD_CHANNEL: card.channel,
      PIGO_ACTION_ID: action.id,
      PIGO_ACTION_KEY: action.action_key,
      PIGO_ACTION_RUN_ID: runId,
    };

    void Promise.resolve(this.actionRunner(spec, payload, envExtra))
      .then((result) => {
        this.publishActionResult(card, action, runId, result);
      })
      .catch((error) => {
        this.publishActionResult(card, action, runId, {
          ok: false,
          code: 1,
          message: error?.message ?? 'action_failed',
          stdout: '',
          stderr: '',
        });
      })
      .finally(() => {
        this.activeActionRuns.delete(runKey);
      });

    return [202, { accepted: true, run_id: runId, card_id: card.id, action_id: action.id, label: action.label }];
  }

  publishActionResult(card, action, runId, result) {
    const stdout = (result?.stdout ?? '').trim();
    const stderr = (result?.stderr ?? '').trim();
    if (result?.ok && stdout) {
      try {
        const parsed = JSON.parse(stdout);
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed) && typeof parsed.title === 'string' && parsed.title.trim()) {
          this.push({
            channel: parsed.channel ?? card.channel,
            priority: parsed.priority ?? 'normal',
            card_type: parsed.card_type ?? 'digest',
            title: parsed.title,
            summary: parsed.summary,
            markdown: parsed.markdown ?? parsed.body ?? '',
            images: parsed.images,
            tags: Array.isArray(parsed.tags) ? parsed.tags : [...(card.tags ?? []), action.id],
            dedup_key: parsed.dedup_key,
            cooldown_sec: parsed.cooldown_sec,
            actions: parsed.actions,
            session_ref: parsed.session_ref ?? card.session_ref,
          });
          return;
        }
      } catch {
        // Plain text / Markdown output falls through to wrapped card.
      }
    }

    if (result?.ok) {
      const body = stdout || '预设动作已执行完成（无文本输出）。';
      this.push({
        channel: card.channel,
        priority: 'normal',
        card_type: 'digest',
        title: `${action.label} · ${card.title}`,
        summary: deriveSummary(body, 180),
        markdown: body,
        tags: [...(card.tags ?? []).slice(0, 10), action.id],
        session_ref: card.session_ref,
      });
      return;
    }

    const detail = [result?.message, stderr, stdout].filter(Boolean).join('\n\n') || `执行失败 (exit=${result?.code ?? 1})`;
    this.push({
      channel: 'system',
      priority: 'normal',
      card_type: 'status',
      title: `动作失败：${action.label}`,
      summary: deriveSummary(detail, 180),
      markdown: `### 动作执行失败\n\n- 原卡片：${card.title}\n- 动作：\`${action.action_key}\`\n- Run ID：\`${runId}\`\n\n\`\`\`\n${detail.slice(0, 4000)}\n\`\`\``,
      tags: ['action-error', action.id],
      session_ref: card.session_ref,
    });
  }
}

export function bridgeAlertToCard(alert) {
  const source = (alert.source ?? 'local').trim();
  const title = alert.title ?? '提醒';
  const body = alert.body ?? '';
  const combined = `${source} ${title}`;
  const isStock = /(?:^|[\s:_-])(stock|quote|tdx|trade|market|ashare|ticker|qingpu)(?:$|[\s:_-])|盯盘|异动|涨停|跌停|突破|行情|自选股|买卖点|开盘八法|买点|卖点|KDJ|MACD|缠论|选股|早盘|午盘|尾盘/i.test(combined);
  const isStockReview = isStock && (/review/i.test(source) || /复盘|周报|汇总/i.test(title));
  const isDaily = !isStock && /(?:^|[\s:_-])(daily|digest|brief|report|news|aihot|twitter)(?:$|[\s:_-])|日报|早报|晚报|周报|复盘|推特|总结|AIHOT|资讯|简报/i.test(combined);
  const channel = isStock ? 'stock' : isDaily ? 'daily' : 'system';
  const cardType = isStock ? (isStockReview ? 'digest' : 'signal') : isDaily ? 'digest' : 'status';
  const priority = alert.severity === 'error'
    ? 'urgent'
    : (isStock && !isStockReview && alert.severity === 'warn')
      ? 'urgent'
      : 'normal';
  return {
    channel,
    priority,
    card_type: cardType,
    title,
    summary: deriveSummary(body, 180) || title,
    markdown: body || title,
    tags: [source, ...(alert.severity && alert.severity !== 'info' ? [alert.severity] : [])],
    dedup_key: alert.dedupeKey ? `alert:${source}:${alert.dedupeKey}` : `alert:${alert.id}`,
    cooldown_sec: alert.dedupeKey ? 900 : 0,
    ...(Number.isSafeInteger(alert.createdAt) ? { created_at: alert.createdAt } : {}),
  };
}

export function bridgeScheduleRunToCard(run, job) {
  const name = run.name || job?.name || '定时任务';
  const isStock = /盯盘|行情|选股|买卖点|开盘八法|买点|卖点|缠论|KDJ|MACD|stock|quote|tdx/i.test(name);
  const isDaily = !isStock && (job?.kind === 'daily' || /日报|早报|晚报|周报|复盘|推特|总结|AIHOT|资讯|简报|daily|digest|brief|twitter/i.test(name));
  const channel = isStock ? 'stock' : isDaily ? 'daily' : 'agent';
  const cardType = isStock ? 'signal' : isDaily ? 'digest' : 'status';
  const failed = run.status !== 'succeeded';
  const markdown = run.output?.trim() || run.summary?.trim() || (failed ? `执行状态：${run.status}${run.reason ? ` (${run.reason})` : ''}` : '定时任务已完成。');
  return {
    channel,
    priority: failed ? 'urgent' : 'normal',
    card_type: cardType,
    title: failed ? `${name}（${run.status === 'interrupted' ? '已中断' : '执行失败'}）` : name,
    summary: run.summary?.trim() || deriveSummary(markdown, 180),
    markdown,
    tags: ['schedule', ...(job?.agent ? [job.agent] : [])],
    dedup_key: `schedule:${run.id}`,
    cooldown_sec: 86400,
    ...(Number.isSafeInteger(run.finishedAt ?? run.scheduledAt) ? { created_at: run.finishedAt ?? run.scheduledAt } : {}),
    ...(run.sessionId ? {
      session_ref: {
        provider: job?.agent ?? 'pi',
        session_id: run.sessionId,
        workspace: run.cwd || job?.cwd || '',
      },
    } : {}),
  };
}

function extractDailyAgentTitle(rawTitle, body, finishedAt) {
  const headingMatch = /^\s*#\s+([^\n]+)/m.exec(body);
  if (headingMatch) {
    const heading = cleanSingleLine(headingMatch[1].replace(/[*_`]/g, ''), 120);
    if (heading) return heading;
  }
  const dateMatch = /(\d{4}-\d{2}-\d{2})/.exec(body.slice(0, 400));
  const dateSuffix = dateMatch
    ? dateMatch[1]
    : (Number.isSafeInteger(finishedAt) && finishedAt > 0
      ? new Date(finishedAt + 8 * 3600 * 1000).toISOString().slice(0, 10)
      : '');
  if (/aihot/i.test(`${rawTitle} ${body.slice(0, 300)}`)) {
    return dateSuffix ? `AIHOT 每日早报｜${dateSuffix}` : 'AIHOT 每日早报';
  }
  if (/twitter|推特|X\s*热点日报/i.test(`${rawTitle} ${body.slice(0, 300)}`)) {
    return dateSuffix ? `X 热点日报｜${dateSuffix}` : '推特新闻';
  }
  return cleanSingleLine(rawTitle, 120) || (dateSuffix ? `每日简报｜${dateSuffix}` : '每日简报');
}

export function bridgeAgentRunToCard(row) {
  const provider = FEED_PROVIDERS.has(row.agent) ? row.agent : 'pi';
  // Orca-run results keep their provider so the phone routes the takeover.
  const statusLabels = {
    completed: '任务已完成',
    failed: '任务运行失败',
    stopped: '任务已停止',
    waiting: '等待你的确认',
  };
  const statusLabel = statusLabels[row.status] ?? '任务状态更新';
  const rawTitle = typeof row.title === 'string' ? row.title.trim() : '';
  const fullBody = cleanText(row.output ?? row.markdown ?? row.body ?? row.summary ?? '', 64 * 1024);
  const bodyHead = fullBody.slice(0, 400);
  const isDailyRun = (row.status === 'completed' || row.status === 'failed') && (
    /aihot/i.test(rawTitle) ||
    /AIHOT\s*过去\s*24\s*小时|AI\s*HOT\s*日报/i.test(bodyHead) ||
    /(?:X（Twitter）|X\(Twitter\)|推特).*(?:热点|日报|新闻)/i.test(rawTitle) ||
    /^\s*#\s*X\s*热点日报/m.test(bodyHead) ||
    /(?:生成一份中文日报|每日早报|每日晚报|热点日报|AI\s*早报|AI\s*日报)/i.test(rawTitle)
  );

  if (isDailyRun) {
    const failed = row.status === 'failed';
    const baseTitle = extractDailyAgentTitle(rawTitle, fullBody, row.finishedAt);
    const title = failed ? `${baseTitle}（执行失败）` : baseTitle;
    const markdown = fullBody || (failed ? '任务运行失败' : baseTitle);
    const summary = deriveSummary(markdown, 180) || title;
    return {
      channel: 'daily',
      priority: failed ? 'urgent' : 'normal',
      card_type: 'digest',
      title,
      summary,
      markdown,
      tags: [provider, 'daily', ...(failed ? ['failed'] : [])],
      dedup_key: `agent-run:${row.id}`,
      cooldown_sec: 86400,
      ...(Number.isSafeInteger(row.finishedAt) ? { created_at: row.finishedAt } : {}),
      ...(row.sessionId ? {
        session_ref: {
          provider,
          session_id: row.sessionId,
          workspace: row.cwd || '',
        },
      } : {}),
    };
  }

  const title = rawTitle ? `${rawTitle} · ${statusLabel}` : `${provider.toUpperCase()} ${statusLabel}`;
  const summary = row.summary?.trim() || row.body?.trim() || deriveSummary(fullBody, 180) || statusLabel;
  const bodyContent = fullBody || summary;
  const lines = [
    `### ${statusLabel}`,
    '',
    `- 来源：\`${provider}\``,
    ...(row.cwd ? [`- 工作目录：\`${row.cwd}\``] : []),
    ...(row.sessionId ? [`- 会话 ID：\`${row.sessionId}\``] : []),
    '',
    bodyContent,
  ];
  return {
    channel: 'agent',
    priority: row.status === 'waiting' || row.status === 'failed' ? 'urgent' : 'normal',
    card_type: 'status',
    title,
    summary,
    markdown: lines.join('\n'),
    tags: [provider, row.status || 'status'],
    dedup_key: `agent-run:${row.id}`,
    cooldown_sec: 86400,
    ...(Number.isSafeInteger(row.finishedAt) ? { created_at: row.finishedAt } : {}),
    ...(row.sessionId ? {
      session_ref: {
        provider,
        session_id: row.sessionId,
        workspace: row.cwd || '',
      },
    } : {}),
  };
}
