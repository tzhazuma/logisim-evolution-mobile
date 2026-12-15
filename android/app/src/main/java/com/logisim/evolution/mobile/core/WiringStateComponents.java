package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Component nodes, port layouts and state for the time-dependent, pass-transistor and
 * floating-node members of the upstream {@code std/wiring} library: {@code Clock}, {@code POR}
 * (Power On Reset), {@code Transistor}, {@code Transmission Gate} and {@code NoConnect}
 * (Do not connect).
 *
 * <p>Upstream baselines: {@code Clock.java} ({@code highDuration}, {@code lowDuration},
 * {@code phaseOffset} ticks), {@code PowerOnReset.java} ({@code porsize}, {@code porTransition},
 * {@code PorHighDuration} seconds), {@code Transistor.java}, {@code TransmissionGate.java} and
 * {@code DoNotConnect.java}.
 *
 * <p>Port naming and widths:
 * <ul>
 *   <li>{@code Clock}: one 1-bit output {@code out} at the origin. The node's evaluator only
 *       reads {@link ClockState#value()}; simulation time is advanced explicitly through
 *       {@link ClockState#tick(long)} or {@link ClockState#advance(long)}. Evaluating the node
 *       never toggles the clock.
 *   <li>{@code POR}: one 1-bit output {@code out} at the origin. The output starts at
 *       {@code startValue()} when created or triggered and switches once to {@code endValue()}
 *       after {@code PorHighDuration * 1000} milliseconds of simulated time. Advance time with
 *       {@link PorState#tick(long)} or {@link PorState#advance(long)}.
 *   <li>{@code Transistor}: channel terminals {@code input} (source) and {@code output} (drain)
 *       are both {@link PortDirection#BIDIRECTIONAL} and carry the channel width; {@code gate}
 *       is a 1-bit input. Because a pass transistor conducts in both directions, each terminal
 *       appears in both {@link ComponentNode#inputs()} and {@link ComponentNode#outputs()}:
 *       {@code input} and {@code output} must be attached to two separate nets (for example
 *       {@code in} on one wire and {@code out} on another) and each net may be driven from
 *       either side. A terminal's output is computed from the value observed on the other
 *       terminal and the gate.
 *   <li>{@code Transmission Gate}: same bidirectional channel terminals {@code input} and
 *       {@code output}, plus 1-bit control inputs {@code gate0} (P gate, active low) and
 *       {@code gate1} (N gate, active high). The two channel terminals likewise need separate
 *       nets; the gate is conductive when {@code gate0} is {@code 0} and {@code gate1} is
 *       {@code 1}.
 *   <li>{@code NoConnect}: one {@link PortDirection#BIDIRECTIONAL} {@code inout} port at the
 *       origin carrying the configured width. It never drives its net and never propagates a
 *       value, so a net with only this component stays {@code X}; when another component drives
 *       the same net, that driver's value is unaffected.
 * </ul>
 *
 * <p>Port coordinates use the upstream offsets from the component origin, including the
 * {@code facing} and {@code selloc} rotation rules of the transistor and transmission gate.
 */
public final class WiringStateComponents {

    private WiringStateComponents() {
    }

    /** Upstream library id. */
    public static final String LIB_WIRING = "Wiring";

    /** Direction of a component port. */
    public enum PortDirection {
        INPUT,
        OUTPUT,
        BIDIRECTIONAL
    }

    /** Facing of a component, matching upstream {@code StdAttr.FACING}. */
    public enum Facing {
        EAST, NORTH, WEST, SOUTH
    }

    /**
     * One port of a component.
     *
     * @param name port name, matching the {@link ComponentNode} input/output name
     * @param direction port direction; bidirectional ports are both a sink and a driver
     * @param width bit width
     * @param dx x offset from the component origin, matching upstream port coordinates
     * @param dy y offset from the component origin, matching upstream port coordinates
     */
    public record PortDef(String name, PortDirection direction, int width, int dx, int dy) {
        public PortDef {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            Objects.requireNonNull(direction, "direction must not be null");
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException("invalid port width: " + width);
            }
        }

        public boolean isInput() {
            return direction == PortDirection.INPUT || direction == PortDirection.BIDIRECTIONAL;
        }

        public boolean isOutput() {
            return direction == PortDirection.OUTPUT || direction == PortDirection.BIDIRECTIONAL;
        }

        public boolean isBidirectional() {
            return direction == PortDirection.BIDIRECTIONAL;
        }
    }

    /** A created component: node, ports, normalized attributes and mutable state. */
    public static final class Definition {
        private final String componentName;
        private final String library;
        private final String id;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, String> attributes;
        private final Object state;
        private final ComponentNode node;

        private Definition(String componentName, String id, List<PortDef> ports,
                Map<String, String> attributes, Object state, ComponentNode node) {
            this.componentName = componentName;
            this.library = LIB_WIRING;
            this.id = id;
            this.ports = List.copyOf(ports);
            final var byName = new LinkedHashMap<String, PortDef>();
            for (final var port : this.ports) {
                byName.put(port.name(), port);
            }
            this.portsByName = Map.copyOf(byName);
            this.attributes = Map.copyOf(new LinkedHashMap<>(attributes));
            this.state = state;
            this.node = node;
        }

        public String componentName() {
            return componentName;
        }

        public String library() {
            return library;
        }

        public String id() {
            return id;
        }

        public ComponentNode node() {
            return node;
        }

        public List<PortDef> ports() {
            return ports;
        }

        public PortDef port(String name) {
            return name == null ? null : portsByName.get(name);
        }

        /** Normalized attributes (keys lower-cased, values trimmed strings). */
        public Map<String, String> attributes() {
            return attributes;
        }

        public Object state() {
            return state;
        }

        public <T> T stateAs(Class<T> type) {
            Objects.requireNonNull(type, "type must not be null");
            return type.isInstance(state) ? type.cast(state) : null;
        }

        public ClockState clockState() {
            return stateAs(ClockState.class);
        }

        public PorState porState() {
            return stateAs(PorState.class);
        }

        public TransistorState transistorState() {
            return stateAs(TransistorState.class);
        }

        public TransmissionGateState transmissionGateState() {
            return stateAs(TransmissionGateState.class);
        }

        public NoConnectState noConnectState() {
            return stateAs(NoConnectState.class);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Factory

    /**
     * Creates one of the supported wiring components.
     *
     * @param componentName canonical upstream name or alias: {@code Clock}, {@code POR} /
     *     {@code PowerOnReset}, {@code Transistor}, {@code Transmission Gate},
     *     {@code NoConnect} / {@code DoNotConnect} / {@code Do not connect}
     * @param id component id passed to {@link ComponentNode}
     * @param attributes component attributes keyed by upstream attribute name; keys are matched
     *     case-insensitively, missing attributes use upstream defaults
     * @throws IllegalArgumentException for an unsupported component or an invalid attribute
     */
    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        switch (normalizeComponentName(componentName)) {
            case "clock":
                return createClock(id, attrs);
            case "por":
                return createPor(id, attrs);
            case "transistor":
                return createTransistor(id, attrs);
            case "transmissiongate":
                return createTransmissionGate(id, attrs);
            case "noconnect":
                return createNoConnect(id, attrs);
            default:
                throw new IllegalArgumentException(
                        "Unsupported wiring state component: " + componentName);
        }
    }

    /** Convenience overload using all default attributes. */
    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    private static String normalizeComponentName(String raw) {
        final var key = alnumLower(raw);
        return switch (key) {
            case "poweronreset" -> "por";
            case "donotconnect", "donotconnectcomponent" -> "noconnect";
            default -> key;
        };
    }

    private static String alnumLower(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        return builder.toString();
    }

    private static Map<String, String> normalizeAttributes(Map<String, ?> raw) {
        final var result = new LinkedHashMap<String, String>();
        if (raw == null) {
            return result;
        }
        for (final var entry : raw.entrySet()) {
            if (entry.getKey() == null || entry.getValue() == null) {
                continue;
            }
            final var key = entry.getKey().trim().toLowerCase(Locale.ROOT);
            if (key.isEmpty()) {
                continue;
            }
            result.put(key, String.valueOf(entry.getValue()).trim());
        }
        return result;
    }

    private static String attr(Map<String, String> attrs, String key, String alias,
            String fallback) {
        var value = attrs.get(key);
        if (value == null && alias != null) {
            value = attrs.get(alias);
        }
        return value == null || value.isEmpty() ? fallback : value;
    }

    private static int parseInt(String raw, String what, int min, int max) {
        final int value;
        try {
            value = Integer.parseInt(raw);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("Invalid " + what + ": " + raw);
        }
        if (value < min || value > max) {
            throw new IllegalArgumentException(
                    what + " must be between " + min + " and " + max + ": " + value);
        }
        return value;
    }

    private static long parseLong(String raw, String what, long min, long max) {
        final long value;
        try {
            value = Long.parseLong(raw);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("Invalid " + what + ": " + raw);
        }
        if (value < min || value > max) {
            throw new IllegalArgumentException(
                    what + " must be between " + min + " and " + max + ": " + value);
        }
        return value;
    }

    private static int parseWidth(Map<String, String> attrs) {
        return parseInt(attr(attrs, "width", null, "1"), "width", 1, Value.MAX_WIDTH);
    }

    private static Facing parseFacing(String raw, String what) {
        if (raw == null || raw.isBlank()) {
            return Facing.EAST;
        }
        return switch (alnumLower(raw)) {
            case "east", "e" -> Facing.EAST;
            case "north", "n" -> Facing.NORTH;
            case "west", "w" -> Facing.WEST;
            case "south", "s" -> Facing.SOUTH;
            default -> throw new IllegalArgumentException("Invalid " + what + ": " + raw);
        };
    }

    private static boolean parseSelectTopRight(String raw) {
        if (raw == null || raw.isBlank()) {
            return true;
        }
        return switch (alnumLower(raw)) {
            case "tr", "topright" -> true;
            case "bl", "bottomleft" -> false;
            default -> throw new IllegalArgumentException("Invalid selloc: " + raw);
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Clock

    /**
     * Mutable, time-based state of an upstream {@code Clock}.
     *
     * <p>Let {@code cycle = highDuration + lowDuration} and
     * {@code phase = ((phaseOffset % cycle) + cycle) % cycle}. At tick {@code t} the clock is low
     * ({@code 0}) when {@code ((t + phase) mod cycle) < lowDuration}, otherwise high ({@code 1});
     * this is the exact formula used by upstream {@code Clock.ClockState.updateTick}. With the
     * defaults (high 1, low 1, phase 0) the clock starts low at tick 0 and is high at tick 1.
     *
     * <p>The state does not advance itself. A simulator calls {@link #tick(long)} with the
     * absolute simulation tick count or {@link #advance(long)} with a delta, then evaluates the
     * node; {@link ComponentNode#evaluate(Map)} returns the cached {@link #value()} and never
     * changes time.
     */
    public static final class ClockState {
        private final long highDuration;
        private final long lowDuration;
        private final long phaseOffset;
        private long nowTick;
        private Value value;

        public ClockState(long highDuration, long lowDuration, long phaseOffset) {
            if (highDuration < 1) {
                throw new IllegalArgumentException(
                        "highDuration must be at least 1: " + highDuration);
            }
            if (lowDuration < 1) {
                throw new IllegalArgumentException(
                        "lowDuration must be at least 1: " + lowDuration);
            }
            if (phaseOffset < 0) {
                throw new IllegalArgumentException(
                        "phaseOffset must be non-negative: " + phaseOffset);
            }
            this.highDuration = highDuration;
            this.lowDuration = lowDuration;
            this.phaseOffset = phaseOffset;
            this.nowTick = 0L;
            this.value = valueAt(0L);
        }

        public long highDuration() {
            return highDuration;
        }

        public long lowDuration() {
            return lowDuration;
        }

        public long phaseOffset() {
            return phaseOffset;
        }

        public long cycle() {
            return highDuration + lowDuration;
        }

        public long nowTick() {
            return nowTick;
        }

        public Value value() {
            return value;
        }

        /** Returns the value this clock would emit at absolute tick {@code ticks}. */
        public Value valueAt(long ticks) {
            final var cycle = cycle();
            final var phase = Math.floorMod(phaseOffset, cycle);
            final var position = Math.floorMod(ticks + phase, cycle);
            return position < lowDuration ? Value.FALSE : Value.TRUE;
        }

        /**
         * Sets the absolute simulation tick count and updates the output.
         *
         * @return {@code true} if the output value changed
         */
        public boolean tick(long ticks) {
            if (ticks < 0) {
                throw new IllegalArgumentException("ticks must be non-negative: " + ticks);
            }
            nowTick = ticks;
            final var next = valueAt(ticks);
            if (next.equals(value)) {
                return false;
            }
            value = next;
            return true;
        }

        /**
         * Advances the clock by {@code deltaTicks} ticks.
         *
         * @return {@code true} if the output value changed
         */
        public boolean advance(long deltaTicks) {
            if (deltaTicks < 0) {
                throw new IllegalArgumentException(
                        "deltaTicks must be non-negative: " + deltaTicks);
            }
            return tick(nowTick + deltaTicks);
        }

        /** Resets time to tick 0 and recomputes the output. */
        public void reset() {
            reset(0L);
        }

        /** Sets time to {@code ticks} without requiring an intermediate transition. */
        public void reset(long ticks) {
            if (ticks < 0) {
                throw new IllegalArgumentException("ticks must be non-negative: " + ticks);
            }
            nowTick = ticks;
            value = valueAt(ticks);
        }
    }

    private static Definition createClock(String id, Map<String, String> attrs) {
        final var high = parseLong(
                attr(attrs, "highduration", "high", "1"),
                "highDuration", 1L, Integer.MAX_VALUE);
        final var low = parseLong(
                attr(attrs, "lowduration", "low", "1"),
                "lowDuration", 1L, Integer.MAX_VALUE);
        final var phase = parseLong(
                attr(attrs, "phaseoffset", "phase", "0"),
                "phaseOffset", 0L, Integer.MAX_VALUE);
        parseFacing(attrs.get("facing"), "facing");
        final var state = new ClockState(high, low, phase);
        final var ports = List.of(
                new PortDef("out", PortDirection.OUTPUT, 1, 0, 0));
        final var node = new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", state.value()));
        return new Definition("Clock", id, ports, attrs, state, node);
    }

    // ---------------------------------------------------------------------------------------------
    // Power On Reset

    /**
     * Mutable, time-based state of an upstream {@code POR}.
     *
     * <p>The state starts at {@code startValue()}: {@code TRUE} for the default high-to-low
     * transition ({@code porTransition = 1}), {@code FALSE} for low-to-high ({@code 2}). After
     * {@code PorHighDuration * 1000} milliseconds of simulated time it switches to
     * {@code endValue()} and stays there. {@code PorHighDuration} is validated in [1, 10]
     * seconds, matching upstream. Calling {@link #trigger()} or {@link #trigger(long)}
     * restarts the delay from the current or given time, like upstream's poker reset.
     */
    public static final class PorState {
        private final boolean highToLow;
        private final int highDurationSeconds;
        private long durationMillis;
        private long nowMillis;
        private long startMillis;
        private boolean active;

        public PorState(boolean highToLow, int highDurationSeconds) {
            if (highDurationSeconds < 1 || highDurationSeconds > 10) {
                throw new IllegalArgumentException(
                        "PorHighDuration must be between 1 and 10 seconds: "
                                + highDurationSeconds);
            }
            this.highToLow = highToLow;
            this.highDurationSeconds = highDurationSeconds;
            this.durationMillis = highDurationSeconds * 1000L;
            this.nowMillis = 0L;
            this.startMillis = 0L;
            this.active = true;
        }

        public boolean highToLow() {
            return highToLow;
        }

        public int highDurationSeconds() {
            return highDurationSeconds;
        }

        public long durationMillis() {
            return durationMillis;
        }

        public long nowMillis() {
            return nowMillis;
        }

        public long triggeredAtMillis() {
            return startMillis;
        }

        public boolean active() {
            return active;
        }

        public Value startValue() {
            return highToLow ? Value.TRUE : Value.FALSE;
        }

        public Value endValue() {
            return highToLow ? Value.FALSE : Value.TRUE;
        }

        public Value value() {
            return active ? startValue() : endValue();
        }

        /** Returns the value this POR would emit at absolute time {@code millis}. */
        public Value valueAt(long millis) {
            return millis - startMillis >= durationMillis ? endValue() : startValue();
        }

        /**
         * Sets the absolute simulation time in milliseconds and updates the output.
         *
         * @return {@code true} if the output value changed
         */
        public boolean tick(long millis) {
            if (millis < 0) {
                throw new IllegalArgumentException("millis must be non-negative: " + millis);
            }
            nowMillis = millis;
            final boolean wasActive = active;
            if (active && millis - startMillis >= durationMillis) {
                active = false;
            }
            return wasActive != active;
        }

        /**
         * Advances simulation time by {@code deltaMillis} milliseconds.
         *
         * @return {@code true} if the output value changed
         */
        public boolean advance(long deltaMillis) {
            if (deltaMillis < 0) {
                throw new IllegalArgumentException(
                        "deltaMillis must be non-negative: " + deltaMillis);
            }
            return tick(nowMillis + deltaMillis);
        }

        /**
         * Restarts the power-on delay at the current simulation time.
         *
         * @return {@code true} if the output value changed
         */
        public boolean trigger() {
            return trigger(nowMillis);
        }

        /**
         * Restarts the power-on delay at absolute time {@code millis}.
         *
         * @return {@code true} if the output value changed
         */
        public boolean trigger(long millis) {
            if (millis < 0) {
                throw new IllegalArgumentException("millis must be non-negative: " + millis);
            }
            final boolean changed = value() != startValue();
            nowMillis = millis;
            startMillis = millis;
            active = true;
            return changed;
        }
    }

    private static Definition createPor(String id, Map<String, String> attrs) {
        parseFacing(attrs.get("facing"), "facing");
        parsePorSize(attrs.get("porsize"));
        final boolean highToLow = parsePorTransition(attrs.get("portransition"));
        final var duration = parseInt(
                attr(attrs, "porhighduration", "highduration", "2"),
                "PorHighDuration", 1, 10);
        final var state = new PorState(highToLow, duration);
        final var ports = List.of(
                new PortDef("out", PortDirection.OUTPUT, 1, 0, 0));
        final var node = new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", state.value()));
        return new Definition("POR", id, ports, attrs, state, node);
    }

    private static void parsePorSize(String raw) {
        if (raw == null || raw.isBlank()) {
            return;
        }
        switch (alnumLower(raw)) {
            case "3", "wide" -> {
                return;
            }
            case "1", "medium" -> {
                return;
            }
            case "2", "narrow" -> {
                return;
            }
            default -> throw new IllegalArgumentException("Invalid porsize: " + raw);
        }
    }

    private static boolean parsePorTransition(String raw) {
        if (raw == null || raw.isBlank()) {
            return true;
        }
        return switch (alnumLower(raw)) {
            case "1", "htol", "hightolow" -> true;
            case "2", "ltoh", "lowtohigh" -> false;
            default -> throw new IllegalArgumentException("Invalid porTransition: " + raw);
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Transistor

    /** Immutable configuration of a created {@code Transistor}. */
    public static final class TransistorState {
        private final boolean pType;
        private final int width;
        private final Facing facing;
        private final boolean selectTopRight;

        public TransistorState(boolean pType, int width, Facing facing,
                boolean selectTopRight) {
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException("invalid width: " + width);
            }
            this.pType = pType;
            this.width = width;
            this.facing = Objects.requireNonNull(facing, "facing must not be null");
            this.selectTopRight = selectTopRight;
        }

        public boolean pType() {
            return pType;
        }

        public boolean nType() {
            return !pType;
        }

        public int width() {
            return width;
        }

        public Facing facing() {
            return facing;
        }

        public boolean selectTopRight() {
            return selectTopRight;
        }
    }

    /**
     * Computes one channel terminal's drive from the value on the other terminal and the gate,
     * following upstream {@code Transistor.computeOutput}: a P transistor conducts when the gate
     * is {@code 0} and masks {@code 0} bits to {@code X}; an N transistor conducts when the gate
     * is {@code 1} and masks {@code 1} bits to {@code X}. A known non-conducting gate gives all
     * {@code X} (high impedance). An unknown/error gate turns defined bits into {@code E} while
     * leaving {@code X} bits as {@code X}.
     */
    static Value transistorDrive(Value otherTerminal, Value gate, boolean pType, int width) {
        final var input = fitInput(otherTerminal, width);
        final var gateBit = singleBit(gate);
        final var desired = pType ? Value.Signal.FALSE : Value.Signal.TRUE;
        final var masked = pType ? Value.Signal.FALSE : Value.Signal.TRUE;

        if (gateBit != Value.Signal.TRUE && gateBit != Value.Signal.FALSE) {
            if (input.isFullyDefined()) {
                return Value.error(width);
            }
            var result = Value.unknown(width);
            for (var i = 0; i < width; i++) {
                final var bit = input.get(i);
                result = result.set(i,
                        bit == Value.Signal.UNKNOWN ? Value.Signal.UNKNOWN : Value.Signal.ERROR);
            }
            return result;
        }
        if (gateBit != desired) {
            return Value.unknown(width);
        }
        return maskConducting(input, width, masked);
    }

    private static Value maskConducting(Value input, int width, Value.Signal masked) {
        var result = Value.unknown(width);
        for (var i = 0; i < width; i++) {
            final var bit = input.get(i);
            result = result.set(i, bit == masked ? Value.Signal.UNKNOWN : bit);
        }
        return result;
    }

    private static Definition createTransistor(String id, Map<String, String> attrs) {
        final boolean pType = parseTransistorType(attrs.get("type"));
        final int width = parseWidth(attrs);
        final var facing = parseFacing(attrs.get("facing"), "facing");
        final boolean topRight = parseSelectTopRight(attrs.get("selloc"));
        final var state = new TransistorState(pType, width, facing, topRight);

        final var out = new PortDef("output", PortDirection.BIDIRECTIONAL, width, 0, 0);
        final var in = new PortDef("input", PortDirection.BIDIRECTIONAL, width,
                channelInputDx(facing) * 40, channelInputDy(facing) * 40);
        final var gateXY = gateOffset(facing, topRight);
        final var gate = new PortDef("gate", PortDirection.INPUT, 1, gateXY[0], gateXY[1]);
        final var ports = List.of(out, in, gate);

        final var node = new ComponentNode(id, List.of("output", "input", "gate"),
                List.of("output", "input"), inputs -> {
                    final var gateValue = inputs.get("gate");
                    final var output = transistorDrive(
                            inputs.get("input"), gateValue, pType, width);
                    final var input = transistorDrive(
                            inputs.get("output"), gateValue, pType, width);
                    final var result = new LinkedHashMap<String, Value>(2);
                    result.put("output", output);
                    result.put("input", input);
                    return result;
                });
        return new Definition("Transistor", id, ports, attrs, state, node);
    }

    private static boolean parseTransistorType(String raw) {
        if (raw == null || raw.isBlank()) {
            return true;
        }
        return switch (alnumLower(raw)) {
            case "p", "pmos", "ptype" -> true;
            case "n", "nmos", "ntype" -> false;
            default -> throw new IllegalArgumentException("Invalid transistor type: " + raw);
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Transmission Gate

    /** Immutable configuration of a created {@code Transmission Gate}. */
    public static final class TransmissionGateState {
        private final int width;
        private final Facing facing;
        private final boolean selectTopRight;

        public TransmissionGateState(int width, Facing facing, boolean selectTopRight) {
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException("invalid width: " + width);
            }
            this.width = width;
            this.facing = Objects.requireNonNull(facing, "facing must not be null");
            this.selectTopRight = selectTopRight;
        }

        public int width() {
            return width;
        }

        public Facing facing() {
            return facing;
        }

        public boolean selectTopRight() {
            return selectTopRight;
        }
    }

    /**
     * Computes one channel terminal's drive for a transmission gate, following upstream
     * {@code TransmissionGate.computeOutput}: it conducts when {@code gate0} is known {@code 0}
     * and {@code gate1} is known {@code 1}, passing the other terminal unchanged. Off (known
     * {@code gate0 = 1}, {@code gate1 = 0}) gives all {@code X}. Any other control combination
     * (equal, non-complementary, or containing unknown/error) turns defined input bits into
     * {@code E} and leaves {@code X} bits as {@code X}.
     */
    static Value transmissionGateDrive(Value otherTerminal, Value gate0, Value gate1,
            int width) {
        final var input = fitInput(otherTerminal, width);
        final var g0 = singleBit(gate0);
        final var g1 = singleBit(gate1);
        final boolean g0Known = g0 == Value.Signal.TRUE || g0 == Value.Signal.FALSE;
        final boolean g1Known = g1 == Value.Signal.TRUE || g1 == Value.Signal.FALSE;
        if (g0Known && g1Known && g0 != g1) {
            if (g0 == Value.Signal.TRUE) {
                return Value.unknown(width);
            }
            return input;
        }
        if (input.isFullyDefined()) {
            return Value.error(width);
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width; i++) {
            final var bit = input.get(i);
            result = result.set(i,
                    bit == Value.Signal.UNKNOWN ? Value.Signal.UNKNOWN : Value.Signal.ERROR);
        }
        return result;
    }

    private static Definition createTransmissionGate(String id, Map<String, String> attrs) {
        final int width = parseWidth(attrs);
        final var facing = parseFacing(attrs.get("facing"), "facing");
        final boolean topRight = parseSelectTopRight(attrs.get("selloc"));
        final var state = new TransmissionGateState(width, facing, topRight);

        final var out = new PortDef("output", PortDirection.BIDIRECTIONAL, width, 0, 0);
        final var in = new PortDef("input", PortDirection.BIDIRECTIONAL, width,
                channelInputDx(facing) * 40, channelInputDy(facing) * 40);
        final var dx = channelInputDx(facing);
        final var dy = channelInputDy(facing);
        final var g0xy = new int[] {
                20 * (dx - dy), 20 * (dx + dy)
        };
        final var g1xy = new int[] {
                20 * (dx + dy), 20 * (-dx + dy)
        };
        final boolean flip =
                (facing == Facing.NORTH || facing == Facing.WEST) == topRight;
        final int[] gate0XY;
        final int[] gate1XY;
        if (flip) {
            gate0XY = g1xy;
            gate1XY = g0xy;
        } else {
            gate0XY = g0xy;
            gate1XY = g1xy;
        }
        final var gate0 = new PortDef("gate0", PortDirection.INPUT, 1,
                gate0XY[0], gate0XY[1]);
        final var gate1 = new PortDef("gate1", PortDirection.INPUT, 1,
                gate1XY[0], gate1XY[1]);
        final var ports = List.of(out, in, gate0, gate1);

        final var node = new ComponentNode(id,
                List.of("output", "input", "gate0", "gate1"),
                List.of("output", "input"), inputs -> {
                    final var g0 = inputs.get("gate0");
                    final var g1 = inputs.get("gate1");
                    final var output = transmissionGateDrive(
                            inputs.get("input"), g0, g1, width);
                    final var input = transmissionGateDrive(
                            inputs.get("output"), g0, g1, width);
                    final var result = new LinkedHashMap<String, Value>(2);
                    result.put("output", output);
                    result.put("input", input);
                    return result;
                });
        return new Definition("Transmission Gate", id, ports, attrs, state, node);
    }

    // ---------------------------------------------------------------------------------------------
    // Do Not Connect

    /** Immutable configuration of a created {@code NoConnect} (Do not connect) marker. */
    public static final class NoConnectState {
        private final int width;

        public NoConnectState(int width) {
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException("invalid width: " + width);
            }
            this.width = width;
        }

        public int width() {
            return width;
        }

        /** A no-connect marker is always floating: it never drives its net. */
        public boolean floating() {
            return true;
        }
    }

    private static Definition createNoConnect(String id, Map<String, String> attrs) {
        final int width = parseWidth(attrs);
        final var state = new NoConnectState(width);
        final var ports = List.of(
                new PortDef("inout", PortDirection.BIDIRECTIONAL, width, 0, 0));
        final var node = new ComponentNode(id, List.of("inout"), List.of("inout"),
                inputs -> Map.of());
        return new Definition("NoConnect", id, ports, attrs, state, node);
    }

    // ---------------------------------------------------------------------------------------------
    // Shared geometry / value helpers

    private static int channelInputDx(Facing facing) {
        return switch (facing) {
            case EAST -> -1;
            case WEST -> 1;
            case NORTH, SOUTH -> 0;
        };
    }

    private static int channelInputDy(Facing facing) {
        return switch (facing) {
            case NORTH -> 1;
            case SOUTH -> -1;
            case EAST, WEST -> 0;
        };
    }

    /**
     * Gate offset for the transistor and the transmission gate's non-flipped gate pair, exactly
     * as in upstream {@code updatePorts}.
     */
    private static int[] gateOffset(Facing facing, boolean topRight) {
        final var dx = channelInputDx(facing);
        final var dy = channelInputDy(facing);
        final boolean flip =
                (facing == Facing.NORTH || facing == Facing.WEST) == topRight;
        if (flip) {
            return new int[] {20 * (dx + dy), 20 * (-dx + dy)};
        }
        return new int[] {20 * (dx - dy), 20 * (dx + dy)};
    }

    private static Value fitInput(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width && i < value.width(); i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    private static Value.Signal singleBit(Value value) {
        if (value == null || value.width() != 1) {
            return Value.Signal.UNKNOWN;
        }
        return value.get(0);
    }
}
