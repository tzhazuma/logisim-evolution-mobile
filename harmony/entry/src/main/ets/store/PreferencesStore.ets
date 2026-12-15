import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';

export const PREF_STORE_NAME: string = 'logisim_mobile_preferences';

export const PREF_KEY_LANGUAGE: string = 'pref_language';
export const PREF_KEY_THEME: string = 'pref_theme';
export const PREF_KEY_SIM_SPEED: string = 'pref_sim_speed';
export const PREF_KEY_SHOW_PIN_VALUES: string = 'pref_show_pin_values';
export const PREF_KEY_SHOW_WIRE_VALUES: string = 'pref_show_wire_values';
export const PREF_KEY_VHDL_SIM_PATH: string = 'pref_vhdl_sim_path';
export const PREF_KEY_YOSYS_PATH: string = 'pref_yosys_path';
export const PREF_KEY_FPGA_TOOLS_PATH: string = 'pref_fpga_tools_path';
export const PREF_KEY_EXPERIMENTAL_FEATURES: string = 'pref_experimental_features';
export const PREF_KEY_SHOW_GRID: string = 'pref_show_grid';
export const PREF_KEY_SNAP_TO_GRID: string = 'pref_snap_to_grid';
export const PREF_KEY_GRID_SIZE: string = 'pref_grid_size';
export const PREF_KEY_AUTOSAVE_INTERVAL: string = 'pref_autosave_interval';

export const PREF_LANGUAGE_SYSTEM: string = 'system';
export const PREF_LANGUAGE_ZH: string = 'zh';
export const PREF_LANGUAGE_EN: string = 'en';
export const PREF_DEFAULT_LANGUAGE: string = PREF_LANGUAGE_SYSTEM;

export const PREF_THEME_DARK: string = 'dark';
export const PREF_THEME_LIGHT: string = 'light';
export const PREF_THEME_SYSTEM: string = 'system';
export const PREF_DEFAULT_THEME: string = PREF_THEME_DARK;

export const PREF_SPEED_LABELS: string[] = ['0.5x', '1x', '2x', '4x'];
export const PREF_SPEED_VALUES: number[] = [0.5, 1, 2, 4];
export const PREF_DEFAULT_SIM_SPEED_INDEX: number = 1;

export const PREF_DEFAULT_SHOW_PIN_VALUES: boolean = true;
export const PREF_DEFAULT_SHOW_WIRE_VALUES: boolean = true;
export const PREF_DEFAULT_EXPERIMENTAL_FEATURES: boolean = false;

export const PREF_DEFAULT_SHOW_GRID: boolean = true;
export const PREF_DEFAULT_SNAP_TO_GRID: boolean = true;
export const PREF_GRID_SIZES: number[] = [10, 20];
export const PREF_GRID_SIZE_LABELS: string[] = ['10 px', '20 px'];
export const PREF_DEFAULT_GRID_SIZE_INDEX: number = 0;

export const PREF_AUTOSAVE_INTERVAL_LABELS: string[] =
  ['默认', '15 秒', '30 秒', '60 秒', '关闭'];
// 0 = legacy debounce default; 4 = effectively off (24h) while hide/page flushes still save.
export const PREF_AUTOSAVE_INTERVAL_MILLIS: number[] =
  [0, 15000, 30000, 60000, 86400000];
export const PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX: number = 0;

/**
 * Preferences-backed application settings. Circuit data lives in
 * CircuitStore; these settings use their own preferences file.
 */
export class PreferencesStore {
  private prefs: preferences.Preferences | null = null;

  open(context: common.Context | undefined): void {
    if (context === undefined || this.prefs !== null) {
      return;
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: PREF_STORE_NAME });
    } catch (err) {
      this.prefs = null;
    }
  }

  isOpen(): boolean {
    return this.prefs !== null;
  }

  getLanguage(): string {
    return PreferencesStore.normalizeLanguage(this.readString(PREF_KEY_LANGUAGE, PREF_DEFAULT_LANGUAGE));
  }

  setLanguage(language: string): boolean {
    return this.writeString(PREF_KEY_LANGUAGE, PreferencesStore.normalizeLanguage(language));
  }

  getTheme(): string {
    return PreferencesStore.normalizeTheme(this.readString(PREF_KEY_THEME, PREF_DEFAULT_THEME));
  }

  setTheme(theme: string): boolean {
    return this.writeString(PREF_KEY_THEME, PreferencesStore.normalizeTheme(theme));
  }

  getSimSpeedIndex(): number {
    const stored: number = this.readNumber(PREF_KEY_SIM_SPEED, PREF_DEFAULT_SIM_SPEED_INDEX);
    return PreferencesStore.clampSpeedIndex(Math.floor(stored));
  }

  setSimSpeedIndex(index: number): boolean {
    const next: number = PreferencesStore.clampSpeedIndex(Math.floor(index));
    return this.writeNumber(PREF_KEY_SIM_SPEED, next);
  }

  getDefaultSimSpeed(): number {
    return PREF_SPEED_VALUES[this.getSimSpeedIndex()];
  }

  getShowPinValues(): boolean {
    return this.readBoolean(PREF_KEY_SHOW_PIN_VALUES, PREF_DEFAULT_SHOW_PIN_VALUES);
  }

  setShowPinValues(show: boolean): boolean {
    return this.writeBoolean(PREF_KEY_SHOW_PIN_VALUES, show);
  }

  getShowWireValues(): boolean {
    return this.readBoolean(PREF_KEY_SHOW_WIRE_VALUES, PREF_DEFAULT_SHOW_WIRE_VALUES);
  }

  setShowWireValues(show: boolean): boolean {
    return this.writeBoolean(PREF_KEY_SHOW_WIRE_VALUES, show);
  }

  getVhdlSimulatorPath(): string {
    return this.readString(PREF_KEY_VHDL_SIM_PATH, '');
  }

  setVhdlSimulatorPath(path: string): boolean {
    return this.writeString(PREF_KEY_VHDL_SIM_PATH, PreferencesStore.normalizePath(path));
  }

  getYosysPath(): string {
    return this.readString(PREF_KEY_YOSYS_PATH, '');
  }

  setYosysPath(path: string): boolean {
    return this.writeString(PREF_KEY_YOSYS_PATH, PreferencesStore.normalizePath(path));
  }

  getFpgaToolsPath(): string {
    return this.readString(PREF_KEY_FPGA_TOOLS_PATH, '');
  }

  setFpgaToolsPath(path: string): boolean {
    return this.writeString(PREF_KEY_FPGA_TOOLS_PATH, PreferencesStore.normalizePath(path));
  }

  getExperimentalFeatures(): boolean {
    return this.readBoolean(PREF_KEY_EXPERIMENTAL_FEATURES, PREF_DEFAULT_EXPERIMENTAL_FEATURES);
  }

  setExperimentalFeatures(enabled: boolean): boolean {
    return this.writeBoolean(PREF_KEY_EXPERIMENTAL_FEATURES, enabled);
  }

  getShowGrid(): boolean {
    return this.readBoolean(PREF_KEY_SHOW_GRID, PREF_DEFAULT_SHOW_GRID);
  }

  setShowGrid(show: boolean): boolean {
    return this.writeBoolean(PREF_KEY_SHOW_GRID, show);
  }

  getSnapToGrid(): boolean {
    return this.readBoolean(PREF_KEY_SNAP_TO_GRID, PREF_DEFAULT_SNAP_TO_GRID);
  }

  setSnapToGrid(snap: boolean): boolean {
    return this.writeBoolean(PREF_KEY_SNAP_TO_GRID, snap);
  }

  getGridSizeIndex(): number {
    const stored: number = this.readNumber(PREF_KEY_GRID_SIZE, PREF_DEFAULT_GRID_SIZE_INDEX);
    return PreferencesStore.clampGridSizeIndex(Math.floor(stored));
  }

  setGridSizeIndex(index: number): boolean {
    return this.writeNumber(PREF_KEY_GRID_SIZE,
      PreferencesStore.clampGridSizeIndex(Math.floor(index)));
  }

  getGridSize(): number {
    return PREF_GRID_SIZES[this.getGridSizeIndex()];
  }

  getAutoSaveIntervalIndex(): number {
    const stored: number = this.readNumber(PREF_KEY_AUTOSAVE_INTERVAL,
      PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX);
    return PreferencesStore.clampAutoSaveIntervalIndex(Math.floor(stored));
  }

  setAutoSaveIntervalIndex(index: number): boolean {
    return this.writeNumber(PREF_KEY_AUTOSAVE_INTERVAL,
      PreferencesStore.clampAutoSaveIntervalIndex(Math.floor(index)));
  }

  getAutoSaveDelayMs(legacyDefaultMs: number): number {
    const index: number = this.getAutoSaveIntervalIndex();
    if (index === 0) {
      return legacyDefaultMs;
    }
    return PREF_AUTOSAVE_INTERVAL_MILLIS[index];
  }

  resetToDefaults(): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.clearSync();
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }

  resolveEffectiveLanguage(): string {
    const language: string = this.getLanguage();
    if (language === PREF_LANGUAGE_ZH || language === PREF_LANGUAGE_EN) {
      return language;
    }
    try {
      const systemLanguage: string = i18n.System.getSystemLanguage();
      if (systemLanguage.toLowerCase().startsWith('zh')) {
        return PREF_LANGUAGE_ZH;
      }
      return PREF_LANGUAGE_EN;
    } catch (err) {
      return PREF_LANGUAGE_ZH;
    }
  }

  resolveEffectiveTheme(context: common.Context | undefined): string {
    const theme: string = this.getTheme();
    if (theme === PREF_THEME_LIGHT || theme === PREF_THEME_DARK) {
      return theme;
    }
    return PreferencesStore.resolveSystemTheme(context);
  }

  static resolveSystemTheme(context: common.Context | undefined): string {
    if (context !== undefined) {
      try {
        const config = context.resourceManager.getConfigurationSync();
        if ((config.colorMode as number) === 1) {
          return PREF_THEME_LIGHT;
        }
        return PREF_THEME_DARK;
      } catch (err) {
        return PREF_THEME_DARK;
      }
    }
    return PREF_THEME_DARK;
  }

  static normalizeLanguage(language: string): string {
    if (language === PREF_LANGUAGE_ZH || language === PREF_LANGUAGE_EN ||
      language === PREF_LANGUAGE_SYSTEM) {
      return language;
    }
    return PREF_DEFAULT_LANGUAGE;
  }

  static normalizeTheme(theme: string): string {
    if (theme === PREF_THEME_DARK || theme === PREF_THEME_LIGHT ||
      theme === PREF_THEME_SYSTEM) {
      return theme;
    }
    return PREF_DEFAULT_THEME;
  }

  static clampSpeedIndex(index: number): number {
    if (!Number.isFinite(index)) {
      return PREF_DEFAULT_SIM_SPEED_INDEX;
    }
    const rounded: number = Math.floor(index);
    if (rounded < 0 || rounded >= PREF_SPEED_VALUES.length) {
      return PREF_DEFAULT_SIM_SPEED_INDEX;
    }
    return rounded;
  }

  static clampGridSizeIndex(index: number): number {
    if (!Number.isFinite(index)) {
      return PREF_DEFAULT_GRID_SIZE_INDEX;
    }
    const rounded: number = Math.floor(index);
    if (rounded < 0 || rounded >= PREF_GRID_SIZES.length) {
      return PREF_DEFAULT_GRID_SIZE_INDEX;
    }
    return rounded;
  }

  static clampAutoSaveIntervalIndex(index: number): number {
    if (!Number.isFinite(index)) {
      return PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX;
    }
    const rounded: number = Math.floor(index);
    if (rounded < 0 || rounded >= PREF_AUTOSAVE_INTERVAL_LABELS.length) {
      return PREF_DEFAULT_AUTOSAVE_INTERVAL_INDEX;
    }
    return rounded;
  }

  private static normalizePath(path: string): string {
    return typeof path === 'string' ? path.trim() : '';
  }

  private readString(key: string, fallback: string): string {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const value = this.prefs.getSync(key, fallback);
      if (typeof value === 'string') {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  private writeString(key: string, value: string): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }

  private readBoolean(key: string, fallback: boolean): boolean {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const value = this.prefs.getSync(key, fallback);
      if (typeof value === 'boolean') {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  private writeBoolean(key: string, value: boolean): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }

  private readNumber(key: string, fallback: number): number {
    if (this.prefs === null) {
      return fallback;
    }
    try {
      const value = this.prefs.getSync(key, fallback);
      if (typeof value === 'number' && Number.isFinite(value)) {
        return value;
      }
    } catch (err) {
      return fallback;
    }
    return fallback;
  }

  private writeNumber(key: string, value: number): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }
}
