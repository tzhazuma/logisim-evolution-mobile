import { common } from '@kit.AbilityKit';
import {
  PREF_GRID_SIZES,
  PREF_LANGUAGE_EN,
  PREF_THEME_LIGHT,
  PreferencesStore
} from '../store/PreferencesStore';

export interface PreferencePalette {
  light: boolean;
  bg: string;
  panel: string;
  card: string;
  border: string;
  text: string;
  muted: string;
  canvasBg: string;
  grid: string;
  componentFill: string;
  componentStroke: string;
  label: string;
  dialogBg: string;
  overlayBg: string;
  inputBg: string;
  controlBg: string;
  placeholder: string;
  onAccent: string;
  accent: string;
}

/** Palette slice for dialogs/sheets/modals and dialog-hosted dynamic rows. */
export interface DialogPalette {
  bg: string;
  surface: string;
  border: string;
  text: string;
  muted: string;
  buttonText: string;
  inputBg: string;
  overlay: string;
}

export const DARK_PREFERENCE_PALETTE: PreferencePalette = {
  light: false,
  bg: '#050a12',
  panel: '#0a1322',
  card: '#111c2e',
  border: '#23334d',
  text: '#e2e8f0',
  muted: '#94a3b8',
  canvasBg: '#070d17',
  grid: '#101a2b',
  componentFill: '#16233a',
  componentStroke: '#94a3b8',
  label: '#cbd5e1',
  dialogBg: '#111c2e',
  overlayBg: '#050a12',
  inputBg: '#16233a',
  controlBg: '#16233a',
  placeholder: '#64748b',
  onAccent: '#0b1220',
  accent: '#38bdf8'
};

export const LIGHT_PREFERENCE_PALETTE: PreferencePalette = {
  light: true,
  bg: '#f1f5f9',
  panel: '#ffffff',
  card: '#ffffff',
  border: '#cbd5e1',
  text: '#0f172a',
  muted: '#475569',
  canvasBg: '#f8fafc',
  grid: '#cbd5e1',
  componentFill: '#ffffff',
  componentStroke: '#64748b',
  label: '#0f172a',
  dialogBg: '#ffffff',
  overlayBg: '#f1f5f9',
  inputBg: '#ffffff',
  controlBg: '#e2e8f0',
  placeholder: '#64748b',
  onAccent: '#0b1220',
  accent: '#0284c7'
};

export function paletteFor(light: boolean): PreferencePalette {
  return light ? LIGHT_PREFERENCE_PALETTE : DARK_PREFERENCE_PALETTE;
}

/** Dialog/sheet/modal palette derived from the active preference palette. */
export function dialogPaletteFor(light: boolean): DialogPalette {
  const palette: PreferencePalette = paletteFor(light);
  return {
    bg: palette.bg,
    surface: palette.dialogBg,
    border: palette.border,
    text: palette.text,
    muted: palette.muted,
    buttonText: palette.accent,
    inputBg: palette.inputBg,
    overlay: palette.overlayBg
  };
}

export function resolveLightMode(store: PreferencesStore, context: common.Context | undefined): boolean {
  return store.resolveEffectiveTheme(context) === PREF_THEME_LIGHT;
}

export function isEnglishLanguage(store: PreferencesStore): boolean {
  return store.resolveEffectiveLanguage() === PREF_LANGUAGE_EN;
}

export function resolveGridSize(store: PreferencesStore): number {
  return store.getGridSize();
}

export function experimentalEntriesEnabled(store: PreferencesStore): boolean {
  return store.getExperimentalFeatures();
}

export const DEFAULT_GRID_SIZE: number = PREF_GRID_SIZES[0];

export function pickLocalized(english: boolean, zh: string, en: string): string {
  return english ? en : zh;
}

/** Store-based localized selection; safe when no store/preference is available. */
export function bilingual(store: PreferencesStore, zh: string, en: string): string {
  return isEnglishLanguage(store) ? en : zh;
}

/** Localizes a common diagnostic/status key phrase (zh/en) from a store. */
export function diagnosticText(store: PreferencesStore, keyZh: string, keyEn: string,
  detail: string): string {
  return isEnglishLanguage(store) ? `${keyEn}${detail}` : `${keyZh}${detail}`;
}
