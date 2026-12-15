package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Bitmap;
import android.text.InputType;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;

/** Compact option and printer-preview dialogs for circuit exports. */
final class CircExportUi {

    interface ExportOptionsListener {
        void onExportOptions(float scale, int gifDelayCentis, boolean animated,
                int frameCount, boolean useHalfSteps, int stepsPerFrame,
                boolean loopForever);
    }

    interface PrinterPreviewListener {
        void onPrint();

        void onSharePdf();

        void onSavePdf();
    }

    private static final float[] SCALE_VALUES = {0.5f, 1f, 2f, 4f};
    private static final int[] DELAY_CENTIS = {10, 25, 50, 100, 200};

    private CircExportUi() {
    }

    /** Shows the export scale, GIF delay and animated GIF options dialog. */
    static void showExportOptionsDialog(Activity activity, float currentScale,
            int currentDelayCentis, boolean currentAnimated, int currentFrameCount,
            boolean currentUseHalfSteps, int currentStepsPerFrame,
            boolean currentLoopForever, ExportOptionsListener listener) {
        final LinearLayout content = new LinearLayout(activity);
        content.setOrientation(LinearLayout.VERTICAL);
        final int padding = Math.round(20 * activity.getResources().getDisplayMetrics().density);
        content.setPadding(padding, padding / 2, padding, padding / 2);

        addTitle(content, activity.getString(R.string.circ_export_scale_title));
        final RadioGroup scaleGroup = new RadioGroup(activity);
        scaleGroup.setOrientation(RadioGroup.HORIZONTAL);
        final int[] scaleLabelRes = {
                R.string.circ_export_scale_half,
                R.string.circ_export_scale_one,
                R.string.circ_export_scale_two,
                R.string.circ_export_scale_four
        };
        int checkedScale = 0;
        for (int i = 0; i < SCALE_VALUES.length; i++) {
            final RadioButton button = new RadioButton(activity);
            button.setId(android.view.View.generateViewId());
            button.setText(scaleLabelRes[i]);
            button.setTag(SCALE_VALUES[i]);
            scaleGroup.addView(button);
            if (Math.abs(SCALE_VALUES[i] - currentScale) < 0.001f) {
                checkedScale = i;
            }
        }
        scaleGroup.check(scaleGroup.getChildAt(checkedScale).getId());
        content.addView(scaleGroup);

        addTitle(content, activity.getString(R.string.circ_gif_anim_delay_title));
        final RadioGroup delayGroup = new RadioGroup(activity);
        delayGroup.setOrientation(RadioGroup.HORIZONTAL);
        final int[] delayLabelRes = {
                R.string.circ_export_gif_delay_10,
                R.string.circ_export_gif_delay_25,
                R.string.circ_export_gif_delay_50,
                R.string.circ_export_gif_delay_100,
                R.string.circ_export_gif_delay_200
        };
        int checkedDelay = 2;
        for (int i = 0; i < DELAY_CENTIS.length; i++) {
            final RadioButton button = new RadioButton(activity);
            button.setId(android.view.View.generateViewId());
            button.setText(delayLabelRes[i]);
            button.setTag(DELAY_CENTIS[i]);
            delayGroup.addView(button);
            if (DELAY_CENTIS[i] == currentDelayCentis) {
                checkedDelay = i;
            }
        }
        delayGroup.check(delayGroup.getChildAt(checkedDelay).getId());
        content.addView(delayGroup);

        final CheckBox animatedBox = new CheckBox(activity);
        animatedBox.setText(R.string.circ_gif_anim_enable);
        animatedBox.setChecked(currentAnimated);
        content.addView(animatedBox);

        addTitle(content, activity.getString(R.string.circ_gif_anim_frames_title));
        final EditText framesInput = new EditText(activity);
        framesInput.setInputType(InputType.TYPE_CLASS_NUMBER);
        framesInput.setHint(R.string.circ_gif_anim_frames_hint);
        framesInput.setText(String.valueOf(clamp(currentFrameCount, 4, 30, 12)));
        content.addView(framesInput);

        addTitle(content, activity.getString(R.string.circ_gif_anim_step_mode_title));
        final RadioGroup stepModeGroup = new RadioGroup(activity);
        stepModeGroup.setOrientation(RadioGroup.HORIZONTAL);
        final RadioButton halfStepButton = new RadioButton(activity);
        halfStepButton.setId(android.view.View.generateViewId());
        halfStepButton.setText(R.string.circ_gif_anim_step_half);
        stepModeGroup.addView(halfStepButton);
        final RadioButton tickButton = new RadioButton(activity);
        tickButton.setId(android.view.View.generateViewId());
        tickButton.setText(R.string.circ_gif_anim_step_tick);
        stepModeGroup.addView(tickButton);
        stepModeGroup.check(currentUseHalfSteps ? halfStepButton.getId() : tickButton.getId());
        content.addView(stepModeGroup);

        addTitle(content, activity.getString(R.string.circ_gif_anim_steps_title));
        final EditText stepsInput = new EditText(activity);
        stepsInput.setInputType(InputType.TYPE_CLASS_NUMBER);
        stepsInput.setHint(R.string.circ_gif_anim_steps_hint);
        stepsInput.setText(String.valueOf(clamp(currentStepsPerFrame, 1, 20, 1)));
        content.addView(stepsInput);

        final CheckBox loopBox = new CheckBox(activity);
        loopBox.setText(R.string.circ_gif_anim_loop_forever);
        loopBox.setChecked(currentLoopForever);
        content.addView(loopBox);

        final TextView note = new TextView(activity);
        note.setText(R.string.circ_gif_anim_note);
        note.setTextSize(12);
        content.addView(note);

        final ScrollView scroll = new ScrollView(activity);
        scroll.addView(content);
        final PreferencesStore store = new PreferencesStore(activity);
        PreferenceApplier.dialogBuilder(activity, store)
                .setTitle(PreferenceApplier.tr(activity, store,
                        R.string.circ_export_options_title, "Export options"))
                .setView(scroll)
                .setPositiveButton(R.string.circ_export_options_apply, (dialog, which) -> {
                    final RadioButton scaleButton = (RadioButton) scaleGroup.findViewById(
                            scaleGroup.getCheckedRadioButtonId());
                    final RadioButton delayButton = (RadioButton) delayGroup.findViewById(
                            delayGroup.getCheckedRadioButtonId());
                    final float scale = scaleButton == null || scaleButton.getTag() == null
                            ? 1f : (Float) scaleButton.getTag();
                    final int delay = delayButton == null || delayButton.getTag() == null
                            ? 50 : (Integer) delayButton.getTag();
                    final int frameCount = clamp(parseIntOr(framesInput.getText().toString(), 12),
                            4, 30, 12);
                    final int steps = clamp(parseIntOr(stepsInput.getText().toString(), 1),
                            1, 20, 1);
                    final boolean halfSteps = stepModeGroup.getCheckedRadioButtonId()
                            == halfStepButton.getId();
                    if (listener != null) {
                        listener.onExportOptions(scale, delay, animatedBox.isChecked(),
                                frameCount, halfSteps, steps, loopBox.isChecked());
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    /** Shows the generated print-ready PDF preview with print/share/save actions. */
    static void showPrinterPreviewDialog(Activity activity, Bitmap previewBitmap,
            String infoText, final PrinterPreviewListener listener) {
        final PreferencesStore store = new PreferencesStore(activity);
        final LinearLayout content = new LinearLayout(activity);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setGravity(Gravity.CENTER_HORIZONTAL);
        final int padding = Math.round(16 * activity.getResources().getDisplayMetrics().density);
        content.setPadding(padding, padding, padding, padding);

        final ImageView image = new ImageView(activity);
        image.setImageBitmap(previewBitmap);
        image.setAdjustViewBounds(true);
        image.setBackgroundColor(0xffffffff);
        final LinearLayout.LayoutParams imageParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        imageParams.bottomMargin = padding / 2;
        content.addView(image, imageParams);

        final TextView info = new TextView(activity);
        info.setText(infoText);
        info.setTextSize(12);
        content.addView(info, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final LinearLayout buttons = new LinearLayout(activity);
        buttons.setOrientation(LinearLayout.HORIZONTAL);
        buttons.setPadding(0, padding / 2, 0, 0);
        final int[] buttonLabelRes = {
                R.string.circ_print_preview_print,
                R.string.circ_print_preview_share,
                R.string.circ_print_preview_save,
                R.string.circ_print_preview_close
        };
        final String[] buttonLabelEn = {"Print", "Share", "Save", "Close"};
        final AlertDialog[] holder = new AlertDialog[1];
        for (int i = 0; i < buttonLabelRes.length; i++) {
            final Button button = new Button(activity);
            button.setText(PreferenceApplier.tr(activity, store, buttonLabelRes[i],
                    buttonLabelEn[i]));
            button.setAllCaps(false);
            final int action = i;
            button.setOnClickListener(view -> {
                if (action == 0) {
                    holder[0].dismiss();
                    if (listener != null) {
                        listener.onPrint();
                    }
                } else if (action == 1) {
                    if (listener != null) {
                        listener.onSharePdf();
                    }
                } else if (action == 2) {
                    holder[0].dismiss();
                    if (listener != null) {
                        listener.onSavePdf();
                    }
                } else {
                    holder[0].dismiss();
                }
            });
            final LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
            buttons.addView(button, params);
        }
        content.addView(buttons, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final AlertDialog dialog = PreferenceApplier.dialogBuilder(activity, store)
                .setTitle(PreferenceApplier.tr(activity, store,
                        R.string.circ_print_preview_title, "Print preview / printer view"))
                .setView(content)
                .create();
        holder[0] = dialog;
        dialog.setOnDismissListener(d -> {
            if (previewBitmap != null && !previewBitmap.isRecycled()) {
                previewBitmap.recycle();
            }
        });
        dialog.show();
    }

    private static int parseIntOr(String text, int fallback) {
        if (text == null) {
            return fallback;
        }
        try {
            return Integer.parseInt(text.trim());
        } catch (NumberFormatException error) {
            return fallback;
        }
    }

    private static int clamp(int value, int min, int max, int fallback) {
        if (value < min) {
            return min;
        }
        if (value > max) {
            return max;
        }
        return value;
    }

    private static void addTitle(LinearLayout parent, String text) {
        final TextView title = new TextView(parent.getContext());
        title.setText(text);
        title.setTextSize(13);
        parent.addView(title);
    }
}
