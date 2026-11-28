import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { stripTypeScriptTypes } from 'node:module';

const source = readFileSync(new URL('../harmony/entry/src/main/ets/Appearance.ets', import.meta.url), 'utf8')
  .replace(/^import .*\n/gm, '')
  .replace(/^export /gm, '');

const ConfigurationConstant = {
  ColorMode: {
    COLOR_MODE_NOT_SET: -1,
    COLOR_MODE_DARK: 0,
    COLOR_MODE_LIGHT: 1
  }
};
const preferences = { getPreferencesSync: () => ({}) };

const Appearance = new Function(
  'ConfigurationConstant',
  'preferences',
  stripTypeScriptTypes(source) +
    '\nreturn { THEME_STYLES, PURE_COLOR_PRESETS, PURE_THEME_PREFIX, DEFAULT_PURE_THEME_ID, themeStyle, themePalette, isPureTheme, isCustomPureTheme, pureColorHue, pureThemeIdFromHue, pureSwatchForHue };'
)(ConfigurationConstant, preferences);

const HEX_6 = /^#[0-9A-F]{6}$/;
const HEX_8 = /^#[0-9A-F]{8}$/;

function assertValidPalette(palette) {
  for (const key of ['accent', 'accentForeground', 'accentTint', 'canvas', 'bubbleStart', 'bubbleEnd', 'bubbleBorder', 'codeBg', 'codeBorder', 'codeHeaderBg', 'cardBorder']) {
    assert.match(palette[key], HEX_6, `${key} should be 6-digit hex, got ${palette[key]}`);
  }
  for (const key of ['auraTop', 'auraBottom', 'cardBg', 'cardShadow']) {
    assert.match(palette[key], HEX_8, `${key} should be 8-digit ARGB hex, got ${palette[key]}`);
  }
  assert.equal(palette.auraTop, '#00000000');
  assert.equal(palette.auraBottom, '#00000000');
}

test('pure color presets resolve cleanly for light and dark modes and round-trip id for sync', () => {
  assert.equal(Appearance.PURE_COLOR_PRESETS.length, 10);
  for (const preset of Appearance.PURE_COLOR_PRESETS) {
    const id = `${Appearance.PURE_THEME_PREFIX}${preset.id}`;
    assert.equal(Appearance.isPureTheme(id), true);
    assert.equal(Appearance.isCustomPureTheme(id), false);
    const style = Appearance.themeStyle(id);
    assert.equal(style.id, id);
    assert.equal(style.surface, 'paper');
    assert.equal(style.bubble, 'tinted');
    assert.equal(style.styleTag, '纯色');
    assertValidPalette(Appearance.themePalette(id, false));
    assertValidPalette(Appearance.themePalette(id, true));
  }
});

test('custom hue pure themes generate valid soft light and dark palettes and round-trip id', () => {
  for (const hue of [0, 42, 155, 210, 285, 359]) {
    const id = Appearance.pureThemeIdFromHue(hue);
    assert.equal(id, `pure:h${hue}`);
    assert.equal(Appearance.isPureTheme(id), true);
    assert.equal(Appearance.isCustomPureTheme(id), true);
    assert.equal(Appearance.pureColorHue(id), hue);
    const style = Appearance.themeStyle(id);
    assert.equal(style.id, id);
    assertValidPalette(style.light);
    assertValidPalette(style.dark);
    assert.match(Appearance.pureSwatchForHue(hue, false), HEX_6);
    assert.match(Appearance.pureSwatchForHue(hue, true), HEX_6);
  }
});

test('invalid pure theme ids fall back to default scenic theme without matching id', () => {
  for (const badId of ['pure:', 'pure:unknown', 'pure:h-1', 'pure:h360', 'pure:habc']) {
    assert.equal(Appearance.isPureTheme(badId), false);
    assert.equal(Appearance.themeStyle(badId).id, Appearance.THEME_STYLES[0].id);
  }
  assert.equal(Appearance.isPureTheme('sakura'), false);
  assert.equal(Appearance.themeStyle('graphite').id, 'graphite');
});
