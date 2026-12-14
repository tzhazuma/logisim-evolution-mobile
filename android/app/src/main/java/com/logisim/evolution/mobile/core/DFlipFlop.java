package com.logisim.evolution.mobile.core;

/**
 * Single-bit D flip-flop with active-high asynchronous set and reset.
 *
 * <p>The flip-flop stores one {@link Value} bit for {@code Q} and the clock level seen on the
 * previous update. {@link #update(Value, Value, Value, Value, Value)} is pure: it evaluates the
 * inputs, returns a new instance and never mutates the receiver, so callers can keep old states
 * for undo, history or fan-out.
 *
 * <p>Precedence within one update:
 *
 * <ol>
 *   <li>asynchronous reset: {@code reset != 0}, where {@code 1} gives {@code Q = 0} and
 *       {@code X}/{@code E} gives {@code Q = E};</li>
 *   <li>asynchronous set: {@code set != 0}, where {@code 1} gives {@code Q = 1} and
 *       {@code X}/{@code E} gives {@code Q = E};</li>
 *   <li>synchronous sample: a {@code 0 -> 1} clock edge with {@code enable = 1} captures
 *       {@code D} in {@code Q};</li>
 *   <li>hold: every other case keeps {@code Q}.</li>
 * </ol>
 *
 * <p>An edge whose new or previous clock level is {@code X}/{@code E} makes {@code Q} error.
 * Async set/reset override the clock, including any edge in the same update;
 * {@code previousClock} still records the new clock level so releasing the async input does not
 * replay a missed edge.
 */
public final class DFlipFlop {

    private final Value q;
    private final Value previousClock;

    /**
     * Creates a flip-flop from its stored state. Both values must be one-bit {@link Value}s;
     * an invalid width or a null value is normalized to {@link Value#ERROR}.
     */
    public DFlipFlop(Value q, Value previousClock) {
        this.q = single(q);
        this.previousClock = single(previousClock);
    }

    /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
    public DFlipFlop() {
        this(Value.UNKNOWN, Value.FALSE);
    }

    /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
    public static DFlipFlop initial() {
        return new DFlipFlop(Value.UNKNOWN, Value.FALSE);
    }

    public Value getQ() {
        return q;
    }

    /** Inverted output; an error or unknown {@code Q} yields {@code E}, as {@link Value#not}. */
    public Value getQBar() {
        return q.not();
    }

    public Value getPreviousClock() {
        return previousClock;
    }

    /**
     * Evaluates one simulation step. All arguments must be one-bit {@link Value}s; an argument
     * of another width or {@code null} is treated as {@code E}.
     *
     * @return a new flip-flop holding the resulting {@code Q} and the supplied clock
     */
    public DFlipFlop update(Value clock, Value d, Value enable, Value set, Value reset) {
        final var clk = single(clock);
        final var data = single(d);
        final var en = single(enable);
        final var setIn = single(set);
        final var resetIn = single(reset);

        final Value next;
        if (!Value.FALSE.equals(resetIn)) {
            next = Value.TRUE.equals(resetIn) ? Value.FALSE : Value.ERROR;
        } else if (!Value.FALSE.equals(setIn)) {
            next = Value.TRUE.equals(setIn) ? Value.TRUE : Value.ERROR;
        } else if (clk.equals(previousClock)) {
            next = q;
        } else if (!isKnown(clk) || !isKnown(previousClock)) {
            next = Value.ERROR;
        } else if (Value.TRUE.equals(clk)) {
            if (Value.TRUE.equals(en)) {
                next = isKnown(data) ? data : Value.ERROR;
            } else {
                next = isKnown(en) ? q : Value.ERROR;
            }
        } else {
            next = q;
        }
        return new DFlipFlop(next, clk);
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
