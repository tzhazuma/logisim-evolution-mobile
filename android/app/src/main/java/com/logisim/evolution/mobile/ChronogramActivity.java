package com.logisim.evolution.mobile;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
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
import java.util.List;
import java.util.Map;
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
    private Button startButton;
    private ChronogramView canvas;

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
        startButton = findViewById(R.id.btn_chrono_start);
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
                updateStartButton();
                updateStatus();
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
                canvas.invalidate();
            });
        });
    }

    private void exportCsv() {
        if (!loaded) {
            Toast.makeText(this, "请先载入电路", Toast.LENGTH_SHORT).show();
            return;
        }
        Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/csv")
                .putExtra(Intent.EXTRA_TITLE, (projectLabel.isEmpty() ? "chronogram" : projectLabel)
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
            csv = trace.toCsv();
        }
        io.execute(() -> {
            try {
                store.writeText(uri, csv);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    Toast.makeText(this, "CSV 已导出", Toast.LENGTH_SHORT).show();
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
                    .append('/').append(SignalTrace.MAX_SAMPLES)
                    .append(" · 信号 ").append(signals.size());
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
        private boolean dragging;

        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint labelPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float density;
        private final float rowHeight;
        private final float headerHeight;
        private final float labelGap;
        private final float minPxPerTick;
        private final float maxPxPerTick;

        ChronogramView(Context context) {
            super(context);
            density = context.getResources().getDisplayMetrics().density;
            rowHeight = 36f * density;
            headerHeight = 26f * density;
            labelGap = 8f * density;
            minPxPerTick = 3f * density;
            maxPxPerTick = 96f * density;
            pxPerTick = 18f * density;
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

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN -> {
                    lastTouchX = event.getX();
                    lastTouchY = event.getY();
                    dragging = true;
                    return true;
                }
                case MotionEvent.ACTION_MOVE -> {
                    if (dragging) {
                        final float dx = event.getX() - lastTouchX;
                        final float dy = event.getY() - lastTouchY;
                        lastTouchX = event.getX();
                        lastTouchY = event.getY();
                        scrollX -= dx;
                        scrollY -= dy;
                        clampScroll();
                        invalidate();
                    }
                    return true;
                }
                case MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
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
                signalCount = signals.size();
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
            final List<Signal> signalSnapshot;
            synchronized (simLock) {
                endTick = timelineEndTickLocked();
                currentTick = tick;
                signalSnapshot = new ArrayList<>(signals);
                drawRows(c, leftWidth, width, height, endTick, signalSnapshot);
            }
            drawTimeAxis(c, leftWidth, width, height, endTick, currentTick);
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

        private void drawRows(Canvas c, float leftWidth, int width, int height, long endTick,
                List<Signal> signalList) {
            if (signalList.isEmpty()) {
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(COLOR_TEXT_DIM);
                paint.setTextSize(14f * density);
                c.drawText("没有可显示的 Pin 或探针信号", leftWidth + 16f * density,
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
