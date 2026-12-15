package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Factories and upstream-compatible port layouts for the sequential components of the
 * Logisim-evolution {@code TTL} library.
 *
 * <p>Entry point: {@link #create(String, String, Map)} takes the catalog component name (for
 * example {@code "7474"} or {@code "74161"}), the node id and the raw {@code .circ} attribute map.
 * The returned {@link Definition} contains the stateful {@link ComponentNode} and the upstream
 * port metadata ({@link PortDef} name, direction, width and EAST-facing canvas offset).
 *
 * <p>Clock edges, asynchronous/synchronous clears, enables, presets, three-state outputs and
 * register contents follow the corresponding upstream {@code com.cburch.logisim.std.ttl.Ttl*}
 * classes. Port order follows physical package pin order with unused pins and power pins omitted
 * (GND/VCC are appended only when the {@code VccGndPorts} attribute is true). Pin names use the
 * upstream port labels in a compact identifier form; {@link Definition#port(String)} also accepts
 * a few common aliases.
 *
 * <p>All sequential state lives inside the evaluator closure and persists across
 * {@link ComponentNode#evaluate(Map)} calls. A component belongs to one circuit and must be
 * evaluated by one simulator at a time. State starts at zero; setting the {@code startUnknown}
 * attribute initializes flip-flops and registers to {@code X} instead.
 */
public final class TtlSequentialComponents {

    private static final Value ZERO = Value.FALSE;
    private static final Value ONE = Value.TRUE;

    private TtlSequentialComponents() {
    }

    /** Signal direction of a port; {@link #INOUT} models a bidirectional data pin. */
    public enum Direction {
        INPUT,
        OUTPUT,
        INOUT
    }

    /** One port of a TTL component with its physical pin offset from the component origin. */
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

    /** A built TTL component: node, port metadata and the state object used by its evaluator. */
    public static final class Definition {
        private final String componentName;
        private final String id;
        private final ComponentNode node;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, String> aliases;
        private final Map<String, String> attributes;
        private final Object state;

        Definition(String componentName, String id, ComponentNode node, List<PortDef> ports,
                Map<String, String> aliases, Map<String, String> attributes, Object state) {
            this.componentName = componentName;
            this.id = id;
            this.node = node;
            this.ports = List.copyOf(ports);
            this.aliases = Map.copyOf(aliases);
            this.attributes = Map.copyOf(attributes);
            this.state = state;
            final var byName = new LinkedHashMap<String, PortDef>();
            for (final var port : this.ports) {
                byName.put(port.name(), port);
            }
            this.portsByName = Map.copyOf(byName);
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
            if (name == null) {
                return null;
            }
            var port = portsByName.get(name);
            if (port == null) {
                final var primary = aliases.get(name);
                if (primary != null) {
                    port = portsByName.get(primary);
                }
            }
            return port;
        }

        /** Normalized attributes (keys lower-cased, values trimmed strings). */
        public Map<String, String> attributes() {
            return attributes;
        }

        /** Component-specific mutable state object retained across evaluations. */
        public Object state() {
            return state;
        }

        @Override
        public String toString() {
            return "Definition{name=" + componentName + ", id=" + id + ", ports=" + ports + "}";
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Public factory

    /** Convenience overload using default attributes. */
    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    /**
     * Creates one TTL sequential component.
     *
     * @param componentName upstream catalog name or short id, e.g. {@code "7474"}, {@code "74161"}
     * @param id stable component id
     * @param attributes raw {@code .circ} attributes, may be {@code null}
     * @throws IllegalArgumentException for an unknown component or invalid attribute value
     */
    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        Objects.requireNonNull(componentName, "componentName must not be null");
        final var attrs = normalizeAttributes(attributes);
        final var name = normalizeComponentName(componentName);
        return switch (name) {
            case "7474" -> create7474(id, attrs);
            case "7476" -> create7476(id, attrs);
            case "7493" -> create7493(id, attrs);
            case "74107" -> create74107(id, attrs);
            case "74123" -> create74123(id, attrs);
            case "74125" -> create74125(id, attrs);
            case "74161" -> create74161(id, attrs, false);
            case "74163" -> create74161(id, attrs, true);
            case "74164" -> create74164(id, attrs);
            case "74165" -> create74165(id, attrs);
            case "74166" -> create74166(id, attrs);
            case "74173" -> create74173(id, attrs);
            case "74175" -> create74175(id, attrs);
            case "74190" -> create74190(id, attrs);
            case "74192" -> create74192(id, attrs, 9);
            case "74193" -> create74192(id, attrs, 15);
            case "74194" -> create74194(id, attrs);
            case "74259" -> create74259(id, attrs);
            case "74273" -> create74273(id, attrs, false);
            case "74377" -> create74273(id, attrs, true);
            case "74299" -> create74299(id, attrs);
            case "74374" -> create74374(id, attrs);
            case "74381" -> create74381(id, attrs);
            case "74390" -> create74390(id, attrs);
            case "74393" -> create74393(id, attrs);
            case "74594" -> create74594(id, attrs, false);
            case "74595" -> create74594(id, attrs, true);
            case "74670" -> create74670(id, attrs);
            case "744017" -> create744017(id, attrs);
            case "744060" -> create744060(id, attrs);
            case "744094" -> create744094(id, attrs);
            default -> throw new IllegalArgumentException(
                    "Unsupported TTL sequential component: " + componentName);
        };
    }

    private static String normalizeComponentName(String raw) {
        var text = raw.trim();
        if (text.isEmpty()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var colon = text.indexOf(':');
        if (colon >= 0) {
            text = text.substring(0, colon).trim();
        }
        final var dot = text.lastIndexOf('.');
        if (dot >= 0) {
            text = text.substring(dot + 1).trim();
        }
        final var space = text.indexOf(' ');
        if (space >= 0) {
            text = text.substring(0, space).trim();
        }
        if (text.regionMatches(true, 0, "ttl", 0, 3)) {
            text = text.substring(3);
        }
        // Accept 74LS74 / 74HC74 style spellings as aliases for the library's 7474 naming.
        final var upper = text.toUpperCase(Locale.ROOT);
        if (upper.length() > 2 && upper.startsWith("74")
                && (upper.startsWith("74LS") || upper.startsWith("74HC")
                    || upper.startsWith("74HCT") || upper.startsWith("74F")
                    || upper.startsWith("74ALS") || upper.startsWith("74S"))) {
            final var suffix = upper.replaceFirst("^74(LS|HC|HCT|F|ALS|S)", "");
            if (!suffix.isEmpty()) {
                text = "74" + suffix;
            }
        }
        return text;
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

    private static boolean boolAttr(Map<String, String> attrs, boolean defaultValue,
            String... keys) {
        for (final var key : keys) {
            final var value = attrs.get(key);
            if (value != null) {
                final var lower = value.toLowerCase(Locale.ROOT);
                if (lower.equals("true") || lower.equals("1") || lower.equals("yes")
                        || lower.equals("on")) {
                    return true;
                }
                if (lower.equals("false") || lower.equals("0") || lower.equals("no")
                        || lower.equals("off")) {
                    return false;
                }
            }
        }
        return defaultValue;
    }

    private static int intAttr(Map<String, String> attrs, int defaultValue, String... keys) {
        for (final var key : keys) {
            final var value = attrs.get(key);
            if (value != null) {
                try {
                    return Integer.parseInt(value.trim());
                } catch (NumberFormatException ignored) {
                    // fall through to next alias/default
                }
            }
        }
        return defaultValue;
    }

    private static boolean startupUnknown(Map<String, String> attrs) {
        return boolAttr(attrs, false, "startupunknown", "memstartunknown", "startunknown");
    }

    private static Value initialBit(Map<String, String> attrs) {
        return startupUnknown(attrs) ? Value.UNKNOWN : Value.FALSE;
    }

    private static Value initialWord(Map<String, String> attrs, int width) {
        return startupUnknown(attrs) ? Value.unknown(width) : Value.known(width, 0L);
    }

    // ---------------------------------------------------------------------------------------------
    // Port construction helpers

    private static final Set<String> NO_UNUSED = Set.of();

    private static List<PortDef> pinout(int pinNumber, int height, int vccPin, int gndPin,
            int[] outputPins, int[] inoutPins, String[] names, int[] unusedPins,
            boolean includePower) {
        final var outputs = new HashSet<Integer>();
        if (outputPins != null) {
            for (final var pin : outputPins) {
                outputs.add(pin);
            }
        }
        final var inouts = new HashSet<Integer>();
        if (inoutPins != null) {
            for (final var pin : inoutPins) {
                inouts.add(pin);
            }
        }
        final var unused = new HashSet<Integer>();
        if (unusedPins != null) {
            for (final var pin : unusedPins) {
                unused.add(pin);
            }
        }
        final var ports = new ArrayList<PortDef>();
        final var half = pinNumber / 2;
        final var width = pinNumber * 10;
        var nameIndex = 0;
        for (var pin = 1; pin <= pinNumber; pin++) {
            if (unused.contains(pin)) {
                continue;
            }
            if (pin == gndPin || pin == vccPin) {
                continue;
            }
            if (nameIndex >= names.length) {
                throw new IllegalArgumentException(
                        "not enough port names for pin " + pin + " of " + pinNumber + " pin TTL");
            }
            final var i = pin - 1;
            final int dx;
            final int dy;
            if (i < half) {
                dx = i * 20 + 10;
                dy = height - 30;
            } else {
                dx = width - (i - half) * 20 - 10;
                dy = -30;
            }
            final var direction = inouts.contains(pin) ? Direction.INOUT
                    : outputs.contains(pin) ? Direction.OUTPUT : Direction.INPUT;
            ports.add(new PortDef(names[nameIndex++], direction, 1, dx, dy));
        }
        if (nameIndex != names.length) {
            throw new IllegalArgumentException(
                    "unused port names: expected " + nameIndex + " but got " + names.length);
        }
        if (includePower) {
            ports.add(new PortDef("GND", Direction.INPUT, 1,
                    pinOffsetX(gndPin, pinNumber, height), pinOffsetY(gndPin, pinNumber, height)));
            ports.add(new PortDef("VCC", Direction.INPUT, 1,
                    pinOffsetX(vccPin, pinNumber, height), pinOffsetY(vccPin, pinNumber, height)));
        }
        return ports;
    }

    private static int pinOffsetX(int pin, int pinNumber, int height) {
        final var i = pin - 1;
        final var half = pinNumber / 2;
        return i < half ? i * 20 + 10 : pinNumber * 10 - (i - half) * 20 - 10;
    }

    private static int pinOffsetY(int pin, int pinNumber, int height) {
        final var i = pin - 1;
        return i < pinNumber / 2 ? height - 30 : -30;
    }

    private static boolean showPower(Map<String, String> attrs) {
        return boolAttr(attrs, false, "vccgndports", "vccgnd", "showvccgnd");
    }

    private static Definition define(String componentName, String id, List<PortDef> ports,
            ComponentNode.Evaluator evaluator, Map<String, String> attrs,
            Map<String, String> aliases, Object state) {
        final var inputs = new ArrayList<String>();
        final var outputs = new ArrayList<String>();
        for (final var port : ports) {
            if (port.direction() == Direction.INPUT || port.direction() == Direction.INOUT) {
                inputs.add(port.name());
            }
            if (port.direction() == Direction.OUTPUT || port.direction() == Direction.INOUT) {
                outputs.add(port.name());
            }
        }
        final var node = new ComponentNode(id, inputs, outputs, evaluator);
        return new Definition(componentName, id, node, ports,
                aliases == null ? Map.of() : aliases, attrs, state);
    }

    // ---------------------------------------------------------------------------------------------
    // Value helpers

    private static Value in(Map<String, Value> inputs, String name) {
        final var value = inputs.get(name);
        if (value == null) {
            return Value.UNKNOWN;
        }
        if (value.width() != 1) {
            return Value.ERROR;
        }
        return value;
    }

    private static boolean rising(Value previous, Value current) {
        return previous == Value.FALSE && current == Value.TRUE;
    }

    private static boolean falling(Value previous, Value current) {
        return previous == Value.TRUE && current == Value.FALSE;
    }

    private static Value strictNot(Value value) {
        return value.not();
    }

    /** Inversion that keeps unknown distinct from error (upstream complement/toggle). */
    private static Value complement(Value value) {
        if (value == Value.TRUE) {
            return Value.FALSE;
        }
        if (value == Value.FALSE) {
            return Value.TRUE;
        }
        if (value == Value.ERROR) {
            return Value.ERROR;
        }
        return Value.UNKNOWN;
    }

    private static long toLongValue(Value value) {
        if (value == null || !value.isFullyDefined()) {
            return -1L;
        }
        var result = 0L;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }

    private static Value bitValue(Value.Signal signal) {
        return switch (signal) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    private static Value wordFromBits(Value[] bits) {
        var result = Value.known(bits.length, 0L);
        for (var i = 0; i < bits.length; i++) {
            result = result.set(i, bits[i]);
        }
        return result;
    }

    private static boolean containsSignal(Value word, Value.Signal signal) {
        if (word == null) {
            return false;
        }
        for (var i = 0; i < word.width(); i++) {
            if (word.get(i) == signal) {
                return true;
            }
        }
        return false;
    }

    private static void shiftUp(Value[] array, Value inserted) {
        for (var i = array.length - 1; i > 0; i--) {
            array[i] = array[i - 1];
        }
        array[0] = inserted;
    }

    private static void pushDown(Value[] array, Value inserted) {
        for (var i = 0; i < array.length - 1; i++) {
            array[i] = array[i + 1];
        }
        array[array.length - 1] = inserted;
    }

    private static Value[] copy(Value[] array) {
        return Arrays.copyOf(array, array.length);
    }

    private static Map<String, Value> outputs() {
        return new LinkedHashMap<String, Value>();
    }

    private static Map<String, Value> mapOf(Object... pairs) {
        final var result = new LinkedHashMap<String, Value>();
        for (var i = 0; i < pairs.length; i += 2) {
            result.put((String) pairs[i], (Value) pairs[i + 1]);
        }
        return result;
    }

    // ---------------------------------------------------------------------------------------------
    // 7474 / 7476 / 7493 / 74107 / 74123 / 74125

    private static Definition create7474(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 14, 7, new int[] {5, 6, 8, 9}, null,
                new String[] {
                    "nCLR1", "D1", "CLK1", "nPRE1", "Q1", "nQ1", "nQ2", "Q2",
                    "nPRE2", "CLK2", "D2", "nCLR2"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            Value q1 = initial;
            Value q2 = initial;
            Value clk1Prev = Value.FALSE;
            Value clk2Prev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk1 = in(inputs, "CLK1");
            final var clk2 = in(inputs, "CLK2");
            final var trig1 = rising(state.clk1Prev, clk1);
            final var trig2 = rising(state.clk2Prev, clk2);
            state.clk1Prev = clk1;
            state.clk2Prev = clk2;

            final var nclr1 = in(inputs, "nCLR1");
            final var npre1 = in(inputs, "nPRE1");
            if (nclr1 == Value.FALSE && npre1 == Value.FALSE) {
                state.q1 = Value.UNKNOWN;
            } else if (nclr1 == Value.FALSE) {
                state.q1 = Value.FALSE;
            } else if (npre1 == Value.FALSE) {
                state.q1 = Value.TRUE;
            } else if (trig1) {
                state.q1 = in(inputs, "D1");
            }

            final var nclr2 = in(inputs, "nCLR2");
            final var npre2 = in(inputs, "nPRE2");
            if (nclr2 == Value.FALSE && npre2 == Value.FALSE) {
                state.q2 = Value.UNKNOWN;
            } else if (nclr2 == Value.FALSE) {
                state.q2 = Value.FALSE;
            } else if (npre2 == Value.FALSE) {
                state.q2 = Value.TRUE;
            } else if (trig2) {
                state.q2 = in(inputs, "D2");
            }

            return mapOf(
                    "Q1", state.q1, "nQ1", strictNot(state.q1),
                    "nQ2", strictNot(state.q2), "Q2", state.q2);
        };
        return define("7474", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create7476(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 5, 13, new int[] {10, 11, 14, 15}, null,
                new String[] {
                    "CLK1", "nPRE1", "nCLR1", "J1", "CLK2", "nPRE2", "nCLR2", "J2",
                    "nQ2", "Q2", "K2", "nQ1", "Q1", "K1"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            Value q1 = initial;
            Value q2 = initial;
            Value clk1Prev = Value.FALSE;
            Value clk2Prev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk1 = in(inputs, "CLK1");
            final var clk2 = in(inputs, "CLK2");
            final var trig1 = falling(state.clk1Prev, clk1);
            final var trig2 = falling(state.clk2Prev, clk2);
            state.clk1Prev = clk1;
            state.clk2Prev = clk2;

            final var pre1 = in(inputs, "nPRE1");
            final var clr1 = in(inputs, "nCLR1");
            final var j1 = in(inputs, "J1");
            final var k1 = in(inputs, "K1");
            if (pre1 == Value.FALSE && clr1 == Value.FALSE) {
                state.q1 = Value.UNKNOWN;
            } else if (pre1 == Value.FALSE) {
                state.q1 = Value.TRUE;
            } else if (clr1 == Value.FALSE) {
                state.q1 = Value.FALSE;
            } else if (trig1) {
                state.q1 = jkNext(state.q1, j1, k1);
            }

            final var pre2 = in(inputs, "nPRE2");
            final var clr2 = in(inputs, "nCLR2");
            final var j2 = in(inputs, "J2");
            final var k2 = in(inputs, "K2");
            if (pre2 == Value.FALSE && clr2 == Value.FALSE) {
                state.q2 = Value.UNKNOWN;
            } else if (pre2 == Value.FALSE) {
                state.q2 = Value.TRUE;
            } else if (clr2 == Value.FALSE) {
                state.q2 = Value.FALSE;
            } else if (trig2) {
                state.q2 = jkNext(state.q2, j2, k2);
            }

            return mapOf(
                    "nQ2", strictNot(state.q2), "Q2", state.q2,
                    "nQ1", strictNot(state.q1), "Q1", state.q1);
        };
        return define("7476", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Value jkNext(Value q, Value j, Value k) {
        if (j == Value.TRUE && k == Value.TRUE) {
            return strictNot(q);
        }
        if (j == Value.TRUE && k == Value.FALSE) {
            return Value.TRUE;
        }
        if (j == Value.FALSE && k == Value.TRUE) {
            return Value.FALSE;
        }
        return q;
    }

    private static Definition create7493(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 5, 10, new int[] {8, 9, 11, 12}, null,
                new String[] {"CKB", "R0_1", "R0_2", "QC", "QB", "QD", "QA", "CKA"},
                new int[] {4, 6, 7, 13}, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            Value value = initial;
            Value ckaPrev = Value.FALSE;
            Value ckbPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cka = in(inputs, "CKA");
            final var ckb = in(inputs, "CKB");
            final var aTrig = falling(state.ckaPrev, cka);
            final var bTrig = falling(state.ckbPrev, ckb);
            state.ckaPrev = cka;
            state.ckbPrev = ckb;

            final var r1 = in(inputs, "R0_1");
            final var r2 = in(inputs, "R0_2");
            if (r1 == Value.TRUE && r2 == Value.TRUE) {
                state.value = Value.known(4, 0L);
            } else {
                final var bits = new Value[] {
                    bitValue(state.value.get(0)), bitValue(state.value.get(1)),
                    bitValue(state.value.get(2)), bitValue(state.value.get(3))
                };
                if (aTrig) {
                    bits[0] = strictNot(bits[0]);
                }
                if (bTrig) {
                    var carry = Value.TRUE;
                    for (var i = 1; i < bits.length; i++) {
                        final var oldValue = bits[i];
                        bits[i] = oldValue.xor(carry);
                        carry = oldValue.and(carry);
                    }
                }
                state.value = wordFromBits(bits);
            }
            return mapOf(
                    "QA", bitValue(state.value.get(0)),
                    "QB", bitValue(state.value.get(1)),
                    "QC", bitValue(state.value.get(2)),
                    "QD", bitValue(state.value.get(3)));
        };
        return define("7493", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create74107(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 14, 7, new int[] {2, 3, 5, 6}, null,
                new String[] {
                    "1J", "n1Q", "1Q", "1K", "2Q", "n2Q", "2J", "2CP", "n2R", "2K", "1CP", "n1R"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            Value q1 = initial;
            Value q2 = initial;
            Value cp1Prev = Value.FALSE;
            Value cp2Prev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cp1 = in(inputs, "1CP");
            final var cp2 = in(inputs, "2CP");
            final var edge1 = falling(state.cp1Prev, cp1);
            final var edge2 = falling(state.cp2Prev, cp2);
            state.cp1Prev = cp1;
            state.cp2Prev = cp2;

            state.q1 = next107(state.q1, in(inputs, "n1R"), edge1,
                    in(inputs, "1J"), in(inputs, "1K"));
            state.q2 = next107(state.q2, in(inputs, "n2R"), edge2,
                    in(inputs, "2J"), in(inputs, "2K"));
            return mapOf(
                    "1Q", state.q1, "n1Q", complement(state.q1),
                    "2Q", state.q2, "n2Q", complement(state.q2));
        };
        return define("74107", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Value next107(Value current, Value reset, boolean edge, Value j, Value k) {
        if (reset == Value.FALSE) {
            return Value.FALSE;
        }
        if (reset == Value.ERROR) {
            return Value.ERROR;
        }
        if (reset != Value.TRUE) {
            return Value.UNKNOWN;
        }
        if (!edge) {
            return current;
        }
        final var jLevels = levels(j);
        final var kLevels = levels(k);
        final var agreed = definedNext107(current, jLevels[0], kLevels[0]);
        for (final var jHigh : jLevels) {
            for (final var kHigh : kLevels) {
                if (definedNext107(current, jHigh, kHigh) != agreed) {
                    return (j == Value.ERROR || k == Value.ERROR) ? Value.ERROR : Value.UNKNOWN;
                }
            }
        }
        return agreed;
    }

    private static Value definedNext107(Value current, boolean jHigh, boolean kHigh) {
        if (jHigh && kHigh) {
            return complement(current);
        }
        if (jHigh) {
            return Value.TRUE;
        }
        if (kHigh) {
            return Value.FALSE;
        }
        return current;
    }

    private static boolean[] levels(Value bit) {
        if (bit == Value.TRUE) {
            return new boolean[] {true};
        }
        if (bit == Value.FALSE) {
            return new boolean[] {false};
        }
        return new boolean[] {false, true};
    }

    private static Definition create74123(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {4, 5, 12, 13}, null,
                new String[] {
                    "1A", "1B", "1RD", "1Qbar", "2Q", "2A", "2B", "2RD", "2Qbar", "1Q"
                },
                new int[] {6, 7, 14, 15}, showPower(attrs));
        final var r1 = intAttr(attrs, 10, "1rext", "rext1");
        final var c1 = intAttr(attrs, 100_000, "1cext", "cext1");
        final var r2 = intAttr(attrs, 10, "2rext", "rext2");
        final var c2 = intAttr(attrs, 100_000, "2cext", "cext2");
        final var widths = new long[] {widthNanos(r1, c1), widthNanos(r2, c2)};
        final var state = new Object() {
            final Value[] prevA = {Value.UNKNOWN, Value.UNKNOWN};
            final Value[] prevB = {Value.UNKNOWN, Value.UNKNOWN};
            final Value[] prevRd = {Value.UNKNOWN, Value.UNKNOWN};
            final boolean[] active = {false, false};
            final long[] endsAt = {0L, 0L};
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var now = System.nanoTime();
            for (var half = 0; half < 2; half++) {
                if (state.active[half] && now >= state.endsAt[half]) {
                    state.active[half] = false;
                }
            }
            final var a = new Value[] {in(inputs, "1A"), in(inputs, "2A")};
            final var b = new Value[] {in(inputs, "1B"), in(inputs, "2B")};
            final var rd = new Value[] {in(inputs, "1RD"), in(inputs, "2RD")};
            for (var half = 0; half < 2; half++) {
                final var prevA = state.prevA[half];
                final var prevB = state.prevB[half];
                final var prevRd = state.prevRd[half];
                final var curA = a[half];
                final var curB = b[half];
                final var curRd = rd[half];
                final var risingB = prevB == Value.FALSE && curB == Value.TRUE
                        && curA == Value.FALSE;
                final var fallingA = prevA == Value.TRUE && curA == Value.FALSE
                        && curB == Value.TRUE;
                final var risingReset = prevRd == Value.FALSE && curRd == Value.TRUE
                        && curA == Value.FALSE && curB == Value.TRUE;
                if (curRd == Value.FALSE) {
                    state.active[half] = false;
                } else if (curRd == Value.TRUE && (risingB || fallingA || risingReset)) {
                    state.active[half] = true;
                    state.endsAt[half] = now + widths[half];
                }
                state.prevA[half] = curA;
                state.prevB[half] = curB;
                state.prevRd[half] = curRd;
            }
            final var q1 = state.active[0] ? Value.TRUE : Value.FALSE;
            final var q2 = state.active[1] ? Value.TRUE : Value.FALSE;
            return mapOf(
                    "1Q", q1, "1Qbar", q1 == Value.TRUE ? Value.FALSE : Value.TRUE,
                    "2Q", q2, "2Qbar", q2 == Value.TRUE ? Value.FALSE : Value.TRUE);
        };
        return define("74123", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static long widthNanos(int rextKOhm, int cextPf) {
        final var nanos = Math.round(0.45e-9 * rextKOhm * cextPf * 1_000_000_000.0);
        return nanos < 1 ? 1 : nanos;
    }

    private static Definition create74125(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 14, 7, new int[] {3, 6, 8, 11}, null,
                new String[] {
                    "1OE", "1A", "1Y", "2OE", "2A", "2Y", "3Y", "3A", "3OE", "4Y", "4A", "4OE"
                },
                null, showPower(attrs));
        final var state = new Object();
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var y1 = in(inputs, "1OE") == Value.TRUE ? Value.UNKNOWN : in(inputs, "1A");
            final var y2 = in(inputs, "2OE") == Value.TRUE ? Value.UNKNOWN : in(inputs, "2A");
            final var y3 = in(inputs, "3OE") == Value.TRUE ? Value.UNKNOWN : in(inputs, "3A");
            final var y4 = in(inputs, "4OE") == Value.TRUE ? Value.UNKNOWN : in(inputs, "4A");
            return mapOf("1Y", y1, "2Y", y2, "3Y", y3, "4Y", y4);
        };
        return define("74125", id, ports, evaluator, attrs, Map.of(), state);
    }

    // ---------------------------------------------------------------------------------------------
    // 74161 / 74163 / 74164 / 74165 / 74166

    private static Definition create74161(String id, Map<String, String> attrs,
            boolean synchronousClear) {
        final var ports = pinout(16, 60, 16, 8, new int[] {11, 12, 13, 14, 15}, null,
                new String[] {
                    "nCLR", "CLK", "A", "B", "C", "D", "EnP", "nLOAD", "EnT",
                    "QD", "QC", "QB", "QA", "RC0"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            Value value = initial;
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            var counter = toLongValue(state.value);
            final var nClear = toLongValue(in(inputs, "nCLR"));
            if (!synchronousClear && nClear == 0) {
                counter = 0;
            } else if (triggered) {
                if (synchronousClear && nClear == 0) {
                    counter = 0;
                } else {
                    final var nLoad = toLongValue(in(inputs, "nLOAD"));
                    if (nLoad == 0) {
                        counter = toLongValue(in(inputs, "A"))
                                + (toLongValue(in(inputs, "B")) << 1)
                                + (toLongValue(in(inputs, "C")) << 2)
                                + (toLongValue(in(inputs, "D")) << 3);
                    } else if (toLongValue(in(inputs, "EnP").and(in(inputs, "EnT"))) == 1) {
                        counter = (counter + 1) & 15L;
                    }
                }
            }
            state.value = Value.known(4, counter & 15L);
            final var qa = bitValue(state.value.get(0));
            final var qb = bitValue(state.value.get(1));
            final var qc = bitValue(state.value.get(2));
            final var qd = bitValue(state.value.get(3));
            final var rc0 = in(inputs, "EnT").and(qa).and(qb).and(qc).and(qd);
            return mapOf(
                    "QD", qd, "QC", qc, "QB", qb, "QA", qa, "RC0", rc0);
        };
        return define(synchronousClear ? "74163" : "74161", id, ports, evaluator,
                attrs, Map.of(), state);
    }

    private static Definition create74164(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 14, 7, new int[] {3, 4, 5, 6, 10, 11, 12, 13}, null,
                new String[] {
                    "A", "B", "QA", "QB", "QC", "QD", "CLK", "CLR", "QE", "QF", "QG", "QH"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "CLR") == Value.FALSE) {
                Arrays.fill(state.data, Value.FALSE);
            } else if (triggered) {
                final var old = copy(state.data);
                final var first = in(inputs, "A") == Value.TRUE && in(inputs, "B") == Value.TRUE
                        ? Value.TRUE : Value.FALSE;
                state.data[0] = first;
                for (var i = 1; i < 8; i++) {
                    state.data[i] = old[i - 1];
                }
            }
            return mapOf(
                    "QA", state.data[0], "QB", state.data[1], "QC", state.data[2],
                    "QD", state.data[3], "QE", state.data[4], "QF", state.data[5],
                    "QG", state.data[6], "QH", state.data[7]);
        };
        return define("74164", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create74165(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {7, 9}, null,
                new String[] {
                    "ShLd", "CLK", "P4", "P5", "P6", "P7", "Q7n", "Q7", "SER",
                    "P0", "P1", "P2", "P3", "ClkInh"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "ShLd") == Value.FALSE) {
                state.data[0] = in(inputs, "P7");
                state.data[1] = in(inputs, "P6");
                state.data[2] = in(inputs, "P5");
                state.data[3] = in(inputs, "P4");
                state.data[4] = in(inputs, "P3");
                state.data[5] = in(inputs, "P2");
                state.data[6] = in(inputs, "P1");
                state.data[7] = in(inputs, "P0");
            } else if (triggered && in(inputs, "ClkInh") == Value.FALSE) {
                pushDown(state.data, in(inputs, "SER"));
            }
            final var q7 = state.data[0];
            return mapOf("Q7n", strictNot(q7), "Q7", q7);
        };
        final var aliases = Map.of("ShiftLoad", "ShLd", "Clock", "CLK", "SerialInput", "SER",
                "ClockInhibit", "ClkInh");
        return define("74165", id, ports, evaluator, attrs, aliases, state);
    }

    private static Definition create74166(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {13}, null,
                new String[] {
                    "SER", "P0", "P1", "P2", "P3", "ClkInh", "CLK", "CLR",
                    "P4", "P5", "P6", "Q7", "P7", "ShLd"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "CLR") == Value.FALSE) {
                Arrays.fill(state.data, Value.FALSE);
            } else if (triggered && in(inputs, "ClkInh") != Value.TRUE) {
                final var shld = in(inputs, "ShLd");
                if (shld == Value.FALSE) {
                    state.data[0] = in(inputs, "P7");
                    state.data[1] = in(inputs, "P6");
                    state.data[2] = in(inputs, "P5");
                    state.data[3] = in(inputs, "P4");
                    state.data[4] = in(inputs, "P3");
                    state.data[5] = in(inputs, "P2");
                    state.data[6] = in(inputs, "P1");
                    state.data[7] = in(inputs, "P0");
                } else if (shld == Value.TRUE) {
                    pushDown(state.data, in(inputs, "SER"));
                }
            }
            return mapOf("Q7", state.data[0]);
        };
        final var aliases = Map.of("ShiftLoad", "ShLd", "Clock", "CLK", "SerialInput", "SER",
                "ClockInhibit", "ClkInh", "Clear", "CLR");
        return define("74166", id, ports, evaluator, attrs, aliases, state);
    }

    // ---------------------------------------------------------------------------------------------
    // 74173 / 74175 / 74190 / 74192 / 74193 / 74194

    private static Definition create74173(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {3, 4, 5, 6}, null,
                new String[] {
                    "nM", "nN", "Q1", "Q2", "Q3", "Q4", "CLK", "nG1", "nG2",
                    "D4", "D3", "D2", "D1", "CLR"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {initial, initial, initial, initial};
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "CLR") == Value.TRUE) {
                Arrays.fill(state.data, Value.FALSE);
            } else if (in(inputs, "nG1") == Value.FALSE && in(inputs, "nG2") == Value.FALSE) {
                if (triggered) {
                    state.data[0] = in(inputs, "D4");
                    state.data[1] = in(inputs, "D3");
                    state.data[2] = in(inputs, "D2");
                    state.data[3] = in(inputs, "D1");
                }
            }
            final var enabled = in(inputs, "nM") == Value.FALSE && in(inputs, "nN") == Value.FALSE;
            return mapOf(
                    "Q1", enabled ? state.data[3] : Value.UNKNOWN,
                    "Q2", enabled ? state.data[2] : Value.UNKNOWN,
                    "Q3", enabled ? state.data[1] : Value.UNKNOWN,
                    "Q4", enabled ? state.data[0] : Value.UNKNOWN);
        };
        return define("74173", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create74175(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {2, 3, 6, 7, 10, 11, 14, 15}, null,
                new String[] {
                    "nCLR", "Q1", "nQ1", "D1", "D2", "nQ2", "Q2", "CLK",
                    "Q3", "nQ3", "D3", "D4", "nQ4", "Q4"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] q = new Value[] {initial, initial, initial, initial};
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "nCLR") == Value.FALSE) {
                Arrays.fill(state.q, Value.FALSE);
            } else if (triggered) {
                state.q[0] = in(inputs, "D1");
                state.q[1] = in(inputs, "D2");
                state.q[2] = in(inputs, "D3");
                state.q[3] = in(inputs, "D4");
            }
            return mapOf(
                    "Q1", state.q[0], "nQ1", strictNot(state.q[0]),
                    "nQ2", strictNot(state.q[1]), "Q2", state.q[1],
                    "Q3", state.q[2], "nQ3", strictNot(state.q[2]),
                    "nQ4", strictNot(state.q[3]), "Q4", state.q[3]);
        };
        return define("74175", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static final int[] COUNT_UP = {1, 2, 3, 4, 5, 6, 7, 8, 9, 0, 9, 4, 9, 0, 9, 0};
    private static final int[] COUNT_DOWN = {9, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 3, 4, 5, 6};

    private static Definition create74190(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {2, 3, 6, 7, 12, 13}, null,
                new String[] {
                    "D1", "Q1", "Q0", "nCE", "DU", "Q2", "Q3", "D3", "D2", "nPL",
                    "TC", "nRC", "CP", "D0"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            Value value = initial;
            Value cpPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clock = in(inputs, "CP");
            final var triggered = rising(state.cpPrev, clock);
            state.cpPrev = clock;
            final var count = resolve190Count(
                    state.value,
                    triggered,
                    in(inputs, "nPL"),
                    in(inputs, "nCE"),
                    in(inputs, "DU"),
                    in(inputs, "D0"),
                    in(inputs, "D1"),
                    in(inputs, "D2"),
                    in(inputs, "D3"));
            state.value = count;
            final var flags = resolve190Flags(count, in(inputs, "nCE"),
                    in(inputs, "DU"), clock);
            return mapOf(
                    "Q0", bitValue(count.get(0)), "Q1", bitValue(count.get(1)),
                    "Q2", bitValue(count.get(2)), "Q3", bitValue(count.get(3)),
                    "TC", bitValue(flags.get(0)), "nRC", bitValue(flags.get(1)));
        };
        final var aliases = Map.of("D/U", "DU", "Q5-9", "Q5_9");
        return define("74190", id, ports, evaluator, attrs, aliases, state);
    }

    private static Value resolve190Count(Value stored, boolean triggered, Value loadPin,
            Value enablePin, Value direction, Value d0, Value d1, Value d2, Value d3) {
        final var sources = new Value[] {
            loadPin, enablePin, direction, d0, d1, d2, d3,
            bitValue(stored.get(0)), bitValue(stored.get(1)),
            bitValue(stored.get(2)), bitValue(stored.get(3))
        };
        final var choice = new Choice(4);
        for (var mask = 0; mask < (1 << 11); mask++) {
            if (!accepts(sources, mask)) {
                continue;
            }
            final var loadHigh = bitHigh(mask, 0);
            final var counting = triggered && !bitHigh(mask, 1);
            final var down = bitHigh(mask, 2);
            final var data = (mask >> 3) & 0xF;
            final var current = (mask >> 7) & 0xF;
            final int next;
            if (!loadHigh) {
                next = data;
            } else if (counting) {
                next = (down ? COUNT_DOWN : COUNT_UP)[current & 0xF];
            } else {
                next = current;
            }
            choice.accept(next, errorIn(sources));
        }
        return choice.value();
    }

    private static Value resolve190Flags(Value count, Value enablePin, Value direction,
            Value clock) {
        final var sources = new Value[] {
            enablePin, direction, clock, bitValue(count.get(0)), bitValue(count.get(1)),
            bitValue(count.get(2)), bitValue(count.get(3))
        };
        final var choice = new Choice(2);
        for (var mask = 0; mask < (1 << sources.length); mask++) {
            if (!accepts(sources, mask)) {
                continue;
            }
            final var enabled = !bitHigh(mask, 0);
            final var down = bitHigh(mask, 1);
            final var clockHigh = bitHigh(mask, 2);
            final var code = (mask >> 3) & 0xF;
            final var terminal = down ? code == 0 : (code & 0x9) == 0x9;
            final var rippleHigh = !(terminal && enabled && !clockHigh);
            choice.accept((terminal ? 1 : 0) | (rippleHigh ? 2 : 0), errorIn(sources));
        }
        return choice.value();
    }

    private static boolean accepts(Value[] sources, int mask) {
        for (var index = 0; index < sources.length; index++) {
            final var actual = sources[index];
            final var high = bitHigh(mask, index);
            if (actual == Value.TRUE && !high) {
                return false;
            }
            if (actual == Value.FALSE && high) {
                return false;
            }
        }
        return true;
    }

    private static boolean errorIn(Value[] sources) {
        for (final var source : sources) {
            if (source == Value.ERROR) {
                return true;
            }
        }
        return false;
    }

    private static boolean bitHigh(int mask, int bit) {
        return (mask & (1 << bit)) != 0;
    }

    private static final class Choice {
        private final Value[] bits;
        private final boolean[] conflict;
        private boolean sawError;
        private boolean any;

        private Choice(int width) {
            bits = new Value[width];
            conflict = new boolean[width];
        }

        private void accept(int value, boolean error) {
            sawError |= error;
            if (!any) {
                any = true;
                for (var index = 0; index < bits.length; index++) {
                    bits[index] = ((value >> index) & 1) == 0 ? Value.FALSE : Value.TRUE;
                }
                return;
            }
            for (var index = 0; index < bits.length; index++) {
                final var bit = ((value >> index) & 1) == 0 ? Value.FALSE : Value.TRUE;
                if (bits[index] != bit) {
                    conflict[index] = true;
                }
            }
        }

        private Value value() {
            if (!any) {
                return Value.unknown(bits.length);
            }
            for (var index = 0; index < bits.length; index++) {
                if (conflict[index]) {
                    bits[index] = sawError ? Value.ERROR : Value.UNKNOWN;
                }
            }
            return wordFromBits(bits);
        }
    }

    private static Definition create74192(String id, Map<String, String> attrs, int maxVal) {
        final var ports = pinout(16, 60, 16, 8, new int[] {2, 3, 6, 7, 12, 13}, null,
                new String[] {
                    "B", "QB", "QA", "DOWN", "UP", "QC", "QD", "D", "C",
                    "LOAD", "CARRY", "BORROW", "CLEAR", "A"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            Value value = initial;
            Value downPrev = Value.FALSE;
            Value upPrev = Value.FALSE;
            Value carry = Value.TRUE;
            Value borrow = Value.TRUE;
        };
        final var name = maxVal == 9 ? "74192" : "74193";
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            var carry = Value.TRUE;
            var borrow = Value.TRUE;
            var counter = toLongValue(state.value);
            final var downPrev = state.downPrev;
            final var upPrev = state.upPrev;
            final var downCur = in(inputs, "DOWN");
            final var upCur = in(inputs, "UP");
            final var downFalling = downPrev == Value.TRUE && downCur == Value.FALSE;
            final var downRising = downPrev == Value.FALSE && downCur == Value.TRUE;
            final var upFalling = upPrev == Value.TRUE && upCur == Value.FALSE;
            final var upRising = upPrev == Value.FALSE && upCur == Value.TRUE;
            final var downUnchangedHigh = downPrev == Value.TRUE && downCur == Value.TRUE;
            final var upUnchangedHigh = upPrev == Value.TRUE && upCur == Value.TRUE;

            if (in(inputs, "CLEAR") == Value.TRUE) {
                counter = 0;
            } else if (in(inputs, "LOAD") == Value.FALSE) {
                var inputValue = toLongValue(in(inputs, "A"));
                inputValue += toLongValue(in(inputs, "B")) << 1;
                inputValue += toLongValue(in(inputs, "C")) << 2;
                inputValue += toLongValue(in(inputs, "D")) << 3;
                counter = inputValue > maxVal ? 0 : inputValue;
            } else if (downRising && upUnchangedHigh) {
                counter--;
                if (counter < 0) {
                    counter = maxVal;
                }
            } else if (upRising && downUnchangedHigh) {
                counter++;
                if (counter > maxVal) {
                    counter = 0;
                }
            } else if (upFalling && downUnchangedHigh) {
                if (counter == maxVal) {
                    carry = Value.FALSE;
                }
            } else if (downFalling && upUnchangedHigh) {
                if (counter == 0) {
                    borrow = Value.FALSE;
                }
            } else {
                carry = state.carry;
                borrow = state.borrow;
            }
            state.value = Value.known(4, counter & 15L);
            state.carry = carry;
            state.borrow = borrow;
            state.downPrev = downCur;
            state.upPrev = upCur;
            return mapOf(
                    "QA", bitValue(state.value.get(0)),
                    "QB", bitValue(state.value.get(1)),
                    "QC", bitValue(state.value.get(2)),
                    "QD", bitValue(state.value.get(3)),
                    "CARRY", carry, "BORROW", borrow);
        };
        final var aliases = Map.of("CntD", "DOWN", "CntU", "UP", "CAR", "CARRY",
                "BOR", "BORROW", "CLR", "CLEAR");
        return define(name, id, ports, evaluator, attrs, aliases, state);
    }

    private static Definition create74194(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {12, 13, 14, 15}, null,
                new String[] {
                    "MR", "DSR", "D0", "D1", "D2", "D3", "DSL", "S0", "S1", "CP",
                    "Q3", "Q2", "Q1", "Q0"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {initial, initial, initial, initial};
            Value cpPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cp = in(inputs, "CP");
            final var triggered = rising(state.cpPrev, cp);
            state.cpPrev = cp;
            if (in(inputs, "MR") == Value.FALSE) {
                Arrays.fill(state.data, Value.FALSE);
            } else if (triggered) {
                final var mode = (in(inputs, "S1") == Value.TRUE ? 2 : 0)
                        + (in(inputs, "S0") == Value.TRUE ? 1 : 0);
                switch (mode) {
                    case 1 -> pushDown(state.data, in(inputs, "DSR"));
                    case 2 -> shiftUp(state.data, in(inputs, "DSL"));
                    case 3 -> {
                        state.data[0] = in(inputs, "D3");
                        state.data[1] = in(inputs, "D2");
                        state.data[2] = in(inputs, "D1");
                        state.data[3] = in(inputs, "D0");
                    }
                    default -> {
                        // hold
                    }
                }
            }
            return mapOf(
                    "Q0", state.data[3], "Q1", state.data[2],
                    "Q2", state.data[1], "Q3", state.data[0]);
        };
        return define("74194", id, ports, evaluator, attrs, Map.of(), state);
    }

    // ---------------------------------------------------------------------------------------------
    // 74259 / 74273 / 74377 / 74299 / 74374 / 74381

    private static Definition create74259(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {4, 5, 6, 7, 9, 10, 11, 12}, null,
                new String[] {
                    "A0", "A1", "A2", "Q0", "Q1", "Q2", "Q3", "Q4", "Q5", "Q6", "Q7",
                    "D", "LE", "MR"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] latches = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var mr = in(inputs, "MR");
            final var le = in(inputs, "LE");
            if (mr == Value.FALSE && le == Value.TRUE) {
                Arrays.fill(state.latches, Value.FALSE);
            } else if (mr == Value.FALSE && le == Value.FALSE) {
                write259(inputs, state.latches, true);
            } else if (mr == Value.TRUE && le == Value.FALSE) {
                write259(inputs, state.latches, false);
            }
            return mapOf(
                    "Q0", state.latches[0], "Q1", state.latches[1],
                    "Q2", state.latches[2], "Q3", state.latches[3],
                    "Q4", state.latches[4], "Q5", state.latches[5],
                    "Q6", state.latches[6], "Q7", state.latches[7]);
        };
        return define("74259", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static void write259(Map<String, Value> inputs, Value[] latches,
            boolean clearUnselected) {
        final var dataIn = in(inputs, "D");
        final var address = new Value[] {in(inputs, "A0"), in(inputs, "A1"), in(inputs, "A2")};
        for (var index = 0; index < 8; index++) {
            final var idle = clearUnselected ? Value.FALSE : latches[index];
            if (addressExcludes(address, index)) {
                latches[index] = idle;
            } else if (addressSelects(address, index)) {
                latches[index] = dataIn;
            } else {
                latches[index] = combine259(dataIn, idle);
            }
        }
    }

    private static boolean addressExcludes(Value[] address, int index) {
        for (var place = 0; place < 3; place++) {
            final var bit = address[place];
            final var expectedHigh = ((index >> place) & 1) == 1;
            if (expectedHigh && bit == Value.FALSE) {
                return true;
            }
            if (!expectedHigh && bit == Value.TRUE) {
                return true;
            }
        }
        return false;
    }

    private static boolean addressSelects(Value[] address, int index) {
        if (addressExcludes(address, index)) {
            return false;
        }
        for (final var bit : address) {
            if (bit != Value.TRUE && bit != Value.FALSE) {
                return false;
            }
        }
        return true;
    }

    private static Value combine259(Value whenSelected, Value whenIdle) {
        if (whenSelected == whenIdle) {
            return whenSelected;
        }
        if (whenSelected == Value.ERROR || whenIdle == Value.ERROR) {
            return Value.ERROR;
        }
        if (whenSelected.isFullyDefined() && whenIdle.isFullyDefined()) {
            return Value.ERROR;
        }
        return Value.UNKNOWN;
    }

    private static Definition create74273(String id, Map<String, String> attrs, boolean writeEnable) {
        final var ports = pinout(20, 80, 20, 10, new int[] {2, 5, 6, 9, 12, 15, 16, 19}, null,
                new String[] {
                    writeEnable ? "nCLKen" : "nCLR",
                    "Q1", "D1", "D2", "Q2", "Q3", "D3", "D4", "Q4", "CLK",
                    "Q5", "D5", "D6", "Q6", "Q7", "D7", "D8", "Q8"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] q = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (writeEnable) {
                if (triggered && in(inputs, "nCLKen") == Value.FALSE) {
                    load8(inputs, state.q, "D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8");
                }
            } else if (in(inputs, "nCLR") == Value.FALSE) {
                Arrays.fill(state.q, Value.FALSE);
            } else if (triggered) {
                load8(inputs, state.q, "D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8");
            }
            return mapOf(
                    "Q1", state.q[0], "Q2", state.q[1], "Q3", state.q[2], "Q4", state.q[3],
                    "Q5", state.q[4], "Q6", state.q[5], "Q7", state.q[6], "Q8", state.q[7]);
        };
        return define(writeEnable ? "74377" : "74273", id, ports, evaluator,
                attrs, Map.of(), state);
    }

    private static void load8(Map<String, Value> inputs, Value[] target, String... names) {
        for (var i = 0; i < 8; i++) {
            target[i] = in(inputs, names[i]);
        }
    }

    private static Definition create74299(String id, Map<String, String> attrs) {
        final var ports = pinout(20, 60, 20, 10,
                new int[] {4, 5, 6, 7, 8, 13, 14, 15, 16, 17},
                new int[] {4, 5, 6, 7, 13, 14, 15, 16},
                new String[] {
                    "S0", "nOE1", "nOE2", "IOG", "IOE", "IOC", "IOA", "QA", "nCLR",
                    "SR", "CLK", "IOB", "IOD", "IOF", "IOH", "QH", "SL", "S1"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] data = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var dataNames = new String[] {
            "IOH", "IOG", "IOF", "IOE", "IOD", "IOC", "IOB", "IOA"
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (in(inputs, "nCLR") == Value.FALSE) {
                Arrays.fill(state.data, Value.FALSE);
            } else if (triggered) {
                final var mode = (in(inputs, "S1") == Value.TRUE ? 2 : 0)
                        + (in(inputs, "S0") == Value.TRUE ? 1 : 0);
                switch (mode) {
                    case 1 -> pushDown(state.data, in(inputs, "SR"));
                    case 2 -> shiftUp(state.data, in(inputs, "SL"));
                    case 3 -> {
                        for (var i = 0; i < 8; i++) {
                            state.data[i] = in(inputs, dataNames[i]);
                        }
                    }
                    default -> {
                        // hold
                    }
                }
            }
            final var enabled = in(inputs, "nOE1") == Value.FALSE
                    && in(inputs, "nOE2") == Value.FALSE
                    && (in(inputs, "S0") == Value.FALSE || in(inputs, "S1") == Value.FALSE);
            final var result = outputs();
            result.put("QA", state.data[7]);
            result.put("QH", state.data[0]);
            for (var i = 0; i < 8; i++) {
                result.put(dataNames[i], enabled ? state.data[i] : Value.UNKNOWN);
            }
            return result;
        };
        return define("74299", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create74374(String id, Map<String, String> attrs) {
        final var ports = pinout(20, 60, 20, 10, new int[] {2, 5, 6, 9, 12, 15, 16, 19}, null,
                new String[] {
                    "nOE", "Q1", "D1", "D2", "Q2", "Q3", "D3", "D4", "Q4", "CLK",
                    "Q5", "D5", "D6", "Q6", "Q7", "D7", "D8", "Q8"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] q = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value clkPrev = Value.FALSE;
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var clk = in(inputs, "CLK");
            final var triggered = rising(state.clkPrev, clk);
            state.clkPrev = clk;
            if (triggered) {
                load8(inputs, state.q, "D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8");
            }
            final var enabled = in(inputs, "nOE") == Value.FALSE;
            return mapOf(
                    "Q1", enabled ? state.q[0] : Value.UNKNOWN,
                    "Q2", enabled ? state.q[1] : Value.UNKNOWN,
                    "Q3", enabled ? state.q[2] : Value.UNKNOWN,
                    "Q4", enabled ? state.q[3] : Value.UNKNOWN,
                    "Q5", enabled ? state.q[4] : Value.UNKNOWN,
                    "Q6", enabled ? state.q[5] : Value.UNKNOWN,
                    "Q7", enabled ? state.q[6] : Value.UNKNOWN,
                    "Q8", enabled ? state.q[7] : Value.UNKNOWN);
        };
        return define("74374", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create74381(String id, Map<String, String> attrs) {
        final var ports = pinout(20, 60, 20, 10, new int[] {8, 9, 11, 12, 13, 14}, null,
                new String[] {
                    "A1", "B1", "A0", "B0", "S0", "S1", "S2", "F0", "F1", "F2", "F3",
                    "Gn", "Pn", "Ci", "B3", "A3", "B2", "A2"
                },
                null, showPower(attrs));
        final var state = new Object();
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var a = new boolean[] {
                in(inputs, "A0") == Value.TRUE, in(inputs, "A1") == Value.TRUE,
                in(inputs, "A2") == Value.TRUE, in(inputs, "A3") == Value.TRUE
            };
            final var b = new boolean[] {
                in(inputs, "B0") == Value.TRUE, in(inputs, "B1") == Value.TRUE,
                in(inputs, "B2") == Value.TRUE, in(inputs, "B3") == Value.TRUE
            };
            final var s = new boolean[] {
                in(inputs, "S0") == Value.TRUE, in(inputs, "S1") == Value.TRUE,
                in(inputs, "S2") == Value.TRUE
            };
            final var ci = in(inputs, "Ci") == Value.TRUE;

            final var u = s[0] || s[1];
            final var v = s[1] || s[2];
            final var w = s[0] || !s[1];
            final var x = !(s[0] && s[1]) || s[2];
            final var y = (s[0] && s[1]) || !s[2];
            final var z = !s[2] && u;

            final var level1 = new boolean[21];
            for (var i = 0; i < 4; i++) {
                level1[i] = a[i];
                level1[4 + i] = !a[i];
                level1[8 + i] = b[i];
                level1[12 + i] = !b[i];
            }
            level1[16] = y;
            level1[17] = x;
            level1[18] = w;
            level1[19] = v;
            level1[20] = u;

            final var j = new boolean[] {
                pal32L1(level1, 0x000c1010, 0x00161001, 0x000a0110),
                pal32L1(level1, 0x000c2020, 0x00162002, 0x000a0220),
                pal32L1(level1, 0x000c4040, 0x00164004, 0x000a0440),
                pal32L1(level1, 0x000c8080, 0x00168008, 0x000a0880)
            };
            final var k = new boolean[] {
                pal32L1(level1, 0x00131010, 0x000c1001, 0x000c0110, 0x00120101),
                pal32L1(level1, 0x00132020, 0x000c2002, 0x000c0220, 0x00120202),
                pal32L1(level1, 0x00134040, 0x000c4004, 0x000c0440, 0x00120404),
                pal32L1(level1, 0x00138080, 0x000c8008, 0x000c0880, 0x00120808)
            };
            final var level2 = new boolean[10];
            System.arraycopy(j, 0, level2, 0, 4);
            System.arraycopy(k, 0, level2, 4, 4);
            level2[8] = z;
            level2[9] = ci;

            final var l = new boolean[] {
                pal32L1(level2, 0x00000300),
                pal32L1(level2, 0x00000301, 0x00000111),
                pal32L1(level2, 0x00000303, 0x00000113, 0x00000122),
                pal32L1(level2, 0x00000307, 0x00000117, 0x00000126, 0x00000144)
            };
            final var p = pal32L1(level2, 0x0000000f);
            final var g = pal32L1(level2, 0x00000088, 0x0000004c, 0x0000002e, 0x0000001f);
            final var f0 = l[0] ^ k[0];
            final var f1 = l[1] ^ k[1];
            final var f2 = l[2] ^ k[2];
            final var f3 = l[3] ^ k[3];
            return mapOf(
                    "F0", f0 ? Value.TRUE : Value.FALSE,
                    "F1", f1 ? Value.TRUE : Value.FALSE,
                    "F2", f2 ? Value.TRUE : Value.FALSE,
                    "F3", f3 ? Value.TRUE : Value.FALSE,
                    "Gn", g ? Value.TRUE : Value.FALSE,
                    "Pn", p ? Value.TRUE : Value.FALSE);
        };
        return define("74381", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static boolean pal32L1(boolean[] inputs, int... products) {
        var or = false;
        for (var i = 0; i < products.length && !or; i++) {
            final var product = products[i];
            var and = true;
            for (var bit = 0; bit < 32 && and; bit++) {
                if ((product & (1 << bit)) != 0) {
                    and = inputs[bit];
                }
            }
            or = and;
        }
        return !or;
    }

    // ---------------------------------------------------------------------------------------------
    // 74390 / 74393 / 74594 / 74595 / 74670 / 744017 / 744060 / 744094

    private static Definition create74390(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {3, 5, 6, 7, 9, 10, 11, 13}, null,
                new String[] {
                    "1CP0", "1MR", "1Q0", "1CP1", "1Q1", "1Q2", "1Q3",
                    "2Q3", "2Q2", "2Q1", "2CP1", "2Q0", "2MR", "2CP0"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[][] words = new Value[][] {
                {initial, initial, initial, initial},
                {initial, initial, initial, initial}
            };
            final Value[] clkPrev = new Value[] {Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE};
        };
        final var cp0Names = new String[] {"1CP0", "2CP0"};
        final var cp1Names = new String[] {"1CP1", "2CP1"};
        final var mrNames = new String[] {"1MR", "2MR"};
        final var qNames = new String[][] {
            {"1Q0", "1Q1", "1Q2", "1Q3"},
            {"2Q0", "2Q1", "2Q2", "2Q3"}
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            for (var half = 0; half < 2; half++) {
                final var cp0 = in(inputs, cp0Names[half]);
                final var cp1 = in(inputs, cp1Names[half]);
                final var div2 = falling(state.clkPrev[half * 2], cp0);
                final var div5 = falling(state.clkPrev[half * 2 + 1], cp1);
                state.clkPrev[half * 2] = cp0;
                state.clkPrev[half * 2 + 1] = cp1;
                final var bits = state.words[half];
                if (in(inputs, mrNames[half]) == Value.TRUE) {
                    Arrays.fill(bits, Value.FALSE);
                } else {
                    if (div2) {
                        bits[0] = complement(bits[0]);
                    }
                    if (div5) {
                        advanceDivideByFive(bits);
                    }
                }
            }
            final var result = outputs();
            for (var half = 0; half < 2; half++) {
                for (var bit = 0; bit < 4; bit++) {
                    result.put(qNames[half][bit], state.words[half][bit]);
                }
            }
            return result;
        };
        return define("74390", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static void advanceDivideByFive(Value[] bits) {
        final var q1 = bits[1];
        final var q2 = bits[2];
        final var q3 = bits[3];
        if (q1 == Value.ERROR || q2 == Value.ERROR || q3 == Value.ERROR) {
            setDivideByFive(bits, Value.ERROR);
            return;
        }
        if (!q1.isFullyDefined() || !q2.isFullyDefined() || !q3.isFullyDefined()) {
            setDivideByFive(bits, Value.UNKNOWN);
            return;
        }
        final var nextQ1 = jkGate(q1, q3 == Value.FALSE, true);
        final var nextQ3 = jkGate(q3, q1 == Value.TRUE && q2 == Value.TRUE, true);
        final var nextQ2 = q1 == Value.TRUE ? complement(q2) : q2;
        bits[1] = nextQ1;
        bits[2] = nextQ2;
        bits[3] = nextQ3;
    }

    private static Value jkGate(Value q, boolean j, boolean k) {
        if (j && k) {
            return complement(q);
        }
        if (j) {
            return Value.TRUE;
        }
        if (k) {
            return Value.FALSE;
        }
        return q;
    }

    private static void setDivideByFive(Value[] bits, Value value) {
        bits[1] = value;
        bits[2] = value;
        bits[3] = value;
    }

    private static Definition create74393(String id, Map<String, String> attrs) {
        final var ports = pinout(14, 60, 14, 7, new int[] {3, 4, 5, 6, 8, 9, 10, 11}, null,
                new String[] {
                    "1CP", "1MR", "1Q0", "1Q1", "1Q2", "1Q3",
                    "2Q3", "2Q2", "2Q1", "2Q0", "2MR", "2CP"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            final Value[] words = new Value[] {initial, initial};
            final Value[] clkPrev = new Value[] {Value.FALSE, Value.FALSE};
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cp1 = in(inputs, "1CP");
            final var cp2 = in(inputs, "2CP");
            final var trig1 = falling(state.clkPrev[0], cp1);
            final var trig2 = falling(state.clkPrev[1], cp2);
            state.clkPrev[0] = cp1;
            state.clkPrev[1] = cp2;
            final var reset1 = in(inputs, "1MR") == Value.TRUE;
            final var reset2 = in(inputs, "2MR") == Value.TRUE;
            if (reset1) {
                state.words[0] = Value.known(4, 0L);
            } else if (trig1) {
                state.words[0] = next393(state.words[0]);
            }
            if (reset2) {
                state.words[1] = Value.known(4, 0L);
            } else if (trig2) {
                state.words[1] = next393(state.words[1]);
            }
            final var w1 = state.words[0];
            final var w2 = state.words[1];
            return mapOf(
                    "1Q0", bitValue(w1.get(0)), "1Q1", bitValue(w1.get(1)),
                    "1Q2", bitValue(w1.get(2)), "1Q3", bitValue(w1.get(3)),
                    "2Q3", bitValue(w2.get(3)), "2Q2", bitValue(w2.get(2)),
                    "2Q1", bitValue(w2.get(1)), "2Q0", bitValue(w2.get(0)));
        };
        return define("74393", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Value next393(Value current) {
        if (containsSignal(current, Value.Signal.ERROR)) {
            return Value.error(4);
        }
        if (!current.isFullyDefined()) {
            return Value.unknown(4);
        }
        return Value.known(4, (toLongValue(current) + 1) & 15L);
    }

    private static Definition create74594(String id, Map<String, String> attrs,
            boolean threeState) {
        final var ports = pinout(16, 60, 16, 8,
                new int[] {1, 2, 3, 4, 5, 6, 7, 9, 15}, null,
                new String[] {
                    "QB", "QC", "QD", "QE", "QF", "QG", "QH", "QHP", "nSRCLR",
                    "SRCLK", "RCLK", threeState ? "nOE" : "nRCLR", "SER", "QA"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] shift = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            final Value[] storage = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value srclkPrev = Value.FALSE;
            Value rclkPrev = Value.FALSE;
        };
        final var storageNames = new String[] {
            "QA", "QB", "QC", "QD", "QE", "QF", "QG", "QH"
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var srclk = in(inputs, "SRCLK");
            final var rclk = in(inputs, "RCLK");
            final var shiftEdge = rising(state.srclkPrev, srclk);
            final var storeEdge = rising(state.rclkPrev, rclk);
            state.srclkPrev = srclk;
            state.rclkPrev = rclk;
            final var shiftCleared = in(inputs, "nSRCLR") == Value.FALSE;
            final var beforeShift = copy(state.shift);
            if (shiftCleared) {
                Arrays.fill(state.shift, Value.FALSE);
            } else if (shiftEdge) {
                shiftUp(state.shift, in(inputs, "SER"));
            }
            if (threeState) {
                if (storeEdge) {
                    final var source = shiftEdge && !shiftCleared ? beforeShift : copy(state.shift);
                    System.arraycopy(source, 0, state.storage, 0, 8);
                }
            } else {
                final var storeCleared = in(inputs, "nRCLR") == Value.FALSE;
                if (storeCleared) {
                    Arrays.fill(state.storage, Value.FALSE);
                } else if (storeEdge) {
                    final var source = shiftEdge && !shiftCleared ? beforeShift : copy(state.shift);
                    System.arraycopy(source, 0, state.storage, 0, 8);
                }
            }
            final var result = outputs();
            final var enabled = !threeState || in(inputs, "nOE") == Value.FALSE;
            for (var i = 0; i < 8; i++) {
                result.put(storageNames[i],
                        enabled ? state.storage[i] : Value.UNKNOWN);
            }
            result.put("QHP", state.shift[7]);
            return result;
        };
        final var aliases = new HashMap<String, String>();
        aliases.put("QH'", "QHP");
        aliases.put("QHp", "QHP");
        aliases.put("SRCLR", "nSRCLR");
        aliases.put("RCLR", "nRCLR");
        aliases.put("OE", "nOE");
        return define(threeState ? "74595" : "74594", id, ports, evaluator,
                attrs, aliases, state);
    }

    private static Definition create74670(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8, new int[] {6, 7, 9, 10}, null,
                new String[] {
                    "D2", "D3", "D4", "RA1", "RA0", "Q4", "Q3", "Q2", "Q1",
                    "nOE", "nWE", "WA1", "WA0", "D1"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            final Value[] words = new Value[] {initial, initial, initial, initial};
            final Value[] wePrev = new Value[] {Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE};
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var wa1 = in(inputs, "WA1") == Value.TRUE;
            final var wa0 = in(inputs, "WA0") == Value.TRUE;
            final var writeAddress = (wa1 ? 2 : 0) + (wa0 ? 1 : 0);
            final var nwe = in(inputs, "nWE");
            final var writeTriggered = nwe == Value.FALSE;
            state.wePrev[writeAddress] = nwe;
            if (writeTriggered) {
                final var d1 = in(inputs, "D1");
                final var d2 = in(inputs, "D2");
                final var d3 = in(inputs, "D3");
                final var d4 = in(inputs, "D4");
                state.words[writeAddress] = wordFromBits(new Value[] {d1, d2, d3, d4});
            }
            final var ra1 = in(inputs, "RA1") == Value.TRUE;
            final var ra0 = in(inputs, "RA0") == Value.TRUE;
            final var readAddress = (ra1 ? 2 : 0) + (ra0 ? 1 : 0);
            final var readEnabled = in(inputs, "nOE") == Value.FALSE;
            final var readData = state.words[readAddress];
            return mapOf(
                    "Q1", readEnabled ? bitValue(readData.get(0)) : Value.UNKNOWN,
                    "Q2", readEnabled ? bitValue(readData.get(1)) : Value.UNKNOWN,
                    "Q3", readEnabled ? bitValue(readData.get(2)) : Value.UNKNOWN,
                    "Q4", readEnabled ? bitValue(readData.get(3)) : Value.UNKNOWN);
        };
        return define("74670", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Definition create744017(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8,
                new int[] {1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12}, null,
                new String[] {
                    "Q5", "Q1", "Q0", "Q2", "Q6", "Q7", "Q3", "Q8", "Q4", "Q9",
                    "Q5_9", "CP1", "CP0", "MR"
                },
                null, showPower(attrs));
        final var initial = initialWord(attrs, 4);
        final var state = new Object() {
            Value value = initial;
            Value cp0Prev = Value.FALSE;
            Value cp1Prev = Value.FALSE;
        };
        final var decodedNames = new String[] {
            "Q0", "Q1", "Q2", "Q3", "Q4", "Q5", "Q6", "Q7", "Q8", "Q9"
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cp0 = in(inputs, "CP0");
            final var cp1 = in(inputs, "CP1");
            final var cp0Rising = rising(state.cp0Prev, cp0);
            final var cp1Falling = falling(state.cp1Prev, cp1);
            state.cp0Prev = cp0;
            state.cp1Prev = cp1;
            if (in(inputs, "MR") == Value.TRUE) {
                state.value = Value.known(4, 0L);
            } else if (cp0Rising && cp1 == Value.FALSE) {
                state.value = next4017(state.value);
            } else if (cp1Falling && cp0 == Value.TRUE) {
                state.value = next4017(state.value);
            }
            final var result = outputs();
            final var count = state.value;
            if (containsSignal(count, Value.Signal.ERROR) || !count.isFullyDefined()
                    || toLongValue(count) > 9) {
                final var bad = containsSignal(count, Value.Signal.ERROR)
                        ? Value.ERROR : Value.UNKNOWN;
                for (final var name : decodedNames) {
                    result.put(name, bad);
                }
                result.put("Q5_9", bad);
                return result;
            }
            final var step = (int) toLongValue(count);
            for (var i = 0; i < decodedNames.length; i++) {
                result.put(decodedNames[i], i == step ? Value.TRUE : Value.FALSE);
            }
            result.put("Q5_9", step < 5 ? Value.TRUE : Value.FALSE);
            return result;
        };
        final var aliases = Map.of("Q5-9", "Q5_9");
        return define("744017", id, ports, evaluator, attrs, aliases, state);
    }

    private static Value next4017(Value current) {
        if (containsSignal(current, Value.Signal.ERROR)) {
            return Value.error(4);
        }
        if (!current.isFullyDefined()) {
            return Value.unknown(4);
        }
        final var count = toLongValue(current);
        if (count > 9) {
            return Value.unknown(4);
        }
        return Value.known(4, (count + 1) % 10);
    }

    private static Definition create744060(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8,
                new int[] {1, 2, 3, 4, 5, 6, 7, 13, 14, 15}, null,
                new String[] {
                    "Q12", "Q13", "Q14", "Q6", "Q5", "Q7", "Q4", "RS", "MR",
                    "Q9", "Q8", "Q10"
                },
                new int[] {9, 10}, showPower(attrs));
        final var initial = initialWord(attrs, 14);
        final var state = new Object() {
            Value value = initial;
            Value rsPrev = Value.FALSE;
        };
        final var outputNames = new String[] {
            "Q12", "Q13", "Q14", "Q6", "Q5", "Q7", "Q4", "Q9", "Q8", "Q10"
        };
        final var stageBits = new int[] {11, 12, 13, 5, 4, 6, 3, 8, 7, 9};
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var rs = in(inputs, "RS");
            final var clocked = falling(state.rsPrev, rs);
            state.rsPrev = rs;
            if (in(inputs, "MR") == Value.TRUE) {
                state.value = Value.known(14, 0L);
            } else if (clocked) {
                state.value = next4060(state.value);
            }
            final var result = outputs();
            for (var i = 0; i < outputNames.length; i++) {
                result.put(outputNames[i], bitValue(state.value.get(stageBits[i])));
            }
            return result;
        };
        return define("744060", id, ports, evaluator, attrs, Map.of(), state);
    }

    private static Value next4060(Value current) {
        if (containsSignal(current, Value.Signal.ERROR)) {
            return Value.error(14);
        }
        if (!current.isFullyDefined()) {
            return Value.unknown(14);
        }
        return Value.known(14, (toLongValue(current) + 1) & 0x3FFFL);
    }

    private static Definition create744094(String id, Map<String, String> attrs) {
        final var ports = pinout(16, 60, 16, 8,
                new int[] {4, 5, 6, 7, 9, 10, 11, 12, 13, 14}, null,
                new String[] {
                    "STR", "D", "CP", "QP0", "QP1", "QP2", "QP3",
                    "QS1", "QS2", "QP7", "QP6", "QP5", "QP4", "OE"
                },
                null, showPower(attrs));
        final var initial = initialBit(attrs);
        final var state = new Object() {
            final Value[] shift = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            final Value[] storage = new Value[] {
                initial, initial, initial, initial, initial, initial, initial, initial
            };
            Value qs2 = initial;
            Value lastCp = Value.FALSE;
        };
        final var parallelNames = new String[] {
            "QP0", "QP1", "QP2", "QP3", "QP4", "QP5", "QP6", "QP7"
        };
        final var evaluator = (ComponentNode.Evaluator) inputs -> {
            final var cp = in(inputs, "CP");
            final var risingEdge = state.lastCp == Value.FALSE && cp == Value.TRUE;
            final var fallingEdge = state.lastCp == Value.TRUE && cp == Value.FALSE;
            state.lastCp = cp;
            if (risingEdge) {
                shiftUp(state.shift, in(inputs, "D"));
            }
            if (fallingEdge) {
                state.qs2 = state.shift[7];
            }
            if (in(inputs, "STR") == Value.TRUE) {
                System.arraycopy(state.shift, 0, state.storage, 0, 8);
            }
            final var enabled = in(inputs, "OE") == Value.TRUE;
            final var result = outputs();
            for (var i = 0; i < 8; i++) {
                result.put(parallelNames[i], enabled ? state.storage[i] : Value.UNKNOWN);
            }
            result.put("QS1", state.shift[7]);
            result.put("QS2", state.qs2);
            return result;
        };
        return define("744094", id, ports, evaluator, attrs, Map.of(), state);
    }
}
