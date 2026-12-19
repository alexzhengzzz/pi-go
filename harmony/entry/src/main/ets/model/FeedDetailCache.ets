import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import type { FeedCard } from './PiGoTypes';

const MAX_DETAILS = 100;
const MAX_MEMORY_DETAILS = 12;
const MAX_BYTES = 512 * 1024;
const MAX_IMAGES = 32;

function cacheKey(parts: string[]): string {
  const hash = cryptoFramework.createMd('SHA256');
  hash.updateSync({ data: new util.TextEncoder().encodeInto(JSON.stringify(parts)) });
  return Array.from(hash.digestSync().data, (byte: number): string => byte.toString(16).padStart(2, '0')).join('');
}

async function cachedPath(dir: string, suffix: string): Promise<string> {
  if (!await fileIo.access(dir)) return '';
  const names = await fileIo.listFile(dir);
  const name = names.sort().reverse().find((item: string): boolean => item.endsWith(suffix));
  return name ? `${dir}/${name}` : '';
}

// Publish only completed files. Timestamps let us evict older downloads without
// reading the contents or keeping a separate index in list preferences.
async function saveFile(dir: string, suffix: string, limit: number, write: (path: string) => Promise<void>): Promise<string> {
  if (!await fileIo.access(dir)) await fileIo.mkdir(dir, true);
  const name = `${Date.now()}${suffix}`;
  const path = `${dir}/${name}`;
  const temp = `${path}.tmp`;
  try {
    await write(temp);
    await fileIo.rename(temp, path);
  } catch (error) {
    await fileIo.unlink(temp).catch(() => {});
    throw error as Error;
  }
  const names = (await fileIo.listFile(dir)).sort().reverse();
  let kept = 1;
  for (const item of names) {
    if (item === name) continue;
    if (item.endsWith('.tmp')) {
      if (Number.parseInt(item, 10) > Date.now() - 86400000) continue;
    } else if (!item.endsWith(suffix) && kept < limit) {
      kept++;
      continue;
    }
    await fileIo.unlink(`${dir}/${item}`).catch(() => {});
  }
  return path;
}

async function writeBytes(path: string, bytes: Uint8Array): Promise<void> {
  const file = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
  try {
    let offset = 0;
    while (offset < bytes.byteLength) {
      const count = await fileIo.write(file.fd, offset ? bytes.slice(offset).buffer : bytes.buffer);
      if (count <= 0) throw new Error('write_failed');
      offset += count;
    }
  } finally { await fileIo.close(file); }
}

export class FeedDetailCache {
  private readonly memory: Map<string, FeedCard> = new Map();
  private readonly downloads: Map<string, Promise<string>> = new Map();
  private writes: Promise<void> = Promise.resolve();
  private readonly directory: () => string;

  constructor(directory: () => string) {
    this.directory = directory;
  }

  private remember(key: string, card: FeedCard): void {
    this.memory.delete(key);
    this.memory.set(key, card);
    if (this.memory.size > MAX_MEMORY_DETAILS) this.memory.delete(Array.from(this.memory.keys())[0]);
  }

  async get(owner: string, id: string): Promise<FeedCard | undefined> {
    try {
      const key = JSON.stringify([owner, id]);
      const hit = this.memory.get(key);
      if (hit) return hit;
      const dir = this.directory();
      if (!dir) return undefined;
      await this.writes;
      const path = await cachedPath(dir, `-${cacheKey([owner, id])}.json`);
      if (!path || (await fileIo.stat(path)).size > MAX_BYTES) return undefined;
      const card = JSON.parse(await fileIo.readText(path)) as FeedCard;
      if (card.id !== id || card.priority === 'live_view' || typeof card.markdown !== 'string' ||
        typeof card.title !== 'string' || typeof card.summary !== 'string' || !card.created_at) return undefined;
      this.remember(key, card);
      return card;
    } catch { return undefined; }
  }

  save(owner: string, card: FeedCard): Promise<void> {
    if (card.priority === 'live_view' || typeof card.markdown !== 'string') return Promise.resolve();
    this.remember(JSON.stringify([owner, card.id]), card);
    this.writes = this.writes.then(async (): Promise<void> => {
      const dir = this.directory();
      if (!dir) return;
      const bytes = new util.TextEncoder().encodeInto(JSON.stringify(card));
      if (bytes.byteLength > MAX_BYTES) return;
      await saveFile(dir, `-${cacheKey([owner, card.id])}.json`, MAX_DETAILS,
        (path: string): Promise<void> => writeBytes(path, bytes));
    }).catch(() => {});
    return this.writes;
  }

  remove(owner: string, id: string): Promise<void> {
    this.memory.delete(JSON.stringify([owner, id]));
    this.writes = this.writes.then(async (): Promise<void> => {
      const dir = this.directory();
      if (!dir) return;
      const path = await cachedPath(dir, `-${cacheKey([owner, id])}.json`);
      if (path) await fileIo.unlink(path);
    }).catch(() => {});
    return this.writes;
  }

  async image(cacheDir: string, owner: string, id: string, revision: number, index: number,
    download: (path: string) => Promise<void>): Promise<string> {
    const dir = `${cacheDir}/pigo-feed-images-v1`;
    const suffix = `-${cacheKey([owner, id, String(revision), String(index)])}.img`;
    const path = await cachedPath(dir, suffix);
    if (path) return path;
    const pending = this.downloads.get(suffix);
    if (pending) return pending;
    const job = saveFile(dir, suffix, MAX_IMAGES, download);
    this.downloads.set(suffix, job);
    try { return await job; }
    finally { this.downloads.delete(suffix); }
  }
}
