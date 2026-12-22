import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import './harmony-modules.mjs';

const { PRESETS, SOUNDS, CATEGORIES } = await import('../harmony/entry/src/main/ets/model/Meditation.ets');

test('native ambience stays quiet for each track, every scene and dense mixes, then fades to silence', t => {
  const compiler = process.env.CXX || 'c++';
  if (spawnSync(compiler, ['--version']).error?.code === 'ENOENT') return t.skip('C++ compiler unavailable');
  const dir = mkdtempSync(join(tmpdir(), 'pigo-audio-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const renderer = join(dir, 'render');
  const path = name => fileURLToPath(new URL(name, import.meta.url));
  execFileSync(compiler, ['-std=c++17', '-O2', '-I', path('../harmony/entry/src/main/cpp/'),
    path('./meditation-audio.cpp'), '-o', renderer]);
  const tracks = CATEGORIES.flatMap(c => c.tracks);
  const inputs = [
    SOUNDS.map(() => 0),
    ...tracks.map(i => SOUNDS.map((_, j) => i === j ? 50 : 0)),
    ...PRESETS.map(p => p.levels),
    SOUNDS.map((_, i) => tracks.includes(i) ? 100 : 0)
  ];
  const input = inputs.map(values => values.join(' ')).join('\n');
  const results = execFileSync(renderer, [], { input, encoding: 'utf8' }).trim().split('\n')
    .map(row => row.split(' ').map(Number));
  assert.equal(results.length, inputs.length);
  assert.deepEqual(results.shift(), [0, 0]);
  // Leave headroom for short impacts as well as continuous noise.
  for (const track of tracks) {
    const [rms, peak] = results.shift();
    assert.ok(rms > .0002 && rms < .025 && peak < .14, SOUNDS[track] + ' ' + [rms, peak]);
  }
  for (const scene of PRESETS) {
    const [rms, peak] = results.shift();
    assert.ok(rms > .004 && rms < .015 && peak < .08, scene.name + ' ' + [rms, peak]);
  }
  assert.ok(results[0][1] < .24, 'combined output must retain headroom');
});
