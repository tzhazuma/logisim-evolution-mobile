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

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.Value;

import java.util.HashMap;
import java.util.Map;

/** Native renderer and touch surface for the original .circ canvas coordinates. */
public final class CircDocumentView extends View {

    public interface Listener {
        void onInputPinTapped(CircProject.Component component);

        default void onComponentSelected(int index, CircProject.Component component) {
        }

        default void onComponentMoved(int index, int newX, int newY) {
        }

        default void onCanvasTapped(float worldX, float worldY) {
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
    private int selectedIndex = -1;
    private int pressedIndex = -1;
    private boolean draggingComponent;
    private int dragStartX;
    private int dragStartY;
    private int dragPreviewX;
    private int dragPreviewY;

    public CircDocumentView(Context context) {
        this(context, null);
    }

    public CircDocumentView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public CircDocumentView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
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
        selectedIndex = -1;
        clearDragState();
        needsFit = true;
        if (getWidth() > 0 && getHeight() > 0) {
            fitToContent();
        }
        invalidate();
    }

    /** Replaces the rendered circuit while keeping pan/zoom, used after edits. */
    public void setCircuitKeepViewport(CircProject.Circuit circuit) {
        this.circuit = circuit;
        componentValues.clear();
        if (selectedIndex >= (circuit == null ? 0 : circuit.components().size())) {
            selectedIndex = -1;
        }
        clearDragState();
        needsFit = false;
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
    }

    public void setSelectedIndex(int selectedIndex) {
        this.selectedIndex = selectedIndex;
        invalidate();
    }

    public int selectedIndex() {
        return selectedIndex;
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
        canvas.drawColor(0xff0f172a);
        if (circuit == null) {
            return;
        }
        drawScene(canvas, circuit, componentValues, scale, offsetX, offsetY, paint, text,
                selectedIndex, draggingComponent ? pressedIndex : -1,
                dragPreviewX, dragPreviewY);
    }

    /** Immutable capture of the visible circuit; safe to rasterize off the UI thread. */
    public static final class ExportSnapshot {
        private final CircProject.Circuit circuit;
        private final Map<Integer, Value> values;
        private final RectF bounds;
        private final int width;
        private final int height;

        private ExportSnapshot(CircProject.Circuit circuit, Map<Integer, Value> values,
                RectF bounds, int width, int height) {
            this.circuit = circuit;
            this.values = values;
            this.bounds = bounds;
            this.width = width;
            this.height = height;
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
                target.drawColor(0xff0f172a);
                float renderScale = Math.min(width / bounds.width(), height / bounds.height());
                float offsetX = (width - bounds.width() * renderScale) / 2f
                        - bounds.left * renderScale;
                float offsetY = (height - bounds.height() * renderScale) / 2f
                        - bounds.top * renderScale;
                Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
                Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
                text.setColor(0xffe2e8f0);
                text.setTextAlign(Paint.Align.CENTER);
                drawScene(target, circuit, values, renderScale, offsetX, offsetY, paint, text,
                        -1, -1, 0, 0);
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
                pixelWidth, pixelHeight);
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

    private static void drawScene(Canvas canvas, CircProject.Circuit circuit,
            Map<Integer, Value> values, float scale, float offsetX, float offsetY,
            Paint paint, Paint text, int selectedIndex, int dragIndex,
            int dragX, int dragY) {
        canvas.save();
        canvas.translate(offsetX, offsetY);
        canvas.scale(scale, scale);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2f);
        paint.setColor(0xff64748b);
        for (var wire : circuit.wires()) {
            canvas.drawLine(wire.from().x(), wire.from().y(), wire.to().x(), wire.to().y(), paint);
        }
        for (var i = 0; i < circuit.components().size(); i++) {
            final var component = circuit.components().get(i);
            final boolean dragging = i == dragIndex;
            final int x = dragging ? dragX : component.x();
            final int y = dragging ? dragY : component.y();
            drawComponent(canvas, component, x, y, values.get(i), i == selectedIndex,
                    paint, text);
        }
        canvas.restore();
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
            int pointX, int pointY, Value value, boolean selected, Paint paint, Paint text) {
        boolean pin = "Pin".equals(component.name());
        boolean outputPin = pin && Boolean.parseBoolean(component.attribute("output"));
        RectF bounds = componentBounds(component, pointX, pointY);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(outputPin ? 0xff172554 : pin ? 0xff14532d : 0xff1e293b);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(selected ? 3f : 2f);
        paint.setColor(selected ? 0xff38bdf8 : 0xff94a3b8);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
        paint.setStrokeWidth(2f);
        String label = component.attribute("label");
        if (label == null || label.isEmpty()) {
            label = component.name().replace(" Gate", "");
        }
        if (value != null) {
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
                    pressedIndex = findComponentAt(toWorldX(x), toWorldY(y));
                    if (pressedIndex >= 0) {
                        final var component = circuit.components().get(pressedIndex);
                        dragStartX = component.x();
                        dragStartY = component.y();
                        dragPreviewX = dragStartX;
                        dragPreviewY = dragStartY;
                    }
                }
                return true;
            }
            case MotionEvent.ACTION_POINTER_DOWN -> {
                multiTouch = true;
                moved = true;
                draggingComponent = false;
                pressedIndex = -1;
                return true;
            }
            case MotionEvent.ACTION_MOVE -> {
                if (Math.hypot(x - downX, y - downY) > touchSlop) {
                    moved = true;
                }
                if (moved) {
                    if (editMode && !placementMode && !multiTouch && pressedIndex >= 0
                            && circuit != null && pressedIndex < circuit.components().size()) {
                        draggingComponent = true;
                        dragPreviewX = snapGrid(dragStartX + (x - downX) / scale);
                        dragPreviewY = snapGrid(dragStartY + (y - downY) / scale);
                        invalidate();
                    } else {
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
                final int dragIndex = pressedIndex;
                final int newX = dragPreviewX;
                final int newY = dragPreviewY;
                clearDragState();
                if (!moved && !multiTouch && listener != null) {
                    if (editMode) {
                        if (placementMode) {
                            listener.onCanvasTapped(worldX, worldY);
                        } else if (circuit != null) {
                            final int hit = findComponentAt(worldX, worldY);
                            if (hit >= 0) {
                                listener.onComponentSelected(hit, circuit.components().get(hit));
                            } else {
                                listener.onCanvasTapped(worldX, worldY);
                            }
                        }
                    } else {
                        CircProject.Component pin = findInputPin(worldX, worldY);
                        if (pin != null) {
                            listener.onInputPinTapped(pin);
                        }
                    }
                } else if (wasDragging && !multiTouch && listener != null && dragIndex >= 0) {
                    listener.onComponentMoved(dragIndex, newX, newY);
                }
                return true;
            }
            case MotionEvent.ACTION_CANCEL -> {
                clearDragState();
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
