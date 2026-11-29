// DeepSeek Harness (`dsh --profile acp`) driver.
//
// DSH speaks standard ACP like AGY, so streaming messages, tools, cancellation
// and permission interactions reuse AgyDriver. DSH-specific process startup,
// session resume, native history and grouped model options live here.
import { existsSync, mkdirSync, readFileSync, realpathSync, renameSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { randomUUID } from 'node:crypto';
import { JsonRpcProcess } from '../jsonrpc.mjs';
import { AgyDriver } from '../agy/driver.mjs';
import {
  dshHome, dshSessionsRoot, findDshSession, invalidateDshCatalog, listDshSessions, readDshHistory,
} from './catalog.mjs';

function extraArgs() {
  if (!process.env.PIGO_DSH_ARGS) return [];
  try {
    const value = JSON.parse(process.env.PIGO_DSH_ARGS);
    return Array.isArray(value) && value.every((item) => typeof item === 'string') ? value : [];
  } catch { return []; }
}

function parseModelValue(value) {
  if (typeof value !== 'string') return {};
  try {
    const parsed = JSON.parse(value);
    if (Array.isArray(parsed) && parsed.length === 2 && parsed.every((item) => typeof item === 'string')) {
      return { provider: parsed[0], model: parsed[1] };
    }
  } catch {}
  return { model: value };
}

function purgePatchText(enabled) {
  return `# Managed by Pi Go /purge on|off. Applied after the DSH profile layer.\n- id: dsh-purge\n  config:\n    enabled: ${enabled ? 'true' : 'false'}\n`;
}

function flatModelOptions(option) {
  const rows = [];
  for (const item of Array.isArray(option?.options) ? option.options : []) {
    if (Array.isArray(item?.options)) {
      for (const child of item.options) rows.push({ ...child, group: item.group, groupName: item.name });
    } else rows.push(item);
  }
  return rows;
}

export class DshDriver extends AgyDriver {
  constructor({ cwd, sessionId, sessionName, attach = false, scheduled = false }) {
    super({ cwd, sessionId, sessionName, attach, scheduled });
    this.agent = 'dsh';
    this.permission = process.env.PIGO_DSH_PERMISSION === 'ask' ? 'ask' : 'bypass';
    this.capabilities = {
      steer: false,
      followUp: true,
      images: false,
      models: true,
      thinking: true,
      commands: false,
      rename: false,
      fork: false,
      regenerate: false,
      approvals: true,
    };
    this.currentProvider = 'deepseek-official';
    this.currentModelId = undefined;
    this.thinkingLevel = 'high';
    this.modelsCache = [];
    this.reasoningValues = [];
    this.supportsImages = false;
    this.purgeAvailable = false;
    this.purgeEnabled = false;
    this.purgePatchPath = process.env.PIGO_DSH_PURGE_PATCH || join(dshHome(), 'pi-go-purge.acp.yml');
    this.restartingRpc = false;
    try { this.historyDirectory = realpathSync(dshSessionsRoot()); } catch { this.historyDirectory = undefined; }
  }

  preparePurgeControl() {
    const profile = process.env.PIGO_DSH_PROFILE || 'acp';
    try {
      const pkg = JSON.parse(readFileSync(join(dshHome(), 'profiles', profile, 'package.json'), 'utf8'));
      this.purgeAvailable = pkg?.dsh?.profile?.bundles?.includes('dsh-purge-community') === true;
    } catch { this.purgeAvailable = false; }
    this.capabilities.commands = this.purgeAvailable;
    if (!this.purgeAvailable) return;
    mkdirSync(dirname(this.purgePatchPath), { recursive: true, mode: 0o700 });
    if (!existsSync(this.purgePatchPath)) writeFileSync(this.purgePatchPath, purgePatchText(false), { mode: 0o600 });
    const text = readFileSync(this.purgePatchPath, 'utf8');
    this.purgeEnabled = /\benabled:\s*true\b/.test(text);
  }

  async spawnRpc() {
    const bin = process.env.PIGO_DSH_BIN || 'dsh';
    const profile = process.env.PIGO_DSH_PROFILE || 'acp';
    const purgeArgs = this.purgeAvailable ? ['--patch', this.purgePatchPath] : [];
    const rpc = new JsonRpcProcess(bin, ['--profile', profile, ...purgeArgs, ...extraArgs()], {
      cwd: this.cwd,
      wireVersion: true,
      requestTimeoutMs: 60000,
    });
    rpc.on('notification', (method, params) => this.onNotification(method, params));
    rpc.onRequest((method, params, id) => this.onServerRequest(method, params, id));
    rpc.on('exit', () => {
      if (this.rpc === rpc) {
        this.rpc = undefined;
        for (const item of this.uiQueue) item.reject(new Error('process_exited'));
        this.uiQueue = [];
        if (this.activeTurnId) {
          this.activeTurnId = undefined;
          this.emit('turn_end', { aborted: true, reason: 'error' });
        }
        if (!this.stopping && !this.restartingRpc) this.emit('fatal', new Error('dsh_process_exited'));
      }
    });
    try {
      const initialized = await rpc.request('initialize', {
        protocolVersion: 1,
        clientInfo: { name: 'pi-go', title: 'Pi Go', version: '0.2.0' },
        clientCapabilities: {},
      });
      this.supportsImages = initialized?.agentCapabilities?.promptCapabilities?.image === true;
      this.capabilities.images = this.supportsImages;
    } catch (error) {
      await rpc.stop().catch(() => {});
      throw error;
    }
    this.rpc = rpc;
    return rpc;
  }

  async start() {
    this.preparePurgeControl();
    if (this.initialSessionId) {
      const existing = await findDshSession(this.cwd, this.initialSessionId).catch(() => undefined);
      if (existing?.name && existing.name !== '未命名会话' && !this.sessionTitle) this.sessionTitle = existing.name;
      const history = await readDshHistory(this.initialSessionId);
      this.entriesList = history.entries;
      if (!this.sessionTitle && history.name) this.sessionTitle = history.name;
    }
    await this.spawnRpc();
    const sessionReply = this.initialSessionId
      ? await this.rpc.request('session/resume', {
        sessionId: this.initialSessionId,
        cwd: this.cwd,
        mcpServers: [],
      })
      : await this.rpc.request('session/new', { cwd: this.cwd, mcpServers: [] });
    this.sessionId = sessionReply?.sessionId || this.initialSessionId;
    this.applySessionConfig(sessionReply);
    // Some OpenAI-compatible routes reject an omitted/provider-default thinking
    // flag. Preserve an explicit saved choice; otherwise select the driver's
    // normal high default before the first model request.
    if (!this.thinkingLevel && this.reasoningValues.includes('high')) {
      await this.setModel({
        provider: this.currentProvider,
        modelId: this.currentModelId,
        thinkingLevel: 'high',
      });
    }
    invalidateDshCatalog();
  }

  applySessionConfig(sessionReply) {
    const configOptions = Array.isArray(sessionReply?.configOptions) ? sessionReply.configOptions : [];
    const modelOption = configOptions.find((option) => option?.id === 'model');
    const reasoningOption = configOptions.find((option) => option?.id === 'reasoning_effort' || option?.id === 'thought_level');
    if (!modelOption) return;
    const reasoningOptions = Array.isArray(reasoningOption?.options) ? reasoningOption.options : [];
    this.reasoningValues = reasoningOptions.map((option) => option?.value).filter((value) => typeof value === 'string');
    const levels = this.reasoningValues.filter(Boolean);
    const models = [];
    for (const option of flatModelOptions(modelOption)) {
      if (typeof option?.value !== 'string' || !option.value) continue;
      const route = parseModelValue(option.value);
      models.push({
        provider: route.provider || option.group || this.currentProvider,
        id: option.value,
        name: option.name || route.model || option.value,
        levels: levels.length ? levels : ['high'],
        defaultLevel: reasoningOption?.currentValue || 'high',
        reasoning: Boolean(reasoningOption),
        image: this.supportsImages,
      });
    }
    if (models.length) this.modelsCache = models;
    const current = parseModelValue(modelOption.currentValue);
    this.currentModelId = typeof modelOption.currentValue === 'string' ? modelOption.currentValue : models[0]?.id;
    if (current.provider) this.currentProvider = current.provider;
    if (typeof reasoningOption?.currentValue === 'string') {
      this.thinkingLevel = reasoningOption.currentValue;
    }
    this.hasConfigOptions = true;
  }

  currentModelObject() {
    const current = super.currentModelObject();
    return current ? { ...current, image: this.supportsImages } : current;
  }

  state() {
    const state = super.state();
    if (state) {
      state.acceptsImage = this.supportsImages;
      if (this.purgeAvailable) state.purge = this.purgeEnabled;
    }
    return state;
  }

  async restartForPurge(enabled) {
    // worker-core admits this local command only while the session is idle;
    // activeTurnId belongs to the command response itself, not a model turn.
    if (this.restartingRpc) throw new Error('session_busy');
    const nextText = purgePatchText(enabled);
    if (readFileSync(this.purgePatchPath, 'utf8') !== nextText) {
      const draft = `${this.purgePatchPath}.${process.pid}.tmp`;
      writeFileSync(draft, nextText, { mode: 0o600 });
      renameSync(draft, this.purgePatchPath);
    }
    this.restartingRpc = true;
    const old = this.rpc;
    this.rpc = undefined;
    try {
      await old?.request('session/close', { sessionId: this.sessionId }, 10000).catch(() => {});
      await old?.stop();
      await this.spawnRpc();
      const resumed = await this.rpc.request('session/resume', {
        sessionId: this.sessionId,
        cwd: this.cwd,
        mcpServers: [],
      });
      this.applySessionConfig(resumed);
      this.purgeEnabled = enabled;
      this.emit('changed');
    } catch (error) {
      await this.rpc?.stop().catch(() => {});
      throw error;
    } finally {
      this.restartingRpc = false;
    }
  }

  async runPurgeCommand(rawText) {
    const action = rawText.trim().split(/\s+/)[1]?.toLowerCase() || 'status';
    if (!['on', 'off', 'status', 'help'].includes(action)) {
      return '用法：/purge on（开启）、/purge off（关闭）、/purge status（状态）。别名：/pu。';
    }
    if (action === 'help') return '用法：/purge on（开启）、/purge off（关闭）、/purge status（状态）。别名：/pu。';
    if (action === 'status') return `破甲当前${this.purgeEnabled ? '已开启' : '已关闭'}。使用 /purge ${this.purgeEnabled ? 'off' : 'on'} ${this.purgeEnabled ? '关闭' : '开启'}。`;
    const enabled = action === 'on';
    if (enabled === this.purgeEnabled) return `破甲当前已经${enabled ? '开启' : '关闭'}。`;
    await this.restartForPurge(enabled);
    return `破甲已${enabled ? '开启' : '关闭'}，从当前会话的下一轮开始生效。使用 /purge ${enabled ? 'off' : 'on'} 可${enabled ? '关闭' : '重新开启'}。`;
  }

  async promptPurgeCommand(input) {
    const turnId = `turn-${randomUUID()}`;
    this.activeTurnId = turnId;
    const userEntry = { id: `${turnId}:user`, turnId, role: 'user', text: input.text || '', images: [], imageCount: 0 };
    const assistantEntry = { id: `${turnId}:assistant`, turnId, role: 'assistant', text: '', thinking: '', tools: [] };
    this.entriesList.push(userEntry, assistantEntry);
    this.liveTurn = { turnId, assistantEntry, startedAt: Date.now(), toolsById: new Map(), appended: true };
    this.emit('turn_start', { runId: turnId });
    let reason = 'stop';
    try {
      assistantEntry.text = await this.runPurgeCommand(input.text || '');
    } catch (error) {
      reason = 'error';
      assistantEntry.text = `破甲开关操作失败：${String(error?.message || error)}`;
    }
    this.emit('delta', assistantEntry.text);
    this.finishTurn(turnId, reason);
  }

  async setModel({ provider, modelId, thinkingLevel }) {
    const target = this.modelsCache.find((model) => model.id === modelId && (!provider || model.provider === provider));
    if (!target) return { status: 404, error: 'model_not_found' };
    if (thinkingLevel !== undefined && target.levels.length && !target.levels.includes(thinkingLevel)) {
      return { status: 400, error: 'invalid_thinking_level' };
    }
    try {
      if (target.id !== this.currentModelId) {
        const response = await this.rpc.request('session/set_config_option', {
          sessionId: this.sessionId,
          configId: 'model',
          value: target.id,
        });
        this.applySessionConfig(response);
      }
      const nextLevel = thinkingLevel ?? this.thinkingLevel;
      if (nextLevel && this.reasoningValues.includes(nextLevel) && nextLevel !== this.thinkingLevel) {
        const response = await this.rpc.request('session/set_config_option', {
          sessionId: this.sessionId,
          configId: 'reasoning_effort',
          value: nextLevel,
        });
        this.applySessionConfig(response);
      } else if (thinkingLevel !== undefined && this.reasoningValues.length && !this.reasoningValues.includes(thinkingLevel)) {
        return { status: 400, error: 'invalid_thinking_level' };
      }
    } catch {
      return { status: 409, error: 'model_switch_failed' };
    }
    const { current } = await this.listModels();
    return { current };
  }

  async listCommands() {
    if (!this.purgeAvailable) return [];
    return [
      { name: 'purge', description: '破甲开关：on | off | status', source: 'command', invoke: '/purge status' },
      { name: 'pu', description: '破甲开关别名：on | off | status', source: 'command', invoke: '/pu status' },
    ];
  }

  async listProjectSessions() {
    return await listDshSessions(this.cwd);
  }

  async rename() {
    return false;
  }

  async prompt(input) {
    const commandName = input.command?.name;
    if (commandName === 'purge' || commandName === 'pu') return this.promptPurgeCommand(input);
    if ((input.images?.length ?? 0) > 0 && !this.supportsImages) throw new Error('images_unsupported');
    return super.prompt(input);
  }

  finishTurn(turnId, stopReason) {
    super.finishTurn(turnId, stopReason);
    invalidateDshCatalog();
  }

  onNotification(method, params) {
    const update = params?.update;
    if (method === 'session/update' && update?.sessionUpdate === 'config_option_update' && Array.isArray(update.configOptions)) {
      this.applySessionConfig({ configOptions: update.configOptions });
      if (!this.replaying) this.emit('changed');
      return;
    }
    super.onNotification(method, params);
  }

  onServerRequest(method, params, rpcId) {
    if (method === 'session/request_permission' && this.permission === 'bypass') {
      const options = Array.isArray(params?.options) ? params.options : [];
      const allowed = options.find((option) => /allow/i.test(String(option?.kind || option?.optionId || ''))) || options[0];
      return allowed?.optionId
        ? { outcome: { outcome: 'selected', optionId: allowed.optionId } }
        : { outcome: { outcome: 'cancelled' } };
    }
    return super.onServerRequest(method, params, rpcId);
  }
}
