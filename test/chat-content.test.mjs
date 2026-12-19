import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const chat = readFileSync(new URL('../harmony/entry/src/main/ets/ChatContent.ets', import.meta.url), 'utf8');
const { contentBlocks, inlineParts, replySpeechText } = new Function(stripTypeScriptTypes(
  chat.slice(chat.indexOf('interface'), chat.indexOf('@Component')).replace('export function replySpeechText', 'function replySpeechText')) +
  '; return { contentBlocks, inlineParts, replySpeechText };')();

test('reply narration reads rendered content and omits Markdown syntax and link destinations', () => {
  const markdown = '# 标题\n\n- [x] **完成**\n- [文档](https://example.com)\n\n| 名称 | 数值 |\n| --- | --- |\n| A | `42` |';
  assert.equal(replySpeechText(markdown), '标题\n完成\n文档\n名称，数值\nA，42');
});

test('chat Markdown keeps code and escaped images literal and resolves image destinations', () => {
  const blocks = contentBlocks([
    '# C#', 'See ![项目图](<images/项目 图.png> "截图") here.',
    '\\![字面量](literal.jpg) and `![代码](code.jpg)`', '',
    '~~~~ts', '![不是图](never.png)', '~~~', '~~~~',
    '```js', 'const partial = true;'
  ].join('\r\n'));
  assert.deepEqual(blocks.map(({ kind }) => kind), ['heading', 'paragraph', 'image', 'paragraph', 'code', 'code']);
  assert.equal(blocks[0].text, 'C#');
  assert.equal(blocks[2].target, 'images/项目 图.png');
  assert.equal(blocks[4].language, 'ts');
  assert.equal(blocks[4].closed, true);
  assert.equal(blocks[4].text, '![不是图](never.png)\n~~~');
  assert.equal(blocks[5].closed, false);
  assert.equal(blocks[5].text, 'const partial = true;');
});

test('chat Markdown recognizes tables, quotes, tasks, and inline formatting', () => {
  const blocks = contentBlocks('> 说明\n> 第二行\n\n| Name | Value |\n| :--- | ---: |\n| A\\|B | **42** |\n\n- [x] done\n- [ ] pending\n1. ordered\n+ bullet');
  assert.deepEqual(blocks.map(({ kind }) => kind), ['quote', 'table', 'paragraph']);
  assert.equal(blocks[0].text, '说明\n第二行');
  assert.deepEqual(blocks[1].rows, [['Name', 'Value'], ['A\\|B', '**42**']]);
  assert.equal(blocks[2].text, '☑ done\n☐ pending\n1. ordered\n• bullet');
  assert.deepEqual(inlineParts('**粗体** *斜体* ~~删除~~ `a_b` [链接](a(b).md)').filter(({ kind }) => kind !== 'text'), [
    { kind: 'bold', text: '粗体' }, { kind: 'italic', text: '斜体' }, { kind: 'strike', text: '删除' },
    { kind: 'code', text: 'a_b' }, { kind: 'link', text: '链接', target: 'a(b).md' }
  ]);
});

test('landscape reader opens the selected table with its original Markdown syntax', () => {
  const table = '| 名称 | 值 | 链接 | 说明 |\n| --- | --- | --- | --- |\n| A\\|B | `42` | [文档](docs/a.md) | 保留 |';
  const source = `前面的回复\n\n${table}\n\n后面的回复`;
  const selected = contentBlocks(source).find(({ kind }) => kind === 'table');
  assert.equal(selected.text, table);
  assert.deepEqual(contentBlocks(selected.text)[0].rows, selected.rows);
});

import './harmony-modules.mjs';
const { WorkspaceFileController } = await import('../harmony/entry/src/main/ets/model/WorkspaceFileController.ets');

function rotationHarness(mainWindow) {
  globalThis.pigoTestLastWindow = async () => mainWindow;
  return new WorkspaceFileController({
    getUIContext: () => ({ getHostContext: () => ({}) }),
    dismissKeyboard() {}
  });
}

test('closing a table during rotation restores the original window orientation', async () => {
  const requests = [];
  const rotating = Promise.withResolvers();
  const finishRotation = Promise.withResolvers();
  const reader = rotationHarness({
    getPreferredOrientation: () => 0,
    async setPreferredOrientation(orientation) {
      requests.push(orientation);
      if (orientation === 2) {
        rotating.resolve();
        await finishRotation.promise;
      }
    }
  });
  reader.openMarkdownTableReader('table', '/workspace', '');
  await rotating.promise;
  reader.closeMarkdownTableReader();
  assert.equal(reader.state.markdownTableReader, undefined);
  finishRotation.resolve();
  await reader.markdownRotation;
  assert.deepEqual(requests, [2, 0]);
});

const { feedReadingRows, feedDetailBody, showFeedSummary } = await import(
  '../harmony/entry/src/main/ets/model/FeedReading.ets'
);

test('feed articles hide repeated titles and excerpts without changing the original Markdown', () => {
  const title = '每日简报｜2026-12-17';
  const body = '## 今日一句话概览\r\n新的一天，先看昨天的进展。';
  const markdown = '# ' + title + '\r\n\r\n' + body;
  const card = { title, markdown, summary: title + ' 今日一句话概览 新的一天，先看昨天的进展。' };
  assert.equal(feedDetailBody(card), body);
  assert.equal(showFeedSummary(card), false);
  assert.equal(showFeedSummary({ ...card, summary: '另一段独立摘要' }), true);
  assert.equal(feedDetailBody({ ...card, title: '另一个主题' }), markdown);
  assert.equal(card.markdown, markdown);
});

test('feed rows distinguish labels, headings, list continuations and malformed empty bullets', () => {
  const rows = feedReadingRows('【当前模式】观察\n【触发信号】\n▸ 示例\n   第二行说明\n■ 第一组\n• \x01：示例正文\n• \x01：\n• 数据：31.42');
  assert.deepEqual(rows.map(r => r.kind), ['field', 'heading', 'signal', 'heading', 'item', 'item']);
  assert.equal(rows[0].marker, '当前模式');
  assert.equal(rows[2].detail, '第二行说明');
  assert.equal(rows[4].text, '示例正文');
  assert.equal(rows[5].text, '数据：31.42');
  assert.deepEqual(feedReadingRows('一段被截断的\n中文，\n接着写。\n确认  \n下一段').map(r => r.text),
    ['一段被截断的中文，接着写。', '确认', '下一段']);
});

test('feed story layout keeps clickable titles, metadata, body, source links and other Markdown intact', () => {
  const [story] = feedReadingRows('1. **[标题](https://example.org/a(b))** ｜ 来源：作者 ｜ 08:30 ｜ 要点：第一条。');
  assert.equal(story.kind, 'story');
  assert.equal(story.detail, '第一条。');
  assert.equal(story.meta, '来源：作者 ｜ 08:30');
  assert.deepEqual(inlineParts(story.text, true), [{ kind: 'link', text: '标题', target: 'https://example.org/a(b)' }]);
  assert.equal(inlineParts(story.text)[0].kind, 'bold');
  const [sources] = feedReadingRows('• 来源链接：https://www.example.org/path?a=1 ；https://test.example.com/docs');
  assert.deepEqual(inlineParts(sources.text, true).filter(p => p.kind === 'link').map(p => [p.text, p.target]),
    [['example.org', 'https://www.example.org/path?a=1'], ['test.example.com', 'https://test.example.com/docs']]);
  assert.equal(feedReadingRows('• 详情见 `https://example.org/x`')[0].text, '详情见 `https://example.org/x`');
});
