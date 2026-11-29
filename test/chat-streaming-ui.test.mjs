import assert from 'node:assert/strict';
import { test } from 'node:test';
import { harmonyFile } from './harmony-source.mjs';

const source = harmonyFile('components/ChatTranscript.ets');

test('live thinking renders the growing stream instead of a one-line summary', () => {
  const start = source.indexOf('livePulseCard(turn: TranscriptTurn');
  const end = source.indexOf('processCapsule(turn: TranscriptTurn', start);
  const card = source.slice(start, end);
  assert.match(card, /if \(this\.liveThinking\) \{\s*\/\/[\s\S]*?Text\(this\.liveThinking\)/);
  const stream = card.slice(card.indexOf("Text(this.liveThinking)"), card.indexOf('} else if (summary.latestThinking'));
  assert.doesNotMatch(stream, /\.maxLines\(/);
  assert.doesNotMatch(stream, /TextOverflow\.Ellipsis/);
});

test('live response length participates in the transcript render key', () => {
  const start = source.indexOf('private turnKey(turn: TranscriptTurn)');
  const end = source.indexOf('private unlistedLiveTools()', start);
  const key = source.slice(start, end);
  assert.match(key, /turn\.isLive \? `:\$\{turn\.liveText\.length\}`/);
  assert.match(key, /\$\{results\}\$\{liveSig\}/);
});
