package com.logisim.evolution.mobile.core;

/**
 * Bit-serial arithmetic over {@link Value}. Operands may have different widths;
 * the shorter one is zero-extended (or sign-extended for signed comparison).
 * No operation converts a value to {@code long}.
 */
public final class Arithmetic {

    private Arithmetic() {
    }

    /**
     * Adds two values. The result is one bit wider than the widest operand and
     * carries the final carry-out in its most significant bit. When the widest
     * operand already has {@link Value#MAX_WIDTH} bits the carry-out cannot be
     * represented and is dropped.
     *
     * @param carryIn single-bit carry in, may be {@code null} for {@code 0}
     */
    public static Value add(Value a, Value b, Value carryIn) {
        final var in = requireBit(carryIn, "carryIn");
        final var width = Math.max(a.width(), b.width());
        if (hasUnknown(a) || hasUnknown(b) || hasUnknown(in)) {
            return Value.error(resultWidth(width));
        }
        var result = Value.known(resultWidth(width), 0L);
        var carry = in.get(0) == Value.Signal.TRUE;
        for (var i = 0; i < width; i++) {
            final var x = bit(a, i);
            final var y = bit(b, i);
            final var sum = x ^ y ^ carry;
            result = result.set(i, sum ? Value.Signal.TRUE : Value.Signal.FALSE);
            carry = (x && y) || (x && carry) || (y && carry);
        }
        if (width < Value.MAX_WIDTH) {
            result = result.set(width, carry ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    /**
     * Computes {@code a - b - borrowIn}. The result is one bit wider than the
     * widest operand and holds the final borrow-out in its most significant
     * bit ({@code 1} means a borrow occurred). The widened bit is dropped when
     * the widest operand already has {@link Value#MAX_WIDTH} bits.
     *
     * @param borrowIn single-bit borrow in, may be {@code null} for {@code 0}
     */
    public static Value subtract(Value a, Value b, Value borrowIn) {
        final var in = requireBit(borrowIn, "borrowIn");
        final var width = Math.max(a.width(), b.width());
        if (hasUnknown(a) || hasUnknown(b) || hasUnknown(in)) {
            return Value.error(resultWidth(width));
        }
        var result = Value.known(resultWidth(width), 0L);
        var borrow = in.get(0) == Value.Signal.TRUE;
        for (var i = 0; i < width; i++) {
            final var x = bit(a, i);
            final var y = bit(b, i);
            final var diff = x ^ y ^ borrow;
            result = result.set(i, diff ? Value.Signal.TRUE : Value.Signal.FALSE);
            borrow = (!x && y) || ((x == y) && borrow);
        }
        if (width < Value.MAX_WIDTH) {
            result = result.set(width, borrow ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    /**
     * Unsigned comparison. Returns {@link Value#TRUE} when {@code a < b},
     * otherwise {@link Value#FALSE}.
     */
    public static Value compareUnsigned(Value a, Value b) {
        if (hasUnknown(a) || hasUnknown(b)) {
            return Value.ERROR;
        }
        final var width = Math.max(a.width(), b.width());
        for (var i = width - 1; i >= 0; i--) {
            if (bit(a, i) != bit(b, i)) {
                return bit(a, i) ? Value.FALSE : Value.TRUE;
            }
        }
        return Value.FALSE;
    }

    /**
     * Two's-complement comparison. Returns {@link Value#TRUE} when {@code a < b},
     * otherwise {@link Value#FALSE}. Operands are sign-extended to the widest width.
     */
    public static Value compareSigned(Value a, Value b) {
        if (hasUnknown(a) || hasUnknown(b)) {
            return Value.ERROR;
        }
        final var width = Math.max(a.width(), b.width());
        for (var i = width - 1; i >= 0; i--) {
            if (signedBit(a, i) != signedBit(b, i)) {
                return signedBit(a, i) ? Value.FALSE : Value.TRUE;
            }
        }
        return Value.FALSE;
    }

    /**
     * Shifts {@code value} left by {@code distance} bits. The result keeps the
     * original width; vacated low bits are zero.
     */
    public static Value shiftLeft(Value value, int distance) {
        checkDistance(distance);
        if (hasUnknown(value)) {
            return Value.error(value.width());
        }
        var result = Value.known(value.width(), 0L);
        for (var i = value.width() - 1; i >= 0; i--) {
            final var source = i - distance;
            final var on = source >= 0 && bit(value, source);
            result = result.set(i, on ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    /**
     * Shifts {@code value} right by {@code distance} bits, filling vacated high
     * bits with zero. The result keeps the original width.
     */
    public static Value shiftRightLogical(Value value, int distance) {
        checkDistance(distance);
        if (hasUnknown(value)) {
            return Value.error(value.width());
        }
        var result = Value.known(value.width(), 0L);
        for (var i = 0; i < value.width(); i++) {
            final var source = i + distance;
            final var on = source < value.width() && bit(value, source);
            result = result.set(i, on ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    /**
     * Shifts {@code value} right by {@code distance} bits, replicating the sign
     * bit into vacated high bits. The result keeps the original width.
     */
    public static Value shiftRightArithmetic(Value value, int distance) {
        checkDistance(distance);
        if (hasUnknown(value)) {
            return Value.error(value.width());
        }
        final var sign = bit(value, value.width() - 1);
        var result = Value.known(value.width(), 0L);
        for (var i = 0; i < value.width(); i++) {
            final var source = i + distance;
            final var on = source < value.width() ? bit(value, source) : sign;
            result = result.set(i, on ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    private static Value requireBit(Value value, String name) {
        if (value == null) {
            return Value.FALSE;
        }
        if (value.width() != 1) {
            throw new IllegalArgumentException(name + " must be a single-bit value");
        }
        return value;
    }

    private static int resultWidth(int operandWidth) {
        return operandWidth < Value.MAX_WIDTH ? operandWidth + 1 : operandWidth;
    }

    private static void checkDistance(int distance) {
        if (distance < 0) {
            throw new IllegalArgumentException("distance must be non-negative: " + distance);
        }
    }

    private static boolean hasUnknown(Value value) {
        for (var i = 0; i < value.width(); i++) {
            if (!value.get(i).isKnown()) {
                return true;
            }
        }
        return false;
    }

    private static boolean bit(Value value, int index) {
        return index >= 0 && index < value.width() && value.get(index) == Value.Signal.TRUE;
    }

    private static boolean signedBit(Value value, int index) {
        if (index >= value.width()) {
            return bit(value, value.width() - 1);
        }
        return bit(value, index);
    }
}
