import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';

export interface Reflection {
  mood: string;
  note: string;
}

export interface MeditationEntry extends Reflection {
  id: string;
  start: number;
  localStart: string;
  minutes: number;
  seconds: number;
  guided: boolean;
  scene: string;
  sound: string;
  updated: number;
  phase: 'running' | 'paused' | 'timed' | 'manual';
  activeMs: number;
  draft?: Reflection;
}

export interface MeditationDay {
  date: string;
  seconds: number;
  entries: MeditationEntry[];
}

export function readEntry(raw: string): MeditationEntry | undefined {
  try {
    const e = JSON.parse(raw) as MeditationEntry;
    if (!e || !e.id || typeof e.id !== 'string' || !Number.isFinite(e.start) ||
      typeof e.localStart !== 'string' || !Number.isFinite(e.updated) ||
      !Number.isInteger(e.seconds) || e.seconds < 0 || !Number.isFinite(e.activeMs) || e.activeMs < 0 ||
      ![0, 3, 5, 10, 15].includes(e.minutes) || typeof e.guided !== 'boolean' ||
      !['running', 'paused', 'timed', 'manual'].includes(e.phase) ||
      typeof e.scene !== 'string' || typeof e.sound !== 'string' ||
      typeof e.mood !== 'string' || typeof e.note !== 'string') return undefined;
    if (e.draft && (typeof e.draft.mood !== 'string' || typeof e.draft.note !== 'string')) e.draft = undefined;
    return e;
  } catch { return undefined; }
}

export function groupDays(entries: MeditationEntry[]): MeditationDay[] {
  const days: MeditationDay[] = [];
  for (const e of entries) {
    const date = e.localStart.slice(0, 10);
    let day = days[days.length - 1];
    if (!day || day.date !== date) {
      day = { date, seconds: 0, entries: [] };
      days.push(day);
    }
    day.seconds += e.seconds;
    day.entries.push(e);
  }
  return days;
}

// One local row moves from running to finished atomically. This database is
// deliberately independent of account sync, pairing and disposable feed data.
export class MeditationJournal {
  private db?: relationalStore.RdbStore;
  private writes: Promise<void> = Promise.resolve();

  async open(context: common.Context): Promise<void> {
    const db = await relationalStore.getRdbStore(context, {
      name: 'pigo_meditation.db', securityLevel: relationalStore.SecurityLevel.S3, encrypt: true
    });
    await db.executeSql('CREATE TABLE IF NOT EXISTS sessions ' +
      '(id TEXT PRIMARY KEY, active INTEGER NOT NULL, stamp TEXT NOT NULL, content TEXT NOT NULL)');
    this.db = db;
  }

  private enqueue(sql: string, args: relationalStore.ValueType[]): Promise<void> {
    // Snapshot values before queueing. A delayed draft cannot overwrite a
    // subsequent commit, or recreate a row after the user has deleted it.
    const op = this.writes.then((): Promise<void> => this.db!.executeSql(sql, args));
    this.writes = op.catch((): void => {});
    return op;
  }

  save(e: MeditationEntry): Promise<void> {
    const active = e.phase === 'running' || e.phase === 'paused';
    // Keep the original local day and precise start order even after edits.
    return this.enqueue('INSERT INTO sessions (id,active,stamp,content) VALUES (?,?,?,?) ' +
      'ON CONFLICT(id) DO UPDATE SET active=excluded.active, content=excluded.content',
      [e.id, active ? 1 : 0, e.localStart + ' ' + e.start, JSON.stringify(e)]);
  }

  remove(id: string): Promise<void> {
    return this.enqueue('DELETE FROM sessions WHERE id = ?', [id]);
  }

  async read(active: boolean): Promise<MeditationEntry[]> {
    await this.writes;
    const rows = await this.db!.querySql('SELECT content FROM sessions WHERE active = ? ORDER BY stamp DESC, rowid DESC',
      [active ? 1 : 0]);
    const entries: MeditationEntry[] = [];
    try {
      while (rows.goToNextRow()) {
        const e = readEntry(rows.getString(0));
        if (e) entries.push(e);
      }
    } finally { rows.close(); }
    return entries;
  }
}
