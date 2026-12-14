package com.logisim.evolution.mobile.core;

/**
 * Multi-bit up/down counter with synchronous enable, load and clear plus an asynchronous reset.
 *
 * <p>The counter stores one {@link Value} word and the clock level seen on the previous update.
 * {@link #update(Value, Value, Value, Value, Value, Value)} is pure: it evaluates the inputs,
 * returns a new instance and never mutates the receiver, so callers can keep old states for
 * undo, history or fan-out. Mirrors the single-bit precedence style of {@link DFlipFlop}.
 *
 * <p>Precedence within one update:
 *
 * <ol>
 *   <li>asynchronous reset: {@code reset != 0}, where {@code 1} gives {@code value = 0} and
 *       {@code X}/{@code E} gives {@code value = E};</li>
 *   <li>synchronous clear: on a {@code 0 -> 1} clock edge, {@code clear = 1} gives
 *       {@code value = 0} and {@code X}/{@code E} gives {@code E};</li>
 *   <li>synchronous load: {@code load = 1} copies the {@code loadValue} word;</li>
 *   <li>synchronous count: {@code enable = 1} adds one for {@link Direction#UP} and subtracts
 *       one for {@link Direction#DOWN};</li>
 *   <li>hold: every other case keeps {@code value}.</li>
 * </ol>
 *
 * <p>Arithmetic wraps inside the configured width: counting up from the maximum yields zero and
 * counting down from zero yields the maximum. An edge whose new or previous clock level is
 * {@code X}/{@code E} makes the value error, as does an {@code X}/{@code E} control input or a
 * load word with an {@code X}/{@code E} bit at the moment it would be observed. Async reset
 * overrides the clock, including any edge in the same update; {@code previousClock} still records
 * the new clock level so releasing the async input does not replay a missed edge.
 */
public final class Counter {

    public enum Direction {
        UP,
        DOWN
    }

    public static final int MIN_WIDTH = 1;
    public static final int MAX_WIDTH = Value.MAX_WIDTH;

    private final int width;
    private final Direction direction;
    private final Value value;
    private final Value previousClock;
    private final Value zero;
    private final Value error;
    private final long mask;

    /**
     * Creates a power-on counter: {@code value = X}, previous clock {@code 0}.
     *
     * @throws IllegalArgumentException if {@code width} is outside {@link #MIN_WIDTH} to
     *         {@link #MAX_WIDTH} or {@code direction} is null
     */
    public Counter(int width, Direction direction) {
        this(width, direction, Value.unknown(validateWidth(width)), Value.FALSE);
    }

    /**
     * Creates a counter from its stored state. A {@code value} of another width or {@code null}
     * is normalized to an all-error word; {@code previousClock} must be one bit and is also
     * normalized to {@code E}.
     *
     * @throws IllegalArgumentException if {@code width} is outside {@link #MIN_WIDTH} to
     *         {@link #MAX_WIDTH} or {@code direction} is null
     */
    public Counter(int width, Direction direction, Value value, Value previousClock) {
        validateWidth(width);
        if (direction == null) {
            throw new IllegalArgumentException("direction must not be null");
        }
        this.width = width;
        this.direction = direction;
        this.zero = Value.known(width, 0L);
        this.error = Value.error(width);
        this.value = value == null || value.width() != width ? this.error : value;
        this.previousClock = single(previousClock);
        this.mask = width == MAX_WIDTH ? -1L : (1L << width) - 1L;
    }

    /** Creates a power-on counter: {@code value = X}, previous clock {@code 0}. */
    public static Counter initial(int width, Direction direction) {
        return new Counter(width, direction);
    }

    public int width() {
        return width;
    }

    public Direction direction() {
        return direction;
    }

    public Value getValue() {
        return value;
    }

    public Value getPreviousClock() {
        return previousClock;
    }

    /**
     * Evaluates one simulation step. All control arguments must be one-bit {@link Value}s;
     * {@code loadValue} must match {@link #width()}. A {@code null} or wrongly sized argument is
     * treated as {@code E}.
     *
     * @return a new counter holding the resulting value and the supplied clock
     */
    public Counter update(
            Value clock, Value loadValue, Value enable, Value load, Value clear, Value reset) {
        final var clk = single(clock);
        final var data = word(loadValue);
        final var en = single(enable);
        final var ld = single(load);
        final var clr = single(clear);
        final var rst = single(reset);

        final Value next;
        if (!Value.FALSE.equals(rst)) {
            next = Value.TRUE.equals(rst) ? zero : error;
        } else if (clk.equals(previousClock)) {
            next = value;
        } else if (!isKnown(clk) || !isKnown(previousClock)) {
            next = error;
        } else if (Value.TRUE.equals(clk)) {
            next = edge(data, en, ld, clr);
        } else {
            next = value;
        }
        return new Counter(width, direction, next, clk);
    }

    /** Applies synchronous clear, load, count or hold on a known rising edge. */
    private Value edge(Value data, Value enable, Value load, Value clear) {
        if (!Value.FALSE.equals(clear)) {
            return Value.TRUE.equals(clear) ? zero : error;
        }
        if (!Value.FALSE.equals(load)) {
            return Value.TRUE.equals(load) && data.isFullyDefined() ? data : error;
        }
        if (!Value.FALSE.equals(enable)) {
            if (!Value.TRUE.equals(enable) || !value.isFullyDefined()) {
                return error;
            }
            final var current = bitsOf(value);
            final var stepped = direction == Direction.UP ? current + 1L : current - 1L;
            return Value.known(width, stepped & mask);
        }
        return value;
    }

    private static long bitsOf(Value value) {
        var result = 0L;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }

    private Value word(Value value) {
        return value == null || value.width() != width ? error : value;
    }

    private static int validateWidth(int width) {
        if (width < MIN_WIDTH || width > MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "width must be between " + MIN_WIDTH + " and " + MAX_WIDTH + ": " + width);
        }
        return width;
    }

    private static Value single(Value value) {
        if (value == null || value.width() != 1) {
            return Value.ERROR;
        }
        return value;
    }

    private static boolean isKnown(Value value) {
        return Value.FALSE.equals(value) || Value.TRUE.equals(value);
    }
}
