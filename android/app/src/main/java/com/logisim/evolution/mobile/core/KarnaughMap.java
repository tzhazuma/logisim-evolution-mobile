package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;

/**
 * Pure Karnaugh-map layout over one truth-table output column.
 *
 * <p>Supports 1 to {@link #MAX_VARIABLES} inputs. For {@code n} inputs the first
 * {@code n / 2} inputs (floor) drive rows and the remaining inputs drive columns, so
 * 1 input is a single row of two columns, 2 inputs are 2x2, 3 inputs are 2x4 and
 * 4 inputs are 4x4. Row and column headers both follow reflected Gray-code order.
 *
 * <p>{@code columnValues} is indexed by the matching {@link TruthTable} row index:
 * the first input is the most significant bit and the last input toggles fastest.
 * Each value must be one of {@code 0}, {@code 1}, {@code X}, {@code E}.
 */
public final class KarnaughMap {

    public static final int MAX_VARIABLES = 4;

    private final List<String> inputNames;
    private final List<String> columnValues;
    private final int rowVariableCount;
    private final int columnVariableCount;
    private final int[] rowCodes;
    private final int[] columnCodes;

    public KarnaughMap(List<String> inputNames, List<String> columnValues) {
        if (inputNames == null) {
            throw new IllegalArgumentException("inputNames 不能为空");
        }
        if (inputNames.size() < 1 || inputNames.size() > MAX_VARIABLES) {
            throw new IllegalArgumentException("Karnaugh 图仅支持 1–" + MAX_VARIABLES
                    + " 个输入变量，当前为 " + inputNames.size() + " 个");
        }
        for (final String name : inputNames) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("输入变量名不能为空");
            }
        }
        final int n = inputNames.size();
        final int expected = 1 << n;
        if (columnValues == null || columnValues.size() != expected) {
            throw new IllegalArgumentException("输出列长度应为 " + expected + "，实际为 "
                    + (columnValues == null ? "null" : columnValues.size()));
        }
        for (final String value : columnValues) {
            if (!isCellSymbol(value)) {
                throw new IllegalArgumentException("K 图单元格只支持 0/1/X/E，实际为: " + value);
            }
        }
        this.inputNames = List.copyOf(inputNames);
        this.columnValues = List.copyOf(columnValues);
        this.rowVariableCount = n / 2;
        this.columnVariableCount = n - this.rowVariableCount;
        this.rowCodes = grayOrder(this.rowVariableCount);
        this.columnCodes = grayOrder(this.columnVariableCount);
    }

    public static boolean isSupported(int inputCount) {
        return inputCount >= 1 && inputCount <= MAX_VARIABLES;
    }

    public static boolean isCellSymbol(String symbol) {
        return "0".equals(symbol) || "1".equals(symbol)
                || "X".equals(symbol) || "E".equals(symbol);
    }

    /** Reflected binary Gray-code sequence of {@code bits} bits, MSB first in value order. */
    public static int[] grayOrder(int bits) {
        if (bits < 0 || bits > 16) {
            throw new IllegalArgumentException("Gray 码位数超出范围: " + bits);
        }
        final int count = 1 << bits;
        final int[] order = new int[count];
        for (int i = 0; i < count; i++) {
            order[i] = i ^ (i >>> 1);
        }
        return order;
    }

    /** Formats {@code value} as a fixed-width binary string of {@code bits} bits. */
    public static String formatCode(int value, int bits) {
        if (bits == 0) {
            return "";
        }
        final StringBuilder text = new StringBuilder(bits);
        for (int bit = bits - 1; bit >= 0; bit--) {
            text.append(((value >>> bit) & 1) != 0 ? '1' : '0');
        }
        return text.toString();
    }

    public int variableCount() {
        return inputNames.size();
    }

    public List<String> inputNames() {
        return inputNames;
    }

    public int rowVariableCount() {
        return rowVariableCount;
    }

    public int columnVariableCount() {
        return columnVariableCount;
    }

    public List<String> rowInputNames() {
        return inputNames.subList(0, rowVariableCount);
    }

    public List<String> columnInputNames() {
        return inputNames.subList(rowVariableCount, inputNames.size());
    }

    public int rows() {
        return rowCodes.length;
    }

    public int columns() {
        return columnCodes.length;
    }

    public int[] rowCodes() {
        return rowCodes.clone();
    }

    public int[] columnCodes() {
        return columnCodes.clone();
    }

    /** Gray-code label for a row, zero-padded to the row variable count. */
    public String rowLabel(int row) {
        return formatCode(rowCodes[row], rowVariableCount);
    }

    /** Gray-code label for a column, zero-padded to the column variable count. */
    public String columnLabel(int column) {
        return formatCode(columnCodes[column], columnVariableCount);
    }

    /** Truth-table row index (0..2^n-1) addressed by cell ({@code row}, {@code column}). */
    public int truthTableIndex(int row, int column) {
        if (row < 0 || row >= rows() || column < 0 || column >= columns()) {
            throw new IndexOutOfBoundsException("K 图单元格越界: (" + row + ", " + column + ")");
        }
        return (rowCodes[row] << columnVariableCount) | columnCodes[column];
    }

    /** Output symbol displayed in cell ({@code row}, {@code column}). */
    public String valueAt(int row, int column) {
        return columnValues.get(truthTableIndex(row, column));
    }

    /** All Gray-code labels in row order, for headers and notes. */
    public List<String> rowLabels() {
        final List<String> labels = new ArrayList<>(rows());
        for (int r = 0; r < rows(); r++) {
            labels.add(rowLabel(r));
        }
        return labels;
    }

    /** All Gray-code labels in column order, for headers and notes. */
    public List<String> columnLabels() {
        final List<String> labels = new ArrayList<>(columns());
        for (int c = 0; c < columns(); c++) {
            labels.add(columnLabel(c));
        }
        return labels;
    }
}
