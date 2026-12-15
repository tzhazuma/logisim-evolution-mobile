package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.Spinner;
import android.widget.TableLayout;
import android.widget.TableRow;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.AnalysisTableIO;
import com.logisim.evolution.mobile.core.BooleanExpression;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.ExpressionCircuitBuilder;
import com.logisim.evolution.mobile.core.KarnaughMap;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TruthTable;
import com.logisim.evolution.mobile.core.Value;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/** Native truth table view over an in-memory {@link CircProject}. */
public final class TruthTableActivity extends Activity {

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
        Button circuitButton = findViewById(R.id.btn_truth_circuit);
        if (circuitButton != null) {
            circuitButton.setText(PreferenceApplier.pick(preferences, "切换电路", "Switch circuit"));
        }
        Button backButton = findViewById(R.id.btn_truth_back);
        if (backButton != null) {
            backButton.setText(PreferenceApplier.pick(preferences, "返回", "Back"));
        }
        PreferenceApplier.localize(this, R.id.btn_truth_kmap, preferences, R.string.truth_kmap_button, "K-map");
        PreferenceApplier.localize(this, R.id.btn_truth_import, preferences, R.string.truth_import_button, "Import");
        PreferenceApplier.localize(this, R.id.btn_truth_export, preferences, R.string.truth_export_button, "Export");
        PreferenceApplier.localize(this, R.id.btn_truth_build, preferences, R.string.truth_build_button, "Build circuit");
    }

    private static final int MAX_INPUT_BITS = TruthTable.MAX_INPUTS;
    private static final int REQUEST_IMPORT = 92;
    private static final int REQUEST_EXPORT = 93;

    private enum ExportFormat {
        CSV,
        TXT,
        LATEX
    }

    private static CircProject pendingProject;
    private static String pendingCircuitName;

    /**
     * Opens the truth table for {@code project}. The project is passed in memory; {@code
     * circuitName} may be {@code null} to use the project's main circuit.
     */
    public static void open(Context context, CircProject project, String circuitName) {
        if (context == null) {
            throw new IllegalArgumentException("context must not be null");
        }
        if (project == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        pendingProject = project;
        pendingCircuitName = circuitName;
        try {
            context.startActivity(new Intent(context, TruthTableActivity.class));
        } catch (ActivityNotFoundException error) {
            pendingProject = null;
            pendingCircuitName = null;
            Toast.makeText(context,
                    "TruthTableActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private static final class PinSpec {
        final String id;
        final int width;
        final List<String> bitNames;

        PinSpec(String id, int width, List<String> bitNames) {
            this.id = id;
            this.width = width;
            this.bitNames = bitNames;
        }
    }

    private ExecutorService executor;
    private Future<?> currentTask;
    private int requestId;
    private CircProject project;
    private String circuitName;

    private TextView statusView;
    private TextView expressionView;
    private TableLayout tableLayout;
    private View tableScroll;
    private View kmapPanel;
    private View kmapScroll;
    private Spinner kmapOutput;
    private TextView kmapNote;
    private KarnaughView kmapView;
    private Button modeButton;
    private Button importButton;
    private Button exportButton;
    private Button buildButton;

    private List<String> tableInputs = List.of();
    private List<String> tableOutputs = List.of();
    private String[][] tableCells = new String[0][];
    private boolean hasTable;
    private boolean kmapMode;
    private int selectedOutput;
    private AnalysisTableIO.Table currentTable;
    private List<BooleanExpression.Result> currentResults = List.of();

    private String pendingExportText;
    private String pendingExportName;
    private ExportFormat pendingExportFormat;

    private int exportRequestId;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_truth_table);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        statusView = findViewById(R.id.truth_status);
        expressionView = findViewById(R.id.truth_expression);
        tableLayout = findViewById(R.id.truth_table);
        tableScroll = findViewById(R.id.truth_table_scroll);
        kmapPanel = findViewById(R.id.truth_kmap_panel);
        kmapScroll = findViewById(R.id.truth_kmap_scroll);
        kmapOutput = findViewById(R.id.truth_kmap_output);
        kmapNote = findViewById(R.id.truth_kmap_note);
        kmapView = findViewById(R.id.truth_kmap_view);

        Button circuitButton = findViewById(R.id.btn_truth_circuit);
        modeButton = findViewById(R.id.btn_truth_kmap);
        Button backButton = findViewById(R.id.btn_truth_back);
        importButton = findViewById(R.id.btn_truth_import);
        exportButton = findViewById(R.id.btn_truth_export);
        buildButton = findViewById(R.id.btn_truth_build);
        circuitButton.setOnClickListener(view -> chooseCircuit());
        modeButton.setOnClickListener(view -> toggleKmapMode());
        backButton.setOnClickListener(view -> finish());
        importButton.setOnClickListener(view -> chooseImportFile());
        exportButton.setOnClickListener(view -> chooseExportFormat());
        buildButton.setOnClickListener(view -> buildCircuitFromExpressions());
        kmapOutput.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                selectedOutput = position;
                if (kmapMode && hasTable) {
                    renderKmap(position);
                }
            }

            @Override
            public void onNothingSelected(AdapterView<?> parent) {
            }
        });

        executor = Executors.newSingleThreadExecutor();

        final CircProject pending = pendingProject;
        final String pendingName = pendingCircuitName;
        pendingProject = null;
        pendingCircuitName = null;
        if (pending == null) {
            showError("没有可用的项目");
            updateActionButtons();
            return;
        }
        project = pending;
        updateActionButtons();
        startCircuit(pendingName);
    }

    private void updateActionButtons() {
        if (importButton != null) {
            importButton.setEnabled(project != null);
        }
        final boolean ready = hasTable && currentTable != null;
        if (exportButton != null) {
            exportButton.setEnabled(ready);
        }
        if (buildButton != null) {
            buildButton.setEnabled(ready);
        }
    }

    private void chooseCircuit() {
        if (project == null || project.circuits().isEmpty()) {
            Toast.makeText(this, tr("项目中没有电路", "No circuits in project"), Toast.LENGTH_SHORT).show();
            return;
        }
        String[] names = new String[project.circuits().size()];
        for (int i = 0; i < names.length; i++) {
            names[i] = project.circuits().get(i).name();
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(tr("选择电路", "Choose circuit"))
                .setItems(names, (dialog, which) -> startCircuit(names[which]))
                .show();
    }

    private void startCircuit(String requestedName) {
        if (currentTask != null) {
            currentTask.cancel(true);
        }
        final CircProject loaded = project;
        final int id = ++requestId;
        statusView.setText(tr("正在生成真值表…", "Generating truth table…"));
        expressionView.setText("");
        tableLayout.removeAllViews();
        hasTable = false;
        currentTable = null;
        currentResults = List.of();
        kmapMode = false;
        kmapView.clearMap();
        applyMode();
        updateActionButtons();
        currentTask = executor.submit(() -> {
            try {
                buildTable(loaded, requestedName, id);
            } catch (RuntimeException error) {
                runOnUiThread(() -> {
                    if (id != requestId || isFinishing() || isDestroyed()) {
                        return;
                    }
                    showError(error.getMessage() == null
                            ? error.getClass().getSimpleName() : error.getMessage());
                });
            }
        });
    }

    private void buildTable(CircProject loaded, String requestedName, int id) {
        final CircProject.Circuit circuit;
        if (requestedName == null || requestedName.isBlank()) {
            if (loaded.mainCircuitName() != null) {
                circuit = loaded.circuit(loaded.mainCircuitName());
            } else if (!loaded.circuits().isEmpty()) {
                circuit = loaded.circuits().get(0);
            } else {
                circuit = null;
            }
        } else {
            circuit = loaded.circuit(requestedName);
        }
        if (circuit == null) {
            throw new IllegalArgumentException("找不到电路: " + requestedName);
        }

        final CircSimulationMapper.MappingResult base =
                SubcircuitExpander.expand(loaded, circuit.name());
        final List<String> inputIds = base.inputPinIds();
        final List<String> outputIds = base.outputPinIds();
        if (inputIds.isEmpty()) {
            throw new IllegalStateException("电路 '" + circuit.name()
                    + "' 没有输入 Pin，无法生成真值表");
        }

        final Set<String> usedInputNames = new LinkedHashSet<>();
        final List<String> inputBitNames = new ArrayList<>();
        final List<PinSpec> inputSpecs = new ArrayList<>();
        final List<String> inputPinDescriptions = new ArrayList<>();
        for (final String pinId : inputIds) {
            final int width = base.port(pinId, "out").width();
            final String baseName = pinLabel(base, pinId);
            final List<String> bitNames = new ArrayList<>(width);
            for (int bit = 0; bit < width; bit++) {
                final String raw = width == 1 ? baseName : baseName + "[" + bit + "]";
                final String name = uniqueName(raw, usedInputNames);
                bitNames.add(name);
                inputBitNames.add(name);
            }
            inputSpecs.add(new PinSpec(pinId, width, bitNames));
            inputPinDescriptions.add(width == 1
                    ? baseName : baseName + "(" + width + "位)");
        }
        if (inputBitNames.size() > MAX_INPUT_BITS) {
            throw new IllegalStateException("输入位数 " + inputBitNames.size()
                    + " 超过上限 " + MAX_INPUT_BITS + "，无法生成真值表");
        }

        final Set<String> usedOutputNames = new LinkedHashSet<>();
        final List<PinSpec> outputSpecs = new ArrayList<>();
        final List<String> outputPinDescriptions = new ArrayList<>();
        for (final String pinId : outputIds) {
            final int width = base.port(pinId, "in").width();
            final String baseName = pinLabel(base, pinId);
            final List<String> bitNames = new ArrayList<>(width);
            for (int bit = 0; bit < width; bit++) {
                final String raw = width == 1 ? baseName : baseName + "[" + bit + "]";
                bitNames.add(uniqueName(raw, usedOutputNames));
            }
            outputSpecs.add(new PinSpec(pinId, width, bitNames));
            outputPinDescriptions.add(width == 1
                    ? baseName : baseName + "(" + width + "位)");
        }

        final var evaluator = (com.logisim.evolution.mobile.core.ComponentNode.Evaluator)
                inputs -> {
                    if (Thread.currentThread().isInterrupted()) {
                        throw new IllegalStateException(tr("已取消", "Cancelled"));
                    }
                    final CircSimulationMapper.MappingResult mapped =
                            SubcircuitExpander.expand(loaded, circuit.name());
                    for (final PinSpec spec : inputSpecs) {
                        long value = 0L;
                        for (int bit = 0; bit < spec.width; bit++) {
                            if (inputs.get(spec.bitNames.get(bit)) == Value.TRUE) {
                                value |= 1L << bit;
                            }
                        }
                        mapped.setPin(spec.id, value);
                    }
                    final Simulator simulator = new Simulator(mapped.nets(), mapped.components());
                    final Simulator.Result result = simulator.simulate();
                    final Map<String, Value> outputs = new LinkedHashMap<>();
                    for (final PinSpec spec : outputSpecs) {
                        final Value value = mapped.read(result, spec.id);
                        for (int bit = 0; bit < spec.width; bit++) {
                            final Value.Signal signal = value.get(bit);
                            outputs.put(spec.bitNames.get(bit), switch (signal) {
                                case TRUE -> Value.TRUE;
                                case FALSE -> Value.FALSE;
                                case UNKNOWN -> Value.UNKNOWN;
                                default -> Value.ERROR;
                            });
                        }
                    }
                    return outputs;
                };

        final TruthTable table = new TruthTable(inputBitNames, evaluator);
        final String circuitLabel = circuit.name();
        final String inputDesc = String.join(", ", inputPinDescriptions);
        final String outputDesc = outputPinDescriptions.isEmpty()
                ? tr("（无）", "(none)") : String.join(", ", outputPinDescriptions);
        if (Thread.currentThread().isInterrupted()) {
            throw new IllegalStateException(tr("已取消", "Cancelled"));
        }
        final List<BooleanExpression.Result> expressions =
                BooleanExpression.generateAll(table);
        final AnalysisTableIO.Table analysisTable = AnalysisTableIO.fromTruthTable(table);
        final StringBuilder expressionText = new StringBuilder();
        expressionText.append(tr("电路: ", "Circuit: ")).append(circuitLabel)
                .append(tr(" | 输入 Pin: ", " | Input pins: ")).append(inputDesc)
                .append(tr(" | 输出 Pin: ", " | Output pins: ")).append(outputDesc)
                .append(tr("\n输入位: ", "\nInput bits: ")).append(inputBitNames.size())
                .append(tr(" | 输出位: ", " | Output bits: ")).append(table.outputNames().size())
                .append(tr(" | 组合数: ", " | Combinations: ")).append(table.size())
                .append(tr("\n输入顺序: ", "\nInput order: ")).append(String.join(", ", table.inputNames()))
                .append(tr(" | 优先级: ¬ > · > +", " | Precedence: ¬ > · > +"));
        if (expressions.isEmpty()) {
            expressionText.append(tr("\n（无输出列）", "\n(no output columns)"));
        } else {
            for (final BooleanExpression.Result result : expressions) {
                expressionText.append('\n').append(result.displayText());
            }
        }
        final String summary = expressionText.toString();
        final List<String> headers = table.header();
        final String[][] cells = new String[table.size()][headers.size()];
        for (int rowIndex = 0; rowIndex < table.size(); rowIndex++) {
            final TruthTable.Row row = table.rows().get(rowIndex);
            for (int col = 0; col < row.inputs().size(); col++) {
                cells[rowIndex][col] = row.input(col).get(0).symbol();
            }
            for (int col = 0; col < row.outputs().size(); col++) {
                cells[rowIndex][row.inputs().size() + col] =
                        row.output(col).get(0).symbol();
            }
        }

        runOnUiThread(() -> {
            if (id != requestId || isFinishing() || isDestroyed()) {
                return;
            }
            circuitName = circuitLabel;
            statusView.setText(tr("真值表已生成（共 ", "Truth table generated (") + table.size() + tr(" 行）", " rows)"));
            expressionView.setText(summary);
            tableInputs = List.copyOf(table.inputNames());
            tableOutputs = List.copyOf(table.outputNames());
            tableCells = cells;
            currentTable = analysisTable;
            currentResults = expressions;
            selectedOutput = 0;
            hasTable = true;
            renderTable(headers, cells);
            setupOutputSpinner();
            applyMode();
            updateActionButtons();
        });
    }

    private static String pinLabel(CircSimulationMapper.MappingResult mapping, String pinId) {
        final var info = mapping.info(pinId);
        if (info != null && info.label() != null && !info.label().isBlank()) {
            return info.label();
        }
        return pinId;
    }

    private static String uniqueName(String raw, Set<String> used) {
        String name = raw == null || raw.isBlank() ? "pin" : raw;
        if (used.add(name)) {
            return name;
        }
        int suffix = 2;
        while (!used.add(name + "_" + suffix)) {
            suffix++;
        }
        return name + "_" + suffix;
    }

    private void renderTable(List<String> headers, String[][] cells) {
        tableLayout.removeAllViews();
        final TableRow headerRow = new TableRow(this);
        headerRow.setBackgroundColor(palette != null ? palette.panel : getColor(R.color.panel_dark));
        for (final String header : headers) {
            headerRow.addView(makeCell(header, getColor(R.color.accent), true));
        }
        tableLayout.addView(headerRow);

        for (final String[] row : cells) {
            final TableRow tableRow = new TableRow(this);
            for (final String cell : row) {
                tableRow.addView(makeCell(cell, colorForSymbol(cell), false));
            }
            tableLayout.addView(tableRow);
        }
    }

    private void setupOutputSpinner() {
        final ArrayAdapter<String> adapter = new ArrayAdapter<>(
                this, android.R.layout.simple_spinner_item, tableOutputs);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        kmapOutput.setAdapter(adapter);
        if (!tableOutputs.isEmpty()) {
            final int index = Math.max(0, Math.min(selectedOutput, tableOutputs.size() - 1));
            selectedOutput = index;
            kmapOutput.setSelection(index, false);
        }
    }

    private void toggleKmapMode() {
        if (!hasTable) {
            Toast.makeText(this, tr("真值表尚未生成", "Truth table not generated yet"), Toast.LENGTH_SHORT).show();
            return;
        }
        kmapMode = !kmapMode;
        applyMode();
    }

    private void applyMode() {
        modeButton.setText(kmapMode ? R.string.truth_table_button : R.string.truth_kmap_button);
        tableScroll.setVisibility(kmapMode ? View.GONE : View.VISIBLE);
        kmapPanel.setVisibility(kmapMode ? View.VISIBLE : View.GONE);
        if (!kmapMode) {
            return;
        }
        if (!hasTable) {
            showKmapMessage(tr("尚无真值表数据", "No truth table data yet"));
            return;
        }
        final int inputCount = tableInputs.size();
        if (!KarnaughMap.isSupported(inputCount)) {
            showKmapMessage(getString(R.string.truth_kmap_limit,
                    inputCount, KarnaughMap.MAX_VARIABLES));
            return;
        }
        if (tableOutputs.isEmpty()) {
            showKmapMessage(tr("（无输出列）", "(no output columns)"));
            return;
        }
        kmapNote.setVisibility(View.GONE);
        kmapOutput.setVisibility(View.VISIBLE);
        kmapScroll.setVisibility(View.VISIBLE);
        final int index = Math.max(0, Math.min(selectedOutput, tableOutputs.size() - 1));
        if (kmapOutput.getSelectedItemPosition() != index) {
            kmapOutput.setSelection(index);
        } else {
            renderKmap(index);
        }
    }

    private void showKmapMessage(String message) {
        kmapOutput.setVisibility(View.GONE);
        kmapScroll.setVisibility(View.GONE);
        kmapView.clearMap();
        kmapNote.setVisibility(View.VISIBLE);
        kmapNote.setText(message);
    }

    private void renderKmap(int outputIndex) {
        if (!hasTable) {
            return;
        }
        final int inputCount = tableInputs.size();
        if (!KarnaughMap.isSupported(inputCount)
                || outputIndex < 0 || outputIndex >= tableOutputs.size()) {
            return;
        }
        final List<String> values = new ArrayList<>(tableCells.length);
        for (final String[] row : tableCells) {
            values.add(row[inputCount + outputIndex]);
        }
        final KarnaughMap map;
        try {
            map = new KarnaughMap(tableInputs, values);
        } catch (IllegalArgumentException error) {
            showKmapMessage(error.getMessage() == null ? tr("无法生成 K 图", "Unable to generate K-map") : error.getMessage());
            return;
        }
        kmapView.setMap(map, tableOutputs.get(outputIndex));
    }

    // ---------------------------------------------------------------------------------------------
    // Import / export / circuit generation

    private void chooseImportFile() {
        if (project == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        final var intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        try {
            startActivityForResult(intent, REQUEST_IMPORT);
        } catch (ActivityNotFoundException error) {
            showActionError(getString(R.string.truth_import_failed) + "：" + describe(error));
        }
    }

    private void startImport(Uri uri) {
        if (executor == null || executor.isShutdown() || isFinishing() || isDestroyed()) {
            return;
        }
        final String name = displayName(uri);
        if (currentTask != null) {
            currentTask.cancel(true);
        }
        final int id = ++requestId;
        final String previousStatus = statusView.getText().toString();
        statusView.setText(getString(R.string.truth_import_loading, name));
        final var resolver = getContentResolver();
        currentTask = executor.submit(() -> {
            try (InputStream input = resolver.openInputStream(uri)) {
                if (input == null) {
                    throw new IOException("无法打开输入流");
                }
                final AnalysisTableIO.Table parsed = AnalysisTableIO.read(input, name);
                if (Thread.currentThread().isInterrupted()) {
                    throw new IllegalStateException(tr("已取消", "Cancelled"));
                }
                final TruthTable truthTable = parsed.toTruthTable();
                final List<BooleanExpression.Result> results =
                        BooleanExpression.generateAll(truthTable);
                if (Thread.currentThread().isInterrupted()) {
                    throw new IllegalStateException(tr("已取消", "Cancelled"));
                }
                final String summary = buildImportedSummary(name, parsed, results);
                final String[] headers = parsed.header().toArray(new String[0]);
                final String[][] cells = new String[parsed.rowCount()][headers.length];
                for (int rowIndex = 0; rowIndex < parsed.rowCount(); rowIndex++) {
                    final AnalysisTableIO.Row row = parsed.rows().get(rowIndex);
                    for (int col = 0; col < row.inputs().size(); col++) {
                        cells[rowIndex][col] = row.input(col).get(0).symbol();
                    }
                    for (int col = 0; col < row.outputs().size(); col++) {
                        cells[rowIndex][row.inputs().size() + col] =
                                row.output(col).get(0).symbol();
                    }
                }
                runOnUiThread(() -> applyImported(id, name, parsed, results, summary,
                        List.of(headers), cells));
            } catch (AnalysisTableIO.FormatException error) {
                postImportError(id, name, previousStatus, error.getMessage());
            } catch (Exception error) {
                postImportError(id, name, previousStatus, describe(error));
            }
        });
    }

    private String buildImportedSummary(String name, AnalysisTableIO.Table table,
            List<BooleanExpression.Result> results) {
        final var builder = new StringBuilder();
        builder.append(tr("来源: 导入 ", "Source: imported ")).append(name)
                .append(tr(" | 输入位: ", " | Input bits: ")).append(table.inputCount())
                .append(tr(" | 输出位: ", " | Output bits: ")).append(table.outputCount())
                .append(tr(" | 组合数: ", " | Combinations: ")).append(table.rowCount())
                .append(tr("\n输入顺序: ", "\nInput order: ")).append(String.join(", ", table.inputNames()))
                .append(tr(" | 优先级: ¬ > · > +", " | Precedence: ¬ > · > +"));
        if (results.isEmpty()) {
            builder.append(tr("\n（无输出列）", "\n(no output columns)"));
        } else {
            for (final BooleanExpression.Result result : results) {
                builder.append('\n').append(result.displayText());
            }
        }
        return builder.toString();
    }

    private void applyImported(int id, String name, AnalysisTableIO.Table parsed,
            List<BooleanExpression.Result> results, String summary, List<String> headers,
            String[][] cells) {
        if (id != requestId || isFinishing() || isDestroyed()) {
            return;
        }
        circuitName = null;
        statusView.setText(getString(R.string.truth_import_done, name,
                parsed.rowCount(), parsed.outputCount()));
        expressionView.setText(summary);
        tableInputs = List.copyOf(parsed.inputNames());
        tableOutputs = List.copyOf(parsed.outputNames());
        tableCells = cells;
        currentTable = parsed;
        currentResults = results;
        selectedOutput = 0;
        hasTable = true;
        renderTable(headers, cells);
        setupOutputSpinner();
        applyMode();
        updateActionButtons();
        Toast.makeText(this, getString(R.string.truth_import_done, name,
                parsed.rowCount(), parsed.outputCount()), Toast.LENGTH_SHORT).show();
    }

    private void postImportError(int id, String name, String previousStatus, String detail) {
        runOnUiThread(() -> {
            if (id != requestId || isFinishing() || isDestroyed()) {
                return;
            }
            if (hasTable) {
                statusView.setText(previousStatus);
            } else {
                statusView.setText(tr("错误: ", "Error: ") + detail);
            }
            final String message = getString(R.string.truth_import_failed) + "（" + name
                    + "）：" + detail;
            PreferenceApplier.dialogBuilder(this, preferences)
                    .setTitle(R.string.truth_import_failed)
                    .setMessage(message)
                    .setPositiveButton(android.R.string.ok, null)
                    .show();
            Toast.makeText(this, message, Toast.LENGTH_LONG).show();
        });
    }

    private String displayName(Uri uri) {
        try (Cursor cursor = getContentResolver().query(uri, null, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                final int index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (index >= 0) {
                    final String value = cursor.getString(index);
                    if (value != null && !value.isEmpty()) {
                        return value;
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // Fall back to the URI path below.
        }
        final String path = uri.getLastPathSegment();
        return path == null ? uri.toString() : path;
    }

    private void chooseExportFormat() {
        if (!hasTable || currentTable == null) {
            Toast.makeText(this, R.string.truth_no_table_export, Toast.LENGTH_SHORT).show();
            return;
        }
        final String[] items = {
                getString(R.string.truth_export_csv),
                getString(R.string.truth_export_txt),
                getString(R.string.truth_export_latex)
        };
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.truth_export_title)
                .setItems(items, (dialog, which) -> startExport(ExportFormat.values()[which]))
                .show();
    }

    private void startExport(ExportFormat format) {
        if (currentTable == null) {
            Toast.makeText(this, R.string.truth_no_table_export, Toast.LENGTH_SHORT).show();
            return;
        }
        final String text;
        try {
            text = switch (format) {
                case CSV -> currentTable.toCsv();
                case TXT -> currentTable.toTxt();
                case LATEX -> currentTable.toLatex();
            };
        } catch (RuntimeException error) {
            showActionError(getString(R.string.truth_export_failed) + "：" + describe(error));
            return;
        }
        final String extension = switch (format) {
            case CSV -> "csv";
            case TXT -> "txt";
            case LATEX -> "tex";
        };
        final String mime = switch (format) {
            case CSV -> "text/csv";
            case TXT -> "text/plain";
            case LATEX -> "text/plain";
        };
        pendingExportText = text;
        pendingExportName = "truth-table." + extension;
        pendingExportFormat = format;
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType(mime);
        intent.putExtra(Intent.EXTRA_TITLE, pendingExportName);
        try {
            startActivityForResult(intent, REQUEST_EXPORT);
        } catch (ActivityNotFoundException error) {
            clearPendingExport();
            showActionError(getString(R.string.truth_export_failed) + "："
                    + describe(error));
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_IMPORT) {
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                startImport(data.getData());
            }
            return;
        }
        if (requestCode == REQUEST_EXPORT) {
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                writeExport(data.getData());
            } else {
                clearPendingExport();
            }
        }
    }

    private void clearPendingExport() {
        pendingExportText = null;
        pendingExportName = null;
        pendingExportFormat = null;
    }

    private void writeExport(Uri uri) {
        final String text = pendingExportText;
        final String name = pendingExportName;
        final ExportFormat format = pendingExportFormat;
        clearPendingExport();
        if (text == null || name == null || format == null) {
            return;
        }
        if (executor == null || executor.isShutdown() || isFinishing() || isDestroyed()) {
            return;
        }
        final int id = ++exportRequestId;
        final var resolver = getContentResolver();
        executor.submit(() -> {
            try (OutputStream output = resolver.openOutputStream(uri, "w")) {
                if (output == null) {
                    throw new IOException("无法打开输出流");
                }
                output.write(text.getBytes(StandardCharsets.UTF_8));
                output.flush();
                final String label = switch (format) {
                    case CSV -> "CSV";
                    case TXT -> "TXT";
                    case LATEX -> "LaTeX";
                };
                runOnUiThread(() -> {
                    if (id != exportRequestId || isFinishing() || isDestroyed()) {
                        return;
                    }
                    statusView.setText(getString(R.string.truth_export_done, label, name));
                    Toast.makeText(this, getString(R.string.truth_export_done, label, name),
                            Toast.LENGTH_SHORT).show();
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    if (id != exportRequestId || isFinishing() || isDestroyed()) {
                        return;
                    }
                    showActionError(getString(R.string.truth_export_failed) + "："
                            + describe(error));
                });
            }
        });
    }

    private void buildCircuitFromExpressions() {
        if (!hasTable || currentTable == null) {
            Toast.makeText(this, R.string.truth_build_no_table, Toast.LENGTH_SHORT).show();
            return;
        }
        if (currentTable.outputCount() == 0) {
            showActionError(getString(R.string.truth_build_no_output));
            return;
        }
        if (currentResults.size() != currentTable.outputCount()) {
            showActionError(getString(R.string.truth_build_failed));
            return;
        }
        final List<String> expressions = new ArrayList<>(currentResults.size());
        for (final BooleanExpression.Result result : currentResults) {
            if (!result.isAvailable()) {
                showActionError(getString(R.string.truth_build_unavailable,
                        result.outputName(), result.message()));
                return;
            }
            expressions.add(result.expression());
        }
        final List<String> inputs = List.copyOf(currentTable.inputNames());
        final List<String> outputs = List.copyOf(currentTable.outputNames());
        if (currentTask != null) {
            currentTask.cancel(true);
        }
        if (executor == null || executor.isShutdown() || isFinishing() || isDestroyed()) {
            return;
        }
        final int id = ++requestId;
        final String previousStatus = statusView.getText().toString();
        statusView.setText(R.string.truth_build_loading);
        currentTask = executor.submit(() -> {
            try {
                final CircProject generated = ExpressionCircuitBuilder.buildFromExpressions(
                        inputs, outputs, expressions);
                if (Thread.currentThread().isInterrupted()) {
                    throw new IllegalStateException(tr("已取消", "Cancelled"));
                }
                runOnUiThread(() -> {
                    if (id != requestId || isFinishing() || isDestroyed()) {
                        return;
                    }
                    statusView.setText(previousStatus);
                    Toast.makeText(this, R.string.truth_build_done, Toast.LENGTH_SHORT).show();
                    CircDocumentActivity.open(this, generated);
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    if (id != requestId || isFinishing() || isDestroyed()) {
                        return;
                    }
                    statusView.setText(previousStatus);
                    showActionError(getString(R.string.truth_build_failed) + "："
                            + describe(error));
                });
            }
        });
    }

    private void showActionError(String message) {
        if (isFinishing() || isDestroyed()) {
            return;
        }
        PreferenceApplier.dialogBuilder(this, preferences)
                .setTitle(R.string.truth_action_error)
                .setMessage(message)
                .setPositiveButton(android.R.string.ok, null)
                .show();
    }

    private static String describe(Exception error) {
        return error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
    }

    private TextView makeCell(String text, int color, boolean bold) {
        final TextView view = new TextView(this);
        view.setText(text);
        view.setTextColor((palette != null && color == getColor(R.color.text_primary))
                ? palette.textPrimary : color);
        view.setTextSize(13);
        view.setGravity(Gravity.CENTER);
        view.setPadding(12, 7, 12, 7);
        view.setTypeface(Typeface.MONOSPACE, bold ? Typeface.BOLD : Typeface.NORMAL);
        return view;
    }

    private int colorForSymbol(String symbol) {
        switch (symbol) {
            case "1":
                return getColor(R.color.signal_one);
            case "0":
                return getColor(R.color.signal_zero);
            case "X":
                return getColor(R.color.signal_x);
            case "E":
                return getColor(R.color.signal_e);
            default:
                return getColor(R.color.text_primary);
        }
    }

    private void showError(String message) {
        statusView.setText(tr("错误: ", "Error: ") + message);
        expressionView.setText("");
        tableLayout.removeAllViews();
        hasTable = false;
        currentTable = null;
        currentResults = List.of();
        kmapMode = false;
        kmapView.clearMap();
        applyMode();
        updateActionButtons();
        Toast.makeText(this, message, Toast.LENGTH_LONG).show();
    }

    @Override
    protected void onDestroy() {
        if (currentTask != null) {
            currentTask.cancel(true);
        }
        if (executor != null) {
            executor.shutdownNow();
        }
        super.onDestroy();
    }
}
