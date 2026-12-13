import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';
import { harmonyFile } from './harmony-source.mjs';

const {
  PENDING_DECISION_PREFIX,
  isDecisionCardLanguage,
  isPendingDecisionPlan,
  parseDecisionCard,
  formatDecisionReply,
  formatDecisionFollowUpPrompt,
  buildPendingTaskFollowUpPrompt,
} = await import('../harmony/entry/src/main/ets/DecisionCards.ets');
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');

test('isDecisionCardLanguage recognizes pigo-decisions and pigo-choices case-insensitively', () => {
  assert.equal(isDecisionCardLanguage('pigo-decisions'), true);
  assert.equal(isDecisionCardLanguage('PIGO-CHOICES'), true);
  assert.equal(isDecisionCardLanguage('pigo-tasks'), false);
  assert.equal(isDecisionCardLanguage('json'), false);
});

test('parseDecisionCard normalizes items, option keys, preferred, and fallback aliases', () => {
  const raw = JSON.stringify({
    title: '发版方案决策',
    items: [
      {
        id: 'sync-fix',
        topic: '修复多端同步掉线',
        context: '偶发重连丢消息',
        preferred: 'a',
        thinking: '先稳住现网，避免大改引入回归。',
        assumptions: '假设现网掉线主要由并发刷新竞态引起；若抓包显示服务端主动断开则改选 B。',
        firstStep: '今天先加并发锁并在测试环境压测 100 次重连。',
        options: [
          { key: 'a', label: '增量加锁', summary: '补并发锁', pros: '2天上线', cons: '留兼容代码', whyNot: '' },
          { label: '重写鉴权', summary: '新握手协议', reason: '架构干净', risk: '2周工期', whyNot: '当前排期不允许 2 周改造' },
        ],
      },
      {
        topic: '无效项无选项',
        options: [],
      },
    ],
  });
  const card = parseDecisionCard(raw);
  assert.ok(card);
  assert.equal(card.title, '发版方案决策');
  assert.equal(card.items.length, 1);
  assert.equal(card.items[0].preferred, 'A');
  assert.equal(card.items[0].options.length, 2);
  assert.equal(card.items[0].options[0].key, 'A');
  assert.equal(card.items[0].options[0].reason, '2天上线');
  assert.equal(card.items[0].options[0].tradeoff, '留兼容代码');
  assert.equal(card.items[0].options[1].key, 'B');
  assert.equal(card.items[0].options[1].tradeoff, '2周工期');
  assert.equal(card.items[0].options[1].whyNot, '当前排期不允许 2 周改造');
  assert.match(card.items[0].assumptions, /服务端主动断开/);
  assert.match(card.items[0].firstStep, /压测 100 次/);
});

test('parseDecisionCard returns undefined for malformed or empty JSON', () => {
  assert.equal(parseDecisionCard('{not json'), undefined);
  assert.equal(parseDecisionCard('{}'), undefined);
  assert.equal(parseDecisionCard('{"items":[]}'), undefined);
});

test('formatDecisionReply handles mixed decided and deferred items cleanly', () => {
  const card = parseDecisionCard(JSON.stringify({
    title: '待办拍板',
    items: [
      {
        id: '1',
        topic: '登录态同步',
        preferred: 'A',
        options: [
          { key: 'A', label: '增量修补' },
          { key: 'B', label: '重写协议' },
        ],
      },
      {
        id: '2',
        topic: '小组件刷新策略',
        preferred: 'B',
        options: [
          { key: 'A', label: '定时刷新' },
          { key: 'B', label: '推送刷新' },
        ],
      },
    ],
  }));
  assert.ok(card);

  const mixed = formatDecisionReply(card, { '1': 'A' });
  assert.match(mixed, /1\. 登录态同步 → 选 A（增量修补）/);
  assert.match(mixed, /2\. 小组件刷新策略 → 暂缓拍板（先带回看板，AI 推荐 B）/);
  assert.match(mixed, /\[待决策\]/);

  const allDecided = formatDecisionReply(card, { '1': 'A', '2': 'B' });
  assert.match(allDecided, /pigo-tasks/);
  assert.doesNotMatch(allDecided, /暂缓拍板/);
});

test('isPendingDecisionPlan and follow-up prompt builders support board round-trip', () => {
  assert.equal(isPendingDecisionPlan(`${PENDING_DECISION_PREFIX} A(推荐): 增量 / B: 重写`), true);
  assert.equal(isPendingDecisionPlan('【待决策】A vs B'), true);
  assert.equal(isPendingDecisionPlan('明天 18:00 前发版'), false);

  const prompt = buildPendingTaskFollowUpPrompt('登录态同步', 'Q1', '我', '2026-12-03 18:00', '[待决策] A/B');
  assert.match(prompt, /登录态同步/);
  assert.match(prompt, /pigo-decisions/);

  const card = parseDecisionCard(JSON.stringify({
    items: [{ id: '1', topic: '架构选型', options: [{ key: 'A', label: '方案A' }, { key: 'B', label: '方案B' }] }],
  }));
  assert.ok(card);
  const drillDown = formatDecisionFollowUpPrompt(card.items[0]);
  assert.match(drillDown, /架构选型/);
  assert.match(drillDown, /pigo-decisions/);
});

test('ActionTaskController.followUp uses decision-card prompt for pending decision tasks', async () => {
  const laptop = { address: 'http://127.0.0.1:18977', computerId: 'laptop', token: 'a'.repeat(64) };
  const prompts = [];
  const controller = new ActionTaskController({
    computers: () => [laptop],
    residentComputerId: () => 'laptop',
    foregroundComputerId: () => 'laptop',
    workspaceCwd: () => '/work/any',
    currentId: () => 'chat',
    scheduleEndpoint: (c) => c,
    scheduleComputerName: (c) => c.computerId,
    readSetting: () => '',
    saveSetting: async () => {},
    request: async () => ({ tasks: [] }),
    getUIContext: () => ({ getHostContext: () => ({}) }),
    celebrate: () => {},
    openFollowUpSession: async (_c, _cwd, prompt) => { prompts.push(prompt); return true; },
  });

  await controller.followUp({
    id: 't1', title: '同步协议改造', plan: '[待决策] A(推荐): 加锁 / B: 重写',
    owner: '我', quadrant: 'Q1', dueAt: '', remindAt: '', addToCalendar: false,
    calendarEventId: '', calendarSynced: false, status: 'open', sourceSessionId: '',
    cwd: '/work/any', createdAt: 1, updatedAt: 1, completedAt: 0,
    computerId: 'laptop', computerName: 'laptop',
  });
  await controller.followUp({
    id: 't2', title: '发周报', plan: '周五前发出',
    owner: '我', quadrant: 'Q2', dueAt: '', remindAt: '', addToCalendar: false,
    calendarEventId: '', calendarSynced: false, status: 'open', sourceSessionId: '',
    cwd: '/work/any', createdAt: 1, updatedAt: 1, completedAt: 0,
    computerId: 'laptop', computerName: 'laptop',
  });

  assert.equal(prompts.length, 2);
  assert.match(prompts[0], /pigo-decisions/);
  assert.doesNotMatch(prompts[1], /pigo-decisions/);
});

test('system decision card wiring is workspace-independent across quick actions, chat, and board', () => {
  const quickActions = harmonyFile('model/QuickActionController.ets');
  const chat = harmonyFile('ChatContent.ets');
  const consolePage = harmonyFile('components/TakeoverConsolePage.ets');
  const board = harmonyFile('components/ActionBoardView.ets');

  assert.match(quickActions, /DECISION_CARD_FORMAT_GUIDE/);
  assert.match(chat, /isDecisionCardLanguage/);
  assert.match(chat, /inlineDecisionCard/);
  assert.match(chat, /decisionSummaryCard/);
  assert.match(consolePage, /DecisionOverlay/);
  assert.match(board, /isPendingDecisionPlan/);
});

