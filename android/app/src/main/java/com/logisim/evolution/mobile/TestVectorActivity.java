package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.TableLayout;
import android.widget.TableRow;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.TestVector;
import com.logisim.evolution.mobile.core.TestVectorEvaluator;

import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/** Native test vector runner for an in-memory {@link CircProject}. */
public final class TestVectorActivity extends Activity {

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
        PreferenceApplier.localize(this, R.id.btn_test_vector_open, preferences, R.string.test_vector_open, "Choose vector file");
        PreferenceApplier.localize(this, R.id.btn_test_vector_run, preferences, R.string.test_vector_run, "Run");
        PreferenceApplier.localize(this, R.id.btn_test_vector_stop, preferences, R.string.test_vector_stop, "Stop");
        PreferenceApplier.localize(this, R.id.btn_test_vector_reset, preferences, R.string.test_vector_reset, "Reset");
        PreferenceApplier.localize(this, R.id.btn_test_vector_back, preferences, R.string.circ_back, "Back");
    }

    private static final int REQUEST_OPEN_VECTOR = 91;

    private static final int COLOR_PASS_BG = 0x3322C55E;
    private static final int COLOR_FAIL_BG = 0x33EF4444;
    private static final int COLOR_CELL_BG = 0xFF111C31;
    private static final int COLOR_PASS_TEXT = 0xFF22C55E;
    private static final int COLOR_FAIL_TEXT = 0xFFEF4444;

    private static CircProject pendingProject;
    private static String pendingCircuitName;

    /** Opens the test vector runner for {@code project}; null circuit uses the main circuit. */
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
            context.startActivity(new Intent(context, TestVectorActivity.class));
        } catch (ActivityNotFoundException error) {
            pendingProject = null;
            pendingCircuitName = null;
            Toast.makeText(context,
                    "TestVectorActivity 未在 AndroidManifest.xml 中注册",
                    Toast.LENGTH_LONG).show();
        }
    }

    private static final class RowViews {
        final TableRow row;
        final TextView status;
        final TextView[] cells;

        RowViews(TableRow row, TextView status, TextView[] cells) {
            this.row = row;
            this.status = status;
            this.cells = cells;
        }
    }

    private ExecutorService executor;
    private Future<?> currentTask;
    private volatile TestVectorEvaluator currentEvaluator;
    private int generation;

    private CircProject project;
    private String circuitName;
    private TestVector vector;
    private String vectorName = "";

    private TextView statusView;
    private TextView summaryView;
    private TextView detailsView;
    private TableLayout table;
    private final List<RowViews> rowViews = new ArrayList<>();
    private final List<TestVectorEvaluator.RowResult> results = new ArrayList<>();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_test_vector);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(
                    insets.getSystemWindowInsetLeft(),
                    insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(),
                    insets.getSystemWindowInsetBottom());
            return insets;
        });

        project = pendingProject;
        circuitName = pendingCircuitName;
        pendingProject = null;
        pendingCircuitName = null;
        executor = Executors.newSingleThreadExecutor();

        statusView = findViewById(R.id.test_vector_status);
        summaryView = findViewById(R.id.test_vector_summary);
        detailsView = findViewById(R.id.test_vector_details);
        table = findViewById(R.id.test_vector_table);

        Button openButton = findViewById(R.id.btn_test_vector_open);
        Button runButton = findViewById(R.id.btn_test_vector_run);
        Button stopButton = findViewById(R.id.btn_test_vector_stop);
        Button resetButton = findViewById(R.id.btn_test_vector_reset);
        Button backButton = findViewById(R.id.btn_test_vector_back);

        openButton.setOnClickListener(view -> chooseVectorFile());
        runButton.setOnClickListener(view -> runVector());
        stopButton.setOnClickListener(view -> stopRun());
        resetButton.setOnClickListener(view -> resetResults());
        backButton.setOnClickListener(view -> finish());

        if (project == null) {
            statusView.setText(R.string.circ_none);
            openButton.setEnabled(false);
            runButton.setEnabled(false);
            return;
        }
        statusView.setText(R.string.test_vector_no_file);
        summaryView.setText(R.string.test_vector_no_file);
        detailsView.setText("");
    }

    private void chooseVectorFile() {
        final var intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        try {
            startActivityForResult(intent, REQUEST_OPEN_VECTOR);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(this, R.string.test_vector_read_error, Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_OPEN_VECTOR || resultCode != RESULT_OK || data == null
                || data.getData() == null) {
            return;
        }
        final var uri = data.getData();
        final var name = displayName(uri);
        statusView.setText(R.string.test_vector_running);
        final var taskGeneration = ++generation;
        currentTask = executor.submit(() -> {
            try (InputStream input = getContentResolver().openInputStream(uri)) {
                if (input == null) {
                    throw new IllegalStateException(tr("无法打开输入流", "Unable to open input stream"));
                }
                final var parsed = TestVector.read(input);
                runOnUiThread(() -> {
                    if (taskGeneration != generation) {
                        return;
                    }
                    vector = parsed;
                    vectorName = name;
                    results.clear();
                    buildTable();
                    statusView.setText(getString(R.string.test_vector_loaded, name,
                            parsed.rows().size(), parsed.columns().size()));
                    detailsView.setText("");
                });
            } catch (TestVector.FormatException error) {
                showLoadError(taskGeneration,
                        getString(R.string.test_vector_parse_error, error.getMessage()));
            } catch (Exception error) {
                showLoadError(taskGeneration, getString(R.string.test_vector_read_error,
                        error.getMessage() == null ? error.getClass().getSimpleName()
                                : error.getMessage()));
            }
        });
    }

    private void showLoadError(int taskGeneration, String message) {
        runOnUiThread(() -> {
            if (taskGeneration != generation) {
                return;
            }
            vector = null;
            results.clear();
            table.removeAllViews();
            rowViews.clear();
            statusView.setText(message);
            summaryView.setText(R.string.test_vector_no_file);
            detailsView.setText(message);
        });
    }

    private String displayName(Uri uri) {
        try (Cursor cursor = getContentResolver().query(uri, null, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                final var index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (index >= 0) {
                    final var value = cursor.getString(index);
                    if (value != null && !value.isEmpty()) {
                        return value;
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // Fall back to the URI path below.
        }
        final var path = uri.getLastPathSegment();
        return path == null ? uri.toString() : path;
    }

    private void runVector() {
        if (vector == null) {
            Toast.makeText(this, R.string.test_vector_need_file, Toast.LENGTH_SHORT).show();
            return;
        }
        if (project == null) {
            Toast.makeText(this, R.string.circ_none, Toast.LENGTH_SHORT).show();
            return;
        }
        cancelCurrent();
        final var taskGeneration = ++generation;
        results.clear();
        results.addAll(java.util.Collections.nCopies(vector.rows().size(), null));
        buildTable();
        statusView.setText(R.string.test_vector_running);
        summaryView.setText(R.string.test_vector_running);
        detailsView.setText("");

        final var activeVector = vector;
        currentTask = executor.submit(() -> {
            try {
                final var evaluator = new TestVectorEvaluator(project, circuitName, activeVector);
                if (taskGeneration != generation) {
                    return;
                }
                currentEvaluator = evaluator;
                final var summary = evaluator.run(row -> runOnUiThread(() -> {
                    if (taskGeneration != generation) {
                        return;
                    }
                    if (row.rowIndex() >= 0 && row.rowIndex() < results.size()) {
                        results.set(row.rowIndex(), row);
                        applyRow(row);
                    }
                    updateSummary(countPassed(), countFailed(), results.size());
                    updateDetails();
                }));
                runOnUiThread(() -> {
                    if (taskGeneration != generation) {
                        return;
                    }
                    updateSummary(summary.passed(), summary.failed(), summary.rows());
                    updateDetails();
                    if (summary.canceled()) {
                        statusView.setText(R.string.test_vector_stopped);
                        summaryView.setText(getString(R.string.test_vector_summary_canceled,
                                summary.passed(), summary.failed(), summary.rows()));
                    } else {
                        statusView.setText(getString(R.string.test_vector_summary,
                                summary.passed(), summary.failed(), summary.rows()));
                    }
                });
            } catch (TestVectorEvaluator.ExecutionException error) {
                runOnUiThread(() -> {
                    if (taskGeneration != generation) {
                        return;
                    }
                    statusView.setText(getString(R.string.test_vector_execution_error,
                            error.getMessage()));
                    detailsView.setText(getString(R.string.test_vector_execution_error,
                            error.getMessage()));
                });
            } catch (RuntimeException error) {
                runOnUiThread(() -> {
                    if (taskGeneration != generation) {
                        return;
                    }
                    final var message = error.getMessage() == null
                            ? error.getClass().getSimpleName() : error.getMessage();
                    statusView.setText(getString(R.string.test_vector_execution_error, message));
                    detailsView.setText(getString(R.string.test_vector_execution_error, message));
                });
            }
        });
    }

    private void stopRun() {
        generation++;
        cancelCurrent();
        runOnUiThread(() -> statusView.setText(R.string.test_vector_stopped));
    }

    private void cancelCurrent() {
        final var evaluator = currentEvaluator;
        if (evaluator != null) {
            evaluator.cancel();
        }
        final var task = currentTask;
        if (task != null && !task.isDone()) {
            task.cancel(false);
        }
        currentEvaluator = null;
        currentTask = null;
    }

    private void resetResults() {
        generation++;
        cancelCurrent();
        if (vector == null) {
            statusView.setText(R.string.test_vector_no_file);
            summaryView.setText(R.string.test_vector_no_file);
            detailsView.setText("");
            table.removeAllViews();
            rowViews.clear();
            results.clear();
            return;
        }
        results.clear();
        results.addAll(java.util.Collections.nCopies(vector.rows().size(), null));
        buildTable();
        statusView.setText(R.string.test_vector_reset_done);
        summaryView.setText(R.string.test_vector_no_file);
        detailsView.setText("");
    }

    private int countPassed() {
        var count = 0;
        for (final var result : results) {
            if (result != null && result.passed()) {
                count++;
            }
        }
        return count;
    }

    private int countFailed() {
        var count = 0;
        for (final var result : results) {
            if (result != null && !result.passed()) {
                count++;
            }
        }
        return count;
    }

    private void updateSummary(int passed, int failed, int total) {
        summaryView.setText(getString(R.string.test_vector_summary, passed, failed, total));
    }

    private void buildTable() {
        table.removeAllViews();
        rowViews.clear();
        if (vector == null) {
            return;
        }
        final var header = new TableRow(this);
        header.setBackgroundColor(palette != null ? palette.panel : COLOR_CELL_BG);
        addCell(header, getString(R.string.test_vector_col_line), true);
        addCell(header, getString(R.string.test_vector_col_status), true);
        if (vector.hasSetColumn()) {
            addCell(header, getString(R.string.test_vector_col_set), true);
        }
        if (vector.hasSeqColumn()) {
            addCell(header, getString(R.string.test_vector_col_seq), true);
        }
        for (final var column : vector.columns()) {
            final var label = column.width() == 1 ? column.name()
                    : column.name() + "[" + column.width() + "]";
            addCell(header, label, true);
        }
        table.addView(header);

        for (var rowIndex = 0; rowIndex < vector.rows().size(); rowIndex++) {
            final var vectorRow = vector.rows().get(rowIndex);
            final var row = new TableRow(this);
            final var line = new TextView(this);
            line.setText(String.valueOf(vectorRow.lineNumber()));
            styleCell(line, false, false);
            row.addView(line);

            final var status = new TextView(this);
            status.setText(R.string.test_vector_status_pending);
            styleCell(status, false, false);
            status.setGravity(Gravity.CENTER);
            row.addView(status);

            if (vector.hasSetColumn()) {
                final var set = new TextView(this);
                set.setText(String.valueOf(vectorRow.setNumber()));
                styleCell(set, false, false);
                row.addView(set);
            }
            if (vector.hasSeqColumn()) {
                final var seq = new TextView(this);
                seq.setText(String.valueOf(vectorRow.seqNumber()));
                styleCell(seq, false, false);
                row.addView(seq);
            }

            final var cells = new TextView[vector.columns().size()];
            for (var col = 0; col < vector.columns().size(); col++) {
                final var cell = new TextView(this);
                cell.setText(vectorRow.cell(col).token());
                styleCell(cell, false, false);
                row.addView(cell);
                cells[col] = cell;
            }
            table.addView(row);
            rowViews.add(new RowViews(row, status, cells));
        }
    }

    private void applyRow(TestVectorEvaluator.RowResult result) {
        if (result.rowIndex() < 0 || result.rowIndex() >= rowViews.size()) {
            return;
        }
        final var views = rowViews.get(result.rowIndex());
        views.row.setBackgroundColor(result.passed() ? COLOR_PASS_BG : COLOR_FAIL_BG);
        views.status.setText(result.passed()
                ? R.string.test_vector_status_pass : R.string.test_vector_status_fail);
        views.status.setTextColor(result.passed() ? COLOR_PASS_TEXT : COLOR_FAIL_TEXT);
        if (vector == null || result.rowIndex() >= vector.rows().size()) {
            return;
        }
        final var vectorRow = vector.rows().get(result.rowIndex());
        for (var col = 0; col < views.cells.length; col++) {
            views.cells[col].setText(vectorRow.cell(col).token());
            views.cells[col].setTextColor(palette != null ? palette.textPrimary : Color.parseColor("#E2E8F0"));
        }
        for (final var failure : result.failures()) {
            if (failure.columnIndex() >= 0 && failure.columnIndex() < views.cells.length) {
                final var cell = views.cells[failure.columnIndex()];
                cell.setText(failure.expected() + " → " + failure.computed());
                cell.setTextColor(COLOR_FAIL_TEXT);
            }
        }
    }

    private void updateDetails() {
        final var builder = new StringBuilder();
        for (var i = 0; i < results.size(); i++) {
            final var result = results.get(i);
            if (result == null) {
                continue;
            }
            final var rowNumber = i + 1;
            if (result.errorMessage() != null) {
                if (builder.length() > 0) {
                    builder.append('\n');
                }
                builder.append(getString(R.string.test_vector_detail_row_error, rowNumber,
                        result.lineNumber(), result.errorMessage()));
            }
            for (final var failure : result.failures()) {
                if (builder.length() > 0) {
                    builder.append('\n');
                }
                builder.append(getString(R.string.test_vector_detail_failure, rowNumber,
                        result.lineNumber(), failure.columnName(), failure.expected(),
                        failure.computed(), failure.message()));
            }
        }
        detailsView.setText(builder.toString());
    }

    private void addCell(TableRow row, String text, boolean header) {
        final var view = new TextView(this);
        view.setText(text);
        styleCell(view, header, false);
        row.addView(view);
    }

    private void styleCell(TextView view, boolean header, boolean fail) {
        view.setPadding(dp(8), dp(6), dp(8), dp(6));
        view.setTextSize(12f);
        view.setTypeface(Typeface.MONOSPACE, header ? Typeface.BOLD : Typeface.NORMAL);
        view.setTextColor(header ? 0xFF38BDF8 : (fail ? COLOR_FAIL_TEXT : (palette != null ? palette.textPrimary : 0xFFE2E8F0)));
        view.setSingleLine(true);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @Override
    protected void onDestroy() {
        generation++;
        cancelCurrent();
        if (executor != null) {
            executor.shutdownNow();
        }
        super.onDestroy();
    }
}
