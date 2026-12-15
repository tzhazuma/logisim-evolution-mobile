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
  label: '#cbd5e1'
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
  label: '#0f172a'
};

export function paletteFor(light: boolean): PreferencePalette {
  return light ? LIGHT_PREFERENCE_PALETTE : DARK_PREFERENCE_PALETTE;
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
