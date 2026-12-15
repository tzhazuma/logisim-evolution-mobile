package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.Value;
import com.logisim.evolution.mobile.core.VhdlCore;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Native VHDL editor and validation workbench backed by {@link VhdlCore} and
 * {@link VhdlCore.VhdlSimulator}.
 */
public final class VhdlEditorActivity extends Activity {

    public static final String EXTRA_VHDL_TEXT =
            "com.logisim.evolution.mobile.extra.VHDL_TEXT";
    public static final String EXTRA_CIRCUIT_NAME =
            "com.logisim.evolution.mobile.extra.VHDL_CIRCUIT_NAME";

    private static final int REQUEST_EXPORT = 61;

    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_MUTED = 0xFF94A3B8;
    private static final int COLOR_ERROR = 0xFFF87171;
    private static final int COLOR_ACCENT = 0xFF38BDF8;

    private static final String SAMPLE_VHDL =
            "library ieee;\n"
            + "use ieee.std_logic_1164.all;\n"
            + "\n"
            + "entity half_adder is\n"
            + "  port(\n"
            + "    a : in std_logic;\n"
            + "    b : in std_logic;\n"
            + "    s : out std_logic;\n"
            + "    c : out std_logic\n"
            + "  );\n"
            + "end half_adder;\n"
            + "\n"
            + "architecture rtl of half_adder is\n"
            + "begin\n"
            + "  s <= a xor b;\n"
            + "  c <= a and b;\n"
            + "end rtl;\n";

    /** Opens the VHDL workbench with {@code initialText} (or the sample when blank). */
    public static void open(Context context, String initialText) {
        open(context, initialText, null);
    }

    /** Opens the VHDL workbench with {@code initialText} and a circuit name for export. */
    public static void open(Context context, String initialText, String circuitName) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        final Intent intent = new Intent(context, VhdlEditorActivity.class)
                .putExtra(EXTRA_VHDL_TEXT, initialText == null ? "" : initialText)
                .putExtra(EXTRA_CIRCUIT_NAME, circuitName == null ? "" : circuitName);
        try {
            context.startActivity(intent);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(context,
                    "VhdlEditorActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private EditText sourceEditor;
    private EditText entityInput;
    private EditText portsInput;
    private EditText stimulusInput;
    private CheckBox clockCheck;
    private TextView statusView;
    private TextView resultView;

    private String circuitName = "";
    private String pendingExportText;
    private String pendingExportName;
    private ExecutorService io;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_vhdl_editor);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        io = Executors.newSingleThreadExecutor();

        statusView = findViewById(R.id.vhdl_status);
        sourceEditor = findViewById(R.id.vhdl_source);
        entityInput = findViewById(R.id.vhdl_entity_input);
        portsInput = findViewById(R.id.vhdl_ports_input);
        stimulusInput = findViewById(R.id.vhdl_stimulus_input);
        clockCheck = findViewById(R.id.vhdl_clock_check);
        resultView = findViewById(R.id.vhdl_result);

        final Intent intent = getIntent();
        final String extraText = intent == null ? null : intent.getStringExtra(EXTRA_VHDL_TEXT);
        final String extraName = intent == null ? null : intent.getStringExtra(EXTRA_CIRCUIT_NAME);
        circuitName = extraName == null ? "" : extraName.trim();
        sourceEditor.setText(extraText != null && !extraText.isBlank() ? extraText : SAMPLE_VHDL);
        entityInput.setText(circuitName.isEmpty()
                ? "half_adder" : sanitizeEntityName(circuitName));
        portsInput.setText("a:in,b:in,s:out,c:out");
        stimulusInput.setText("a=1,b=0");
        if (!circuitName.isEmpty()) {
            statusView.setText(getString(R.string.vhdl_title_named, circuitName));
        }

        Button parseButton = findViewById(R.id.btn_vhdl_parse);
        Button normalizeButton = findViewById(R.id.btn_vhdl_normalize);
        Button templateButton = findViewById(R.id.btn_vhdl_template);
        Button simButton = findViewById(R.id.btn_vhdl_sim);
        Button exportButton = findViewById(R.id.btn_vhdl_export);
        Button backButton = findViewById(R.id.btn_vhdl_back);
        parseButton.setOnClickListener(view -> parseAndValidate());
        normalizeButton.setOnClickListener(view -> normalizeVhdl());
        templateButton.setOnClickListener(view -> generateTemplate());
        simButton.setOnClickListener(view -> simulate());
        exportButton.setOnClickListener(view -> exportVhdl());
        backButton.setOnClickListener(view -> finish());
    }

    @Override
    protected void onDestroy() {
        if (io != null) {
            io.shutdownNow();
        }
        super.onDestroy();
    }

    private static final class Checked {
        final VhdlCore.VhdlModel model;
        final List<VhdlCore.Diagnostic> diagnostics;
        final int errors;
        final int warnings;

        Checked(VhdlCore.VhdlModel model, List<VhdlCore.Diagnostic> diagnostics) {
            this.model = model;
            this.diagnostics = diagnostics;
            int e = 0;
            for (VhdlCore.Diagnostic d : diagnostics) {
                if (d.error) {
                    e++;
                }
            }
            this.errors = e;
            this.warnings = diagnostics.size() - e;
        }

        boolean ok() {
            return errors == 0;
        }
    }

    private Checked parseCurrent() {
        final VhdlCore.VhdlParseResult parsed = VhdlCore.parse(sourceEditor.getText().toString());
        final List<VhdlCore.Diagnostic> all = new ArrayList<>(parsed.diagnostics);
        if (parsed.model != null) {
            for (VhdlCore.Diagnostic d : VhdlCore.validate(parsed.model)) {
                all.add(d);
            }
        }
        return new Checked(parsed.model, all);
    }

    private String formatDiagnostics(Checked checked) {
        final StringBuilder sb = new StringBuilder();
        for (VhdlCore.Diagnostic d : checked.diagnostics) {
            if (sb.length() > 0) {
                sb.append('\n');
            }
            if (d.error) {
                sb.append(getString(R.string.vhdl_diag_error, d.line, d.column, d.message));
            } else {
                sb.append(getString(R.string.vhdl_diag_warning, d.line, d.column, d.message));
            }
        }
        return sb.toString();
    }

    private void setStatus(String text, boolean error) {
        statusView.setText(text);
        statusView.setTextColor(error ? COLOR_ERROR : COLOR_TEXT);
    }

    private void showResult(String text, boolean error) {
        resultView.setText(text);
        resultView.setTextColor(error ? COLOR_ERROR : COLOR_TEXT);
    }

    private void parseAndValidate() {
        final Checked checked = parseCurrent();
        final StringBuilder sb = new StringBuilder();
        if (checked.ok()) {
            final int entities = checked.model == null ? 0 : checked.model.entities.size();
            final int arches = checked.model == null ? 0 : checked.model.architectures.size();
            sb.append(getString(R.string.vhdl_parse_ok, entities, arches, checked.warnings));
            for (VhdlCore.Diagnostic d : checked.diagnostics) {
                sb.append('\n').append(getString(R.string.vhdl_diag_warning,
                        d.line, d.column, d.message));
            }
            setStatus(getString(R.string.vhdl_parse_ok, entities, arches, checked.warnings), false);
            showResult(sb.toString(), false);
        } else {
            final String diags = formatDiagnostics(checked);
            sb.append(getString(R.string.vhdl_parse_failed, checked.errors, checked.warnings));
            if (!diags.isEmpty()) {
                sb.append('\n').append(diags);
            }
            setStatus(getString(R.string.vhdl_parse_failed, checked.errors, checked.warnings), true);
            showResult(sb.toString(), true);
        }
    }

    private void normalizeVhdl() {
        final Checked checked = parseCurrent();
        if (!checked.ok()) {
            setStatus(getString(R.string.vhdl_parse_failed, checked.errors, checked.warnings), true);
            showResult(formatDiagnostics(checked), true);
            return;
        }
        final String pretty = VhdlCore.toVhdl(checked.model);
        sourceEditor.setText(pretty);
        setStatus(getString(R.string.vhdl_normalized, pretty.getBytes(StandardCharsets.UTF_8).length),
                false);
        showResult(pretty, false);
    }

    private void generateTemplate() {
        final String entityName = entityInput.getText().toString().trim();
        final String portsText = portsInput.getText().toString().trim();
        final List<VhdlCore.Port> ports = new ArrayList<>();
        if (!portsText.isEmpty()) {
            final String[] tokens = portsText.split("[,;\\s]+");
            for (String token : tokens) {
                if (token.isEmpty()) {
                    continue;
                }
                final String[] parts = token.split(":");
                if (parts.length < 2 || parts.length > 3 || parts[0].trim().isEmpty()) {
                    fail(getString(R.string.vhdl_template_bad_port, token));
                    return;
                }
                final String name = parts[0].trim().toLowerCase(Locale.ROOT);
                final String dirText = parts[1].trim().toLowerCase(Locale.ROOT);
                final VhdlCore.Direction direction;
                switch (dirText) {
                    case "in":
                        direction = VhdlCore.Direction.IN;
                        break;
                    case "out":
                        direction = VhdlCore.Direction.OUT;
                        break;
                    case "inout":
                        direction = VhdlCore.Direction.INOUT;
                        break;
                    default:
                        fail(getString(R.string.vhdl_template_bad_port, token));
                        return;
                }
                int width = 1;
                if (parts.length == 3) {
                    try {
                        width = Integer.parseInt(parts[2].trim());
                    } catch (NumberFormatException error) {
                        width = -1;
                    }
                    if (width < 1 || width > Value.MAX_WIDTH) {
                        fail(getString(R.string.vhdl_template_bad_width, name));
                        return;
                    }
                }
                ports.add(VhdlCore.port(name, direction, width));
            }
        }
        try {
            final String text = VhdlCore.template(entityName, ports);
            sourceEditor.setText(text);
            final String shownName = entityName.isEmpty() ? "circuit" : entityName;
            setStatus(getString(R.string.vhdl_template_done, shownName, ports.size()), false);
            showResult(text, false);
        } catch (RuntimeException error) {
            fail(describe(error));
        }
    }

    private void simulate() {
        final Checked checked = parseCurrent();
        if (!checked.ok()) {
            setStatus(getString(R.string.vhdl_parse_failed, checked.errors, checked.warnings), true);
            showResult(formatDiagnostics(checked), true);
            return;
        }
        if (checked.model == null || checked.model.entities.isEmpty()) {
            fail(getString(R.string.vhdl_sim_no_entity));
            return;
        }
        try {
            final VhdlCore.VhdlSimulator simulator = VhdlCore.simulator(checked.model);
            final VhdlCore.Entity entity = checked.model.entities.get(0);
            final Map<String, VhdlCore.Port> inputPorts = new LinkedHashMap<>();
            final Map<String, VhdlCore.Port> inputByLower = new LinkedHashMap<>();
            for (VhdlCore.Port port : entity.ports) {
                if (port.direction == VhdlCore.Direction.IN
                        || port.direction == VhdlCore.Direction.INOUT) {
                    inputPorts.put(port.name, port);
                    inputByLower.put(port.name.toLowerCase(Locale.ROOT), port);
                }
            }
            final Map<String, Value> stimulus = new LinkedHashMap<>();
            final String raw = stimulusInput.getText().toString().trim();
            if (!raw.isEmpty()) {
                for (String token : raw.split("[,;\\s]+")) {
                    if (token.isEmpty()) {
                        continue;
                    }
                    final int eq = token.indexOf('=');
                    if (eq <= 0 || eq == token.length() - 1) {
                        fail(getString(R.string.vhdl_sim_bad_token, token));
                        return;
                    }
                    final String name = token.substring(0, eq).trim().toLowerCase(Locale.ROOT);
                    final String valueText = token.substring(eq + 1).trim();
                    final VhdlCore.Port port = inputByLower.get(name);
                    if (port == null) {
                        fail(getString(R.string.vhdl_sim_unknown_port, name));
                        return;
                    }
                    stimulus.put(port.name, parseValue(port, valueText));
                }
            }
            for (VhdlCore.Port port : entity.ports) {
                if ((port.direction == VhdlCore.Direction.IN
                        || port.direction == VhdlCore.Direction.INOUT)
                        && !stimulus.containsKey(port.name)) {
                    stimulus.put(port.name, Value.unknown(port.width()));
                }
            }
            final boolean clock = clockCheck.isChecked();
            final Map<String, Value> outputs = simulator.evaluate(stimulus, clock);
            final StringBuilder sb = new StringBuilder();
            final StringBuilder inLine = new StringBuilder();
            for (Map.Entry<String, Value> entry : stimulus.entrySet()) {
                if (inLine.length() > 0) {
                    inLine.append(", ");
                }
                inLine.append(entry.getKey()).append('=').append(entry.getValue().toBinaryString());
            }
            for (Map.Entry<String, Value> entry : outputs.entrySet()) {
                if (sb.length() > 0) {
                    sb.append('\n');
                }
                sb.append(getString(R.string.vhdl_sim_output_line, entry.getKey(),
                        entry.getValue().toBinaryString()));
            }
            if (sb.length() == 0) {
                sb.append(getString(R.string.vhdl_sim_no_output));
            }
            final String mode = clock
                    ? getString(R.string.vhdl_sim_result_clock)
                    : getString(R.string.vhdl_sim_result_comb);
            final StringBuilder head = new StringBuilder(mode);
            if (inLine.length() > 0) {
                head.append(" · ").append(inLine);
            }
            final String lastError = simulator.lastError();
            if (lastError != null && !lastError.isEmpty()) {
                head.append(" · ").append(lastError);
            }
            final String out = getString(R.string.vhdl_sim_result, head.toString(),
                    simulator.isSequential() ? " · 时序" : " · 组合", sb.toString());
            setStatus(getString(R.string.vhdl_sim), false);
            showResult(out, false);
        } catch (RuntimeException error) {
            fail(describe(error));
        }
    }

    private Value parseValue(VhdlCore.Port port, String raw) {
        final int width = port.width();
        String text = raw.trim();
        if (text.length() >= 2 && text.startsWith("\"") && text.endsWith("\"")) {
            text = text.substring(1, text.length() - 1);
        }
        if (text.length() == 1 && width == 1) {
            final char ch = Character.toUpperCase(text.charAt(0));
            switch (ch) {
                case '0':
                    return Value.FALSE;
                case '1':
                    return Value.TRUE;
                case 'X':
                case 'U':
                case 'Z':
                    return Value.UNKNOWN;
                case 'E':
                    return Value.ERROR;
                default:
                    throw new IllegalArgumentException(
                            getString(R.string.vhdl_sim_bad_value, port.name, raw));
            }
        }
        if (text.length() > width || text.length() == 0) {
            throw new IllegalArgumentException(
                    getString(R.string.vhdl_sim_bad_value, port.name, raw));
        }
        Value value = Value.unknown(width);
        final int offset = width - text.length();
        for (int i = 0; i < text.length(); i++) {
            final char ch = Character.toUpperCase(text.charAt(i));
            final int bitIndex = width - 1 - (offset + i);
            final Value.Signal bit;
            switch (ch) {
                case '0':
                    bit = Value.Signal.FALSE;
                    break;
                case '1':
                    bit = Value.Signal.TRUE;
                    break;
                case 'X':
                case 'U':
                case 'Z':
                case '-':
                    bit = Value.Signal.UNKNOWN;
                    break;
                case 'E':
                    bit = Value.Signal.ERROR;
                    break;
                default:
                    throw new IllegalArgumentException(
                            getString(R.string.vhdl_sim_bad_value, port.name, raw));
            }
            value = value.set(bitIndex, bit);
        }
        return value;
    }

    private void exportVhdl() {
        final String text = sourceEditor.getText().toString();
        if (text.trim().isEmpty()) {
            fail(getString(R.string.vhdl_export_empty));
            return;
        }
        String base = circuitName;
        if (base.isEmpty()) {
            base = entityInput.getText().toString().trim();
        }
        if (base.isEmpty()) {
            base = "circuit";
        }
        base = sanitizeFileName(base);
        pendingExportText = text;
        pendingExportName = base.toLowerCase(Locale.ROOT).endsWith(".vhd")
                ? base : base + ".vhd";
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("text/plain");
        intent.putExtra(Intent.EXTRA_TITLE, pendingExportName);
        try {
            startActivityForResult(intent, REQUEST_EXPORT);
        } catch (ActivityNotFoundException error) {
            pendingExportText = null;
            pendingExportName = null;
            fail(getString(R.string.vhdl_export_failed, describe(error)));
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_EXPORT) {
            return;
        }
        final String text = pendingExportText;
        final String name = pendingExportName;
        pendingExportText = null;
        pendingExportName = null;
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
            try (OutputStream output = getContentResolver().openOutputStream(uri, "w")) {
                if (output == null) {
                    throw new IOException("无法打开输出流");
                }
                output.write(bytes);
                output.flush();
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        setStatus(getString(R.string.vhdl_exported, name), false);
                    }
                });
            } catch (IOException | RuntimeException error) {
                final String message = describe(error);
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        fail(getString(R.string.vhdl_export_failed, message));
                    }
                });
            }
        });
    }

    private void fail(String message) {
        setStatus(message, true);
        showResult(message, true);
    }

    private static String describe(Throwable error) {
        final String message = error.getMessage();
        return message == null || message.isEmpty() ? error.getClass().getSimpleName() : message;
    }

    private static String sanitizeEntityName(String name) {
        final String lower = name.trim().toLowerCase(Locale.ROOT);
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < lower.length(); i++) {
            final char ch = lower.charAt(i);
            if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '_') {
                sb.append(ch);
            } else {
                sb.append('_');
            }
        }
        final String out = sb.toString();
        if (out.isEmpty() || !Character.isLetter(out.charAt(0))) {
            return "circuit";
        }
        return out;
    }

    private static String sanitizeFileName(String name) {
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < name.length(); i++) {
            final char ch = name.charAt(i);
            if (ch == '/' || ch == '\\' || ch == ':' || ch == '*' || ch == '?'
                    || ch == '"' || ch == '<' || ch == '>' || ch == '|') {
                sb.append('_');
            } else {
                sb.append(ch);
            }
        }
        final String out = sb.toString().trim();
        return out.isEmpty() ? "circuit" : out;
    }
}
