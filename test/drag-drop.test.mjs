import assert from 'node:assert/strict';
import { test } from 'node:test';
import './harmony-modules.mjs';
import { harmonyFile } from './harmony-source.mjs';
const {
  readDroppedContent,
  setImageDragData,
  setPixelMapDragData,
  setTextDragData
} = await import('../harmony/entry/src/main/ets/DragDrop.ets');
const { ShareAttachmentController } = await import('../harmony/entry/src/main/ets/model/ShareAttachmentController.ets');

globalThis.DragBehavior = { COPY: 0 };

function dragEvent() {
  return {
    data: undefined,
    setData(data) { this.data = data; }
  };
}

function textData(text) {
  const event = dragEvent();
  setTextDragData(event, text);
  return event.data;
}

function dropHarness(overrides = {}) {
  const state = {
    draft: '原有草稿',
    attachments: [],
    drafts: new Map(),
    busy: false,
    status: '',
    remembered: 0,
    toasts: []
  };
  const host = {
    busy: () => state.busy,
    openingSession: () => false,
    currentId: () => 'session-1',
    hasPendingSend: () => false,
    epoch: () => 1,
    draftKey: () => 'computer-1:session-1',
    draft: () => state.draft,
    setDraft: (value) => { state.draft = value; },
    attachments: () => state.attachments,
    setAttachments: (value) => { state.attachments = value; },
    draftAttachments: () => state.drafts,
    acceptsImage: () => true,
    setBusy: (value) => { state.busy = value; },
    setStatus: (value) => { state.status = value; },
    rememberDraft: () => { state.remembered += 1; },
    getUIContext: () => ({ getPromptAction: () => ({ showToast: ({ message }) => state.toasts.push(message) }) }),
    ...overrides
  };
  return { state, controller: new ShareAttachmentController(host) };
}

test('composer makes the whole input surface a stable, visible drop target', () => {
  const composer = harmonyFile('components/ChatComposer.ets');
  assert.doesNotMatch(composer, /this\.dropping|松开加入当前会话/);
  assert.match(composer, /@Local private dropActive: boolean = false/);
  assert.match(composer, /\.id\('composer-drop-target'\)/);
  assert.match(composer, /\.onDragEnter\(\(event: DragEvent\) => \{ this\.updateDropState\(event, true\); \}\)/);
  assert.match(composer, /\.onDragMove\(\(event: DragEvent\) => \{ this\.updateDropState\(event, true\); \}\)/);
  assert.match(composer, /\.onDragLeave\(\(\) => \{ this\.dropActive = false; \}\)/);
  assert.match(composer, /this\.dropActive \? this\.store\.accent\(\)/);
  const textArea = composer.slice(composer.indexOf('TextArea('), composer.indexOf('Row({ space: 6 })'));
  assert.match(textArea, /\.allowDrop\(\[utd\.UniformDataType\.PLAIN_TEXT, utd\.UniformDataType\.TEXT/);
  assert.match(textArea, /utd\.UniformDataType\.IMAGE/);
  assert.match(textArea, /\.onDrop\(\(event: DragEvent\) => \{ this\.acceptDrop\(event\); \}\)/);
  assert.doesNotMatch(textArea, /\.allowDrop\(null\)/);
});

test('message text uses native selected-text dragging without conflicting handlers or shared selection', () => {
  const transcript = harmonyFile('components/ChatTranscript.ets');
  const userText = transcript.slice(transcript.indexOf('Text(message.text)'), transcript.indexOf('if (this.messageFiles(message).length)'));
  assert.match(userText, /\.copyOption\(CopyOptions\.LocalDevice\)/);
  assert.match(userText, /\.draggable\(true\)/);
  assert.doesNotMatch(userText, /\.onDragStart|\.selection\(|\.onTextSelectionChange/);
  assert.doesNotMatch(transcript, /textSelectionStart|textSelectionEnd|clearTextSelection/);

  const content = harmonyFile('ChatContent.ets');
  assert.match(content, /\.copyOption\(CopyOptions\.LocalDevice\)\.width\('100%'\)\.draggable\(true\)/);
  assert.doesNotMatch(content, /\.onDragStart|\.onDragEnd|\.selection\(|\.onTextSelectionChange/);
  assert.doesNotMatch(content, /textSelectionStart|textSelectionEnd|clearTextSelection|setTextDragData/);
});

test('transcript clears focus on a tap without changing layout at the start of a drag', () => {
  const transcript = harmonyFile('components/ChatTranscript.ets');
  const scroll = transcript.slice(transcript.indexOf('Scroll(this.transcript)'), transcript.indexOf('.onWillScroll('));
  assert.doesNotMatch(scroll, /\.onTouch\(/);
  assert.match(scroll, /\.parallelGesture\(\s*TapGesture\(\{ distanceThreshold: 5 \}\)\.onAction\(\(\) => \{ this\.dismissKeyboard\(\); \}\)\s*\)/);
});

test('UDMF drag sources expose standard plain text, image URI and PixelMap records', () => {
  const text = dragEvent();
  const image = dragEvent();
  const pixels = dragEvent();
  const pixelMap = { id: 'pixels' };
  setTextDragData(text, '  拖出的\n文字  ');
  setImageDragData(image, 'file://media/Photo/1/image.jpg');
  setPixelMapDragData(pixels, pixelMap);

  assert.equal(text.data.getRecords()[0].textContent, '  拖出的\n文字  ');
  assert.equal(text.data.getRecords()[0].abstract, '拖出的 文字');
  assert.equal(text.dragBehavior, 0);
  assert.equal(image.data.getRecords()[0].imageUri, 'file://media/Photo/1/image.jpg');
  assert.equal(pixels.data.getRecords()[0].getType(), 'openharmony.pixel-map');
  assert.equal(pixels.data.getRecords()[0].getValue(), pixelMap);
});

test('dropped content keeps text and image order while marking unknown records', () => {
  const image = dragEvent();
  setImageDragData(image, 'file://media/Photo/2/image.png');
  const link = {
    getType: () => 'general.hyperlink',
    getValue: () => undefined,
    url: 'https://example.com'
  };
  const unknown = { getType: () => 'com.example.unknown', getValue: () => 'ignored' };
  const data = { getRecords: () => [...textData('第一段').getRecords(), ...image.data.getRecords(), link, unknown] };
  const content = readDroppedContent(data);
  assert.equal(content.text, '第一段\n\nhttps://example.com');
  assert.deepEqual(content.images, [{ uri: 'file://media/Photo/2/image.png' }]);
  assert.equal(content.skipped, true);
});

test('dropping text merges and remembers the current session draft', async () => {
  const { state, controller } = dropHarness();
  await controller.drop(textData('拖入内容'));
  await controller.drop(textData('第二段'));
  assert.equal(state.draft, '原有草稿\n\n拖入内容\n\n第二段');
  assert.equal(state.remembered, 2);
  assert.equal(state.busy, false);
  assert.equal(state.status, '');
  assert.deepEqual(state.toasts, []);
  assert.equal(state.drafts.has('computer-1:session-1'), false);
});

test('dropped text preserves whitespace and indentation', async () => {
  const content = readDroppedContent(textData('  const value = 1;\n'));
  assert.equal(content.text, '  const value = 1;\n');
  const { state, controller } = dropHarness({ draft: () => '', setDraft: (value) => { state.draft = value; } });
  await controller.drop(textData('  const value = 1;\n'));
  assert.equal(state.draft, '  const value = 1;\n');
});

test('oversized text and unsupported images leave existing content intact', async () => {
  const oversized = dropHarness();
  await oversized.controller.drop(textData('x'.repeat(12001)));
  assert.equal(oversized.state.draft, '原有草稿');
  assert.equal(oversized.state.remembered, 0);
  assert.match(oversized.state.status, /长度上限/);

  const image = dragEvent();
  setImageDragData(image, 'file://media/Photo/3/image.jpg');
  const mixed = dropHarness({ acceptsImage: () => false });
  await mixed.controller.drop({
    getRecords: () => [...textData('保留文字').getRecords(), ...image.data.getRecords()]
  });
  assert.equal(mixed.state.draft, '原有草稿\n\n保留文字');
  assert.equal(mixed.state.attachments.length, 0);
  assert.match(mixed.state.status, /不支持图片/);
});

test('dropping a PixelMap normalizes a cloned image and owns only the new preview', async () => {
  let cloneReleased = false;
  let previewReleased = false;
  const clone = {
    size: { width: 2000, height: 1000 },
    getImageInfo: async () => ({ size: clone.size }),
    clone: async () => assert.fail('only the source is cloned'),
    scale: async (x, y) => {
      clone.size = { width: Math.round(clone.size.width * x), height: Math.round(clone.size.height * y) };
    },
    release: async () => { cloneReleased = true; }
  };
  const source = {
    getImageInfo: async () => ({ size: { width: 2000, height: 1000 } }),
    clone: async () => clone,
    release: async () => assert.fail('the dropped source PixelMap must remain owned by its sender')
  };
  const preview = { release: async () => { previewReleased = true; } };
  globalThis.pigoTestImage = {
    createImagePacker: () => ({
      packToData: async () => new Uint8Array([1, 2, 3]).buffer,
      release: async () => {}
    }),
    createImageSource: () => ({
      createPixelMap: async () => preview,
      release: async () => {}
    })
  };
  try {
    const event = dragEvent();
    setPixelMapDragData(event, source);
    const { state, controller } = dropHarness();
    await controller.drop(event.data);
    assert.equal(state.attachments.length, 1);
    assert.equal(state.attachments[0].kind, 'image');
    assert.equal(state.attachments[0].image.jpeg, 'AQID');
    assert.equal(state.attachments[0].image.width, 1280);
    assert.equal(state.attachments[0].image.height, 640);
    assert.equal(state.attachments[0].image.preview, preview);
    assert.equal(state.draft, '原有草稿');
    assert.equal(cloneReleased, true);
    assert.equal(previewReleased, false);
    assert.equal(state.busy, false);
    controller.removeAttachment(0);
    await Promise.resolve();
    assert.equal(previewReleased, true);
  } finally {
    delete globalThis.pigoTestImage;
  }
});
