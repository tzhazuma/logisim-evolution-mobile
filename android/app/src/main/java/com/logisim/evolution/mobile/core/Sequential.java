package com.logisim.evolution.mobile.core;

/**
 * Immutable single-bit sequential components: T, JK and SR flip-flops.
 *
 * <p>Each nested class stores one {@link Value} bit for {@code Q} and the clock level seen on the
 * previous update. {@code update(Value, Value, Value, Value, Value)} is pure: it evaluates the
 * inputs, returns a new instance and never mutates the receiver, so callers can keep old states
 * for undo, history or fan-out.
 *
 * <p>Precedence within one update, matching {@link DFlipFlop}:
 *
 * <ol>
 *   <li>asynchronous reset: {@code reset != 0}, where {@code 1} gives {@code Q = 0} and
 *       {@code X}/{@code E} gives {@code Q = E};</li>
 *   <li>asynchronous set: {@code set != 0}, where {@code 1} gives {@code Q = 1} and
 *       {@code X}/{@code E} gives {@code Q = E};</li>
 *   <li>synchronous sample: a {@code 0 -> 1} clock edge with {@code enable = 1} evaluates the
 *       {@code inputs} according to the flip-flop type;</li>
 *   <li>hold: every other case keeps {@code Q}.</li>
 * </ol>
 *
 * <p>An edge whose new or previous clock level is {@code X}/{@code E} makes {@code Q} error.
 * Async set/reset override the clock, including any edge in the same update;
 * {@code previousClock} still records the new clock level so releasing the async input does not
 * replay a missed edge. A control input that is {@code X}/{@code E} when it would be observed
 * also makes {@code Q} error, following {@link DFlipFlop}.
 */
public final class Sequential {

    private Sequential() {
    }

    /** Flip-flop that toggles on an enabled rising clock edge. */
    public static final class TFlipFlop {

        private final Value q;
        private final Value previousClock;

        /**
         * Creates a flip-flop from its stored state. Both values must be one-bit {@link Value}s;
         * an invalid width or a null value is normalized to {@link Value#ERROR}.
         */
        public TFlipFlop(Value q, Value previousClock) {
            this.q = single(q);
            this.previousClock = single(previousClock);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public TFlipFlop() {
            this(Value.UNKNOWN, Value.FALSE);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public static TFlipFlop initial() {
            return new TFlipFlop(Value.UNKNOWN, Value.FALSE);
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
         * Evaluates one simulation step.
         *
         * <p>{@code inputs} is a one-bit value holding {@code T}: {@code 1} toggles {@code Q},
         * {@code 0} holds it and {@code X}/{@code E} yields {@code E}. Inputs of another width or
         * {@code null} are treated as {@code E}.
         *
         * @return a new flip-flop holding the resulting {@code Q} and the supplied clock
         */
        public TFlipFlop update(
                Value clock, Value inputs, Value enable, Value set, Value reset) {
            final var clk = single(clock);
            final var t = single(inputs);
            final var next = step(
                    clk, previousClock, q, single(enable), single(set), single(reset),
                    state -> !isKnown(t) ? Value.ERROR
                            : (t == Value.TRUE ? toggle(state) : state));
            return new TFlipFlop(next, clk);
        }
    }

    /**
     * J-K flip-flop with hold, clear, set and toggle behaviour.
     *
     * <p>{@code inputs} packs {@code K} in bit 0 and {@code J} in bit 1, so the numeric patterns
     * read as {@code JK}: {@code 00} holds, {@code 01} clears, {@code 10} sets and {@code 11}
     * toggles.
     */
    public static final class JKFlipFlop {

        private final Value q;
        private final Value previousClock;

        /**
         * Creates a flip-flop from its stored state. Both values must be one-bit {@link Value}s;
         * an invalid width or a null value is normalized to {@link Value#ERROR}.
         */
        public JKFlipFlop(Value q, Value previousClock) {
            this.q = single(q);
            this.previousClock = single(previousClock);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public JKFlipFlop() {
            this(Value.UNKNOWN, Value.FALSE);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public static JKFlipFlop initial() {
            return new JKFlipFlop(Value.UNKNOWN, Value.FALSE);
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
         * Evaluates one simulation step.
         *
         * <p>{@code inputs} is a two-bit value; bit 0 is {@code K} and bit 1 is {@code J}. An
         * input of another width or {@code null} is treated as {@code E}, and an {@code X}/{@code E}
         * bit yields {@code E}.
         *
         * @return a new flip-flop holding the resulting {@code Q} and the supplied clock
         */
        public JKFlipFlop update(
                Value clock, Value inputs, Value enable, Value set, Value reset) {
            final var clk = single(clock);
            final var packed = inputs == null || inputs.width() != 2 ? Value.ERROR : inputs;
            final var next = step(
                    clk, previousClock, q, single(enable), single(set), single(reset),
                    state -> {
                        final var j = packed.get(1);
                        final var k = packed.get(0);
                        if (!j.isKnown() || !k.isKnown()) {
                            return Value.ERROR;
                        }
                        if (j == Value.Signal.FALSE && k == Value.Signal.FALSE) {
                            return state;
                        }
                        if (j == Value.Signal.FALSE) {
                            return Value.FALSE;
                        }
                        if (k == Value.Signal.FALSE) {
                            return Value.TRUE;
                        }
                        return toggle(state);
                    });
            return new JKFlipFlop(next, clk);
        }
    }

    /**
     * S-R flip-flop with hold, set, clear and an error state for the forbidden input.
     *
     * <p>{@code inputs} packs {@code S} in bit 0 and {@code R} in bit 1, so the numeric patterns
     * read as {@code SR}: {@code 00} holds, {@code 01} sets, {@code 10} clears and {@code 11}
     * yields {@code E}.
     */
    public static final class SRFlipFlop {

        private final Value q;
        private final Value previousClock;

        /**
         * Creates a flip-flop from its stored state. Both values must be one-bit {@link Value}s;
         * an invalid width or a null value is normalized to {@link Value#ERROR}.
         */
        public SRFlipFlop(Value q, Value previousClock) {
            this.q = single(q);
            this.previousClock = single(previousClock);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public SRFlipFlop() {
            this(Value.UNKNOWN, Value.FALSE);
        }

        /** Creates a power-on flip-flop: {@code Q = X}, previous clock {@code 0}. */
        public static SRFlipFlop initial() {
            return new SRFlipFlop(Value.UNKNOWN, Value.FALSE);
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
         * Evaluates one simulation step.
         *
         * <p>{@code inputs} is a two-bit value; bit 0 is {@code S} and bit 1 is {@code R}. An
         * input of another width or {@code null} is treated as {@code E}, and an {@code X}/{@code E}
         * bit yields {@code E}.
         *
         * @return a new flip-flop holding the resulting {@code Q} and the supplied clock
         */
        public SRFlipFlop update(
                Value clock, Value inputs, Value enable, Value set, Value reset) {
            final var clk = single(clock);
            final var packed = inputs == null || inputs.width() != 2 ? Value.ERROR : inputs;
            final var next = step(
                    clk, previousClock, q, single(enable), single(set), single(reset),
                    state -> {
                        final var s = packed.get(0);
                        final var r = packed.get(1);
                        if (!s.isKnown() || !r.isKnown()) {
                            return Value.ERROR;
                        }
                        if (s == Value.Signal.FALSE && r == Value.Signal.FALSE) {
                            return state;
                        }
                        if (s == Value.Signal.TRUE && r == Value.Signal.TRUE) {
                            return Value.ERROR;
                        }
                        return s == Value.Signal.TRUE ? Value.TRUE : Value.FALSE;
                    });
            return new SRFlipFlop(next, clk);
        }
    }

    /** Computes the next state for an enabled rising edge from the current {@code Q}. */
    @FunctionalInterface
    private interface NextState {
        Value sample(Value q);
    }

    /**
     * Applies the shared reset/set/clock/enable precedence and returns the next {@code Q}.
     * Only an enabled, known rising edge invokes {@code next}; every other case holds or errors
     * like {@link DFlipFlop}.
     */
    private static Value step(
            Value clk, Value previousClock, Value q, Value enable, Value set, Value reset,
            NextState next) {
        if (!Value.FALSE.equals(reset)) {
            return Value.TRUE.equals(reset) ? Value.FALSE : Value.ERROR;
        }
        if (!Value.FALSE.equals(set)) {
            return Value.TRUE.equals(set) ? Value.TRUE : Value.ERROR;
        }
        if (clk.equals(previousClock)) {
            return q;
        }
        if (!isKnown(clk) || !isKnown(previousClock)) {
            return Value.ERROR;
        }
        if (Value.TRUE.equals(clk)) {
            if (Value.TRUE.equals(enable)) {
                return next.sample(q);
            }
            return isKnown(enable) ? q : Value.ERROR;
        }
        return q;
    }

    private static Value toggle(Value q) {
        if (Value.TRUE.equals(q)) {
            return Value.FALSE;
        }
        if (Value.FALSE.equals(q)) {
            return Value.TRUE;
        }
        return Value.ERROR;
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
