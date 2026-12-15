package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TableLayout;
import android.widget.TableRow;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircProjectEditor;
import com.logisim.evolution.mobile.core.ComponentNode;
import com.logisim.evolution.mobile.core.PlaTable;
import com.logisim.evolution.mobile.core.StandardComponents;

import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.function.Consumer;

/**
 * Native editor for a live PLA program table ({@link PlaTable}).
 *
 * <p>The activity edits the real {@link PlaTable} retained by a mapped PLA component or supplied by
 * the caller. Every committed edit mutates that state (or writes the updated table back into an
 * immutable {@link CircProject} through {@link #writeTable}), so the next simulation evaluation
 * uses the new product terms without a separate demo model.
 */
public final class PlaEditorActivity extends Activity {

    private PreferencesStore preferences;
    private PreferenceApplier.Palette palette;

    private boolean appliedEnglish;

    @Override
    protected void attachBaseContext(Context newBase) {
        super.attachBaseContext(PreferenceApplier.localizedBaseContext(newBase));
        appliedEnglish = PreferenceApplier.prefersEnglish(newBase);
    }

    private String tr(String zh, String en) {
        return PreferenceApplier.pick(preferences, zh, en);
    }

    @Override
    protected void onResume() {
        super.onResume();
        preferences = new PreferencesStore(this);
        if (PreferenceApplier.isEnglish(preferences) != appliedEnglish) {
            recreate();
            return;
        }
        palette = PreferenceApplier.apply(this, preferences);
        applyLocalization();
    }

    private void applyLocalization() {
        PreferenceApplier.localize(this, R.id.btn_pla_apply_size, preferences, R.string.pla_apply_size, "Apply size");
        PreferenceApplier.localize(this, R.id.btn_pla_add_term, preferences, R.string.pla_add_term, "Add term");
        PreferenceApplier.localize(this, R.id.btn_pla_copy_text, preferences, R.string.pla_copy_text, "Copy text");
        PreferenceApplier.localize(this, R.id.btn_pla_copy_latex, preferences, R.string.pla_copy_latex, "Copy LaTeX");
        PreferenceApplier.localize(this, R.id.btn_pla_back, preferences, R.string.pla_back, "Back");
        PreferenceApplier.localize(this, R.id.btn_pla_apply_text, preferences, R.string.pla_apply_text, "Parse and apply text");
    }

    /** A binding that loads the current table and receives committed edits. */
    public interface Definition {
        String label();

        PlaTable load();

        void commit(PlaTable table);
    }

    private static Definition pending;

    /** Opens the editor over a live table backed by a mapped PLA evaluator. */
    public static void open(Context context, PlaTable table) {
        open(context, liveDefinition(table, "PLA", null));
    }

    public static void open(Context context, PlaTable table, String label) {
        open(context, liveDefinition(table, label, null));
    }

    public static void open(Context context, PlaTable table, String label,
            Consumer<PlaTable> onCommit) {
        open(context, liveDefinition(table, label, onCommit));
    }

    /** Opens the editor over the live table behind a mapped PLA {@link ComponentNode}. */
    public static void open(Context context, ComponentNode plaNode, String label) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        final PlaTable table = StandardComponents.plaTable(plaNode);
        if (table == null) {
            throw new IllegalArgumentException("component is not a mapped PLA node");
        }
        open(context, liveDefinition(table, label, null));
    }

    /**
     * Opens the editor for the PLA component at {@code componentIndex} of {@code circuitName} in
     * {@code project}. Each committed edit updates the immutable project via
     * {@link #writeTable} and reports the updated project to {@code onProjectUpdated} (which may be
     * {@code null}).
     */
    public static void open(Context context, CircProject project, String circuitName,
            int componentIndex, Consumer<CircProject> onProjectUpdated) {
        open(context, projectDefinition(project, circuitName, componentIndex, onProjectUpdated));
    }

    /** Opens the editor with a caller supplied definition. */
    public static void open(Context context, Definition definition) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        if (definition == null) {
            throw new IllegalArgumentException("definition must not be null");
        }
        pending = definition;
        try {
            context.startActivity(new Intent(context, PlaEditorActivity.class));
        } catch (ActivityNotFoundException error) {
            pending = null;
            Toast.makeText(context,
                    "PlaEditorActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    /** Definition backed by a live {@link PlaTable} (for example one owned by a PLA node). */
    public static Definition liveDefinition(PlaTable table, String label,
            Consumer<PlaTable> onCommit) {
        Objects.requireNonNull(table, "table must not be null");
        final String shown = label == null || label.isBlank() ? "PLA" : label;
        return new Definition() {
            @Override
            public String label() {
                return shown;
            }

            @Override
            public PlaTable load() {
                return table;
            }

            @Override
            public void commit(PlaTable updated) {
                if (onCommit != null) {
                    onCommit.accept(updated);
                }
            }
        };
    }

    /** Definition that reads and writes the PLA attributes of a {@link CircProject} component. */
    public static Definition projectDefinition(CircProject project, String circuitName,
            int componentIndex, Consumer<CircProject> onProjectUpdated) {
        Objects.requireNonNull(project, "project must not be null");
        final String circuit = circuitName == null ? project.mainCircuitName() : circuitName;
        final var current = new CircProject[] {project};
        return new Definition() {
            @Override
            public String label() {
                final var component = findComponent(current[0], circuit, componentIndex);
                final String label = component.attribute("label");
                return "PLA · " + (circuit == null ? "" : circuit) + " · #" + componentIndex
                        + (label == null || label.isBlank() ? "" : " · " + label);
            }

            @Override
            public PlaTable load() {
                final var component = findComponent(current[0], circuit, componentIndex);
                return tableFromComponent(component);
            }

            @Override
            public void commit(PlaTable table) {
                current[0] = writeTable(current[0], circuit, componentIndex, table);
                if (onProjectUpdated != null) {
                    onProjectUpdated.accept(current[0]);
                }
            }
        };
    }

    /**
     * Reads a {@link PlaTable} from a PLA component's {@code in_width} / {@code out_width} /
     * {@code table} attributes.
     */
    public static PlaTable tableFromComponent(CircProject.Component component) {
        Objects.requireNonNull(component, "component must not be null");
        if (!"PLA".equalsIgnoreCase(component.name())) {
            throw new IllegalArgumentException(
                    "component is not a PLA: " + component.name());
        }
        final int inWidth = parseWidth(component.attribute("in_width"), 2);
        final int outWidth = parseWidth(component.attribute("out_width"), 2);
        final String text = component.attribute("table");
        return PlaTable.parse(text == null ? "" : text, inWidth, outWidth);
    }

    /**
     * Writes {@code table} back to the PLA component at {@code componentIndex}, returning the
     * updated immutable project. The table string carries input/output polarity metadata so the
     * mapper's existing {@code table} attribute sees the exact state.
     */
    public static CircProject writeTable(CircProject project, String circuitName,
            int componentIndex, PlaTable table) {
        Objects.requireNonNull(project, "project must not be null");
        Objects.requireNonNull(table, "table must not be null");
        final String circuit = circuitName == null ? project.mainCircuitName() : circuitName;
        table.validate();
        findComponent(project, circuit, componentIndex);
        final Map<String, String> updates = new LinkedHashMap<>();
        updates.put("in_width", String.valueOf(table.inSize()));
        updates.put("out_width", String.valueOf(table.outSize()));
        updates.put("table", table.toStandardString());
        return CircProjectEditor.updateAttributes(project, circuit, componentIndex, updates);
    }

    private static CircProject.Component findComponent(CircProject project, String circuitName,
            int componentIndex) {
        if (project == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        final CircProject.Circuit circuit = circuitName == null
                ? (project.mainCircuitName() == null
                        ? (project.circuits().isEmpty() ? null : project.circuits().get(0))
                        : project.circuit(project.mainCircuitName()))
                : project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        if (componentIndex < 0 || componentIndex >= circuit.components().size()) {
            throw new IndexOutOfBoundsException(
                    "component index out of range: " + componentIndex);
        }
        return circuit.components().get(componentIndex);
    }

    private static int parseWidth(String raw, int fallback) {
        if (raw == null || raw.isBlank()) {
            return fallback;
        }
        try {
            return Integer.parseInt(raw.trim());
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException("Invalid PLA width: " + raw);
        }
    }

    private Definition definition;
    private PlaTable table;

    private TextView statusView;
    private EditText inputsInput;
    private EditText outputsInput;
    private LinearLayout inputNegationsView;
    private LinearLayout outputNegationsView;
    private TableLayout tableView;
    private EditText textInput;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_pla_editor);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        statusView = findViewById(R.id.pla_status);
        inputsInput = findViewById(R.id.pla_inputs_input);
        outputsInput = findViewById(R.id.pla_outputs_input);
        inputNegationsView = findViewById(R.id.pla_input_negations);
        outputNegationsView = findViewById(R.id.pla_output_negations);
        tableView = findViewById(R.id.pla_table);
        textInput = findViewById(R.id.pla_text_input);

        findViewById(R.id.btn_pla_apply_size).setOnClickListener(v -> applySizes());
        findViewById(R.id.btn_pla_add_term).setOnClickListener(v -> addTerm());
        findViewById(R.id.btn_pla_copy_text).setOnClickListener(v -> copyText());
        findViewById(R.id.btn_pla_copy_latex).setOnClickListener(v -> copyLatex());
        findViewById(R.id.btn_pla_apply_text).setOnClickListener(v -> applyText());
        findViewById(R.id.btn_pla_back).setOnClickListener(v -> finish());

        final Definition request = pending;
        pending = null;
        if (request == null) {
            statusView.setText(tr("没有可用的 PLA 状态", "No PLA state available"));
            return;
        }
        definition = request;
        try {
            table = definition.load();
            if (table == null) {
                throw new IllegalStateException("PLA definition returned null table");
            }
            table.validate();
        } catch (RuntimeException error) {
            table = null;
            statusView.setText(tr("无法打开 PLA 编辑器: ", "Unable to open PLA editor: ") + errorMessage(error));
            return;
        }
        renderAll();
    }

    private void commit() {
        if (definition == null || table == null) {
            return;
        }
        try {
            definition.commit(table);
        } catch (RuntimeException error) {
            showError(errorMessage(error));
        }
        updateStatus();
    }

    private void renderAll() {
        if (table == null) {
            return;
        }
        updateStatus();
        inputsInput.setText(String.valueOf(table.inSize()));
        outputsInput.setText(String.valueOf(table.outSize()));
        renderNegations();
        renderTable();
        textInput.setText(table.toStandardString());
    }

    private void updateStatus() {
        if (table == null) {
            return;
        }
        int inNeg = 0;
        for (final var b : table.inputNegations()) {
            if (b) {
                inNeg++;
            }
        }
        int outNeg = 0;
        for (final var b : table.outputNegations()) {
            if (b) {
                outNeg++;
            }
        }
        final String label = definition == null ? "PLA" : definition.label();
        statusView.setText(String.format(Locale.ROOT,
                "%s · 输入 %d（取反 %d）· 输出 %d（取反 %d）· 产品项 %d",
                label, table.inSize(), inNeg, table.outSize(), outNeg, table.rowCount()));
    }

    private void renderNegations() {
        inputNegationsView.removeAllViews();
        outputNegationsView.removeAllViews();
        final TextView inTitle = smallLabel(tr("输入取反:", "Input negations:"));
        inputNegationsView.addView(inTitle);
        for (var col = 0; col < table.inSize(); col++) {
            final int bit = table.inSize() - 1 - col;
            final CheckBox box = new CheckBox(this);
            box.setText("I" + bit);
            box.setTextColor(palette != null ? palette.textPrimary : getColor(R.color.text_primary));
            box.setTextSize(12);
            box.setChecked(table.inputNegated(bit));
            box.setOnCheckedChangeListener((button, checked) -> {
                table.setInputNegated(bit, checked);
                commit();
            });
            inputNegationsView.addView(box);
        }
        final TextView outTitle = smallLabel(tr("输出取反:", "Output negations:"));
        outputNegationsView.addView(outTitle);
        for (var col = 0; col < table.outSize(); col++) {
            final int bit = table.outSize() - 1 - col;
            final CheckBox box = new CheckBox(this);
            box.setText("O" + bit);
            box.setTextColor(palette != null ? palette.textPrimary : getColor(R.color.text_primary));
            box.setTextSize(12);
            box.setChecked(table.outputNegated(bit));
            box.setOnCheckedChangeListener((button, checked) -> {
                table.setOutputNegated(bit, checked);
                commit();
            });
            outputNegationsView.addView(box);
        }
    }

    private TextView smallLabel(String text) {
        final TextView view = new TextView(this);
        view.setText(text);
        view.setTextColor(palette != null ? palette.textSecondary : getColor(R.color.text_secondary));
        view.setTextSize(12);
        view.setPadding(dp(4), 0, dp(6), 0);
        return view;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private void renderTable() {
        tableView.removeAllViews();
        final TableRow header = new TableRow(this);
        header.addView(headerCell("#"));
        for (var col = 0; col < table.inSize(); col++) {
            header.addView(headerCell("I" + (table.inSize() - 1 - col)));
        }
        for (var col = 0; col < table.outSize(); col++) {
            header.addView(headerCell("O" + (table.outSize() - 1 - col)));
        }
        header.addView(headerCell(tr("注释", "Comment")));
        header.addView(headerCell(tr("操作", "Actions")));
        tableView.addView(header);

        for (var rowIndex = 0; rowIndex < table.rowCount(); rowIndex++) {
            final PlaTable.Row row = table.requireRow(rowIndex);
            final int index = rowIndex;
            final TableRow tr = new TableRow(this);
            tr.addView(headerCell(String.valueOf(rowIndex + 1)));

            for (var col = 0; col < table.inSize(); col++) {
                final int displayColumn = col;
                final Button cell = cellButton();
                cell.setText(String.valueOf(row.displayInputBit(displayColumn)));
                cell.setOnClickListener(v -> {
                    final char current = row.displayInputBit(displayColumn);
                    final char next;
                    if (current == '0') {
                        next = '1';
                    } else if (current == '1') {
                        next = 'x';
                    } else {
                        next = '0';
                    }
                    row.setDisplayInputBit(displayColumn, next);
                    commit();
                    renderTable();
                });
                tr.addView(cell);
            }
            for (var col = 0; col < table.outSize(); col++) {
                final int displayColumn = col;
                final Button cell = cellButton();
                cell.setText(String.valueOf(row.displayOutputBit(displayColumn)));
                cell.setOnClickListener(v -> {
                    final char current = row.displayOutputBit(displayColumn);
                    final char next;
                    if (current == '0') {
                        next = '1';
                    } else if (current == '1') {
                        next = 'x';
                    } else {
                        next = '0';
                    }
                    row.setDisplayOutputBit(displayColumn, next);
                    commit();
                    renderTable();
                });
                tr.addView(cell);
            }

            final EditText comment = new EditText(this);
            comment.setLayoutParams(new TableRow.LayoutParams(dp(84), dp(38)));
            comment.setSingleLine(true);
            comment.setTextSize(11);
            comment.setTextColor(palette != null ? palette.textPrimary : getColor(R.color.text_primary));
            comment.setText(row.comment == null ? "" : row.comment);
            comment.setOnFocusChangeListener((view, hasFocus) -> {
                if (!hasFocus) {
                    final String next = comment.getText().toString().trim();
                    if (!next.equals(row.comment == null ? "" : row.comment.trim())) {
                        row.comment = next;
                        commit();
                        textInput.setText(table.toStandardString());
                    }
                }
            });
            tr.addView(comment);

            final Button delete = cellButton();
            delete.setText(tr("删", "Del"));
            delete.setOnClickListener(v -> {
                table.deleteTableRow(index);
                commit();
                renderTable();
                textInput.setText(table.toStandardString());
            });
            tr.addView(delete);
            tableView.addView(tr);
        }
    }

    private TextView headerCell(String text) {
        final TextView cell = new TextView(this);
        cell.setText(text);
        cell.setGravity(Gravity.CENTER);
        cell.setTextColor(palette != null ? palette.textSecondary : getColor(R.color.text_secondary));
        cell.setTextSize(12);
        cell.setTypeface(Typeface.DEFAULT_BOLD);
        cell.setPadding(dp(4), dp(4), dp(4), dp(4));
        return cell;
    }

    private Button cellButton() {
        final Button button = new Button(this);
        button.setLayoutParams(new TableRow.LayoutParams(dp(40), dp(38)));
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(0, 0, 0, 0);
        button.setTextSize(13);
        button.setTextColor(palette != null ? palette.textPrimary : getColor(R.color.text_primary));
        return button;
    }

    private void applySizes() {
        if (table == null) {
            return;
        }
        try {
            final int in = Integer.parseInt(inputsInput.getText().toString().trim());
            final int out = Integer.parseInt(outputsInput.getText().toString().trim());
            table.resize(in, out);
            commit();
            renderAll();
        } catch (RuntimeException error) {
            showError(tr("输入/输出数量无效: ", "Invalid input/output count: ") + errorMessage(error));
            inputsInput.setText(String.valueOf(table.inSize()));
            outputsInput.setText(String.valueOf(table.outSize()));
        }
    }

    private void addTerm() {
        if (table == null) {
            return;
        }
        try {
            table.addTableRow();
            commit();
            renderTable();
            textInput.setText(table.toStandardString());
        } catch (RuntimeException error) {
            showError(errorMessage(error));
        }
    }

    private void applyText() {
        if (table == null) {
            return;
        }
        final String text = textInput.getText().toString();
        if (text.trim().isEmpty()) {
            showError(tr("PLA 表格为空", "PLA table is empty"));
            return;
        }
        try {
            final PlaTable parsed = PlaTable.parse(text);
            table.copyFrom(parsed);
            table.validate();
            commit();
            renderAll();
        } catch (RuntimeException error) {
            showError(tr("PLA 表格格式错误: ", "Invalid PLA table format: ") + errorMessage(error));
        }
    }

    private void copyText() {
        if (table == null) {
            return;
        }
        copyToClipboard("text/plain", table.toFileString());
        Toast.makeText(this, R.string.pla_copied_text, Toast.LENGTH_SHORT).show();
    }

    private void copyLatex() {
        if (table == null) {
            return;
        }
        copyToClipboard("text/plain", table.toLatex());
        Toast.makeText(this, R.string.pla_copied_latex, Toast.LENGTH_SHORT).show();
    }

    private void copyToClipboard(String mime, String text) {
        final ClipboardManager manager =
                (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (manager != null) {
            manager.setPrimaryClip(ClipData.newPlainText("PLA", text));
        }
    }

    private void showError(String message) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show();
        statusView.setText(message);
    }

    private static String errorMessage(RuntimeException error) {
        final String message = error.getMessage();
        return message == null || message.isBlank()
                ? error.getClass().getSimpleName() : message;
    }
}
