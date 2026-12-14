package com.logisim.evolution.mobile.core;

import java.util.Arrays;

/**
 * Multi-bit four-state logic value. Bit 0 is the least significant bit.
 */
public final class Value {

    public enum Signal {
        FALSE("0"),
        TRUE("1"),
        UNKNOWN("X"),
        ERROR("E");

        private final String symbol;

        Signal(String symbol) {
            this.symbol = symbol;
        }

        public String symbol() {
            return symbol;
        }

        public boolean isKnown() {
            return this == FALSE || this == TRUE;
        }
    }

    public static final int MAX_WIDTH = 64;

    public static final Value NIL = new Value(new Signal[0]);
    public static final Value FALSE = new Value(new Signal[] {Signal.FALSE});
    public static final Value TRUE = new Value(new Signal[] {Signal.TRUE});
    public static final Value UNKNOWN = new Value(new Signal[] {Signal.UNKNOWN});
    public static final Value ERROR = new Value(new Signal[] {Signal.ERROR});

    private final Signal[] bits;

    private Value(Signal[] bits) {
        this.bits = bits;
    }

    private static Value create(Signal[] bits) {
        if (bits.length == 0) {
            return NIL;
        }
        if (bits.length == 1) {
            return switch (bits[0]) {
                case FALSE -> FALSE;
                case TRUE -> TRUE;
                case UNKNOWN -> UNKNOWN;
                case ERROR -> ERROR;
            };
        }
        return new Value(bits);
    }

    private static void checkWidth(int width) {
        if (width < 1 || width > MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "width must be between 1 and " + MAX_WIDTH + ": " + width);
        }
    }

    public static Value known(int width, long value) {
        checkWidth(width);
        final var bits = new Signal[width];
        for (var i = 0; i < width; i++) {
            bits[i] = ((value >>> i) & 1L) != 0 ? Signal.TRUE : Signal.FALSE;
        }
        return create(bits);
    }

    public static Value unknown(int width) {
        checkWidth(width);
        final var bits = new Signal[width];
        Arrays.fill(bits, Signal.UNKNOWN);
        return create(bits);
    }

    public static Value error(int width) {
        checkWidth(width);
        final var bits = new Signal[width];
        Arrays.fill(bits, Signal.ERROR);
        return create(bits);
    }

    public int width() {
        return bits.length;
    }

    public int getWidth() {
        return bits.length;
    }

    public Signal get(int which) {
        if (which < 0 || which >= bits.length) {
            return Signal.ERROR;
        }
        return bits[which];
    }

    public Value set(int which, Signal bit) {
        if (bit == null) {
            throw new IllegalArgumentException("bit must not be null");
        }
        if (which < 0 || which >= bits.length) {
            throw new IllegalArgumentException("Attempt to set outside value's width");
        }
        final var result = bits.clone();
        result[which] = bit;
        return create(result);
    }

    public Value set(int which, Value bit) {
        if (bit.width() != 1) {
            throw new IllegalArgumentException("Cannot set multiple values");
        }
        return set(which, bit.bits[0]);
    }

    public boolean isFullyDefined() {
        if (bits.length == 0) {
            return false;
        }
        for (final var bit : bits) {
            if (!bit.isKnown()) {
                return false;
            }
        }
        return true;
    }

    private static Signal bitAt(Value value, int index) {
        return index < value.bits.length ? value.bits[index] : Signal.FALSE;
    }

    private static Signal unknownAt(Value value, int index) {
        return index < value.bits.length ? value.bits[index] : Signal.UNKNOWN;
    }

    public Value and(Value other) {
        if (other == null) {
            return this;
        }
        final var width = Math.max(bits.length, other.bits.length);
        final var result = new Signal[width];
        for (var i = 0; i < width; i++) {
            result[i] = andBit(bitAt(this, i), bitAt(other, i));
        }
        return create(result);
    }

    public Value or(Value other) {
        if (other == null) {
            return this;
        }
        final var width = Math.max(bits.length, other.bits.length);
        final var result = new Signal[width];
        for (var i = 0; i < width; i++) {
            result[i] = orBit(bitAt(this, i), bitAt(other, i));
        }
        return create(result);
    }

    public Value xor(Value other) {
        if (other == null) {
            return this;
        }
        final var width = Math.max(bits.length, other.bits.length);
        final var result = new Signal[width];
        for (var i = 0; i < width; i++) {
            result[i] = xorBit(bitAt(this, i), bitAt(other, i));
        }
        return create(result);
    }

    public Value not() {
        if (bits.length <= 1) {
            if (this == TRUE) {
                return FALSE;
            }
            if (this == FALSE) {
                return TRUE;
            }
            return ERROR;
        }
        final var result = new Signal[bits.length];
        for (var i = 0; i < bits.length; i++) {
            result[i] = notBit(bits[i]);
        }
        return create(result);
    }

    public Value combine(Value other) {
        if (other == null) {
            return this;
        }
        if (this == NIL) {
            return other;
        }
        if (other == NIL) {
            return this;
        }
        final var width = Math.max(bits.length, other.bits.length);
        final var result = new Signal[width];
        for (var i = 0; i < width; i++) {
            result[i] = combineBit(unknownAt(this, i), unknownAt(other, i));
        }
        return create(result);
    }

    public Value extendWidth(int newWidth, Signal fill) {
        if (newWidth == bits.length) {
            return this;
        }
        if (newWidth < bits.length || newWidth > MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "cannot extend from " + bits.length + " to " + newWidth + " bits");
        }
        final var result = new Signal[newWidth];
        System.arraycopy(bits, 0, result, 0, bits.length);
        Arrays.fill(result, bits.length, newWidth, fill);
        return create(result);
    }

    public Value extendWidth(int newWidth, Value fill) {
        if (fill == null || fill.width() != 1) {
            throw new IllegalArgumentException("fill must be a single-bit value");
        }
        return extendWidth(newWidth, fill.bits[0]);
    }

    private static Signal andBit(Signal a, Signal b) {
        if (a == Signal.FALSE || b == Signal.FALSE) {
            return Signal.FALSE;
        }
        if (a == Signal.TRUE && b == Signal.TRUE) {
            return Signal.TRUE;
        }
        return Signal.ERROR;
    }

    private static Signal orBit(Signal a, Signal b) {
        if (a == Signal.TRUE || b == Signal.TRUE) {
            return Signal.TRUE;
        }
        if (a == Signal.FALSE && b == Signal.FALSE) {
            return Signal.FALSE;
        }
        return Signal.ERROR;
    }

    private static Signal xorBit(Signal a, Signal b) {
        if (a == Signal.ERROR || b == Signal.ERROR) {
            return Signal.ERROR;
        }
        if (a == Signal.UNKNOWN || b == Signal.UNKNOWN) {
            return Signal.ERROR;
        }
        return a == b ? Signal.FALSE : Signal.TRUE;
    }

    private static Signal notBit(Signal bit) {
        if (bit == Signal.TRUE) {
            return Signal.FALSE;
        }
        if (bit == Signal.FALSE) {
            return Signal.TRUE;
        }
        return Signal.ERROR;
    }

    private static Signal combineBit(Signal a, Signal b) {
        if (a == Signal.ERROR || b == Signal.ERROR) {
            return Signal.ERROR;
        }
        if (a == Signal.UNKNOWN) {
            return b;
        }
        if (b == Signal.UNKNOWN) {
            return a;
        }
        return a == b ? a : Signal.ERROR;
    }

    public String toBinaryString() {
        if (bits.length == 0) {
            return "NIL";
        }
        final var result = new StringBuilder(bits.length);
        for (var i = bits.length - 1; i >= 0; i--) {
            result.append(bits[i].symbol());
        }
        return result.toString();
    }

    public String toHexString() {
        if (bits.length <= 1) {
            return toString();
        }
        final var digits = (bits.length + 3) / 4;
        final var result = new char[digits];
        for (var digit = 0; digit < digits; digit++) {
            final var first = 4 * digit;
            final var last = Math.min(bits.length, 4 * (digit + 1));
            var hex = 0;
            var symbol = '\0';
            for (var i = last - 1; i >= first; i--) {
                final var bit = bits[i];
                if (bit == Signal.ERROR) {
                    symbol = 'E';
                    break;
                }
                if (bit == Signal.UNKNOWN) {
                    symbol = 'X';
                    break;
                }
                hex = 2 * hex + (bit == Signal.TRUE ? 1 : 0);
            }
            if (symbol == '\0') {
                symbol = Character.forDigit(hex, 16);
            }
            result[digits - 1 - digit] = symbol;
        }
        return new String(result);
    }

    @Override
    public boolean equals(Object other) {
        return other instanceof Value value && Arrays.equals(bits, value.bits);
    }

    @Override
    public int hashCode() {
        return Arrays.hashCode(bits);
    }

    @Override
    public String toString() {
        if (bits.length == 0) {
            return "NIL";
        }
        if (bits.length == 1) {
            return bits[0].symbol();
        }
        final var result = new StringBuilder(bits.length + bits.length / 4);
        for (var i = bits.length - 1; i >= 0; i--) {
            result.append(bits[i].symbol());
            if (i % 4 == 0 && i != 0) {
                result.append(' ');
            }
        }
        return result.toString();
    }
}
