package com.logisim.evolution.mobile;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.net.Uri;
import android.text.Editable;
import android.text.TextWatcher;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import com.logisim.evolution.mobile.core.CircFileStore;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.SignalTrace;
import com.logisim.evolution.mobile.core.SubcircuitExpander;
import com.logisim.evolution.mobile.core.TimedSimulation;
import com.logisim.evolution.mobile.core.Value;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Native chronogram (waveform) view driven by {@link TimedSimulation}.
 *
 * <p>All pins (inputs and outputs) and probes are recorded into an existing
 * {@link SignalTrace} one simulation tick at a time. Runs are bounded by
 * {@link #MAX_TICKS} ticks and {@link SignalTrace#MAX_SAMPLES} samples; samples
 * are only recorded when a signal value changes.
 */
public final class ChronogramActivity extends Activity {

    /** Maximum number of simulation ticks recorded per session. */
    public static final int MAX_TICKS = 2000;

    private static final int REQUEST_EXPORT = 71;
    private static final long PLAY_DELAY_MS = 120L;

    private static final int COLOR_BG = 0xFF0F172A;
    private static final int COLOR_PANEL = 0xFF0B1220;
    private static final int COLOR_ROW = 0xFF111C31;
    private static final int COLOR_GRID = 0xFF1E293B;
    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_TEXT_DIM = 0xFF94A3B8;
    private static final int COLOR_ONE = 0xFF22C55E;
    private static final int COLOR_ZERO = 0xFF64748B;
    private static final int COLOR_X = 0xFFF59E0B;
    private static final int COLOR_E = 0xFFEF4444;
    private static final int COLOR_BUS = 0xFF38BDF8;
    private static final int COLOR_CURSOR = 0xFFFACC15;

    private static volatile Pending pending;

    private static final class Pending {
        final CircProject project;
        final String circuitName;

        Pending(CircProject project, String circuitName) {
            this.project = project;
            this.circuitName = circuitName;
        }
    }

    private static final class Signal {
        final String name;
        final String componentId;
        final int netId;
        final int width;
        final boolean input;

        Signal(String name, String componentId, int netId, int width, boolean input) {
            this.name = name;
            this.componentId = componentId;
            this.netId = netId;
            this.width = width;
            this.input = input;
        }
    }

    private final Object simLock = new Object();
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler handler = new Handler(Looper.getMainLooper());

    private CircFileStore store;
    private TextView status;
    private TextView cursorInfo;
    private EditText filterInput;
    private Button startButton;
    private Button cursorModeButton;
    private ChronogramView canvas;
    private final Set<String> selectedKeys = new LinkedHashSet<>();
    private String filterQuery = "";
    private long cursorTick = -1L;
    private boolean exportVisibleOnly;

    private String projectLabel = "";
    private CircSimulationMapper.MappingResult mapping;
    private TimedSimulation timed;
    private long tick;
    private boolean running;
    private boolean limitReached;
    private boolean loaded;

    private final SignalTrace trace = new SignalTrace();
    private final List<Signal> signals = new ArrayList<>();
    private final Map<Integer, List<SignalTrace.Sample>> histories = new HashMap<>();
    private final Map<Integer, Value> lastValues = new HashMap<>();

    private final Runnable tickRunnable = new Runnable() {
        @Override
        public void run() {
            if (!running) {
                return;
            }
            io.execute(() -> {
                boolean limit = false;
                try {
                    synchronized (simLock) {
                        if (!running) {
                            return;
                        }
                        if (!stepLocked()) {
                            limit = true;
                        }
                    }
                } catch (RuntimeException error) {
                    synchronized (simLock) {
                        running = false;
                    }
                    runOnUiThread(() -> {
                        if (isFinishing() || isDestroyed()) {
                            return;
                        }
                        updateStartButton();
                        updateStatus();
                    });
                    showError(error);
                    return;
                }
                final boolean reachedLimit = limit;
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    if (reachedLimit) {
                        running = false;
                        updateStartButton();
                        updateStatus();
                        Toast.makeText(ChronogramActivity.this,
                                "已达样本或时间上限，请清空后重新开始", Toast.LENGTH_SHORT).show();
                    } else {
                        updateStatus();
                        canvas.invalidate();
                        if (running) {
                            handler.postDelayed(tickRunnable, PLAY_DELAY_MS);
                        }
                    }
                });
            });
        }
    };

    /** Opens the chronogram for an in-memory project; {@code circuitName} may be null for main. */
    public static void open(Context context, CircProject project, String circuitName) {
        pending = project == null ? null : new Pending(project, circuitName);
        context.startActivity(new Intent(context, ChronogramActivity.class));
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_chronogram);
        findViewById(android.R.id.content).setOnApplyWindowInsetsListener((view, insets) -> {
            view.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(),
                    insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets;
        });
        store = new CircFileStore(this);
        status = findViewById(R.id.chrono_status);
        cursorInfo = findViewById(R.id.chrono_cursor_info);
        filterInput = findViewById(R.id.chrono_filter);
        startButton = findViewById(R.id.btn_chrono_start);
        cursorModeButton = findViewById(R.id.btn_chrono_cursor_mode);
        FrameLayout container = findViewById(R.id.chrono_canvas_container);
        canvas = new ChronogramView(this);
        container.addView(canvas, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        startButton.setOnClickListener(view -> toggleRun());
        findViewById(R.id.btn_chrono_step).setOnClickListener(view -> singleStep());
        findViewById(R.id.btn_chrono_clear).setOnClickListener(view -> clearTrace());
        findViewById(R.id.btn_chrono_zoom_out).setOnClickListener(view -> canvas.zoomBy(0.75f));
        findViewById(R.id.btn_chrono_zoom_in).setOnClickListener(view -> canvas.zoomBy(1.33f));
        findViewById(R.id.btn_chrono_export).setOnClickListener(view -> exportCsv());
        findViewById(R.id.btn_chrono_signals).setOnClickListener(view -> showSignalDialog());
        findViewById(R.id.btn_chrono_clear_filter)
                .setOnClickListener(view -> filterInput.setText(""));
        cursorModeButton.setOnClickListener(view -> {
            canvas.setCursorMode(!canvas.cursorMode);
            cursorModeButton.setText(canvas.cursorMode
                    ? R.string.chrono_cursor_mode_on : R.string.chrono_cursor_mode);
        });
        filterInput.addTextChangedListener(new TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence text, int start, int count, int after) {
            }

            @Override
            public void onTextChanged(CharSequence text, int start, int before, int count) {
            }

            @Override
            public void afterTextChanged(Editable text) {
                synchronized (simLock) {
                    filterQuery = text == null ? "" : text.toString();
                }
                refreshFromUserState();
            }
        });
        updateCursorInfo();

        final Pending request = pending;
        pending = null;
        if (request == null) {
            updateStatus("未提供电路");
            return;
        }
        status.setText("正在载入电路…");
        io.execute(() -> load(request));
    }

    private void load(Pending request) {
        try {
            final CircProject project = request.project;
            final CircSimulationMapper.MappingResult mapped;
            if (request.circuitName != null && !request.circuitName.isEmpty()) {
                mapped = SubcircuitExpander.expand(project, request.circuitName);
            } else {
                mapped = SubcircuitExpander.expand(project);
            }
            String label = request.circuitName;
            if (label == null || label.isEmpty()) {
                label = project.mainCircuitName();
            }
            if (label == null || label.isEmpty()) {
                label = project.circuits().isEmpty() ? "" : project.circuits().get(0).name();
            }
            final String displayName = label == null ? "" : label;
            final List<Signal> built = buildSignals(mapped);
            final TimedSimulation simulation = new TimedSimulation(mapped);
            final TimedSimulation.Snapshot initial = simulation.resetTime();
            synchronized (simLock) {
                projectLabel = displayName;
                mapping = mapped;
                timed = simulation;
                signals.clear();
                signals.addAll(built);
                selectedKeys.clear();
                for (Signal signal : built) {
                    selectedKeys.add(signal.componentId);
                }
                filterQuery = "";
                cursorTick = -1L;
                trace.clear();
                histories.clear();
                lastValues.clear();
                tick = initial.ticks();
                limitReached = false;
                loaded = true;
                recordSnapshotLocked(initial);
            }
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                if (!filterQuery.isEmpty()) {
                    filterQuery = "";
                }
                if (filterInput != null) {
                    filterInput.setText("");
                }
                updateStartButton();
                updateStatus();
                updateCursorInfo();
                canvas.invalidate();
            });
        } catch (RuntimeException error) {
            showError(error);
        }
    }

    private static List<Signal> buildSignals(CircSimulationMapper.MappingResult mapped) {
        final List<Signal> result = new ArrayList<>();
        int inputIndex = 0;
        for (String id : mapped.inputPinIds()) {
            final var info = mapped.info(id);
            final var port = mapped.port(id, "out");
            if (info == null || port == null) {
                continue;
            }
            final String label = info.label().isEmpty() ? "输入" + inputIndex : info.label();
            inputIndex++;
            result.add(new Signal(label, id, port.netId(), Math.max(1, port.width()), true));
        }
        int outputIndex = 0;
        for (String id : mapped.outputPinIds()) {
            final var info = mapped.info(id);
            final var port = mapped.port(id, "in");
            if (info == null || port == null) {
                continue;
            }
            final String label = info.label().isEmpty() ? "输出" + outputIndex : info.label();
            outputIndex++;
            result.add(new Signal(label, id, port.netId(), Math.max(1, port.width()), false));
        }
        int probeIndex = 0;
        for (String id : mapped.probeIds()) {
            final var info = mapped.info(id);
            final var port = mapped.port(id, "in");
            if (info == null || port == null) {
                continue;
            }
            final String label = info.label().isEmpty() ? "探针" + probeIndex : info.label();
            probeIndex++;
            result.add(new Signal(label, id, port.netId(), Math.max(1, port.width()), false));
        }
        return result;
    }

    private boolean stepLocked() {
        if (timed == null) {
            return false;
        }
        if (limitReached || tick >= MAX_TICKS) {
            limitReached = true;
            return false;
        }
        final int uniqueNets = countUniqueNets();
        if (trace.size() + uniqueNets > SignalTrace.MAX_SAMPLES) {
            limitReached = true;
            return false;
        }
        final TimedSimulation.Snapshot snapshot = timed.advanceTime(1, 1);
        tick = snapshot.ticks();
        recordSnapshotLocked(snapshot);
        return true;
    }

    private int countUniqueNets() {
        final Map<Integer, Boolean> seen = new LinkedHashMap<>();
        for (Signal signal : signals) {
            seen.put(signal.netId, Boolean.TRUE);
        }
        return seen.size();
    }

    private void recordSnapshotLocked(TimedSimulation.Snapshot snapshot) {
        final Map<Integer, Integer> widths = new LinkedHashMap<>();
        for (Signal signal : signals) {
            widths.putIfAbsent(signal.netId, signal.width);
        }
        for (Map.Entry<Integer, Integer> entry : widths.entrySet()) {
            final int netId = entry.getKey();
            final int width = Math.max(1, entry.getValue());
            Value value = snapshot.result().value(netId);
            if (value == null) {
                value = Value.unknown(width);
            }
            final Value previous = lastValues.get(netId);
            if (previous != null && previous.equals(value)) {
                continue;
            }
            if (trace.size() >= SignalTrace.MAX_SAMPLES) {
                limitReached = true;
                return;
            }
            trace.record(snapshot.ticks(), netId, value);
            histories.computeIfAbsent(netId, k -> new ArrayList<>())
                    .add(new SignalTrace.Sample(snapshot.ticks(), netId, value));
            lastValues.put(netId, value);
        }
    }

    private void toggleRun() {
        synchronized (simLock) {
            if (!loaded) {
                return;
            }
            if (running) {
                running = false;
                handler.removeCallbacks(tickRunnable);
                updateStartButton();
                updateStatus();
                return;
            }
            if (limitReached || tick >= MAX_TICKS) {
                Toast.makeText(this, "已达上限，请先清空", Toast.LENGTH_SHORT).show();
                return;
            }
            running = true;
        }
        updateStartButton();
        updateStatus();
        handler.post(tickRunnable);
    }

    private void singleStep() {
        synchronized (simLock) {
            if (!loaded) {
                return;
            }
            running = false;
        }
        handler.removeCallbacks(tickRunnable);
        updateStartButton();
        io.execute(() -> {
            boolean limit = false;
            try {
                synchronized (simLock) {
                    if (!stepLocked()) {
                        limit = true;
                    }
                }
            } catch (RuntimeException error) {
                showError(error);
                return;
            }
            final boolean reachedLimit = limit;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                updateStatus();
                canvas.invalidate();
                if (reachedLimit) {
                    Toast.makeText(ChronogramActivity.this,
                            "已达样本或时间上限，请清空后重新开始", Toast.LENGTH_SHORT).show();
                }
            });
        });
    }

    private void clearTrace() {
        synchronized (simLock) {
            running = false;
        }
        handler.removeCallbacks(tickRunnable);
        updateStartButton();
        io.execute(() -> {
            try {
                synchronized (simLock) {
                    trace.clear();
                    histories.clear();
                    lastValues.clear();
                    tick = 0;
                    cursorTick = -1L;
                    limitReached = false;
                    if (timed != null) {
                        final TimedSimulation.Snapshot initial = timed.resetTime();
                        tick = initial.ticks();
                        recordSnapshotLocked(initial);
                    }
                }
            } catch (RuntimeException error) {
                showError(error);
                return;
            }
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    return;
                }
                canvas.resetScroll();
                updateStatus();
                updateCursorInfo();
                canvas.invalidate();
            });
        });
    }

    private List<Signal> visibleSignalsLocked() {
        final List<Signal> result = new ArrayList<>();
        for (Signal signal : signals) {
            if (!selectedKeys.contains(signal.componentId)) {
                continue;
            }
            if (!ChronogramModel.matchesFilter(signal.name, filterQuery)) {
                continue;
            }
            result.add(signal);
        }
        return result;
    }

    private void refreshFromUserState() {
        updateStatus();
        updateCursorInfo();
        canvas.invalidate();
    }

    private void updateCursorInfo() {
        if (cursorInfo == null) {
            return;
        }
        final String text;
        synchronized (simLock) {
            final List<Signal> visible = visibleSignalsLocked();
            if (signals.isEmpty()) {
                text = getString(R.string.chrono_empty_no_signals);
            } else if (selectedKeys.isEmpty()) {
                text = getString(R.string.chrono_empty_selection);
            } else if (visible.isEmpty()) {
                text = getString(R.string.chrono_empty_filter);
            } else if (cursorTick < 0L) {
                text = getString(R.string.chrono_cursor_hint);
            } else {
                final StringBuilder builder = new StringBuilder(
                        getString(R.string.chrono_cursor_prefix, cursorTick));
                for (Signal signal : visible) {
                    final Value value = ChronogramModel.valueAtTick(
                            histories.get(signal.netId), cursorTick);
                    builder.append(" · ").append(signal.name)
                            .append('=').append(ChronogramModel.valueLabel(value));
                }
                text = builder.toString();
            }
        }
        cursorInfo.setText(text);
    }

    private void showSignalDialog() {
        final List<Signal> snapshot;
        final Set<String> selectedSnapshot;
        synchronized (simLock) {
            if (!loaded) {
                Toast.makeText(this, R.string.chrono_not_loaded, Toast.LENGTH_SHORT).show();
                return;
            }
            snapshot = new ArrayList<>(signals);
            selectedSnapshot = new LinkedHashSet<>(selectedKeys);
        }
        if (snapshot.isEmpty()) {
            Toast.makeText(this, R.string.chrono_empty_no_signals, Toast.LENGTH_SHORT).show();
            return;
        }
        final float density = getResources().getDisplayMetrics().density;
        final LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding((int) (20f * density), (int) (8f * density),
                (int) (20f * density), (int) (4f * density));

        final LinearLayout bulkRow = new LinearLayout(this);
        bulkRow.setOrientation(LinearLayout.HORIZONTAL);
        final Button selectAll = new Button(this);
        selectAll.setText(R.string.chrono_select_all);
        final Button selectNone = new Button(this);
        selectNone.setText(R.string.chrono_select_none);
        bulkRow.addView(selectAll, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        bulkRow.addView(selectNone, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        content.addView(bulkRow);

        final ScrollView scroll = new ScrollView(this);
        scroll.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, (int) (280f * density)));
        final LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        final CheckBox[] boxes = new CheckBox[snapshot.size()];
        for (int i = 0; i < snapshot.size(); i++) {
            final Signal signal = snapshot.get(i);
            final CheckBox box = new CheckBox(this);
            box.setText(signal.name + (signal.width > 1 ? " [" + signal.width + "]" : "")
                    + (signal.input ? " (输入)" : ""));
            box.setTextColor(COLOR_TEXT);
            box.setChecked(selectedSnapshot.contains(signal.componentId));
            boxes[i] = box;
            list.addView(box);
        }
        scroll.addView(list);
        content.addView(scroll);

        selectAll.setOnClickListener(view -> {
            for (CheckBox box : boxes) {
                box.setChecked(true);
            }
        });
        selectNone.setOnClickListener(view -> {
            for (CheckBox box : boxes) {
                box.setChecked(false);
            }
        });

        new AlertDialog.Builder(this)
                .setTitle(R.string.chrono_select_title)
                .setView(content)
                .setPositiveButton(R.string.dialog_confirm, (dialog, which) -> {
                    final Set<String> next = new LinkedHashSet<>();
                    for (int i = 0; i < boxes.length; i++) {
                        if (boxes[i].isChecked()) {
                            next.add(snapshot.get(i).componentId);
                        }
                    }
                    synchronized (simLock) {
                        selectedKeys.clear();
                        selectedKeys.addAll(next);
                    }
                    refreshFromUserState();
                    if (next.isEmpty()) {
                        Toast.makeText(ChronogramActivity.this,
                                R.string.chrono_select_empty_toast, Toast.LENGTH_SHORT).show();
                    }
                })
                .setNegativeButton(R.string.dialog_cancel, null)
                .show();
    }

    private void exportCsv() {
        final int visibleCount;
        synchronized (simLock) {
            if (!loaded) {
                Toast.makeText(this, R.string.chrono_not_loaded, Toast.LENGTH_SHORT).show();
                return;
            }
            if (signals.isEmpty()) {
                Toast.makeText(this, R.string.chrono_export_no_signals, Toast.LENGTH_SHORT).show();
                return;
            }
            if (selectedKeys.isEmpty()) {
                Toast.makeText(this, R.string.chrono_export_empty_selection,
                        Toast.LENGTH_SHORT).show();
                return;
            }
            visibleCount = visibleSignalsLocked().size();
            if (visibleCount == 0) {
                Toast.makeText(this, R.string.chrono_export_empty_filter,
                        Toast.LENGTH_SHORT).show();
                return;
            }
        }
        final String[] options = {
                getString(R.string.chrono_export_visible) + " (" + visibleCount + ")",
                getString(R.string.chrono_export_all)
        };
        new AlertDialog.Builder(this)
                .setTitle(R.string.chrono_export_title)
                .setItems(options, (dialog, which) -> {
                    exportVisibleOnly = which == 0;
                    launchExport();
                })
                .show();
    }

    private void launchExport() {
        final Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/csv")
                .putExtra(Intent.EXTRA_TITLE, (projectLabel.isEmpty() ? "chronogram" : projectLabel)
                        + (exportVisibleOnly ? "-visible" : "")
                        + "-chronogram.csv");
        startActivityForResult(intent, REQUEST_EXPORT);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_EXPORT || resultCode != RESULT_OK
                || data == null || data.getData() == null) {
            return;
        }
        final Uri uri = data.getData();
        final String csv;
        synchronized (simLock) {
            if (exportVisibleOnly) {
                final Set<Integer> netIds = new LinkedHashSet<>();
                for (Signal signal : visibleSignalsLocked()) {
                    netIds.add(signal.netId);
                }
                csv = ChronogramModel.csvForNets(histories, netIds);
            } else {
                csv = trace.toCsv();
            }
        }
        io.execute(() -> {
            try {
                store.writeText(uri, csv);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    Toast.makeText(this, R.string.chrono_export_done,
                            Toast.LENGTH_SHORT).show();
                });
            } catch (IOException | RuntimeException error) {
                showError(error);
            }
        });
    }

    private void updateStartButton() {
        final boolean isRunning;
        synchronized (simLock) {
            isRunning = running;
        }
        startButton.setText(isRunning ? "暂停" : "开始");
    }

    private void updateStatus() {
        final String text;
        synchronized (simLock) {
            final StringBuilder builder = new StringBuilder();
            builder.append(projectLabel.isEmpty() ? "时序图" : projectLabel)
                    .append(" · tick ").append(tick)
                    .append(" · 样本 ").append(trace.size())
                    .append('/').append(SignalTrace.MAX_SAMPLES);
            int selectedCount = 0;
            int visibleCount = 0;
            for (Signal signal : signals) {
                if (selectedKeys.contains(signal.componentId)) {
                    selectedCount++;
                    if (ChronogramModel.matchesFilter(signal.name, filterQuery)) {
                        visibleCount++;
                    }
                }
            }
            builder.append(" · 信号 ").append(visibleCount)
                    .append('/').append(selectedCount)
                    .append('/').append(signals.size());
            if (!signals.isEmpty()) {
                if (selectedKeys.isEmpty()) {
                    builder.append(" · 未选择信号");
                } else if (visibleCount == 0) {
                    builder.append(" · 筛选无匹配");
                }
            }
            if (running) {
                builder.append(" · 运行中");
            }
            if (limitReached) {
                builder.append(" · 已达上限");
            }
            text = builder.toString();
        }
        updateStatus(text);
    }

    private void updateStatus(String text) {
        if (status != null) {
            status.setText(text);
        }
    }

    private void showError(Exception error) {
        final String message = error.getMessage() == null
                ? error.getClass().getSimpleName() : error.getMessage();
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed()) {
                return;
            }
            updateStatus("错误：" + message);
            Toast.makeText(this, message, Toast.LENGTH_LONG).show();
        });
    }

    @Override
    protected void onPause() {
        final boolean wasRunning;
        synchronized (simLock) {
            wasRunning = running;
            running = false;
        }
        if (wasRunning) {
            handler.removeCallbacks(tickRunnable);
            updateStartButton();
            updateStatus();
        }
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        synchronized (simLock) {
            running = false;
        }
        handler.removeCallbacks(tickRunnable);
        io.shutdownNow();
        super.onDestroy();
    }

    /** Scrollable waveform canvas: left label column, right time axis and signal rows. */
    private final class ChronogramView extends View {
        private float pxPerTick;
        private float scrollX;
        private float scrollY;
        private float lastTouchX;
        private float lastTouchY;
        private float downX;
        private float downY;
        private boolean dragging;
        private boolean moved;
        private boolean touchOnWave;
        private boolean cursorMode;

        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint labelPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float density;
        private final float rowHeight;
        private final float headerHeight;
        private final float labelGap;
        private final float minPxPerTick;
        private final float maxPxPerTick;
        private final float touchSlop;

        ChronogramView(Context context) {
            super(context);
            density = context.getResources().getDisplayMetrics().density;
            rowHeight = 36f * density;
            headerHeight = 26f * density;
            labelGap = 8f * density;
            minPxPerTick = 3f * density;
            maxPxPerTick = 96f * density;
            pxPerTick = 18f * density;
            touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
            labelPaint.setColor(COLOR_TEXT);
            labelPaint.setTextSize(12f * density);
            paint.setTextSize(10f * density);
            setBackgroundColor(COLOR_BG);
            setFocusable(true);
        }

        void zoomBy(float factor) {
            final float old = pxPerTick;
            pxPerTick = Math.max(minPxPerTick, Math.min(maxPxPerTick, old * factor));
            if (old > 0f) {
                scrollX = scrollX * (pxPerTick / old);
            }
            clampScroll();
            invalidate();
        }

        void resetScroll() {
            scrollX = 0f;
            scrollY = 0f;
            invalidate();
        }

        void setCursorMode(boolean enabled) {
            cursorMode = enabled;
        }

        private void setCursorFromX(float x) {
            final long endTick;
            synchronized (simLock) {
                endTick = timelineEndTickLocked();
            }
            final float contentX = x - labelWidth() + scrollX;
            long next = Math.round(contentX / pxPerTick);
            next = Math.max(0L, Math.min(endTick, next));
            synchronized (simLock) {
                cursorTick = next;
            }
            updateCursorInfo();
            invalidate();
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN -> {
                    lastTouchX = event.getX();
                    lastTouchY = event.getY();
                    downX = event.getX();
                    downY = event.getY();
                    moved = false;
                    dragging = true;
                    touchOnWave = event.getX() >= labelWidth();
                    if (cursorMode && touchOnWave) {
                        setCursorFromX(event.getX());
                    }
                    return true;
                }
                case MotionEvent.ACTION_MOVE -> {
                    if (!dragging) {
                        return true;
                    }
                    final float x = event.getX();
                    final float y = event.getY();
                    if (Math.hypot(x - downX, y - downY) > touchSlop) {
                        moved = true;
                    }
                    if (cursorMode && touchOnWave) {
                        setCursorFromX(x);
                        lastTouchX = x;
                        lastTouchY = y;
                        return true;
                    }
                    final float dx = x - lastTouchX;
                    final float dy = y - lastTouchY;
                    lastTouchX = x;
                    lastTouchY = y;
                    scrollX -= dx;
                    scrollY -= dy;
                    clampScroll();
                    invalidate();
                    return true;
                }
                case MotionEvent.ACTION_UP -> {
                    if (dragging && touchOnWave && (cursorMode || !moved)) {
                        setCursorFromX(event.getX());
                    }
                    dragging = false;
                    return true;
                }
                case MotionEvent.ACTION_CANCEL -> {
                    dragging = false;
                    return true;
                }
                default -> {
                    return super.onTouchEvent(event);
                }
            }
        }

        private float labelWidth() {
            return Math.min(getWidth() * 0.32f, 140f * density);
        }

        private long timelineEndTickLocked() {
            final SignalTrace.TimeRange range = trace.timeRange();
            final long rangeEnd = range == null ? 0L : range.end();
            return Math.max(Math.max(tick, rangeEnd), 0L);
        }

        private void clampScroll() {
            final float contentWidth;
            final float contentHeight;
            final int signalCount;
            synchronized (simLock) {
                final long end = timelineEndTickLocked();
                contentWidth = labelWidth() + (end + 1) * pxPerTick + labelGap;
                signalCount = visibleSignalsLocked().size();
            }
            contentHeight = headerHeight + Math.max(0, signalCount) * rowHeight;
            final float maxScrollX = Math.max(0f, contentWidth - getWidth());
            final float maxScrollY = Math.max(0f, contentHeight - getHeight());
            scrollX = Math.max(0f, Math.min(maxScrollX, scrollX));
            scrollY = Math.max(0f, Math.min(maxScrollY, scrollY));
        }

        @Override
        protected void onDraw(Canvas c) {
            super.onDraw(c);
            final int width = getWidth();
            final int height = getHeight();
            if (width <= 0 || height <= 0) {
                return;
            }
            c.drawColor(COLOR_BG);
            clampScroll();
            final float leftWidth = labelWidth();
            final long endTick;
            final long currentTick;
            final long cursor;
            final List<Signal> signalSnapshot;
            final String emptyMessage;
            synchronized (simLock) {
                endTick = timelineEndTickLocked();
                currentTick = tick;
                cursor = cursorTick;
                signalSnapshot = visibleSignalsLocked();
                if (signals.isEmpty()) {
                    emptyMessage = getString(R.string.chrono_empty_no_signals);
                } else if (selectedKeys.isEmpty()) {
                    emptyMessage = getString(R.string.chrono_empty_selection);
                } else {
                    emptyMessage = getString(R.string.chrono_empty_filter);
                }
                drawRows(c, leftWidth, width, height, endTick, signalSnapshot, emptyMessage);
            }
            drawTimeAxis(c, leftWidth, width, height, endTick, currentTick);
            if (cursor >= 0L) {
                drawCursor(c, leftWidth, width, height, cursor);
            }
            drawLabelLayer(c, leftWidth, width, height, signalSnapshot);
        }

        private void drawTimeAxis(Canvas c, float leftWidth, int width, int height,
                long endTick, long currentTick) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(COLOR_PANEL);
            c.drawRect(0f, 0f, width, headerHeight, paint);
            paint.setColor(COLOR_ROW);
            c.drawRect(0f, 0f, leftWidth, headerHeight, paint);

            // Choose a tick spacing that keeps time labels readable.
            long step = 1;
            final float minLabelSpacing = 48f * density;
            while (step * pxPerTick < minLabelSpacing && step < 1_000_000L) {
                step *= 2;
            }
            paint.setColor(COLOR_GRID);
            paint.setStrokeWidth(1f);
            paint.setStyle(Paint.Style.STROKE);
            for (long t = 0; t <= endTick + step; t += step) {
                final float x = leftWidth + t * pxPerTick - scrollX;
                if (x < leftWidth - 1f) {
                    continue;
                }
                if (x > width) {
                    break;
                }
                c.drawLine(x, 0f, x, height, paint);
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(COLOR_TEXT_DIM);
                c.drawText(Long.toString(t), x + 3f * density, headerHeight - 7f * density, paint);
                paint.setStyle(Paint.Style.STROKE);
                paint.setColor(COLOR_GRID);
            }

            final float currentX = leftWidth + currentTick * pxPerTick - scrollX;
            if (currentX >= leftWidth && currentX <= width) {
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(1.5f * density);
                paint.setColor(COLOR_BUS);
                c.drawLine(currentX, headerHeight, currentX, height, paint);
                paint.setStrokeWidth(1f);
            }
        }

        private void drawCursor(Canvas c, float leftWidth, int width, int height, long cursor) {
            final float x = leftWidth + cursor * pxPerTick - scrollX;
            if (x < leftWidth || x > width) {
                return;
            }
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.8f * density);
            paint.setColor(COLOR_CURSOR);
            c.drawLine(x, headerHeight, x, height, paint);
            paint.setStyle(Paint.Style.FILL);
            c.drawText(Long.toString(cursor), x + 3f * density,
                    headerHeight - 7f * density, paint);
            paint.setStrokeWidth(1f);
        }

        private void drawRows(Canvas c, float leftWidth, int width, int height, long endTick,
                List<Signal> signalList, String emptyMessage) {
            if (signalList.isEmpty()) {
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(COLOR_TEXT_DIM);
                paint.setTextSize(13f * density);
                final float maxWidth = Math.max(0f, width - leftWidth - 32f * density);
                String shown = emptyMessage;
                if (maxWidth > 0f && paint.measureText(shown) > maxWidth) {
                    while (shown.length() > 1
                            && paint.measureText(shown + "…") > maxWidth) {
                        shown = shown.substring(0, shown.length() - 1);
                    }
                    shown = shown + "…";
                }
                c.drawText(shown, leftWidth + 16f * density,
                        headerHeight + 36f * density, paint);
                paint.setTextSize(10f * density);
                return;
            }
            c.save();
            c.clipRect(0f, headerHeight, width, height);
            for (int i = 0; i < signalList.size(); i++) {
                final Signal signal = signalList.get(i);
                final float top = headerHeight + i * rowHeight - scrollY;
                final float bottom = top + rowHeight;
                if (bottom < headerHeight || top > height) {
                    continue;
                }
                paint.setStyle(Paint.Style.FILL);
                paint.setColor((i & 1) == 0 ? COLOR_BG : COLOR_ROW);
                c.drawRect(0f, top, width, bottom, paint);

                final float yTop = top + 6f * density;
                final float yBottom = bottom - 6f * density;
                final float yMid = (yTop + yBottom) / 2f;
                final List<SignalTrace.Sample> history;
                synchronized (simLock) {
                    history = histories.get(signal.netId);
                }
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(1.6f * density);
                c.save();
                c.clipRect(leftWidth, headerHeight, width, height);
                drawWave(c, signal, history, leftWidth, width, endTick, yTop, yBottom, yMid);
                c.restore();
                paint.setStrokeWidth(1f);
            }
            c.restore();
        }

        private void drawWave(Canvas c, Signal signal, List<SignalTrace.Sample> history,
                float leftWidth, int width, long endTick, float yTop, float yBottom, float yMid) {
            final long endExclusive = endTick + 1;
            if (history == null || history.isEmpty()) {
                paint.setColor(COLOR_ZERO);
                paint.setStyle(Paint.Style.STROKE);
                c.drawLine(leftWidth, yMid, width, yMid, paint);
                return;
            }
            final float viewStartTick = Math.max(0f, (scrollX) / pxPerTick);
            final float viewEndTick = (scrollX + width) / pxPerTick;
            int startIndex = 0;
            while (startIndex + 1 < history.size()
                    && history.get(startIndex + 1).time() <= viewStartTick) {
                startIndex++;
            }
            Value value = history.get(startIndex).value();
            long segStart = history.get(startIndex).time();
            float previousY = yMid;
            boolean hasPrevious = false;
            for (int i = startIndex + 1; i < history.size() + 1; i++) {
                final long segEnd;
                final boolean last = i >= history.size();
                segEnd = last ? endExclusive : Math.min(endExclusive, history.get(i).time());
                if (segEnd > segStart) {
                    drawSegment(c, signal, value, segStart, segEnd, leftWidth, width,
                            yTop, yBottom, yMid, previousY, hasPrevious);
                    previousY = levelY(signal.width, value, yTop, yBottom, yMid);
                    hasPrevious = true;
                }
                if (last) {
                    break;
                }
                if (history.get(i).time() >= endExclusive) {
                    break;
                }
                value = history.get(i).value();
                segStart = history.get(i).time();
            }
        }

        private float levelY(int width, Value value, float yTop, float yBottom, float yMid) {
            if (width > 1) {
                return yMid;
            }
            final Value.Signal bit = value.get(0);
            return switch (bit) {
                case TRUE -> yTop;
                case FALSE -> yBottom;
                case UNKNOWN -> yMid;
                case ERROR -> yMid;
            };
        }

        private void drawSegment(Canvas c, Signal signal, Value value, long segStart, long segEnd,
                float leftWidth, int width, float yTop, float yBottom, float yMid,
                float previousY, boolean hasPrevious) {
            final float x1 = leftWidth + segStart * pxPerTick - scrollX;
            final float x2 = leftWidth + segEnd * pxPerTick - scrollX;
            if (x2 < leftWidth || x1 > width) {
                return;
            }
            final float clippedStart = Math.max(x1, leftWidth);
            final float clippedEnd = Math.min(x2, width);
            if (clippedEnd <= clippedStart) {
                return;
            }
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.6f * density);
            if (signal.width > 1) {
                paint.setColor(COLOR_BUS);
                c.drawLine(clippedStart, yTop, clippedEnd, yTop, paint);
                c.drawLine(clippedStart, yBottom, clippedEnd, yBottom, paint);
                if (x1 >= leftWidth) {
                    c.drawLine(x1, yMid, x1, yTop, paint);
                    c.drawLine(x1, yMid, x1, yBottom, paint);
                }
                final float span = clippedEnd - clippedStart;
                if (span > 18f * density) {
                    paint.setStyle(Paint.Style.FILL);
                    paint.setColor(COLOR_TEXT);
                    paint.setTextSize(10f * density);
                    final String text = value.toHexString();
                    c.drawText(text, clippedStart + 4f * density, yMid + 3.5f * density, paint);
                }
            } else {
                final Value.Signal bit = value.get(0);
                final int color = switch (bit) {
                    case TRUE -> COLOR_ONE;
                    case FALSE -> COLOR_ZERO;
                    case UNKNOWN -> COLOR_X;
                    case ERROR -> COLOR_E;
                };
                final float level = levelY(1, value, yTop, yBottom, yMid);
                paint.setColor(color);
                if (hasPrevious && Math.abs(level - previousY) > 0.5f && x1 >= leftWidth) {
                    c.drawLine(x1, previousY, x1, level, paint);
                }
                c.drawLine(clippedStart, level, clippedEnd, level, paint);
            }
        }

        private void drawLabelLayer(Canvas c, float leftWidth, int width, int height,
                List<Signal> signalList) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(COLOR_PANEL);
            c.drawRect(0f, 0f, leftWidth, height, paint);
            c.save();
            c.clipRect(0f, headerHeight, leftWidth, height);
            for (int i = 0; i < signalList.size(); i++) {
                final Signal signal = signalList.get(i);
                final float top = headerHeight + i * rowHeight - scrollY;
                final float bottom = top + rowHeight;
                if (bottom < headerHeight || top > height) {
                    continue;
                }
                if ((i & 1) == 1) {
                    paint.setColor(COLOR_ROW);
                    c.drawRect(0f, top, leftWidth, bottom, paint);
                }
                labelPaint.setColor(signal.input ? COLOR_BUS : COLOR_TEXT);
                labelPaint.setTextSize(12f * density);
                final String name = signal.name + (signal.width > 1
                        ? " [" + signal.width + "]" : "");
                final float maxTextWidth = leftWidth - 8f * density;
                String shown = name;
                if (labelPaint.measureText(shown) > maxTextWidth) {
                    while (shown.length() > 1
                            && labelPaint.measureText(shown + "…") > maxTextWidth) {
                        shown = shown.substring(0, shown.length() - 1);
                    }
                    shown = shown + "…";
                }
                final float baseline = top + rowHeight / 2f + 4f * density;
                c.drawText(shown, 6f * density, baseline, labelPaint);
            }
            c.restore();
            paint.setColor(COLOR_GRID);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1f);
            c.drawLine(leftWidth, 0f, leftWidth, height, paint);
            for (int i = 0; i <= signalList.size(); i++) {
                final float y = headerHeight + i * rowHeight - scrollY;
                if (y >= headerHeight && y <= height) {
                    c.drawLine(leftWidth, y, width, y, paint);
                }
            }
            c.drawLine(leftWidth, 0f, width, 0f, paint);
        }
    }
}
