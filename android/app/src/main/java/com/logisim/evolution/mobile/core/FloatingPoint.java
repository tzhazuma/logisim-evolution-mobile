package com.logisim.evolution.mobile.core;

/**
 * IEEE 754 single- and double-precision operations over {@link Value}.
 *
 * <p>Values are interpreted as raw IEEE 754 bit patterns: the low 32 bits for
 * {@link Precision#SINGLE} and the low 64 bits for {@link Precision#DOUBLE}.
 * Bits above the precision are ignored and missing high bits read as zero, so
 * a narrower value is zero-extended.
 *
 * <p>Every operation that consumes a value which is not fully defined returns
 * an all-{@link Value.Signal#ERROR} value of the result width. Special values
 * follow Java {@code float}/{@code double} semantics: NaN is unordered against
 * every value (including itself), infinities propagate through arithmetic, and
 * {@code +0.0} and {@code -0.0} compare equal while keeping their signs.
 *
 * <p>Double precision is always handled through {@code double} and
 * {@link Double#doubleToRawLongBits(double)} / {@link Double#longBitsToDouble(long)};
 * double bit patterns are never narrowed to a {@code float} or a 32-bit value.
 */
public final class FloatingPoint {

    public static final int FLOAT_WIDTH = 32;
    public static final int DOUBLE_WIDTH = 64;

    /** Result of {@link #compare(float, float)} and the other comparisons: unordered (NaN involved). */
    public static final int COMPARE_UNORDERED = 0;
    /** Result of a comparison: the left operand is numerically smaller. */
    public static final int COMPARE_LESS = 1;
    /** Result of a comparison: the operands are numerically equal ({@code +0.0} equals {@code -0.0}). */
    public static final int COMPARE_EQUAL = 2;
    /** Result of a comparison: the left operand is numerically larger. */
    public static final int COMPARE_GREATER = 3;

    /** Floating-point format width. */
    public enum Precision {
        SINGLE(FLOAT_WIDTH),
        DOUBLE(DOUBLE_WIDTH);

        private final int width;

        Precision(int width) {
            this.width = width;
        }

        public int width() {
            return width;
        }
    }

    private FloatingPoint() {
    }

    // ------------------------------------------------------------------
    // Value <-> float / double
    // ------------------------------------------------------------------

    /**
     * Interprets the low 32 bits of {@code value} as an IEEE 754 single.
     *
     * @throws IllegalArgumentException when {@code value} is {@code null} or not fully defined
     */
    public static float toFloat(Value value) {
        return Float.intBitsToFloat((int) rawBits(requireDeterminate(value), FLOAT_WIDTH));
    }

    /**
     * Interprets the low 64 bits of {@code value} as an IEEE 754 double.
     *
     * @throws IllegalArgumentException when {@code value} is {@code null} or not fully defined
     */
    public static double toDouble(Value value) {
        return Double.longBitsToDouble(rawBits(requireDeterminate(value), DOUBLE_WIDTH));
    }

    /** Returns the raw 32-bit pattern of {@code value} as a {@code Value}. */
    public static Value floatBits(float value) {
        return Value.known(FLOAT_WIDTH, Float.floatToRawIntBits(value) & 0xffff_ffffL);
    }

    /** Returns the raw 64-bit pattern of {@code value} as a {@code Value}. */
    public static Value doubleBits(double value) {
        return Value.known(DOUBLE_WIDTH, Double.doubleToRawLongBits(value));
    }

    // ------------------------------------------------------------------
    // int/long bit conversions
    // ------------------------------------------------------------------

    /** Canonicalizing {@code float} to {@code int} bits ({@link Float#floatToIntBits(float)}). */
    public static int toIntBits(float value) {
        return Float.floatToIntBits(value);
    }

    /** {@code int} bits to {@code float} ({@link Float#intBitsToFloat(int)}). */
    public static float fromIntBits(int bits) {
        return Float.intBitsToFloat(bits);
    }

    /** Canonicalizing {@code double} to {@code long} bits ({@link Double#doubleToLongBits(double)}). */
    public static long toLongBits(double value) {
        return Double.doubleToLongBits(value);
    }

    /** {@code long} bits to {@code double} ({@link Double#longBitsToDouble(long)}). */
    public static double fromLongBits(long bits) {
        return Double.longBitsToDouble(bits);
    }

    /** Canonicalizes a 32-bit pattern, mapping every NaN payload to one NaN pattern. */
    public static Value toIntBits(Value value) {
        final var bits = (int) rawBits(requireDeterminate(value), FLOAT_WIDTH);
        return Value.known(FLOAT_WIDTH, Float.floatToIntBits(Float.intBitsToFloat(bits)) & 0xffff_ffffL);
    }

    /** Interprets a 32-bit pattern as a single, keeping the raw bit pattern. */
    public static Value fromIntBits(Value value) {
        final var bits = (int) rawBits(requireDeterminate(value), FLOAT_WIDTH);
        return floatBits(Float.intBitsToFloat(bits));
    }

    /** Canonicalizes a 64-bit pattern, mapping every NaN payload to one NaN pattern. */
    public static Value toLongBits(Value value) {
        final var bits = rawBits(requireDeterminate(value), DOUBLE_WIDTH);
        return Value.known(DOUBLE_WIDTH, Double.doubleToLongBits(Double.longBitsToDouble(bits)));
    }

    /** Interprets a 64-bit pattern as a double, keeping the raw bit pattern. */
    public static Value fromLongBits(Value value) {
        final var bits = rawBits(requireDeterminate(value), DOUBLE_WIDTH);
        return doubleBits(Double.longBitsToDouble(bits));
    }

    // ------------------------------------------------------------------
    // Classification
    // ------------------------------------------------------------------

    public static boolean isNaN(float value) {
        return Float.isNaN(value);
    }

    public static boolean isNaN(double value) {
        return Double.isNaN(value);
    }

    public static boolean isInfinite(float value) {
        return Float.isInfinite(value);
    }

    public static boolean isInfinite(double value) {
        return Double.isInfinite(value);
    }

    /** Returns {@code true} for both {@code +0.0} and {@code -0.0}. */
    public static boolean isZero(float value) {
        return value == 0.0f;
    }

    /** Returns {@code true} for both {@code +0.0} and {@code -0.0}. */
    public static boolean isZero(double value) {
        return value == 0.0;
    }

    /** Returns {@code true} for non-zero magnitudes below the smallest normal. */
    public static boolean isSubnormal(float value) {
        return value != 0.0f && Math.abs(value) < Float.MIN_NORMAL;
    }

    /** Returns {@code true} for non-zero magnitudes below the smallest normal. */
    public static boolean isSubnormal(double value) {
        return value != 0.0 && Math.abs(value) < Double.MIN_NORMAL;
    }

    /** Returns {@link Value#TRUE}/{@link Value#FALSE}, or {@link Value#ERROR} when undefined. */
    public static Value isNaN(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.ERROR;
        }
        return bool(precision == Precision.SINGLE ? isNaN(toFloat(value)) : isNaN(toDouble(value)));
    }

    /** Returns {@link Value#TRUE}/{@link Value#FALSE}, or {@link Value#ERROR} when undefined. */
    public static Value isInfinite(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.ERROR;
        }
        return bool(precision == Precision.SINGLE ? isInfinite(toFloat(value)) : isInfinite(toDouble(value)));
    }

    /** Returns {@link Value#TRUE}/{@link Value#FALSE}, or {@link Value#ERROR} when undefined. */
    public static Value isZero(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.ERROR;
        }
        return bool(precision == Precision.SINGLE ? isZero(toFloat(value)) : isZero(toDouble(value)));
    }

    /** Returns {@link Value#TRUE}/{@link Value#FALSE}, or {@link Value#ERROR} when undefined. */
    public static Value isSubnormal(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.ERROR;
        }
        return bool(precision == Precision.SINGLE
                ? isSubnormal(toFloat(value))
                : isSubnormal(toDouble(value)));
    }

    // ------------------------------------------------------------------
    // Arithmetic
    // ------------------------------------------------------------------

    /** Adds two floats; the result is the precision's width. */
    public static Value add(Value a, Value b, Precision precision) {
        if (!isDeterminate(a) || !isDeterminate(b)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(toFloat(a) + toFloat(b))
                : doubleBits(toDouble(a) + toDouble(b));
    }

    /** Subtracts {@code b} from {@code a}; the result is the precision's width. */
    public static Value subtract(Value a, Value b, Precision precision) {
        if (!isDeterminate(a) || !isDeterminate(b)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(toFloat(a) - toFloat(b))
                : doubleBits(toDouble(a) - toDouble(b));
    }

    /** Multiplies two floats; the result is the precision's width. */
    public static Value multiply(Value a, Value b, Precision precision) {
        if (!isDeterminate(a) || !isDeterminate(b)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(toFloat(a) * toFloat(b))
                : doubleBits(toDouble(a) * toDouble(b));
    }

    /**
     * Divides {@code a} by {@code b}; the result is the precision's width.
     * Division by zero follows IEEE 754: a non-zero dividend yields an
     * infinity, {@code 0 / 0} yields NaN.
     */
    public static Value divide(Value a, Value b, Precision precision) {
        if (!isDeterminate(a) || !isDeterminate(b)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(toFloat(a) / toFloat(b))
                : doubleBits(toDouble(a) / toDouble(b));
    }

    /**
     * Two-bit comparison code: {@link #COMPARE_UNORDERED} (NaN involved),
     * {@link #COMPARE_LESS}, {@link #COMPARE_EQUAL} or {@link #COMPARE_GREATER}.
     * Returns an all-{@code E} value of width 2 when either operand is undefined.
     */
    public static Value compare(Value a, Value b, Precision precision) {
        if (!isDeterminate(a) || !isDeterminate(b)) {
            return Value.error(2);
        }
        return Value.known(2, precision == Precision.SINGLE
                ? compare(toFloat(a), toFloat(b))
                : compare(toDouble(a), toDouble(b)));
    }

    /** Numeric comparison; returns an int in {@code 0..3} (see the {@code COMPARE_*} constants). */
    public static int compare(float a, float b) {
        if (Float.isNaN(a) || Float.isNaN(b)) {
            return COMPARE_UNORDERED;
        }
        if (a == b) {
            return COMPARE_EQUAL;
        }
        return a < b ? COMPARE_LESS : COMPARE_GREATER;
    }

    /** Numeric comparison; returns an int in {@code 0..3} (see the {@code COMPARE_*} constants). */
    public static int compare(double a, double b) {
        if (Double.isNaN(a) || Double.isNaN(b)) {
            return COMPARE_UNORDERED;
        }
        if (a == b) {
            return COMPARE_EQUAL;
        }
        return a < b ? COMPARE_LESS : COMPARE_GREATER;
    }

    /** Flips the sign bit, preserving NaN payloads. */
    public static float negate(float value) {
        return Float.intBitsToFloat(Float.floatToRawIntBits(value) ^ 0x8000_0000);
    }

    /** Flips the sign bit, preserving NaN payloads. */
    public static double negate(double value) {
        return Double.longBitsToDouble(Double.doubleToRawLongBits(value) ^ 0x8000_0000_0000_0000L);
    }

    /** Clears the sign bit, mapping {@code -0.0} to {@code +0.0}. */
    public static float abs(float value) {
        return Float.intBitsToFloat(Float.floatToRawIntBits(value) & 0x7fff_ffff);
    }

    /** Clears the sign bit, mapping {@code -0.0} to {@code +0.0}. */
    public static double abs(double value) {
        return Double.longBitsToDouble(Double.doubleToRawLongBits(value) & 0x7fff_ffff_ffff_ffffL);
    }

    /** Negates the value, preserving NaN payloads. */
    public static Value negate(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(negate(toFloat(value)))
                : doubleBits(negate(toDouble(value)));
    }

    /** Absolute value; {@code -0.0} becomes {@code +0.0}. */
    public static Value abs(Value value, Precision precision) {
        if (!isDeterminate(value)) {
            return Value.error(precision.width());
        }
        return precision == Precision.SINGLE
                ? floatBits(abs(toFloat(value)))
                : doubleBits(abs(toDouble(value)));
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    private static Value bool(boolean flag) {
        return flag ? Value.TRUE : Value.FALSE;
    }

    private static boolean isDeterminate(Value value) {
        if (value == null) {
            return false;
        }
        for (var i = 0; i < value.width(); i++) {
            if (!value.get(i).isKnown()) {
                return false;
            }
        }
        return true;
    }

    private static Value requireDeterminate(Value value) {
        if (!isDeterminate(value)) {
            throw new IllegalArgumentException("floating-point operand must be fully defined");
        }
        return value;
    }

    /** Collects the low {@code width} known bits into a raw pattern. */
    private static long rawBits(Value value, int width) {
        var bits = 0L;
        final var count = Math.min(width, value.width());
        for (var i = 0; i < count; i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                bits |= 1L << i;
            }
        }
        return bits;
    }
}
