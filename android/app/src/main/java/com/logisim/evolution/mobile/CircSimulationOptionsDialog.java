package com.logisim.evolution.mobile;

import android.app.AlertDialog;
import android.content.Context;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.Spinner;
import android.widget.TextView;

import com.logisim.evolution.mobile.core.SimulationOptions;

/** Compact editor dialog for the current circuit's simulation options. */
public final class CircSimulationOptionsDialog {

    public interface OnApply {
        void onApply(SimulationOptions.Config config);
    }

    private static final SimulationOptions.UndefinedInputPolicy[] POLICIES = {
        SimulationOptions.UndefinedInputPolicy.PROPAGATE,
        SimulationOptions.UndefinedInputPolicy.TREAT_AS_ZERO,
        SimulationOptions.UndefinedInputPolicy.TREAT_AS_ONE,
        SimulationOptions.UndefinedInputPolicy.ERROR
    };

    private CircSimulationOptionsDialog() {
    }

    public static void show(Context context, SimulationOptions.Config current,
            OnApply onApply) {
        final PreferencesStore store = new PreferencesStore(context);
        final SimulationOptions.Config initial = current == null
                ? SimulationOptions.defaults() : current;
        final LinearLayout form = new LinearLayout(context);
        form.setOrientation(LinearLayout.VERTICAL);
        final int padding = dp(context, 16);
        form.setPadding(padding, dp(context, 8), padding, 0);

        addLabel(context, form, PreferenceApplier.tr(context, store,
                R.string.sim_options_limit, "Propagation step limit (simlimit, 1-1000000)"));
        final EditText limitInput = new EditText(context);
        limitInput.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        limitInput.setText(Integer.toString(initial.simulationLimit()));
        form.addView(limitInput);

        addLabel(context, form, PreferenceApplier.tr(context, store,
                R.string.sim_options_policy, "Undefined input policy"));
        final Spinner policySpinner = new Spinner(context);
        final String[] policyLabels = {
            PreferenceApplier.tr(context, store, R.string.sim_options_policy_propagate,
                    "Propagate (propagate)"),
            PreferenceApplier.tr(context, store, R.string.sim_options_policy_zero,
                    "Treat as 0 (zero)"),
            PreferenceApplier.tr(context, store, R.string.sim_options_policy_one,
                    "Treat as 1 (one)"),
            PreferenceApplier.tr(context, store, R.string.sim_options_policy_error,
                    "Error (error)")
        };
        final ArrayAdapter<String> adapter = new ArrayAdapter<>(context,
                android.R.layout.simple_spinner_item, policyLabels);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        policySpinner.setAdapter(adapter);
        policySpinner.setSelection(policyIndex(initial.undefinedPolicy()));
        form.addView(policySpinner, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        addLabel(context, form, PreferenceApplier.tr(context, store,
                R.string.sim_options_seed, "Random seed (randomSeed)"));
        final EditText seedInput = new EditText(context);
        seedInput.setInputType(android.text.InputType.TYPE_CLASS_NUMBER
                | android.text.InputType.TYPE_NUMBER_FLAG_SIGNED);
        seedInput.setText(Long.toString(initial.randomSeed()));
        form.addView(seedInput);

        final CheckBox deterministicBox = new CheckBox(context);
        deterministicBox.setText(PreferenceApplier.tr(context, store,
                R.string.sim_options_deterministic, "Deterministic random (deterministicRandom)"));
        deterministicBox.setChecked(initial.deterministicRandomization());
        form.addView(deterministicBox);

        final CheckBox memoryBox = new CheckBox(context);
        memoryBox.setText(PreferenceApplier.tr(context, store,
                R.string.sim_options_memory_unknown, "Memory initial value unknown (memStartUnknown)"));
        memoryBox.setChecked(initial.memoryInitialUnknown());
        form.addView(memoryBox);

        final TextView errorView = new TextView(context);
        errorView.setTextColor(0xffef4444);
        errorView.setTextSize(12f);
        errorView.setVisibility(TextView.GONE);
        form.addView(errorView);

        final AlertDialog dialog = PreferenceApplier.dialogBuilder(context, store)
                .setTitle(PreferenceApplier.tr(context, store, R.string.sim_options_title,
                        "Simulation options"))
                .setView(form)
                .setPositiveButton(R.string.dialog_confirm, null)
                .setNeutralButton(R.string.sim_options_defaults, null)
                .setNegativeButton(R.string.dialog_cancel, null)
                .create();
        dialog.setOnShowListener(ignored -> {
            PreferenceApplier.themeDialog(dialog, null);
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(view -> {
                final SimulationOptions.Config defaults = SimulationOptions.defaults();
                limitInput.setText(Integer.toString(defaults.simulationLimit()));
                policySpinner.setSelection(policyIndex(defaults.undefinedPolicy()));
                seedInput.setText(Long.toString(defaults.randomSeed()));
                deterministicBox.setChecked(defaults.deterministicRandomization());
                memoryBox.setChecked(defaults.memoryInitialUnknown());
                errorView.setVisibility(TextView.GONE);
            });
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
                final SimulationOptions.Config parsed;
                try {
                    final int limit = SimulationOptions.parseSimulationLimit(
                            limitInput.getText().toString());
                    final String seedText = seedInput.getText().toString().trim();
                    if (seedText.isEmpty()) {
                        throw new IllegalArgumentException(
                                context.getString(R.string.sim_options_invalid_seed));
                    }
                    final long seed;
                    try {
                        seed = Long.parseLong(seedText);
                    } catch (NumberFormatException error) {
                        throw new IllegalArgumentException(
                                context.getString(R.string.sim_options_invalid_seed));
                    }
                    final int selection = policySpinner.getSelectedItemPosition();
                    final SimulationOptions.UndefinedInputPolicy policy =
                            POLICIES[Math.max(0, Math.min(POLICIES.length - 1, selection))];
                    parsed = new SimulationOptions.Config(limit, policy, seed,
                            deterministicBox.isChecked(), memoryBox.isChecked());
                    final SimulationOptions.Error error = SimulationOptions.validate(parsed);
                    if (error != null) {
                        throw new IllegalArgumentException(error.name());
                    }
                } catch (RuntimeException error) {
                    final String message = error.getMessage() == null
                            ? context.getString(R.string.sim_options_invalid)
                            : error.getMessage();
                    errorView.setText(context.getString(R.string.sim_options_invalid_detail,
                            message));
                    errorView.setVisibility(TextView.VISIBLE);
                    return;
                }
                dialog.dismiss();
                onApply.onApply(parsed);
            });
        });
        dialog.show();
    }

    private static int policyIndex(SimulationOptions.UndefinedInputPolicy policy) {
        for (int i = 0; i < POLICIES.length; i++) {
            if (POLICIES[i] == policy) {
                return i;
            }
        }
        return 0;
    }

    private static void addLabel(Context context, LinearLayout parent, String text) {
        final TextView label = new TextView(context);
        label.setText(text);
        label.setTextColor(0xff94a3b8);
        label.setTextSize(12f);
        parent.addView(label);
    }

    private static int dp(Context context, int value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }
}
