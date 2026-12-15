package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.graphics.Typeface;
import android.os.Bundle;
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

import com.logisim.evolution.mobile.core.BooleanExpression;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.KarnaughMap;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TruthTable;
import com.logisim.evolution.mobile.core.Value;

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

    private static final int MAX_INPUT_BITS = TruthTable.MAX_INPUTS;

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

    private List<String> tableInputs = List.of();
    private List<String> tableOutputs = List.of();
    private String[][] tableCells = new String[0][];
    private boolean hasTable;
    private boolean kmapMode;
    private int selectedOutput;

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
        circuitButton.setOnClickListener(view -> chooseCircuit());
        modeButton.setOnClickListener(view -> toggleKmapMode());
        backButton.setOnClickListener(view -> finish());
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
            return;
        }
        project = pending;
        startCircuit(pendingName);
    }

    private void chooseCircuit() {
        if (project == null || project.circuits().isEmpty()) {
            Toast.makeText(this, "项目中没有电路", Toast.LENGTH_SHORT).show();
            return;
        }
        String[] names = new String[project.circuits().size()];
        for (int i = 0; i < names.length; i++) {
            names[i] = project.circuits().get(i).name();
        }
        new AlertDialog.Builder(this)
                .setTitle("选择电路")
                .setItems(names, (dialog, which) -> startCircuit(names[which]))
                .show();
    }

    private void startCircuit(String requestedName) {
        if (currentTask != null) {
            currentTask.cancel(true);
        }
        final CircProject loaded = project;
        final int id = ++requestId;
        statusView.setText("正在生成真值表…");
        expressionView.setText("");
        tableLayout.removeAllViews();
        hasTable = false;
        kmapMode = false;
        kmapView.clearMap();
        applyMode();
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
                        throw new IllegalStateException("已取消");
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
                ? "（无）" : String.join(", ", outputPinDescriptions);
        if (Thread.currentThread().isInterrupted()) {
            throw new IllegalStateException("已取消");
        }
        final List<BooleanExpression.Result> expressions =
                BooleanExpression.generateAll(table);
        final StringBuilder expressionText = new StringBuilder();
        expressionText.append("电路: ").append(circuitLabel)
                .append(" | 输入 Pin: ").append(inputDesc)
                .append(" | 输出 Pin: ").append(outputDesc)
                .append("\n输入位: ").append(inputBitNames.size())
                .append(" | 输出位: ").append(table.outputNames().size())
                .append(" | 组合数: ").append(table.size())
                .append("\n输入顺序: ").append(String.join(", ", table.inputNames()))
                .append(" | 优先级: ¬ > · > +");
        if (expressions.isEmpty()) {
            expressionText.append("\n（无输出列）");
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
            statusView.setText("真值表已生成（共 " + table.size() + " 行）");
            expressionView.setText(summary);
            tableInputs = List.copyOf(table.inputNames());
            tableOutputs = List.copyOf(table.outputNames());
            tableCells = cells;
            hasTable = true;
            renderTable(headers, cells);
            setupOutputSpinner();
            applyMode();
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
        headerRow.setBackgroundColor(getColor(R.color.panel_dark));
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
            Toast.makeText(this, "真值表尚未生成", Toast.LENGTH_SHORT).show();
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
            showKmapMessage("尚无真值表数据");
            return;
        }
        final int inputCount = tableInputs.size();
        if (!KarnaughMap.isSupported(inputCount)) {
            showKmapMessage(getString(R.string.truth_kmap_limit,
                    inputCount, KarnaughMap.MAX_VARIABLES));
            return;
        }
        if (tableOutputs.isEmpty()) {
            showKmapMessage("（无输出列）");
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
            showKmapMessage(error.getMessage() == null ? "无法生成 K 图" : error.getMessage());
            return;
        }
        kmapView.setMap(map, tableOutputs.get(outputIndex));
    }

    private TextView makeCell(String text, int color, boolean bold) {
        final TextView view = new TextView(this);
        view.setText(text);
        view.setTextColor(color);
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
        statusView.setText("错误: " + message);
        expressionView.setText("");
        tableLayout.removeAllViews();
        hasTable = false;
        kmapMode = false;
        kmapView.clearMap();
        applyMode();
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
