package com.logisim.evolution.mobile;

import android.content.Context;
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
    }

    private static final float MIN_SCALE = 0.2f;
    private static final float MAX_SCALE = 4f;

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
        needsFit = true;
        if (getWidth() > 0 && getHeight() > 0) {
            fitToContent();
        }
        invalidate();
    }

    public void setListener(Listener listener) {
        this.listener = listener;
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
            drawComponent(canvas, circuit.components().get(i), componentValues.get(i));
        }
        canvas.restore();
    }

    private void drawComponent(Canvas canvas, CircProject.Component component, Value value) {
        boolean pin = "Pin".equals(component.name());
        boolean outputPin = pin && Boolean.parseBoolean(component.attribute("output"));
        float halfWidth = pin ? 30f : 40f;
        float halfHeight = pin ? 15f : 25f;
        float centerX = component.x();
        float centerY = component.y();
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
        RectF bounds = new RectF(centerX - halfWidth, centerY - halfHeight,
                centerX + halfWidth, centerY + halfHeight);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(outputPin ? 0xff172554 : pin ? 0xff14532d : 0xff1e293b);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(0xff94a3b8);
        canvas.drawRoundRect(bounds, 5f, 5f, paint);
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
        canvas.drawCircle(component.x(), component.y(), 3f, paint);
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
                return true;
            }
            case MotionEvent.ACTION_POINTER_DOWN -> {
                multiTouch = true;
                moved = true;
                return true;
            }
            case MotionEvent.ACTION_MOVE -> {
                if (Math.hypot(x - downX, y - downY) > touchSlop) {
                    moved = true;
                }
                if (moved) {
                    offsetX += x - lastX;
                    offsetY += y - lastY;
                    invalidate();
                }
                lastX = x;
                lastY = y;
                return true;
            }
            case MotionEvent.ACTION_UP -> {
                if (!moved && !multiTouch && listener != null) {
                    CircProject.Component pin = findInputPin(toWorldX(x), toWorldY(y));
                    if (pin != null) {
                        listener.onInputPinTapped(pin);
                    }
                }
                return true;
            }
            default -> {
                return true;
            }
        }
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

    private static float clamp(float value, float min, float max) {
        return Math.max(min, Math.min(max, value));
    }
}
