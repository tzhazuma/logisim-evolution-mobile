package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.TclInterpreter;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Interactive console for the bounded Tcl subset interpreter.
 * Script state (variables and procedures) persists across runs while the
 * activity stays open; the interpreter performs no filesystem or network I/O.
 */
public final class TclConsoleActivity extends Activity {

    private PreferencesStore preferences;
    private PreferenceApplier.Palette palette;

    private String tr(String zh, String en) {
        return PreferenceApplier.pick(preferences, zh, en);
    }

    @Override
    protected void onResume() {
        super.onResume();
        preferences = new PreferencesStore(this);
        palette = PreferenceApplier.apply(this, preferences);
        applyLocalization();
    }

    private void applyLocalization() {
        PreferenceApplier.localize(this, R.id.btn_tcl_run, preferences, R.string.tcl_btn_run, "Run");
        PreferenceApplier.localize(this, R.id.btn_tcl_sample, preferences, R.string.tcl_btn_sample, "Insert sample");
        PreferenceApplier.localize(this, R.id.btn_tcl_clear_editor, preferences, R.string.tcl_btn_clear_editor, "Clear editor");
        PreferenceApplier.localize(this, R.id.btn_tcl_clear_output, preferences, R.string.tcl_btn_clear_output, "Clear output");
        PreferenceApplier.localize(this, R.id.btn_tcl_save_script, preferences, R.string.tcl_btn_save_script, "Save script");
        PreferenceApplier.localize(this, R.id.btn_tcl_save_output, preferences, R.string.tcl_btn_save_output, "Save output");
    }

    private static final int REQUEST_SAVE_SCRIPT = 71;
    private static final int REQUEST_SAVE_OUTPUT = 72;
    private static final int MAX_COMMANDS = TclInterpreter.DEFAULT_MAX_COMMANDS;

    private static final String SAMPLE_SCRIPT =
            "# 计算 1 到 n 的平方和\n"
            + "set n 5\n"
            + "\n"
            + "proc square_sum {limit} {\n"
            + "    set total 0\n"
            + "    for {set i 1} {$i <= $limit} {incr i} {\n"
            + "        set sq [expr {$i * $i}]\n"
            + "        puts \"i=$i  square=$sq\"\n"
            + "        set total [expr {$total + $sq}]\n"
            + "    }\n"
            + "    return $total\n"
            + "}\n"
            + "\n"
            + "set answer [square_sum $n]\n"
            + "puts \"平方和 = $answer\"\n"
            + "set answer\n";

    public static void open(Context context) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        try {
            context.startActivity(new Intent(context, TclConsoleActivity.class));
        } catch (ActivityNotFoundException error) {
            Toast.makeText(context,
                    "TclConsoleActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private TextView statusView;
    private EditText editorView;
    private TextView outputView;
    private TclInterpreter interpreter;
    private ExecutorService io;

    private String pendingSaveText;
    private String pendingSaveName;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_tcl_console);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });

        statusView = findViewById(R.id.tcl_status);
        editorView = findViewById(R.id.tcl_editor);
        outputView = findViewById(R.id.tcl_output);
        interpreter = new TclInterpreter(
                new TclInterpreter.TclOptions().setMaxCommands(MAX_COMMANDS));
        io = Executors.newSingleThreadExecutor();

        editorView.setText(SAMPLE_SCRIPT);
        setStatus(getString(R.string.tcl_status_ready, MAX_COMMANDS), false);

        Button runButton = findViewById(R.id.btn_tcl_run);
        Button sampleButton = findViewById(R.id.btn_tcl_sample);
        Button clearEditorButton = findViewById(R.id.btn_tcl_clear_editor);
        Button clearOutputButton = findViewById(R.id.btn_tcl_clear_output);
        Button saveScriptButton = findViewById(R.id.btn_tcl_save_script);
        Button saveOutputButton = findViewById(R.id.btn_tcl_save_output);

        runButton.setOnClickListener(view -> runScript());
        sampleButton.setOnClickListener(view -> {
            editorView.setText(SAMPLE_SCRIPT);
            setStatus(getString(R.string.tcl_status_ready, MAX_COMMANDS), false);
        });
        clearEditorButton.setOnClickListener(view -> editorView.setText(""));
        clearOutputButton.setOnClickListener(view -> {
            outputView.setText("");
            setStatus(getString(R.string.tcl_status_ready, MAX_COMMANDS), false);
        });
        saveScriptButton.setOnClickListener(view -> requestSave(false));
        saveOutputButton.setOnClickListener(view -> requestSave(true));
    }

    private void setStatus(String text, boolean error) {
        statusView.setText(text);
        statusView.setTextColor(error ? 0xFFF87171 : (palette != null ? palette.textPrimary : 0xFFE2E8F0));
    }

    private void runScript() {
        final String script = editorView.getText().toString();
        try {
            final TclInterpreter.TclResult result = interpreter.eval(script);
            final StringBuilder display = new StringBuilder();
            if (result.success) {
                display.append(getString(R.string.tcl_section_result)).append('\n');
                display.append(result.result.isEmpty()
                        ? getString(R.string.tcl_section_result_empty) : result.result);
                display.append("\n\n").append(getString(R.string.tcl_section_output)).append('\n');
                display.append(result.output.isEmpty()
                        ? getString(R.string.tcl_section_output_empty) : result.output);
                outputView.setText(display.toString());
                setStatus(getString(R.string.tcl_status_ok, result.commandsExecuted,
                        MAX_COMMANDS), false);
            } else {
                display.append(getString(R.string.tcl_section_error)).append('\n');
                display.append(result.error);
                if (!result.output.isEmpty()) {
                    display.append("\n\n").append(getString(R.string.tcl_section_output))
                            .append('\n').append(result.output);
                }
                outputView.setText(display.toString());
                setStatus(getString(R.string.tcl_status_error, result.commandsExecuted,
                        result.error), true);
            }
        } catch (RuntimeException error) {
            final String message = describe(error);
            outputView.setText(getString(R.string.tcl_section_error) + "\n" + message);
            setStatus(message, true);
        }
    }

    private void requestSave(boolean output) {
        final String text = output ? outputView.getText().toString()
                : editorView.getText().toString();
        if (text.trim().isEmpty()) {
            Toast.makeText(this, R.string.tcl_export_empty, Toast.LENGTH_SHORT).show();
            return;
        }
        pendingSaveText = text;
        pendingSaveName = getString(output
                ? R.string.tcl_save_output_name : R.string.tcl_save_script_name);
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("text/plain");
        intent.putExtra(Intent.EXTRA_TITLE, pendingSaveName);
        try {
            startActivityForResult(intent, output ? REQUEST_SAVE_OUTPUT : REQUEST_SAVE_SCRIPT);
        } catch (ActivityNotFoundException error) {
            pendingSaveText = null;
            pendingSaveName = null;
            Toast.makeText(this, getString(R.string.tcl_export_failed, describe(error)),
                    Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_SAVE_SCRIPT && requestCode != REQUEST_SAVE_OUTPUT) {
            return;
        }
        final String text = pendingSaveText;
        final String name = pendingSaveName;
        pendingSaveText = null;
        pendingSaveName = null;
        if (resultCode != RESULT_OK || data == null || data.getData() == null
                || text == null || name == null) {
            return;
        }
        final Uri uri = data.getData();
        final byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        if (io == null || io.isShutdown() || isFinishing() || isDestroyed()) {
            return;
        }
        io.submit(() -> {
            try (OutputStream stream = getContentResolver().openOutputStream(uri, "w")) {
                if (stream == null) {
                    throw new IOException(tr("无法打开输出流", "Unable to open output stream"));
                }
                stream.write(bytes);
                stream.flush();
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        Toast.makeText(this, getString(R.string.tcl_export_saved, name),
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                final String message = describe(error);
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        Toast.makeText(this, getString(R.string.tcl_export_failed, message),
                                Toast.LENGTH_LONG).show();
                    }
                });
            }
        });
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (io != null) {
            io.shutdown();
        }
    }

    private static String describe(Throwable error) {
        final String message = error.getMessage();
        return message == null || message.isEmpty() ? error.getClass().getSimpleName() : message;
    }
}
