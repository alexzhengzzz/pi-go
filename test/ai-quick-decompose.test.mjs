import './harmony-modules.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
const { ActionTaskController } = await import('../harmony/entry/src/main/ets/model/ActionTaskController.ets');
const { aiQuickChat, aiQuickErrorText, AI_QUICK_BASE_URL, AI_QUICK_API_KEY, AI_QUICK_MODEL } =
  await import('../harmony/entry/src/main/ets/model/AiQuickClient.ets');
const { AI_TASK_DECOMPOSE_PROMPT, TASK_DRAFT_FORMAT_GUIDE, aiTaskDecomposeSystemPrompt, findTaskDraftBlock } =
  await import('../harmony/entry/src/main/ets/ActionTasks.ets');

const laptop = { address: 'http://127.0.0.1:18977', computerId: 'laptop', token: 'a'.repeat(64) };
const cwd = '/same-workspace';

function controller(settings = new Map()) {
  return new ActionTaskController({
    computers: () => [laptop],
    residentComputerId: () => 'laptop',
    foregroundComputerId: () => 'laptop',
    workspaceCwd: () => cwd,
    currentId: () => 'chat',
    scheduleEndpoint: (computer) => computer,
    scheduleComputerName: (computer) => computer.computerId,
    readSetting: (key) => settings.get(key) ?? '',
    saveSetting: async (key, value) => { settings.set(key, value); },
    request: async () => ({ tasks: [] }),
    getUIContext: () => ({ getHostContext: () => ({}) }),
    celebrate: () => {},
    openFollowUpSession: async () => true,
  });
}

const chatReply = (content) => JSON.stringify({ choices: [{ message: { role: 'assistant', content } }] });
const taskBlock = (items) => '```pigo-tasks\n' + JSON.stringify({ title: '上线准备', items }) + '\n```';
const sampleItems = [
  { title: '修改上线文案', plan: '整理三个入口的文案并替换', owner: '我', quadrant: 'Q1', dueAt: '', remindAt: '', addToCalendar: false },
  { title: '找设计确认海报', plan: '', owner: '设计', quadrant: 'Q2', dueAt: '2026-12-04 18:00', remindAt: '', addToCalendar: true },
];

test('aiQuickChat posts to the OpenAI-compatible endpoint with bearer auth', async (context) => {
  const calls = [];
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request(url, opts) {
        calls.push({ url, opts });
        return { responseCode: 200, result: chatReply('  hello world  ') };
      },
      destroy() {}
    })
  };
  const text = await aiQuickChat('你是助手', '拆这句话');
  assert.equal(text, 'hello world');
  const [{ url, opts }] = calls;
  assert.equal(url, `${AI_QUICK_BASE_URL}/chat/completions`);
  assert.equal(opts.method, 'POST');
  assert.equal(opts.header.Authorization, `Bearer ${AI_QUICK_API_KEY}`);
  const body = JSON.parse(opts.extraData);
  assert.equal(body.model, AI_QUICK_MODEL);
  assert.equal(body.messages.length, 2);
  assert.equal(body.messages[0].role, 'system');
  assert.equal(body.messages[0].content, '你是助手');
  assert.equal(body.messages[1].role, 'user');
  assert.equal(body.messages[1].content, '拆这句话');
});

test('aiQuickChat maps provider errors to stable machine-readable codes', async (context) => {
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() {
        return { responseCode: 429, result: JSON.stringify({ error: { code: 'limit_requests', message: 'rate limited' } }) };
      },
      destroy() {}
    })
  };
  await assert.rejects(aiQuickChat('sys', 'user'), (error) => error.message === 'ai_quick_rate_limited');
  assert.equal(aiQuickErrorText(new Error('ai_quick_rate_limited')), '触发限流，稍等几秒再试');

  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { return { responseCode: 200, result: 'not json' }; },
      destroy() {}
    })
  };
  await assert.rejects(aiQuickChat('sys', 'user'), (error) => error.message === 'ai_quick_invalid_response');

  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { throw new Error('socket hang up'); },
      destroy() {}
    })
  };
  await assert.rejects(aiQuickChat('sys', 'user'), (error) => error.message === 'ai_quick_network');

  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { return { responseCode: 401, result: JSON.stringify({ error: { code: 'InvalidApiKey', message: 'bad key' } }) }; },
      destroy() {}
    })
  };
  await assert.rejects(aiQuickChat('sys', 'user'), (error) => error.message === 'ai_quick_denied:bad key');
  assert.equal(aiQuickErrorText(new Error('ai_quick_denied:bad key')), 'AI 服务拒绝了请求（bad key）');
});

test('aiQuickChat hard total timeout fires even when the request never settles', async (context) => {
  let destroyed = false;
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      request() { return new Promise(() => {}); },
      destroy() { destroyed = true; }
    })
  };
  await assert.rejects(aiQuickChat('sys', 'user', 60), (error) => error.message === 'ai_quick_timeout');
  assert.equal(destroyed, true);
  assert.equal(aiQuickErrorText(new Error('ai_quick_timeout')), 'AI 响应超时，请重试');
});

test('findTaskDraftBlock extracts fenced pigo-tasks blocks and tolerates unclosed tails', () => {
  const fenced = `先看一下你的目标。\n${taskBlock(sampleItems)}\n以上就是拆解结果。`;
  assert.equal(findTaskDraftBlock(fenced), JSON.stringify({ title: '上线准备', items: sampleItems }));

  const unclosed = `说明文字\n\`\`\`pigo-tasks\n{"items":[{"title":"尾巴"}]}`;
  assert.equal(findTaskDraftBlock(unclosed), '{"items":[{"title":"尾巴"}]}');

  assert.equal(findTaskDraftBlock('```json\n{"items":[]}\n``` 普通代码块'), '');
  assert.equal(findTaskDraftBlock('没有任何代码块的回复'), '');
  assert.equal(findTaskDraftBlock(`\`\`\`\n{"a":1}\n\`\`\`\n${taskBlock(sampleItems)}`), JSON.stringify({ title: '上线准备', items: sampleItems }));
});

test('decomposeDraft appends AI items to the draft after deduplication', async (context) => {
  const calls = [];
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request(url, opts) {
        calls.push({ url, opts });
        return { responseCode: 200, result: chatReply(`好的，拆解如下：\n${taskBlock(sampleItems)}`) };
      },
      destroy() {}
    })
  };
  const store = controller();
  store.openManualDraft(cwd);
  store.state.draftItems = [{
    localId: 'manual-1',
    title: '修改上线文案',
    plan: '',
    owner: '我',
    quadrant: 'Q1',
    dueAt: '',
    remindAt: '',
    addToCalendar: false,
  }];
  store.state.aiSentence = '周五前完成上线准备：改文案、找设计确认海报、跟老板对预算';
  await store.decomposeDraft();

  assert.equal(calls.length, 1);
  const prompt = JSON.parse(calls[0].opts.extraData).messages;
  assert.equal(prompt[0].role, 'system');
  assert.ok(prompt[0].content.includes(TASK_DRAFT_FORMAT_GUIDE));
  const today = new Date();
  const todayText = `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}-${String(today.getDate()).padStart(2, '0')}`;
  assert.ok(prompt[0].content.includes(`当前时间：${todayText}`));
  assert.ok(/（周[日一二三四五六]）/.test(prompt[0].content));
  assert.equal(prompt[1].content, '周五前完成上线准备：改文案、找设计确认海报、跟老板对预算');

  assert.equal(store.state.draftItems.length, 2);
  assert.equal(store.state.draftItems[0].title, '修改上线文案');
  assert.equal(store.state.draftItems[1].title, '找设计确认海报');
  assert.equal(store.state.draftItems[1].owner, '设计');
  assert.ok(store.state.draftItems[1].localId.startsWith('ai-'));
  assert.equal(store.state.aiSentence, '');
  assert.equal(store.state.aiNotice, 'AI 拆出 1 条，点选修改后确认落盘');
  assert.equal(store.state.aiError, '');
  assert.equal(store.state.aiDecomposing, false);
  assert.deepEqual(store.state.ownersList, ['我', '设计']);
});

test('decomposeDraft reports parse failures without touching existing draft items', async (context) => {
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { return { responseCode: 200, result: chatReply('这句话没法拆成待办，建议再想想。') }; },
      destroy() {}
    })
  };
  const store = controller();
  store.openManualDraft(cwd);
  store.addBlankDraftItem();
  store.updateDraftItem(store.state.draftItems[0].localId, (cur) => ({
    localId: cur.localId, title: '手填保留', plan: cur.plan, owner: cur.owner,
    quadrant: cur.quadrant, dueAt: cur.dueAt, remindAt: cur.remindAt, addToCalendar: cur.addToCalendar,
  }));
  store.state.aiSentence = '随便一句话';
  await store.decomposeDraft();
  assert.equal(store.state.aiError, 'AI 返回格式异常，可直接手填或重试');
  assert.equal(store.state.draftItems.length, 1);
  assert.equal(store.state.draftItems[0].title, '手填保留');
  assert.equal(store.state.aiDecomposing, false);

  store.state.aiError = '';
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { return { responseCode: 429, result: JSON.stringify({ error: { code: 'limit_requests' } }) }; },
      destroy() {}
    })
  };
  await store.decomposeDraft();
  assert.equal(store.state.aiError, '触发限流，稍等几秒再试');
  assert.equal(store.state.draftItems.length, 1);
});

test('manual draft starts empty so AI items number from #1', async (context) => {
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { return { responseCode: 200, result: chatReply(taskBlock(sampleItems)) }; },
      destroy() {}
    })
  };
  const store = controller();
  store.openManualDraft(cwd);
  assert.equal(store.state.draftItems.length, 0);
  store.state.aiSentence = '改文案、找设计确认海报';
  await store.decomposeDraft();
  assert.equal(store.state.draftItems.length, 2);
  assert.equal(store.state.draftItems[0].title, '修改上线文案');
  assert.equal(store.state.draftItems[1].title, '找设计确认海报');
});

test('decomposeDraft ignores empty sentences and editing mode', async (context) => {
  const calls = [];
  context.after(() => { delete globalThis.pigoTestHttp; });
  globalThis.pigoTestHttp = {
    createHttp: () => ({
      async request() { calls.push(1); return { responseCode: 200, result: chatReply('') }; },
      destroy() {}
    })
  };
  const store = controller();
  store.openManualDraft(cwd);
  await store.decomposeDraft();
  assert.equal(calls.length, 0);
  assert.equal(store.state.aiError, '请先输入一句话再拆解');

  store.state.aiSentence = '有内容';
  store.openTaskById('missing');
  store.state.editingTaskId = 'fake';
  store.state.draftVisible = true;
  await store.decomposeDraft();
  assert.equal(calls.length, 0);
});

test('AI_TASK_DECOMPOSE_PROMPT embeds the pigo-tasks contract', () => {
  assert.ok(AI_TASK_DECOMPOSE_PROMPT.includes(TASK_DRAFT_FORMAT_GUIDE));
  assert.ok(AI_TASK_DECOMPOSE_PROMPT.includes('四象限'));
  const fixed = aiTaskDecomposeSystemPrompt(new Date(2026, 11, 13, 20, 54).getTime());
  assert.ok(fixed.includes('当前时间：2026-12-13 20:54（周日）'));
  assert.ok(fixed.includes('2026-12-18 周五'));
  assert.ok(fixed.includes('今天是周日'));
  const wed = aiTaskDecomposeSystemPrompt(new Date(2026, 11, 16, 9, 0).getTime());
  assert.ok(wed.includes('再加 7 天'));
});
