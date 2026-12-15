package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.accessibility.AccessibilityNodeInfo;

import com.logisim.evolution.mobile.core.CircAnnotations;
import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircuitAppearance;
import com.logisim.evolution.mobile.core.Value;

import java.util.HashMap;
import java.util.Map;
import java.util.Objects;

/** Native renderer and touch surface for the original .circ canvas coordinates. */
public final class CircDocumentView extends View {

    /** Editing gesture tool for the canvas. */
    public enum EditTool {
        SELECT, MULTI, WIRE
    }

    public interface Listener {
        void onInputPinTapped(CircProject.Component component);

        default void onComponentSelected(int index, CircProject.Component component) {
        }

        default void onComponentMoved(int index, int newX, int newY) {
        }

        default void onCanvasTapped(float worldX, float worldY) {
        }

        /** A tap inside multi-selection mode; {@code index} is {@code -1} for empty canvas. */
        default void onMultiSelectTapped(int index) {
        }

        /** Result of dragging a marquee box in multi-selection mode. */
        default void onBoxSelection(int[] indices) {
        }

        /** Drag of a component or of an existing multi-selection by a snapped offset. */
        default void onSelectionMoved(int[] indices, int dx, int dy) {
        }

        /** Tap-selected wire in wire mode. */
        default void onWireTapped(int index, float worldX, float worldY) {
        }

        /** Tap on empty canvas in wire mode (wire drawing and deselection). */
        default void onWireCanvasTapped(float worldX, float worldY) {
        }

        /** An endpoint of a wire was dragged to a snapped coordinate. */
        default void onWireEndpointMoved(int index, boolean moveFrom, int newX, int newY) {
        }

        /** Simulation-mode tap on a canvas component; index is the top-level circuit index. */
        default void onPokeTargetTapped(int index, CircProject.Component component) {
            if (component != null && "Pin".equals(component.name())) {
                onInputPinTapped(component);
            }
        }
    }

    private static final float MIN_SCALE = 0.2f;
    private static final float MAX_SCALE = 4f;
    private static final int MAX_EXPORT_SIDE = 2048;
    private static final int MAX_EXPORT_PIXELS = 4_000_000;
    private static final float EXPORT_PADDING = 32f;
    private static final int GRID = 10;
    private static final float CULL_MARGIN = 260f;
    private static final int[] NO_INDICES = new int[0];

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ScaleGestureDetector scaleDetector;
    private final float touchSlop;

    private CircProject.Circuit circuit;
    private final Map<Integer, Value> componentValues = new HashMap<>();
    private Listener listener;
    private float scale = 1f;
    private float offsetX;
    private float offsetY;
    private boolean needsFit = true;
    private float downX;
    private float downY;
    private float lastX;
    private float lastY;
    private boolean moved;
    private boolean multiTouch;
    private boolean editMode;
    private boolean placementMode;
    private EditTool editTool = EditTool.SELECT;
    private int[] selection = new int[0];
    private int selectedWireIndex = -1;
    private int[] diagnosticWireIndices = new int[0];
    private boolean hasPendingWireStart;
    private int pendingWireStartX;
    private int pendingWireStartY;
    private int pressedIndex = -1;
    private boolean draggingComponent;
    private boolean dragBatch;
    private int dragStartX;
    private int dragStartY;
    private int dragPreviewX;
    private int dragPreviewY;
    private int dragDx;
    private int dragDy;
    private int[] dragIndices = new int[0];
    private boolean marqueeActive;
    private float marqueeStartX;
    private float marqueeStartY;
    private float marqueeEndX;
    private float marqueeEndY;
    private int dragWireIndex = -1;
    private boolean dragWireFrom;
    private int dragWireFixedX;
    private int dragWireFixedY;
    private int dragWirePreviewX;
    private int dragWirePreviewY;
    private boolean wireEndpointDragging;
    private boolean lightTheme;
    private boolean showPinValues = true;
    private boolean showWireValues = true;
    private boolean showGrid = true;
    private boolean snapToGridEnabled = true;
    private int gridSize = GRID;
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RenderState frameState = new RenderState();
    private final RectF scratchBounds = new RectF();
    private final RectF scratchMarquee = new RectF();
    private final int[] singleDragIndex = new int[1];
    private CircProject.Circuit cachedRenderCircuit;
    private RenderCache cachedRenderCache;
    private static final Map<String, Bitmap> ANNOTATION_IMAGE_CACHE =
            java.util.Collections.synchronizedMap(new java.util.LinkedHashMap<>(8, 0.75f, true) {
                @Override
                protected boolean removeEldestEntry(Map.Entry<String, Bitmap> eldest) {
                    return size() > 16;
                }
            });
    private static final java.util.Set<String> ANNOTATION_IMAGE_FAILED =
            java.util.Collections.synchronizedSet(new java.util.HashSet<>());

    public CircDocumentView(Context context) {
        this(context, null);
    }

    public CircDocumentView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public CircDocumentView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        setFocusable(true);
        setContentDescription(context.getString(R.string.a11y_circ_document_canvas));
        text.setColor(0xffe2e8f0);
        text.setTextSize(12f);
        text.setTextAlign(Paint.Align.CENTER);
        scaleDetector = new ScaleGestureDetector(context,
                new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                    @Override
                    public boolean onScale(ScaleGestureDetector detector) {
                        float next = clamp(scale * detector.getScaleFactor(), MIN_SCALE, MAX_SCALE);
                        float factor = next / scale;
                        float focusX = detector.getFocusX();
                        float focusY = detector.getFocusY();
                        offsetX = focusX - (focusX - offsetX) * factor;
                        offsetY = focusY - (focusY - offsetY) * factor;
                        scale = next;
                        invalidate();
                        return true;
                    }
                });
    }

    public void setCircuit(CircProject.Circuit circuit) {
        this.circuit = circuit;
        componentValues.clear();
        selection = new int[0];
        selectedWireIndex = -1;
        diagnosticWireIndices = new int[0];
        hasPendingWireStart = false;
        clearDragState();
        needsFit = true;
        if (getWidth() > 0 && getHeight() > 0) {
            fitToContent();
        }
        updateAccessibilityDescription();
        invalidate();
    }

    private void updateAccessibilityDescription() {
        if (circuit == null) {
            setContentDescription(getResources().getString(R.string.a11y_circ_document_canvas));
        } else {
            setContentDescription(getResources().getString(
                    R.string.a11y_circ_document_canvas_summary,
                    circuit.components().size(), circuit.wires().size()));
        }
    }

    @Override
    public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
        super.onInitializeAccessibilityNodeInfo(info);
        info.setClassName(CircDocumentView.class.getName());
        updateAccessibilityDescription();
    }

    /**
     * Applies preference-driven rendering options: effective theme and whether pin
     * voltage/value text is shown. Wire voltage labels are not drawn by this view.
     */
    public void setRenderPreferences(boolean light, boolean showPinValues,
            boolean showWireValues) {
        this.lightTheme = light;
        this.showPinValues = showPinValues;
        this.showWireValues = showWireValues;
        text.setColor(light ? 0xff0f172a : 0xffe2e8f0);
        if (cachedRenderCache != null) {
            cachedRenderCache.invalidateLabels();
        }
        invalidate();
    }

    /** Applies canvas/editor grid and snapping preferences. */
    public void setCanvasPreferences(boolean showGrid, boolean snapToGrid, int gridSize) {
        this.showGrid = showGrid;
        this.snapToGridEnabled = snapToGrid;
        this.gridSize = (gridSize == 20 || gridSize == 10) ? gridSize : GRID;
        invalidate();
    }

    private void drawGrid(Canvas canvas) {
        if (!showGrid || gridSize <= 0 || scale <= 0f) {
            return;
        }
        float step = gridSize * scale;
        if (step < 8f) {
            return;
        }
        if (step < 16f) {
            step *= 2f;
        }
        gridPaint.setStyle(Paint.Style.STROKE);
        gridPaint.setStrokeWidth(1f);
        gridPaint.setColor(lightTheme ? 0xffcbd5e1 : 0xff1b2740);
        float startX = offsetX % step;
        if (startX < 0) {
            startX += step;
        }
        float startY = offsetY % step;
        if (startY < 0) {
            startY += step;
        }
        final int width = getWidth();
        final int height = getHeight();
        for (float x = startX; x < width; x += step) {
            canvas.drawLine(x, 0, x, height, gridPaint);
        }
        for (float y = startY; y < height; y += step) {
            canvas.drawLine(0, y, width, y, gridPaint);
        }
    }

    /** Replaces the rendered circuit while keeping pan/zoom, used after edits. */
    public void setCircuitKeepViewport(CircProject.Circuit circuit) {
        this.circuit = circuit;
        componentValues.clear();
        final int componentCount = circuit == null ? 0 : circuit.components().size();
        final java.util.ArrayList<Integer> kept = new java.util.ArrayList<>();
        for (final int index : selection) {
            if (index >= 0 && index < componentCount) {
                kept.add(index);
            }
        }
        final int[] next = new int[kept.size()];
        for (int i = 0; i < kept.size(); i++) {
            next[i] = kept.get(i);
        }
        selection = next;
        final int wireCount = circuit == null ? 0 : circuit.wires().size();
        if (selectedWireIndex < 0 || selectedWireIndex >= wireCount) {
            selectedWireIndex = -1;
        }
        clearDragState();
        needsFit = false;
        updateAccessibilityDescription();
        invalidate();
    }

    public void setListener(Listener listener) {
        this.listener = listener;
    }

    /** Current viewport centre in circuit world coordinates (for placing annotations). */
    public float[] viewportCenterWorld() {
        return new float[] {toWorldX(getWidth() / 2f), toWorldY(getHeight() / 2f)};
    }

    public void setEditMode(boolean editMode) {
        this.editMode = editMode;
        if (!editMode) {
            clearDragState();
        }
        invalidate();
    }

    public boolean isEditMode() {
        return editMode;
    }

    /** When armed, a tap anywhere reports a canvas coordinate for component placement. */
    public void setPlacementMode(boolean placementMode) {
        this.placementMode = placementMode;
        if (placementMode) {
            clearDragState();
        }
        invalidate();
    }

    public void setEditTool(EditTool tool) {
        editTool = tool == null ? EditTool.SELECT : tool;
        clearDragState();
        invalidate();
    }

    public EditTool editTool() {
        return editTool;
    }

    public void setSelection(int[] indices) {
        selection = indices == null ? new int[0] : indices.clone();
        invalidate();
    }

    public int[] selection() {
        return selection.clone();
    }

    public void setSelectedIndex(int selectedIndex) {
        selection = selectedIndex < 0 ? new int[0] : new int[] {selectedIndex};
        invalidate();
    }

    public int selectedIndex() {
        return selection.length == 1 ? selection[0] : -1;
    }

    public void setSelectedWireIndex(int index) {
        selectedWireIndex = index;
        invalidate();
    }

    public int selectedWireIndex() {
        return selectedWireIndex;
    }

    public void setDiagnosticWireIndices(int[] indices) {
        diagnosticWireIndices = indices == null ? new int[0] : indices.clone();
        invalidate();
    }

    public void setPendingWireStart(Integer x, Integer y) {
        if (x == null || y == null) {
            hasPendingWireStart = false;
        } else {
            hasPendingWireStart = true;
            pendingWireStartX = x;
            pendingWireStartY = y;
        }
        invalidate();
    }

    public void setComponentValue(int componentIndex, Value value) {
        if (value == null) {
            componentValues.remove(componentIndex);
        } else {
            componentValues.put(componentIndex, value);
        }
        invalidate();
    }

    public void fitToContent() {
        if (circuit == null || getWidth() == 0 || getHeight() == 0) {
            return;
        }
        int minX = Integer.MAX_VALUE;
        int minY = Integer.MAX_VALUE;
        int maxX = Integer.MIN_VALUE;
        int maxY = Integer.MIN_VALUE;
        for (var component : circuit.components()) {
            minX = Math.min(minX, component.x());
            minY = Math.min(minY, component.y());
            maxX = Math.max(maxX, component.x());
            maxY = Math.max(maxY, component.y());
        }
        for (var wire : circuit.wires()) {
            minX = Math.min(minX, Math.min(wire.from().x(), wire.to().x()));
            minY = Math.min(minY, Math.min(wire.from().y(), wire.to().y()));
            maxX = Math.max(maxX, Math.max(wire.from().x(), wire.to().x()));
            maxY = Math.max(maxY, Math.max(wire.from().y(), wire.to().y()));
        }
        if (minX == Integer.MAX_VALUE) {
            minX = minY = 0;
            maxX = maxY = 100;
        }
        float width = Math.max(200, maxX - minX + 120);
        float height = Math.max(160, maxY - minY + 120);
        scale = clamp(Math.min(getWidth() / width, getHeight() / height), MIN_SCALE, 1.5f);
        offsetX = getWidth() / 2f - (minX + maxX) * scale / 2f;
        offsetY = getHeight() / 2f - (minY + maxY) * scale / 2f;
        needsFit = false;
        invalidate();
    }

    @Override
    protected void onSizeChanged(int width, int height, int oldWidth, int oldHeight) {
        super.onSizeChanged(width, height, oldWidth, oldHeight);
        if (needsFit) {
            fitToContent();
        }
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        canvas.drawColor(lightTheme ? 0xfff8fafc : 0xff0f172a);
        drawGrid(canvas);
        if (circuit == null) {
            return;
        }
        ensureRenderCache();
        drawScene(canvas, circuit, componentValues, scale, offsetX, offsetY, paint, text,
                buildRenderState(), cachedRenderCache, scratchBounds);
    }

    private void ensureRenderCache() {
        if (circuit == null) {
            cachedRenderCircuit = null;
            cachedRenderCache = null;
            return;
        }
        if (cachedRenderCircuit != circuit || cachedRenderCache == null) {
            cachedRenderCache = buildRenderCache(circuit);
            cachedRenderCircuit = circuit;
        }
    }

    private RenderState buildRenderState() {
        final RenderState state = frameState;
        state.reset();
        final int width = getWidth();
        final int height = getHeight();
        if (scale > 0f && width > 0 && height > 0) {
            state.cull = true;
            state.viewLeft = -offsetX / scale;
            state.viewTop = -offsetY / scale;
            state.viewRight = (width - offsetX) / scale;
            state.viewBottom = (height - offsetY) / scale;
        }
        state.selection = selection;
        state.selectedWire = selectedWireIndex;
        state.diagnosticWires = diagnosticWireIndices;
        if (draggingComponent) {
            if (dragBatch) {
                state.dragIndices = selection;
            } else {
                singleDragIndex[0] = pressedIndex;
                state.dragIndices = singleDragIndex;
            }
            state.dragDx = dragDx;
            state.dragDy = dragDy;
        }
        if (wireEndpointDragging && dragWireIndex >= 0) {
            state.wireDragIndex = dragWireIndex;
            state.wireDragFrom = dragWireFrom;
            state.wireFixedX = dragWireFixedX;
            state.wireFixedY = dragWireFixedY;
            state.wirePreviewX = dragWirePreviewX;
            state.wirePreviewY = dragWirePreviewY;
        }
        if (marqueeActive) {
            scratchMarquee.set(Math.min(marqueeStartX, marqueeEndX),
                    Math.min(marqueeStartY, marqueeEndY),
                    Math.max(marqueeStartX, marqueeEndX),
                    Math.max(marqueeStartY, marqueeEndY));
            state.marquee = scratchMarquee;
        }
        if (hasPendingWireStart) {
            state.hasPendingWireStart = true;
            state.pendingWireStartX = pendingWireStartX;
            state.pendingWireStartY = pendingWireStartY;
        }
        state.lightTheme = lightTheme;
        state.showPinValues = showPinValues;
        state.showWireValues = showWireValues;
        return state;
    }

    /** Immutable capture of the visible circuit; safe to rasterize off the UI thread. */
    public static final class ExportSnapshot {
        private final CircProject.Circuit circuit;
        private final Map<Integer, Value> values;
        private final RectF bounds;
        private final int width;
        private final int height;
        private final boolean lightTheme;
        private final boolean showPinValues;
        private final boolean showWireValues;

        private ExportSnapshot(CircProject.Circuit circuit, Map<Integer, Value> values,
                RectF bounds, int width, int height, boolean lightTheme,
                boolean showPinValues, boolean showWireValues) {
            this.circuit = circuit;
            this.values = values;
            this.bounds = bounds;
            this.width = width;
            this.height = height;
            this.lightTheme = lightTheme;
            this.showPinValues = showPinValues;
            this.showWireValues = showWireValues;
        }

        public int width() {
            return width;
        }

        public int height() {
            return height;
        }

        public Bitmap render() {
            Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            try {
                Canvas target = new Canvas(bitmap);
                target.drawColor(lightTheme ? 0xfff8fafc : 0xff0f172a);
                float renderScale = Math.min(width / bounds.width(), height / bounds.height());
                float offsetX = (width - bounds.width() * renderScale) / 2f
                        - bounds.left * renderScale;
                float offsetY = (height - bounds.height() * renderScale) / 2f
                        - bounds.top * renderScale;
                Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
                Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
                text.setColor(lightTheme ? 0xff0f172a : 0xffe2e8f0);
                text.setTextAlign(Paint.Align.CENTER);
                RenderState state = new RenderState();
                state.reset();
                state.lightTheme = lightTheme;
                state.showPinValues = showPinValues;
                state.showWireValues = showWireValues;
                drawScene(target, circuit, values, renderScale, offsetX, offsetY, paint, text,
                        state, buildRenderCache(circuit), new RectF());
                return bitmap;
            } catch (RuntimeException | OutOfMemoryError error) {
                bitmap.recycle();
                throw error;
            }
        }
    }

    /** True when the export renderer currently uses the light palette. */
    public boolean exportLightTheme() {
        return lightTheme;
    }

    /** True when exported frames show component/pin values. */
    public boolean exportShowPinValues() {
        return showPinValues;
    }

    /** True when exported frames show wire values. */
    public boolean exportShowWireValues() {
        return showWireValues;
    }

    /**
     * Renders one offscreen export frame for an explicit circuit and value map using the
     * supplied render preferences. Used for deterministic animated GIF capture without
     * mutating the live canvas or simulation session.
     */
    public static Bitmap renderCircuitFrame(CircProject.Circuit targetCircuit,
            Map<Integer, Value> values, boolean light, boolean showPin,
            boolean showWire) {
        if (targetCircuit == null) {
            return null;
        }
        RectF bounds = contentBounds(targetCircuit, EXPORT_PADDING);
        if (bounds == null) {
            return null;
        }
        float worldWidth = bounds.width();
        float worldHeight = bounds.height();
        float scale = MAX_EXPORT_SIDE / Math.max(worldWidth, worldHeight);
        int pixelWidth = Math.max(1, Math.round(worldWidth * scale));
        int pixelHeight = Math.max(1, Math.round(worldHeight * scale));
        long pixels = (long) pixelWidth * pixelHeight;
        if (pixels > MAX_EXPORT_PIXELS) {
            float factor = (float) Math.sqrt((double) MAX_EXPORT_PIXELS / pixels);
            pixelWidth = Math.max(1, Math.round(pixelWidth * factor));
            pixelHeight = Math.max(1, Math.round(pixelHeight * factor));
        }
        ExportSnapshot snapshot = new ExportSnapshot(targetCircuit,
                values == null ? new HashMap<>() : new HashMap<>(values), bounds,
                pixelWidth, pixelHeight, light, showPin, showWire);
        return snapshot.render();
    }

    /** Captures an export sized from the full circuit content bounds, or null when empty. */
    public ExportSnapshot snapshotForExport() {
        return snapshotForExport(MAX_EXPORT_SIDE, MAX_EXPORT_PIXELS);
    }

    /** Captures an export bounded by the given pixel side and pixel-count limits, or null when empty. */
    public ExportSnapshot snapshotForExport(int maxSide, int maxPixels) {
        if (circuit == null) {
            return null;
        }
        if (maxSide <= 0 || maxPixels <= 0) {
            throw new IllegalArgumentException("Export limits must be positive");
        }
        RectF bounds = contentBounds(circuit, EXPORT_PADDING);
        if (bounds == null) {
            return null;
        }
        float worldWidth = bounds.width();
        float worldHeight = bounds.height();
        float scale = maxSide / Math.max(worldWidth, worldHeight);
        int pixelWidth = Math.max(1, Math.round(worldWidth * scale));
        int pixelHeight = Math.max(1, Math.round(worldHeight * scale));
        long pixels = (long) pixelWidth * pixelHeight;
        if (pixels > maxPixels) {
            float factor = (float) Math.sqrt((double) maxPixels / pixels);
            pixelWidth = Math.max(1, Math.round(pixelWidth * factor));
            pixelHeight = Math.max(1, Math.round(pixelHeight * factor));
        }
        return new ExportSnapshot(circuit, new HashMap<>(componentValues), bounds,
                pixelWidth, pixelHeight, lightTheme, showPinValues, showWireValues);
    }

    private static RectF contentBounds(CircProject.Circuit circuit, float padding) {
        if (circuit.components().isEmpty() && circuit.wires().isEmpty()) {
            return null;
        }
        RectF bounds = new RectF(Float.MAX_VALUE, Float.MAX_VALUE,
                -Float.MAX_VALUE, -Float.MAX_VALUE);
        for (var component : circuit.components()) {
            bounds.union(componentBounds(component));
        }
        for (var wire : circuit.wires()) {
            bounds.union(Math.min(wire.from().x(), wire.to().x()),
                    Math.min(wire.from().y(), wire.to().y()),
                    Math.max(wire.from().x(), wire.to().x()),
                    Math.max(wire.from().y(), wire.to().y()));
        }
        bounds.inset(-padding, -padding);
        return bounds;
    }

    private static final class RenderState {
        int[] selection = NO_INDICES;
        int selectedWire = -1;
        int[] diagnosticWires = NO_INDICES;
        int[] dragIndices = NO_INDICES;
        int dragDx;
        int dragDy;
        int wireDragIndex = -1;
        boolean wireDragFrom;
        int wireFixedX;
        int wireFixedY;
        int wirePreviewX;
        int wirePreviewY;
        RectF marquee;
        boolean hasPendingWireStart;
        int pendingWireStartX;
        int pendingWireStartY;
        boolean lightTheme;
        boolean showPinValues = true;
        boolean showWireValues = true;
        boolean cull;
        float viewLeft;
        float viewTop;
        float viewRight;
        float viewBottom;

        void reset() {
            selection = NO_INDICES;
            selectedWire = -1;
            diagnosticWires = NO_INDICES;
            dragIndices = NO_INDICES;
            dragDx = 0;
            dragDy = 0;
            wireDragIndex = -1;
            wireDragFrom = false;
            wireFixedX = 0;
            wireFixedY = 0;
            wirePreviewX = 0;
            wirePreviewY = 0;
            marquee = null;
            hasPendingWireStart = false;
            pendingWireStartX = 0;
            pendingWireStartY = 0;
            lightTheme = false;
            showPinValues = true;
            showWireValues = true;
            cull = false;
            viewLeft = 0f;
            viewTop = 0f;
            viewRight = 0f;
            viewBottom = 0f;
        }
    }

    /** Per-circuit cached render metadata (appearance mode, labels, pin flags). */
    private static final class RenderCache {
        final boolean evolution;
        final String[] pinLabelOverrides;
        final String[] pinPositions;
        final String[] baseLabels;
        final boolean[] pin;
        final boolean[] outputPin;
        Value[] cachedValues;
        String[] cachedLabels;

        RenderCache(boolean evolution, String[] pinLabelOverrides, String[] pinPositions,
                String[] baseLabels, boolean[] pin, boolean[] outputPin) {
            this.evolution = evolution;
            this.pinLabelOverrides = pinLabelOverrides;
            this.pinPositions = pinPositions;
            this.baseLabels = baseLabels;
            this.pin = pin;
            this.outputPin = outputPin;
            final int count = baseLabels.length;
            cachedValues = new Value[count];
            cachedLabels = new String[count];
        }

        void invalidateLabels() {
            cachedValues = new Value[baseLabels.length];
            cachedLabels = new String[baseLabels.length];
        }

        String labelFor(int index, String labelOverride, Value value, boolean showPinValues) {
            final Value effective = value != null && (!pin[index] || showPinValues) ? value : null;
            if (cachedLabels[index] != null && Objects.equals(cachedValues[index], effective)) {
                return cachedLabels[index];
            }
            String label = labelOverride;
            if (label == null || label.isEmpty()) {
                label = baseLabels[index];
            }
            if (effective != null) {
                label = label + "=" + effective.toHexString();
            }
            cachedValues[index] = effective;
            cachedLabels[index] = label;
            return label;
        }
    }

    private static RenderCache buildRenderCache(CircProject.Circuit circuit) {
        final CircuitAppearance.State appearance = CircuitAppearance.read(circuit);
        final boolean evolution = CircuitAppearance.MODE_EVOLUTION.equals(appearance.mode);
        final int count = circuit.components().size();
        final String[] pinLabels = new String[count];
        final String[] pinPositions = new String[count];
        for (final var pin : appearance.pins) {
            if (pin.index >= 0 && pin.index < count) {
                if (!pin.labelOverride.isEmpty()) {
                    pinLabels[pin.index] = pin.labelOverride;
                }
                if (!"auto".equals(pin.position)) {
                    pinPositions[pin.index] = pin.position;
                }
            }
        }
        final String[] baseLabels = new String[count];
        final boolean[] pinFlags = new boolean[count];
        final boolean[] outputFlags = new boolean[count];
        for (int i = 0; i < count; i++) {
            final var component = circuit.components().get(i);
            final boolean isPin = "Pin".equals(component.name());
            pinFlags[i] = isPin;
            outputFlags[i] = isPin && Boolean.parseBoolean(component.attribute("output"));
            String label = component.attribute("label");
            if (label == null || label.isEmpty()) {
                label = component.name().replace(" Gate", "");
            }
            baseLabels[i] = label;
        }
        return new RenderCache(evolution, pinLabels, pinPositions, baseLabels, pinFlags,
                outputFlags);
    }

    private static void drawScene(Canvas canvas, CircProject.Circuit circuit,
            Map<Integer, Value> values, float scale, float offsetX, float offsetY,
            Paint paint, Paint text, RenderState state, RenderCache cache, RectF bounds) {
        canvas.save();
        canvas.translate(offsetX, offsetY);
        canvas.scale(scale, scale);
        paint.setStyle(Paint.Style.STROKE);
        final float cullLeft = state.viewLeft - CULL_MARGIN;
        final float cullTop = state.viewTop - CULL_MARGIN;
        final float cullRight = state.viewRight + CULL_MARGIN;
        final float cullBottom = state.viewBottom + CULL_MARGIN;
        final boolean cull = state.cull;
        for (int i = 0; i < circuit.wires().size(); i++) {
            final var wire = circuit.wires().get(i);
            final int fx = wire.from().x();
            final int fy = wire.from().y();
            final int tx = wire.to().x();
            final int ty = wire.to().y();
            if (cull && state.wireDragIndex != i) {
                final int minX = Math.min(fx, tx);
                final int maxX = Math.max(fx, tx);
                final int minY = Math.min(fy, ty);
                final int maxY = Math.max(fy, ty);
                if (maxX < state.viewLeft - 8f || minX > state.viewRight + 8f
                        || maxY < state.viewTop - 8f || minY > state.viewBottom + 8f) {
                    continue;
                }
            }
            if (state.wireDragIndex == i) {
                paint.setStrokeWidth(3f);
                paint.setColor(0xff38bdf8);
                canvas.drawLine(state.wireFixedX, state.wireFixedY,
                        state.wirePreviewX, state.wirePreviewY, paint);
                continue;
            }
            final boolean selected = i == state.selectedWire;
            final boolean issue = contains(state.diagnosticWires, i);
            paint.setStrokeWidth(selected || issue ? 3f : 2f);
            final int baseWire = state.lightTheme ? 0xff94a3b8 : 0xff64748b;
            paint.setColor(selected ? 0xff38bdf8 : issue ? 0xfff59e0b : baseWire);
            canvas.drawLine(fx, fy, tx, ty, paint);
        }
        if (state.selectedWire >= 0 && state.selectedWire < circuit.wires().size()) {
            final var wire = circuit.wires().get(state.selectedWire);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(0xff38bdf8);
            canvas.drawCircle(wire.from().x(), wire.from().y(), 4f, paint);
            canvas.drawCircle(wire.to().x(), wire.to().y(), 4f, paint);
        }
        final boolean evolution = cache.evolution;
        for (int i = 0; i < circuit.components().size(); i++) {
            final var component = circuit.components().get(i);
            final boolean dragged = contains(state.dragIndices, i);
            final int x = component.x() + (dragged ? state.dragDx : 0);
            final int y = component.y() + (dragged ? state.dragDy : 0);
            componentBounds(cache, component, i, x, y, bounds);
            if (cull && (bounds.right < cullLeft || bounds.left > cullRight
                    || bounds.bottom < cullTop || bounds.top > cullBottom)) {
                continue;
            }
            if (CircAnnotations.isAnnotation(component)) {
                drawAnnotation(canvas, component, x, y, bounds, contains(state.selection, i),
                        paint, text, state.lightTheme);
                continue;
            }
            final String labelOverride = i < cache.pinLabelOverrides.length
                    ? cache.pinLabelOverrides[i] : null;
            drawComponent(canvas, component, i, x, y, bounds, values.get(i),
                    contains(state.selection, i), paint, text, labelOverride, evolution,
                    state.showPinValues, state.lightTheme, cache);
        }
        if (state.hasPendingWireStart) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f);
            paint.setColor(0xff22c55e);
            canvas.drawCircle(state.pendingWireStartX, state.pendingWireStartY, 6f, paint);
            canvas.drawLine(state.pendingWireStartX - 8f, state.pendingWireStartY,
                    state.pendingWireStartX + 8f, state.pendingWireStartY, paint);
            canvas.drawLine(state.pendingWireStartX, state.pendingWireStartY - 8f,
                    state.pendingWireStartX, state.pendingWireStartY + 8f, paint);
        }
        if (state.marquee != null) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(0x3338bdf8);
            canvas.drawRect(state.marquee, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2f);
            paint.setColor(0xff38bdf8);
            canvas.drawRect(state.marquee, paint);
        }
        canvas.restore();
    }

    private static boolean contains(int[] values, int needle) {
        if (values == null) {
            return false;
        }
        for (final int value : values) {
            if (value == needle) {
                return true;
            }
        }
        return false;
    }

    private static RectF componentBounds(CircProject.Component component) {
        return componentBounds(component, component.x(), component.y());
    }

    private static RectF componentBounds(CircProject.Component component, int pointX,
            int pointY) {
        final RectF bounds = new RectF();
        componentBounds(null, component, 0, pointX, pointY, bounds);
        return bounds;
    }

    private static void componentBounds(RenderCache cache, CircProject.Component component,
            int index, int pointX, int pointY, RectF out) {
        final int[] annotationBounds = CircAnnotations.componentBounds(component, pointX, pointY);
        if (annotationBounds != null) {
            out.set(annotationBounds[0], annotationBounds[1], annotationBounds[2],
                    annotationBounds[3]);
            return;
        }
        final CircDeviceGeometry.Geometry geo = geometryFor(cache, component, index);
        out.set(pointX + (float) geo.left, pointY + (float) geo.top,
                pointX + (float) geo.right, pointY + (float) geo.bottom);
    }

    private static CircDeviceGeometry.Geometry geometryFor(RenderCache cache,
            CircProject.Component component, int index) {
        final boolean pin = "Pin".equals(component.name());
        String override = null;
        boolean outputOverride = false;
        if (cache != null && index >= 0 && index < cache.pinPositions.length) {
            final String pos = cache.pinPositions[index];
            if (pin && pos != null && !pos.isEmpty()) {
                override = pos;
            }
            if (pin && index < cache.outputPin.length) {
                outputOverride = cache.outputPin[index];
            }
        }
        return CircDeviceGeometry.forComponent(component.name(), component.attributes(),
                override, outputOverride);
    }

    private static Bitmap annotationBitmap(String source) {
        if (source == null || source.trim().isEmpty()) {
            return null;
        }
        final String key = source.trim();
        final Bitmap cached = ANNOTATION_IMAGE_CACHE.get(key);
        if (cached != null) {
            return cached;
        }
        if (ANNOTATION_IMAGE_FAILED.contains(key)) {
            return null;
        }
        Bitmap decoded = null;
        try {
            final byte[] data = CircAnnotations.decodeBase64DataUrl(key);
            if (data != null) {
                decoded = android.graphics.BitmapFactory.decodeByteArray(data, 0, data.length);
            } else if (!key.startsWith("data:")) {
                final java.io.File file = new java.io.File(key);
                if (file.isFile() && file.canRead() && file.length() <= 8 * 1024 * 1024) {
                    decoded = android.graphics.BitmapFactory.decodeFile(key);
                }
            }
        } catch (RuntimeException | OutOfMemoryError ignored) {
            decoded = null;
        }
        if (decoded == null) {
            if (ANNOTATION_IMAGE_FAILED.size() > 128) {
                ANNOTATION_IMAGE_FAILED.clear();
            }
            ANNOTATION_IMAGE_FAILED.add(key);
            return null;
        }
        ANNOTATION_IMAGE_CACHE.put(key, decoded);
        return decoded;
    }

    private static void drawAnnotation(Canvas canvas, CircProject.Component component,
            int locX, int locY, RectF bounds, boolean selected, Paint paint, Paint text,
            boolean lightTheme) {
        if (CircAnnotations.isText(component)) {
            final String raw = component.attribute("text");
            final String value = raw == null ? "" : raw;
            final CircAnnotations.FontSpec font =
                    CircAnnotations.parseFont(component.attribute("font"));
            final int color = CircAnnotations.parseColor(component.attribute("color"), 0xff000000);
            final int effectiveColor = (!lightTheme && ((color & 0xff000000) == 0xff000000)
                    && ((color & 0xffffff) < 0x404040)) ? 0xffe2e8f0 : color;
            final int saveColor = text.getColor();
            final float saveSize = text.getTextSize();
            final Paint.Align saveAlign = Paint.Align.CENTER;
            final android.graphics.Typeface saveTypeface = text.getTypeface();
            final int style;
            if (font.bold() && font.italic()) {
                style = android.graphics.Typeface.BOLD_ITALIC;
            } else if (font.bold()) {
                style = android.graphics.Typeface.BOLD;
            } else if (font.italic()) {
                style = android.graphics.Typeface.ITALIC;
            } else {
                style = android.graphics.Typeface.NORMAL;
            }
            text.setTypeface(android.graphics.Typeface.create(font.family(), style));
            text.setTextSize(font.size());
            text.setColor(effectiveColor);
            final Paint.FontMetrics metrics = text.getFontMetrics();
            final float lineHeight = font.size() * 1.25f;
            final String[] lines = value.split("\n", -1);
            final String halign = CircAnnotations.normalizeHAlign(component.attribute("halign"));
            if ("left".equals(halign)) {
                text.setTextAlign(Paint.Align.LEFT);
            } else if ("right".equals(halign)) {
                text.setTextAlign(Paint.Align.RIGHT);
            } else {
                text.setTextAlign(Paint.Align.CENTER);
            }
            final float anchorX = "left".equals(halign) ? bounds.left
                    : ("right".equals(halign) ? bounds.right : bounds.centerX());
            float baseline = bounds.top - metrics.ascent;
            for (final String line : lines) {
                canvas.drawText(line, anchorX, baseline, text);
                baseline += lineHeight;
            }
            text.setColor(saveColor);
            text.setTextSize(saveSize);
            text.setTextAlign(saveAlign);
            text.setTypeface(saveTypeface);
            if (selected) {
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(2f);
                paint.setColor(0xff38bdf8);
                canvas.drawRect(bounds, paint);
            }
            return;
        }
        if (!CircAnnotations.isImage(component)) {
            return;
        }
        final String source = component.attribute("image");
        final Bitmap bitmap = annotationBitmap(source);
        if (bitmap != null && bitmap.getWidth() > 0 && bitmap.getHeight() > 0) {
            final String scale = CircAnnotations.normalizeScale(component.attribute("scale"));
            paint.setStyle(Paint.Style.FILL);
            paint.setFilterBitmap(true);
            final android.graphics.RectF dst = new android.graphics.RectF(bounds);
            if ("stretch".equals(scale)) {
                canvas.drawBitmap(bitmap, null, dst, paint);
            } else if ("cover".equals(scale)) {
                final float scaleFactor = Math.max(bounds.width() / bitmap.getWidth(),
                        bounds.height() / bitmap.getHeight());
                final float drawW = bitmap.getWidth() * scaleFactor;
                final float drawH = bitmap.getHeight() * scaleFactor;
                final android.graphics.RectF cover = new android.graphics.RectF(
                        bounds.centerX() - drawW / 2f, bounds.centerY() - drawH / 2f,
                        bounds.centerX() + drawW / 2f, bounds.centerY() + drawH / 2f);
                final int save = canvas.save();
                canvas.clipRect(bounds);
                canvas.drawBitmap(bitmap, null, cover, paint);
                canvas.restoreToCount(save);
            } else {
                final float scaleFactor = Math.min(bounds.width() / bitmap.getWidth(),
                        bounds.height() / bitmap.getHeight());
                final float drawW = bitmap.getWidth() * scaleFactor;
                final float drawH = bitmap.getHeight() * scaleFactor;
                final android.graphics.RectF fit = new android.graphics.RectF(
                        bounds.centerX() - drawW / 2f, bounds.centerY() - drawH / 2f,
                        bounds.centerX() + drawW / 2f, bounds.centerY() + drawH / 2f);
                canvas.drawBitmap(bitmap, null, fit, paint);
            }
            paint.setFilterBitmap(false);
        } else {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(lightTheme ? 0xffe2e8f0 : 0xff1e293b);
            canvas.drawRect(bounds, paint);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.5f);
            paint.setColor(0xff94a3b8);
            canvas.drawRect(bounds, paint);
            canvas.drawLine(bounds.left, bounds.top, bounds.right, bounds.bottom, paint);
            canvas.drawLine(bounds.left, bounds.bottom, bounds.right, bounds.top, paint);
            final float saveSize = text.getTextSize();
            final Paint.Align saveAlign = Paint.Align.CENTER;
            final int saveColor = text.getColor();
            text.setTextAlign(Paint.Align.CENTER);
            final float labelSize = Math.min(12f, Math.max(8f, Math.min(bounds.width() / 6f,
                    bounds.height() / 3f)));
            text.setTextSize(labelSize);
            text.setColor(0xff94a3b8);
            canvas.drawText("Image", bounds.centerX(), bounds.centerY() - 2f, text);
            text.setTextSize(Math.max(7f, labelSize - 3f));
            canvas.drawText(CircAnnotations.imageSourceName(source), bounds.centerX(),
                    bounds.centerY() + labelSize + 2f, text);
            text.setColor(saveColor);
            text.setTextSize(saveSize);
            text.setTextAlign(saveAlign);
        }
        if (selected) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(2.5f);
            paint.setColor(0xff38bdf8);
            canvas.drawRect(bounds, paint);
        }
    }

    private static void drawComponent(Canvas canvas, CircProject.Component component,
            int index, int pointX, int pointY, RectF bounds, Value value, boolean selected,
            Paint paint, Paint text, String labelOverride, boolean evolution,
            boolean showPinValues, boolean lightTheme, RenderCache cache) {
        if (CircAnnotations.isAnnotation(component)) {
            return;
        }
        final boolean pin = cache.pin[index];
        final boolean outputPin = cache.outputPin[index];
        int fill;
        if (lightTheme) {
            fill = outputPin ? 0xffdbeafe : pin ? 0xffdcfce7 : 0xffffffff;
        } else {
            fill = outputPin ? 0xff172554 : pin ? 0xff14532d : 0xff1e293b;
        }
        final int stroke = lightTheme ? 0xff64748b : 0xff94a3b8;
        final int accent = 0xff38bdf8;
        final int baseStroke = evolution ? accent : stroke;
        final int muted = lightTheme ? 0xff475569 : 0xffcbd5e1;
        final int bg = lightTheme ? 0xfff8fafc : 0xff0f172a;
        final CircDeviceGeometry.Geometry geo = geometryFor(cache, component, index);
        final String explicitLabel = component.attribute("label");
        final String caption = labelOverride != null && !labelOverride.isEmpty() ? labelOverride
                : (explicitLabel == null || explicitLabel.isEmpty() ? "" : explicitLabel);
        final String valueText = value != null ? value.toHexString() : "";
        final boolean showValue = showPinValues || !pin;
        CircDevicePainter.draw(canvas, paint, text, geo, pointX, pointY, bounds, selected,
                evolution, lightTheme, fill, baseStroke, muted, accent, bg, caption,
                valueText, showValue, outputPin);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        scaleDetector.onTouchEvent(event);
        float x = event.getX();
        float y = event.getY();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> {
                downX = lastX = x;
                downY = lastY = y;
                moved = false;
                multiTouch = false;
                clearDragState();
                if (editMode && !placementMode && circuit != null) {
                    final float worldX = toWorldX(x);
                    final float worldY = toWorldY(y);
                    switch (editTool) {
                        case SELECT -> {
                            pressedIndex = findComponentAt(worldX, worldY);
                            if (pressedIndex >= 0
                                    && pressedIndex < circuit.components().size()) {
                                final var component = circuit.components().get(pressedIndex);
                                dragStartX = component.x();
                                dragStartY = component.y();
                                dragPreviewX = dragStartX;
                                dragPreviewY = dragStartY;
                                dragBatch = selection.length > 1
                                        && contains(selection, pressedIndex);
                                dragIndices = dragBatch
                                        ? selection.clone() : new int[] {pressedIndex};
                                dragDx = 0;
                                dragDy = 0;
                            }
                        }
                        case MULTI -> {
                            marqueeStartX = worldX;
                            marqueeStartY = worldY;
                            marqueeEndX = worldX;
                            marqueeEndY = worldY;
                        }
                        case WIRE -> {
                            final int[] endpoint = findWireEndpointAt(worldX, worldY);
                            if (endpoint != null) {
                                dragWireIndex = endpoint[0];
                                dragWireFrom = endpoint[1] == 1;
                                final var wire = circuit.wires().get(dragWireIndex);
                                final CircProject.Point fixed = dragWireFrom
                                        ? wire.to() : wire.from();
                                final CircProject.Point moving = dragWireFrom
                                        ? wire.from() : wire.to();
                                dragWireFixedX = fixed.x();
                                dragWireFixedY = fixed.y();
                                dragWirePreviewX = moving.x();
                                dragWirePreviewY = moving.y();
                            }
                        }
                    }
                }
                return true;
            }
            case MotionEvent.ACTION_POINTER_DOWN -> {
                multiTouch = true;
                moved = true;
                draggingComponent = false;
                pressedIndex = -1;
                dragWireIndex = -1;
                wireEndpointDragging = false;
                marqueeActive = false;
                return true;
            }
            case MotionEvent.ACTION_MOVE -> {
                if (Math.hypot(x - downX, y - downY) > touchSlop) {
                    moved = true;
                }
                boolean consumed = false;
                if (moved) {
                    final float worldX = toWorldX(x);
                    final float worldY = toWorldY(y);
                    if (editMode && !placementMode && !multiTouch && circuit != null) {
                        if (editTool == EditTool.SELECT && pressedIndex >= 0
                                && pressedIndex < circuit.components().size()) {
                            draggingComponent = true;
                            if (dragBatch) {
                                dragDx = snapGrid((x - downX) / scale);
                                dragDy = snapGrid((y - downY) / scale);
                                dragPreviewX = dragStartX + dragDx;
                                dragPreviewY = dragStartY + dragDy;
                            } else {
                                dragPreviewX = snapGrid(dragStartX + (x - downX) / scale);
                                dragPreviewY = snapGrid(dragStartY + (y - downY) / scale);
                                dragDx = dragPreviewX - dragStartX;
                                dragDy = dragPreviewY - dragStartY;
                            }
                            invalidate();
                            consumed = true;
                        } else if (editTool == EditTool.MULTI) {
                            marqueeActive = true;
                            marqueeEndX = worldX;
                            marqueeEndY = worldY;
                            invalidate();
                            consumed = true;
                        } else if (editTool == EditTool.WIRE && dragWireIndex >= 0) {
                            wireEndpointDragging = true;
                            dragWirePreviewX = snapGrid(worldX);
                            dragWirePreviewY = snapGrid(worldY);
                            invalidate();
                            consumed = true;
                        }
                    }
                    if (!consumed) {
                        offsetX += x - lastX;
                        offsetY += y - lastY;
                        invalidate();
                    }
                }
                lastX = x;
                lastY = y;
                return true;
            }
            case MotionEvent.ACTION_UP -> {
                final float worldX = toWorldX(x);
                final float worldY = toWorldY(y);
                final boolean wasDragging = draggingComponent;
                final boolean wasBatch = dragBatch;
                final int dragIndex = pressedIndex;
                final int newX = dragPreviewX;
                final int newY = dragPreviewY;
                final int movedDx = dragDx;
                final int movedDy = dragDy;
                final int[] movedSelection = dragIndices.clone();
                final boolean wasMarquee = marqueeActive;
                final float marqueeStartWorldX = marqueeStartX;
                final float marqueeStartWorldY = marqueeStartY;
                final boolean wasWireDrag = wireEndpointDragging;
                final int wireIndex = dragWireIndex;
                final boolean wireFrom = dragWireFrom;
                final int wirePreviewX = dragWirePreviewX;
                final int wirePreviewY = dragWirePreviewY;
                clearDragState();
                if (!moved && !multiTouch && listener != null) {
                    if (editMode) {
                        if (placementMode) {
                            listener.onCanvasTapped(worldX, worldY);
                        } else if (circuit != null) {
                            switch (editTool) {
                                case SELECT -> {
                                    final int hit = findComponentAt(worldX, worldY);
                                    if (hit >= 0) {
                                        listener.onComponentSelected(hit,
                                                circuit.components().get(hit));
                                    } else {
                                        listener.onCanvasTapped(worldX, worldY);
                                    }
                                }
                                case MULTI -> listener.onMultiSelectTapped(
                                        findComponentAt(worldX, worldY));
                                case WIRE -> {
                                    final int hit = findWireAt(worldX, worldY);
                                    if (hit >= 0) {
                                        listener.onWireTapped(hit, worldX, worldY);
                                    } else {
                                        listener.onWireCanvasTapped(worldX, worldY);
                                    }
                                }
                            }
                        }
                    } else if (circuit != null) {
                        CircProject.Component pin = findInputPin(worldX, worldY);
                        if (pin != null) {
                            listener.onPokeTargetTapped(circuit.components().indexOf(pin), pin);
                        } else {
                            final int hit = findComponentAt(worldX, worldY);
                            if (hit >= 0) {
                                listener.onPokeTargetTapped(hit,
                                        circuit.components().get(hit));
                            }
                        }
                    }
                } else if (moved && !multiTouch && listener != null) {
                    if (editMode && !placementMode && circuit != null) {
                        if (wasDragging && dragIndex >= 0) {
                            if (wasBatch) {
                                if (movedDx != 0 || movedDy != 0) {
                                    listener.onSelectionMoved(movedSelection,
                                            movedDx, movedDy);
                                }
                            } else if (dragIndex < circuit.components().size()) {
                                listener.onComponentMoved(dragIndex, newX, newY);
                            }
                        } else if (wasMarquee) {
                            final RectF rect = normalizedRect(marqueeStartWorldX,
                                    marqueeStartWorldY, worldX, worldY);
                            listener.onBoxSelection(componentsInside(rect));
                        } else if (wasWireDrag && wireIndex >= 0) {
                            listener.onWireEndpointMoved(wireIndex, wireFrom,
                                    wirePreviewX, wirePreviewY);
                        }
                    }
                }
                invalidate();
                return true;
            }
            case MotionEvent.ACTION_CANCEL -> {
                clearDragState();
                invalidate();
                return true;
            }
            default -> {
                return true;
            }
        }
    }

    private void clearDragState() {
        pressedIndex = -1;
        draggingComponent = false;
        dragBatch = false;
        dragDx = 0;
        dragDy = 0;
        dragIndices = new int[0];
        marqueeActive = false;
        dragWireIndex = -1;
        dragWireFrom = false;
        wireEndpointDragging = false;
    }

    private RectF componentBoundsForIndex(int index, int pointX, int pointY) {
        ensureRenderCache();
        final RectF bounds = new RectF();
        if (circuit != null && index >= 0 && index < circuit.components().size()) {
            componentBounds(cachedRenderCache, circuit.components().get(index), index,
                    pointX, pointY, bounds);
        }
        return bounds;
    }

    private int findComponentAt(float x, float y) {
        if (circuit == null) {
            return -1;
        }
        for (int i = circuit.components().size() - 1; i >= 0; i--) {
            final var component = circuit.components().get(i);
            if (componentBoundsForIndex(i, component.x(), component.y()).contains(x, y)) {
                return i;
            }
        }
        return -1;
    }

    private int findWireAt(float x, float y) {
        if (circuit == null) {
            return -1;
        }
        final double tolerance = Math.max(4f, 12f / scale);
        int best = -1;
        double bestDistance = tolerance + 1.0;
        for (int i = 0; i < circuit.wires().size(); i++) {
            final var wire = circuit.wires().get(i);
            final double distance = distanceToSegment(wire, x, y);
            if (distance <= tolerance && distance < bestDistance) {
                best = i;
                bestDistance = distance;
            }
        }
        return best;
    }

    private int[] findWireEndpointAt(float x, float y) {
        if (circuit == null) {
            return null;
        }
        final double tolerance = Math.max(5f, 14f / scale);
        int bestWire = -1;
        int bestWhich = 0;
        double bestDistance = tolerance + 1.0;
        for (int i = 0; i < circuit.wires().size(); i++) {
            final var wire = circuit.wires().get(i);
            final double fromDistance = Math.hypot(wire.from().x() - x, wire.from().y() - y);
            if (fromDistance <= tolerance && fromDistance < bestDistance) {
                bestWire = i;
                bestWhich = 1;
                bestDistance = fromDistance;
            }
            final double toDistance = Math.hypot(wire.to().x() - x, wire.to().y() - y);
            if (toDistance <= tolerance && toDistance < bestDistance) {
                bestWire = i;
                bestWhich = 0;
                bestDistance = toDistance;
            }
        }
        return bestWire < 0 ? null : new int[] {bestWire, bestWhich};
    }

    private static double distanceToSegment(CircProject.Wire wire, float x, float y) {
        final int fromX = wire.from().x();
        final int fromY = wire.from().y();
        final int toX = wire.to().x();
        final int toY = wire.to().y();
        if (fromY == toY) {
            final double clamped = Math.max(Math.min(fromX, toX),
                    Math.min(Math.max(fromX, toX), x));
            return Math.hypot(x - clamped, y - fromY);
        }
        if (fromX == toX) {
            final double clamped = Math.max(Math.min(fromY, toY),
                    Math.min(Math.max(fromY, toY), y));
            return Math.hypot(x - fromX, y - clamped);
        }
        return Math.min(Math.hypot(x - fromX, y - fromY), Math.hypot(x - toX, y - toY));
    }

    private int[] componentsInside(RectF rect) {
        if (circuit == null) {
            return new int[0];
        }
        final java.util.ArrayList<Integer> hits = new java.util.ArrayList<>();
        for (int i = 0; i < circuit.components().size(); i++) {
            final var component = circuit.components().get(i);
            if (RectF.intersects(rect,
                    componentBoundsForIndex(i, component.x(), component.y()))) {
                hits.add(i);
            }
        }
        final int[] result = new int[hits.size()];
        for (int i = 0; i < hits.size(); i++) {
            result[i] = hits.get(i);
        }
        return result;
    }

    private static RectF normalizedRect(float x1, float y1, float x2, float y2) {
        return new RectF(Math.min(x1, x2), Math.min(y1, y2),
                Math.max(x1, x2), Math.max(y1, y2));
    }

    private CircProject.Component findInputPin(float x, float y) {
        if (circuit == null) {
            return null;
        }
        CircProject.Component nearest = null;
        double nearestDistance = Double.MAX_VALUE;
        for (int i = 0; i < circuit.components().size(); i++) {
            final var component = circuit.components().get(i);
            boolean output = Boolean.parseBoolean(component.attribute("output"))
                    || "output".equals(component.attribute("type"));
            if ("Pin".equals(component.name()) && !output) {
                final RectF box = componentBoundsForIndex(i, component.x(), component.y());
                final double dx = (x - box.centerX()) / Math.max(30.0, box.width() / 2.0);
                final double dy = (y - box.centerY()) / Math.max(15.0, box.height() / 2.0);
                final double distance = dx * dx + dy * dy;
                if (distance <= 1.0 && distance < nearestDistance) {
                    nearest = component;
                    nearestDistance = distance;
                }
            }
        }
        return nearest;
    }

    private float toWorldX(float x) {
        return (x - offsetX) / scale;
    }

    private float toWorldY(float y) {
        return (y - offsetY) / scale;
    }

    private int snapGrid(float value) {
        if (!snapToGridEnabled || gridSize <= 0) {
            return Math.round(value);
        }
        return Math.round(value / gridSize) * gridSize;
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }
}
