import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';
import { harmonyFile } from './harmony-source.mjs';

const {
  QuickActionController,
  PRESET_QUICK_ACTIONS,
  QUICK_ACTION_BINDINGS_SETTING,
} = await import('../harmony/entry/src/main/ets/model/QuickActionController.ets');
const { ToolCommandController } = await import('../harmony/entry/src/main/ets/model/ToolCommandController.ets');

const decompose = PRESET_QUICK_ACTIONS.find(a => a.id === 'extract-tasks');
const review = PRESET_QUICK_ACTIONS.find(a => a.id === 'clarify-meeting');

function fixture(initial = {}) {
  const values = new Map(
    Object.keys(initial).length
      ? [[QUICK_ACTION_BINDINGS_SETTING, JSON.stringify(initial)]]
      : [],
  );
  const controller = new QuickActionController({
    readSetting: key => values.get(key) ?? '',
    saveSetting: async (key, value) => { values.set(key, value); },
  });
  controller.restore();
  return { controller, values };
}

test('system exposes exactly 4 preset capsules', () => {
  assert.equal(PRESET_QUICK_ACTIONS.length, 4);
  const ids = new Set(PRESET_QUICK_ACTIONS.map(a => a.id));
  assert.equal(ids.size, 4);
  for (const action of PRESET_QUICK_ACTIONS) {
    assert.ok(action.label.length > 0);
    assert.ok(action.prompt.length > 0);
    assert.ok(action.mode === 'send' || action.mode === 'fill');
  }
  assert.match(decompose.prompt, /pigo-tasks/);
  assert.match(decompose.prompt, /"items"/);
  assert.match(decompose.prompt, /"quadrant"/);
});

test('capsules are bound per workspace and isolated across workspaces', async () => {
  const { controller, values } = fixture();
  controller.setWorkspace('/work/decisions');
  assert.deepEqual(controller.state.items, []);

  await controller.add(decompose);
  assert.deepEqual(controller.state.items, [decompose]);
  assert.equal(controller.isAdded(decompose.id), true);

  // 切到另一个工作区：看不到 decisions 的绑定
  controller.setWorkspace('/work/other');
  assert.deepEqual(controller.state.items, []);
  assert.equal(controller.isAdded(decompose.id), false);

  // 在 other 绑定另一个胶囊
  await controller.add(review);
  assert.deepEqual(controller.state.items, [review]);

  // 切回 decisions，绑定恢复
  controller.setWorkspace('/work/decisions');
  assert.deepEqual(controller.state.items, [decompose]);

  const persisted = JSON.parse(values.get(QUICK_ACTION_BINDINGS_SETTING));
  assert.deepEqual(persisted, {
    '/work/decisions': [decompose.id],
    '/work/other': [review.id],
  });
});

test('candidate capsules refresh immediately after add and remove', async () => {
  const { controller } = fixture();
  controller.setWorkspace('/work/decisions');
  assert.equal(controller.candidates().length, PRESET_QUICK_ACTIONS.length);

  await controller.add(decompose);
  assert.deepEqual(controller.state.items, [decompose]);
  assert.equal(controller.candidates().some(action => action.id === decompose.id), false);
  assert.equal(controller.candidates().length, PRESET_QUICK_ACTIONS.length - 1);

  await controller.remove(decompose.id);
  assert.deepEqual(controller.state.items, []);
  assert.equal(controller.candidates().some(action => action.id === decompose.id), true);
  assert.equal(controller.candidates().length, PRESET_QUICK_ACTIONS.length);
});

test('bindings survive a restore round-trip', async () => {
  const { values } = fixture();
  const first = new QuickActionController({
    readSetting: key => values.get(key) ?? '',
    saveSetting: async (key, value) => { values.set(key, value); },
  });
  first.restore();
  first.setWorkspace('/work/decisions');
  await first.add(decompose);
  await first.add(review);

  const second = new QuickActionController({
    readSetting: key => values.get(key) ?? '',
    saveSetting: async () => {},
  });
  second.restore();
  second.setWorkspace('/work/decisions');
  assert.deepEqual(second.state.items, [decompose, review]);
});

test('remove only affects the current workspace binding', async () => {
  const { controller, values } = fixture();
  controller.setWorkspace('/work/a');
  await controller.add(decompose);
  controller.setWorkspace('/work/b');
  await controller.add(decompose);

  controller.setWorkspace('/work/a');
  await controller.remove(decompose.id);
  assert.deepEqual(controller.state.items, []);

  controller.setWorkspace('/work/b');
  assert.deepEqual(controller.state.items, [decompose]);

  const persisted = JSON.parse(values.get(QUICK_ACTION_BINDINGS_SETTING));
  assert.deepEqual(persisted, { '/work/b': [decompose.id] });
});

test('non-preset ids are rejected and per-workspace cap is enforced', async () => {
  const { controller } = fixture();
  controller.setWorkspace('/work/a');
  const notPreset = { id: 'custom-1', label: '自定义', prompt: 'x', mode: 'fill' };
  assert.equal(await controller.add(notPreset), false);

  for (const action of PRESET_QUICK_ACTIONS) {
    await controller.add(action);
  }
  assert.equal(controller.state.items.length, 4);
});

test('a failed preference write rolls back the optimistic binding change', async () => {
  const controller = new QuickActionController({
    readSetting: () => '',
    saveSetting: async () => { throw new Error('disk_full'); },
  });
  controller.restore();
  controller.setWorkspace('/work/a');
  assert.equal(await controller.add(decompose), false);
  assert.deepEqual(controller.state.items, []);
  assert.equal(controller.state.saving, false);
  assert.match(controller.state.error, /保存失败/);
});

test('plus menu opens the quick-action picker without hitting the workspace actions endpoint', async () => {
  let workspaceLoads = 0;
  const controller = new ToolCommandController({
    session: {},
    sessionActions: {},
    dismissKeyboard: () => {},
    loadWorkspaceActions: async () => { workspaceLoads++; },
  });
  controller.openComposerMenu();
  controller.openQuickActionPicker();
  await Promise.resolve();
  // 候选来自预制，不需要再访问任何工作区文件
  assert.equal(workspaceLoads, 0);
  assert.equal(controller.state.showQuickActionPicker, true);
  assert.equal(controller.state.showSkillPicker, false);
  assert.equal(controller.state.showComposerMenu, true);

  controller.openComposerMenu();
  assert.equal(controller.state.showQuickActionPicker, false);
});

test('composer and chips use presets plus the current-workspace binding list', () => {
  const page = harmonyFile('pages/Index.ets');
  const consolePage = harmonyFile('components/TakeoverConsolePage.ets');
  const composer = harmonyFile('components/ChatComposer.ets');
  assert.match(consolePage, /quickActions\.state\.items/);
  assert.match(page, /quickActions\.setWorkspace/);
  assert.match(composer, /quickActions\.candidates\(\)/);
  assert.match(composer, /id\('composer-quick-actions'\)/);
  assert.match(composer, /openQuickActionPicker\(\)/);
  assert.match(composer, /quickActions\.add\(action\)/);
  assert.match(composer, /quickActions\.remove\(action\.id\)/);
  // 不再依赖工作区 actions.json 作为候选
  assert.doesNotMatch(composer, /store\.workspaceActions\.filter/);
  assert.doesNotMatch(composer, /store\.quickActionCatalog/);
});

test('visible capsules reserve conversation space and keep a followed transcript at the bottom', () => {
  const consolePage = harmonyFile('components/TakeoverConsolePage.ets');
  const store = harmonyFile('model/PiGoPageStore.ets');
  const transcript = harmonyFile('components/ChatTranscript.ets');
  assert.match(consolePage, /if \(this\.store\.showQuickActionsBar\(\)\)/);
  assert.match(store, /showQuickActionsBar\(\): boolean/);
  assert.match(store, /return this\.showQuickActionsBar\(\) \? 44 : 0/);
  assert.match(store, /chatScrollBottomOffset\(\)[\s\S]*?\+ this\.quickActionsClearance\(\)/);
  assert.match(store, /chatBottomClearance\(\)[\s\S]*?\+ this\.quickActionsClearance\(\)/);
  assert.match(transcript, /@Monitor\('bottomPadding'\)/);
  assert.match(transcript, /bottomPaddingScrollPending[\s\S]*?transcript\.scrollTo/);
});
