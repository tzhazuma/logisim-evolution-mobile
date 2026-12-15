package com.logisim.evolution.mobile;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Native Preferences/Settings screen backed by {@link PreferencesStore}.
 */
public final class PreferencesActivity extends Activity {

    private static final int COLOR_DARK_BG = 0xFF0F172A;
    private static final int COLOR_LIGHT_BG = 0xFFF1F5F9;
    private static final int COLOR_TEXT_DARK = 0xFFE2E8F0;
    private static final int COLOR_TEXT_LIGHT = 0xFF0F172A;

    private PreferencesStore store;

    private View root;
    private TextView title;
    private TextView languageLabel;
    private TextView languageHint;
    private TextView themeLabel;
    private TextView themeHint;
    private TextView speedLabel;
    private TextView speedHint;
    private TextView displayLabel;
    private TextView toolsLabel;
    private TextView toolsHint;
    private TextView vhdlLabel;
    private TextView yosysLabel;
    private TextView fpgaLabel;
    private TextView experimentalLabel;
    private TextView experimentalHint;
    private TextView canvasLabel;
    private TextView canvasHint;
    private TextView gridSizeLabel;
    private TextView autoSaveLabel;
    private TextView aboutLabel;
    private TextView aboutVersion;
    private TextView aboutHint;

    private RadioGroup languageGroup;
    private RadioGroup themeGroup;
    private RadioGroup speedGroup;
    private RadioGroup gridSizeGroup;
    private RadioGroup autoSaveGroup;
    private RadioButton languageSystem;
    private RadioButton languageZh;
    private RadioButton languageEn;
    private RadioButton themeDark;
    private RadioButton themeLight;
    private RadioButton themeSystem;
    private CheckBox showPinValues;
    private CheckBox showWireValues;
    private CheckBox experimental;
    private CheckBox showGrid;
    private CheckBox snapToGrid;
    private EditText vhdlPath;
    private EditText yosysPath;
    private EditText fpgaPath;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_preferences);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        store = new PreferencesStore(this);
        bindViews();
        loadFromStore();
        applyLanguage(store.resolveEffectiveLanguage());
        applyTheme(store.resolveEffectiveTheme(this));

        Button saveButton = findViewById(R.id.pref_save_button);
        Button backButton = findViewById(R.id.pref_back_button);
        Button resetButton = findViewById(R.id.pref_reset_button);
        saveButton.setOnClickListener(view -> savePreferences());
        backButton.setOnClickListener(view -> finish());
        resetButton.setOnClickListener(view -> resetPreferences());
    }

    private void bindViews() {
        root = findViewById(R.id.preferences_root);
        title = findViewById(R.id.pref_title);
        languageLabel = findViewById(R.id.pref_language_label);
        languageHint = findViewById(R.id.pref_language_hint);
        themeLabel = findViewById(R.id.pref_theme_label);
        themeHint = findViewById(R.id.pref_theme_hint);
        speedLabel = findViewById(R.id.pref_speed_label);
        speedHint = findViewById(R.id.pref_speed_hint);
        displayLabel = findViewById(R.id.pref_display_label);
        toolsLabel = findViewById(R.id.pref_tools_label);
        toolsHint = findViewById(R.id.pref_tools_hint);
        vhdlLabel = findViewById(R.id.pref_vhdl_label);
        yosysLabel = findViewById(R.id.pref_yosys_label);
        fpgaLabel = findViewById(R.id.pref_fpga_label);
        experimentalLabel = findViewById(R.id.pref_experimental_label);
        experimentalHint = findViewById(R.id.pref_experimental_hint);
        canvasLabel = findViewById(R.id.pref_canvas_label);
        canvasHint = findViewById(R.id.pref_canvas_hint);
        gridSizeLabel = findViewById(R.id.pref_grid_size_label);
        autoSaveLabel = findViewById(R.id.pref_autosave_label);
        aboutLabel = findViewById(R.id.pref_about_label);
        aboutVersion = findViewById(R.id.pref_about_version);
        aboutHint = findViewById(R.id.pref_about_hint);

        languageGroup = findViewById(R.id.pref_language_group);
        themeGroup = findViewById(R.id.pref_theme_group);
        speedGroup = findViewById(R.id.pref_speed_group);
        gridSizeGroup = findViewById(R.id.pref_grid_size_group);
        autoSaveGroup = findViewById(R.id.pref_autosave_group);
        showGrid = findViewById(R.id.pref_show_grid);
        snapToGrid = findViewById(R.id.pref_snap_to_grid);
        languageSystem = findViewById(R.id.pref_language_system);
        languageZh = findViewById(R.id.pref_language_zh);
        languageEn = findViewById(R.id.pref_language_en);
        themeDark = findViewById(R.id.pref_theme_dark);
        themeLight = findViewById(R.id.pref_theme_light);
        themeSystem = findViewById(R.id.pref_theme_system);
        showPinValues = findViewById(R.id.pref_show_pin_values);
        showWireValues = findViewById(R.id.pref_show_wire_values);
        experimental = findViewById(R.id.pref_experimental);
        vhdlPath = findViewById(R.id.pref_vhdl_path);
        yosysPath = findViewById(R.id.pref_yosys_path);
        fpgaPath = findViewById(R.id.pref_fpga_path);
    }

    private void loadFromStore() {
        final String language = store.getLanguage();
        if (PreferencesStore.LANGUAGE_ZH.equals(language)) {
            languageZh.setChecked(true);
        } else if (PreferencesStore.LANGUAGE_EN.equals(language)) {
            languageEn.setChecked(true);
        } else {
            languageSystem.setChecked(true);
        }

        final String theme = store.getTheme();
        if (PreferencesStore.THEME_LIGHT.equals(theme)) {
            themeLight.setChecked(true);
        } else if (PreferencesStore.THEME_SYSTEM.equals(theme)) {
            themeSystem.setChecked(true);
        } else {
            themeDark.setChecked(true);
        }

        final int speedIndex = store.getSimSpeedIndex();
        int[] speedIds = {
                R.id.pref_speed_0,
                R.id.pref_speed_1,
                R.id.pref_speed_2,
                R.id.pref_speed_3
        };
        speedGroup.check(speedIds[PreferencesStore.clampSpeedIndex(speedIndex)]);

        showPinValues.setChecked(store.getShowPinValues());
        showWireValues.setChecked(store.getShowWireValues());
        vhdlPath.setText(store.getVhdlSimulatorPath());
        yosysPath.setText(store.getYosysPath());
        fpgaPath.setText(store.getFpgaToolsPath());
        experimental.setChecked(store.getExperimentalFeatures());
        showGrid.setChecked(store.getShowGrid());
        snapToGrid.setChecked(store.getSnapToGrid());
        int[] gridIds = {R.id.pref_grid_size_0, R.id.pref_grid_size_1};
        gridSizeGroup.check(gridIds[PreferencesStore.clampGridSizeIndex(
                store.getGridSizeIndex())]);
        int[] autoIds = {
                R.id.pref_autosave_0,
                R.id.pref_autosave_1,
                R.id.pref_autosave_2,
                R.id.pref_autosave_3,
                R.id.pref_autosave_4
        };
        autoSaveGroup.check(autoIds[PreferencesStore.clampAutoSaveIntervalIndex(
                store.getAutoSaveIntervalIndex())]);
        aboutVersion.setText("Logisim Evolution Mobile · v" + appVersionName());
    }

    private String appVersionName() {
        try {
            final String name = getPackageManager()
                    .getPackageInfo(getPackageName(), 0).versionName;
            if (name != null && !name.isEmpty()) {
                return name;
            }
        } catch (Exception ignored) {
            // Fall back to resource string below.
        }
        return getString(R.string.pref_about_version);
    }

    private void resetPreferences() {
        store.resetToDefaults();
        loadFromStore();
        applyLanguage(store.resolveEffectiveLanguage());
        applyTheme(store.resolveEffectiveTheme(this));
        Toast.makeText(this, R.string.pref_reset_done, Toast.LENGTH_SHORT).show();
    }

    private void savePreferences() {
        String language = PreferencesStore.LANGUAGE_SYSTEM;
        int languageId = languageGroup.getCheckedRadioButtonId();
        if (languageId == R.id.pref_language_zh) {
            language = PreferencesStore.LANGUAGE_ZH;
        } else if (languageId == R.id.pref_language_en) {
            language = PreferencesStore.LANGUAGE_EN;
        }
        store.setLanguage(language);

        String theme = PreferencesStore.THEME_DARK;
        int themeId = themeGroup.getCheckedRadioButtonId();
        if (themeId == R.id.pref_theme_light) {
            theme = PreferencesStore.THEME_LIGHT;
        } else if (themeId == R.id.pref_theme_system) {
            theme = PreferencesStore.THEME_SYSTEM;
        }
        store.setTheme(theme);

        int speedIndex = PreferencesStore.DEFAULT_SIM_SPEED_INDEX;
        int speedId = speedGroup.getCheckedRadioButtonId();
        if (speedId == R.id.pref_speed_0) {
            speedIndex = 0;
        } else if (speedId == R.id.pref_speed_1) {
            speedIndex = 1;
        } else if (speedId == R.id.pref_speed_2) {
            speedIndex = 2;
        } else if (speedId == R.id.pref_speed_3) {
            speedIndex = 3;
        }
        store.setSimSpeedIndex(speedIndex);

        store.setShowPinValues(showPinValues.isChecked());
        store.setShowWireValues(showWireValues.isChecked());
        store.setVhdlSimulatorPath(vhdlPath.getText().toString());
        store.setYosysPath(yosysPath.getText().toString());
        store.setFpgaToolsPath(fpgaPath.getText().toString());
        store.setExperimentalFeatures(experimental.isChecked());
        store.setShowGrid(showGrid.isChecked());
        store.setSnapToGrid(snapToGrid.isChecked());
        store.setGridSizeIndex(gridSizeGroup.getCheckedRadioButtonId() == R.id.pref_grid_size_1
                ? 1 : 0);
        int autoIndex = 0;
        int autoId = autoSaveGroup.getCheckedRadioButtonId();
        if (autoId == R.id.pref_autosave_1) {
            autoIndex = 1;
        } else if (autoId == R.id.pref_autosave_2) {
            autoIndex = 2;
        } else if (autoId == R.id.pref_autosave_3) {
            autoIndex = 3;
        } else if (autoId == R.id.pref_autosave_4) {
            autoIndex = 4;
        }
        store.setAutoSaveIntervalIndex(autoIndex);

        applyLanguage(store.resolveEffectiveLanguage());
        applyTheme(store.resolveEffectiveTheme(this));
        Toast.makeText(this, tr("设置已保存", "Preferences saved"), Toast.LENGTH_SHORT).show();
    }

    private String tr(String zh, String en) {
        return PreferenceApplier.pick(store, zh, en);
    }

    @Override
    protected void onResume() {
        super.onResume();
        store = new PreferencesStore(this);
        applyLanguage(store.resolveEffectiveLanguage());
        applyTheme(store.resolveEffectiveTheme(this));
    }

    private void applyTheme(String effectiveTheme) {
        boolean light = PreferencesStore.THEME_LIGHT.equals(effectiveTheme);
        PreferenceApplier.Palette palette = PreferenceApplier.resolvePalette(this, store);
        root.setBackgroundColor(light ? COLOR_LIGHT_BG : COLOR_DARK_BG);
        title.setTextColor(light ? COLOR_TEXT_LIGHT : COLOR_TEXT_DARK);
        PreferenceApplier.applyActivityTheme(this, palette);
        for (int id : new int[] {
                R.id.pref_language_hint, R.id.pref_theme_hint, R.id.pref_speed_hint,
                R.id.pref_tools_hint, R.id.pref_experimental_hint,
                R.id.pref_canvas_hint, R.id.pref_about_hint }) {
            View hint = findViewById(id);
            if (hint instanceof TextView) {
                ((TextView) hint).setTextColor(palette.textSecondary);
            }
        }
    }

    private void applyLanguage(String effectiveLanguage) {
        boolean english = PreferencesStore.LANGUAGE_EN.equals(effectiveLanguage);
        if (english) {
            setBilingual(R.id.pref_title, R.string.pref_title, "Preferences");
            languageLabel.setText("Language");
            languageHint.setText("Applies to all app screens and dialogs that support runtime switching.");
            languageSystem.setText("System");
            languageZh.setText("中文");
            languageEn.setText("English");
            themeLabel.setText("Theme");
            themeHint.setText("Applies to primary and secondary workbench screens.");
            themeDark.setText("Dark");
            themeLight.setText("Light");
            themeSystem.setText("System");
            speedLabel.setText("Default simulation speed");
            speedHint.setText("Stored as the default speed; simulation screens keep their own selector.");
            displayLabel.setText("Simulation display");
            showPinValues.setText("Show pin values");
            showWireValues.setText("Show wire values");
            toolsLabel.setText("External tool paths");
            toolsHint.setText("Stored as strings only; no external tool is launched.");
            vhdlLabel.setText("VHDL simulator path");
            vhdlPath.setHint("e.g. /usr/bin/ghdl");
            yosysLabel.setText("Yosys path");
            yosysPath.setHint("e.g. /usr/local/bin/yosys");
            fpgaLabel.setText("FPGA tools path");
            fpgaPath.setHint("e.g. /opt/oss-cad-suite/bin");
            experimentalLabel.setText("Experimental features");
            experimental.setText("Enable experimental features");
            experimentalHint.setText("Shows experimental entries such as the External Tools workbench on main screens.");
            canvasLabel.setText("Canvas & editor defaults");
            showGrid.setText("Show grid");
            snapToGrid.setText("Snap to grid");
            gridSizeLabel.setText("Grid size");
            autoSaveLabel.setText("Auto-save interval");
            ((RadioButton) findViewById(R.id.pref_grid_size_0)).setText("10 px");
            ((RadioButton) findViewById(R.id.pref_grid_size_1)).setText("20 px");
            ((RadioButton) findViewById(R.id.pref_autosave_0)).setText("Default");
            ((RadioButton) findViewById(R.id.pref_autosave_1)).setText("15s");
            ((RadioButton) findViewById(R.id.pref_autosave_2)).setText("30s");
            ((RadioButton) findViewById(R.id.pref_autosave_3)).setText("60s");
            ((RadioButton) findViewById(R.id.pref_autosave_4)).setText("Off");
            canvasHint.setText("Grid/snap apply to .circ and legacy canvases; grid size applies to .circ editing; Default keeps the original ~1s debounce and Off keeps only lifecycle/manual saves.");
            aboutLabel.setText("About");
            aboutHint.setText("Preferences are stored locally; Reset restores every preference to its default.");
            ((Button) findViewById(R.id.pref_reset_button)).setText("Reset to defaults");
            ((Button) findViewById(R.id.pref_save_button)).setText("Save");
            ((Button) findViewById(R.id.pref_back_button)).setText("Back");
        } else {
            setBilingual(R.id.pref_title, R.string.pref_title, null);
            languageLabel.setText(R.string.pref_language_label);
            languageHint.setText(R.string.pref_language_hint);
            languageHint.setText(tr("作用于支持运行时切换的主要界面与次级工作台界面", "Applies to primary screens and secondary workbench screens that support runtime switching"));
            languageSystem.setText(R.string.pref_language_system);
            languageZh.setText(R.string.pref_language_zh);
            languageEn.setText(R.string.pref_language_en);
            themeLabel.setText(R.string.pref_theme_label);
            themeHint.setText(R.string.pref_theme_hint);
            themeHint.setText(tr("主要界面与次级工作台界面均会应用此配色", "This color scheme applies to both primary and secondary workbench screens"));
            themeDark.setText(R.string.pref_theme_dark);
            themeLight.setText(R.string.pref_theme_light);
            themeSystem.setText(R.string.pref_theme_system);
            speedLabel.setText(R.string.pref_speed_label);
            speedHint.setText(R.string.pref_speed_hint);
            displayLabel.setText(R.string.pref_display_label);
            showPinValues.setText(R.string.pref_show_pin_values);
            showWireValues.setText(R.string.pref_show_wire_values);
            toolsLabel.setText(R.string.pref_tools_label);
            toolsHint.setText(R.string.pref_tools_hint);
            vhdlLabel.setText(R.string.pref_vhdl_path_label);
            vhdlPath.setHint(R.string.pref_vhdl_path_hint);
            yosysLabel.setText(R.string.pref_yosys_path_label);
            yosysPath.setHint(R.string.pref_yosys_path_hint);
            fpgaLabel.setText(R.string.pref_fpga_path_label);
            fpgaPath.setHint(R.string.pref_fpga_path_hint);
            experimentalLabel.setText(R.string.pref_experimental_label);
            experimental.setText(R.string.pref_experimental_toggle);
            experimentalHint.setText(R.string.pref_experimental_hint);
            canvasLabel.setText(R.string.pref_canvas_label);
            showGrid.setText(R.string.pref_show_grid);
            snapToGrid.setText(R.string.pref_snap_to_grid);
            gridSizeLabel.setText(R.string.pref_grid_size_label);
            autoSaveLabel.setText(R.string.pref_autosave_label);
            ((RadioButton) findViewById(R.id.pref_grid_size_0)).setText("10 px");
            ((RadioButton) findViewById(R.id.pref_grid_size_1)).setText("20 px");
            ((RadioButton) findViewById(R.id.pref_autosave_0)).setText(R.string.pref_autosave_default);
            ((RadioButton) findViewById(R.id.pref_autosave_1)).setText("15s");
            ((RadioButton) findViewById(R.id.pref_autosave_2)).setText("30s");
            ((RadioButton) findViewById(R.id.pref_autosave_3)).setText("60s");
            ((RadioButton) findViewById(R.id.pref_autosave_4)).setText(R.string.pref_autosave_off);
            canvasHint.setText(R.string.pref_canvas_hint);
            aboutLabel.setText(R.string.pref_about_label);
            aboutHint.setText(R.string.pref_about_hint);
            ((Button) findViewById(R.id.pref_reset_button)).setText(R.string.pref_reset);
            ((Button) findViewById(R.id.pref_save_button)).setText(R.string.pref_save);
            ((Button) findViewById(R.id.pref_back_button)).setText(R.string.pref_back);
        }
    }

    private void setBilingual(int viewId, int zhRes, String english) {
        TextView view = findViewById(viewId);
        if (view == null) {
            return;
        }
        view.setText(english == null ? getString(zhRes) : english);
    }
}
