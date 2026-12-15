package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.ExternalToolService;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * External tool configuration and script-generation workbench.
 *
 * <p>Reads/saves the three tool paths through {@link PreferencesStore} (via
 * {@link ExternalToolService}), shows path availability, and generates
 * deterministic Yosys/Questa/Vivado scripts for copy or SAF export. No
 * external executable is launched on the device.
 */
public final class ExternalToolsActivity extends Activity {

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
        PreferenceApplier.localize(this, R.id.btn_external_save_paths, preferences, R.string.external_tools_btn_save_paths, "Save paths");
        PreferenceApplier.localize(this, R.id.btn_external_refresh, preferences, R.string.external_tools_btn_refresh, "Refresh status");
        PreferenceApplier.localize(this, R.id.btn_external_back, preferences, R.string.verilog_back, "Back");
    }

    private static final int REQUEST_SAVE_SCRIPT = 81;

    private static final String SAMPLE_VERILOG =
            "module top (\n"
            + "  input a,\n"
            + "  input b,\n"
            + "  output y\n"
            + ");\n"
            + "  assign y = a & b;\n"
            + "endmodule\n";

    private ExternalToolService service;
    private ExecutorService io;

    private EditText vhdlPathInput;
    private EditText yosysPathInput;
    private EditText fpgaPathInput;
    private TextView vhdlStatusView;
    private TextView yosysStatusView;
    private TextView fpgaStatusView;
    private EditText sourceEditor;
    private EditText topNameInput;
    private TextView previewView;
    private TextView headerStatusView;

    private String pendingSaveText;
    private String pendingSaveName;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_external_tools);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });

        service = new ExternalToolService(new PreferencesStore(this));
        io = Executors.newSingleThreadExecutor();

        headerStatusView = findViewById(R.id.external_tools_status);
        vhdlPathInput = findViewById(R.id.external_vhdl_path);
        yosysPathInput = findViewById(R.id.external_yosys_path);
        fpgaPathInput = findViewById(R.id.external_fpga_path);
        vhdlStatusView = findViewById(R.id.external_vhdl_status);
        yosysStatusView = findViewById(R.id.external_yosys_status);
        fpgaStatusView = findViewById(R.id.external_fpga_status);
        sourceEditor = findViewById(R.id.external_source_editor);
        topNameInput = findViewById(R.id.external_top_name);
        previewView = findViewById(R.id.external_preview);

        vhdlPathInput.setText(service.getVhdlSimulatorPath());
        yosysPathInput.setText(service.getYosysPath());
        fpgaPathInput.setText(service.getFpgaToolsPath());
        sourceEditor.setText(SAMPLE_VERILOG);
        topNameInput.setText("top");

        refreshSavedStatuses();
        setHeaderStatus(getString(R.string.external_tools_status_ready), false);

        findViewById(R.id.btn_external_save_paths).setOnClickListener(view -> savePaths());
        findViewById(R.id.btn_external_refresh).setOnClickListener(view -> refreshCurrentStatuses());
        findViewById(R.id.btn_external_back).setOnClickListener(view -> finish());

        findViewById(R.id.btn_external_gen_yosys).setOnClickListener(view ->
                showDescriptor(buildDescriptor(0)));
        findViewById(R.id.btn_external_copy_yosys).setOnClickListener(view ->
                copyDescriptor(buildDescriptor(0)));
        findViewById(R.id.btn_external_save_yosys).setOnClickListener(view ->
                requestSave(buildDescriptor(0)));

        findViewById(R.id.btn_external_gen_vivado).setOnClickListener(view ->
                showDescriptor(buildDescriptor(1)));
        findViewById(R.id.btn_external_copy_vivado).setOnClickListener(view ->
                copyDescriptor(buildDescriptor(1)));
        findViewById(R.id.btn_external_save_vivado).setOnClickListener(view ->
                requestSave(buildDescriptor(1)));

        findViewById(R.id.btn_external_gen_questa).setOnClickListener(view ->
                showDescriptor(buildDescriptor(2)));
        findViewById(R.id.btn_external_copy_questa).setOnClickListener(view ->
                copyDescriptor(buildDescriptor(2)));
        findViewById(R.id.btn_external_save_questa).setOnClickListener(view ->
                requestSave(buildDescriptor(2)));
    }

    @Override
    protected void onDestroy() {
        if (io != null) {
            io.shutdownNow();
        }
        super.onDestroy();
    }

    private void savePaths() {
        service.updateVhdlSimulatorPath(vhdlPathInput.getText().toString());
        service.updateYosysPath(yosysPathInput.getText().toString());
        service.updateFpgaToolsPath(fpgaPathInput.getText().toString());
        vhdlPathInput.setText(service.getVhdlSimulatorPath());
        yosysPathInput.setText(service.getYosysPath());
        fpgaPathInput.setText(service.getFpgaToolsPath());
        refreshSavedStatuses();
        setHeaderStatus(getString(R.string.external_tools_status_paths_saved), false);
        Toast.makeText(this, R.string.external_tools_status_paths_saved, Toast.LENGTH_SHORT).show();
    }

    private void refreshSavedStatuses() {
        setStatusLine(vhdlStatusView, R.string.external_tools_vhdl_label,
                service.validateVhdlSimulatorPath());
        setStatusLine(yosysStatusView, R.string.external_tools_yosys_label,
                service.validateYosysPath());
        setStatusLine(fpgaStatusView, R.string.external_tools_fpga_label,
                service.validateFpgaToolsPath());
    }

    private void refreshCurrentStatuses() {
        setStatusLine(vhdlStatusView, R.string.external_tools_vhdl_label,
                ExternalToolService.validatePath(vhdlPathInput.getText().toString()));
        setStatusLine(yosysStatusView, R.string.external_tools_yosys_label,
                ExternalToolService.validatePath(yosysPathInput.getText().toString()));
        setStatusLine(fpgaStatusView, R.string.external_tools_fpga_label,
                ExternalToolService.validatePath(fpgaPathInput.getText().toString()));
        setHeaderStatus(getString(R.string.external_tools_status_ready), false);
    }

    private void setStatusLine(TextView view, int labelRes,
            ExternalToolService.PathStatus status) {
        view.setText(getString(R.string.external_tools_status_line,
                getString(labelRes), status.describe()));
        view.setTextColor(status.isAvailable() ? 0xFF4ADE80
                : (status.availability == ExternalToolService.Availability.EMPTY
                ? (palette != null ? palette.textSecondary : 0xFF94A3B8) : 0xFFFBBF24));
    }

    private void setHeaderStatus(String text, boolean error) {
        headerStatusView.setText(error ? text : PreferenceApplier.pick(preferences, getString(R.string.external_tools_title), "External Tools Workbench") + " · " + text);
        headerStatusView.setTextColor(error ? 0xFFF87171 : (palette != null ? palette.textPrimary : 0xFFE2E8F0));
    }

    private ExternalToolService.ScriptDescriptor buildDescriptor(int kind) {
        final String source = sourceEditor.getText().toString();
        final String rawTop = topNameInput.getText().toString().trim();
        final String fallbackTop = rawTop.isEmpty() ? "top" : rawTop;
        if (kind == 0) {
            return service.createYosysDescriptor(source, fallbackTop);
        }
        if (kind == 1) {
            return service.createFpgaDescriptor(fallbackTop,
                    ExternalToolService.FpgaVendor.VIVADO,
                    ExternalToolService.DEFAULT_VIVADO_PART);
        }
        return service.createQuestaDescriptor(fallbackTop, fallbackTop + ".vhd");
    }

    private void showDescriptor(ExternalToolService.ScriptDescriptor descriptor) {
        final StringBuilder builder = new StringBuilder();
        builder.append(descriptor.title).append(" (").append(descriptor.fileName).append(")\n");
        builder.append(tr("命令预览: ", "Command preview: ")).append(descriptor.commandPreview).append("\n");
        builder.append("----------------------------------------\n");
        builder.append(descriptor.content);
        for (ExternalToolService.GeneratedFile companion : descriptor.companionFiles) {
            builder.append("----------------------------------------\n");
            builder.append(getString(R.string.external_tools_companion_format,
                    companion.fileName + " · " + companion.description)).append("\n");
            builder.append(companion.content);
        }
        if (!descriptor.notes.isEmpty()) {
            builder.append("----------------------------------------\n");
            builder.append(getString(R.string.external_tools_notes_format,
                    joinNotes(descriptor))).append("\n");
        }
        previewView.setText(builder.toString());
        setHeaderStatus(descriptor.title + " · " + descriptor.fileName, false);
    }

    private static String joinNotes(ExternalToolService.ScriptDescriptor descriptor) {
        final StringBuilder builder = new StringBuilder();
        for (int i = 0; i < descriptor.notes.size(); i++) {
            if (i > 0) {
                builder.append(" ");
            }
            builder.append(descriptor.notes.get(i));
        }
        return builder.toString();
    }

    private void copyDescriptor(ExternalToolService.ScriptDescriptor descriptor) {
        showDescriptor(descriptor);
        final StringBuilder text = new StringBuilder(descriptor.content);
        for (ExternalToolService.GeneratedFile companion : descriptor.companionFiles) {
            text.append('\n').append("# --- ").append(companion.fileName).append(" ---\n")
                    .append(companion.content);
        }
        try {
            final ClipboardManager clipboard =
                    (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            if (clipboard == null) {
                throw new IllegalStateException("clipboard unavailable");
            }
            clipboard.setPrimaryClip(ClipData.newPlainText(descriptor.fileName, text.toString()));
            Toast.makeText(this, getString(R.string.external_tools_copied, descriptor.fileName),
                    Toast.LENGTH_SHORT).show();
        } catch (RuntimeException error) {
            final String message = error.getMessage() == null
                    ? error.getClass().getSimpleName() : error.getMessage();
            Toast.makeText(this, getString(R.string.external_tools_copy_failed, message),
                    Toast.LENGTH_LONG).show();
        }
    }

    private void requestSave(ExternalToolService.ScriptDescriptor descriptor) {
        showDescriptor(descriptor);
        final StringBuilder text = new StringBuilder(descriptor.content);
        for (ExternalToolService.GeneratedFile companion : descriptor.companionFiles) {
            text.append('\n').append("# --- ").append(companion.fileName).append(" ---\n")
                    .append(companion.content);
        }
        pendingSaveText = text.toString();
        pendingSaveName = descriptor.fileName;
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("text/plain");
        intent.putExtra(Intent.EXTRA_TITLE, pendingSaveName);
        try {
            startActivityForResult(intent, REQUEST_SAVE_SCRIPT);
        } catch (ActivityNotFoundException error) {
            pendingSaveText = null;
            pendingSaveName = null;
            Toast.makeText(this, getString(R.string.external_tools_save_failed,
                    describe(error)), Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_SAVE_SCRIPT) {
            return;
        }
        final String text = pendingSaveText;
        final String name = pendingSaveName;
        pendingSaveText = null;
        pendingSaveName = null;
        if (resultCode != RESULT_OK) {
            Toast.makeText(this, R.string.external_tools_cancelled, Toast.LENGTH_SHORT).show();
            return;
        }
        if (data == null || data.getData() == null || text == null || name == null) {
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
                        Toast.makeText(this, getString(R.string.external_tools_saved, name),
                                Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (IOException | RuntimeException error) {
                final String message = describe(error);
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        Toast.makeText(this,
                                getString(R.string.external_tools_save_failed, message),
                                Toast.LENGTH_LONG).show();
                    }
                });
            }
        });
    }

    private static String describe(Throwable error) {
        if (error == null) {
            return "unknown error";
        }
        final String message = error.getMessage();
        return message == null || message.isEmpty()
                ? error.getClass().getSimpleName() : message;
    }
}
