package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.Value;
import com.logisim.evolution.mobile.core.VerilogCore;

import java.io.IOException;
import java.io.OutputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Native Verilog workbench backed by {@link VerilogCore} and
 * {@link VerilogCore.VerilogSimulator}.
 */
public final class VerilogWorkbenchActivity extends Activity {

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
        PreferenceApplier.localize(this, R.id.btn_verilog_parse, preferences, R.string.verilog_parse, "Parse/Validate");
        PreferenceApplier.localize(this, R.id.btn_verilog_normalize, preferences, R.string.verilog_normalize, "Normalize output");
        PreferenceApplier.localize(this, R.id.btn_verilog_sim, preferences, R.string.verilog_sim, "Simulate");
        PreferenceApplier.localize(this, R.id.btn_verilog_clear, preferences, R.string.verilog_clear, "Clear");
        PreferenceApplier.localize(this, R.id.btn_verilog_export, preferences, R.string.verilog_export, "Export Verilog");
        PreferenceApplier.localize(this, R.id.btn_verilog_back, preferences, R.string.verilog_back, "Back");
    }

    public static final String EXTRA_VERILOG_TEXT =
            "com.logisim.evolution.mobile.extra.VERILOG_TEXT";
    public static final String EXTRA_CIRCUIT_NAME =
            "com.logisim.evolution.mobile.extra.VERILOG_CIRCUIT_NAME";

    private static final int REQUEST_EXPORT = 62;

    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_ERROR = 0xFFF87171;

    private static final String SAMPLE_VERILOG =
            "module adder4 (\n"
            + "  input [3:0] a,\n"
            + "  input [3:0] b,\n"
            + "  output [3:0] sum,\n"
            + "  output cout\n"
            + ");\n"
            + "  wire c1, c2, c3;\n"
            + "  assign sum[0] = a[0] ^ b[0];\n"
            + "  assign c1 = a[0] & b[0];\n"
            + "  assign sum[1] = a[1] ^ b[1] ^ c1;\n"
            + "  assign c2 = (a[1] & b[1]) | (c1 & (a[1] ^ b[1]));\n"
            + "  assign sum[2] = a[2] ^ b[2] ^ c2;\n"
            + "  assign c3 = (a[2] & b[2]) | (c2 & (a[2] ^ b[2]));\n"
            + "  assign sum[3] = a[3] ^ b[3] ^ c3;\n"
            + "  assign cout = (a[3] & b[3]) | (c3 & (a[3] ^ b[3]));\n"
            + "endmodule\n";

    /** Opens the Verilog workbench with {@code initialText} (or the sample when blank). */
    public static void open(Context context, String initialText) {
        open(context, initialText, null);
    }

    /** Opens the Verilog workbench with {@code initialText} and a circuit name for export. */
    public static void open(Context context, String initialText, String circuitName) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        final Intent intent = new Intent(context, VerilogWorkbenchActivity.class)
                .putExtra(EXTRA_VERILOG_TEXT, initialText == null ? "" : initialText)
                .putExtra(EXTRA_CIRCUIT_NAME, circuitName == null ? "" : circuitName);
        try {
            context.startActivity(intent);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(context,
                    "VerilogWorkbenchActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private EditText sourceEditor;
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
        setContentView(R.layout.activity_verilog_workbench);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        io = Executors.newSingleThreadExecutor();

        statusView = findViewById(R.id.verilog_status);
        sourceEditor = findViewById(R.id.verilog_source);
        stimulusInput = findViewById(R.id.verilog_stimulus_input);
        clockCheck = findViewById(R.id.verilog_clock_check);
        resultView = findViewById(R.id.verilog_result);

        final Intent intent = getIntent();
        final String extraText = intent == null ? null : intent.getStringExtra(EXTRA_VERILOG_TEXT);
        final String extraName = intent == null ? null : intent.getStringExtra(EXTRA_CIRCUIT_NAME);
        circuitName = extraName == null ? "" : extraName.trim();
        sourceEditor.setText(extraText != null && !extraText.isBlank() ? extraText : SAMPLE_VERILOG);
        stimulusInput.setText("a=3,b=1");
        if (!circuitName.isEmpty()) {
            statusView.setText(getString(R.string.verilog_title_named, circuitName));
        }

        Button parseButton = findViewById(R.id.btn_verilog_parse);
        Button normalizeButton = findViewById(R.id.btn_verilog_normalize);
        Button simButton = findViewById(R.id.btn_verilog_sim);
        Button clearButton = findViewById(R.id.btn_verilog_clear);
        Button exportButton = findViewById(R.id.btn_verilog_export);
        Button backButton = findViewById(R.id.btn_verilog_back);
        parseButton.setOnClickListener(view -> parseAndValidate());
        normalizeButton.setOnClickListener(view -> normalizeVerilog());
        simButton.setOnClickListener(view -> simulate());
        clearButton.setOnClickListener(view -> clearSource());
        exportButton.setOnClickListener(view -> exportVerilog());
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
        final VerilogCore.VerilogParseResult parsed;
        final List<VerilogCore.Diagnostic> diagnostics;
        final int errors;
        final int warnings;

        Checked(VerilogCore.VerilogParseResult parsed, List<VerilogCore.Diagnostic> diagnostics) {
            this.parsed = parsed;
            this.diagnostics = diagnostics;
            int e = 0;
            for (VerilogCore.Diagnostic d : diagnostics) {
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
        final VerilogCore.VerilogParseResult parsed =
                VerilogCore.parseVerilog(sourceEditor.getText().toString());
        final List<VerilogCore.Diagnostic> all = new ArrayList<>(parsed.diagnostics);
        if (parsed.model != null) {
            all.addAll(parsed.model.validate());
        }
        return new Checked(parsed, all);
    }

    private String formatDiagnostics(Checked checked) {
        final StringBuilder sb = new StringBuilder();
        for (VerilogCore.Diagnostic d : checked.diagnostics) {
            if (sb.length() > 0) {
                sb.append('\n');
            }
            if (d.error) {
                sb.append(getString(R.string.verilog_diag_error, d.line, d.column, d.message));
            } else {
                sb.append(getString(R.string.verilog_diag_warning, d.line, d.column, d.message));
            }
        }
        return sb.toString();
    }

    private void setStatus(String text, boolean error) {
        statusView.setText(text);
        statusView.setTextColor(error ? COLOR_ERROR : primaryText());
    }

    private void showResult(String text, boolean error) {
        resultView.setText(text);
        resultView.setTextColor(error ? COLOR_ERROR : primaryText());
    }

    private void fail(String message) {
        setStatus(message, true);
        showResult(message, true);
    }

    private void parseAndValidate() {
        final Checked checked = parseCurrent();
        final int modules = checked.parsed.model == null ? 0 : checked.parsed.model.modules.size();
        if (checked.ok()) {
            final String summary = getString(R.string.verilog_parse_ok, modules, checked.warnings);
            final String diags = formatDiagnostics(checked);
            setStatus(summary, false);
            showResult(diags.isEmpty() ? summary : summary + "\n" + diags, false);
        } else {
            final String summary = getString(R.string.verilog_parse_failed,
                    checked.errors, checked.warnings);
            final String diags = formatDiagnostics(checked);
            setStatus(summary, true);
            showResult(diags.isEmpty() ? summary : summary + "\n" + diags, true);
        }
    }

    private void normalizeVerilog() {
        final Checked checked = parseCurrent();
        if (!checked.ok()) {
            final String summary = getString(R.string.verilog_parse_failed,
                    checked.errors, checked.warnings);
            setStatus(summary, true);
            showResult(summary + "\n" + formatDiagnostics(checked), true);
            return;
        }
        try {
            final String pretty = checked.parsed.model.toVerilog();
            sourceEditor.setText(pretty);
            setStatus(getString(R.string.verilog_normalized,
                    pretty.getBytes(StandardCharsets.UTF_8).length), false);
            showResult(pretty, false);
        } catch (RuntimeException error) {
            fail(describe(error));
        }
    }

    private void clearSource() {
        sourceEditor.setText("");
        stimulusInput.setText("");
        setStatus(getString(R.string.verilog_cleared), false);
        showResult("", false);
    }

    private void simulate() {
        final Checked checked = parseCurrent();
        if (!checked.ok()) {
            final String summary = getString(R.string.verilog_parse_failed,
                    checked.errors, checked.warnings);
            setStatus(summary, true);
            showResult(summary + "\n" + formatDiagnostics(checked), true);
            return;
        }
        final VerilogCore.VerilogModel model = checked.parsed.model;
        if (model == null || model.modules.isEmpty()) {
            fail(getString(R.string.verilog_sim_no_module));
            return;
        }
        try {
            final VerilogCore.VerilogSimulator simulator =
                    new VerilogCore.VerilogSimulator(model);
            final VerilogCore.VerilogModule module = model.modules.get(0);
            final Map<String, VerilogCore.Port> inputByLower = new LinkedHashMap<>();
            for (VerilogCore.Port port : module.ports) {
                if (port.direction == VerilogCore.Direction.IN
                        || port.direction == VerilogCore.Direction.INOUT) {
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
                        fail(getString(R.string.verilog_sim_bad_token, token));
                        return;
                    }
                    final String name = token.substring(0, eq).trim().toLowerCase(Locale.ROOT);
                    final String valueText = token.substring(eq + 1).trim();
                    final VerilogCore.Port port = inputByLower.get(name);
                    if (port == null) {
                        fail(getString(R.string.verilog_sim_unknown_port, name));
                        return;
                    }
                    stimulus.put(port.name, parseStimulusValue(port, valueText));
                }
            }
            for (VerilogCore.Port port : module.ports) {
                if ((port.direction == VerilogCore.Direction.IN
                        || port.direction == VerilogCore.Direction.INOUT)
                        && !stimulus.containsKey(port.name)) {
                    stimulus.put(port.name, Value.unknown(port.width()));
                }
            }
            final boolean clock = clockCheck.isChecked();
            final Map<String, Value> outputs = clock
                    ? simulator.evaluateClock(stimulus, true)
                    : simulator.evaluate(stimulus);
            final StringBuilder inLine = new StringBuilder();
            for (Map.Entry<String, Value> entry : stimulus.entrySet()) {
                if (inLine.length() > 0) {
                    inLine.append(", ");
                }
                appendValue(inLine, entry.getKey(), entry.getValue());
            }
            final StringBuilder outLines = new StringBuilder();
            for (Map.Entry<String, Value> entry : outputs.entrySet()) {
                if (outLines.length() > 0) {
                    outLines.append('\n');
                }
                appendValue(outLines, entry.getKey(), entry.getValue());
            }
            if (outLines.length() == 0) {
                outLines.append(getString(R.string.verilog_sim_no_output));
            }
            final StringBuilder head = new StringBuilder(clock
                    ? getString(R.string.verilog_sim_mode_clock)
                    : getString(R.string.verilog_sim_mode_comb));
            if (inLine.length() > 0) {
                head.append(" · ").append(inLine);
            }
            head.append(" · ").append(simulator.isSequential()
                    ? getString(R.string.verilog_sim_seq)
                    : getString(R.string.verilog_sim_comb));
            final String lastError = simulator.lastErrorMessage();
            if (lastError != null && !lastError.isEmpty()) {
                head.append(" · ").append(lastError);
            }
            setStatus(getString(R.string.verilog_sim), false);
            showResult(getString(R.string.verilog_sim_result, head.toString(),
                    outLines.toString()), false);
        } catch (RuntimeException error) {
            fail(describe(error));
        }
    }

    private static void appendValue(StringBuilder sb, String name, Value value) {
        sb.append(name).append(" = ").append(value.toBinaryString());
        if (value.width() > 1) {
            sb.append(" (0x").append(value.toHexString()).append(')');
        }
    }

    /**
     * Parses stimulus values: decimal literals ("3"), binary/octal/hex with a
     * base prefix ("0b1010", "0xAF", "0o17"), or Verilog style literals
     * ("4'b1010", "8'hA5", "'d9"). Single-letter x/z/u/- yields unknown bits.
     */
    private Value parseStimulusValue(VerilogCore.Port port, String raw) {
        final int width = port.width();
        String text = raw.trim();
        if (text.length() >= 2 && text.startsWith("\"") && text.endsWith("\"")) {
            text = text.substring(1, text.length() - 1).trim();
        }
        if (text.isEmpty()) {
            throw new IllegalArgumentException(
                    getString(R.string.verilog_sim_bad_value, port.name, raw));
        }
        final String lower = text.toLowerCase(Locale.ROOT);
        if (lower.equals("x") || lower.equals("z") || lower.equals("u")
                || lower.equals("-") || lower.equals("?")) {
            return Value.unknown(width);
        }
        int base = 0;
        String digits = null;
        if (lower.startsWith("0b")) {
            base = 2;
            digits = lower.substring(2);
        } else if (lower.startsWith("0o")) {
            base = 8;
            digits = lower.substring(2);
        } else if (lower.startsWith("0x")) {
            base = 16;
            digits = lower.substring(2);
        } else if (lower.startsWith("0d")) {
            base = 10;
            digits = lower.substring(2);
        } else if (lower.indexOf('\'') >= 0) {
            final int quote = lower.indexOf('\'');
            final String sizePart = lower.substring(0, quote);
            if (!sizePart.isEmpty()) {
                if (!sizePart.matches("[0-9]+")) {
                    throw new IllegalArgumentException(
                            getString(R.string.verilog_sim_bad_value, port.name, raw));
                }
                try {
                    final int declared = Integer.parseInt(sizePart);
                    if (declared != width) {
                        throw new IllegalArgumentException(
                                getString(R.string.verilog_sim_bad_value, port.name, raw));
                    }
                } catch (NumberFormatException error) {
                    throw new IllegalArgumentException(
                            getString(R.string.verilog_sim_bad_value, port.name, raw));
                }
            }
            if (quote + 2 > lower.length()) {
                throw new IllegalArgumentException(
                        getString(R.string.verilog_sim_bad_value, port.name, raw));
            }
            final char conv = lower.charAt(quote + 1);
            digits = lower.substring(quote + 2);
            switch (conv) {
                case 'b':
                    base = 2;
                    break;
                case 'o':
                    base = 8;
                    break;
                case 'h':
                    base = 16;
                    break;
                case 'd':
                    base = 10;
                    break;
                default:
                    throw new IllegalArgumentException(
                            getString(R.string.verilog_sim_bad_value, port.name, raw));
            }
        } else if (lower.matches("[0-9]+")) {
            base = 10;
            digits = lower;
        } else if (lower.matches("[0-9a-f]+")) {
            base = 16;
            digits = lower;
        } else {
            throw new IllegalArgumentException(
                    getString(R.string.verilog_sim_bad_value, port.name, raw));
        }
        digits = digits.replace("_", "");
        if (digits.isEmpty()) {
            throw new IllegalArgumentException(
                    getString(R.string.verilog_sim_bad_value, port.name, raw));
        }
        if (base == 10) {
            if (!digits.matches("[0-9]+")) {
                throw new IllegalArgumentException(
                        getString(R.string.verilog_sim_bad_value, port.name, raw));
            }
            try {
                final BigInteger big = new BigInteger(digits, 10);
                if (big.bitLength() > width) {
                    throw new IllegalArgumentException(
                            getString(R.string.verilog_sim_bad_value, port.name, raw));
                }
                return Value.known(width, big.longValue());
            } catch (NumberFormatException error) {
                throw new IllegalArgumentException(
                        getString(R.string.verilog_sim_bad_value, port.name, raw));
            }
        }
        final int bitsPerDigit = base == 2 ? 1 : (base == 8 ? 3 : 4);
        Value value = Value.known(width, 0);
        int bitPos = 0;
        for (int i = digits.length() - 1; i >= 0; i--) {
            final char ch = digits.charAt(i);
            if (ch == 'x' || ch == 'z' || ch == '?' || ch == 'u') {
                for (int b = 0; b < bitsPerDigit; b++) {
                    if (bitPos + b < width) {
                        value = value.set(bitPos + b, Value.Signal.UNKNOWN);
                    }
                }
                bitPos += bitsPerDigit;
                continue;
            }
            final int digit = Character.digit(ch, base);
            if (digit < 0) {
                throw new IllegalArgumentException(
                        getString(R.string.verilog_sim_bad_value, port.name, raw));
            }
            for (int b = 0; b < bitsPerDigit; b++) {
                final boolean one = ((digit >> b) & 1) != 0;
                if (bitPos + b >= width) {
                    if (one) {
                        throw new IllegalArgumentException(
                                getString(R.string.verilog_sim_bad_value, port.name, raw));
                    }
                    continue;
                }
                value = value.set(bitPos + b, one
                        ? Value.Signal.TRUE : Value.Signal.FALSE);
            }
            bitPos += bitsPerDigit;
        }
        return value;
    }

    private void exportVerilog() {
        final String text = sourceEditor.getText().toString();
        if (text.trim().isEmpty()) {
            fail(getString(R.string.verilog_export_empty));
            return;
        }
        String base = circuitName;
        if (base.isEmpty()) {
            final Checked checked = parseCurrent();
            if (checked.parsed.model != null && !checked.parsed.model.modules.isEmpty()) {
                base = checked.parsed.model.modules.get(0).name;
            }
        }
        if (base.isEmpty()) {
            base = "circuit";
        }
        base = sanitizeFileName(base);
        pendingExportText = text;
        pendingExportName = base.toLowerCase(Locale.ROOT).endsWith(".v")
                ? base : base + ".v";
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("text/plain");
        intent.putExtra(Intent.EXTRA_TITLE, pendingExportName);
        try {
            startActivityForResult(intent, REQUEST_EXPORT);
        } catch (ActivityNotFoundException error) {
            pendingExportText = null;
            pendingExportName = null;
            fail(getString(R.string.verilog_export_failed, describe(error)));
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
                    throw new IOException(tr("无法打开输出流", "Unable to open output stream"));
                }
                output.write(bytes);
                output.flush();
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        setStatus(getString(R.string.verilog_exported, name), false);
                    }
                });
            } catch (IOException | RuntimeException error) {
                final String message = describe(error);
                runOnUiThread(() -> {
                    if (!isFinishing() && !isDestroyed()) {
                        fail(getString(R.string.verilog_export_failed, message));
                    }
                });
            }
        });
    }

    private static String describe(Throwable error) {
        final String message = error.getMessage();
        return message == null || message.isEmpty() ? error.getClass().getSimpleName() : message;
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

    private int primaryText() {
        return palette != null ? palette.textPrimary : COLOR_TEXT;
    }
}
