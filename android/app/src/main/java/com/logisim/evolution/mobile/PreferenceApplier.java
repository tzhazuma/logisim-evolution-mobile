package com.logisim.evolution.mobile;

import android.content.Context;
import android.view.View;
import android.widget.TextView;

/**
 * Resolves theme palette and localized labels from {@link PreferencesStore} so the
 * primary screens can apply preferences consistently on resume.
 */
public final class PreferenceApplier {

    private static final int DARK_BACKGROUND = 0xFF0F172A;
    private static final int DARK_PANEL = 0xFF0B1220;
    private static final int DARK_BORDER = 0xFF24344D;
    private static final int DARK_TEXT_PRIMARY = 0xFFE2E8F0;
    private static final int DARK_TEXT_SECONDARY = 0xFF94A3B8;
    private static final int DARK_CANVAS = 0xFF0F172A;

    private static final int LIGHT_BACKGROUND = 0xFFF1F5F9;
    private static final int LIGHT_PANEL = 0xFFFFFFFF;
    private static final int LIGHT_BORDER = 0xFFCBD5E1;
    private static final int LIGHT_TEXT_PRIMARY = 0xFF0F172A;
    private static final int LIGHT_TEXT_SECONDARY = 0xFF475569;
    private static final int LIGHT_CANVAS = 0xFFF8FAFC;

    public static final class Palette {
        public final boolean light;
        public final int background;
        public final int panel;
        public final int border;
        public final int textPrimary;
        public final int textSecondary;
        public final int canvas;

        private Palette(boolean light, int background, int panel, int border,
                int textPrimary, int textSecondary, int canvas) {
            this.light = light;
            this.background = background;
            this.panel = panel;
            this.border = border;
            this.textPrimary = textPrimary;
            this.textSecondary = textSecondary;
            this.canvas = canvas;
        }
    }

    private PreferenceApplier() {
    }

    public static Palette resolvePalette(Context context, PreferencesStore store) {
        final String theme = store != null
                ? store.resolveEffectiveTheme(context)
                : PreferencesStore.resolveEffectiveTheme(context, PreferencesStore.DEFAULT_THEME);
        final boolean light = PreferencesStore.THEME_LIGHT.equals(theme);
        if (light) {
            return new Palette(true, LIGHT_BACKGROUND, LIGHT_PANEL, LIGHT_BORDER,
                    LIGHT_TEXT_PRIMARY, LIGHT_TEXT_SECONDARY, LIGHT_CANVAS);
        }
        return new Palette(false, DARK_BACKGROUND, DARK_PANEL, DARK_BORDER,
                DARK_TEXT_PRIMARY, DARK_TEXT_SECONDARY, DARK_CANVAS);
    }

    public static boolean isEnglish(PreferencesStore store) {
        return store != null
                && PreferencesStore.LANGUAGE_EN.equals(store.resolveEffectiveLanguage());
    }

    /** Picks the English or Chinese string based on the effective language preference. */
    public static String pick(PreferencesStore store, String zh, String en) {
        return isEnglish(store) ? en : zh;
    }

    public static void tintPanel(View view, Palette palette, boolean primaryText) {
        if (view == null || palette == null) {
            return;
        }
        view.setBackgroundColor(palette.panel);
        if (view instanceof TextView) {
            ((TextView) view).setTextColor(primaryText
                    ? palette.textPrimary : palette.textSecondary);
        }
    }
}
