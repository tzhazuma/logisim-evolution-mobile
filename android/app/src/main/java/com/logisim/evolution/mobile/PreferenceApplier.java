package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.content.res.Configuration;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.Button;
import android.widget.TextView;
import android.widget.Toast;

import java.util.Locale;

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
        /** Dialog/sheet surface. Mirrors {@link #panel} for stock AlertDialog styling. */
        public final int dialogBackground;
        /** Tint for dialog action buttons and inputs on the dialog surface. */
        public final int dialogButton;
        /** Accent used for selections/links inside dialogs. */
        public final int accent;

        private Palette(boolean light, int background, int panel, int border,
                int textPrimary, int textSecondary, int canvas,
                int dialogBackground, int dialogButton, int accent) {
            this.light = light;
            this.background = background;
            this.panel = panel;
            this.border = border;
            this.textPrimary = textPrimary;
            this.textSecondary = textSecondary;
            this.canvas = canvas;
            this.dialogBackground = dialogBackground;
            this.dialogButton = dialogButton;
            this.accent = accent;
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
                    LIGHT_TEXT_PRIMARY, LIGHT_TEXT_SECONDARY, LIGHT_CANVAS,
                    0xFFFFFFFF, 0xFF0284C7, 0xFF0284C7);
        }
        return new Palette(false, DARK_BACKGROUND, DARK_PANEL, DARK_BORDER,
                DARK_TEXT_PRIMARY, DARK_TEXT_SECONDARY, DARK_CANVAS,
                0xFF111C2E, 0xFF38BDF8, 0xFF38BDF8);
    }

    /** Pixel spacing used by the canvas grid and snap operations. */
    public static int resolveGridSize(PreferencesStore store) {
        return store != null ? store.getGridSizePx() : PreferencesStore.GRID_SIZES[0];
    }

    /** Whether experimental workbench entries (for example External Tools) are shown. */
    public static boolean showExperimentalEntries(PreferencesStore store) {
        return store != null && store.getExperimentalFeatures();
    }

    /**
     * Returns a context whose resources resolve to English when the stored/RESOLVED language
     * preference is English; otherwise returns the base context unchanged. Activities must call
     * this from {@code attachBaseContext} so static layouts and formatted resource strings follow
     * the in-app language preference rather than the system locale.
     */
    public static Context localizedBaseContext(Context base) {
        if (base == null || !prefersEnglish(base)) {
            return base;
        }
        Configuration config = new Configuration(base.getResources().getConfiguration());
        config.setLocale(Locale.ENGLISH);
        return base.createConfigurationContext(config);
    }

    /** Reads the language preference safely even before an Activity's application context exists. */
    public static boolean prefersEnglish(Context base) {
        if (base == null) {
            return false;
        }
        final String language;
        try {
            language = base.getSharedPreferences(PreferencesStore.PREFS_NAME,
                    Context.MODE_PRIVATE).getString(PreferencesStore.KEY_LANGUAGE,
                    PreferencesStore.DEFAULT_LANGUAGE);
        } catch (RuntimeException error) {
            return false;
        }
        if (PreferencesStore.LANGUAGE_EN.equals(language)) {
            return true;
        }
        if (PreferencesStore.LANGUAGE_ZH.equals(language)) {
            return false;
        }
        final String system = Locale.getDefault().getLanguage();
        return !(system != null && system.toLowerCase(Locale.ROOT).startsWith("zh"));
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

    /**
     * Applies the palette to an activity's whole content view tree. Only colors that match
     * the stock dark/light theme literals are remapped, so semantic accent/error colors
     * survive. Intended for secondary workbench screens and dialogs.
     */
    public static void applyActivityTheme(Activity activity, Palette palette) {
        if (activity == null || palette == null) {
            return;
        }
        View content = activity.findViewById(android.R.id.content);
        if (content == null) {
            return;
        }
        content.setBackgroundColor(palette.background);
        tintTree(content, palette);
    }

    public static void tintTree(View view, Palette palette) {
        if (view == null || palette == null) {
            return;
        }
        Drawable background = view.getBackground();
        if (background instanceof ColorDrawable) {
            Integer mapped = mapBackground(((ColorDrawable) background).getColor(), palette);
            if (mapped != null) {
                view.setBackgroundColor(mapped);
            }
        }
        if (view instanceof TextView) {
            TextView text = (TextView) view;
            Integer mapped = mapText(text.getCurrentTextColor(), palette);
            if (mapped != null) {
                text.setTextColor(mapped);
            }
            Integer hint = mapText(text.getHintTextColors() != null
                    && text.getHintTextColors().isStateful()
                    ? text.getHintTextColors().getDefaultColor() : palette.textSecondary,
                    palette);
            if (hint != null) {
                text.setHintTextColor(hint);
            }
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                tintTree(group.getChildAt(i), palette);
            }
        }
    }

    private static Integer mapBackground(int color, Palette palette) {
        switch (color) {
            case 0xFF0F172A:
            case 0xFF050A12:
            case 0xFF070D17:
            case 0xFFF1F5F9:
            case 0xFFF8FAFC:
                return palette.background;
            case 0xFF0B1220:
            case 0xFF0A1322:
            case 0xFF0E1728:
            case 0xFF111C2E:
            case 0xFF111827:
            case 0xFF1E293B:
            case 0xFFFFFFFF:
                return palette.panel;
            case 0xFF24344D:
            case 0xFF23334D:
            case 0xFF334155:
                return palette.border;
            case 0xFFCBD5E1:
            case 0xFFE2E8F0:
                return palette.border;
            default:
                return null;
        }
    }

    private static Integer mapText(int color, Palette palette) {
        switch (color) {
            case 0xFFE2E8F0:
            case 0xFFF1F5F9:
            case 0xFFF8FAFC:
            case 0xFF0F172A:
            case 0xFFCBD5E1:
                return palette.textPrimary;
            case 0xFF94A3B8:
            case 0xFF475569:
            case 0xFF64748B:
                return palette.textSecondary;
            default:
                return null;
        }
    }

    /** Sets a button/label text to its English string when English is active, else zhRes. */
    public static void localize(Activity activity, int viewId, PreferencesStore store,
            int zhRes, String english) {
        if (activity == null) {
            return;
        }
        View view = activity.findViewById(viewId);
        if (view instanceof TextView) {
            ((TextView) view).setText(activity.getString(zhRes));
            if (isEnglish(store)) {
                ((TextView) view).setText(english);
            }
        }
    }

    /** Resolves palette and applies tree theming for an activity. */
    public static Palette apply(Activity activity, PreferencesStore store) {
        Palette palette = resolvePalette(activity, store);
        applyActivityTheme(activity, palette);
        return palette;
    }

    // ---------------------------------------------------------------------------------------------
    // Localized string / toast helpers

    /** Returns the English string when English is active, else the Chinese string resource. */
    public static String tr(Context context, PreferencesStore store, int zhRes, String english) {
        if (context == null) {
            return english == null ? "" : english;
        }
        if (store != null && isEnglish(store)) {
            return english == null ? context.getString(zhRes) : english;
        }
        return context.getString(zhRes);
    }

    /** Inline bilingual selection; never returns null. */
    public static String tr(Context context, PreferencesStore store, String zh, String english) {
        String chosen = store != null && isEnglish(store) ? english : zh;
        return chosen == null ? "" : chosen;
    }

    /** Shows a short toast localized via {@link #tr(Context, PreferencesStore, int, String)}. */
    public static void toast(Activity activity, PreferencesStore store, int zhRes,
            String english) {
        if (activity == null) {
            return;
        }
        Toast.makeText(activity, tr(activity, store, zhRes, english), Toast.LENGTH_SHORT).show();
    }

    /**
     * Creates an AlertDialog.Builder whose dialog is automatically themed (surface, text,
     * button colors) and has default Chinese action labels localized when English is active.
     * Callers that later install their own {@code setOnShowListener} on the created dialog
     * should call {@link #themeDialog(AlertDialog, PreferencesStore)} there as well.
     */
    public static AlertDialog.Builder dialogBuilder(Context context, PreferencesStore store) {
        final PreferencesStore effective = store != null || context == null
                ? store : new PreferencesStore(context);
        final Palette palette = resolvePalette(context, effective);
        return new ThemedDialogBuilder(context, palette, effective);
    }

    private static final class ThemedDialogBuilder extends AlertDialog.Builder {
        private final Palette palette;
        private final PreferencesStore store;

        ThemedDialogBuilder(Context context, Palette palette, PreferencesStore store) {
            super(context);
            this.palette = palette;
            this.store = store;
        }

        @Override
        public AlertDialog create() {
            final AlertDialog dialog = super.create();
            dialog.setOnShowListener(shown -> themeDialog(dialog, palette, store));
            return dialog;
        }
    }

    /** Themes an already-created AlertDialog and localizes default action button labels. */
    public static void themeDialog(AlertDialog dialog, PreferencesStore store) {
        if (dialog == null) {
            return;
        }
        final PreferencesStore effective = store != null
                ? store : new PreferencesStore(dialog.getContext());
        themeDialog(dialog, resolvePalette(dialog.getContext(), effective), effective);
    }

    /** Applies the active palette to a dialog window, its content tree and its action buttons. */
    public static void themeDialog(AlertDialog dialog, Palette palette, PreferencesStore store) {
        if (dialog == null || palette == null) {
            return;
        }
        final Window window = dialog.getWindow();
        if (window != null) {
            window.setBackgroundDrawable(new ColorDrawable(palette.dialogBackground));
            tintTree(window.getDecorView(), palette);
        } else {
            tintTree(dialog.getListView(), palette);
        }
        final int[] buttonIds = {
            AlertDialog.BUTTON_POSITIVE, AlertDialog.BUTTON_NEGATIVE, AlertDialog.BUTTON_NEUTRAL
        };
        for (int id : buttonIds) {
            Button button = dialog.getButton(id);
            if (button == null) {
                continue;
            }
            button.setTextColor(palette.dialogButton);
            if (store != null && isEnglish(store)) {
                button.setText(localizeDefaultButtonLabel(button.getText()));
            }
        }
    }

    /** Maps the default Chinese dialog button captions to their English equivalents. */
    public static String localizeDefaultButtonLabel(CharSequence label) {
        if (label == null) {
            return "";
        }
        switch (label.toString().trim()) {
            case "确定":
                return "OK";
            case "取消":
                return "Cancel";
            case "关闭":
                return "Close";
            case "保存":
                return "Save";
            case "删除":
                return "Delete";
            case "重置":
                return "Reset";
            case "恢复":
                return "Restore";
            case "恢复默认":
                return "Restore defaults";
            case "丢弃":
                return "Discard";
            case "重试":
                return "Retry";
            case "应用":
                return "Apply";
            case "清除":
                return "Clear";
            case "导出":
                return "Export";
            case "打开":
                return "Open";
            default:
                return label.toString();
        }
    }

    /** Applies palette colors to a programmatically built input/field inside a dialog or row. */
    public static void tintField(TextView view, Palette palette) {
        if (view == null || palette == null) {
            return;
        }
        view.setTextColor(palette.textPrimary);
        view.setHintTextColor(palette.textSecondary);
    }

    /** Applies the panel surface and primary text to a sheet/overlay container and its children. */
    public static void themeSurface(View surface, Palette palette) {
        if (surface == null || palette == null) {
            return;
        }
        surface.setBackgroundColor(palette.dialogBackground);
        tintTree(surface, palette);
    }
}
