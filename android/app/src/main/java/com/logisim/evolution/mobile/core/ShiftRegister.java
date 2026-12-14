package com.logisim.evolution.mobile.core;

/**
 * Multi-bit shift register with left/right direction, a serial input, a serial output, a parallel
 * {@link Value}, synchronous enable/load/clear and an asynchronous reset.
 *
 * <p>The register stores one {@link Value} word and the clock level seen on the previous update.
 * {@link #update(Value, Value, Value, Value, Value, Value, Value)} is pure: it evaluates the
 * inputs, returns a new instance and never mutates the receiver, so callers can keep old states
 * for undo, history or fan-out. Mirrors the single-bit precedence style of {@link DFlipFlop}.
 *
 * <p>{@link Direction#LEFT} moves bit {@code i} to {@code i + 1}, inserts the serial bit at bit
 * {@code 0} and exposes bit {@code width - 1} as the serial output. {@link Direction#RIGHT} moves
 * bit {@code i} to {@code i - 1}, inserts the serial bit at bit {@code width - 1} and exposes bit
 * {@code 0} as the serial output.
 *
 * <p>Precedence within one update:
 *
 * <ol>
 *   <li>asynchronous reset: {@code reset != 0}, where {@code 1} gives {@code value = 0} and
 *       {@code X}/{@code E} gives {@code value = E};</li>
 *   <li>synchronous clear: on a {@code 0 -> 1} clock edge, {@code clear = 1} gives
 *       {@code value = 0} and {@code X}/{@code E} gives {@code E};</li>
 *   <li>synchronous load: {@code load = 1} copies the {@code parallelIn} word;</li>
 *   <li>synchronous shift: {@code enable = 1} shifts by one position and inserts
 *       {@code serialIn};</li>
 *   <li>hold: every other case keeps {@code value}.</li>
 * </ol>
 *
 * <p>An edge whose new or previous clock level is {@code X}/{@code E} makes the value error, as
 * does an {@code X}/{@code E} control or data input at the moment it would be observed, and a
 * shift or load with an {@code X}/{@code E} bit in the stored or loaded word. Async reset
 * overrides the clock, including any edge in the same update; {@code previousClock} still records
 * the new clock level so releasing the async input does not replay a missed edge.
 */
public final class ShiftRegister {

    public enum Direction {
        LEFT,
        RIGHT
    }

    public static final int MIN_WIDTH = 1;
    public static final int MAX_WIDTH = Value.MAX_WIDTH;

    private final int width;
    private final Direction direction;
    private final Value value;
    private final Value previousClock;
    private final Value zero;
    private final Value error;

    /**
     * Creates a power-on register: {@code value = X}, previous clock {@code 0}.
     *
     * @throws IllegalArgumentException if {@code width} is outside {@link #MIN_WIDTH} to
     *         {@link #MAX_WIDTH} or {@code direction} is null
     */
    public ShiftRegister(int width, Direction direction) {
        this(width, direction, Value.unknown(validateWidth(width)), Value.FALSE);
    }

    /**
     * Creates a register from its stored state. A {@code value} of another width or {@code null}
     * is normalized to an all-error word; {@code previousClock} must be one bit and is also
     * normalized to {@code E}.
     *
     * @throws IllegalArgumentException if {@code width} is outside {@link #MIN_WIDTH} to
     *         {@link #MAX_WIDTH} or {@code direction} is null
     */
    public ShiftRegister(int width, Direction direction, Value value, Value previousClock) {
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
    }

    /** Creates a power-on register: {@code value = X}, previous clock {@code 0}. */
    public static ShiftRegister initial(int width, Direction direction) {
        return new ShiftRegister(width, direction);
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

    /** The bit shifted out by the next enabled edge: bit {@code width - 1} or bit {@code 0}. */
    public Value getSerialOut() {
        return bitValue(value.get(direction == Direction.LEFT ? width - 1 : 0));
    }

    /**
     * Evaluates one simulation step. All control and serial arguments must be one-bit
     * {@link Value}s; {@code parallelIn} must match {@link #width()}. A {@code null} or wrongly
     * sized argument is treated as {@code E}.
     *
     * @return a new register holding the resulting value and the supplied clock
     */
    public ShiftRegister update(
            Value clock, Value serialIn, Value parallelIn,
            Value enable, Value load, Value clear, Value reset) {
        final var clk = single(clock);
        final var serial = single(serialIn);
        final var parallel = word(parallelIn);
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
            next = edge(serial, parallel, en, ld, clr);
        } else {
            next = value;
        }
        return new ShiftRegister(width, direction, next, clk);
    }

    /** Applies synchronous clear, load, shift or hold on a known rising edge. */
    private Value edge(Value serial, Value parallel, Value enable, Value load, Value clear) {
        if (!Value.FALSE.equals(clear)) {
            return Value.TRUE.equals(clear) ? zero : error;
        }
        if (!Value.FALSE.equals(load)) {
            return Value.TRUE.equals(load) && parallel.isFullyDefined() ? parallel : error;
        }
        if (!Value.FALSE.equals(enable)) {
            if (!Value.TRUE.equals(enable) || !isKnown(serial) || !value.isFullyDefined()) {
                return error;
            }
            return shift(serial.get(0));
        }
        return value;
    }

    private Value shift(Value.Signal serial) {
        var result = zero;
        for (var i = 0; i < width; i++) {
            if (direction == Direction.LEFT) {
                result = result.set(i, i == 0 ? serial : value.get(i - 1));
            } else {
                result = result.set(i, i == width - 1 ? serial : value.get(i + 1));
            }
        }
        return result;
    }

    private static Value bitValue(Value.Signal bit) {
        return switch (bit) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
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
