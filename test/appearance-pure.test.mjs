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

function luminance(hex) {
  const channels = hex.slice(-6).match(/../g).map(pair => {
    const s = parseInt(pair, 16) / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
}

function assertReadable(ink, surface) {
  const a = luminance(ink), b = luminance(surface);
  const contrast = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
  assert.ok(contrast >= 4.5, `${ink} on ${surface} has contrast ${contrast.toFixed(2)}`);
}

test('Kami keeps the saved porcelain id and readable paper surfaces in both modes', () => {
  const style = Appearance.themeStyle('pure:porcelain');
  assert.equal(style.id, Appearance.DEFAULT_PURE_THEME_ID);
  assert.equal(style.light.canvas, '#F5F4ED');
  assert.equal(style.light.accent, '#1B365D');
  assert.equal(style.light.cardBg, '#FFFAF9F5');
  for (const [mode, palette] of [['base', style.light], ['dark', style.dark]]) {
    const path = `../harmony/entry/src/main/resources/${mode}/element/color.json`;
    const colors = JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf8')).color;
    const resources = Object.fromEntries(colors.map(({ name, value }) => [name, value]));
    assert.equal(resources.launch_background, palette.canvas);
    assert.equal('#FF' + resources.pigo_panel.slice(1), palette.cardBg);
    assert.equal(resources.pigo_info, palette.accent);
    for (const bg of [palette.canvas, palette.cardBg, palette.bubbleStart]) {
      for (const ink of [resources.pigo_text, resources.pigo_muted, palette.accent]) {
        assertReadable(ink, bg);
      }
    }
    assertReadable(palette.accentForeground, palette.accent);
    for (const key of ['q1', 'q2', 'q3', 'q4', 'done', 'accent']) {
      assertReadable(resources['widget_' + key], resources['widget_' + key + '_soft']);
    }
  }
});
