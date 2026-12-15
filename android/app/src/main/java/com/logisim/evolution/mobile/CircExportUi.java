package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Bitmap;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;

/** Compact option and printer-preview dialogs for circuit exports. */
final class CircExportUi {

    interface ExportOptionsListener {
        void onExportOptions(float scale, int gifDelayCentis);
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

    /** Shows the export scale and GIF delay dialog. */
    static void showExportOptionsDialog(Activity activity, float currentScale,
            int currentDelayCentis, ExportOptionsListener listener) {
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

        addTitle(content, activity.getString(R.string.circ_export_gif_delay_title));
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

        final TextView note = new TextView(activity);
        note.setText(R.string.circ_export_gif_note);
        note.setTextSize(12);
        content.addView(note);

        final ScrollView scroll = new ScrollView(activity);
        scroll.addView(content);
        new AlertDialog.Builder(activity)
                .setTitle(R.string.circ_export_options_title)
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
                    if (listener != null) {
                        listener.onExportOptions(scale, delay);
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    /** Shows the generated print-ready PDF preview with print/share/save actions. */
    static void showPrinterPreviewDialog(Activity activity, Bitmap previewBitmap,
            String infoText, final PrinterPreviewListener listener) {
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
        final AlertDialog[] holder = new AlertDialog[1];
        for (int i = 0; i < buttonLabelRes.length; i++) {
            final Button button = new Button(activity);
            button.setText(buttonLabelRes[i]);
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

        final AlertDialog dialog = new AlertDialog.Builder(activity)
                .setTitle(R.string.circ_print_preview_title)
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

    private static void addTitle(LinearLayout parent, String text) {
        final TextView title = new TextView(parent.getContext());
        title.setText(text);
        title.setTextSize(13);
        parent.addView(title);
    }
}
