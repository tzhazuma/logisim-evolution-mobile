package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.util.AttributeSet;
import android.view.View;

import com.logisim.evolution.mobile.core.VhdlCore;

import java.util.ArrayList;
import java.util.List;

/** Simple entity block diagram: box with inputs on the left and outputs on the right. */
public final class VhdlEntityDiagramView extends View {

    private static final int COLOR_BOX_FILL = 0xFF111C2E;
    private static final int COLOR_BOX_STROKE = 0xFF38BDF8;
    private static final int COLOR_PIN = 0xFF94A3B8;
    private static final int COLOR_TEXT = 0xFFE2E8F0;
    private static final int COLOR_MUTED = 0xFF64748B;

    private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint pinPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint smallPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF box = new RectF();

    private final List<VhdlStructured.PortRow> left = new ArrayList<>();
    private final List<VhdlStructured.PortRow> right = new ArrayList<>();
    private String entityName = "";

    public VhdlEntityDiagramView(Context context) {
        super(context);
        init();
    }

    public VhdlEntityDiagramView(Context context, AttributeSet attrs) {
        super(context, attrs);
        init();
    }

    private void init() {
        fillPaint.setStyle(Paint.Style.FILL);
        fillPaint.setColor(COLOR_BOX_FILL);
        strokePaint.setStyle(Paint.Style.STROKE);
        strokePaint.setStrokeWidth(2f * getResources().getDisplayMetrics().density);
        strokePaint.setColor(COLOR_BOX_STROKE);
        pinPaint.setStyle(Paint.Style.STROKE);
        pinPaint.setStrokeWidth(1.5f * getResources().getDisplayMetrics().density);
        pinPaint.setColor(COLOR_PIN);
        textPaint.setColor(COLOR_TEXT);
        textPaint.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        smallPaint.setColor(COLOR_MUTED);
        smallPaint.setTextSize(9f * getResources().getDisplayMetrics().scaledDensity);
    }

    public void setState(String entity, List<VhdlStructured.PortRow> ports) {
        entityName = entity == null ? "" : entity;
        left.clear();
        right.clear();
        if (ports != null) {
            for (VhdlStructured.PortRow row : ports) {
                if (row.direction == VhdlCore.Direction.OUT) {
                    right.add(row);
                } else {
                    left.add(row);
                }
            }
        }
        invalidate();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        final int width = MeasureSpec.getSize(widthMeasureSpec);
        final int rows = Math.max(left.size(), right.size());
        final float density = getResources().getDisplayMetrics().density;
        final int desired = Math.max((int) (96 * density), (int) ((rows * 20 + 30) * density));
        final int resolvedHeight = resolveSize(desired, heightMeasureSpec);
        setMeasuredDimension(width, resolvedHeight);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        final float density = getResources().getDisplayMetrics().density;
        final float w = getWidth();
        final float h = getHeight();
        if (w <= 0 || h <= 0) {
            return;
        }
        final float boxW = Math.min(Math.max(w * 0.42f, 110 * density), w - 120 * density);
        final float leftX = (w - boxW) / 2f;
        final float top = 10 * density;
        final float bottom = h - 10 * density;
        box.set(leftX, top, leftX + boxW, bottom);
        canvas.drawRoundRect(box, 8 * density, 8 * density, fillPaint);
        canvas.drawRoundRect(box, 8 * density, 8 * density, strokePaint);

        final float nameY = top + 14 * density;
        canvas.drawText(entityName.isEmpty() ? "entity" : entityName,
                box.centerX() - textPaint.measureText(entityName.isEmpty() ? "entity" : entityName) / 2f,
                nameY, textPaint);

        final float areaTop = nameY + 8 * density;
        final float areaBottom = bottom - 6 * density;
        final float usable = Math.max(1f, areaBottom - areaTop);
        final int maxRows = Math.max(1, Math.max(left.size(), right.size()));
        final float step = Math.min(20 * density, usable / maxRows);

        for (int i = 0; i < left.size(); i++) {
            final float y = areaTop + step * (i + 0.5f);
            final VhdlStructured.PortRow row = left.get(i);
            canvas.drawLine(leftX - 16 * density, y, leftX, y, pinPaint);
            final String label = labelFor(row);
            canvas.drawText(label, leftX - 20 * density - textPaint.measureText(label), y + 4 * density,
                    textPaint);
        }
        for (int i = 0; i < right.size(); i++) {
            final float y = areaTop + step * (i + 0.5f);
            final VhdlStructured.PortRow row = right.get(i);
            canvas.drawLine(leftX + boxW, y, leftX + boxW + 16 * density, y, pinPaint);
            final String label = labelFor(row);
            canvas.drawText(label, leftX + boxW + 20 * density, y + 4 * density, textPaint);
        }
        if (left.isEmpty() && right.isEmpty()) {
            final String empty = "no ports";
            canvas.drawText(empty, box.centerX() - smallPaint.measureText(empty) / 2f,
                    box.centerY() + 3 * density, smallPaint);
        }
    }

    private static String labelFor(VhdlStructured.PortRow row) {
        final String name = row.name == null || row.name.trim().isEmpty()
                ? "?" : row.name.trim();
        if (row.width > 1) {
            return name + "[" + (row.width - 1) + ":0]";
        }
        return name;
    }
}
