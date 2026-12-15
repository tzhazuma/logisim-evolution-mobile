package com.logisim.evolution.mobile;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;

import com.logisim.evolution.mobile.core.KarnaughGrouper;
import com.logisim.evolution.mobile.core.KarnaughMap;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Native-drawn Karnaugh map for one truth-table output column. */
public final class KarnaughView extends View {

    private static final int[] GROUP_COLORS = {
            Color.parseColor("#38bdf8"),
            Color.parseColor("#4ade80"),
            Color.parseColor("#fbbf24"),
            Color.parseColor("#f472b6"),
            Color.parseColor("#a78bfa"),
            Color.parseColor("#fb923c"),
            Color.parseColor("#2dd4bf"),
            Color.parseColor("#f87171")
    };

    private KarnaughMap map;
    private String outputName = "";
    private KarnaughGrouper.Result grouping;
    private int selectedGroup = -1;
    private int[] rowForTruth = new int[0];
    private int[] colForTruth = new int[0];

    private final float density;
    private final Paint titlePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint subtitlePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint headerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint codePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint symbolPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint footerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint legendPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint groupStrokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint headerFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint cellFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint groupFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();

    private final int colorAccent;
    private final int colorGrid;
    private final int colorOne;
    private final int colorZero;
    private final int colorX;
    private final int colorE;
    private final int colorPrimary;
    private final int colorSecondary;
    private final int colorPanel;

    private final List<float[]> legendBounds = new ArrayList<>();
    private float lastGridLeft;
    private float lastGridTop;
    private float lastCellSize;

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
        colorPrimary = context.getColor(R.color.text_primary);
        colorSecondary = context.getColor(R.color.text_secondary);
        colorPanel = context.getColor(R.color.panel);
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

        legendPaint.setColor(colorPrimary);
        legendPaint.setTextSize(sp(11));
        legendPaint.setTypeface(Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL));
        legendPaint.setTextAlign(Paint.Align.LEFT);

        gridPaint.setColor(colorGrid);
        gridPaint.setStyle(Paint.Style.STROKE);
        gridPaint.setStrokeWidth(dp(1.2f));

        groupStrokePaint.setStyle(Paint.Style.STROKE);
        groupStrokePaint.setStrokeCap(Paint.Cap.ROUND);

        groupFillPaint.setStyle(Paint.Style.FILL);

        headerFillPaint.setColor(colorPanel);
        headerFillPaint.setStyle(Paint.Style.FILL);

        cellFillPaint.setColor(colorCell);
        cellFillPaint.setStyle(Paint.Style.FILL);
    }

    /** Sets the map to draw; {@code outputName} labels the selected output column. */
    public void setMap(KarnaughMap map, String outputName) {
        this.map = map;
        this.outputName = outputName == null ? "" : outputName;
        this.selectedGroup = -1;
        this.grouping = null;
        this.rowForTruth = new int[0];
        this.colForTruth = new int[0];
        if (map != null) {
            final int total = 1 << map.variableCount();
            final String[] values = new String[total];
            rowForTruth = new int[total];
            colForTruth = new int[total];
            for (int r = 0; r < map.rows(); r++) {
                for (int c = 0; c < map.columns(); c++) {
                    final int truth = map.truthTableIndex(r, c);
                    values[truth] = map.valueAt(r, c);
                    rowForTruth[truth] = r;
                    colForTruth[truth] = c;
                }
            }
            try {
                grouping = KarnaughGrouper.group(map.inputNames(), Arrays.asList(values));
            } catch (IllegalArgumentException error) {
                grouping = null;
            }
        }
        legendBounds.clear();
        updateDescription();
        requestLayout();
        invalidate();
    }

    public void clearMap() {
        map = null;
        outputName = "";
        grouping = null;
        selectedGroup = -1;
        rowForTruth = new int[0];
        colForTruth = new int[0];
        legendBounds.clear();
        requestLayout();
        invalidate();
    }

    /** Index of the currently selected group, or {@code -1}. */
    public int selectedGroupIndex() {
        return selectedGroup;
    }

    /** Number of selected prime-implicant groups currently shown for the map. */
    public int groupCount() {
        return grouping == null ? 0 : grouping.groupCount();
    }

    /** Product term of group {@code index}, or {@code ""} when out of range. */
    public String groupTerm(int index) {
        if (grouping == null || index < 0 || index >= grouping.groupCount()) {
            return "";
        }
        return grouping.groups().get(index).term();
    }

    /** Selects {@code index}, or clears the selection when it is already selected. */
    public void toggleGroup(int index) {
        if (grouping == null || index < 0 || index >= grouping.groupCount()) {
            selectedGroup = -1;
        } else {
            selectedGroup = selectedGroup == index ? -1 : index;
        }
        updateDescription();
        invalidate();
    }

    private void updateDescription() {
        final StringBuilder description = new StringBuilder();
        description.append("K 图 输出 ").append(outputName);
        if (grouping != null) {
            description.append(" SOP ").append(grouping.expression());
            if (selectedGroup >= 0 && selectedGroup < grouping.groupCount()) {
                description.append(" 选中 ").append(grouping.groups().get(selectedGroup).term());
            }
        }
        setContentDescription(description.toString());
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (map == null) {
            return super.onTouchEvent(event);
        }
        if (event.getAction() != MotionEvent.ACTION_UP) {
            return true;
        }
        final float x = event.getX();
        final float y = event.getY();
        for (int i = 0; i < legendBounds.size(); i++) {
            final float[] bounds = legendBounds.get(i);
            if (x >= bounds[0] && x <= bounds[2] && y >= bounds[1] && y <= bounds[3]) {
                toggleGroup(i);
                performClick();
                return true;
            }
        }
        if (lastCellSize > 0f) {
            final int col = (int) Math.floor((x - lastGridLeft) / lastCellSize);
            final int row = (int) Math.floor((y - lastGridTop) / lastCellSize);
            if (row >= 0 && row < map.rows() && col >= 0 && col < map.columns()) {
                selectFromCell(row, col);
                performClick();
                return true;
            }
        }
        return true;
    }

    @Override
    public boolean performClick() {
        super.performClick();
        return true;
    }

    private void selectFromCell(int row, int col) {
        if (grouping == null) {
            return;
        }
        final int truth = map.truthTableIndex(row, col);
        final List<Integer> covering = new ArrayList<>();
        for (final KarnaughGrouper.Group group : grouping.groups()) {
            if (group.coversCell(truth)) {
                covering.add(group.index());
            }
        }
        if (covering.isEmpty()) {
            selectedGroup = -1;
        } else {
            final int pos = covering.indexOf(selectedGroup);
            if (pos < 0) {
                selectedGroup = covering.get(0);
            } else if (pos + 1 < covering.size()) {
                selectedGroup = covering.get(pos + 1);
            } else {
                selectedGroup = -1;
            }
        }
        updateDescription();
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

    private float cellSize() {
        return dp(56);
    }

    private float legendLineHeight() {
        return dp(24);
    }

    private float legendHeight() {
        if (grouping == null || grouping.groupCount() == 0) {
            return 0f;
        }
        return grouping.groupCount() * legendLineHeight();
    }

    private float footerHeight() {
        return dp(76) + legendHeight();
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

    private String sopText() {
        if (map == null || grouping == null) {
            return "";
        }
        final String expression = grouping.groupCount() == 0
                ? "0（无包含 1 的组）" : grouping.expression();
        final String dontCare = grouping.hasDontCares() ? "  （X 按无关项参与合并）" : "";
        return "SOP: " + expression + dontCare;
    }

    private String selectionText() {
        if (map == null || grouping == null) {
            return "";
        }
        if (grouping.groupCount() == 0) {
            return "没有可选的素蕴含项组";
        }
        if (selectedGroup < 0 || selectedGroup >= grouping.groupCount()) {
            return "点击组标签或单元格选择/取消组";
        }
        final KarnaughGrouper.Group group = grouping.groups().get(selectedGroup);
        return "选中组 " + (selectedGroup + 1) + ": " + group.term()
                + "（" + group.cellCount() + " 格）";
    }

    private String legendText(int index) {
        final KarnaughGrouper.Group group = grouping.groups().get(index);
        return "[" + (index + 1) + "] " + group.term();
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        if (map == null) {
            setMeasuredDimension(resolveSize((int) dp(200), widthMeasureSpec),
                    resolveSize((int) dp(100), heightMeasureSpec));
            return;
        }
        final float gridWidth = rowHeaderWidth(map) + map.columns() * cellSize();
        float footerWidth = Math.max(footerPaint.measureText(footerText()),
                Math.max(footerPaint.measureText(sopText()),
                        footerPaint.measureText(selectionText())));
        if (grouping != null) {
            for (int i = 0; i < grouping.groupCount(); i++) {
                footerWidth = Math.max(footerWidth, legendPaint.measureText(legendText(i)) + dp(32));
            }
        }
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
        lastGridLeft = gridLeft;
        lastGridTop = gridTop;
        lastCellSize = cell;
        legendBounds.clear();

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

        // Cell backgrounds.
        final float inset = dp(3);
        final float radius = dp(4);
        for (int r = 0; r < map.rows(); r++) {
            for (int c = 0; c < map.columns(); c++) {
                final float left = gridLeft + c * cell;
                final float top = gridTop + r * cell;
                rect.set(left + inset, top + inset, left + cell - inset, top + cell - inset);
                canvas.drawRoundRect(rect, radius, radius, cellFillPaint);
            }
        }

        // Prime-implicant group fills.
        if (grouping != null) {
            groupFillPaint.setStyle(Paint.Style.FILL);
            for (final KarnaughGrouper.Group group : grouping.groups()) {
                final int color = GROUP_COLORS[group.index() % GROUP_COLORS.length];
                final int alpha = selectedGroup < 0 || selectedGroup == group.index() ? 72 : 28;
                groupFillPaint.setColor(withAlpha(color, alpha));
                for (final int truth : group.cells()) {
                    final int r = rowForTruth[truth];
                    final int c = colForTruth[truth];
                    final float left = gridLeft + c * cell;
                    final float top = gridTop + r * cell;
                    rect.set(left + inset, top + inset, left + cell - inset, top + cell - inset);
                    canvas.drawRoundRect(rect, radius, radius, groupFillPaint);
                }
            }
        }

        // Cell symbols and grid lines.
        for (int r = 0; r < map.rows(); r++) {
            for (int c = 0; c < map.columns(); c++) {
                final String symbol = map.valueAt(r, c);
                final float left = gridLeft + c * cell;
                final float top = gridTop + r * cell;
                symbolPaint.setColor(colorFor(symbol));
                final float cx = left + cell / 2f;
                final float cy = top + cell / 2f + symbolPaint.getTextSize() / 3f;
                canvas.drawText(symbol, cx, cy, symbolPaint);
                rect.set(left, top, left + cell, top + cell);
                canvas.drawRect(rect, gridPaint);
            }
        }

        // Prime-implicant group borders (toroidal adjacency handles wrap-around groups).
        if (grouping != null) {
            groupStrokePaint.setStyle(Paint.Style.STROKE);
            for (final KarnaughGrouper.Group group : grouping.groups()) {
                final int color = GROUP_COLORS[group.index() % GROUP_COLORS.length];
                final boolean active = selectedGroup == group.index();
                final boolean dimmed = selectedGroup >= 0 && !active;
                groupStrokePaint.setColor(withAlpha(color, dimmed ? 120 : 255));
                groupStrokePaint.setStrokeWidth(active ? dp(3f) : dp(1.8f));
                for (final int truth : group.cells()) {
                    final int r = rowForTruth[truth];
                    final int c = colForTruth[truth];
                    final float left = gridLeft + c * cell;
                    final float top = gridTop + r * cell;
                    final float right = left + cell;
                    final float bottom = top + cell;
                    if (!groupCoversNeighbor(group, r - 1, c)) {
                        canvas.drawLine(left, top, right, top, groupStrokePaint);
                    }
                    if (!groupCoversNeighbor(group, r + 1, c)) {
                        canvas.drawLine(left, bottom, right, bottom, groupStrokePaint);
                    }
                    if (!groupCoversNeighbor(group, r, c - 1)) {
                        canvas.drawLine(left, top, left, bottom, groupStrokePaint);
                    }
                    if (!groupCoversNeighbor(group, r, c + 1)) {
                        canvas.drawLine(right, top, right, bottom, groupStrokePaint);
                    }
                }
            }
        }

        // Outer grid and header separators.
        canvas.drawRect(gridLeft, pad + titleH, gridRight, gridBottom, gridPaint);
        canvas.drawRect(pad, pad + titleH, gridRight, gridBottom, gridPaint);
        canvas.drawLine(pad, gridTop, gridRight, gridTop, gridPaint);
        canvas.drawLine(gridLeft, pad + titleH, gridLeft, gridBottom, gridPaint);

        // Footer with Gray order, SOP and group selection.
        final float grayBaseline = gridBottom + dp(17);
        canvas.drawText(footerText(), pad, grayBaseline, footerPaint);
        canvas.drawText(sopText(), pad, grayBaseline + dp(19), footerPaint);
        canvas.drawText(selectionText(), pad, grayBaseline + dp(38), footerPaint);

        if (grouping != null) {
            final float legendTop = gridBottom + dp(66);
            for (int i = 0; i < grouping.groupCount(); i++) {
                final int color = GROUP_COLORS[i % GROUP_COLORS.length];
                final boolean selected = selectedGroup == i;
                final float top = legendTop + i * legendLineHeight();
                final float chipWidth = legendPaint.measureText(legendText(i)) + dp(26);
                rect.set(pad, top, pad + chipWidth, top + dp(20));
                groupFillPaint.setColor(withAlpha(color, selected ? 90 : 36));
                canvas.drawRoundRect(rect, dp(6), dp(6), groupFillPaint);
                groupStrokePaint.setColor(color);
                groupStrokePaint.setStrokeWidth(selected ? dp(2.4f) : dp(1.2f));
                canvas.drawRoundRect(rect, dp(6), dp(6), groupStrokePaint);
                legendPaint.setColor(selected ? colorPrimary : colorSecondary);
                canvas.drawText(legendText(i), pad + dp(10),
                        top + dp(14.5f), legendPaint);
                legendBounds.add(new float[]{pad, top, pad + chipWidth, top + dp(20)});
            }
        }
    }

    private boolean groupCoversNeighbor(KarnaughGrouper.Group group, int row, int col) {
        final int r = (row + map.rows()) % map.rows();
        final int c = (col + map.columns()) % map.columns();
        return group.coversCell(map.truthTableIndex(r, c));
    }

    private static int withAlpha(int color, int alpha) {
        return (color & 0x00FFFFFF) | ((alpha & 0xFF) << 24);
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
