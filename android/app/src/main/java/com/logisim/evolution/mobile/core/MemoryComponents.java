package com.logisim.evolution.mobile.core;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Factories and upstream-compatible port layouts for the eleven components of the
 * Logisim-evolution {@code Memory} library.
 *
 * <p>Entry point: {@link #create(String, String, Map)} takes the catalog component name (for
 * example {@code "D Flip-Flop"}, {@code "Shift Register"}, {@code "Dual Port RAM"}), the node id
 * and the raw {@code .circ} attribute map. The returned {@link Definition} contains the
 * {@link ComponentNode} (whose evaluator retains state across calls) and the upstream port
 * metadata ({@link PortDef} name, direction, width and canvas offset {@code dx}/{@code dy}).
 *
 * <p>Port order and coordinates follow upstream {@code std/memory}; both {@code classic} and
 * {@code evolution} appearances are supported. Port names are stable within this factory:
 *
 * <ul>
 *   <li>flip-flops: data inputs ({@code d}, {@code t}, {@code j}/{@code k}, {@code s}/{@code r}),
 *       {@code clock}, {@code reset}, {@code set}, outputs {@code q} and {@code qbar};</li>
 *   <li>register: {@code d}, {@code clock}, {@code clear}, {@code enable}, {@code q};</li>
 *   <li>counter: {@code d}, {@code clock}, {@code clear}, {@code load}, {@code updown},
 *       {@code enable}, outputs {@code q} and {@code carry};</li>
 *   <li>shift register: {@code in}, {@code shift}, {@code clock}, {@code clear}, {@code load},
 *       {@code out}, and parallel stage ports {@code stageIn0..N-1} / {@code stageOut0..N-1};</li>
 *   <li>random generator: {@code clock}, {@code enable}, {@code reset}, {@code out};</li>
 *   <li>RAM/ROM/Dual Port RAM: {@code addr} ({@code addrA}/{@code addrB} for dual port),
 *       {@code dataOut}/{@code dataIn} (or {@code data}/{@code dataA}/{@code dataB} for a
 *       bidirectional bus), {@code oe}, {@code we}, {@code clock}, {@code le0..},
 *       {@code be0..}, {@code clear}.</li>
 * </ul>
 *
 * <p>Known limits relative to the desktop upstream implementation:
 *
 * <ul>
 *   <li>Memory storage is two-state (known words), like upstream {@code MemContents}; unknown
 *       write data converts with upstream {@code Value.toLongValue()} (all ones). Addresses with
 *       {@code X} read as unknown and addresses with {@code E} read as error.</li>
 *   <li>RAM/ROM/Dual Port RAM use {@link RegisterFile} for address widths up to 20 and a sparse
 *       map for 21..24 (upstream allows 2..24).</li>
 *   <li>The upstream {@code MemStartUnknown=true} preference randomizes RAM contents; this
 *       factory defaults to zero-initialized contents and can initialize sequential components
 *       to unknown through the optional {@code startupUnknown} attribute. It does not reproduce
 *       the upstream random memory fill.</li>
 *   <li>The HEX loader supports {@code addr/data:} wrappers, {@code v2.0 raw} (including
 *       {@code count*value}), {@code v3.0 hex words plain/addressed} and {@code v3.0 hex bytes
 *       plain/addressed big-endian/little-endian}. Binary and escaped-ASCII HEX formats are not
 *       parsed.</li>
 * </ul>
 */
public final class MemoryComponents {

    private MemoryComponents() {
    }

    /** Signal direction of a port; {@link #INOUT} models an upstream bidirectional data bus. */
    public enum Direction {
        INPUT,
        OUTPUT,
        INOUT
    }

    /** One port of a Memory component with its upstream offset from the component origin. */
    public static final class PortDef {
        private final String name;
        private final Direction direction;
        private final int width;
        private final int dx;
        private final int dy;

        PortDef(String name, Direction direction, int width, int dx, int dy) {
            this.name = Objects.requireNonNull(name, "name must not be null");
            this.direction = Objects.requireNonNull(direction, "direction must not be null");
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
            }
            this.width = width;
            this.dx = dx;
            this.dy = dy;
        }

        public String name() {
            return name;
        }

        public Direction direction() {
            return direction;
        }

        public int width() {
            return width;
        }

        public int dx() {
            return dx;
        }

        public int dy() {
            return dy;
        }

        public boolean input() {
            return direction != Direction.OUTPUT;
        }

        public boolean output() {
            return direction != Direction.INPUT;
        }

        @Override
        public String toString() {
            return name + ":" + direction + "[" + width + "]@(" + dx + "," + dy + ")";
        }
    }

    /**
     * A built Memory component: its stateful {@link ComponentNode}, port metadata and, for RAM,
     * ROM and Dual Port RAM, direct contents access.
     */
    public static final class Definition {
        private final String componentName;
        private final String id;
        private final ComponentNode node;
        private final List<PortDef> ports;
        private final MemoryAccess memory;

        Definition(String componentName, String id, ComponentNode node, List<PortDef> ports,
                MemoryAccess memory) {
            this.componentName = componentName;
            this.id = id;
            this.node = node;
            this.ports = List.copyOf(ports);
            this.memory = memory;
        }

        public String componentName() {
            return componentName;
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
            for (final var port : ports) {
                if (port.name().equals(name)) {
                    return port;
                }
            }
            return null;
        }

        public boolean isMemory() {
            return memory != null;
        }

        /** Address port width of a RAM/ROM/Dual Port RAM definition. */
        public int addressWidth() {
            final PortDef addr = port("addr") != null ? port("addr") : port("addrA");
            if (addr == null) {
                throw new UnsupportedOperationException(
                        componentName + " has no memory address port");
            }
            return addr.width();
        }

        /** Data word width of a RAM/ROM/Dual Port RAM definition. */
        public int dataWidth() {
            for (final String candidate : new String[] {
                    "dataOut", "data", "dataOutA", "dataA", "dataOut0", "data0", "dataIn"}) {
                final PortDef p = port(candidate);
                if (p != null) {
                    return p.width();
                }
            }
            for (final PortDef p : ports) {
                if (p.name().startsWith("data")) {
                    return p.width();
                }
            }
            throw new UnsupportedOperationException(
                    componentName + " has no memory data port");
        }

        /** True for ROM definitions, whose contents are still editable through {@link #write}. */
        public boolean isRom() {
            return "ROM".equals(componentName);
        }

        /** Loads upstream HEX text into a RAM/ROM/Dual Port RAM after clearing it. */
        public void loadHex(String text) {
            requireMemory().loadHex(text);
        }

        /** Clears a RAM/ROM/Dual Port RAM to known zeroes. */
        public void clear() {
            requireMemory().clear();
        }

        /** Reads one word from a RAM/ROM/Dual Port RAM; out-of-range addresses read as zero. */
        public Value read(long address) {
            return requireMemory().read(address);
        }

        /** Writes one word into a RAM/ROM/Dual Port RAM (edits ROM contents directly as well). */
        public void write(long address, Value value) {
            requireMemory().write(address, value);
        }

        /** Writes one known word into a RAM/ROM/Dual Port RAM. */
        public void write(long address, long value) {
            requireMemory().write(address, value);
        }

        private MemoryAccess requireMemory() {
            if (memory == null) {
                throw new UnsupportedOperationException(
                        componentName + " does not expose memory contents");
            }
            return memory;
        }

        @Override
        public String toString() {
            return "Definition{name=" + componentName + ", id=" + id + ", ports=" + ports + "}";
        }
    }

    /**
     * Creates one Memory component.
     *
     * @param componentName upstream catalog name
     * @param id stable component id
     * @param attributes raw {@code .circ} attributes, may be {@code null}
     * @throws IllegalArgumentException for an unknown component or invalid attribute value
     */
    public static Definition create(String componentName, String id,
            Map<String, String> attributes) {
        Objects.requireNonNull(componentName, "componentName must not be null");
        final var attrs = new AttrMap(attributes);
        return switch (componentName) {
            case "D Flip-Flop" -> createFlipFlop(componentName, id, attrs, FlipFlopKind.D);
            case "T Flip-Flop" -> createFlipFlop(componentName, id, attrs, FlipFlopKind.T);
            case "J-K Flip-Flop" -> createFlipFlop(componentName, id, attrs, FlipFlopKind.JK);
            case "S-R Flip-Flop" -> createFlipFlop(componentName, id, attrs, FlipFlopKind.SR);
            case "Register" -> createRegister(componentName, id, attrs);
            case "Counter" -> createCounter(componentName, id, attrs);
            case "Shift Register" -> createShiftRegister(componentName, id, attrs);
            case "Random Generator" -> createRandom(componentName, id, attrs);
            case "RAM" -> createMemory(componentName, id, attrs, MemoryKind.RAM);
            case "ROM" -> createMemory(componentName, id, attrs, MemoryKind.ROM);
            case "Dual Port RAM" -> createMemory(componentName, id, attrs, MemoryKind.DUAL_RAM);
            default -> throw new IllegalArgumentException(
                    "Unsupported Memory component: " + componentName);
        };
    }

    // ---------------------------------------------------------------------------------------
    // Flip-flops
    // ---------------------------------------------------------------------------------------

    private enum FlipFlopKind {
        D,
        T,
        JK,
        SR
    }

    private static Definition createFlipFlop(String componentName, String id, AttrMap attrs,
            FlipFlopKind kind) {
        final boolean allowLevel = kind == FlipFlopKind.D || kind == FlipFlopKind.SR;
        final var trigger = parseTrigger(attrs, allowLevel);
        final boolean classic = isClassic(attrs);
        final boolean startupUnknown = startupUnknown(attrs);
        final Value initialQ = startupUnknown ? Value.UNKNOWN : Value.FALSE;

        final List<String> inputNames;
        final List<String> outputNames;
        final List<PortDef> portDefs = new ArrayList<>();
        final int inputCount;
        switch (kind) {
            case D -> {
                inputCount = 1;
                inputNames = List.of("d");
            }
            case T -> {
                inputCount = 1;
                inputNames = List.of("t");
            }
            case JK -> {
                inputCount = 2;
                inputNames = List.of("j", "k");
            }
            case SR -> {
                inputCount = 2;
                inputNames = List.of("s", "r");
            }
            default -> throw new IllegalStateException();
        }
        final var nodeInputs = new ArrayList<String>(inputNames);
        nodeInputs.addAll(List.of("clock", "reset", "set"));
        outputNames = List.of("q", "qbar");

        final int total = inputCount + 5;
        final PortDef[] ps = new PortDef[total];
        if (classic) {
            if (inputCount == 1) {
                ps[0] = port(inputNames.get(0), Direction.INPUT, 1, -40, 20);
                ps[1] = port("clock", Direction.INPUT, 1, -40, 0);
            } else {
                ps[0] = port(inputNames.get(0), Direction.INPUT, 1, -40, 0);
                ps[1] = port(inputNames.get(1), Direction.INPUT, 1, -40, 20);
                ps[2] = port("clock", Direction.INPUT, 1, -40, 10);
            }
            ps[inputCount + 1] = port("q", Direction.OUTPUT, 1, 0, 0);
            ps[inputCount + 2] = port("qbar", Direction.OUTPUT, 1, 0, 20);
            ps[inputCount + 3] = port("reset", Direction.INPUT, 1, -10, 30);
            ps[inputCount + 4] = port("set", Direction.INPUT, 1, -30, 30);
        } else {
            if (inputCount == 1) {
                ps[0] = port(inputNames.get(0), Direction.INPUT, 1, -10, 10);
                ps[1] = port("clock", Direction.INPUT, 1, -10, 50);
            } else {
                ps[0] = port(inputNames.get(0), Direction.INPUT, 1, -10, 10);
                ps[1] = port(inputNames.get(1), Direction.INPUT, 1, -10, 30);
                ps[2] = port("clock", Direction.INPUT, 1, -10, 50);
            }
            ps[inputCount + 1] = port("q", Direction.OUTPUT, 1, 50, 10);
            ps[inputCount + 2] = port("qbar", Direction.OUTPUT, 1, 50, 50);
            ps[inputCount + 3] = port("reset", Direction.INPUT, 1, 20, 60);
            ps[inputCount + 4] = port("set", Direction.INPUT, 1, 20, 0);
        }
        portDefs.addAll(Arrays.asList(ps));

        final ComponentNode node;
        if (kind == FlipFlopKind.D) {
            final var tracker = new ClockTracker();
            final var state = new DFlipFlop[] {new DFlipFlop(initialQ, Value.FALSE)};
            node = new ComponentNode(id, nodeInputs, outputNames, in -> {
                final Value clk = single(in.get("clock"));
                final boolean triggered = tracker.update(clk, trigger);
                final Value rst = single(in.get("reset"));
                final Value set = single(in.get("set"));
                final boolean rstTrue = rst == Value.TRUE;
                final boolean setTrue = set == Value.TRUE;
                final Value current = state[0].getQ();
                final Value nextQ;
                if (rstTrue || setTrue) {
                    nextQ = new DFlipFlop(current, Value.FALSE)
                            .update(Value.FALSE, Value.FALSE, Value.TRUE,
                                    setTrue ? Value.TRUE : Value.FALSE,
                                    rstTrue ? Value.TRUE : Value.FALSE)
                            .getQ();
                } else if (triggered) {
                    final Value d = single(in.get("d"));
                    if (d == Value.TRUE || d == Value.FALSE) {
                        nextQ = new DFlipFlop(current, Value.FALSE)
                                .update(Value.TRUE, d, Value.TRUE, Value.FALSE, Value.FALSE)
                                .getQ();
                    } else {
                        // Upstream keeps Q when the sampled data is X/E.
                        nextQ = current;
                    }
                } else {
                    nextQ = current;
                }
                state[0] = new DFlipFlop(nextQ, Value.FALSE);
                return Map.of("q", nextQ, "qbar", nextQ.not());
            });
        } else {
            final var tracker = new ClockTracker();
            final var q = new Value[] {initialQ};
            node = new ComponentNode(id, nodeInputs, outputNames, in -> {
                final Value clk = single(in.get("clock"));
                final boolean triggered = tracker.update(clk, trigger);
                final Value rst = single(in.get("reset"));
                final Value set = single(in.get("set"));
                final boolean rstTrue = rst == Value.TRUE;
                final boolean setTrue = set == Value.TRUE;
                Value current = q[0];
                Value nextQ = current;

                if (rstTrue || setTrue) {
                    nextQ = rstTrue ? Value.FALSE : Value.TRUE;
                } else if (triggered) {
                    nextQ = switch (kind) {
                        case T -> updateT(current, single(in.get("t")));
                        case JK -> updateJK(current, single(in.get("j")), single(in.get("k")));
                        case SR -> updateSR(current, single(in.get("s")), single(in.get("r")));
                        default -> current;
                    };
                }
                q[0] = nextQ;
                return Map.of("q", nextQ, "qbar", nextQ.not());
            });
        }
        return new Definition(componentName, id, node, portDefs, null);
    }

    private static Value updateT(Value q, Value t) {
        if (q == Value.UNKNOWN) {
            // Upstream TFlipFlop resolves an unknown current state to FALSE before computing.
            return t == Value.TRUE ? Value.TRUE : Value.FALSE;
        }
        if ((q == Value.TRUE || q == Value.FALSE)
                && (t == Value.TRUE || t == Value.FALSE)) {
            return new Sequential.TFlipFlop(q, Value.FALSE)
                    .update(Value.TRUE, t, Value.TRUE, Value.FALSE, Value.FALSE)
                    .getQ();
        }
        return q;
    }

    private static Value updateJK(Value q, Value j, Value k) {
        if ((j != Value.TRUE && j != Value.FALSE) || (k != Value.TRUE && k != Value.FALSE)) {
            return q;
        }
        final Value packed = Value.known(2, (j == Value.TRUE ? 2L : 0L) | (k == Value.TRUE ? 1L : 0L));
        final Value candidate = new Sequential.JKFlipFlop(q, Value.FALSE)
                .update(Value.TRUE, packed, Value.TRUE, Value.FALSE, Value.FALSE)
                .getQ();
        return candidate == Value.TRUE || candidate == Value.FALSE ? candidate : q;
    }

    private static Value updateSR(Value q, Value s, Value r) {
        if ((s != Value.TRUE && s != Value.FALSE) || (r != Value.TRUE && r != Value.FALSE)) {
            return q;
        }
        final Value packed = Value.known(2, (s == Value.TRUE ? 1L : 0L) | (r == Value.TRUE ? 2L : 0L));
        final Value candidate = new Sequential.SRFlipFlop(q, Value.FALSE)
                .update(Value.TRUE, packed, Value.TRUE, Value.FALSE, Value.FALSE)
                .getQ();
        return candidate == Value.TRUE || candidate == Value.FALSE ? candidate : q;
    }

    // ---------------------------------------------------------------------------------------
    // Register
    // ---------------------------------------------------------------------------------------

    private static Definition createRegister(String componentName, String id, AttrMap attrs) {
        final int width = attrs.integer("width", 8, 1, Value.MAX_WIDTH);
        final var trigger = parseTrigger(attrs, true);
        final boolean classic = isClassic(attrs);
        final boolean startupUnknown = startupUnknown(attrs);

        final List<PortDef> ports = List.of(
                classic ? port("q", Direction.OUTPUT, width, 0, 0)
                        : port("q", Direction.OUTPUT, width, 60, 30),
                classic ? port("d", Direction.INPUT, width, -30, 0)
                        : port("d", Direction.INPUT, width, 0, 30),
                classic ? port("clock", Direction.INPUT, 1, -20, 20)
                        : port("clock", Direction.INPUT, 1, 0, 70),
                classic ? port("clear", Direction.INPUT, 1, -10, 20)
                        : port("clear", Direction.INPUT, 1, 30, 90),
                classic ? port("enable", Direction.INPUT, 1, -30, 10)
                        : port("enable", Direction.INPUT, 1, 0, 50));
        final var inputs = List.of("d", "clock", "clear", "enable");
        final var outputs = List.of("q");
        final var tracker = new ClockTracker();
        final var value = new Value[] {
                startupUnknown ? Value.unknown(width) : Value.known(width, 0L)};
        final var zero = Value.known(width, 0L);
        final ComponentNode node = new ComponentNode(id, inputs, outputs, in -> {
            final Value clk = single(in.get("clock"));
            final boolean triggered = tracker.update(clk, trigger);
            final Value clr = single(in.get("clear"));
            if (clr == Value.TRUE) {
                value[0] = zero;
            } else if (triggered && single(in.get("enable")) != Value.FALSE) {
                value[0] = fitWidth(in.get("d"), width);
            }
            return Map.of("q", value[0]);
        });
        return new Definition(componentName, id, node, ports, null);
    }

    // ---------------------------------------------------------------------------------------
    // Counter
    // ---------------------------------------------------------------------------------------

    private static Definition createCounter(String componentName, String id, AttrMap attrs) {
        final int width = attrs.integer("width", 8, 1, Value.MAX_WIDTH);
        final long widthMask = mask(width);
        final long max = parseCounterMax(attrs.get("max"), widthMask) & widthMask;
        final String onGoal = attrs.option("ongoal", "onGoal", "wrap");
        if (!onGoal.equals("wrap") && !onGoal.equals("stay")
                && !onGoal.equals("continue") && !onGoal.equals("load")) {
            throw new IllegalArgumentException("Invalid Counter ongoal: " + onGoal);
        }
        final var trigger = parseTrigger(attrs, false);
        final boolean classic = isClassic(attrs);
        final boolean startupUnknown = startupUnknown(attrs);
        final int symbolWidth = 150 + ((width - 8) / 5) * 10;

        final List<PortDef> ports = List.of(
                classic ? port("q", Direction.OUTPUT, width, 0, 0)
                        : port("q", Direction.OUTPUT, width, symbolWidth + 40,
                                width == 1 ? 120 : 110),
                classic ? port("d", Direction.INPUT, width, -30, 0)
                        : port("d", Direction.INPUT, width, 0, width == 1 ? 120 : 110),
                classic ? port("clock", Direction.INPUT, 1, -20, 20)
                        : port("clock", Direction.INPUT, 1, 0, 80),
                classic ? port("clear", Direction.INPUT, 1, -10, 20)
                        : port("clear", Direction.INPUT, 1, 0, 20),
                classic ? port("load", Direction.INPUT, 1, -30, -10)
                        : port("load", Direction.INPUT, 1, 0, 30),
                classic ? port("updown", Direction.INPUT, 1, -20, -20)
                        : port("updown", Direction.INPUT, 1, 0, 50),
                classic ? port("enable", Direction.INPUT, 1, -30, 10)
                        : port("enable", Direction.INPUT, 1, 0, 70),
                classic ? port("carry", Direction.OUTPUT, 1, 0, 10)
                        : port("carry", Direction.OUTPUT, 1, 40 + symbolWidth, 50));

        final var inputs = List.of("d", "clock", "clear", "load", "updown", "enable");
        final var outputs = List.of("q", "carry");
        final var tracker = new ClockTracker();
        final var value = new Value[] {
                startupUnknown ? Value.unknown(width) : Value.known(width, 0L)};
        final var maxBig = unsigned(max);
        final var maskBig = unsigned(widthMask);
        final var zero = Value.known(width, 0L);
        final ComponentNode node = new ComponentNode(id, inputs, outputs, in -> {
            final Value clk = single(in.get("clock"));
            final boolean triggered = tracker.update(clk, trigger);
            final Value clr = single(in.get("clear"));
            final Value ld = single(in.get("load"));
            final Value en = single(in.get("enable"));
            final Value ud = single(in.get("updown"));
            final Value din = fitWidth(in.get("d"), width);
            final Value oldVal = value[0];

            final boolean load = ld == Value.TRUE;
            final boolean enable = en != Value.FALSE;
            final boolean up = ud != Value.FALSE;
            final boolean allKnown = isKnown(clr) && isKnown(ld) && isKnown(en)
                    && isKnown(ud) && din.isFullyDefined() && oldVal.isFullyDefined();

            Value newValue;
            boolean carry;
            if (clr == Value.TRUE) {
                newValue = zero;
                carry = false;
            } else if (maxBig.equals(maskBig) && onGoal.equals("wrap") && allKnown) {
                final var direction = up ? Counter.Direction.UP : Counter.Direction.DOWN;
                final var counter = new Counter(width, direction, oldVal, Value.FALSE);
                final var next = counter.update(
                        triggered ? Value.TRUE : Value.FALSE,
                        din,
                        enable ? Value.TRUE : Value.FALSE,
                        load ? Value.TRUE : Value.FALSE,
                        Value.FALSE,
                        Value.FALSE);
                newValue = next.getValue();
                final var goal = up ? maxBig : BigInteger.ZERO;
                carry = unsigned(toLongUpstream(newValue)).equals(goal);
            } else {
                final var oldValue = unsigned(toLongUpstream(oldVal));
                final var loadValue = unsigned(toLongUpstream(din));
                BigInteger newVal;
                if (!triggered) {
                    newVal = oldValue;
                } else if (load) {
                    newVal = loadValue;
                    if (newVal.compareTo(maxBig) > 0) {
                        newVal = newVal.and(maxBig);
                    }
                } else if (!oldVal.isFullyDefined()) {
                    newVal = null;
                } else if (enable) {
                    final var goal = up ? maxBig : BigInteger.ZERO;
                    if (oldValue.compareTo(goal) == 0) {
                        newVal = switch (onGoal) {
                            case "stay" -> oldValue;
                            case "load" -> {
                                var loaded = loadValue;
                                if (loaded.compareTo(maxBig) > 0) {
                                    loaded = loaded.and(maxBig);
                                }
                                yield loaded;
                            }
                            case "continue" -> up ? oldValue.add(BigInteger.ONE)
                                    : oldValue.subtract(BigInteger.ONE);
                            default -> up ? BigInteger.ZERO : maxBig;
                        };
                    } else {
                        newVal = up ? oldValue.add(BigInteger.ONE)
                                : oldValue.subtract(BigInteger.ONE);
                    }
                } else {
                    newVal = oldValue;
                }
                newValue = newVal == null
                        ? Value.error(width)
                        : Value.known(width, newVal.longValue());
                final var compVal = up ? maxBig : BigInteger.ZERO;
                carry = newVal != null && newVal.compareTo(compVal) == 0;
            }
            value[0] = newValue;
            return Map.of("q", newValue, "carry", carry ? Value.TRUE : Value.FALSE);
        });
        return new Definition(componentName, id, node, ports, null);
    }

    // ---------------------------------------------------------------------------------------
    // Shift Register
    // ---------------------------------------------------------------------------------------

    private static Definition createShiftRegister(String componentName, String id, AttrMap attrs) {
        final int width = attrs.integer("width", 1, 1, Value.MAX_WIDTH);
        final int length = attrs.integer("length", 8, 1, 64);
        final boolean parallel = attrs.bool("parallel", true);
        final var trigger = parseTrigger(attrs, false);
        final boolean classic = isClassic(attrs);
        final boolean startupUnknown = startupUnknown(attrs);
        final int symbolWidth = 100;
        // Upstream classic bounds: parallel -> (0,-20,20+10*len,40), non-parallel -> (0,-20,30,40).
        final int classicWidth = parallel ? 20 + 10 * length : 30;
        final int outX = classic ? classicWidth : symbolWidth + 20;

        final int parallelOutputs = classic ? length : length - 1;
        final PortDef[] ps = new PortDef[classic
                ? (parallel ? 6 + 2 * length : 5)
                : (parallel ? 6 + 2 * length - 1 : 5)];
        ps[0] = port("in", Direction.INPUT, width, 0, classic ? 0 : 80);
        ps[1] = port("shift", Direction.INPUT, 1, 0, classic ? -10 : 40);
        ps[2] = port("clock", Direction.INPUT, 1, 0, classic ? 10 : 50);
        ps[3] = port("clear", Direction.INPUT, 1, classic ? 10 : 0, classic ? 20 : 20);
        ps[4] = port("out", Direction.OUTPUT, width, outX, classic ? 0 : 70 + length * 20);
        if (parallel) {
            ps[5] = port("load", Direction.INPUT, 1, classic ? 10 : 0, classic ? -20 : 30);
            for (var i = 0; i < length; i++) {
                if (classic) {
                    ps[6 + 2 * i] = port("stageIn" + i, Direction.INPUT, width,
                            20 + 10 * i, -20);
                    ps[7 + 2 * i] = port("stageOut" + i, Direction.OUTPUT, width,
                            20 + 10 * i, 20);
                } else {
                    ps[6 + 2 * i] = port("stageIn" + i, Direction.INPUT, width,
                            0, 90 + i * 20);
                    if (i < length - 1) {
                        ps[7 + 2 * i] = port("stageOut" + i, Direction.OUTPUT, width,
                                symbolWidth + 20, 90 + i * 20);
                    }
                }
            }
        }
        final List<PortDef> ports = new ArrayList<>();
        for (final var p : ps) {
            if (p != null) {
                ports.add(p);
            }
        }

        final var inputs = new ArrayList<String>();
        inputs.add("in");
        inputs.add("shift");
        inputs.add("clock");
        inputs.add("clear");
        if (parallel) {
            inputs.add("load");
            for (var i = 0; i < length; i++) {
                inputs.add("stageIn" + i);
            }
        }
        final var outputs = new ArrayList<String>();
        outputs.add("out");
        if (parallel) {
            for (var i = 0; i < parallelOutputs; i++) {
                outputs.add("stageOut" + i);
            }
        }

        final var stages = new Value[length];
        Arrays.fill(stages,
                startupUnknown ? Value.unknown(width) : Value.known(width, 0L));
        final var zero = Value.known(width, 0L);
        final var tracker = new ClockTracker();
        final ComponentNode node = new ComponentNode(id, inputs, outputs, in -> {
            final Value clk = single(in.get("clock"));
            final boolean triggered = tracker.update(clk, trigger);
            final Value clr = single(in.get("clear"));
            final Value ld = single(in.get("load"));
            final Value sh = single(in.get("shift"));
            final Value serialIn = fitWidth(in.get("in"), width);
            final boolean doLoad = parallel && ld == Value.TRUE;
            final boolean doShift = sh != Value.FALSE;

            boolean clean = width == 1 && triggered && clr != Value.TRUE
                    && (doLoad || doShift) && isKnown(clr) && isKnown(ld) && isKnown(sh);
            if (clean) {
                for (final var stage : stages) {
                    clean &= stage == Value.TRUE || stage == Value.FALSE;
                }
                if (doLoad) {
                    for (var i = 0; i < length; i++) {
                        final var v = fitWidth(in.get("stageIn" + i), 1);
                        clean &= v == Value.TRUE || v == Value.FALSE;
                    }
                } else {
                    clean &= serialIn == Value.TRUE || serialIn == Value.FALSE;
                }
            }

            if (clean) {
                // Reuse the existing single-bit string shift register for the clean two-state
                // path; width > 1 or X/E data uses the value-preserving path below.
                long currentBits = 0L;
                for (var i = 0; i < length; i++) {
                    if (stages[i] == Value.TRUE) {
                        currentBits |= 1L << i;
                    }
                }
                long parallelBits = 0L;
                if (doLoad) {
                    for (var i = 0; i < length; i++) {
                        if (fitWidth(in.get("stageIn" + i), 1) == Value.TRUE) {
                            parallelBits |= 1L << i;
                        }
                    }
                }
                final var register = new ShiftRegister(length, ShiftRegister.Direction.LEFT,
                        Value.known(length, currentBits), Value.FALSE);
                final var next = register.update(
                        triggered ? Value.TRUE : Value.FALSE,
                        serialIn,
                        Value.known(length, parallelBits),
                        doShift ? Value.TRUE : Value.FALSE,
                        doLoad ? Value.TRUE : Value.FALSE,
                        Value.FALSE,
                        Value.FALSE);
                final var nextWord = next.getValue();
                for (var i = 0; i < length; i++) {
                    stages[i] = nextWord.get(i) == Value.Signal.TRUE ? Value.TRUE : Value.FALSE;
                }
            } else {
                if (clr == Value.TRUE) {
                    Arrays.fill(stages, zero);
                } else if (triggered) {
                    if (doLoad) {
                        for (var i = 0; i < length; i++) {
                            stages[i] = fitWidth(in.get("stageIn" + i), width);
                        }
                    } else if (doShift) {
                        final var next = new Value[length];
                        next[0] = serialIn;
                        for (var i = 1; i < length; i++) {
                            next[i] = stages[i - 1];
                        }
                        System.arraycopy(next, 0, stages, 0, length);
                    }
                }
            }

            final Map<String, Value> result = new LinkedHashMap<>();
            result.put("out", stages[length - 1]);
            if (parallel) {
                for (var i = 0; i < parallelOutputs; i++) {
                    result.put("stageOut" + i, stages[i]);
                }
            }
            return result;
        });
        return new Definition(componentName, id, node, ports, null);
    }

    // ---------------------------------------------------------------------------------------
    // Random Generator
    // ---------------------------------------------------------------------------------------

    private static Definition createRandom(String componentName, String id, AttrMap attrs) {
        final int width = attrs.integer("width", 8, 1, Value.MAX_WIDTH);
        final int seed = attrs.integer("seed", 0, Integer.MIN_VALUE, Integer.MAX_VALUE);
        final var trigger = parseTrigger(attrs, false);
        final boolean classic = isClassic(attrs);
        final List<PortDef> ports = classic
                ? List.of(
                        port("out", Direction.OUTPUT, width, 40, 20),
                        port("clock", Direction.INPUT, 1, 10, 40),
                        port("enable", Direction.INPUT, 1, 0, 30),
                        port("reset", Direction.INPUT, 1, 30, 40))
                : List.of(
                        port("out", Direction.OUTPUT, width, 80, 80),
                        port("clock", Direction.INPUT, 1, 0, 50),
                        port("enable", Direction.INPUT, 1, 0, 40),
                        port("reset", Direction.INPUT, 1, 0, 30));

        final var tracker = new ClockTracker();
        final var state = new XoshiroState(seed);
        final ComponentNode node = new ComponentNode(id,
                List.of("clock", "enable", "reset"), List.of("out"), in -> {
                    final Value clk = single(in.get("clock"));
                    final boolean triggered = tracker.update(clk, trigger);
                    final Value rst = single(in.get("reset"));
                    state.propagateReset(rst, seed);
                    if (rst == Value.TRUE) {
                        state.reset();
                    } else if (triggered && single(in.get("enable")) != Value.FALSE) {
                        state.step();
                    }
                    return Map.of("out", Value.known(width, state.value()));
                });
        return new Definition(componentName, id, node, ports, null);
    }

    private static final class XoshiroState {
        private long resetSeed;
        private long[] generatorState;
        private long value;
        private Value oldReset = Value.UNKNOWN;
        private final int seedAttribute;

        XoshiroState(int seedAttribute) {
            this.seedAttribute = seedAttribute;
            resetSeed = randomSeed(seedAttribute);
            reset();
        }

        void propagateReset(Value reset, int seed) {
            if (oldReset == Value.FALSE && reset == Value.TRUE) {
                resetSeed = randomSeed(seed);
            }
            oldReset = reset;
        }

        void reset() {
            generatorState = initialState(resetSeed);
            value = currentValue();
        }

        void step() {
            final long shiftedState1 = generatorState[1] << 17;
            generatorState[2] ^= generatorState[0];
            generatorState[3] ^= generatorState[1];
            generatorState[1] ^= generatorState[2];
            generatorState[0] ^= generatorState[3];
            generatorState[2] ^= shiftedState1;
            generatorState[3] = Long.rotateLeft(generatorState[3], 45);
            value = currentValue();
        }

        long value() {
            return value;
        }

        private long currentValue() {
            return Long.rotateLeft(generatorState[0] + generatorState[3], 23)
                    + generatorState[0];
        }

        private long randomSeed(int rawSeed) {
            long ret = Integer.toUnsignedLong(rawSeed);
            if (ret == 0L) {
                ret = System.currentTimeMillis();
                if (ret == resetSeed) {
                    ret += 0x9E3779B97F4A7C15L;
                }
            }
            return ret;
        }

        private static long[] initialState(long seed) {
            final var result = new long[4];
            var splitMixState = seed;
            for (var i = 0; i < result.length; i++) {
                splitMixState += 0x9E3779B97F4A7C15L;
                var v = splitMixState;
                v = (v ^ (v >>> 30)) * 0xBF58476D1CE4E5B9L;
                v = (v ^ (v >>> 27)) * 0x94D049BB133111EBL;
                result[i] = v ^ (v >>> 31);
            }
            return result;
        }
    }

    // ---------------------------------------------------------------------------------------
    // RAM / ROM / Dual Port RAM
    // ---------------------------------------------------------------------------------------

    private enum MemoryKind {
        RAM,
        ROM,
        DUAL_RAM
    }

    private enum Trigger {
        RISING,
        FALLING,
        HIGH,
        LOW
    }

    private interface MemoryAccess {
        void loadHex(String text);

        void clear();

        Value read(long address);

        void write(long address, Value value);

        void write(long address, long value);
    }

    private interface MemoryStore {
        long read(long address);

        void write(long address, long value);

        void clear();
    }

    private static final class RegisterFileStore implements MemoryStore {
        private final int addressWidth;
        private final int dataWidth;
        private final long mask;
        private RegisterFile file;
        private boolean dirty;

        RegisterFileStore(int addressWidth, int dataWidth) {
            this.addressWidth = addressWidth;
            this.dataWidth = dataWidth;
            this.mask = mask(dataWidth);
            this.file = new RegisterFile(addressWidth, dataWidth, RegisterFile.InitialValue.ZERO);
        }

        @Override
        public long read(long address) {
            if (address < 0 || address >= file.depth()) {
                return 0L;
            }
            final var value = file.read((int) address);
            return toLongUpstream(value) & mask;
        }

        @Override
        public void write(long address, long value) {
            if (address < 0 || address >= file.depth()) {
                return;
            }
            file.write((int) address, Value.known(dataWidth, value & mask));
            file.risingEdge();
            dirty = true;
        }

        @Override
        public void clear() {
            if (!dirty) {
                return;
            }
            file = new RegisterFile(addressWidth, dataWidth, RegisterFile.InitialValue.ZERO);
            dirty = false;
        }
    }

    private static final class SparseStore implements MemoryStore {
        private final int addressWidth;
        private final int dataWidth;
        private final long depth;
        private final long mask;
        private final Map<Long, Long> cells = new HashMap<>();

        SparseStore(int addressWidth, int dataWidth) {
            this.addressWidth = addressWidth;
            this.dataWidth = dataWidth;
            this.depth = 1L << addressWidth;
            this.mask = mask(dataWidth);
        }

        @Override
        public long read(long address) {
            if (address < 0 || address >= depth) {
                return 0L;
            }
            final var value = cells.get(address);
            return value == null ? 0L : value & mask;
        }

        @Override
        public void write(long address, long value) {
            if (address < 0 || address >= depth) {
                return;
            }
            final long masked = value & mask;
            if (masked == 0L) {
                cells.remove(address);
            } else {
                cells.put(address, masked);
            }
        }

        @Override
        public void clear() {
            cells.clear();
        }
    }

    private static final class MemoryBank implements MemoryAccess {
        private final int addressWidth;
        private final int dataWidth;
        private final long mask;
        private final MemoryStore store;
        private final Map<Long, Long> unknownMasks = new HashMap<>();
        private boolean defaultUnknown;

        MemoryBank(int addressWidth, int dataWidth, boolean startUnknown) {
            this.addressWidth = addressWidth;
            this.dataWidth = dataWidth;
            this.mask = mask(dataWidth);
            this.store = addressWidth <= 20
                    ? new RegisterFileStore(addressWidth, dataWidth)
                    : new SparseStore(addressWidth, dataWidth);
            this.defaultUnknown = startUnknown;
        }

        long readLong(long address) {
            return store.read(address) & mask;
        }

        private long unknownMaskAt(long address) {
            final Long explicit = unknownMasks.get(address);
            if (explicit != null) {
                return explicit & mask;
            }
            return defaultUnknown ? mask : 0L;
        }

        Value readValue(long address) {
            final long known = readLong(address);
            final long unknown = unknownMaskAt(address);
            if (unknown == 0L) {
                return Value.known(dataWidth, known);
            }
            var result = Value.known(dataWidth, known);
            for (var bit = 0; bit < dataWidth; bit++) {
                if (((unknown >>> bit) & 1L) != 0) {
                    result = result.set(bit, Value.Signal.UNKNOWN);
                }
            }
            return result;
        }

        void writeLong(long address, long value) {
            store.write(address, value & mask);
            if (defaultUnknown) {
                unknownMasks.put(address, 0L);
            }
        }

        void writeMasked(long address, long value, long writtenMask) {
            final long known = readLong(address);
            final long updated = ((known & ~writtenMask) | (value & writtenMask))
                    & mask;
            store.write(address, updated);
            if (defaultUnknown) {
                final long remainingUnknown = unknownMaskAt(address)
                        & ~writtenMask & mask;
                unknownMasks.put(address, remainingUnknown);
            }
        }

        @Override
        public void loadHex(String text) {
            store.clear();
            unknownMasks.clear();
            defaultUnknown = false;
            HexLoader.load(text, dataWidth, this);
        }

        @Override
        public void clear() {
            store.clear();
            unknownMasks.clear();
            defaultUnknown = false;
        }

        @Override
        public Value read(long address) {
            return readValue(address);
        }

        @Override
        public void write(long address, Value value) {
            writeLong(address, toLongUpstream(value));
        }

        @Override
        public void write(long address, long value) {
            writeLong(address, value);
        }
    }

    private static final class MemoryLayout {
        boolean rom;
        boolean dual;
        boolean classic;
        boolean separated;
        boolean controlledOutput;
        boolean lineMode;
        boolean byteMode;
        boolean allowMisaligned;
        boolean clearPin;
        boolean synchronous;
        int addressWidth;
        int dataWidth;
        int nrAddr;
        int nrDataOut;
        int nrDataIn;
        int nrOE;
        int nrWE;
        int nrClock;
        int nrLE;
        int nrBE;
        int nrClr;
        int dataLines;
        String[] addrNames;
        String[] dataOutNames;
        String[] dataInNames;
        String[] oeNames;
        String[] weNames;
        String[] clockNames;
        String[] leNames;
        String[] beNames;
        String clearName;
        List<PortDef> ports;

        int dataOutPortOf(int dataIndex) {
            if (!dual) {
                return 0;
            }
            final int perPort = nrDataOut / 2;
            return dataIndex / perPort;
        }

        int dataInPortOf(int dataIndex) {
            if (!dual) {
                return 0;
            }
            final int perPort = nrDataIn / 2;
            return dataIndex / perPort;
        }
    }

    private static Definition createMemory(String componentName, String id, AttrMap attrs,
            MemoryKind kind) {
        final boolean rom = kind == MemoryKind.ROM;
        final boolean dual = kind == MemoryKind.DUAL_RAM;
        final int addressWidth = attrs.integer("addrWidth", 8, 2, 24);
        final int dataWidth = attrs.integer("dataWidth", 8, 1, Value.MAX_WIDTH);
        final var trigger = rom ? Trigger.RISING : parseTrigger(attrs, true);
        final boolean classic = isClassic(attrs);
        final String databusOption = rom ? "bibus"
                : attrs.option("databus", "bibus").trim().toLowerCase(Locale.ROOT);
        if (!databusOption.equals("bibus") && !databusOption.equals("bidir")
                && !databusOption.equals("bibuscontrolled")
                && !databusOption.equals("bibus_controlled")) {
            throw new IllegalArgumentException("Invalid RAM data bus: " + databusOption);
        }
        final boolean separated = !rom && !databusOption.equals("bidir");
        final boolean controlledOutput = databusOption.equals("bibuscontrolled")
                || databusOption.equals("bibus_controlled");
        final String enablesOption = attrs.option("enables", "byte").trim().toLowerCase(Locale.ROOT);
        if (!enablesOption.equals("byte") && !enablesOption.equals("line")) {
            throw new IllegalArgumentException("Invalid memory enables mode: " + enablesOption);
        }
        final boolean lineMode = !rom && enablesOption.equals("line");
        final boolean byteMode = !rom && !lineMode;
        final String byteEnablesOption = attrs.option("byteenables", "NobyteEnables")
                .trim().toLowerCase(Locale.ROOT);
        if (!byteEnablesOption.equals("byteenables")
                && !byteEnablesOption.equals("nobyteenables")) {
            throw new IllegalArgumentException(
                    "Invalid byteenables option: " + byteEnablesOption);
        }
        final boolean byteEnables = !rom && byteMode
                && byteEnablesOption.equals("byteenables");
        final boolean asyncRead = !rom && attrs.bool("asyncread", false);
        final String readBehav = attrs.option("readbehav", "raw").trim().toLowerCase(Locale.ROOT);
        if (!readBehav.equals("raw") && !readBehav.equals("war")) {
            throw new IllegalArgumentException("Invalid readbehav option: " + readBehav);
        }
        final boolean readAfterWrite = !rom && readBehav.equals("raw");
        final boolean clearPin = !rom && attrs.bool("clearpin", false);
        final boolean allowMisaligned = attrs.bool("misaligned", false);
        final String lineOption = attrs.option("line", "single").trim().toLowerCase(Locale.ROOT);
        final int lineFactor = switch (lineOption) {
            case "single" -> 1;
            case "dual" -> 2;
            case "quad" -> 4;
            case "octo" -> 8;
            default -> throw new IllegalArgumentException("Invalid memory line size: " + lineOption);
        };
        final boolean sync = trigger == Trigger.RISING || trigger == Trigger.FALLING;
        final boolean async = !sync;

        final var layout = new MemoryLayout();
        layout.rom = rom;
        layout.dual = dual;
        layout.classic = classic;
        layout.separated = separated;
        layout.controlledOutput = controlledOutput;
        layout.lineMode = lineMode;
        layout.byteMode = byteMode;
        layout.allowMisaligned = allowMisaligned;
        layout.clearPin = clearPin;
        layout.synchronous = sync;
        layout.addressWidth = addressWidth;
        layout.dataWidth = dataWidth;

        if (!dual) {
            layout.nrAddr = 1;
            if (lineMode || rom) {
                layout.nrDataOut = lineFactor;
                layout.nrLE = (!rom && lineFactor > 1) ? lineFactor : 0;
            } else {
                layout.nrDataOut = 1;
                layout.nrLE = 0;
            }
            layout.nrDataIn = !rom && separated ? layout.nrDataOut : 0;
            if (rom) {
                layout.nrOE = 0;
                layout.nrWE = 0;
                layout.nrClock = 0;
                layout.nrBE = 0;
                layout.nrClr = 0;
            } else {
                layout.nrOE = (!separated || (separated && byteMode)) ? 1 : 0;
                layout.nrWE = 1;
                layout.nrClock = (async && byteMode) ? 0 : 1;
                layout.nrBE = byteMode && byteEnables && !async && dataWidth > 8
                        ? (dataWidth + 7) / 8 : 0;
                layout.nrClr = clearPin ? 1 : 0;
            }
            layout.dataLines = lineMode ? Math.max(1, layout.nrLE) : 1;
        } else {
            layout.nrAddr = 2;
            if (lineMode) {
                layout.nrDataOut = 2 * lineFactor;
                layout.nrLE = lineFactor > 1 ? 2 * lineFactor : 0;
            } else {
                layout.nrDataOut = 2;
                layout.nrLE = 0;
            }
            layout.nrDataIn = separated ? layout.nrDataOut : 0;
            layout.nrOE = (!separated || (separated && byteMode)) ? 2 : 0;
            layout.nrWE = 2;
            layout.nrClock = (async && byteMode) ? 0 : 2;
            layout.nrBE = byteMode && byteEnables && !async && dataWidth > 8
                    ? ((dataWidth + 7) / 8) * 2 : 0;
            layout.nrClr = clearPin ? 1 : 0;
            layout.dataLines = lineMode ? Math.max(1, layout.nrLE / 2) : 1;
        }

        layout.addrNames = new String[layout.nrAddr];
        if (dual) {
            layout.addrNames[0] = "addrA";
            layout.addrNames[1] = "addrB";
        } else {
            layout.addrNames[0] = "addr";
        }

        layout.dataOutNames = new String[layout.nrDataOut];
        layout.dataInNames = new String[layout.nrDataIn];
        if (!dual) {
            final String outBase = separated || rom ? "dataOut" : "data";
            if (layout.nrDataOut == 1) {
                layout.dataOutNames[0] = outBase;
            } else {
                for (var i = 0; i < layout.nrDataOut; i++) {
                    layout.dataOutNames[i] = outBase + i;
                }
            }
            if (layout.nrDataIn == 1) {
                layout.dataInNames[0] = "dataIn";
            } else {
                for (var i = 0; i < layout.nrDataIn; i++) {
                    layout.dataInNames[i] = "dataIn" + i;
                }
            }
        } else {
            final int perOut = layout.nrDataOut / 2;
            final int perIn = layout.nrDataIn == 0 ? 0 : layout.nrDataIn / 2;
            final String outBase = separated ? "dataOut" : "data";
            for (var p = 0; p < 2; p++) {
                final char suffix = p == 0 ? 'A' : 'B';
                for (var i = 0; i < perOut; i++) {
                    layout.dataOutNames[p * perOut + i] = perOut == 1
                            ? outBase + suffix : outBase + suffix + i;
                }
                for (var i = 0; i < perIn; i++) {
                    layout.dataInNames[p * perIn + i] = perIn == 1
                            ? "dataIn" + suffix : "dataIn" + suffix + i;
                }
            }
        }

        layout.oeNames = new String[layout.nrOE];
        layout.weNames = new String[layout.nrWE];
        layout.clockNames = new String[layout.nrClock];
        layout.leNames = new String[layout.nrLE];
        layout.beNames = new String[layout.nrBE];
        if (dual) {
            for (var p = 0; p < layout.nrOE; p++) {
                layout.oeNames[p] = "oe" + (p == 0 ? "A" : "B");
            }
            for (var p = 0; p < layout.nrWE; p++) {
                layout.weNames[p] = "we" + (p == 0 ? "A" : "B");
            }
            for (var p = 0; p < layout.nrClock; p++) {
                layout.clockNames[p] = "clock" + (p == 0 ? "A" : "B");
            }
        } else {
            if (layout.nrOE > 0) {
                layout.oeNames[0] = "oe";
            }
            if (layout.nrWE > 0) {
                layout.weNames[0] = "we";
            }
            if (layout.nrClock > 0) {
                layout.clockNames[0] = "clock";
            }
        }
        for (var i = 0; i < layout.nrLE; i++) {
            layout.leNames[i] = "le" + i;
        }
        for (var i = 0; i < layout.nrBE; i++) {
            layout.beNames[i] = "be" + i;
        }
        layout.clearName = layout.nrClr > 0 ? "clear" : null;

        buildMemoryPorts(layout, trigger, sync);
        final var memory = new MemoryBank(addressWidth, dataWidth,
                memoryStartUnknown(attrs));
        final ComponentNode node = rom
                ? buildRomNode(id, layout, memory)
                : dual ? buildDualRamNode(id, layout, memory, trigger, sync, asyncRead,
                        readAfterWrite, byteEnables)
                        : buildRamNode(id, layout, memory, trigger, sync, asyncRead,
                                readAfterWrite, byteEnables);

        final var definition = new Definition(componentName, id, node, layout.ports, memory);
        final var contents = attrs.get("contents");
        final var hex = contents != null ? contents : attrs.get("hex");
        if (hex != null && !hex.isBlank()) {
            definition.loadHex(hex);
        } else {
            final var initial = attrs.get("init");
            if (initial != null && !initial.isBlank()) {
                definition.loadHex(initial);
            }
        }
        return definition;
    }

    private static void buildMemoryPorts(MemoryLayout layout, Trigger trigger, boolean sync) {
        final int total = layout.nrAddr + layout.nrDataOut + layout.nrDataIn
                + layout.nrOE + layout.nrWE + layout.nrClock + layout.nrLE
                + layout.nrBE + layout.nrClr;
        final PortDef[] ps = new PortDef[total];
        final int width = layout.dataWidth;
        final boolean classic = layout.classic;
        final int dataOutWidth = layout.nrAddr + layout.nrDataOut + layout.nrDataIn;
        final int oeOffset = dataOutWidth;
        final int weOffset = oeOffset + layout.nrOE;
        final int clkOffset = weOffset + layout.nrWE;
        final int leOffset = clkOffset + layout.nrClock;
        final int beOffset = leOffset + layout.nrLE;
        final int clrOffset = beOffset + layout.nrBE;

        if (!layout.dual) {
            final int controlHeight = singleControlHeight(layout);
            final int boundsWidth = (classic || layout.rom) ? 240
                    : 200 + (layout.separated ? 40 : 50);
            ps[0] = port(layout.addrNames[0], Direction.INPUT, layout.addressWidth, 0, 10);
            for (var i = 0; i < layout.nrDataOut; i++) {
                var y = controlHeight;
                if (!classic && width == 1) {
                    y += 10;
                }
                y += i * 10;
                final Direction dir = (!layout.separated && !layout.rom)
                        ? Direction.INOUT : Direction.OUTPUT;
                ps[layout.nrAddr + i] = port(layout.dataOutNames[i], dir, width,
                        boundsWidth, y);
            }
            for (var i = 0; i < layout.nrDataIn; i++) {
                var y = controlHeight;
                if (!classic && width == 1) {
                    y += 10;
                }
                y += i * 10;
                ps[layout.nrAddr + layout.nrDataOut + i] = port(
                        layout.dataInNames[i], Direction.INPUT, width, 0, y);
            }
            for (var i = 0; i < layout.nrOE; i++) {
                var y = 60;
                if (layout.lineMode && classic) {
                    y = 20;
                }
                ps[oeOffset + i] = port(layout.oeNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrWE; i++) {
                var y = 50;
                if (layout.lineMode && classic) {
                    y = 30;
                }
                ps[weOffset + i] = port(layout.weNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrClock; i++) {
                var y = 70;
                if (layout.lineMode && classic) {
                    y = 40;
                }
                y += layout.nrLE * 10 + layout.nrBE * 10;
                ps[clkOffset + i] = port(layout.clockNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrLE; i++) {
                var y = 70;
                if (layout.lineMode && classic) {
                    y = 40;
                }
                y += i * 10;
                ps[leOffset + i] = port(layout.leNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrBE; i++) {
                final int y = 70 + (layout.nrBE - i - 1) * 10;
                ps[beOffset + i] = port(layout.beNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrClr; i++) {
                ps[clrOffset + i] = port(layout.clearName, Direction.INPUT, 1, 40, 0);
            }
        } else {
            final int controlHeight = dualControlHeight(layout);
            final int extraHeight = dualExtraHeight(layout);
            final int portBOffset = (((controlHeight + extraHeight) / 2) + 5) / 10 * 10;
            final int boundsWidth = classic ? 240 : 200 + (layout.separated ? 40 : 50);
            for (var i = 0; i < layout.nrAddr; i++) {
                int y;
                if (!classic) {
                    final int offsetB = controlHeight / 2 - 10;
                    y = i == 0 ? 20 : 20 + offsetB;
                } else {
                    y = 10;
                    if (i >= layout.nrAddr / 2) {
                        y += portBOffset;
                    }
                }
                ps[i] = port(layout.addrNames[i], Direction.INPUT, layout.addressWidth, 0, y);
            }
            final int outOffset = layout.nrAddr;
            final int inOffset = outOffset + layout.nrDataOut;
            for (var i = 0; i < layout.nrDataOut; i++) {
                final int split = layout.nrDataOut / 2;
                var y = classic ? controlHeight / 2 : controlHeight;
                if (!classic && width == 1) {
                    y += 10;
                }
                y += (i % split) * 10;
                if (i >= split) {
                    y += classic ? portBOffset : Math.min(8, width) * 20;
                }
                final Direction dir = !layout.separated ? Direction.INOUT : Direction.OUTPUT;
                ps[outOffset + i] = port(layout.dataOutNames[i], dir, width, boundsWidth, y);
            }
            for (var i = 0; i < layout.nrDataIn; i++) {
                final int split = layout.nrDataIn / 2;
                var y = classic ? controlHeight / 2 : controlHeight;
                if (!classic && width == 1) {
                    y += 10;
                }
                y += (i % split) * 10;
                if (i >= split) {
                    y += classic ? portBOffset : Math.min(8, width) * 20;
                }
                ps[inOffset + i] = port(layout.dataInNames[i], Direction.INPUT, width, 0, y);
            }
            for (var i = 0; i < layout.nrOE; i++) {
                final int split = layout.nrOE / 2;
                var y = classic ? 60 : 70;
                if (classic && layout.lineMode) {
                    y = 20;
                }
                if (!classic) {
                    if (i > 0) {
                        y += controlHeight / 2 - 10;
                    }
                } else if (i >= split) {
                    y = portBOffset + 60;
                }
                ps[oeOffset + i] = port(layout.oeNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrWE; i++) {
                final int split = layout.nrWE / 2;
                var y = classic ? 50 : 60;
                if (classic && layout.lineMode) {
                    y = 30;
                }
                if (!classic) {
                    if (i > 0) {
                        y += controlHeight / 2 - 10;
                    }
                } else if (i >= split) {
                    y += portBOffset;
                }
                ps[weOffset + i] = port(layout.weNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrClock; i++) {
                final int split = layout.nrClock / 2;
                int y;
                if (!classic) {
                    y = 80 + (layout.nrLE / 2 * 10) + (layout.nrBE / 2 * 10);
                } else {
                    y = layout.lineMode
                            ? 40 + layout.nrLE * 5 + layout.nrBE * 5 : 70;
                }
                if (!classic) {
                    if (i >= split) {
                        y += controlHeight / 2 - 10;
                    }
                } else if (i >= split) {
                    y += portBOffset;
                }
                ps[clkOffset + i] = port(layout.clockNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrLE; i++) {
                final int split = layout.nrLE / 2;
                var y = 80;
                if (classic && layout.lineMode) {
                    y = 40;
                }
                if (split > 0) {
                    y += (i % split) * 10;
                }
                if (!classic) {
                    if (i >= split) {
                        y += controlHeight / 2 - 10;
                    }
                } else if (i >= split && layout.lineMode) {
                    y += portBOffset;
                }
                ps[leOffset + i] = port(layout.leNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrBE; i++) {
                final int split = layout.nrBE / 2;
                final int offsetB = controlHeight / 2 - 10;
                final int leOffsetForBE = (layout.nrLE / 2) * 10;
                final int relativeIndex = i % split;
                var y = 80 + leOffsetForBE + (split - relativeIndex - 1) * 10;
                if (!classic) {
                    if (i >= split) {
                        y += offsetB;
                    }
                } else if (i >= split && byteModeEnabled(layout)) {
                    y += portBOffset;
                }
                ps[beOffset + i] = port(layout.beNames[i], Direction.INPUT, 1, 0, y);
            }
            for (var i = 0; i < layout.nrClr; i++) {
                ps[clrOffset + i] = port(layout.clearName, Direction.INPUT, 1, 40, 0);
            }
        }
        layout.ports = List.of(ps);
    }

    private static boolean byteModeEnabled(MemoryLayout layout) {
        return layout.byteMode && layout.nrBE > 0;
    }

    private static int singleControlHeight(MemoryLayout layout) {
        int result = 60;
        if (layout.rom) {
            return result;
        }
        if (layout.lineMode) {
            if (!layout.classic) {
                result += 30;
            }
            result += layout.nrLE * 10;
        } else {
            final boolean async = !layout.synchronous;
            result += 20;
            if (!async) {
                result += 10;
            }
            result += layout.nrBE * 10;
        }
        return result;
    }

    private static int dualControlHeight(MemoryLayout layout) {
        int result = 60;
        if (layout.lineMode) {
            if (!layout.classic) {
                result += 30;
            }
            result += (layout.nrLE / 2) * 10;
        } else {
            final boolean async = !layout.synchronous;
            result += 20;
            if (!async) {
                result += 10;
            }
            result += (layout.nrLE / 2) * 10;
            result += (layout.nrBE / 2) * 10;
        }
        return result * 2;
    }

    private static int dualExtraHeight(MemoryLayout layout) {
        final int portsLen = (layout.nrLE + 1) * 10;
        if (layout.classic) {
            return Math.max(70, portsLen);
        }
        final int dataLen = Math.min(8, layout.dataWidth) * 40;
        return Math.max(dataLen, portsLen);
    }

    private static ComponentNode buildRomNode(String id, MemoryLayout layout, MemoryBank memory) {
        final var inputs = List.of(layout.addrNames[0]);
        final var outputs = List.of(layout.dataOutNames);
        final ComponentNode.Evaluator evaluator = in -> {
            final Value addrValue = fitWidth(in.get(layout.addrNames[0]), layout.addressWidth);
            final Map<String, Value> result = new LinkedHashMap<>();
            final boolean errorValue = hasError(addrValue);
            if (errorValue) {
                for (final var name : layout.dataOutNames) {
                    result.put(name, Value.error(layout.dataWidth));
                }
                return result;
            }
            if (!addrValue.isFullyDefined()) {
                for (final var name : layout.dataOutNames) {
                    result.put(name, Value.unknown(layout.dataWidth));
                }
                return result;
            }
            final long addr = toLongUpstream(addrValue);
            final int lines = layout.nrDataOut;
            final boolean misaligned = addr % lines != 0;
            final boolean misalignError = misaligned && !layout.allowMisaligned;
            for (var i = 0; i < lines; i++) {
                if (misalignError) {
                    result.put(layout.dataOutNames[i], Value.error(layout.dataWidth));
                } else {
                    result.put(layout.dataOutNames[i],
                            memory.readValue(addr + i));
                }
            }
            return result;
        };
        return new ComponentNode(id, inputs, outputs, evaluator);
    }

    private static ComponentNode buildRamNode(String id, MemoryLayout layout, MemoryBank memory,
            Trigger trigger, boolean sync, boolean asyncRead, boolean readAfterWrite,
            boolean byteEnables) {
        final var inputs = new ArrayList<String>();
        final var outputs = new ArrayList<String>();
        inputs.add(layout.addrNames[0]);
        if (layout.separated) {
            for (final var name : layout.dataInNames) {
                inputs.add(name);
            }
        } else {
            for (final var name : layout.dataOutNames) {
                inputs.add(name);
            }
        }
        for (final var name : layout.dataOutNames) {
            outputs.add(name);
        }
        for (final var name : layout.oeNames) {
            inputs.add(name);
        }
        for (final var name : layout.weNames) {
            inputs.add(name);
        }
        for (final var name : layout.clockNames) {
            inputs.add(name);
        }
        for (final var name : layout.leNames) {
            inputs.add(name);
        }
        for (final var name : layout.beNames) {
            inputs.add(name);
        }
        if (layout.clearName != null) {
            inputs.add(layout.clearName);
        }

        final var tracker = new ClockTracker();
        final Value[] lastOut = new Value[layout.nrDataOut];
        Arrays.fill(lastOut, Value.unknown(layout.dataWidth));
        final var evaluator = new ComponentNode.Evaluator() {
            @Override
            public Map<String, Value> evaluate(Map<String, Value> in) {
                final Map<String, Value> result = new LinkedHashMap<>();
                final boolean clr = layout.clearName != null
                        && single(in.get(layout.clearName)) == Value.TRUE;
                if (clr) {
                    memory.clear();
                    final Value val = layout.separated
                            ? Value.known(layout.dataWidth, 0L)
                            : Value.unknown(layout.dataWidth);
                    for (var i = 0; i < layout.nrDataOut; i++) {
                        lastOut[i] = val;
                        result.put(layout.dataOutNames[i], val);
                    }
                    return result;
                }

                final Value addrValue = fitWidth(in.get(layout.addrNames[0]),
                        layout.addressWidth);
                final boolean goodAddr = addrValue.isFullyDefined()
                        && toLongUpstream(addrValue) >= 0;
                final long addr = toLongUpstream(addrValue);
                final boolean errorValue = hasError(addrValue);

                if (layout.lineMode) {
                    propagateLineEnablesSingle(layout, memory, in, result, lastOut, tracker,
                            trigger, addr, goodAddr, errorValue);
                } else {
                    propagateByteEnablesSingle(layout, memory, in, result, lastOut, tracker,
                            trigger, sync, asyncRead, readAfterWrite, addr, goodAddr, errorValue);
                }
                return result;
            }
        };
        return new ComponentNode(id, inputs, outputs, evaluator);
    }

    private static void propagateLineEnablesSingle(MemoryLayout layout, MemoryBank memory,
            Map<String, Value> in, Map<String, Value> result, Value[] lastOut,
            ClockTracker tracker, Trigger trigger, long addr, boolean goodAddr,
            boolean errorValue) {
        final int dataLines = Math.max(1, layout.nrLE);
        final boolean misaligned = goodAddr && addr % dataLines != 0;
        final boolean misalignError = misaligned && !layout.allowMisaligned;
        final boolean triggered = tracker.update(single(in.get(layout.clockNames[0])), trigger);
        final boolean writeEnabled = triggered
                && single(in.get(layout.weNames[0])) == Value.TRUE;
        if (writeEnabled && goodAddr && !misalignError) {
            for (var i = 0; i < dataLines; i++) {
                if (dataLines > 1 && single(in.get(layout.leNames[i])) != Value.TRUE) {
                    continue;
                }
                final Value dataIn = layout.separated
                        ? fitWidth(in.get(layout.dataInNames[i]), layout.dataWidth)
                        : fitWidth(in.get(layout.dataOutNames[i]), layout.dataWidth);
                memory.writeLong(addr + i, toLongUpstream(dataIn));
            }
        }
        final boolean oePresent = layout.nrOE > 0;
        final boolean oeDisabled = oePresent
                && single(in.get(layout.oeNames[0])) == Value.FALSE;
        final boolean outputEnabled = layout.separated || !oeDisabled;
        for (var i = 0; i < layout.nrDataOut; i++) {
            final Value out;
            if (outputEnabled && goodAddr && !misalignError) {
                out = memory.readValue(addr + i);
            } else if (outputEnabled && (errorValue || (goodAddr && misalignError))) {
                out = Value.error(layout.dataWidth);
            } else {
                out = Value.unknown(layout.dataWidth);
            }
            lastOut[i] = out;
            result.put(layout.dataOutNames[i], out);
        }
    }

    private static void propagateByteEnablesSingle(MemoryLayout layout, MemoryBank memory,
            Map<String, Value> in, Map<String, Value> result, Value[] lastOut,
            ClockTracker tracker, Trigger trigger, boolean sync, boolean asyncRead,
            boolean readAfterWrite, long addr, boolean goodAddr, boolean errorValue) {
        final boolean async = !sync;
        final Value we = single(in.get(layout.weNames[0]));
        final boolean edgeValue = !async && layout.nrClock > 0
                && tracker.update(single(in.get(layout.clockNames[0])), trigger);
        final boolean weAsync = (trigger == Trigger.HIGH && we == Value.TRUE)
                || (trigger == Trigger.LOW && we == Value.FALSE);
        final boolean weTriggered = (async && weAsync) || (edgeValue && we == Value.TRUE);
        final Value oldMemOut = memory.readValue(addr);
        long newMemValue = memory.readLong(addr);
        if (goodAddr && weTriggered) {
            final Value dataIn = layout.separated
                    ? fitWidth(in.get(layout.dataInNames[0]), layout.dataWidth)
                    : fitWidth(in.get(layout.dataOutNames[0]), layout.dataWidth);
            final long dataInValue = toLongUpstream(dataIn);
            long writtenMask = mask(layout.dataWidth);
            if (layout.nrBE == 0) {
                newMemValue = dataInValue;
            } else {
                writtenMask = 0L;
                for (var i = 0; i < layout.nrBE; i++) {
                    final long byteMask = 0xFFL << (i * 8);
                    if (single(in.get(layout.beNames[i])) == Value.TRUE) {
                        newMemValue = (newMemValue & ~byteMask) | (dataInValue & byteMask);
                        writtenMask |= byteMask;
                    }
                }
                writtenMask &= mask(layout.dataWidth);
            }
            memory.writeMasked(addr, newMemValue, writtenMask);
            newMemValue &= mask(layout.dataWidth);
        }
        final Value newMemOut = memory.readValue(addr);

        final Value oe = layout.nrOE > 0 ? single(in.get(layout.oeNames[0])) : Value.TRUE;
        final boolean outputNotEnabled = layout.nrOE > 0 && oe == Value.FALSE;
        if (outputNotEnabled) {
            if (!layout.separated || layout.controlledOutput) {
                for (var i = 0; i < layout.nrDataOut; i++) {
                    lastOut[i] = Value.unknown(layout.dataWidth);
                    result.put(layout.dataOutNames[i], lastOut[i]);
                }
            } else {
                for (var i = 0; i < layout.nrDataOut; i++) {
                    result.put(layout.dataOutNames[i], lastOut[i]);
                }
            }
            return;
        }
        if (errorValue) {
            for (var i = 0; i < layout.nrDataOut; i++) {
                lastOut[i] = Value.error(layout.dataWidth);
                result.put(layout.dataOutNames[i], lastOut[i]);
            }
            return;
        }
        if (!goodAddr) {
            for (var i = 0; i < layout.nrDataOut; i++) {
                lastOut[i] = Value.unknown(layout.dataWidth);
                result.put(layout.dataOutNames[i], lastOut[i]);
            }
            return;
        }
        final boolean readNow = async || asyncRead;
        if (readNow) {
            lastOut[0] = newMemOut;
            result.put(layout.dataOutNames[0], newMemOut);
            return;
        }
        if (edgeValue) {
            final Value out = readAfterWrite ? newMemOut : oldMemOut;
            lastOut[0] = out;
            result.put(layout.dataOutNames[0], out);
            return;
        }
        result.put(layout.dataOutNames[0], lastOut[0]);
    }

    private static ComponentNode buildDualRamNode(String id, MemoryLayout layout,
            MemoryBank memory, Trigger trigger, boolean sync, boolean asyncRead,
            boolean readAfterWrite, boolean byteEnables) {
        final var inputs = new ArrayList<String>();
        final var outputs = new ArrayList<String>();
        for (final var name : layout.addrNames) {
            inputs.add(name);
        }
        for (final var name : layout.dataOutNames) {
            if (!layout.separated) {
                inputs.add(name);
            }
            outputs.add(name);
        }
        for (final var name : layout.dataInNames) {
            inputs.add(name);
        }
        for (final var name : layout.oeNames) {
            inputs.add(name);
        }
        for (final var name : layout.weNames) {
            inputs.add(name);
        }
        for (final var name : layout.clockNames) {
            inputs.add(name);
        }
        for (final var name : layout.leNames) {
            inputs.add(name);
        }
        for (final var name : layout.beNames) {
            inputs.add(name);
        }
        if (layout.clearName != null) {
            inputs.add(layout.clearName);
        }

        final var trackers = new ClockTracker[] {new ClockTracker(), new ClockTracker()};
        final Value[] lastOut = new Value[layout.nrDataOut];
        Arrays.fill(lastOut, Value.unknown(layout.dataWidth));
        final ComponentNode.Evaluator evaluator = in -> {
            final Map<String, Value> result = new LinkedHashMap<>();
            final boolean clr = layout.clearName != null
                    && single(in.get(layout.clearName)) == Value.TRUE;
            if (clr) {
                memory.clear();
                final Value val = layout.separated
                        ? Value.known(layout.dataWidth, 0L)
                        : Value.unknown(layout.dataWidth);
                for (var i = 0; i < layout.nrDataOut; i++) {
                    lastOut[i] = val;
                    result.put(layout.dataOutNames[i], val);
                }
                return result;
            }
            final Value[] addrValues = new Value[2];
            final long[] addrs = new long[2];
            final boolean[] good = new boolean[2];
            final boolean[] err = new boolean[2];
            for (var p = 0; p < 2; p++) {
                addrValues[p] = fitWidth(in.get(layout.addrNames[p]), layout.addressWidth);
                addrs[p] = toLongUpstream(addrValues[p]);
                good[p] = addrValues[p].isFullyDefined() && addrs[p] >= 0;
                err[p] = hasError(addrValues[p]);
            }
            final boolean async = !sync;
            final boolean[] writeEnabled = new boolean[2];
            final boolean[] edgeArr = new boolean[2];
            for (var p = 0; p < 2; p++) {
                final Value we = single(in.get(layout.weNames[p]));
                if (layout.byteMode && async) {
                    edgeArr[p] = trackers[p].update(we, trigger);
                } else {
                    edgeArr[p] = trackers[p].update(single(in.get(layout.clockNames[p])),
                            trigger);
                }
                writeEnabled[p] = single(in.get(layout.weNames[p])) == Value.TRUE
                        && edgeArr[p];
            }
            if (layout.lineMode) {
                propagateDualLineEnables(layout, memory, in, result, lastOut, addrs, good, err,
                        writeEnabled);
            } else {
                propagateDualByteEnables(layout, memory, in, result, lastOut, addrs, good, err,
                        writeEnabled, edgeArr, async, asyncRead, readAfterWrite);
            }
            return result;
        };
        return new ComponentNode(id, inputs, outputs, evaluator);
    }

    private static void propagateDualLineEnables(MemoryLayout layout, MemoryBank memory,
            Map<String, Value> in, Map<String, Value> result, Value[] lastOut, long[] addrs,
            boolean[] good, boolean[] err, boolean[] writeEnabled) {
        final int dataLines = layout.nrLE == 0 ? 1 : layout.nrLE / 2;
        for (var p = 0; p < 2; p++) {
            final long addr = addrs[p];
            final boolean misaligned = good[p] && addr % dataLines != 0;
            final boolean misalignError = misaligned && !layout.allowMisaligned;
            if (writeEnabled[p] && good[p] && !misalignError) {
                for (var i = 0; i < dataLines; i++) {
                    final int absIndex = p * dataLines + i;
                    if (dataLines > 1
                            && single(in.get(layout.leNames[absIndex])) != Value.TRUE) {
                        continue;
                    }
                    final Value dataIn = layout.separated
                            ? fitWidth(in.get(layout.dataInNames[absIndex]), layout.dataWidth)
                            : fitWidth(in.get(layout.dataOutNames[absIndex]),
                                    layout.dataWidth);
                    memory.writeLong(addr + i, toLongUpstream(dataIn));
                }
            }
            final boolean oeDisabled = layout.nrOE > 0
                    && single(in.get(layout.oeNames[p])) == Value.FALSE;
            final boolean outputEnabled = layout.separated || !oeDisabled;
            for (var i = 0; i < dataLines; i++) {
                final int absIndex = p * dataLines + i;
                final Value out;
                if (outputEnabled && good[p] && !misalignError) {
                    out = memory.readValue(addr + i);
                } else if (outputEnabled && (err[p] || (good[p] && misalignError))) {
                    out = Value.error(layout.dataWidth);
                } else {
                    out = Value.unknown(layout.dataWidth);
                }
                lastOut[absIndex] = out;
                result.put(layout.dataOutNames[absIndex], out);
            }
        }
    }

    private static void propagateDualByteEnables(MemoryLayout layout, MemoryBank memory,
            Map<String, Value> in, Map<String, Value> result, Value[] lastOut, long[] addrs,
            boolean[] good, boolean[] err, boolean[] writeEnabled, boolean[] edgeArr,
            boolean async, boolean asyncRead, boolean readAfterWrite) {
        for (var p = 0; p < 2; p++) {
            final long addr = addrs[p];
            final Value oldMemOut = memory.readValue(addr);
            long newMemValue = memory.readLong(addr);
            if (good[p] && writeEnabled[p]) {
                final Value dataIn = fitWidth(in.get(layout.dataInNames[p]),
                        layout.dataWidth);
                final long dataInValue = toLongUpstream(dataIn);
                long writtenMask = mask(layout.dataWidth);
                if (layout.nrBE == 0) {
                    newMemValue = dataInValue;
                } else {
                    final int bytesPerWord = layout.nrBE / 2;
                    writtenMask = 0L;
                    for (var i = 0; i < bytesPerWord; i++) {
                        final long byteMask = 0xFFL << (i * 8);
                        final int bePinIndex = p * bytesPerWord + i;
                        if (single(in.get(layout.beNames[bePinIndex])) == Value.TRUE) {
                            newMemValue = (newMemValue & ~byteMask)
                                    | (dataInValue & byteMask);
                            writtenMask |= byteMask;
                        }
                    }
                    writtenMask &= mask(layout.dataWidth);
                }
                memory.writeMasked(addr, newMemValue, writtenMask);
                newMemValue &= mask(layout.dataWidth);
            }
            final Value newMemOut = memory.readValue(addr);
            final int outIndex = p;
            final Value oe = layout.nrOE > 0 ? single(in.get(layout.oeNames[p])) : Value.TRUE;
            final boolean outputNotEnabled = layout.nrOE > 0 && oe == Value.FALSE;
            if (outputNotEnabled) {
                if (!layout.separated || layout.controlledOutput) {
                    lastOut[outIndex] = Value.unknown(layout.dataWidth);
                }
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
                continue;
            }
            if (err[p]) {
                lastOut[outIndex] = Value.error(layout.dataWidth);
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
                continue;
            }
            if (!good[p]) {
                lastOut[outIndex] = Value.unknown(layout.dataWidth);
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
                continue;
            }
            final boolean readNow = async || asyncRead;
            if (readNow) {
                lastOut[outIndex] = newMemOut;
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
            } else if (edgeArr[p]) {
                lastOut[outIndex] = readAfterWrite ? newMemOut : oldMemOut;
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
            } else {
                result.put(layout.dataOutNames[outIndex], lastOut[outIndex]);
            }
        }
    }

    // ---------------------------------------------------------------------------------------
    // HEX parsing
    // ---------------------------------------------------------------------------------------

    private static final class HexLoader {
        private static void load(String text, int dataWidth, MemoryBank memory) {
            if (text == null || text.isBlank()) {
                return;
            }
            final var normalized = text.replace("\r\n", "\n").replace('\r', '\n');
            final var rawLines = normalized.split("\n", -1);
            var index = 0;
            String header = null;
            for (; index < rawLines.length; index++) {
                final var stripped = stripComment(rawLines[index]).trim();
                if (!stripped.isEmpty()) {
                    header = stripped;
                    break;
                }
            }
            if (header == null) {
                return;
            }
            if (header.startsWith("addr/data:")) {
                index++;
                header = null;
                for (; index < rawLines.length; index++) {
                    final var stripped = stripComment(rawLines[index]).trim();
                    if (!stripped.isEmpty()) {
                        header = stripped;
                        break;
                    }
                }
                if (header == null) {
                    return;
                }
            }
            final long mask = mask(dataWidth);
            if (header.toLowerCase(Locale.ROOT).startsWith("v2.0")) {
                index++;
                loadRaw(rawLines, index, dataWidth, mask, memory);
            } else if (header.toLowerCase(Locale.ROOT).startsWith("v3.0")) {
                final String lower = header.toLowerCase(Locale.ROOT);
                final boolean little = lower.contains("little-endian");
                index++;
                if (lower.contains("words")) {
                    if (lower.contains("addressed")) {
                        loadWordsAddressed(rawLines, index, dataWidth, mask, memory);
                    } else {
                        loadWordsPlain(rawLines, index, dataWidth, mask, memory);
                    }
                } else if (lower.contains("bytes")) {
                    if (lower.contains("addressed")
                            || (!lower.contains("plain") && hasColonLine(rawLines, index))) {
                        loadBytesAddressed(rawLines, index, dataWidth, mask, little, memory);
                    } else {
                        loadBytesPlain(rawLines, index, dataWidth, mask, little, memory);
                    }
                } else if (lower.contains("plain")) {
                    if (hasColonLine(rawLines, index)) {
                        loadWordsAddressed(rawLines, index, dataWidth, mask, memory);
                    } else {
                        loadWordsPlain(rawLines, index, dataWidth, mask, memory);
                    }
                } else {
                    if (hasColonLine(rawLines, index)) {
                        loadBytesAddressed(rawLines, index, dataWidth, mask, little, memory);
                    } else {
                        loadBytesPlain(rawLines, index, dataWidth, mask, little, memory);
                    }
                }
            } else {
                // Be forgiving: treat a bare list of hex words like v2.0 raw.
                loadRaw(rawLines, index, dataWidth, mask, memory);
            }
        }

        private static boolean hasColonLine(String[] lines, int start) {
            for (var i = start; i < lines.length; i++) {
                final var s = stripComment(lines[i]).trim();
                if (s.isEmpty()) {
                    continue;
                }
                return s.contains(":");
            }
            return false;
        }

        private static String stripComment(String line) {
            final int hash = line.indexOf('#');
            return hash >= 0 ? line.substring(0, hash) : line;
        }

        private static void loadRaw(String[] lines, int start, int dataWidth, long mask,
                MemoryBank memory) {
            long address = 0;
            for (var i = start; i < lines.length; i++) {
                final var line = stripComment(lines[i]).trim();
                if (line.isEmpty()) {
                    continue;
                }
                for (final var token : line.split("\\s+")) {
                    if (token.isEmpty()) {
                        continue;
                    }
                    final int star = token.indexOf('*');
                    long count = 1;
                    String valueToken = token;
                    if (star > 0) {
                        try {
                            count = Long.parseUnsignedLong(token.substring(0, star));
                        } catch (NumberFormatException e) {
                            throw new IllegalArgumentException("Invalid HEX repeat count: " + token);
                        }
                        valueToken = token.substring(star + 1);
                    }
                    final long value = parseHexWord(valueToken) & mask;
                    for (var n = 0; n < count; n++) {
                        memory.writeLong(address++, value);
                    }
                }
            }
        }

        private static void loadWordsPlain(String[] lines, int start, int dataWidth, long mask,
                MemoryBank memory) {
            long address = 0;
            for (var i = start; i < lines.length; i++) {
                final var line = stripComment(lines[i]).trim();
                if (line.isEmpty()) {
                    continue;
                }
                for (final var token : line.split("\\s+")) {
                    if (!token.isEmpty()) {
                        memory.writeLong(address++, parseHexWord(token) & mask);
                    }
                }
            }
        }

        private static void loadWordsAddressed(String[] lines, int start, int dataWidth, long mask,
                MemoryBank memory) {
            for (var i = start; i < lines.length; i++) {
                var line = stripComment(lines[i]);
                if (line.trim().isEmpty()) {
                    continue;
                }
                final int doubleSpace = line.indexOf("  ");
                if (doubleSpace >= 0) {
                    line = line.substring(0, doubleSpace);
                }
                final var parts = line.trim().split("\\s+");
                if (parts.length == 0) {
                    continue;
                }
                final var addrToken = parts[0].endsWith(":")
                        ? parts[0].substring(0, parts[0].length() - 1) : parts[0];
                long address = parseHexWord(addrToken);
                var tokenIndex = 1;
                if (!parts[0].endsWith(":") && parts.length > 1 && parts[1].equals(":")) {
                    tokenIndex = 2;
                }
                for (var j = tokenIndex; j < parts.length; j++) {
                    memory.writeLong(address++, parseHexWord(parts[j]) & mask);
                }
            }
        }

        private static void loadBytesPlain(String[] lines, int start, int dataWidth, long mask,
                boolean little, MemoryBank memory) {
            final var digits = new StringBuilder();
            for (var i = start; i < lines.length; i++) {
                final var line = stripComment(lines[i]);
                for (final var token : line.trim().split("\\s+")) {
                    var t = token;
                    if (t.startsWith("0x") || t.startsWith("0X")) {
                        t = t.substring(2);
                    }
                    for (var j = 0; j < t.length(); j++) {
                        final char c = t.charAt(j);
                        if (isHexDigit(c)) {
                            digits.append(c);
                        } else {
                            throw new IllegalArgumentException(
                                    "Invalid HEX byte digit: " + c);
                        }
                    }
                }
            }
            final byte[] bytes = digitsToBytes(digits.toString());
            final var bitWriter = new BitWriter(dataWidth, mask, little, 0);
            for (final byte b : bytes) {
                bitWriter.writeByte(b);
            }
            bitWriter.commit(memory);
        }

        private static void loadBytesAddressed(String[] lines, int start, int dataWidth, long mask,
                boolean little, MemoryBank memory) {
            for (var i = start; i < lines.length; i++) {
                var line = stripComment(lines[i]);
                if (line.trim().isEmpty()) {
                    continue;
                }
                final int doubleSpace = line.indexOf("  ");
                if (doubleSpace >= 0) {
                    line = line.substring(0, doubleSpace);
                }
                final var parts = line.trim().split("\\s+");
                if (parts.length == 0) {
                    continue;
                }
                final var addrToken = parts[0].endsWith(":")
                        ? parts[0].substring(0, parts[0].length() - 1) : parts[0];
                final long byteAddress = parseHexWord(addrToken);
                var tokenIndex = 1;
                if (!parts[0].endsWith(":") && parts.length > 1 && parts[1].equals(":")) {
                    tokenIndex = 2;
                }
                final var digits = new StringBuilder();
                for (var j = tokenIndex; j < parts.length; j++) {
                    var t = parts[j];
                    if (t.startsWith("0x") || t.startsWith("0X")) {
                        t = t.substring(2);
                    }
                    for (var k = 0; k < t.length(); k++) {
                        final char c = t.charAt(k);
                        if (isHexDigit(c)) {
                            digits.append(c);
                        }
                    }
                }
                final var bitWriter = new BitWriter(dataWidth, mask, little,
                        byteAddress * 8L);
                for (final byte b : digitsToBytes(digits.toString())) {
                    bitWriter.writeByte(b);
                }
                bitWriter.commit(memory);
            }
        }

        private static byte[] digitsToBytes(String digits) {
            if (digits.isEmpty()) {
                return new byte[0];
            }
            final int byteCount = (digits.length() + 1) / 2;
            final byte[] bytes = new byte[byteCount];
            for (var i = 0; i < byteCount; i++) {
                final int hi = Character.digit(digits.charAt(i * 2), 16);
                final int lo = i * 2 + 1 < digits.length()
                        ? Character.digit(digits.charAt(i * 2 + 1), 16) : 0;
                bytes[i] = (byte) ((hi << 4) | lo);
            }
            return bytes;
        }

        private static final class BitWriter {
            private final int width;
            private final long mask;
            private final boolean little;
            private final long baseBit;
            private final Map<Long, Long> words = new LinkedHashMap<>();
            private long bitPosition;

            BitWriter(int width, long mask, boolean little, long baseBit) {
                this.width = width;
                this.mask = mask;
                this.little = little;
                this.baseBit = baseBit;
                this.bitPosition = baseBit;
            }

            void writeByte(byte value) {
                if (little) {
                    for (var bit = 0; bit < 8; bit++) {
                        setBit(bitPosition++, ((value >> bit) & 1) != 0);
                    }
                } else {
                    for (var bit = 7; bit >= 0; bit--) {
                        setBit(bitPosition++, ((value >> bit) & 1) != 0);
                    }
                }
            }

            private void setBit(long streamPosition, boolean set) {
                final long wordAddress = streamPosition / width;
                final int offset = (int) (streamPosition % width);
                final int bitIndex = little ? offset : width - 1 - offset;
                final long old = words.computeIfAbsent(wordAddress, ignored -> 0L);
                final long bitMask = 1L << bitIndex;
                words.put(wordAddress, set ? (old | bitMask) : (old & ~bitMask));
            }

            void commit(MemoryBank memory) {
                for (final var entry : words.entrySet()) {
                    memory.writeLong(entry.getKey(), entry.getValue() & mask);
                }
            }
        }

        private static long parseHexWord(String token) {
            var t = token.trim();
            if (t.startsWith("0x") || t.startsWith("0X")) {
                t = t.substring(2);
            }
            if (t.isEmpty()) {
                return 0L;
            }
            try {
                return Long.parseUnsignedLong(t, 16);
            } catch (NumberFormatException e) {
                return Long.parseLong(t, 16);
            }
        }

        private static boolean isHexDigit(char c) {
            return Character.digit(c, 16) >= 0;
        }
    }

    // ---------------------------------------------------------------------------------------
    // Shared helpers
    // ---------------------------------------------------------------------------------------

    private static final class ClockTracker {
        private Value lastClock = Value.FALSE;

        boolean update(Value newClock, Trigger trigger) {
            final Value oldClock = lastClock;
            lastClock = newClock;
            return switch (trigger) {
                case RISING -> oldClock == Value.FALSE && newClock == Value.TRUE;
                case FALLING -> oldClock == Value.TRUE && newClock == Value.FALSE;
                case HIGH -> newClock == Value.TRUE;
                case LOW -> newClock == Value.FALSE;
            };
        }
    }

    private static final class AttrMap {
        private final Map<String, String> values;

        AttrMap(Map<String, String> attributes) {
            this.values = attributes == null ? Map.of() : new LinkedHashMap<>(attributes);
        }

        String get(String name) {
            final var direct = values.get(name);
            if (direct != null) {
                return direct;
            }
            for (final var entry : values.entrySet()) {
                if (entry.getKey() != null && entry.getKey().equalsIgnoreCase(name)) {
                    return entry.getValue();
                }
            }
            return null;
        }

        String option(String name, String defaultValue) {
            final var value = get(name);
            return value == null || value.isBlank() ? defaultValue : value.trim();
        }

        String option(String name, String defaultName, String defaultValue) {
            final var raw = get(name);
            final var fallback = get(defaultName);
            final var value = raw != null ? raw : fallback;
            return value == null || value.isBlank() ? defaultValue : value.trim();
        }

        boolean bool(String name, boolean defaultValue) {
            final var raw = get(name);
            if (raw == null || raw.isBlank()) {
                return defaultValue;
            }
            final var v = raw.trim().toLowerCase(Locale.ROOT);
            return v.equals("true") || v.equals("1") || v.equals("yes");
        }

        int integer(String name, int defaultValue, int min, int max) {
            final var raw = get(name);
            if (raw == null || raw.isBlank()) {
                if (defaultValue < min || defaultValue > max) {
                    throw new IllegalArgumentException(
                            name + " must be between " + min + " and " + max);
                }
                return defaultValue;
            }
            final int value;
            try {
                value = Integer.parseInt(raw.trim());
            } catch (NumberFormatException e) {
                throw new IllegalArgumentException("Invalid integer for " + name + ": " + raw);
            }
            if (value < min || value > max) {
                throw new IllegalArgumentException(
                        name + " must be between " + min + " and " + max + ": " + value);
            }
            return value;
        }

        long hexLong(String name, long defaultValue) {
            final var raw = get(name);
            if (raw == null || raw.isBlank()) {
                return defaultValue;
            }
            final var token = raw.trim();
            final var unsigned = token.startsWith("0x") || token.startsWith("0X")
                    ? token.substring(2) : token;
            try {
                return Long.parseUnsignedLong(unsigned, 16);
            } catch (NumberFormatException e) {
                try {
                    return Long.decode(token);
                } catch (NumberFormatException f) {
                    throw new IllegalArgumentException("Invalid hex value for " + name + ": " + raw);
                }
            }
        }
    }

    private static long parseCounterMax(String raw, long defaultValue) {
        if (raw == null || raw.isBlank()) {
            return defaultValue;
        }
        var text = raw.trim().toLowerCase(Locale.ROOT);
        var negative = false;
        if (text.startsWith("-")) {
            negative = true;
            text = text.substring(1);
        } else if (text.startsWith("+")) {
            text = text.substring(1);
        }
        int radix = 10;
        if (text.startsWith("0x")) {
            radix = 16;
            text = text.substring(2);
        } else if (text.startsWith("0b")) {
            radix = 2;
            text = text.substring(2);
        } else if (text.startsWith("0") && text.length() > 1) {
            radix = 8;
            text = text.substring(1);
        }
        try {
            if (negative) {
                return Long.parseLong("-" + text, radix);
            }
            return Long.parseUnsignedLong(text, radix);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("Invalid Counter max: " + raw);
        }
    }

    private static Trigger parseTrigger(AttrMap attrs, boolean allowLevel) {
        final var raw = attrs.get("trigger");
        final var value = raw == null || raw.isBlank()
                ? "rising" : raw.trim().toLowerCase(Locale.ROOT);
        final Trigger trigger;
        trigger = switch (value) {
            case "rising", "0" -> Trigger.RISING;
            case "falling", "1" -> Trigger.FALLING;
            case "high", "2" -> Trigger.HIGH;
            case "low", "3" -> Trigger.LOW;
            default -> throw new IllegalArgumentException("Invalid trigger: " + raw);
        };
        if (!allowLevel && (trigger == Trigger.HIGH || trigger == Trigger.LOW)) {
            throw new IllegalArgumentException(
                    "This component only supports edge triggers (rising/falling): " + raw);
        }
        return trigger;
    }

    private static boolean isClassic(AttrMap attrs) {
        final var appearance = attrs.get("appearance");
        return appearance != null && appearance.trim().equalsIgnoreCase("classic");
    }

    private static boolean memoryStartUnknown(AttrMap attrs) {
        final var raw = attrs.get("memoryInitialUnknown");
        if (raw != null) {
            return attrs.bool("memoryInitialUnknown", false);
        }
        final var memRaw = attrs.get("memStartUnknown");
        if (memRaw != null) {
            return attrs.bool("memStartUnknown", false);
        }
        return attrs.bool("MemStartUnknown", false);
    }

    private static boolean startupUnknown(AttrMap attrs) {
        for (final var name : new String[] {
                "startupUnknown", "startUnknown", "memStartUnknown", "MemStartUnknown"}) {
            final var raw = attrs.get(name);
            if (raw != null && !raw.isBlank()) {
                return attrs.bool(name, false);
            }
        }
        return false;
    }

    private static PortDef port(String name, Direction direction, int width, int dx, int dy) {
        return new PortDef(name, direction, width, dx, dy);
    }

    private static Value single(Value value) {
        if (value == null || value.width() != 1) {
            if (value != null && value.width() > 0) {
                return switch (value.get(0)) {
                    case FALSE -> Value.FALSE;
                    case TRUE -> Value.TRUE;
                    case UNKNOWN -> Value.UNKNOWN;
                    case ERROR -> Value.ERROR;
                };
            }
            return Value.UNKNOWN;
        }
        return value;
    }

    private static Value fitWidth(Value value, int width) {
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

    private static long toLongUpstream(Value value) {
        if (value == null || !value.isFullyDefined()) {
            return -1L;
        }
        long result = 0L;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }

    private static boolean hasError(Value value) {
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.ERROR) {
                return true;
            }
        }
        return false;
    }

    private static boolean isKnown(Value value) {
        return value == Value.TRUE || value == Value.FALSE;
    }

    private static long mask(int width) {
        return width == 64 ? -1L : (1L << width) - 1L;
    }

    private static BigInteger unsigned(long value) {
        return new BigInteger(Long.toUnsignedString(value));
    }
}
