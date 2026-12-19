import { ConfigurationConstant, common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export type ThemeSurfaceStyle = 'glass' | 'paper' | 'terminal' | 'soft';
export type ThemeBubbleStyle = 'tinted' | 'gradient' | 'outline';

export interface ThemePalette {
  accent: string;
  accentForeground: string;
  accentTint: string;
  canvas: string;
  auraTop: string;
  auraBottom: string;
  bubbleStart: string;
  bubbleEnd: string;
  bubbleBorder: string;
  codeBg: string;
  codeBorder: string;
  codeHeaderBg: string;
  cardBg: string;
  cardBorder: string;
  cardShadow: string;
}

export interface ThemeStyle {
  id: string;
  label: string;
  subtitle: string;
  styleTag: string;
  surface: ThemeSurfaceStyle;
  bubble: ThemeBubbleStyle;
  bubbleRadius: number;
  cardRadius: number;
  codeRadius: number;
  light: ThemePalette;
  dark: ThemePalette;
}

export interface AppearanceMode {
  id: string;
  label: string;
  colorMode: ConfigurationConstant.ColorMode;
}

export interface PureColorPreset {
  id: string;
  label: string;
  hue: number;
  swatchLight: string;
  swatchDark: string;
  light: ThemePalette;
  dark: ThemePalette;
}

export const PURE_THEME_PREFIX = 'pure:';
export const DEFAULT_PURE_THEME_ID = 'pure:porcelain';

export const PURE_COLOR_PRESETS: PureColorPreset[] = [
  {
    id: 'porcelain',
    label: '纸墨',
    hue: 215,
    swatchLight: '#F5F4ED',
    swatchDark: '#30302E',
    light: {
      accent: '#1B365D', accentForeground: '#FAF9F5', accentTint: '#E4ECF5',
      canvas: '#F5F4ED', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#E4ECF5', bubbleEnd: '#E4ECF5', bubbleBorder: '#D0DCE9',
      codeBg: '#FAF9F5', codeBorder: '#E5E3D8', codeHeaderBg: '#E8E6DC',
      cardBg: '#FFFAF9F5', cardBorder: '#E5E3D8', cardShadow: '#00000000'
    },
    dark: {
      accent: '#ACCAEE', accentForeground: '#141413', accentTint: '#253346',
      canvas: '#141413', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#253346', bubbleEnd: '#253346', bubbleBorder: '#384B65',
      codeBg: '#21211F', codeBorder: '#3D3D3A', codeHeaderBg: '#30302E',
      cardBg: '#FF21211F', cardBorder: '#3D3D3A', cardShadow: '#00000000'
    }
  },
  {
    id: 'oat',
    label: '燕麦米',
    hue: 34,
    swatchLight: '#E8DEC8',
    swatchDark: '#5A4D3E',
    light: {
      accent: '#876748', accentForeground: '#FFFFFF', accentTint: '#F2E9DC',
      canvas: '#F9F6F0', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#F2E9DB', bubbleEnd: '#F2E9DB', bubbleBorder: '#E0D1BC',
      codeBg: '#FDFBF7', codeBorder: '#E6DDD0', codeHeaderBg: '#F4EFE6',
      cardBg: '#F7FFFDF9', cardBorder: '#E7DED1', cardShadow: '#0E3F3120'
    },
    dark: {
      accent: '#D8B792', accentForeground: '#1B140E', accentTint: '#33291F',
      canvas: '#171411', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#312820', bubbleEnd: '#312820', bubbleBorder: '#4E4033',
      codeBg: '#1F1B17', codeBorder: '#362F28', codeHeaderBg: '#27221D',
      cardBg: '#EB201C18', cardBorder: '#3B332B', cardShadow: '#32000000'
    }
  },
  {
    id: 'sage',
    label: '青瓷绿',
    hue: 152,
    swatchLight: '#CFE0D6',
    swatchDark: '#3A5448',
    light: {
      accent: '#48705F', accentForeground: '#FFFFFF', accentTint: '#E2EFE8',
      canvas: '#F3F7F4', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#E2EFE7', bubbleEnd: '#E2EFE7', bubbleBorder: '#C7DDD0',
      codeBg: '#F9FCFA', codeBorder: '#D7E5DC', codeHeaderBg: '#ECF3EE',
      cardBg: '#F7FAFDFA', cardBorder: '#D8E5DD', cardShadow: '#0E1F3A2F'
    },
    dark: {
      accent: '#97C7B2', accentForeground: '#0F1A15', accentTint: '#1F312A',
      canvas: '#111715', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#1F3029', bubbleEnd: '#1F3029', bubbleBorder: '#354F44',
      codeBg: '#17201D', codeBorder: '#2A3B34', codeHeaderBg: '#1E2A25',
      cardBg: '#EB18211E', cardBorder: '#2E4039', cardShadow: '#32000000'
    }
  },
  {
    id: 'mist',
    label: '浅雾蓝',
    hue: 205,
    swatchLight: '#CEE0EE',
    swatchDark: '#354D61',
    light: {
      accent: '#456D8C', accentForeground: '#FFFFFF', accentTint: '#E1EEF7',
      canvas: '#F3F7FA', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#E2EEF7', bubbleEnd: '#E2EEF7', bubbleBorder: '#C5DBEC',
      codeBg: '#F9FCFE', codeBorder: '#D5E3EE', codeHeaderBg: '#EBF2F8',
      cardBg: '#F7FAFDFF', cardBorder: '#D6E4EE', cardShadow: '#0E1C364A'
    },
    dark: {
      accent: '#96C2E6', accentForeground: '#0E1720', accentTint: '#1E2F3E',
      canvas: '#10151B', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#1E2E3D', bubbleEnd: '#1E2E3D', bubbleBorder: '#344E66',
      codeBg: '#161E26', codeBorder: '#293847', codeHeaderBg: '#1C2630',
      cardBg: '#EB171F28', cardBorder: '#2D3E4E', cardShadow: '#32000000'
    }
  },
  {
    id: 'indigo',
    label: '静谧靛',
    hue: 228,
    swatchLight: '#D2DAF0',
    swatchDark: '#3B4666',
    light: {
      accent: '#4E5F8F', accentForeground: '#FFFFFF', accentTint: '#E4E9F7',
      canvas: '#F4F6FB', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#E5EAF7', bubbleEnd: '#E5EAF7', bubbleBorder: '#CBD4EC',
      codeBg: '#FAFBFD', codeBorder: '#D9DFEE', codeHeaderBg: '#EDF0F8',
      cardBg: '#F7FBFDFF', cardBorder: '#DAE0EE', cardShadow: '#0E202948'
    },
    dark: {
      accent: '#A4B5E6', accentForeground: '#101420', accentTint: '#222A40',
      canvas: '#11141C', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#222A3F', bubbleEnd: '#222A3F', bubbleBorder: '#3B4769',
      codeBg: '#171B26', codeBorder: '#2C3347', codeHeaderBg: '#1E2432',
      cardBg: '#EB181D28', cardBorder: '#31394F', cardShadow: '#32000000'
    }
  },
  {
    id: 'lotus',
    label: '藕荷紫',
    hue: 274,
    swatchLight: '#DFD5EA',
    swatchDark: '#4E405E',
    light: {
      accent: '#735B85', accentForeground: '#FFFFFF', accentTint: '#EFE8F5',
      canvas: '#F7F5FA', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#EFE8F5', bubbleEnd: '#EFE8F5', bubbleBorder: '#DCD0E8',
      codeBg: '#FCFAFE', codeBorder: '#E4DCEB', codeHeaderBg: '#F2EEF6',
      cardBg: '#F7FDFBFF', cardBorder: '#E5DDEC', cardShadow: '#0E332442'
    },
    dark: {
      accent: '#C7B0DB', accentForeground: '#18121E', accentTint: '#2E2538',
      canvas: '#151219', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#2D2437', bubbleEnd: '#2D2437', bubbleBorder: '#4A3C5A',
      codeBg: '#1C1822', codeBorder: '#342C3F', codeHeaderBg: '#241F2C',
      cardBg: '#EB1E1924', cardBorder: '#3A3146', cardShadow: '#32000000'
    }
  },
  {
    id: 'blush',
    label: '烟霞粉',
    hue: 346,
    swatchLight: '#EED7DC',
    swatchDark: '#5E3F47',
    light: {
      accent: '#9C5C6B', accentForeground: '#FFFFFF', accentTint: '#F6E6EA',
      canvas: '#FAF5F6', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#F6E7EA', bubbleEnd: '#F6E7EA', bubbleBorder: '#E8CDD3',
      codeBg: '#FEFAFB', codeBorder: '#ECDCDE', codeHeaderBg: '#F6EFF0',
      cardBg: '#F7FFFBFD', cardBorder: '#ECDDDF', cardShadow: '#0E42222B'
    },
    dark: {
      accent: '#E0A6B4', accentForeground: '#1F1216', accentTint: '#362429',
      canvas: '#181214', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#362328', bubbleEnd: '#362328', bubbleBorder: '#573B43',
      codeBg: '#21191C', codeBorder: '#3C2D32', codeHeaderBg: '#292024',
      cardBg: '#EB221A1D', cardBorder: '#433238', cardShadow: '#32000000'
    }
  },
  {
    id: 'apricot',
    label: '暖杏茶',
    hue: 22,
    swatchLight: '#F0DCCB',
    swatchDark: '#614839',
    light: {
      accent: '#9E6645', accentForeground: '#FFFFFF', accentTint: '#F7EAE0',
      canvas: '#FBF6F2', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#F7E9DF', bubbleEnd: '#F7E9DF', bubbleBorder: '#E9D0BE',
      codeBg: '#FEFCFA', codeBorder: '#ECDFD4', codeHeaderBg: '#F6EFE9',
      cardBg: '#F7FFFCFA', cardBorder: '#ECE0D6', cardShadow: '#0E452A18'
    },
    dark: {
      accent: '#E0AF8E', accentForeground: '#1E140E', accentTint: '#36271F',
      canvas: '#181311', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#36261E', bubbleEnd: '#36261E', bubbleBorder: '#573E31',
      codeBg: '#211A17', codeBorder: '#3C3029', codeHeaderBg: '#29211D',
      cardBg: '#EB221B18', cardBorder: '#42352E', cardShadow: '#32000000'
    }
  },
  {
    id: 'pine',
    label: '松霜青',
    hue: 184,
    swatchLight: '#CCE1E2',
    swatchDark: '#335052',
    light: {
      accent: '#3F6B6E', accentForeground: '#FFFFFF', accentTint: '#E0EFEF',
      canvas: '#F2F7F7', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#E1EFEF', bubbleEnd: '#E1EFEF', bubbleBorder: '#C4DEDE',
      codeBg: '#F9FCFC', codeBorder: '#D4E4E4', codeHeaderBg: '#EBF3F3',
      cardBg: '#F7FAFEFE', cardBorder: '#D5E5E5', cardShadow: '#0E1C383A'
    },
    dark: {
      accent: '#8FC3C7', accentForeground: '#0D191A', accentTint: '#1D3032',
      canvas: '#101617', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#1D3032', bubbleEnd: '#1D3032', bubbleBorder: '#335054',
      codeBg: '#161F20', codeBorder: '#28393B', codeHeaderBg: '#1C282A',
      cardBg: '#EB172021', cardBorder: '#2C3F41', cardShadow: '#32000000'
    }
  },
  {
    id: 'stone',
    label: '月岩灰',
    hue: 220,
    swatchLight: '#DFDFDC',
    swatchDark: '#484A4F',
    light: {
      accent: '#5A5E66', accentForeground: '#FFFFFF', accentTint: '#EAEBEC',
      canvas: '#F5F5F4', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#EAEBEC', bubbleEnd: '#EAEBEC', bubbleBorder: '#D5D7DA',
      codeBg: '#FAFAFA', codeBorder: '#E0E1E3', codeHeaderBg: '#EFEFF0',
      cardBg: '#F7FFFFFF', cardBorder: '#E0E1E2', cardShadow: '#0E24262A'
    },
    dark: {
      accent: '#B6BAC2', accentForeground: '#141517', accentTint: '#292B2F',
      canvas: '#141416', auraTop: '#00000000', auraBottom: '#00000000',
      bubbleStart: '#282A2E', bubbleEnd: '#282A2E', bubbleBorder: '#41444A',
      codeBg: '#1B1C1F', codeBorder: '#303237', codeHeaderBg: '#222428',
      cardBg: '#EB1C1D20', cardBorder: '#32343A', cardShadow: '#32000000'
    }
  }
];

export const THEME_STYLES: ThemeStyle[] = [
  {
    id: 'sakura',
    label: '落樱粉雪',
    subtitle: '樱瓣飘落 · 粉嫩甜软',
    styleTag: '樱花',
    surface: 'soft',
    bubble: 'gradient',
    bubbleRadius: 24,
    cardRadius: 22,
    codeRadius: 16,
    light: {
      accent: '#D84B84', accentForeground: '#FFFFFF', accentTint: '#FFE3EE',
      canvas: '#FFF6F9', auraTop: '#6EFFB7D5', auraBottom: '#5EFFD8E8',
      bubbleStart: '#FFDCEB', bubbleEnd: '#FFF0F6', bubbleBorder: '#FFAEC9',
      codeBg: '#FFF9FB', codeBorder: '#FAD0E0', codeHeaderBg: '#FFEBF3',
      cardBg: '#F4FFFBFD', cardBorder: '#FCD4E4', cardShadow: '#24EC689E'
    },
    dark: {
      accent: '#FFA8C8', accentForeground: '#26101B', accentTint: '#472335',
      canvas: '#1C1217', auraTop: '#52D95B8E', auraBottom: '#40C4749C',
      bubbleStart: '#4F253A', bubbleEnd: '#412138', bubbleBorder: '#944A6E',
      codeBg: '#251820', codeBorder: '#4F2E40', codeHeaderBg: '#321F2A',
      cardBg: '#E6261821', cardBorder: '#63374E', cardShadow: '#44000000'
    }
  },
  {
    id: 'sunset',
    label: '落日橘海',
    subtitle: '加州海岸 · 夕阳碎波',
    styleTag: '霞光',
    surface: 'glass',
    bubble: 'gradient',
    bubbleRadius: 20,
    cardRadius: 18,
    codeRadius: 14,
    light: {
      accent: '#B2461C', accentForeground: '#FFFFFF', accentTint: '#FDE7DA',
      canvas: '#FDF6F2', auraTop: '#48FFB88C', auraBottom: '#3CFF9EB5',
      bubbleStart: '#FDE6D8', bubbleEnd: '#FCE1E6', bubbleBorder: '#F5CBB6',
      codeBg: '#FFFDFB', codeBorder: '#EEDAD0', codeHeaderBg: '#FAF0E8',
      cardBg: '#EBFFFDFB', cardBorder: '#EED9CE', cardShadow: '#146E361E'
    },
    dark: {
      accent: '#FFB28A', accentForeground: '#15191C', accentTint: '#47281C',
      canvas: '#1A1210', auraTop: '#3A8C3D1F', auraBottom: '#30782442',
      bubbleStart: '#47271B', bubbleEnd: '#45222E', bubbleBorder: '#703D2B',
      codeBg: '#231917', codeBorder: '#3D2B26', codeHeaderBg: '#2C1F1C',
      cardBg: '#CC231917', cardBorder: '#57362C', cardShadow: '#48000000'
    }
  },
  {
    id: 'graphite',
    label: '水墨石墨',
    subtitle: '宣纸山水 · 苍松孤舟',
    styleTag: '国风',
    surface: 'paper',
    bubble: 'gradient',
    bubbleRadius: 16,
    cardRadius: 14,
    codeRadius: 10,
    light: {
      accent: '#34424E', accentForeground: '#FFFFFF', accentTint: '#E5E9EC',
      canvas: '#F6F5F0', auraTop: '#2AC2C6C2', auraBottom: '#26B6BFC7',
      bubbleStart: '#E8ECEE', bubbleEnd: '#F2F1EA', bubbleBorder: '#CDD4D9',
      codeBg: '#FAF9F4', codeBorder: '#DCDCD4', codeHeaderBg: '#EFEFE8',
      cardBg: '#F2FAF9F5', cardBorder: '#D8D9D2', cardShadow: '#122B353E'
    },
    dark: {
      accent: '#CFD8E2', accentForeground: '#121519', accentTint: '#262E37',
      canvas: '#111317', auraTop: '#283F4C5B', auraBottom: '#222F3A47',
      bubbleStart: '#262E38', bubbleEnd: '#1E252D', bubbleBorder: '#424E5C',
      codeBg: '#171B21', codeBorder: '#2C343F', codeHeaderBg: '#1E242C',
      cardBg: '#E6181C22', cardBorder: '#343E4A', cardShadow: '#3A000000'
    }
  },
  {
    id: 'jellyfish',
    label: '深海秘境',
    subtitle: '荧光水母 · 鲸鲼游弋',
    styleTag: '深海',
    surface: 'glass',
    bubble: 'gradient',
    bubbleRadius: 22,
    cardRadius: 20,
    codeRadius: 14,
    light: {
      accent: '#0E6888', accentForeground: '#FFFFFF', accentTint: '#D8EFF9',
      canvas: '#F1F8FC', auraTop: '#469BE2FA', auraBottom: '#3CB2D6FF',
      bubbleStart: '#D8F0FA', bubbleEnd: '#E7F3FD', bubbleBorder: '#A9D9EE',
      codeBg: '#F8FCFF', codeBorder: '#CEE5F2', codeHeaderBg: '#E8F4FA',
      cardBg: '#EBF8FCFF', cardBorder: '#CBE3F1', cardShadow: '#160E5270'
    },
    dark: {
      accent: '#82E1F7', accentForeground: '#081622', accentTint: '#163148',
      canvas: '#0A1220', auraTop: '#381B5A7E', auraBottom: '#3029437A',
      bubbleStart: '#16334A', bubbleEnd: '#1C294A', bubbleBorder: '#346689',
      codeBg: '#101B2D', codeBorder: '#243A57', codeHeaderBg: '#16243A',
      cardBg: '#CC101B2E', cardBorder: '#2B4666', cardShadow: '#4A000000'
    }
  },
  {
    id: 'sahara',
    label: '撒哈拉篝火',
    subtitle: '沙丘星夜 · 暖火微光',
    styleTag: '星夜',
    surface: 'paper',
    bubble: 'gradient',
    bubbleRadius: 18,
    cardRadius: 16,
    codeRadius: 12,
    light: {
      accent: '#A8491C', accentForeground: '#FFFFFF', accentTint: '#FBE5D4',
      canvas: '#FBF5EC', auraTop: '#44F6C798', auraBottom: '#38E8B088',
      bubbleStart: '#FAE3D0', bubbleEnd: '#F7ECD9', bubbleBorder: '#EBC2A2',
      codeBg: '#FEFAF4', codeBorder: '#EAD8C4', codeHeaderBg: '#F6EADF',
      cardBg: '#F0FDF9F2', cardBorder: '#E6D4C0', cardShadow: '#165E2C12'
    },
    dark: {
      accent: '#FFB584', accentForeground: '#1F120A', accentTint: '#3E251A',
      canvas: '#121118', auraTop: '#364A325C', auraBottom: '#346E361E',
      bubbleStart: '#3D261C', bubbleEnd: '#2A2233', bubbleBorder: '#734632',
      codeBg: '#1A1822', codeBorder: '#352E40', codeHeaderBg: '#231F2C',
      cardBg: '#E61A1822', cardBorder: '#43384C', cardShadow: '#48000000'
    }
  }
];

export const APPEARANCE_MODES: AppearanceMode[] = [
  { id: 'system', label: '跟随系统', colorMode: ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET },
  { id: 'light', label: '浅色', colorMode: ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT },
  { id: 'dark', label: '深色', colorMode: ConfigurationConstant.ColorMode.COLOR_MODE_DARK }
];

function clampHue(hue: number): number {
  const rounded = Math.round(hue);
  return ((rounded % 360) + 360) % 360;
}

function byteToHex(value: number): string {
  const clamped = Math.max(0, Math.min(255, Math.round(value)));
  return clamped.toString(16).toUpperCase().padStart(2, '0');
}

function hslToRgbHex(hue: number, saturation: number, lightness: number): string {
  const h = clampHue(hue) / 360;
  const s = Math.max(0, Math.min(100, saturation)) / 100;
  const l = Math.max(0, Math.min(100, lightness)) / 100;
  if (s === 0) {
    const g = byteToHex(l * 255);
    return `${g}${g}${g}`;
  }
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  const p = 2 * l - q;
  const channel = (tRaw: number): number => {
    let t = tRaw;
    if (t < 0) t += 1;
    if (t > 1) t -= 1;
    if (t < 1 / 6) return p + (q - p) * 6 * t;
    if (t < 1 / 2) return q;
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
    return p;
  };
  return `${byteToHex(channel(h + 1 / 3) * 255)}${byteToHex(channel(h) * 255)}${byteToHex(channel(h - 1 / 3) * 255)}`;
}

function hslHex(hue: number, saturation: number, lightness: number, alpha: string = ''): string {
  return `#${alpha}${hslToRgbHex(hue, saturation, lightness)}`;
}

function parseCustomPureHue(id: string): number | undefined {
  if (!id.startsWith(`${PURE_THEME_PREFIX}h`)) return undefined;
  const raw = id.slice(PURE_THEME_PREFIX.length + 1);
  if (!/^\d{1,3}$/.test(raw)) return undefined;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < 0 || value > 359) return undefined;
  return value;
}

function buildCustomPurePalette(hue: number, darkMode: boolean): ThemePalette {
  if (darkMode) {
    return {
      accent: hslHex(hue, 40, 72),
      accentForeground: hslHex(hue, 24, 10),
      accentTint: hslHex(hue, 24, 19),
      canvas: hslHex(hue, 16, 9),
      auraTop: '#00000000',
      auraBottom: '#00000000',
      bubbleStart: hslHex(hue, 24, 20),
      bubbleEnd: hslHex(hue, 24, 20),
      bubbleBorder: hslHex(hue, 26, 32),
      codeBg: hslHex(hue, 16, 12.5),
      codeBorder: hslHex(hue, 18, 23),
      codeHeaderBg: hslHex(hue, 18, 16),
      cardBg: hslHex(hue, 16, 13, 'EB'),
      cardBorder: hslHex(hue, 20, 26),
      cardShadow: '#32000000'
    };
  }
  return {
    accent: hslHex(hue, 34, 41),
    accentForeground: '#FFFFFF',
    accentTint: hslHex(hue, 36, 91),
    canvas: hslHex(hue, 22, 96.5),
    auraTop: '#00000000',
    auraBottom: '#00000000',
    bubbleStart: hslHex(hue, 34, 91.5),
    bubbleEnd: hslHex(hue, 34, 91.5),
    bubbleBorder: hslHex(hue, 30, 82),
    codeBg: hslHex(hue, 18, 98.5),
    codeBorder: hslHex(hue, 22, 87),
    codeHeaderBg: hslHex(hue, 22, 93.5),
    cardBg: hslHex(hue, 16, 99, 'F7'),
    cardBorder: hslHex(hue, 22, 87),
    cardShadow: hslHex(hue, 26, 22, '0E')
  };
}

export function pureThemeIdFromHue(hue: number): string {
  return `${PURE_THEME_PREFIX}h${clampHue(hue)}`;
}

export function pureSwatchForHue(hue: number, darkMode: boolean): string {
  return darkMode ? hslHex(hue, 28, 34) : hslHex(hue, 32, 85);
}

export function purePresetForId(id: string): PureColorPreset | undefined {
  if (!id.startsWith(PURE_THEME_PREFIX)) return undefined;
  const key = id.slice(PURE_THEME_PREFIX.length);
  return PURE_COLOR_PRESETS.find((item: PureColorPreset): boolean => item.id === key);
}

export function isCustomPureTheme(id: string): boolean {
  return parseCustomPureHue(id) !== undefined;
}

export function isPureTheme(id: string): boolean {
  return purePresetForId(id) !== undefined || parseCustomPureHue(id) !== undefined;
}

export function pureColorHue(id: string): number {
  const custom = parseCustomPureHue(id);
  if (custom !== undefined) return custom;
  const preset = purePresetForId(id);
  return preset ? preset.hue : PURE_COLOR_PRESETS[0].hue;
}

function resolvePureThemeStyle(id: string): ThemeStyle | undefined {
  const preset = purePresetForId(id);
  if (preset) {
    // Preserve the synced porcelain id when upgrading the default paper style.
    const kami = id === DEFAULT_PURE_THEME_ID;
    return {
      id: `${PURE_THEME_PREFIX}${preset.id}`,
      label: kami ? '纸墨 · Kami' : `纯色素雅 · ${preset.label}`,
      subtitle: kami ? '暖纸底 · 墨蓝与宋体' : '淡雅纯色 · 无壁纸干扰',
      styleTag: '纯色',
      surface: 'paper',
      bubble: 'tinted',
      bubbleRadius: kami ? 10 : 18,
      cardRadius: kami ? 8 : 16,
      codeRadius: kami ? 6 : 12,
      light: preset.light,
      dark: preset.dark
    };
  }
  const customHue = parseCustomPureHue(id);
  if (customHue !== undefined) {
    return {
      id: pureThemeIdFromHue(customHue),
      label: '纯色素雅 · 自定义',
      subtitle: '淡雅纯色 · 自定义选色',
      styleTag: '纯色',
      surface: 'paper',
      bubble: 'tinted',
      bubbleRadius: 18,
      cardRadius: 16,
      codeRadius: 12,
      light: buildCustomPurePalette(customHue, false),
      dark: buildCustomPurePalette(customHue, true)
    };
  }
  return undefined;
}

export function themeStyle(id: string): ThemeStyle {
  const pure = resolvePureThemeStyle(id);
  if (pure) return pure;
  return THEME_STYLES.find((item: ThemeStyle): boolean => item.id === id) ?? THEME_STYLES[0];
}

export function themePalette(id: string, darkMode: boolean): ThemePalette {
  const style = themeStyle(id);
  return darkMode ? style.dark : style.light;
}

export function themeCanvasColor(style: ThemeStyle, darkMode: boolean): string {
  return darkMode ? style.dark.canvas : style.light.canvas;
}

export function canvasFadeStops(canvasHex: string): [ResourceColor, number][] {
  const rgb = canvasHex.startsWith('#') ? canvasHex.slice(1) : canvasHex;
  return [
    [`#FA${rgb}`, 0],
    [`#D9${rgb}`, 0.55],
    [`#44${rgb}`, 0.85],
    [`#00${rgb}`, 1]
  ];
}

export function appearanceMode(id: string): AppearanceMode {
  return APPEARANCE_MODES.find((item: AppearanceMode): boolean => item.id === id) ?? APPEARANCE_MODES[0];
}

export const THEME_MOTION_SETTING = 'theme_motion_enabled';

export function openSettings(context: common.Context): preferences.Preferences {
  return preferences.getPreferencesSync(context, { name: 'pigo_settings' });
}
