import assert from 'node:assert/strict';
import { statSync } from 'node:fs';
import { test } from 'node:test';
import './harmony-modules.mjs';

const { Koi } = await import('../harmony/entry/src/main/ets/components/PondAnimation.ets');
const { CATEGORIES, Meditation, migrateMix, PRESETS, restoreMix, SceneMix, soundLabel, SOUNDS } = await import('../harmony/entry/src/main/ets/model/Meditation.ets');

const { MeditationAnimation, panelOffset, SCENES, SceneSwipe } = await import('../harmony/entry/src/main/ets/components/MeditationAnimation.ets');

test('a horizontal drag follows the finger in either direction and a short drag returns home', () => {
  const swipe = new SceneSwipe();
  swipe.begin(500, 500, 0);
  assert.equal(swipe.move(470, 502, 25), 0);
  const left = swipe.move(350, 508, 100);
  assert.ok(left < 0 && left > -.15);
  assert.ok(swipe.move(200, 510, 180) < left);
  assert.equal(swipe.move(650, 510, 350), -left);
  assert.equal(swipe.end(650, 510, 380), 0);
  assert.equal(swipe.move(900, 500, 400), 0);
});

test('slow interaction and vertical movement leave the painting in place', () => {
  const swipe = new SceneSwipe();
  swipe.begin(200, 500, 0);
  assert.equal(swipe.move(350, 500, 420), 0);
  assert.equal(swipe.move(670, 500, 1000), 0);
  assert.equal(swipe.end(800, 500, 1350), 0);
  swipe.begin(500, 200, 0);
  assert.equal(swipe.move(650, 800, 150), 0);
  assert.equal(swipe.move(910, 200, 300), 0);
});

test('pausing past halfway completes a committed slide, but dragging back cancels it', () => {
  const swipe = new SceneSwipe();
  swipe.begin(810, 500, 0);
  assert.ok(swipe.move(200, 500, 410) < -.5);
  assert.equal(swipe.end(200, 500, 1200), 1);
  swipe.begin(810, 500, 0);
  swipe.move(200, 500, 410);
  swipe.move(710, 500, 850);
  assert.equal(swipe.end(710, 500, 1000), 0);
});

test('the two visible canvases stay in place when the carousel recentres', () => {
  for (const center of [0, 1, 2]) {
    for (const dir of [-1, 1]) {
      const next = (center + dir + 3) % 3;
      for (const panel of [center, next]) {
        assert.equal(panelOffset(panel, center) - dir, panelOffset(panel, next));
      }
    }
  }
});

test('horizontal flicks change one scene on release, in either direction', () => {
  const swipe = new SceneSwipe();
  swipe.begin(800, 430, 100);
  swipe.move(550, 470, 240);
  assert.equal(swipe.end(200, 500, 490), 1);
  assert.equal(swipe.end(200, 500, 491), 0);
  swipe.begin(260, 500, 600);
  assert.equal(swipe.end(510, 480, 850), -1);
});

test('taps, slow drags, curved strokes and cancelled touches do not switch scenes', () => {
  const swipe = new SceneSwipe();
  for (const [x, y, ms] of [[300, 500, 50], [444, 490, 80], [750, 500, 900], [550, 800, 200]]) {
    swipe.begin(300, 500, 0);
    assert.equal(swipe.end(x, y, ms), 0);
  }
  swipe.begin(250, 500, 0);
  swipe.move(500, 880, 160);
  assert.equal(swipe.end(750, 500, 320), 0);
  swipe.begin(800, 500, 0);
  swipe.cancel();
  assert.equal(swipe.end(100, 500, 200), 0);
  swipe.begin(10, 10, 0);
  assert.equal(swipe.end(650, 100, 200), 0);
});

function advance(scene, seconds) {
  for (let frame = 0; frame < seconds * 24; frame++) scene.step(1 / 24);
}

test('both koi follow a moving finger and resume roaming after release', t => {
  t.mock.method(Math, 'random', () => .75);
  const pond = new MeditationAnimation('观鱼');
  const distance = fish => Math.hypot(fish.x - 760, fish.y - 520);
  pond.touch(500, 500, true);
  advance(pond, 2);
  pond.touch(760, 520, false);
  advance(pond, 7);
  assert.ok(distance(pond.large) < 145 && distance(pond.small) < 145);
  pond.release();
  advance(pond, 12);
  assert.ok(distance(pond.large) > 200 && distance(pond.small) > 200);
});

test('touch trails are bounded, expire, and clear when the scene is interrupted', () => {
  for (const name of SCENES) {
    const scene = new MeditationAnimation(name);
    scene.touch(0, 0, true);
    assert.equal(scene.marks.length, 0);
    for (let i = 0; i < 80; i++) {
      scene.touch(250 + (i % 10) * 50, 500, i === 0);
      scene.step(.1);
    }
    assert.equal(scene.marks.length, 8);
    scene.release();
    advance(scene, 6);
    assert.equal(scene.marks.length, 0);
    scene.touch(500, 500, true);
    scene.release(true);
    assert.equal(scene.marks.length, 0);
    assert.equal(scene.finger, undefined);
  }
});

test('fireflies gather around the touch and disperse after release', t => {
  let seed = 10;
  t.mock.method(Math, 'random', () => (seed = seed * 16807 % 2147483647) / 2147483647);
  const scene = new MeditationAnimation('流萤');
  const nearby = () => scene.motes.filter(p => Math.hypot(p.x - 500, p.y - 500) < 200).length;
  const initial = nearby();
  scene.touch(500, 500, true);
  advance(scene, 6);
  const gathered = nearby();
  assert.ok(gathered > initial + 15);
  scene.release();
  advance(scene, 12);
  assert.ok(nearby() < gathered / 2);
});

test('koi stay in the open water and keep their distance without input', t => {
  t.mock.method(Math, 'random', (() => {
    let seed = 2026;
    return () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296);
  })());
  const a = new Koi(false), b = new Koi(true);
  const start = [a.x, a.y];
  for (let frame = 0; frame < 600 * 24; frame++) {
    a.step(1 / 24, b);
    b.step(1 / 24, a);
    for (const p of [a, b]) {
      assert.ok(Math.hypot(p.x - 500, p.y - 500) < 400);
      assert.ok(Number.isFinite(p.angle));
    }
    assert.ok(Math.hypot(a.x - b.x, a.y - b.y) > 90);
  }
  assert.notDeepEqual([a.x, a.y], start);
});

test('back restores navigation from the pond, breathing and sound controls', () => {
  const m = new Meditation();
  assert.equal(m.back(), false);
  for (const stage of ['watch', 'breathe']) {
    m.stage = stage;
    assert.ok(m.hideControls());
    assert.ok(m.back());
    assert.equal(m.stage, 'home');
    assert.equal(m.hideControls(), false);
  }
  m.mixer = true;
  assert.ok(m.hideControls());
  assert.ok(m.back());
  assert.equal(m.hideControls(), false);
});

test('a breath opens over four seconds and closes over six', () => {
  const m = new Meditation();
  const scale = ticks => { m.elapsed = ticks; return m.breathScale(); };
  assert.equal(scale(0), scale(100));
  assert.equal(scale(20), scale(70));
  assert.ok(scale(0) < scale(20) && scale(20) < scale(40) && scale(40) > scale(41));
});

test('eight-track river mixes and presets supply all ambient channels', () => {
  const old = [34, 0, 11, 8, 0, 0, 0, 0];
  assert.deepEqual(restoreMix(old), [...old, ...Array(16).fill(0)]);
  assert.deepEqual(restoreMix([...old, NaN]), restoreMix([]));
  for (const p of PRESETS) {
    assert.equal(p.levels.length, SOUNDS.length);
    assert.ok(p.levels.some(value => value > 0));
  }
});

test('removed noise channels stay silent in presets and restored mixes without shifting other tracks', () => {
  const tracks = CATEGORIES.flatMap(category => category.tracks);
  const saved = SOUNDS.map((_, i) => i + 1);
  const restored = restoreMix(saved);
  for (const [i, level] of saved.entries()) {
    const noise = [5, 6, 7, 23].includes(i);
    assert.equal(tracks.includes(i), !noise);
    assert.equal(restored[i], noise ? 0 : level);
    if (noise) assert.ok(PRESETS.every(p => p.levels[i] === 0));
  }
});

test('each of the ten scenes has its own illustration, gesture and matching ambience', () => {
  const voices = {
    观鱼: '溪流', 落花: '风铃', 流萤: '虫鸣', 听雪: '山风', 听雨: '细雨',
    竹径: '竹叶', 观潮: '海浪', 晚寺: '古钟', 篝火: '篝火', 江上: '江水'
  };
  assert.deepEqual(SCENES, Object.keys(voices));
  assert.equal(new Set(PRESETS.map(p => p.art)).size, 10);
  assert.equal(new Set(PRESETS.map(p => p.levels.join())).size, 10);
  for (const p of PRESETS) {
    assert.ok(p.hint.length > 0);
    assert.ok(p.levels.every(v => Number.isInteger(v) && v >= 0 && v <= 100));
    assert.ok(soundLabel(p.levels, false).includes(voices[p.name]));
    const art = new URL('../harmony/entry/src/main/resources/rawfile/' + p.art, import.meta.url);
    assert.ok(statSync(art).size > 0);
  }
});

test('switching in either direction resets custom tracks, preserves mute, and wraps around', () => {
  const mix = new SceneMix();
  mix.select(-1);
  assert.equal(mix.current().name, '江上');
  assert.equal(mix.muted, true);
  mix.play();
  for (let i = 0; i < PRESETS.length; i++) {
    mix.setLevel(SOUNDS.indexOf('列车'), 72);
    mix.select(mix.index + 1);
    assert.equal(mix.index, i);
    assert.deepEqual(mix.levels, PRESETS[i].levels);
    assert.notEqual(mix.levels, PRESETS[i].levels);
    assert.equal(mix.muted, false);
  }
  assert.ok(PRESETS.every(p => p.levels[SOUNDS.indexOf('列车')] === 0));
});

test('reopening restores custom levels and falls back to the selected scene for missing or silent mixes', () => {
  const mix = new SceneMix();
  const rain = PRESETS.find(p => p.name === '听雨');
  const oldRain = [0, 15, 46, 0, 0, 0, 0, 0, 0, 16, 8, 24, ...Array(12).fill(0)];
  mix.restore('观鱼', migrateMix(oldRain), true);
  assert.deepEqual(mix.levels, PRESETS[0].levels);
  oldRain[1] = 38;
  mix.restore('听雨', migrateMix(oldRain), false);
  assert.deepEqual(mix.levels, oldRain);
  mix.setLevel(1, 0);
  assert.equal(oldRain[1], 38);
  for (const saved of [[], [NaN], Array(24).fill(101)]) {
    mix.restore('听雨', saved, true);
    assert.deepEqual(mix.levels, rain.levels);
    assert.equal(mix.muted, true);
  }
  for (let i = 0; i < SOUNDS.length; i++) mix.setLevel(i, 0);
  assert.equal(mix.muted, true);
  mix.play();
  assert.equal(mix.muted, false);
  assert.deepEqual(mix.levels, rain.levels);
  mix.restore('已移除', [], true);
  assert.equal(mix.index, 0);
});
