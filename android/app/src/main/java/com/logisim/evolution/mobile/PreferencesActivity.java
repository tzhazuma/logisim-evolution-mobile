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

    private RadioGroup languageGroup;
    private RadioGroup themeGroup;
    private RadioGroup speedGroup;
    private RadioButton languageSystem;
    private RadioButton languageZh;
    private RadioButton languageEn;
    private RadioButton themeDark;
    private RadioButton themeLight;
    private RadioButton themeSystem;
    private CheckBox showPinValues;
    private CheckBox showWireValues;
    private CheckBox experimental;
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
        saveButton.setOnClickListener(view -> savePreferences());
        backButton.setOnClickListener(view -> finish());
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

        languageGroup = findViewById(R.id.pref_language_group);
        themeGroup = findViewById(R.id.pref_theme_group);
        speedGroup = findViewById(R.id.pref_speed_group);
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

        applyLanguage(store.resolveEffectiveLanguage());
        applyTheme(store.resolveEffectiveTheme(this));
        Toast.makeText(this, R.string.pref_saved, Toast.LENGTH_SHORT).show();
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
                R.id.pref_tools_hint, R.id.pref_experimental_hint }) {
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
            speedHint.setText("Stored as the default speed; existing simulation screens keep their own selector.");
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
            experimentalHint.setText("Reserved toggle; no experimental behaviour is enabled yet.");
            ((Button) findViewById(R.id.pref_save_button)).setText("Save");
            ((Button) findViewById(R.id.pref_back_button)).setText("Back");
        } else {
            setBilingual(R.id.pref_title, R.string.pref_title, null);
            languageLabel.setText(R.string.pref_language_label);
            languageHint.setText(R.string.pref_language_hint);
            languageHint.setText("作用于支持运行时切换的主要界面与次级工作台界面");
            languageSystem.setText(R.string.pref_language_system);
            languageZh.setText(R.string.pref_language_zh);
            languageEn.setText(R.string.pref_language_en);
            themeLabel.setText(R.string.pref_theme_label);
            themeHint.setText(R.string.pref_theme_hint);
            themeHint.setText("主要界面与次级工作台界面均会应用此配色");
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
