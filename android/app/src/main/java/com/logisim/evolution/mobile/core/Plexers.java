package com.logisim.evolution.mobile.core;

/**
 * Combinational multiplexer, demultiplexer and decoder over {@link Value}.
 *
 * <p>A selector is a definite non-negative integer; its width may be up to
 * {@link Value#MAX_WIDTH} bits and is never converted to {@code long}. A
 * selector with any unknown or error bit makes every output all-error. A
 * selector value that exceeds the available inputs or outputs selects nothing:
 * {@link #multiplex} then returns an all-error value, while
 * {@link #demultiplex} and {@link #decode} leave every output at its inactive
 * level. Selector comparisons up to 64 bits are done by
 * {@link #compareSelectors}.
 */
public final class Plexers {

    public static final int MIN_OUTPUT_COUNT = 1;
    public static final int MAX_OUTPUT_COUNT = 64;

    private Plexers() {
    }

    /**
     * Selects one input.
     *
     * <p>The result has the width of the first input. Inputs whose width differs
     * from the first input are treated as all-error. A selector that matches no
     * input, and an unknown selector, produce an all-error value of that width.
     */
    public static Value multiplex(Value[] inputs, Value selector) {
        if (inputs == null || inputs.length == 0) {
            return Value.ERROR;
        }
        final var width = inputs[0] != null ? inputs[0].width() : 1;
        if (!isKnown(selector)) {
            return Value.error(width);
        }
        for (var i = 0; i < inputs.length; i++) {
            if (compareSelectors(selector, i)) {
                final var selected = inputs[i];
                return selected != null && selected.width() == width
                        ? selected : Value.error(width);
            }
        }
        return Value.error(width);
    }

    /**
     * Routes {@code input} to the output named by {@code selector}. Outputs are
     * returned least-significant index first: {@code result[i]} is the output
     * for selector value {@code i}. Unselected outputs are all-zero; with an
     * unknown selector every output is all-error. The selected output has the
     * width of {@code input} and carries it unchanged.
     *
     * @throws IllegalArgumentException if {@code outputCount} is outside
     *         {@code 1..64}
     */
    public static Value[] demultiplex(Value input, Value selector, int outputCount) {
        checkOutputCount(outputCount);
        final var width = input != null ? input.width() : 1;
        final var result = new Value[outputCount];
        final var unknown = !isKnown(selector);
        for (var i = 0; i < outputCount; i++) {
            if (unknown) {
                result[i] = Value.error(width);
            } else if (compareSelectors(selector, i)) {
                result[i] = input != null ? input : Value.error(width);
            } else {
                result[i] = Value.known(width, 0L);
            }
        }
        return result;
    }

    /**
     * Asserts the single-bit output named by {@code selector}. Outputs are
     * returned least-significant index first: {@code result[i]} is the output
     * for selector value {@code i}. The selected output is {@link Value#TRUE},
     * all others are {@link Value#FALSE}; with an unknown selector every output
     * is {@link Value#ERROR}.
     *
     * @throws IllegalArgumentException if {@code outputCount} is outside
     *         {@code 1..64}
     */
    public static Value[] decode(Value selector, int outputCount) {
        checkOutputCount(outputCount);
        final var result = new Value[outputCount];
        final var unknown = !isKnown(selector);
        for (var i = 0; i < outputCount; i++) {
            if (unknown) {
                result[i] = Value.ERROR;
            } else if (compareSelectors(selector, i)) {
                result[i] = Value.TRUE;
            } else {
                result[i] = Value.FALSE;
            }
        }
        return result;
    }

    /**
     * Compares {@code selector} with the non-negative integer {@code expected}
     * bit by bit, so selectors wider than 32 bits are handled correctly without
     * narrowing to {@code long}. Returns {@code false} for a {@code null},
     * empty, negative-valued, or not fully defined selector.
     */
    static boolean compareSelectors(Value selector, int expected) {
        if (selector == null || selector.width() == 0 || expected < 0) {
            return false;
        }
        for (var i = 0; i < selector.width(); i++) {
            final var bit = selector.get(i);
            if (!bit.isKnown()) {
                return false;
            }
            final var expectedBit = i < Integer.SIZE && ((expected >>> i) & 1) != 0;
            if ((bit == Value.Signal.TRUE) != expectedBit) {
                return false;
            }
        }
        return true;
    }

    private static boolean isKnown(Value selector) {
        if (selector == null || selector.width() == 0) {
            return false;
        }
        for (var i = 0; i < selector.width(); i++) {
            if (!selector.get(i).isKnown()) {
                return false;
            }
        }
        return true;
    }

    private static void checkOutputCount(int outputCount) {
        if (outputCount < MIN_OUTPUT_COUNT || outputCount > MAX_OUTPUT_COUNT) {
            throw new IllegalArgumentException(
                    "outputCount must be between " + MIN_OUTPUT_COUNT + " and "
                            + MAX_OUTPUT_COUNT + ": " + outputCount);
        }
    }
}
