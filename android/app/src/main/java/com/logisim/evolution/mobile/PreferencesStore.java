package com.logisim.evolution.mobile;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;

import java.util.Locale;

/**
 * SharedPreferences-backed application preferences for the mobile app.
 *
 * <p>Owns language, theme, default simulation speed, simulation display toggles,
 * external tool paths, experimental features, canvas/editor defaults (grid, snap,
 * grid size) and the auto-save interval. All getters fall back to defaults when
 * the stored value is missing or invalid.
 */
public final class PreferencesStore {

    public static final String PREFS_NAME = "logisim_mobile_preferences";

    public static final String KEY_LANGUAGE = "pref_language";
    public static final String KEY_THEME = "pref_theme";
    public static final String KEY_SIM_SPEED = "pref_sim_speed";
    public static final String KEY_SHOW_PIN_VALUES = "pref_show_pin_values";
    public static final String KEY_SHOW_WIRE_VALUES = "pref_show_wire_values";
    public static final String KEY_VHDL_SIM_PATH = "pref_vhdl_sim_path";
    public static final String KEY_YOSYS_PATH = "pref_yosys_path";
    public static final String KEY_FPGA_TOOLS_PATH = "pref_fpga_tools_path";
    public static final String KEY_EXPERIMENTAL_FEATURES = "pref_experimental_features";
    public static final String KEY_SHOW_GRID = "pref_show_grid";
    public static final String KEY_SNAP_TO_GRID = "pref_snap_to_grid";
    public static final String KEY_GRID_SIZE = "pref_grid_size";
    public static final String KEY_AUTOSAVE_INTERVAL = "pref_autosave_interval";

    public static final String LANGUAGE_SYSTEM = "system";
    public static final String LANGUAGE_ZH = "zh";
    public static final String LANGUAGE_EN = "en";
    public static final String DEFAULT_LANGUAGE = LANGUAGE_SYSTEM;

    public static final String THEME_DARK = "dark";
    public static final String THEME_LIGHT = "light";
    public static final String THEME_SYSTEM = "system";
    public static final String DEFAULT_THEME = THEME_DARK;

    public static final String[] SPEED_LABELS = {"0.5x", "1x", "2x", "4x"};
    public static final double[] SPEED_VALUES = {0.5, 1.0, 2.0, 4.0};
    public static final int DEFAULT_SIM_SPEED_INDEX = 1;

    public static final boolean DEFAULT_SHOW_PIN_VALUES = true;
    public static final boolean DEFAULT_SHOW_WIRE_VALUES = true;
    public static final boolean DEFAULT_EXPERIMENTAL_FEATURES = false;

    public static final boolean DEFAULT_SHOW_GRID = true;
    public static final boolean DEFAULT_SNAP_TO_GRID = true;
    public static final int[] GRID_SIZES = {10, 20};
    public static final String[] GRID_SIZE_LABELS = {"10 px", "20 px"};
    public static final int DEFAULT_GRID_SIZE_INDEX = 0;

    public static final String[] AUTOSAVE_INTERVAL_LABELS =
            {"默认", "15 秒", "30 秒", "60 秒", "关闭"};
    /** 0 = legacy debounce default; 4 = effectively off (24h) while lifecycle flushes save. */
    public static final long[] AUTOSAVE_INTERVAL_MILLIS =
            {0L, 15_000L, 30_000L, 60_000L, 86_400_000L};
    public static final int DEFAULT_AUTOSAVE_INTERVAL_INDEX = 0;

    private final SharedPreferences prefs;

    public PreferencesStore(Context context) {
        this.prefs = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    public String getLanguage() {
        final String value = prefs.getString(KEY_LANGUAGE, DEFAULT_LANGUAGE);
        if (LANGUAGE_ZH.equals(value) || LANGUAGE_EN.equals(value)
                || LANGUAGE_SYSTEM.equals(value)) {
            return value;
        }
        return DEFAULT_LANGUAGE;
    }

    public void setLanguage(String language) {
        prefs.edit().putString(KEY_LANGUAGE, normalizeLanguage(language)).apply();
    }

    public String getTheme() {
        final String value = prefs.getString(KEY_THEME, DEFAULT_THEME);
        if (THEME_DARK.equals(value) || THEME_LIGHT.equals(value)
                || THEME_SYSTEM.equals(value)) {
            return value;
        }
        return DEFAULT_THEME;
    }

    public void setTheme(String theme) {
        prefs.edit().putString(KEY_THEME, normalizeTheme(theme)).apply();
    }

    public int getSimSpeedIndex() {
        final int value = prefs.getInt(KEY_SIM_SPEED, DEFAULT_SIM_SPEED_INDEX);
        if (value < 0 || value >= SPEED_VALUES.length) {
            return DEFAULT_SIM_SPEED_INDEX;
        }
        return value;
    }

    public void setSimSpeedIndex(int index) {
        prefs.edit().putInt(KEY_SIM_SPEED, clampSpeedIndex(index)).apply();
    }

    /** Default simulation speed multiplier (0.5, 1, 2 or 4). */
    public double getDefaultSimSpeed() {
        return SPEED_VALUES[getSimSpeedIndex()];
    }

    public boolean getShowPinValues() {
        return prefs.getBoolean(KEY_SHOW_PIN_VALUES, DEFAULT_SHOW_PIN_VALUES);
    }

    public void setShowPinValues(boolean show) {
        prefs.edit().putBoolean(KEY_SHOW_PIN_VALUES, show).apply();
    }

    public boolean getShowWireValues() {
        return prefs.getBoolean(KEY_SHOW_WIRE_VALUES, DEFAULT_SHOW_WIRE_VALUES);
    }

    public void setShowWireValues(boolean show) {
        prefs.edit().putBoolean(KEY_SHOW_WIRE_VALUES, show).apply();
    }

    public String getVhdlSimulatorPath() {
        return prefs.getString(KEY_VHDL_SIM_PATH, "");
    }

    public void setVhdlSimulatorPath(String path) {
        prefs.edit().putString(KEY_VHDL_SIM_PATH, normalizePath(path)).apply();
    }

    public String getYosysPath() {
        return prefs.getString(KEY_YOSYS_PATH, "");
    }

    public void setYosysPath(String path) {
        prefs.edit().putString(KEY_YOSYS_PATH, normalizePath(path)).apply();
    }

    public String getFpgaToolsPath() {
        return prefs.getString(KEY_FPGA_TOOLS_PATH, "");
    }

    public void setFpgaToolsPath(String path) {
        prefs.edit().putString(KEY_FPGA_TOOLS_PATH, normalizePath(path)).apply();
    }

    public boolean getExperimentalFeatures() {
        return prefs.getBoolean(KEY_EXPERIMENTAL_FEATURES, DEFAULT_EXPERIMENTAL_FEATURES);
    }

    public void setExperimentalFeatures(boolean enabled) {
        prefs.edit().putBoolean(KEY_EXPERIMENTAL_FEATURES, enabled).apply();
    }

    public boolean getShowGrid() {
        return prefs.getBoolean(KEY_SHOW_GRID, DEFAULT_SHOW_GRID);
    }

    public void setShowGrid(boolean show) {
        prefs.edit().putBoolean(KEY_SHOW_GRID, show).apply();
    }

    public boolean getSnapToGrid() {
        return prefs.getBoolean(KEY_SNAP_TO_GRID, DEFAULT_SNAP_TO_GRID);
    }

    public void setSnapToGrid(boolean snap) {
        prefs.edit().putBoolean(KEY_SNAP_TO_GRID, snap).apply();
    }

    public int getGridSizeIndex() {
        final int value = prefs.getInt(KEY_GRID_SIZE, DEFAULT_GRID_SIZE_INDEX);
        if (value < 0 || value >= GRID_SIZES.length) {
            return DEFAULT_GRID_SIZE_INDEX;
        }
        return value;
    }

    public void setGridSizeIndex(int index) {
        prefs.edit().putInt(KEY_GRID_SIZE, clampGridSizeIndex(index)).apply();
    }

    public int getGridSizePx() {
        return GRID_SIZES[getGridSizeIndex()];
    }

    public int getAutoSaveIntervalIndex() {
        final int value = prefs.getInt(KEY_AUTOSAVE_INTERVAL,
                DEFAULT_AUTOSAVE_INTERVAL_INDEX);
        if (value < 0 || value >= AUTOSAVE_INTERVAL_LABELS.length) {
            return DEFAULT_AUTOSAVE_INTERVAL_INDEX;
        }
        return value;
    }

    public void setAutoSaveIntervalIndex(int index) {
        prefs.edit().putInt(KEY_AUTOSAVE_INTERVAL,
                clampAutoSaveIntervalIndex(index)).apply();
    }

    /**
     * Returns the delay used by {@code AutoSaveController}. The default option keeps the
     * caller's legacy debounce; the "off" option returns a 24h delay so lifecycle flushes
     * still save while idle auto-save is effectively disabled.
     */
    public long getAutoSaveDelayMs(long legacyDefaultMs) {
        final int index = getAutoSaveIntervalIndex();
        if (index == 0) {
            return legacyDefaultMs;
        }
        return AUTOSAVE_INTERVAL_MILLIS[index];
    }

    /** Clears every preference key owned by this store, restoring documented defaults. */
    public void resetToDefaults() {
        prefs.edit().clear().apply();
    }

    /** Resolves {@code system} to a concrete theme using the device night mode. */
    public String resolveEffectiveTheme(Context context) {
        return resolveEffectiveTheme(context, getTheme());
    }

    public static String resolveEffectiveTheme(Context context, String theme) {
        final String wanted = normalizeTheme(theme);
        if (THEME_LIGHT.equals(wanted) || THEME_DARK.equals(wanted)) {
            return wanted;
        }
        int mode = Configuration.UI_MODE_NIGHT_NO;
        if (context != null) {
            try {
                mode = context.getResources().getConfiguration().uiMode
                        & Configuration.UI_MODE_NIGHT_MASK;
            } catch (RuntimeException ignored) {
                // Fall back to dark theme below.
            }
        }
        return mode == Configuration.UI_MODE_NIGHT_YES ? THEME_DARK : THEME_LIGHT;
    }

    /** Resolves the language preference to {@code zh} or {@code en}. */
    public String resolveEffectiveLanguage() {
        final String language = getLanguage();
        if (LANGUAGE_ZH.equals(language) || LANGUAGE_EN.equals(language)) {
            return language;
        }
        final String system = Locale.getDefault().getLanguage();
        return system != null && system.toLowerCase(Locale.ROOT).startsWith("zh")
                ? LANGUAGE_ZH : LANGUAGE_EN;
    }

    public static String normalizeLanguage(String language) {
        if (LANGUAGE_ZH.equals(language) || LANGUAGE_EN.equals(language)
                || LANGUAGE_SYSTEM.equals(language)) {
            return language;
        }
        return DEFAULT_LANGUAGE;
    }

    public static String normalizeTheme(String theme) {
        if (THEME_DARK.equals(theme) || THEME_LIGHT.equals(theme)
                || THEME_SYSTEM.equals(theme)) {
            return theme;
        }
        return DEFAULT_THEME;
    }

    public static int clampSpeedIndex(int index) {
        if (index < 0 || index >= SPEED_VALUES.length) {
            return DEFAULT_SIM_SPEED_INDEX;
        }
        return index;
    }

    public static int clampGridSizeIndex(int index) {
        if (index < 0 || index >= GRID_SIZES.length) {
            return DEFAULT_GRID_SIZE_INDEX;
        }
        return index;
    }

    public static int clampAutoSaveIntervalIndex(int index) {
        if (index < 0 || index >= AUTOSAVE_INTERVAL_LABELS.length) {
            return DEFAULT_AUTOSAVE_INTERVAL_INDEX;
        }
        return index;
    }

    private static String normalizePath(String path) {
        return path == null ? "" : path.trim();
    }
}
