import { execFile } from 'node:child_process';
import { constants, createHash, createPrivateKey, randomBytes, sign } from 'node:crypto';
import { lstatSync, mkdirSync, readFileSync, readdirSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { stateDirectory } from './session-metadata.mjs';

const validId = /^[a-f0-9]{64}$/;
const validToken = /^[\w+/=.-]{32,512}$/;
const retention = 24 * 60 * 60 * 1000;
const recent = 60 * 60 * 1000;
const subscriptionLimit = 64 * 1024;

function readPrivate(path, limit) {
  try {
    const info = lstatSync(path);
    if (info.isFile() && info.uid === process.getuid() && !(info.mode & 0o077) && info.size <= limit) {
      return JSON.parse(readFileSync(path, 'utf8'));
    }
  } catch {}
}

function writePrivate(path, value) {
  const temporary = `${path}.${randomBytes(6).toString('hex')}`;
  try {
    writeFileSync(temporary, JSON.stringify(value), { flag: 'wx', mode: 0o600 });
    renameSync(temporary, path);
  } finally { try { unlinkSync(temporary); } catch {} }
}

const hash = (value) => createHash('sha256').update(value).digest('hex');
const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');

export function loadPushAccount() {
  const account = readPrivate(process.env.PIGO_PUSH_ACCOUNT_FILE ?? join(stateDirectory(), 'push-service-account.json'), 20 * 1024);
  if (!account || !/^\d{5,32}$/.test(account.project_id) || !account.key_id ||
      !account.sub_account || !account.private_key) return;
  try {
    return { project: account.project_id, keyId: account.key_id, issuer: account.sub_account,
      privateKey: createPrivateKey(account.private_key), test: account.testMessage === true };
  } catch {}
}

export function loadFeishuRelay() {
  const relay = readPrivate(process.env.PIGO_FEISHU_RELAY_FILE ?? join(stateDirectory(), 'feishu-relay.json'), 4096);
  if (!relay || relay.enabled === false || typeof relay.sshTarget !== 'string' ||
      !/^[A-Za-z0-9][A-Za-z0-9.@:_-]{0,254}$/.test(relay.sshTarget) ||
      typeof relay.profile !== 'string' || !/^[a-z0-9][a-z0-9-]{0,63}$/.test(relay.profile) ||
      typeof relay.target !== 'string' || !/^feishu:[A-Za-z0-9_-]{2,128}$/.test(relay.target)) return;
  const { sources } = relay;
  if (sources !== undefined && (!Array.isArray(sources) || !sources.every((source) =>
    typeof source === 'string' && source.length > 0 && source.length <= 64 && source.trim() === source))) return;
  return { sshTarget: relay.sshTarget, profile: relay.profile, target: relay.target,
    sources,
    since: Number.isSafeInteger(relay.since) && relay.since >= 0 ? relay.since : 0 };
}

function sendFeishu(relay, text) {
  const local = relay.sshTarget === 'local';
  const remote = `HERMES_HOME="$HOME/.hermes/profiles/${relay.profile}" ` +
    `"$HOME/.local/bin/hermes" send --to "${relay.target}" --file - --json`;
  const command = local ? join(homedir(), '.local/bin/hermes') : 'ssh';
  const args = local ? ['send', '--to', relay.target, '--file', '-', '--json'] :
    ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '--', relay.sshTarget, remote];
  const options = local ? {
    timeout: 15_000,
    env: { ...process.env, HERMES_HOME: join(homedir(), '.hermes/profiles', relay.profile) }
  } : { timeout: 15_000 };
  return new Promise((resolve, reject) => {
    const child = execFile(command, args, options, (error, stdout) => {
      if (error) return reject(error);
      try {
        const result = JSON.parse(stdout);
        if (result.success === true && !result.skipped && !result.error) return resolve();
      } catch {}
      reject(new Error('Hermes did not confirm delivery'));
    });
    child.stdin.on('error', reject);
    // Hermes interprets MEDIA: tags as local file attachments.
    child.stdin.end(text.replaceAll('MEDIA:', 'MEDIA：'));
  });
}

function authorization(account) {
  const now = Math.floor(Date.now() / 1000);
  const header = encode({ alg: 'PS256', typ: 'JWT', kid: account.keyId });
  const claims = encode({ aud: 'https://oauth-login.cloud.huawei.com/oauth2/v3/token',
    iss: account.issuer, iat: now, exp: now + 3600 });
  const payload = `${header}.${claims}`;
  const signature = sign('sha256', Buffer.from(payload), { key: account.privateKey,
    padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: constants.RSA_PSS_SALTLEN_DIGEST });
  return `Bearer ${payload}.${signature.toString('base64url')}`;
}

function clipPushText(value, limit) {
  if (typeof value !== 'string') return '';
  const chars = Array.from(value.replace(/\s+/g, ' ').trim());
  return chars.length > limit ? `${chars.slice(0, limit - 1).join('')}…` : chars.join('');
}

function pushText(event) {
  if (event.feedCard === true) {
    const rawTitle = clipPushText(event.title, 36) || 'Pi Go 动态';
    const title = event.priority === 'urgent' && !rawTitle.startsWith('【紧急】')
      ? clipPushText(`【紧急】${rawTitle}`, 40)
      : rawTitle;
    const body = clipPushText(event.summary || event.body, 100) || rawTitle;
    return { title, body };
  }
  const status = { completed: '任务已完成', failed: '任务运行失败', stopped: '任务已停止', waiting: '任务等待你的处理', alert: '收到一条工作区提醒' };
  const isAlert = event.status === 'alert';
  const title = isAlert ? (clipPushText(event.title, 40) || 'Pi Go 提醒') : 'Pi Go';
  const body = isAlert
    ? (clipPushText(event.body, 100) || (event.source ? `${clipPushText(event.source, 24)} 提醒` : status.alert))
    : status[event.status];
  return { title, body };
}

export function pushMessage(event, subscription, test) {
  const { title, body } = pushText(event);
  if (event.feedCard === true) {
    const category = event.priority === 'urgent' ? 'IM' : 'WORK';
    const ttl = event.priority === 'live_view' ? 1800 : 3600;
    return {
      payload: {
        notification: {
          category,
          title,
          body,
          foregroundShow: true,
          appMessageId: hash(event.id).slice(0, 32),
          clickAction: {
            actionType: 0,
            data: {
              pigoPushDevice: subscription.device,
              pigoPushEvent: event.id,
              pigoPushCard: event.cardId || event.id,
              pigoPushChannel: event.channel || 'system',
              pigoPushPriority: event.priority || 'normal',
              pigoPushSession: event.sessionId || '',
              pigoPushPending: ''
            }
          }
        }
      },
      target: { token: [subscription.token] },
      pushOptions: { ttl, ...(test ? { testMessage: true } : {}) }
    };
  }
  return {
    payload: { notification: { category: 'WORK', title, body, foregroundShow: true,
      appMessageId: hash(event.id).slice(0, 32),
      clickAction: { actionType: 0, data: { pigoPushDevice: subscription.device, pigoPushEvent: event.id,
        pigoPushSession: event.sessionId || '', pigoPushPending: event.status === 'waiting' ? event.pendingId : '' } } } },
    target: { token: [subscription.token] },
    pushOptions: { ttl: event.status === 'waiting' ? 120 : 3600, ...(test ? { testMessage: true } : {}) }
  };
}

function feishuText(event) {
  if (event.feedCard === true) {
    const title = event.priority === 'urgent' && !String(event.title || '').startsWith('【紧急】')
      ? `【紧急】${event.title}` : (event.title || 'Pi Go 动态');
    const body = typeof event.summary === 'string' && event.summary.trim()
      ? event.summary.trim() : (typeof event.body === 'string' ? event.body.trim() : '');
    return { title, body };
  }
  if (event.scheduled) {
    const title = typeof event.name === 'string' && event.name.trim() ? event.name.trim() : '定时任务';
    const summary = typeof event.summary === 'string' ? event.summary.trim() : '';
    return { title, body: summary || pushText(event).body };
  }
  if (event.status === 'alert') {
    const { title, body } = pushText(event);
    return { title, body: event.body?.trim() || body };
  }
  return pushText(event);
}

export class RunPush {
  constructor(pairingPath, options = {}) {
    this.account = options.account ?? loadPushAccount();
    this.relay = options.relay ?? loadFeishuRelay();
    this.feishuSend = options.feishuSend ?? sendFeishu;
    this.feishuLastError = '';
    this.fetch = options.fetch ?? globalThis.fetch;
    this.now = options.now ?? Date.now;
    this.path = pairingPath + '.push';
    this.marks = join(stateDirectory(), 'push-delivery');
    this.lastPrune = 0;
    this.lastError = '';
  }

  subscription(bearer) {
    const row = bearer && readPrivate(this.path, subscriptionLimit);
    if (row?.bearer === bearer && row && validToken.test(row.token) && validId.test(row.device)) return row;
  }

  register(bearer, input) {
    if (!input || typeof input.enabled !== 'boolean') return [400, { error: 'invalid_push_registration' }];
    if (!input.enabled) {
      this.lastError = '';
      if (this.subscription(bearer)) this.clear();
      return [200, { pushAvailable: Boolean(this.account) }];
    }
    if (typeof input.token !== 'string' || !validToken.test(input.token) ||
        typeof input.device !== 'string' || !validId.test(input.device)) return [400, { error: 'invalid_push_registration' }];
    if (input.mutedSources !== undefined && (!Array.isArray(input.mutedSources) ||
        !input.mutedSources.every((source) => typeof source === 'string' && source.length > 0 && source.length <= 64))) {
      return [400, { error: 'invalid_push_registration' }];
    }
    if (!this.account) return [200, { pushAvailable: false }];
    const old = this.subscription(bearer);
    const sameDevice = old?.token === input.token && old.device === input.device;
    const mutedSources = input.mutedSources === undefined ? (sameDevice ? old.mutedSources ?? [] : []) :
      [...new Set(input.mutedSources)].sort();
    if (!sameDevice || JSON.stringify(old.mutedSources ?? []) !== JSON.stringify(mutedSources)) {
      const record = { token: input.token, device: input.device, bearer,
        since: sameDevice ? old.since : this.now(), mutedSources };
      if (Buffer.byteLength(JSON.stringify(record)) > subscriptionLimit) return [400, { error: 'invalid_push_registration' }];
      this.lastError = '';
      writePrivate(this.path, record);
    }
    return [200, { pushAvailable: true }];
  }

  clear() {
    try { unlinkSync(this.path); } catch (error) { if (error.code !== 'ENOENT') throw error; }
  }

  async deliver(events, bearer, stillPaired) {
    if (!this.account || this.sending) return;
    const subscription = this.subscription(bearer);
    if (!subscription) return;
    this.sending = true;
    try {
      mkdirSync(this.marks, { mode: 0o700, recursive: true });
      const mode = lstatSync(this.marks);
      if (!mode.isDirectory() || mode.uid !== process.getuid() || mode.mode & 0o077) return;
      this.prune();
      const now = this.now();
      for (const event of events.filter((row) => row.priority !== 'silent' && row.finishedAt >= Math.max(subscription.since, now - recent))) {
        const current = this.subscription(bearer);
        if (!stillPaired() || current?.device !== subscription.device || current.token !== subscription.token) break;
        if (event.status === 'alert' && current.mutedSources?.includes(event.source?.trim() || 'local')) continue;
        if (event.feedCard === true && current.mutedSources?.some((muted) => muted === event.channel || event.tags?.includes(muted))) continue;
        await this.deliverOne(event, subscription);
      }
    } finally { this.sending = false; }
  }

  async deliverOne(event, subscription) {
    const path = join(this.marks, hash(JSON.stringify([subscription.token, event.id])) + '.json');
    const lock = path + '.lock';
    if (readPrivate(path, 128)?.delivered === true) return;
    try {
      writeFileSync(lock, '', { flag: 'wx', mode: 0o600 });
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      try { if (this.now() - lstatSync(lock).mtimeMs > 30_000) unlinkSync(lock); } catch {}
      return;
    }
    try {
      if (readPrivate(path, 128)?.delivered === true) return;
      const response = await this.fetch(`https://push-api.cloud.huawei.com/v3/${this.account.project}/messages:send`, {
        method: 'POST', signal: AbortSignal.timeout(5000),
        headers: { Authorization: authorization(this.account), 'Content-Type': 'application/json', 'push-type': '0' },
        body: JSON.stringify(pushMessage(event, subscription, this.account.test))
      });
      const outcome = await response.json().catch(() => ({}));
      if (response.ok && outcome?.code === '80000000') {
        this.lastError = '';
        writePrivate(path, { delivered: true });
      } else {
        const code = typeof outcome?.code === 'string' && outcome.code ? outcome.code : `http_${response.status}`;
        const detail = typeof outcome?.msg === 'string' && outcome.msg ? `: ${outcome.msg}` : '';
        this.lastError = `${code}${detail}`.slice(0, 120);
        console.warn(`[PiGoPush] send failed: status=${response.status} code=${code}${detail}`);
      }
    } catch (error) {
      this.lastError = error?.name === 'TimeoutError' ? 'timeout' : 'network_error';
      console.warn(`[PiGoPush] send error: ${error?.message ?? 'unknown'}`);
    }
    finally { try { unlinkSync(lock); } catch {} }
  }

  async deliverFeishu(events, bearer, stillPaired) {
    if (!this.relay || this.feishuSending) return;
    this.feishuSending = true;
    try {
      mkdirSync(this.marks, { mode: 0o700, recursive: true });
      const mode = lstatSync(this.marks);
      if (!mode.isDirectory() || mode.uid !== process.getuid() || mode.mode & 0o077) return;
      this.prune();
      const now = this.now();
      const since = Math.max(this.relay.since, now - recent);
      for (const event of events.filter((row) => row.priority !== 'silent' && row.finishedAt >= since)) {
        if (!stillPaired()) break;
        const source = event.source?.trim() || 'local';
        if (this.relay.sources) {
          const matchesLegacyAlert = event.status === 'alert' && this.relay.sources.includes(source);
          const matchesFeedCard = event.feedCard === true && (
            this.relay.sources.includes(event.channel) ||
            (Array.isArray(event.tags) && event.tags.some((tag) => this.relay.sources.includes(tag)))
          );
          if (!matchesLegacyAlert && !matchesFeedCard) continue;
        }
        const subscription = this.subscription(bearer);
        if (event.status === 'alert' && subscription?.mutedSources?.includes(source)) continue;
        if (event.feedCard === true && subscription?.mutedSources?.some((muted) => muted === event.channel || event.tags?.includes(muted))) continue;
        const path = join(this.marks, hash(JSON.stringify(['feishu', this.relay.sshTarget, this.relay.profile, this.relay.target, event.id])) + '.json');
        const lock = path + '.lock';
        if (readPrivate(path, 128)?.delivered === true) continue;
        try {
          writeFileSync(lock, '', { flag: 'wx', mode: 0o600 });
        } catch (error) {
          if (error.code !== 'EEXIST') throw error;
          try { if (this.now() - lstatSync(lock).mtimeMs > 30_000) unlinkSync(lock); } catch {}
          continue;
        }
        try {
          if (readPrivate(path, 128)?.delivered === true) continue;
          const { title, body } = feishuText(event);
          await this.feishuSend(this.relay, [title, body].filter(Boolean).join('\n'));
          this.feishuLastError = '';
          writePrivate(path, { delivered: true });
        } catch (error) {
          this.feishuLastError = error?.killed ? 'timeout' : 'relay_error';
          console.warn(`[PiGoPush] Feishu relay error: ${this.feishuLastError}`);
        } finally { try { unlinkSync(lock); } catch {} }
      }
    } finally { this.feishuSending = false; }
  }

  prune() {
    if (this.now() - this.lastPrune < recent) return;
    this.lastPrune = this.now();
    for (const file of readdirSync(this.marks)) {
      if (!/^[a-f0-9]{64}\.json(?:\.lock)?$/.test(file)) continue;
      const path = join(this.marks, file);
      try { if (this.now() - lstatSync(path).mtimeMs > retention) unlinkSync(path); } catch {}
    }
  }
}
