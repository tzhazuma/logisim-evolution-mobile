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

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircuitAppearance;
import com.logisim.evolution.mobile.core.Value;

import java.util.HashMap;
import java.util.Map;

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
    }

    private static final float MIN_SCALE = 0.2f;
    private static final float MAX_SCALE = 4f;
    private static final int MAX_EXPORT_SIDE = 2048;
    private static final int MAX_EXPORT_PIXELS = 4_000_000;
    private static final float EXPORT_PADDING = 32f;
    private static final int GRID = 10;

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
        invalidate();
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
        if (circuit == null) {
            return;
        }
        drawScene(canvas, circuit, componentValues, scale, offsetX, offsetY, paint, text,
                buildRenderState());
    }

    private RenderState buildRenderState() {
        final RenderState state = new RenderState();
        state.selection = selection;
        state.selectedWire = selectedWireIndex;
        state.diagnosticWires = diagnosticWireIndices;
        if (draggingComponent) {
            state.dragIndices = dragBatch ? selection : new int[] {pressedIndex};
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
            state.marquee = normalizedRect(marqueeStartX, marqueeStartY,
                    marqueeEndX, marqueeEndY);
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
                state.lightTheme = lightTheme;
                state.showPinValues = showPinValues;
                state.showWireValues = showWireValues;
                drawScene(target, circuit, values, renderScale, offsetX, offsetY, paint, text,
                        state);
                return bitmap;
            } catch (RuntimeException | OutOfMemoryError error) {
                bitmap.recycle();
                throw error;
            }
        }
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
        int[] selection = new int[0];
        int selectedWire = -1;
        int[] diagnosticWires = new int[0];
        int[] dragIndices = new int[0];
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
    }

    private static void drawScene(Canvas canvas, CircProject.Circuit circuit,
            Map<Integer, Value> values, float scale, float offsetX, float offsetY,
            Paint paint, Paint text, RenderState state) {
        canvas.save();
        canvas.translate(offsetX, offsetY);
        canvas.scale(scale, scale);
        paint.setStyle(Paint.Style.STROKE);
        for (int i = 0; i < circuit.wires().size(); i++) {
            final var wire = circuit.wires().get(i);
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
            canvas.drawLine(wire.from().x(), wire.from().y(),
                    wire.to().x(), wire.to().y(), paint);
        }
        if (state.selectedWire >= 0 && state.selectedWire < circuit.wires().size()) {
            final var wire = circuit.wires().get(state.selectedWire);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(0xff38bdf8);
            canvas.drawCircle(wire.from().x(), wire.from().y(), 4f, paint);
            canvas.drawCircle(wire.to().x(), wire.to().y(), 4f, paint);
        }
        final CircuitAppearance.State appearance = CircuitAppearance.read(circuit);
        final boolean evolution = CircuitAppearance.MODE_EVOLUTION.equals(appearance.mode);
        for (int i = 0; i < circuit.components().size(); i++) {
            final var component = circuit.components().get(i);
            final boolean dragged = contains(state.dragIndices, i);
            final int x = component.x() + (dragged ? state.dragDx : 0);
            final int y = component.y() + (dragged ? state.dragDy : 0);
            final CircuitAppearance.PinEntry pinEntry = appearance.pin(i);
            final String labelOverride = pinEntry == null ? "" : pinEntry.labelOverride;
            drawComponent(canvas, component, x, y, values.get(i),
                    contains(state.selection, i), paint, text, labelOverride, evolution,
                    state.showPinValues, state.lightTheme);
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
        boolean pin = "Pin".equals(component.name());
        float halfWidth = pin ? 30f : 40f;
        float halfHeight = pin ? 15f : 25f;
        float centerX = pointX;
        float centerY = pointY;
        String facing = component.attribute("facing");
        if ("east".equals(facing) || facing == null) {
            centerX -= halfWidth;
        } else if ("west".equals(facing)) {
            centerX += halfWidth;
        } else if ("south".equals(facing)) {
            centerY -= halfHeight;
        } else if ("north".equals(facing)) {
            centerY += halfHeight;
        }
        return new RectF(centerX - halfWidth, centerY - halfHeight,
                centerX + halfWidth, centerY + halfHeight);
    }

    private static void drawComponent(Canvas canvas, CircProject.Component component,
            int pointX, int pointY, Value value, boolean selected, Paint paint, Paint text,
            String labelOverride, boolean evolution, boolean showPinValues,
            boolean lightTheme) {
        boolean pin = "Pin".equals(component.name());
        boolean outputPin = pin && Boolean.parseBoolean(component.attribute("output"));
        RectF bounds = componentBounds(component, pointX, pointY);
        int fill;
        if (lightTheme) {
            fill = outputPin ? 0xffdbeafe : pin ? 0xffdcfce7 : 0xffffffff;
        } else {
            fill = outputPin ? 0xff172554 : pin ? 0xff14532d : 0xff1e293b;
        }
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fill);
        final float corner = evolution ? 7f : 2f;
        canvas.drawRoundRect(bounds, corner, corner, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(selected ? 3f : 2f);
        final int stroke = lightTheme ? 0xff64748b : 0xff94a3b8;
        paint.setColor(selected ? 0xff38bdf8 : (evolution ? 0xff38bdf8 : stroke));
        canvas.drawRoundRect(bounds, corner, corner, paint);
        paint.setStrokeWidth(2f);
        String label = labelOverride;
        if (label == null || label.isEmpty()) {
            label = component.attribute("label");
        }
        if (label == null || label.isEmpty()) {
            label = component.name().replace(" Gate", "");
        }
        if (value != null && (!pin || showPinValues)) {
            label += "=" + value.toHexString();
        }
        text.setTextSize(pin ? 12f : 10f);
        canvas.drawText(label, bounds.centerX(), bounds.centerY() + 4f, text);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0xff38bdf8);
        canvas.drawCircle(pointX, pointY, 3f, paint);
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
                    } else {
                        CircProject.Component pin = findInputPin(worldX, worldY);
                        if (pin != null) {
                            listener.onInputPinTapped(pin);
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

    private int findComponentAt(float x, float y) {
        if (circuit == null) {
            return -1;
        }
        for (int i = circuit.components().size() - 1; i >= 0; i--) {
            if (componentBounds(circuit.components().get(i)).contains(x, y)) {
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
            if (RectF.intersects(rect, componentBounds(circuit.components().get(i)))) {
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
        for (var component : circuit.components()) {
            boolean output = Boolean.parseBoolean(component.attribute("output"))
                    || "output".equals(component.attribute("type"));
            if ("Pin".equals(component.name()) && !output) {
                double dx = (component.x() - x) / 60.0;
                double dy = (component.y() - y) / 25.0;
                double distance = dx * dx + dy * dy;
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

    private static int snapGrid(float value) {
        return Math.round(value / GRID) * GRID;
    }

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }
}
