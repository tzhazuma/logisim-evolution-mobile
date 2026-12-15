package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PathMeasure;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.Toast;

/** Touch editor and renderer for a {@link Circuit}. */
public class CircuitView extends View {

    public enum Mode {
        SELECT, WIRE, DELETE
    }

    public interface Listener {
        void onCircuitUpdated(Circuit circuit, CircuitSimulator.Result result);

        void onEditingStateChanged(Mode mode, ComponentType addType);

        void onHistoryChanged(boolean canUndo, boolean canRedo);

        default void onSelectionChanged(CircuitComponent selected) {
        }

        default void onClipboardChanged(boolean hasClipboard) {
        }

        /** Called after any mutation (edit, undo, redo, input toggle) that changes the circuit. */
        default void onCircuitEdited(Circuit circuit) {
        }
    }

    private static final int COLOR_BG = 0xFF0F172A;
    private static final int COLOR_GRID = 0xFF1B2740;
    private static final int COLOR_GATE_FILL = 0xFF1E293B;
    private static final int COLOR_GATE_STROKE = 0xFF94A3B8;
    private static final int COLOR_ACCENT = 0xFF38BDF8;
    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_TEXT_DIM = 0xFF94A3B8;
    private static final int COLOR_INPUT_ON_FILL = 0xFF14532D;
    private static final int COLOR_INPUT_ON_STROKE = 0xFF4ADE80;
    private static final int COLOR_INPUT_OFF_FILL = 0xFF1E293B;
    private static final int COLOR_INPUT_OFF_STROKE = 0xFF64748B;
    private static final int COLOR_SIGNAL_ONE = 0xFF22C55E;
    private static final int COLOR_SIGNAL_ZERO = 0xFF64748B;
    private static final int COLOR_SIGNAL_X = 0xFFF59E0B;
    private static final int COLOR_SIGNAL_E = 0xFFEF4444;
    private static final int COLOR_LIGHT_BG = 0xFFF1F5F9;
    private static final int COLOR_LIGHT_GRID = 0xFFCBD5E1;
    private static final int COLOR_LIGHT_SURFACE = 0xFFFFFFFF;
    private static final int COLOR_LIGHT_TEXT = 0xFF0F172A;
    private static final int COLOR_LIGHT_TEXT_DIM = 0xFF475569;

    private static final float MIN_SCALE = 0.3f;
    private static final float MAX_SCALE = 3.0f;
    private static final float HIT_PADDING = 10f;
    private static final float WIRE_HIT_DISTANCE = 16f;

    private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint wirePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint valuePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint dotPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

    private final ScaleGestureDetector scaleDetector;
    private final float touchSlop;

    private Circuit circuit;
    private CircuitSimulator.Result simulation;
    private Listener listener;
    private final CircuitHistory history = new CircuitHistory(CircuitHistory.DEFAULT_LIMIT);

    private Mode mode = Mode.SELECT;
    private ComponentType addType;

    private float scale = 1f;
    private float offsetX;
    private float offsetY;
    private boolean needsFit = true;

    private CircuitComponent selected;
    private CircuitComponent clipboard;
    private CircuitComponent wireSource;
    private CircuitComponent dragging;
    private Circuit dragSnapshot;
    private String dragComponentId;
    private float dragOffsetX;
    private float dragOffsetY;

    private float downX;
    private float downY;
    private float lastX;
    private float lastY;
    private float lastFocusX;
    private float lastFocusY;
    private boolean moved;
    private boolean multiTouch;
    private float previewX;
    private float previewY;
    private boolean lightTheme;
    private boolean showPinValues = true;
    private boolean showWireValues = true;
    private boolean showGrid = true;

    /**
     * Applies preference-driven rendering options. CircuitView has no wire voltage
     * labels; the wire flag is kept for parity with other renderers.
     */
    public void setRenderPreferences(boolean light, boolean showPinValues,
            boolean showWireValues) {
        this.lightTheme = light;
        this.showPinValues = showPinValues;
        this.showWireValues = showWireValues;
        setBackgroundColor(light ? COLOR_LIGHT_BG : COLOR_BG);
        gridPaint.setColor(light ? COLOR_LIGHT_GRID : COLOR_GRID);
        textPaint.setColor(light ? COLOR_LIGHT_TEXT : COLOR_TEXT);
        valuePaint.setColor(light ? COLOR_LIGHT_TEXT : COLOR_TEXT);
        invalidate();
    }

    /**
     * Applies grid visibility preference. The legacy canvas keeps its fixed 40-unit
     * visual grid and has no drag snapping, so snap/size values are accepted for
     * parity with the .circ canvas.
     */
    public void setCanvasPreferences(boolean showGrid, boolean snapToGrid, int gridSize) {
        this.showGrid = showGrid;
        invalidate();
    }

    public CircuitView(Context context) {
        this(context, null);
    }

    public CircuitView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public CircuitView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        setBackgroundColor(COLOR_BG);
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();

        fillPaint.setStyle(Paint.Style.FILL);
        strokePaint.setStyle(Paint.Style.STROKE);
        strokePaint.setStrokeWidth(2f);
        strokePaint.setStrokeJoin(Paint.Join.ROUND);
        strokePaint.setStrokeCap(Paint.Cap.ROUND);

        wirePaint.setStyle(Paint.Style.STROKE);
        wirePaint.setStrokeWidth(3f);
        wirePaint.setStrokeCap(Paint.Cap.ROUND);

        gridPaint.setStyle(Paint.Style.STROKE);
        gridPaint.setStrokeWidth(1f);
        gridPaint.setColor(COLOR_GRID);

        textPaint.setColor(COLOR_TEXT);
        textPaint.setTypeface(Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL));

        valuePaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        valuePaint.setColor(COLOR_TEXT);

        dotPaint.setStyle(Paint.Style.FILL);

        scaleDetector = new ScaleGestureDetector(context,
                new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                    @Override
                    public boolean onScale(ScaleGestureDetector detector) {
                        float factor = detector.getScaleFactor();
                        float newScale = clamp(scale * factor, MIN_SCALE, MAX_SCALE);
                        factor = newScale / scale;
                        float focusX = detector.getFocusX();
                        float focusY = detector.getFocusY();
                        offsetX = focusX - (focusX - offsetX) * factor;
                        offsetY = focusY - (focusY - offsetY) * factor;
                        scale = newScale;
                        invalidate();
                        return true;
                    }
                });
    }

    public void setListener(Listener listener) {
        this.listener = listener;
    }

    public void setCircuit(Circuit circuit) {
        history.clear();
        installCircuit(circuit, true);
        notifyHistoryChanged();
    }

    /** Replaces the circuit as a single undoable edit (clear/reset). */
    public void applyEdit(Circuit newCircuit) {
        if (circuit != null) {
            history.record(circuit);
        }
        installCircuit(newCircuit, true);
        notifyHistoryChanged();
        notifyCircuitEdited();
    }

    private void installCircuit(Circuit newCircuit, boolean fit) {
        this.circuit = newCircuit;
        this.selected = null;
        notifySelectionChanged();
        this.wireSource = null;
        this.dragging = null;
        clearDragSnapshot();
        this.needsFit = fit;
        if (fit && getWidth() > 0 && getHeight() > 0) {
            fitToContent();
            needsFit = false;
        }
        recompute();
    }

    public Circuit getCircuit() {
        return circuit;
    }

    public boolean canUndo() {
        return history.canUndo();
    }

    public boolean canRedo() {
        return history.canRedo();
    }

    public boolean undo() {
        if (circuit == null) {
            return false;
        }
        Circuit previous = history.undo(circuit);
        if (previous == null) {
            return false;
        }
        restoreCircuit(previous);
        return true;
    }

    public boolean redo() {
        if (circuit == null) {
            return false;
        }
        Circuit next = history.redo(circuit);
        if (next == null) {
            return false;
        }
        restoreCircuit(next);
        return true;
    }

    private void restoreCircuit(Circuit restored) {
        String selectedId = selected == null ? null : selected.id;
        String wireSourceId = wireSource == null ? null : wireSource.id;
        circuit = restored;
        dragging = null;
        clearDragSnapshot();
        selected = restored.findComponent(selectedId);
        wireSource = restored.findComponent(wireSourceId);
        notifySelectionChanged();
        recompute();
        notifyHistoryChanged();
        notifyCircuitEdited();
    }

    private void notifyCircuitEdited() {
        if (listener != null && circuit != null) {
            listener.onCircuitEdited(circuit);
        }
    }

    private void recordEdit(Circuit snapshot) {
        history.record(snapshot);
        notifyHistoryChanged();
    }

    private void notifyHistoryChanged() {
        if (listener != null) {
            listener.onHistoryChanged(history.canUndo(), history.canRedo());
        }
    }

    private void clearDragSnapshot() {
        dragSnapshot = null;
        dragComponentId = null;
    }

    private void restoreDragPosition() {
        if (dragSnapshot != null && dragComponentId != null && circuit != null) {
            CircuitComponent original = dragSnapshot.findComponent(dragComponentId);
            CircuitComponent current = circuit.findComponent(dragComponentId);
            if (original != null && current != null) {
                current.x = original.x;
                current.y = original.y;
            }
        }
        clearDragSnapshot();
    }

    private boolean dragPositionChanged() {
        if (dragSnapshot == null || dragComponentId == null || circuit == null) {
            return false;
        }
        CircuitComponent original = dragSnapshot.findComponent(dragComponentId);
        CircuitComponent current = circuit.findComponent(dragComponentId);
        return original != null && current != null
                && (Double.compare(original.x, current.x) != 0
                || Double.compare(original.y, current.y) != 0);
    }

    public CircuitComponent getSelectedComponent() {
        return selected;
    }

    /** Selects the component with {@code id}; null or unknown id clears the selection. */
    public boolean selectComponent(String id) {
        CircuitComponent next = circuit == null || id == null ? null : circuit.findComponent(id);
        setSelected(next);
        invalidate();
        return next != null;
    }

    /**
     * Changes the label of the selected component as one undoable edit.
     * The label is trimmed; an empty result clears the custom label so the
     * component falls back to its type display name.
     * Returns false when there is no selection or the label is unchanged.
     */
    public boolean updateSelectedLabel(String label) {
        if (circuit == null || selected == null) {
            return false;
        }
        String normalized = label == null ? "" : label.trim();
        String current = selected.label == null ? "" : selected.label;
        if (normalized.equals(current)) {
            return false;
        }
        recordEdit(circuit);
        selected.label = normalized;
        recompute();
        notifySelectionChanged();
        notifyEditingState();
        notifyCircuitEdited();
        invalidate();
        return true;
    }

    /** Copies the selected component into the in-app clipboard; not an undoable edit. */
    public boolean copySelected() {
        if (selected == null) {
            return false;
        }
        clipboard = snapshotOf(selected);
        notifyClipboardChanged();
        return true;
    }

    public boolean hasClipboard() {
        return clipboard != null;
    }

    private CircuitComponent snapshotOf(CircuitComponent source) {
        CircuitComponent copy = new CircuitComponent(
                source.id, source.type, source.label, source.x, source.y);
        copy.value = source.value;
        return copy;
    }

    /**
     * Pastes the clipboard as a new component with a fresh id and a small offset.
     * Connections of the copied component are not copied. One undoable edit.
     */
    public boolean pasteClipboard() {
        if (circuit == null || clipboard == null) {
            return false;
        }
        CircuitComponent pasted = insertCopy(clipboard, 24.0);
        return pasted != null;
    }

    /** Creates an independent copy of the selected component near it. One undoable edit. */
    public boolean duplicateSelected() {
        if (circuit == null || selected == null) {
            return false;
        }
        return insertCopy(selected, 24.0) != null;
    }

    private CircuitComponent insertCopy(CircuitComponent source, double offset) {
        double x = source.x + offset;
        double y = source.y + offset;
        while (positionOccupied(x, y)) {
            x += offset;
            y += offset;
        }
        recordEdit(circuit);
        CircuitComponent copy = new CircuitComponent(
                circuit.newId(), source.type, source.label, x, y);
        copy.value = source.value;
        circuit.addComponent(copy);
        setSelected(copy);
        recompute();
        notifyEditingState();
        notifyCircuitEdited();
        invalidate();
        return copy;
    }

    private boolean positionOccupied(double x, double y) {
        for (CircuitComponent component : circuit.components) {
            if (Math.abs(component.x - x) < 0.5 && Math.abs(component.y - y) < 0.5) {
                return true;
            }
        }
        return false;
    }

    private void setSelected(CircuitComponent next) {
        boolean changed = selected != next
                && (selected == null || next == null || !selected.id.equals(next.id));
        selected = next;
        if (changed) {
            notifySelectionChanged();
        }
    }

    private void notifySelectionChanged() {
        if (listener != null) {
            listener.onSelectionChanged(selected);
        }
    }

    private void notifyClipboardChanged() {
        if (listener != null) {
            listener.onClipboardChanged(clipboard != null);
        }
    }

    public Mode getMode() {
        return mode;
    }

    public ComponentType getAddType() {
        return addType;
    }

    public void setMode(Mode mode) {
        this.mode = mode;
        this.addType = null;
        this.wireSource = null;
        this.dragging = null;
        notifyEditingState();
        invalidate();
    }

    public void setAddType(ComponentType type) {
        this.addType = type;
        this.mode = Mode.SELECT;
        this.wireSource = null;
        this.dragging = null;
        notifyEditingState();
        invalidate();
    }

    public void fitToContent() {
        if (circuit == null || circuit.components.isEmpty()
                || getWidth() == 0 || getHeight() == 0) {
            scale = 1f;
            offsetX = getWidth() / 2f;
            offsetY = getHeight() / 2f;
            invalidate();
            return;
        }
        float minX = Float.MAX_VALUE;
        float minY = Float.MAX_VALUE;
        float maxX = -Float.MAX_VALUE;
        float maxY = -Float.MAX_VALUE;
        for (CircuitComponent component : circuit.components) {
            minX = Math.min(minX, (float) component.x);
            minY = Math.min(minY, (float) component.y);
            maxX = Math.max(maxX, (float) component.x + component.width());
            maxY = Math.max(maxY, (float) component.y + component.height());
        }
        float contentWidth = Math.max(240f, maxX - minX + 160f);
        float contentHeight = Math.max(180f, maxY - minY + 160f);
        scale = clamp(Math.min(getWidth() / contentWidth, getHeight() / contentHeight),
                MIN_SCALE, 1.6f);
        offsetX = getWidth() / 2f - (minX + maxX) / 2f * scale;
        offsetY = getHeight() / 2f - (minY + maxY) / 2f * scale;
        invalidate();
    }

    private void recompute() {
        if (circuit == null) {
            return;
        }
        simulation = LegacySimulationBridge.simulate(circuit);
        if (listener != null) {
            listener.onCircuitUpdated(circuit, simulation);
        }
        invalidate();
    }

    private void notifyEditingState() {
        if (listener != null) {
            listener.onEditingStateChanged(mode, addType);
        }
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        super.onSizeChanged(width, height, oldWidth, oldHeight);
        if (needsFit && circuit != null) {
            fitToContent();
            needsFit = false;
        }
    }

    // ---------------------------------------------------------------- drawing

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (circuit == null) {
            return;
        }
        canvas.drawColor(lightTheme ? COLOR_LIGHT_BG : COLOR_BG);
        drawGrid(canvas);

        canvas.save();
        canvas.translate(offsetX, offsetY);
        canvas.scale(scale, scale);

        drawConnections(canvas);
        drawPreviewWire(canvas);
        for (CircuitComponent component : circuit.components) {
            drawComponent(canvas, component);
        }
        canvas.restore();
    }

    private void drawGrid(Canvas canvas) {
        if (!showGrid) {
            return;
        }
        float step = 40f * scale;
        if (step < 16f) {
            step *= 2f;
        }
        if (step < 10f) {
            return;
        }
        float startX = offsetX % step;
        if (startX < 0) {
            startX += step;
        }
        float startY = offsetY % step;
        if (startY < 0) {
            startY += step;
        }
        for (float x = startX; x < getWidth(); x += step) {
            canvas.drawLine(x, 0, x, getHeight(), gridPaint);
        }
        for (float y = startY; y < getHeight(); y += step) {
            canvas.drawLine(0, y, getWidth(), y, gridPaint);
        }
    }

    private void drawConnections(Canvas canvas) {
        if (simulation == null) {
            return;
        }
        for (Connection connection : circuit.connections) {
            CircuitComponent from = circuit.findComponent(connection.from);
            CircuitComponent to = circuit.findComponent(connection.to);
            if (from == null || to == null) {
                continue;
            }
            LogicValue value = simulation.valueOf(connection.from);
            int color = colorFor(value);
            Path path = wirePath(
                    from.outputPortX(), from.outputPortY(),
                    to.inputPortX(), to.inputPortY(connection.input));
            wirePaint.setColor(color);
            wirePaint.setStrokeWidth(3f);
            wirePaint.setPathEffect(null);
            canvas.drawPath(path, wirePaint);

            dotPaint.setColor(color);
            canvas.drawCircle(from.outputPortX(), from.outputPortY(), 3.5f, dotPaint);
            canvas.drawCircle(to.inputPortX(), to.inputPortY(connection.input), 3.5f, dotPaint);
        }
    }

    private void drawPreviewWire(Canvas canvas) {
        if (wireSource == null) {
            return;
        }
        Path path = wirePath(
                wireSource.outputPortX(), wireSource.outputPortY(), previewX, previewY);
        wirePaint.setColor(COLOR_ACCENT);
        wirePaint.setStrokeWidth(2.5f);
        wirePaint.setPathEffect(new DashPathEffect(new float[]{9f, 7f}, 0f));
        canvas.drawPath(path, wirePaint);
        wirePaint.setPathEffect(null);
    }

    private Path wirePath(float x1, float y1, float x2, float y2) {
        float handle = Math.max(60f, Math.abs(x2 - x1) * 0.45f);
        Path path = new Path();
        path.moveTo(x1, y1);
        path.cubicTo(x1 + handle, y1, x2 - handle, y2, x2, y2);
        return path;
    }

    private void drawComponent(Canvas canvas, CircuitComponent component) {
        float x = (float) component.x;
        float y = (float) component.y;
        float width = component.width();
        float height = component.height();
        boolean highlighted = component == selected || component == wireSource;
        int outline = highlighted ? COLOR_ACCENT : COLOR_GATE_STROKE;

        if (component.type == ComponentType.INPUT) {
            drawInput(canvas, component, x, y, width, height, highlighted);
            return;
        }
        if (component.type == ComponentType.OUTPUT) {
            drawOutput(canvas, component, x, y, width, height, highlighted);
            return;
        }

        boolean bubble = component.type == ComponentType.NAND
                || component.type == ComponentType.NOR
                || component.type == ComponentType.NOT;
        float bodyWidth = bubble ? width - 16f : width;

        Path body = gateBody(component.type, x, y, bodyWidth, height);
        fillPaint.setColor(lightTheme ? COLOR_LIGHT_SURFACE : COLOR_GATE_FILL);
        canvas.drawPath(body, fillPaint);
        strokePaint.setColor(outline);
        strokePaint.setStrokeWidth(highlighted ? 3f : 2f);
        canvas.drawPath(body, strokePaint);

        if (component.type == ComponentType.XOR) {
            Path back = new Path();
            back.moveTo(x + 3f, y);
            back.quadTo(x + bodyWidth * 0.25f, y + height / 2f, x + 3f, y + height);
            canvas.drawPath(back, strokePaint);
        }

        if (bubble) {
            float radius = component.type == ComponentType.NOT ? 7f : 6.5f;
            float cx = x + width - radius - 1f;
            float cy = y + height / 2f;
            fillPaint.setColor(lightTheme ? COLOR_LIGHT_BG : COLOR_BG);
            canvas.drawCircle(cx, cy, radius, fillPaint);
            canvas.drawCircle(cx, cy, radius, strokePaint);
        }

        textPaint.setTextAlign(Paint.Align.CENTER);
        textPaint.setTextSize(14f);
        textPaint.setColor(lightTheme ? COLOR_LIGHT_TEXT : COLOR_TEXT);
        textPaint.setTypeface(Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL));
        float textCx = x + bodyWidth / 2f - (bubble ? 2f : 0f);
        canvas.drawText(component.type.displayName(), textCx,
                y + height / 2f + 5f, textPaint);

        if (component.label != null && !component.label.isEmpty()) {
            textPaint.setTextSize(12f);
            textPaint.setColor(lightTheme ? COLOR_LIGHT_TEXT_DIM : COLOR_TEXT_DIM);
            canvas.drawText(component.label, x + width / 2f, y - 8f, textPaint);
        }

        dotPaint.setColor(lightTheme ? COLOR_LIGHT_TEXT_DIM : COLOR_TEXT_DIM);
        for (int i = 0; i < component.type.inputCount(); i++) {
            canvas.drawCircle(component.inputPortX(), component.inputPortY(i), 3.5f, dotPaint);
        }
        canvas.drawCircle(component.outputPortX(), component.outputPortY(), 3.5f, dotPaint);
    }

    private Path gateBody(ComponentType type, float x, float y, float width, float height) {
        Path path = new Path();
        if (type == ComponentType.AND || type == ComponentType.NAND) {
            float neck = x + width - height / 2f;
            path.moveTo(x, y);
            path.lineTo(neck, y);
            path.arcTo(new RectF(neck - height / 2f, y,
                    neck + height / 2f, y + height), -90f, 180f, false);
            path.lineTo(x, y + height);
            path.close();
        } else if (type == ComponentType.OR || type == ComponentType.NOR
                || type == ComponentType.XOR) {
            path.moveTo(x + 10f, y);
            path.quadTo(x + width * 0.55f, y + height * 0.08f,
                    x + width, y + height / 2f);
            path.quadTo(x + width * 0.55f, y + height * 0.92f,
                    x + 10f, y + height);
            path.quadTo(x + width * 0.30f, y + height / 2f, x + 10f, y);
            path.close();
        } else {
            path.moveTo(x + 10f, y);
            path.lineTo(x + width, y + height / 2f);
            path.lineTo(x + 10f, y + height);
            path.close();
        }
        return path;
    }

    private void drawInput(Canvas canvas, CircuitComponent component, float x, float y,
                           float width, float height, boolean highlighted) {
        boolean on = component.value;
        fillPaint.setColor(on ? COLOR_INPUT_ON_FILL
                : (lightTheme ? COLOR_LIGHT_SURFACE : COLOR_INPUT_OFF_FILL));
        strokePaint.setColor(highlighted ? COLOR_ACCENT
                : (on ? COLOR_INPUT_ON_STROKE : COLOR_INPUT_OFF_STROKE));
        strokePaint.setStrokeWidth(highlighted ? 3f : 2f);
        RectF bounds = new RectF(x, y, x + width, y + height);
        canvas.drawRoundRect(bounds, 9f, 9f, fillPaint);
        canvas.drawRoundRect(bounds, 9f, 9f, strokePaint);

        textPaint.setTextAlign(Paint.Align.LEFT);
        textPaint.setTypeface(Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL));
        textPaint.setTextSize(14f);
        textPaint.setColor(on ? (lightTheme ? 0xFF166534 : 0xFFDCFCE7)
                : (lightTheme ? COLOR_LIGHT_TEXT : COLOR_TEXT));
        String label = component.displayName();
        canvas.drawText(label, x + 10f, y + height / 2f + 5f, textPaint);

        if (showPinValues) {
            valuePaint.setTextAlign(Paint.Align.RIGHT);
            valuePaint.setTextSize(20f);
            valuePaint.setColor(on ? COLOR_SIGNAL_ONE : COLOR_SIGNAL_ZERO);
            canvas.drawText(on ? "1" : "0", x + width - 10f, y + height / 2f + 7f, valuePaint);
        }

        dotPaint.setColor(on ? COLOR_SIGNAL_ONE : COLOR_SIGNAL_ZERO);
        canvas.drawCircle(component.outputPortX(), component.outputPortY(), 3.5f, dotPaint);
    }

    private void drawOutput(Canvas canvas, CircuitComponent component, float x, float y,
                            float width, float height, boolean highlighted) {
        LogicValue value = simulation == null
                ? LogicValue.UNKNOWN : simulation.valueOf(component.id);
        fillPaint.setColor(lightTheme ? COLOR_LIGHT_SURFACE : COLOR_GATE_FILL);
        strokePaint.setColor(highlighted ? COLOR_ACCENT : COLOR_INPUT_OFF_STROKE);
        strokePaint.setStrokeWidth(highlighted ? 3f : 2f);
        RectF bounds = new RectF(x, y, x + width, y + height);
        canvas.drawRoundRect(bounds, 9f, 9f, fillPaint);
        canvas.drawRoundRect(bounds, 9f, 9f, strokePaint);

        if (showPinValues) {
            valuePaint.setTextAlign(Paint.Align.CENTER);
            valuePaint.setTextSize(20f);
            valuePaint.setColor(colorFor(value));
            canvas.drawText(value.symbol(), x + width / 2f, y + height / 2f + 7f, valuePaint);
        }

        textPaint.setTextAlign(Paint.Align.CENTER);
        textPaint.setTypeface(Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL));
        textPaint.setTextSize(12f);
        textPaint.setColor(lightTheme ? COLOR_LIGHT_TEXT_DIM : COLOR_TEXT_DIM);
        canvas.drawText(component.displayName(), x + width / 2f, y + height + 16f, textPaint);

        dotPaint.setColor(colorFor(value));
        canvas.drawCircle(component.inputPortX(), component.inputPortY(0), 3.5f, dotPaint);
    }

    private int colorFor(LogicValue value) {
        switch (value) {
            case ONE:
                return COLOR_SIGNAL_ONE;
            case ZERO:
                return COLOR_SIGNAL_ZERO;
            case ERROR:
                return COLOR_SIGNAL_E;
            default:
                return COLOR_SIGNAL_X;
        }
    }

    // ----------------------------------------------------------------- input

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        scaleDetector.onTouchEvent(event);
        float x = event.getX();
        float y = event.getY();

        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                downX = x;
                downY = y;
                lastX = x;
                lastY = y;
                previewX = toWorldX(x);
                previewY = toWorldY(y);
                moved = false;
                multiTouch = false;
                dragging = null;
                clearDragSnapshot();
                if (mode == Mode.SELECT && addType == null && circuit != null) {
                    CircuitComponent hit = hitComponent(previewX, previewY);
                    if (hit != null) {
                        dragging = hit;
                        dragSnapshot = circuit.copy();
                        dragComponentId = hit.id;
                        dragOffsetX = (float) hit.x - previewX;
                        dragOffsetY = (float) hit.y - previewY;
                    }
                }
                return true;

            case MotionEvent.ACTION_POINTER_DOWN:
                if (dragging != null) {
                    restoreDragPosition();
                    invalidate();
                }
                dragging = null;
                multiTouch = true;
                moved = true;
                lastFocusX = focusX(event);
                lastFocusY = focusY(event);
                return true;

            case MotionEvent.ACTION_MOVE:
                previewX = toWorldX(x);
                previewY = toWorldY(y);
                if (event.getPointerCount() >= 2) {
                    float fx = focusX(event);
                    float fy = focusY(event);
                    offsetX += fx - lastFocusX;
                    offsetY += fy - lastFocusY;
                    lastFocusX = fx;
                    lastFocusY = fy;
                    moved = true;
                    invalidate();
                    return true;
                }
                if (Math.hypot(x - downX, y - downY) > touchSlop) {
                    moved = true;
                }
                if (dragging != null && moved) {
                    dragging.x = previewX + dragOffsetX;
                    dragging.y = previewY + dragOffsetY;
                    invalidate();
                } else if (moved) {
                    offsetX += x - lastX;
                    offsetY += y - lastY;
                    invalidate();
                }
                lastX = x;
                lastY = y;
                return true;

            case MotionEvent.ACTION_POINTER_UP:
                dragging = null;
                clearDragSnapshot();
                multiTouch = false;
                moved = true;
                return true;

            case MotionEvent.ACTION_UP:
                if (!moved && !multiTouch) {
                    dragging = null;
                    clearDragSnapshot();
                    handleTap(x, y);
                } else {
                    if (dragging != null && dragSnapshot != null && dragPositionChanged()) {
                        recordEdit(dragSnapshot);
                        notifyCircuitEdited();
                    }
                    clearDragSnapshot();
                    dragging = null;
                }
                multiTouch = false;
                return true;

            case MotionEvent.ACTION_CANCEL:
                if (dragging != null) {
                    restoreDragPosition();
                    invalidate();
                }
                dragging = null;
                multiTouch = false;
                return true;

            default:
                return true;
        }
    }

    private float focusX(MotionEvent event) {
        return (event.getX(0) + event.getX(1)) / 2f;
    }

    private float focusY(MotionEvent event) {
        return (event.getY(0) + event.getY(1)) / 2f;
    }

    private void handleTap(float screenX, float screenY) {
        if (circuit == null) {
            return;
        }
        float x = toWorldX(screenX);
        float y = toWorldY(screenY);

        if (addType != null) {
            CircuitComponent component = new CircuitComponent(
                    circuit.newId(), addType, "", 0, 0);
            component.x = x - component.width() / 2f;
            component.y = y - component.height() / 2f;
            if (addType == ComponentType.INPUT) {
                component.value = false;
            }
            recordEdit(circuit);
            circuit.addComponent(component);
            setSelected(component);
            recompute();
            notifyEditingState();
            notifyCircuitEdited();
            invalidate();
            return;
        }

        if (mode == Mode.WIRE) {
            handleWireTap(x, y);
            return;
        }

        if (mode == Mode.DELETE) {
            handleDeleteTap(x, y);
            return;
        }

        CircuitComponent hit = hitComponent(x, y);
        if (hit == null) {
            setSelected(null);
            invalidate();
            return;
        }
        setSelected(hit);
        if (hit.type == ComponentType.INPUT) {
            hit.value = !hit.value;
            recompute();
            notifyCircuitEdited();
        } else {
            invalidate();
        }
        notifyEditingState();
    }

    private void handleWireTap(float x, float y) {
        CircuitComponent hit = hitComponent(x, y);
        if (hit == null) {
            if (wireSource != null) {
                wireSource = null;
                toast(getContext().getString(R.string.toast_cancel_wire));
            }
            setSelected(null);
            notifyEditingState();
            invalidate();
            return;
        }

        if (wireSource == null) {
            wireSource = hit;
            setSelected(hit);
            previewX = x;
            previewY = y;
            toast(getContext().getString(R.string.toast_wire_source, hit.displayName()));
            notifyEditingState();
            invalidate();
            return;
        }

        if (hit.id.equals(wireSource.id)) {
            wireSource = null;
            setSelected(null);
            toast(getContext().getString(R.string.toast_cancel_wire));
            notifyEditingState();
            invalidate();
            return;
        }

        if (hit.type.inputCount() == 0) {
            toast(getContext().getString(R.string.toast_input_no_input));
            return;
        }

        int port = nearestInputPort(hit, x, y);
        if (circuit.findConnection(wireSource.id, hit.id, port) != null) {
            toast(getContext().getString(R.string.toast_duplicate_wire));
            wireSource = null;
            notifyEditingState();
            invalidate();
            return;
        }

        int existingDrivers = circuit.connectionCountTo(hit.id, port);
        recordEdit(circuit);
        circuit.connections.add(new Connection(wireSource.id, hit.id, port));
        wireSource = null;
        setSelected(hit);
        recompute();
        toast(getContext().getString(existingDrivers > 0
                ? R.string.toast_port_busy : R.string.toast_wire_created));
        notifyEditingState();
        notifyCircuitEdited();
        invalidate();
    }

    private void handleDeleteTap(float x, float y) {
        CircuitComponent hit = hitComponent(x, y);
        if (hit != null) {
            recordEdit(circuit);
            circuit.removeComponent(hit.id);
            if (selected == hit) {
                setSelected(null);
            }
            if (wireSource == hit) {
                wireSource = null;
            }
            recompute();
            notifyEditingState();
            notifyCircuitEdited();
            invalidate();
            return;
        }
        int connectionIndex = hitConnection(x, y);
        if (connectionIndex >= 0) {
            recordEdit(circuit);
            circuit.removeConnectionAt(connectionIndex);
            recompute();
            notifyEditingState();
            notifyCircuitEdited();
            invalidate();
        }
    }

    private int nearestInputPort(CircuitComponent component, float x, float y) {
        int count = component.type.inputCount();
        if (count <= 0) {
            return -1;
        }
        int best = 0;
        float bestDistance = Float.MAX_VALUE;
        for (int i = 0; i < count; i++) {
            float dx = component.inputPortX() - x;
            float dy = component.inputPortY(i) - y;
            float distance = dx * dx + dy * dy;
            if (distance < bestDistance) {
                bestDistance = distance;
                best = i;
            }
        }
        return best;
    }

    private CircuitComponent hitComponent(float x, float y) {
        for (int i = circuit.components.size() - 1; i >= 0; i--) {
            CircuitComponent component = circuit.components.get(i);
            if (x >= component.x - HIT_PADDING
                    && x <= component.x + component.width() + HIT_PADDING
                    && y >= component.y - HIT_PADDING
                    && y <= component.y + component.height() + HIT_PADDING) {
                return component;
            }
        }
        return null;
    }

    private int hitConnection(float x, float y) {
        for (int i = circuit.connections.size() - 1; i >= 0; i--) {
            Connection connection = circuit.connections.get(i);
            CircuitComponent from = circuit.findComponent(connection.from);
            CircuitComponent to = circuit.findComponent(connection.to);
            if (from == null || to == null) {
                continue;
            }
            Path path = wirePath(
                    from.outputPortX(), from.outputPortY(),
                    to.inputPortX(), to.inputPortY(connection.input));
            PathMeasure measure = new PathMeasure(path, false);
            float length = measure.getLength();
            float[] position = new float[2];
            for (float distance = 0f; distance <= length; distance += 8f) {
                measure.getPosTan(distance, position, null);
                float dx = position[0] - x;
                float dy = position[1] - y;
                if (dx * dx + dy * dy <= WIRE_HIT_DISTANCE * WIRE_HIT_DISTANCE) {
                    return i;
                }
            }
        }
        return -1;
    }

    private float toWorldX(float screenX) {
        return (screenX - offsetX) / scale;
    }

    private float toWorldY(float screenY) {
        return (screenY - offsetY) / scale;
    }

    private void toast(String message) {
        Toast.makeText(getContext(), message, Toast.LENGTH_SHORT).show();
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }
}
