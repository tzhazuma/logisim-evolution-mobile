package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.util.AttributeSet;
import android.view.View;

import com.logisim.evolution.mobile.core.KarnaughMap;

/** Native-drawn Karnaugh map for one truth-table output column. */
public final class KarnaughView extends View {

    private KarnaughMap map;
    private String outputName = "";

    private final float density;
    private final Paint titlePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint subtitlePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint headerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint codePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint symbolPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint footerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint headerFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint cellFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();

    private final int colorAccent;
    private final int colorGrid;
    private final int colorOne;
    private final int colorZero;
    private final int colorX;
    private final int colorE;

    public KarnaughView(Context context) {
        this(context, null);
    }

    public KarnaughView(Context context, AttributeSet attrs) {
        super(context, attrs);
        density = context.getResources().getDisplayMetrics().density;
        colorAccent = context.getColor(R.color.accent);
        colorGrid = context.getColor(R.color.panel_stroke);
        colorOne = context.getColor(R.color.signal_one);
        colorZero = context.getColor(R.color.signal_zero);
        colorX = context.getColor(R.color.signal_x);
        colorE = context.getColor(R.color.signal_e);
        final int colorPrimary = context.getColor(R.color.text_primary);
        final int colorSecondary = context.getColor(R.color.text_secondary);
        final int colorPanel = context.getColor(R.color.panel);
        final int colorCell = context.getColor(R.color.panel_dark);

        setBackgroundColor(context.getColor(R.color.canvas_bg));

        titlePaint.setColor(colorAccent);
        titlePaint.setTextSize(sp(14));
        titlePaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        titlePaint.setTextAlign(Paint.Align.LEFT);

        subtitlePaint.setColor(colorSecondary);
        subtitlePaint.setTextSize(sp(11));
        subtitlePaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL));
        subtitlePaint.setTextAlign(Paint.Align.LEFT);

        headerPaint.setColor(colorAccent);
        headerPaint.setTextSize(sp(12));
        headerPaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        headerPaint.setTextAlign(Paint.Align.CENTER);

        codePaint.setColor(colorPrimary);
        codePaint.setTextSize(sp(13));
        codePaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        codePaint.setTextAlign(Paint.Align.CENTER);

        symbolPaint.setTextSize(sp(17));
        symbolPaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.BOLD));
        symbolPaint.setTextAlign(Paint.Align.CENTER);

        footerPaint.setColor(colorSecondary);
        footerPaint.setTextSize(sp(10));
        footerPaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL));
        footerPaint.setTextAlign(Paint.Align.LEFT);

        gridPaint.setColor(colorGrid);
        gridPaint.setStyle(Paint.Style.STROKE);
        gridPaint.setStrokeWidth(dp(1.2f));

        headerFillPaint.setColor(colorPanel);
        headerFillPaint.setStyle(Paint.Style.FILL);

        cellFillPaint.setColor(colorCell);
        cellFillPaint.setStyle(Paint.Style.FILL);
    }

    /** Sets the map to draw; {@code outputName} labels the selected output column. */
    public void setMap(KarnaughMap map, String outputName) {
        this.map = map;
        this.outputName = outputName == null ? "" : outputName;
        requestLayout();
        invalidate();
    }

    public void clearMap() {
        map = null;
        outputName = "";
        requestLayout();
        invalidate();
    }

    private float dp(float value) {
        return value * density;
    }

    private float sp(float value) {
        return value * getResources().getConfiguration().fontScale * density;
    }

    private float pad() {
        return dp(10);
    }

    private float titleHeight() {
        return dp(46);
    }

    private float headerHeight() {
        return dp(46);
    }

    private float footerHeight() {
        return dp(24);
    }

    private float cellSize() {
        return dp(56);
    }

    private float rowHeaderWidth(KarnaughMap current) {
        float widest = dp(44);
        for (int r = 0; r < current.rows(); r++) {
            widest = Math.max(widest, codePaint.measureText(current.rowLabel(r)));
            widest = Math.max(widest, headerPaint.measureText(String.join(" ",
                    current.rowInputNames())));
        }
        return widest + dp(20);
    }

    private String titleText() {
        return "输出 " + outputName;
    }

    private String variableText() {
        if (map == null) {
            return "";
        }
        final String rowPart = map.rowVariableCount() == 0
                ? "（单行）" : String.join(", ", map.rowInputNames());
        final String colPart = String.join(", ", map.columnInputNames());
        return "行: " + rowPart + "  |  列: " + colPart;
    }

    private String footerText() {
        if (map == null) {
            return "";
        }
        final StringBuilder text = new StringBuilder("Gray 顺序");
        if (map.rowVariableCount() > 0) {
            text.append("  行: ").append(String.join(" ", map.rowLabels()));
        }
        text.append("  列: ").append(String.join(" ", map.columnLabels()));
        return text.toString();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        if (map == null) {
            setMeasuredDimension(resolveSize((int) dp(200), widthMeasureSpec),
                    resolveSize((int) dp(100), heightMeasureSpec));
            return;
        }
        final float gridWidth = rowHeaderWidth(map) + map.columns() * cellSize();
        final float footerWidth = footerPaint.measureText(footerText());
        final float width = pad() * 2 + Math.max(gridWidth, footerWidth);
        final float height = pad() * 2 + titleHeight() + headerHeight()
                + map.rows() * cellSize() + footerHeight();
        setMeasuredDimension(resolveSize((int) Math.ceil(width), widthMeasureSpec),
                resolveSize((int) Math.ceil(height), heightMeasureSpec));
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (map == null) {
            return;
        }
        final float pad = pad();
        final float titleH = titleHeight();
        final float headerH = headerHeight();
        final float cell = cellSize();
        final float rowHeaderW = rowHeaderWidth(map);
        final float gridLeft = pad + rowHeaderW;
        final float gridTop = pad + titleH + headerH;
        final float gridRight = gridLeft + map.columns() * cell;
        final float gridBottom = gridTop + map.rows() * cell;

        // Title and variable legend.
        final float titleBaseline = pad + titlePaint.getTextSize();
        canvas.drawText(titleText(), pad, titleBaseline, titlePaint);
        canvas.drawText(variableText(), pad, pad + titleH - dp(6), subtitlePaint);

        // Header background.
        canvas.drawRect(pad, pad + titleH, gridRight, gridBottom, headerFillPaint);

        // Corner cell: column variable names.
        final String colNames = String.join(" ", map.columnInputNames());
        canvas.drawText(colNames, pad + rowHeaderW / 2f,
                pad + titleH + headerH / 2f + codePaint.getTextSize() / 3f, headerPaint);

        // Column codes.
        for (int c = 0; c < map.columns(); c++) {
            final float cx = gridLeft + (c + 0.5f) * cell;
            final float cy = pad + titleH + headerH / 2f + codePaint.getTextSize() / 3f;
            canvas.drawText(map.columnLabel(c), cx, cy, codePaint);
        }

        // Row codes.
        for (int r = 0; r < map.rows(); r++) {
            final float cx = pad + rowHeaderW / 2f;
            final float cy = gridTop + (r + 0.5f) * cell + codePaint.getTextSize() / 3f;
            canvas.drawText(map.rowLabel(r), cx, cy, codePaint);
        }

        // Cells.
        final float inset = dp(3);
        final float radius = dp(4);
        for (int r = 0; r < map.rows(); r++) {
            for (int c = 0; c < map.columns(); c++) {
                final String symbol = map.valueAt(r, c);
                final float left = gridLeft + c * cell;
                final float top = gridTop + r * cell;
                rect.set(left + inset, top + inset, left + cell - inset, top + cell - inset);
                canvas.drawRoundRect(rect, radius, radius, cellFillPaint);
                symbolPaint.setColor(colorFor(symbol));
                final float cx = left + cell / 2f;
                final float cy = top + cell / 2f + symbolPaint.getTextSize() / 3f;
                canvas.drawText(symbol, cx, cy, symbolPaint);
                rect.set(left, top, left + cell, top + cell);
                canvas.drawRect(rect, gridPaint);
            }
        }

        // Outer grid and header separators.
        canvas.drawRect(gridLeft, pad + titleH, gridRight, gridBottom, gridPaint);
        canvas.drawRect(pad, pad + titleH, gridRight, gridBottom, gridPaint);
        canvas.drawLine(pad, gridTop, gridRight, gridTop, gridPaint);
        canvas.drawLine(gridLeft, pad + titleH, gridLeft, gridBottom, gridPaint);

        // Footer with Gray order.
        final float footerBaseline = gridBottom + footerHeight() - dp(6);
        canvas.drawText(footerText(), pad, footerBaseline, footerPaint);
    }

    private int colorFor(String symbol) {
        switch (symbol) {
            case "1":
                return colorOne;
            case "0":
                return colorZero;
            case "X":
                return colorX;
            case "E":
                return colorE;
            default:
                return Color.WHITE;
        }
    }
}
