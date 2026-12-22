import assert from 'node:assert/strict';
import { test } from 'node:test';
import { statSync } from 'node:fs';
import './harmony-modules.mjs';

const { RIVER_ART, RiverVoyage } = await import('../harmony/entry/src/main/ets/components/RiverAnimation.ets');

function advance(v, seconds, rate = 30) {
  for (let i = 0; i < seconds * rate; i++) v.step(1 / rate);
}

test('the river has no finish line, and release coasts to a stop', () => {
  const v = new RiverVoyage();
  advance(v, 5);
  assert.equal(v.distance, 0);
  v.press(155);
  advance(v, 3600);
  assert.ok(v.distance > 30000);
  assert.equal(v.offset, 0);
  const atRelease = v.distance;
  v.release();
  advance(v, 1);
  assert.ok(v.distance > atRelease && v.speed > 0);
  advance(v, 6);
  assert.equal(v.speed, 0);
  assert.ok(v.distance < atRelease + 8);
});

test('horizontal drag steers relative to touch-down, eases at either bank and resets on background', () => {
  const v = new RiverVoyage();
  v.press(180);
  v.steer(183, 360);
  advance(v, 2);
  assert.equal(v.turn, 0);
  v.steer(299, 360);
  advance(v, 4);
  assert.ok(v.offset > 8 && v.offset <= 9);
  v.steer(61, 360);
  advance(v, 7);
  assert.ok(v.offset < -8 && v.offset >= -9);
  v.pause();
  const pausedAt = v.distance;
  v.steer(360, 360);
  advance(v, 1);
  assert.equal(v.held, false);
  assert.equal(v.turn, 0);
  assert.equal(v.distance, pausedAt);
  v.press(330);
  advance(v, 2);
  assert.ok(v.distance > pausedAt);
  assert.equal(v.turn, 0);
});

test('river position stays consistent with different frame rates and all layers ship locally', () => {
  const simulate = rate => {
    const v = new RiverVoyage();
    v.press(150);
    v.steer(180, 360);
    advance(v, 5, rate);
    return v;
  };
  const slow = simulate(15), fast = simulate(60);
  assert.ok(Math.abs(slow.distance - fast.distance) < 0.3);
  assert.ok(Math.abs(slow.offset - fast.offset) < 0.1);
  for (const name of RIVER_ART) {
    const path = new URL(`../harmony/entry/src/main/resources/rawfile/river_${name}.webp`, import.meta.url);
    assert.ok(statSync(path).size > 0);
  }
});
