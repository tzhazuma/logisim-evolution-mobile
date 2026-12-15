package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;

/**
 * Combinational 74-series TTL devices following upstream {@code com.cburch.logisim.std.ttl}.
 *
 * <p>Ports are ordered by physical pin number with GND, VCC and upstream unused pins omitted,
 * matching {@code AbstractTtlGate} port indices. When the upstream {@code VccGndPorts} attribute
 * is enabled, {@code GND} and {@code VCC} input ports are appended at the end. All ports are
 * one bit wide. Tri-state high impedance and open-collector release are represented by
 * {@link Value#UNKNOWN}; an invalid explicit power supply forces outputs to {@link Value#UNKNOWN}.
 *
 * <p>Bidirectional pins ({@code INOUT}) appear in both the node's input and output lists under
 * the same name, matching {@link ComponentNode}'s rule that a name may occur once in each list.
 */
public final class TtlCombinationalComponents {

    public enum Direction {
        INPUT,
        OUTPUT,
        INOUT
    }

    public record Port(String name, Direction direction, int width, int dx, int dy) {
        public Port {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            Objects.requireNonNull(direction, "direction must not be null");
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "port width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
            }
        }

        public boolean input() {
            return direction != Direction.OUTPUT;
        }

        public boolean output() {
            return direction != Direction.INPUT;
        }
    }

    public record Definition(ComponentNode node, List<Port> ports) {
        public Definition {
            Objects.requireNonNull(node, "node must not be null");
            Objects.requireNonNull(ports, "ports must not be null");
            ports = List.copyOf(ports);
            final var inputNames = new ArrayList<String>();
            final var outputNames = new ArrayList<String>();
            for (final var port : ports) {
                if (port.direction() == Direction.INPUT || port.direction() == Direction.INOUT) {
                    inputNames.add(port.name());
                }
                if (port.direction() == Direction.OUTPUT || port.direction() == Direction.INOUT) {
                    outputNames.add(port.name());
                }
            }
            if (!inputNames.equals(node.inputs()) || !outputNames.equals(node.outputs())) {
                throw new IllegalArgumentException(
                        "ports do not match node inputs/outputs: " + ports);
            }
        }
    }

    private record Pin(int pin, String name, Direction direction) {
    }

    private record GateGroup(String out, GateOp op, boolean openCollector, String... inputs) {
    }

    private enum GateOp {
        AND,
        NAND,
        OR,
        NOR,
        XOR,
        XNOR,
        NOT,
        BUFFER
    }

    private TtlCombinationalComponents() {
    }

    public static Definition create(String componentName, String id) {
        return create(componentName, id, null);
    }

    /**
     * Creates a combinational TTL definition.
     *
     * @param componentName device name such as {@code "7400"}, optionally prefixed with
     *     {@code "TTL"} or {@code "Ttl"}
     * @param id stable component id
     * @param attributes optional attributes; {@code VccGndPorts} adds explicit power pins
     * @throws IllegalArgumentException for an unknown device or missing id/name
     */
    public static Definition create(String componentName, String id, Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        var name = componentName.trim();
        final var lower = name.toLowerCase(Locale.ROOT);
        if (lower.startsWith("ttl")) {
            name = name.substring(3).trim();
        }
        if (name.toLowerCase(Locale.ROOT).startsWith("74ls")) {
            name = "74" + name.substring(4);
        }
        final var vccGnd = vccGnd(attributes);
        return switch (name) {
            case "7400", "74LS00" -> quad2Gate(id, name, GateOp.NAND, false, vccGnd);
            case "7402" -> quad2Nor7402(id, vccGnd);
            case "7404" -> hexGate(id, name, GateOp.NOT, false, vccGnd);
            case "7405" -> hexGate(id, name, GateOp.NOT, true, vccGnd);
            case "7408" -> quad2Gate(id, name, GateOp.AND, false, vccGnd);
            case "7410" -> triple3Gate(id, name, GateOp.NAND, vccGnd);
            case "7411" -> triple3Gate(id, name, GateOp.AND, vccGnd);
            case "7413", "7418", "7420" -> dual4Gate(id, name, GateOp.NAND, vccGnd);
            case "7414" -> hexGate(id, name, GateOp.NOT, false, vccGnd);
            case "7419" -> hexGate(id, name, GateOp.NOT, false, vccGnd);
            case "7421" -> dual4Gate(id, name, GateOp.AND, vccGnd);
            case "7424" -> quad2Gate(id, name, GateOp.NAND, false, vccGnd);
            case "7427" -> triple3Gate(id, name, GateOp.NOR, vccGnd);
            case "7430" -> ttl7430(id, vccGnd);
            case "7432" -> quad2Gate(id, name, GateOp.OR, false, vccGnd);
            case "7434" -> hexGate(id, name, GateOp.BUFFER, false, vccGnd);
            case "7436" -> quad2Gate(id, name, GateOp.NOR, false, vccGnd);
            case "7438" -> quad2Gate(id, name, GateOp.NAND, true, vccGnd);
            case "7442" -> bcdDecoder(id, name, BcdMode.BCD, vccGnd);
            case "7443" -> bcdDecoder(id, name, BcdMode.EXCESS3, vccGnd);
            case "7444" -> bcdDecoder(id, name, BcdMode.GRAY, vccGnd);
            case "7447" -> ttl7447(id, vccGnd);
            case "7451" -> ttl7451(id, vccGnd);
            case "7454" -> ttl7454(id, vccGnd);
            case "7458" -> ttl7458(id, vccGnd);
            case "7464" -> ttl7464(id, vccGnd);
            case "7485" -> ttl7485(id, vccGnd);
            case "7486" -> quad2Gate(id, name, GateOp.XOR, false, vccGnd);
            case "7487" -> ttl7487(id, vccGnd);
            case "74132" -> quad2Gate(id, name, GateOp.NAND, false, vccGnd);
            case "74138" -> ttl74138(id, vccGnd);
            case "74139" -> ttl74139(id, vccGnd);
            case "74148" -> ttl74148(id, vccGnd);
            case "74151" -> ttl74151(id, vccGnd);
            case "74153" -> ttl74153(id, vccGnd);
            case "74157" -> ttl74157(id, name, false, vccGnd);
            case "74158" -> ttl74157(id, name, true, vccGnd);
            case "74181" -> ttl74181(id, vccGnd);
            case "74182" -> ttl74182(id, vccGnd);
            case "74240" -> octalBuffer(id, name, true, true, true, vccGnd);
            case "74241" -> octalBuffer(id, name, false, true, false, vccGnd);
            case "74244" -> octalBuffer(id, name, false, true, true, vccGnd);
            case "74245" -> transceiver(id, name, false, vccGnd);
            case "74257" -> ttl74257(id, vccGnd);
            case "74266" -> quad2XnorOpenCollector(id, name, vccGnd);
            case "74283" -> ttl74283(id, vccGnd);
            case "74365" -> ttl74365(id, vccGnd);
            case "74541" -> ttl74541(id, vccGnd);
            case "74640" -> transceiver(id, name, true, vccGnd);
            case "74688" -> ttl74688(id, vccGnd);
            case "744075" -> ttl744075(id, vccGnd);
            case "747266" -> quad2Gate(id, name, GateOp.XNOR, false, vccGnd);
            default -> throw new IllegalArgumentException(
                    "Unsupported combinational TTL component: '" + componentName + "'");
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Common builders

    private static boolean vccGnd(Map<String, ?> attributes) {
        if (attributes == null) {
            return false;
        }
        for (final var entry : attributes.entrySet()) {
            if (entry.getKey() == null) {
                continue;
            }
            final var key = entry.getKey().trim().toLowerCase(Locale.ROOT);
            if (key.equals("vccgndports") || key.equals("vccgnd") || key.equals("vcc_gnd_ports")) {
                final var value = entry.getValue();
                if (value == null) {
                    return false;
                }
                final var v = String.valueOf(value).trim().toLowerCase(Locale.ROOT);
                return v.equals("true") || v.equals("1") || v.equals("yes");
            }
        }
        return false;
    }

    private static Pin p(int pin, String name, Direction direction) {
        return new Pin(pin, name, direction);
    }

    private static Pin in(int pin, String name) {
        return new Pin(pin, name, Direction.INPUT);
    }

    private static Pin out(int pin, String name) {
        return new Pin(pin, name, Direction.OUTPUT);
    }

    private static Pin io(int pin, String name) {
        return new Pin(pin, name, Direction.INOUT);
    }

    private static Definition build(String id, int pinCount, int height, int gndPin, int vccPin,
            List<Pin> chipsPins, boolean vccGnd, ComponentNode.Evaluator evaluator) {
        final var allPins = new ArrayList<Pin>(chipsPins);
        final var sorted = new ArrayList<Pin>(chipsPins);
        sorted.sort((a, b) -> Integer.compare(a.pin(), b.pin()));
        allPins.clear();
        allPins.addAll(sorted);
        if (vccGnd) {
            allPins.add(in(gndPin, "GND"));
            allPins.add(in(vccPin, "VCC"));
        }
        final var width = pinCount * 10;
        final var ports = new ArrayList<Port>(allPins.size());
        final var inputNames = new ArrayList<String>();
        final var outputNames = new ArrayList<String>();
        for (final var pin : allPins) {
            final var i = pin.pin() - 1;
            final int dx;
            final int dy;
            if (i < pinCount / 2) {
                dx = i * 20 + 10;
                dy = height - 30;
            } else {
                dx = width - (i - pinCount / 2) * 20 - 10;
                dy = -30;
            }
            ports.add(new Port(pin.name(), pin.direction(), 1, dx, dy));
            if (pin.direction() == Direction.INPUT || pin.direction() == Direction.INOUT) {
                inputNames.add(pin.name());
            }
            if (pin.direction() == Direction.OUTPUT || pin.direction() == Direction.INOUT) {
                outputNames.add(pin.name());
            }
        }
        ComponentNode.Evaluator wrapped = evaluator;
        if (vccGnd) {
            final var outs = List.copyOf(outputNames);
            wrapped = inputs -> {
                if (inputs.get("GND") != Value.FALSE || inputs.get("VCC") != Value.TRUE) {
                    final var map = new LinkedHashMap<String, Value>();
                    for (final var name : outs) {
                        map.put(name, Value.UNKNOWN);
                    }
                    return map;
                }
                return evaluator.evaluate(inputs);
            };
        }
        final var node = new ComponentNode(id, inputNames, outputNames, wrapped);
        return new Definition(node, ports);
    }

    private static Value v(Map<String, Value> inputs, String name) {
        final var value = inputs.get(name);
        if (value == null || value.width() != 1) {
            return Value.UNKNOWN;
        }
        return value;
    }

    private static Value bit(boolean b) {
        return b ? Value.TRUE : Value.FALSE;
    }

    private static Value not(Value value) {
        return value.width() == 1 ? value.not() : Value.ERROR;
    }

    private static Value foldAnd(Value... values) {
        var result = Value.TRUE;
        for (final var value : values) {
            result = result.and(value);
        }
        return result;
    }

    private static Value foldOr(Value... values) {
        var result = Value.FALSE;
        for (final var value : values) {
            result = result.or(value);
        }
        return result;
    }

    private static Value foldXor(Value... values) {
        var result = Value.FALSE;
        for (final var value : values) {
            result = result.xor(value);
        }
        return result;
    }

    private static Value openCollector(Value logical) {
        if (logical == Value.TRUE) {
            return Value.UNKNOWN;
        }
        if (logical == Value.FALSE) {
            return Value.FALSE;
        }
        return Value.ERROR;
    }

    private static ComponentNode.Evaluator gateEvaluator(List<GateGroup> groups) {
        return inputs -> {
            final var outputs = new LinkedHashMap<String, Value>();
            for (final var group : groups) {
                final var values = new Value[group.inputs().length];
                for (var i = 0; i < group.inputs().length; i++) {
                    values[i] = v(inputs, group.inputs()[i]);
                }
                final Value base = switch (group.op()) {
                    case AND, NAND -> foldAnd(values);
                    case OR, NOR -> foldOr(values);
                    case XOR, XNOR -> foldXor(values);
                    case NOT, BUFFER -> values.length == 1 ? values[0] : Value.ERROR;
                };
                final Value result = switch (group.op()) {
                    case AND, OR, XOR, BUFFER -> base;
                    case NAND, NOR, XNOR -> base.width() == 1 ? base.not() : Value.ERROR;
                    case NOT -> base.width() == 1 ? base.not() : Value.ERROR;
                };
                outputs.put(group.out(), group.openCollector() ? openCollector(result) : result);
            }
            return outputs;
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Simple gates

    private static List<Pin> quad2APins() {
        return List.of(
                in(1, "1A"), in(2, "1B"), out(3, "1Y"),
                in(4, "2A"), in(5, "2B"), out(6, "2Y"),
                out(8, "3Y"), in(9, "3A"), in(10, "3B"),
                out(11, "4Y"), in(12, "4A"), in(13, "4B"));
    }

    private static Definition quad2Gate(String id, String name, GateOp op, boolean oc,
            boolean vccGnd) {
        final var groups = List.of(
                new GateGroup("1Y", op, oc, "1A", "1B"),
                new GateGroup("2Y", op, oc, "2A", "2B"),
                new GateGroup("3Y", op, oc, "3A", "3B"),
                new GateGroup("4Y", op, oc, "4A", "4B"));
        return build(id, 14, 60, 7, 14, quad2APins(), vccGnd, gateEvaluator(groups));
    }

    private static Definition quad2XnorOpenCollector(String id, String name, boolean vccGnd) {
        final var pins = List.of(
                in(1, "1A"), in(2, "1B"), out(3, "1Y"), out(4, "2Y"),
                in(5, "2A"), in(6, "2B"), in(8, "3A"), in(9, "3B"),
                out(10, "3Y"), out(11, "4Y"), in(12, "4A"), in(13, "4B"));
        final var groups = List.of(
                new GateGroup("1Y", GateOp.XNOR, true, "1A", "1B"),
                new GateGroup("2Y", GateOp.XNOR, true, "2A", "2B"),
                new GateGroup("3Y", GateOp.XNOR, true, "3A", "3B"),
                new GateGroup("4Y", GateOp.XNOR, true, "4A", "4B"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition quad2Nor7402(String id, boolean vccGnd) {
        final var pins = List.of(
                out(1, "1Y"), in(2, "1A"), in(3, "1B"),
                out(4, "2Y"), in(5, "2A"), in(6, "2B"),
                in(8, "3A"), in(9, "3B"), out(10, "3Y"),
                in(11, "4A"), in(12, "4B"), out(13, "4Y"));
        final var groups = List.of(
                new GateGroup("1Y", GateOp.NOR, false, "1A", "1B"),
                new GateGroup("2Y", GateOp.NOR, false, "2A", "2B"),
                new GateGroup("3Y", GateOp.NOR, false, "3A", "3B"),
                new GateGroup("4Y", GateOp.NOR, false, "4A", "4B"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition hexGate(String id, String name, GateOp op, boolean oc,
            boolean vccGnd) {
        final var pins = List.of(
                in(1, "1A"), out(2, "1Y"), in(3, "2A"), out(4, "2Y"),
                in(5, "3A"), out(6, "3Y"), out(8, "4Y"), in(9, "4A"),
                out(10, "5Y"), in(11, "5A"), out(12, "6Y"), in(13, "6A"));
        final var groups = List.of(
                new GateGroup("1Y", op, oc, "1A"),
                new GateGroup("2Y", op, oc, "2A"),
                new GateGroup("3Y", op, oc, "3A"),
                new GateGroup("4Y", op, oc, "4A"),
                new GateGroup("5Y", op, oc, "5A"),
                new GateGroup("6Y", op, oc, "6A"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition triple3Gate(String id, String name, GateOp op, boolean vccGnd) {
        final var pins = List.of(
                in(1, "1A"), in(2, "1B"), in(3, "2A"), in(4, "2B"), in(5, "2C"),
                out(6, "2Y"), out(8, "3Y"), in(9, "3A"), in(10, "3B"), in(11, "3C"),
                out(12, "1Y"), in(13, "1C"));
        final var groups = List.of(
                new GateGroup("1Y", op, false, "1A", "1B", "1C"),
                new GateGroup("2Y", op, false, "2A", "2B", "2C"),
                new GateGroup("3Y", op, false, "3A", "3B", "3C"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition dual4Gate(String id, String name, GateOp op, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A0"), in(2, "B0"), in(4, "C0"), in(5, "D0"), out(6, "Y0"),
                out(8, "Y1"), in(9, "D1"), in(10, "C1"), in(12, "B1"), in(13, "A1"));
        final var groups = List.of(
                new GateGroup("Y0", op, false, "A0", "B0", "C0", "D0"),
                new GateGroup("Y1", op, false, "A1", "B1", "C1", "D1"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition ttl7430(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A"), in(2, "B"), in(3, "C"), in(4, "D"), in(5, "E"), in(6, "F"),
                out(8, "Y"), in(11, "G"), in(12, "H"));
        final var groups = List.of(
                new GateGroup("Y", GateOp.NAND, false, "A", "B", "C", "D", "E", "F", "G", "H"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    private static Definition ttl744075(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "2A"), in(2, "2B"), in(3, "1A"), in(4, "1B"), in(5, "1C"),
                out(6, "1Y"), in(8, "2C"), out(9, "2Y"), out(10, "3Y"),
                in(11, "3A"), in(12, "3B"), in(13, "3C"));
        final var groups = List.of(
                new GateGroup("1Y", GateOp.OR, false, "1A", "1B", "1C"),
                new GateGroup("2Y", GateOp.OR, false, "2A", "2B", "2C"),
                new GateGroup("3Y", GateOp.OR, false, "3A", "3B", "3C"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, gateEvaluator(groups));
    }

    // ---------------------------------------------------------------------------------------------
    // AND-OR-INVERT style gates

    private static Definition ttl7451(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A1"), in(2, "A2"), in(3, "B2"), in(4, "C2"), in(5, "D2"),
                out(6, "Y2"), out(8, "Y1"), in(9, "C1"), in(10, "D1"), in(13, "B1"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, inputs -> {
            final var y2 = not(foldOr(
                    foldAnd(v(inputs, "A2"), v(inputs, "B2")),
                    foldAnd(v(inputs, "C2"), v(inputs, "D2"))));
            final var y1 = not(foldOr(
                    foldAnd(v(inputs, "A1"), v(inputs, "B1")),
                    foldAnd(v(inputs, "C1"), v(inputs, "D1"))));
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("Y2", y2);
            outMap.put("Y1", y1);
            return outMap;
        });
    }

    private static Definition ttl7454(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A"), in(2, "C"), in(3, "D"), in(4, "E"), in(5, "F"),
                out(8, "Y"), in(9, "G"), in(10, "H"), in(13, "B"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, inputs -> {
            final var y = not(foldOr(
                    foldAnd(v(inputs, "A"), v(inputs, "B")),
                    foldAnd(v(inputs, "C"), v(inputs, "D")),
                    foldAnd(v(inputs, "E"), v(inputs, "F")),
                    foldAnd(v(inputs, "G"), v(inputs, "H"))));
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("Y", y);
            return outMap;
        });
    }

    private static Definition ttl7458(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A0"), in(2, "A1"), in(3, "B1"), in(4, "C1"), in(5, "D1"),
                out(6, "Y1"), out(8, "Y0"), in(9, "D0"), in(10, "E0"), in(11, "F0"),
                in(12, "B0"), in(13, "C0"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, inputs -> {
            final var y1 = foldOr(
                    foldAnd(v(inputs, "A1"), v(inputs, "B1")),
                    foldAnd(v(inputs, "C1"), v(inputs, "D1")));
            final var y0 = foldOr(
                    foldAnd(v(inputs, "A0"), v(inputs, "B0"), v(inputs, "C0")),
                    foldAnd(v(inputs, "D0"), v(inputs, "E0"), v(inputs, "F0")));
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("Y1", y1);
            outMap.put("Y0", y0);
            return outMap;
        });
    }

    private static Definition ttl7464(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A"), in(2, "E"), in(3, "F"), in(4, "G"), in(5, "H"), in(6, "I"),
                out(8, "Y"), in(9, "J"), in(10, "K"), in(11, "B"), in(12, "C"), in(13, "D"));
        return build(id, 14, 70, 7, 14, pins, vccGnd, inputs -> {
            final var y = not(foldOr(
                    foldAnd(v(inputs, "E"), v(inputs, "F")),
                    foldAnd(v(inputs, "G"), v(inputs, "H"), v(inputs, "I")),
                    foldAnd(v(inputs, "J"), v(inputs, "K")),
                    foldAnd(v(inputs, "A"), v(inputs, "B"), v(inputs, "C"), v(inputs, "D"))));
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("Y", y);
            return outMap;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Decoders, comparators, adders

    private enum BcdMode {
        BCD,
        EXCESS3,
        GRAY
    }

    private static Definition bcdDecoder(String id, String name, BcdMode mode, boolean vccGnd) {
        final var pins = new ArrayList<Pin>();
        final var names = List.of("O0", "O1", "O2", "O3", "O4", "O5", "O6", "O7", "O8", "O9");
        final var outputPins = List.of(1, 2, 3, 4, 5, 6, 7, 9, 10, 11);
        for (var i = 0; i < outputPins.size(); i++) {
            pins.add(out(outputPins.get(i), names.get(i)));
        }
        pins.add(in(12, "D"));
        pins.add(in(13, "C"));
        pins.add(in(14, "B"));
        pins.add(in(15, "A"));
        final int[] grayTargets = {2, 6, 7, 5, 4, 12, 13, 15, 14, 10};
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            int decode = 0;
            final var bitNames = new String[] {"A", "B", "C", "D"};
            for (var i = 0; i < 4; i++) {
                final var b = v(inputs, bitNames[i]);
                if (!b.isFullyDefined()) {
                    decode = -1;
                    break;
                }
                if (b == Value.TRUE) {
                    decode |= 1 << i;
                }
            }
            final var outMap = new LinkedHashMap<String, Value>();
            if (decode < 0) {
                for (final var n : names) {
                    outMap.put(n, Value.UNKNOWN);
                }
                return outMap;
            }
            if (mode == BcdMode.EXCESS3) {
                decode -= 3;
            }
            for (var i = 0; i < names.size(); i++) {
                final boolean selected;
                if (mode == BcdMode.GRAY) {
                    selected = decode == grayTargets[i];
                } else {
                    selected = decode == i;
                }
                outMap.put(names.get(i), selected ? Value.FALSE : Value.TRUE);
            }
            return outMap;
        });
    }

    private static Definition ttl7447(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "B"), in(2, "C"), in(3, "LT"), io(4, "BI/RBO"), in(5, "RBI"),
                in(6, "D"), in(7, "A"), out(9, "e"), out(10, "d"), out(11, "c"),
                out(12, "b"), out(13, "a"), out(14, "g"), out(15, "f"));
        final var table = new String[] {
                "FFFFFFT", "TFFTTTT", "FFTFFTF", "FFFFTTF",
                "TFFTTFF", "FTFFTFF", "TTFFFFF", "FFFTTTT",
                "FFFFFFF", "FFFTTFF", "TTTFFTF", "TTFFTTF",
                "TFTTTFF", "FTTFTFF", "TTTFFFF", "TTTTTTT"
        };
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var segNames = new String[] {"a", "b", "c", "d", "e", "f", "g"};
            int inputValue = 0;
            final var bitNames = new String[] {"A", "B", "C", "D"};
            for (var i = 0; i < 4; i++) {
                final var b = v(inputs, bitNames[i]);
                if (!b.isFullyDefined()) {
                    inputValue = -1;
                    break;
                }
                if (b == Value.TRUE) {
                    inputValue |= 1 << i;
                }
            }
            final var rbi = v(inputs, "RBI");
            final var lt = v(inputs, "LT");
            final var bi = v(inputs, "BI/RBO");
            final var blankZero = rbi == Value.FALSE && inputValue == 0;
            if (bi == Value.FALSE) {
                inputValue = 15;
            } else if (lt == Value.FALSE) {
                inputValue = 8;
            } else if (rbi == Value.FALSE && inputValue == 0) {
                inputValue = 15;
            }
            final var outMap = new LinkedHashMap<String, Value>();
            if (inputValue < 0) {
                for (final var seg : segNames) {
                    outMap.put(seg, Value.UNKNOWN);
                }
            } else {
                final var pattern = table[inputValue];
                for (var i = 0; i < segNames.length; i++) {
                    outMap.put(segNames[i], pattern.charAt(i) == 'F' ? Value.FALSE : Value.TRUE);
                }
            }
            outMap.put("BI/RBO",
                    blankZero && lt != Value.FALSE ? Value.FALSE : Value.UNKNOWN);
            return outMap;
        });
    }

    private static Definition ttl7485(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "B3"), in(2, "A<B"), in(3, "A=B"), in(4, "A>B"),
                out(5, "A>B"), out(6, "A=B"), out(7, "A<B"),
                in(9, "B0"), in(10, "A0"), in(11, "B1"), in(12, "A1"),
                in(13, "A2"), in(14, "B2"), in(15, "A3"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var a0 = v(inputs, "A0") == Value.TRUE ? 1 : 0;
            final var a1 = v(inputs, "A1") == Value.TRUE ? 2 : 0;
            final var a2 = v(inputs, "A2") == Value.TRUE ? 4 : 0;
            final var a3 = v(inputs, "A3") == Value.TRUE ? 8 : 0;
            final var b0 = v(inputs, "B0") == Value.TRUE ? 1 : 0;
            final var b1 = v(inputs, "B1") == Value.TRUE ? 2 : 0;
            final var b2 = v(inputs, "B2") == Value.TRUE ? 4 : 0;
            final var b3 = v(inputs, "B3") == Value.TRUE ? 8 : 0;
            final var a = a3 + a2 + a1 + a0;
            final var b = b3 + b2 + b1 + b0;
            final var outMap = new LinkedHashMap<String, Value>();
            if (a > b) {
                outMap.put("A>B", Value.TRUE);
                outMap.put("A=B", Value.FALSE);
                outMap.put("A<B", Value.FALSE);
            } else if (a < b) {
                outMap.put("A>B", Value.FALSE);
                outMap.put("A=B", Value.FALSE);
                outMap.put("A<B", Value.TRUE);
            } else {
                final var cascadeEq = v(inputs, "A=B");
                final var cascadeLt = v(inputs, "A<B");
                final var cascadeGt = v(inputs, "A>B");
                if (cascadeEq == Value.TRUE) {
                    outMap.put("A>B", Value.FALSE);
                    outMap.put("A=B", Value.TRUE);
                    outMap.put("A<B", Value.FALSE);
                } else if (cascadeLt == Value.TRUE && cascadeGt == Value.TRUE) {
                    outMap.put("A>B", Value.FALSE);
                    outMap.put("A=B", Value.FALSE);
                    outMap.put("A<B", Value.FALSE);
                } else if (cascadeLt == Value.TRUE) {
                    outMap.put("A>B", Value.FALSE);
                    outMap.put("A=B", Value.FALSE);
                    outMap.put("A<B", Value.TRUE);
                } else if (cascadeGt == Value.TRUE) {
                    outMap.put("A>B", Value.TRUE);
                    outMap.put("A=B", Value.FALSE);
                    outMap.put("A<B", Value.FALSE);
                } else {
                    outMap.put("A>B", Value.TRUE);
                    outMap.put("A=B", Value.FALSE);
                    outMap.put("A<B", Value.TRUE);
                }
            }
            return outMap;
        });
    }

    private static Definition ttl7487(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "C"), in(2, "A1"), out(3, "Y1"), in(5, "A2"), out(6, "Y2"),
                in(8, "B"), out(9, "Y3"), in(10, "A3"), out(12, "Y4"), in(13, "A4"));
        return build(id, 14, 60, 7, 14, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var b = v(inputs, "B");
            final var c = v(inputs, "C");
            if (b == Value.TRUE) {
                final var out = c.width() == 1 ? c.not() : Value.ERROR;
                outMap.put("Y1", out);
                outMap.put("Y2", out);
                outMap.put("Y3", out);
                outMap.put("Y4", out);
            } else if (b == Value.FALSE) {
                if (c == Value.TRUE) {
                    outMap.put("Y1", v(inputs, "A1"));
                    outMap.put("Y2", v(inputs, "A2"));
                    outMap.put("Y3", v(inputs, "A3"));
                    outMap.put("Y4", v(inputs, "A4"));
                } else if (c == Value.FALSE) {
                    outMap.put("Y1", not(v(inputs, "A1")));
                    outMap.put("Y2", not(v(inputs, "A2")));
                    outMap.put("Y3", not(v(inputs, "A3")));
                    outMap.put("Y4", not(v(inputs, "A4")));
                } else {
                    outMap.put("Y1", Value.ERROR);
                    outMap.put("Y2", Value.ERROR);
                    outMap.put("Y3", Value.ERROR);
                    outMap.put("Y4", Value.ERROR);
                }
            } else {
                outMap.put("Y1", Value.ERROR);
                outMap.put("Y2", Value.ERROR);
                outMap.put("Y3", Value.ERROR);
                outMap.put("Y4", Value.ERROR);
            }
            return outMap;
        });
    }

    private static Definition ttl74283(String id, boolean vccGnd) {
        final var s1 = "\u22111";
        final var s2 = "\u22112";
        final var s3 = "\u22113";
        final var s4 = "\u22114";
        final var pins = List.of(
                out(1, s2), in(2, "B2"), in(3, "A2"), out(4, s1),
                in(5, "A1"), in(6, "B1"), in(7, "CIN"), out(9, "C4"),
                out(10, s4), in(11, "B4"), in(12, "A4"), out(13, s3),
                in(14, "A3"), in(15, "B3"));
        final var ins = List.of("A1", "A2", "A3", "A4", "B1", "B2", "B3", "B4", "CIN");
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            for (final var n : ins) {
                if (!v(inputs, n).isFullyDefined()) {
                    if (v(inputs, n) == Value.ERROR) {
                        final var err = new LinkedHashMap<String, Value>();
                        err.put(s1, Value.ERROR);
                        err.put(s2, Value.ERROR);
                        err.put(s3, Value.ERROR);
                        err.put(s4, Value.ERROR);
                        err.put("C4", Value.ERROR);
                        return err;
                    }
                    final var unk = new LinkedHashMap<String, Value>();
                    unk.put(s1, Value.UNKNOWN);
                    unk.put(s2, Value.UNKNOWN);
                    unk.put(s3, Value.UNKNOWN);
                    unk.put(s4, Value.UNKNOWN);
                    unk.put("C4", Value.UNKNOWN);
                    return unk;
                }
            }
            var sum = 0L;
            for (var i = 0; i < 4; i++) {
                if (v(inputs, "A" + (i + 1)) == Value.TRUE) {
                    sum += 1L << i;
                }
                if (v(inputs, "B" + (i + 1)) == Value.TRUE) {
                    sum += 1L << i;
                }
            }
            if (v(inputs, "CIN") == Value.TRUE) {
                sum += 1;
            }
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put(s1, bit((sum & 1) != 0));
            outMap.put(s2, bit((sum & 2) != 0));
            outMap.put(s3, bit((sum & 4) != 0));
            outMap.put(s4, bit((sum & 8) != 0));
            outMap.put("C4", bit((sum & 16) != 0));
            return outMap;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Multiplexers, decoders, encoders

    private static Definition ttl74138(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "A"), in(2, "B"), in(3, "C"),
                in(4, "nG2A Enable (active LOW)"), in(5, "nG2B Enable (active LOW)"),
                in(6, "G1 Enable (active HIGH)"),
                out(7, "nY7"), out(9, "nY6"), out(10, "nY5"), out(11, "nY4"),
                out(12, "nY3"), out(13, "nY2"), out(14, "nY1"), out(15, "nY0"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var enabled = v(inputs, "G1 Enable (active HIGH)") == Value.TRUE
                    && v(inputs, "nG2A Enable (active LOW)") == Value.FALSE
                    && v(inputs, "nG2B Enable (active LOW)") == Value.FALSE;
            final var select = (v(inputs, "A") == Value.TRUE ? 1 : 0)
                    | (v(inputs, "B") == Value.TRUE ? 2 : 0)
                    | (v(inputs, "C") == Value.TRUE ? 4 : 0);
            final var outMap = new LinkedHashMap<String, Value>();
            for (var i = 0; i < 8; i++) {
                outMap.put("nY" + i, enabled && select == i ? Value.FALSE : Value.TRUE);
            }
            return outMap;
        });
    }

    private static Definition ttl74139(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "1nG Enable (active LOW)"), in(2, "1A"), in(3, "1B"),
                out(4, "1nY0"), out(5, "1nY1"), out(6, "1nY2"), out(7, "1nY3"),
                out(9, "2nY3"), out(10, "2nY2"), out(11, "2nY1"), out(12, "2nY0"),
                in(13, "2B"), in(14, "2A"), in(15, "2nG Enable (active LOW)"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            for (var half = 1; half <= 2; half++) {
                final var prefix = half == 1 ? "1" : "2";
                final var enabled = v(inputs, prefix + "nG Enable (active LOW)") == Value.FALSE;
                final var select = (v(inputs, prefix + "A") == Value.TRUE ? 1 : 0)
                        | (v(inputs, prefix + "B") == Value.TRUE ? 2 : 0);
                for (var i = 0; i < 4; i++) {
                    outMap.put(prefix + "nY" + i,
                            enabled && select == i ? Value.FALSE : Value.TRUE);
                }
            }
            return outMap;
        });
    }

    private static Definition ttl74148(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "nI4"), in(2, "nI5"), in(3, "nI6"), in(4, "nI7"),
                in(5, "nEI"), out(6, "nA2"), out(7, "nA1"), out(9, "nA0"),
                in(10, "nI0"), in(11, "nI1"), in(12, "nI2"), in(13, "nI3"),
                out(14, "nGS"), out(15, "nEO"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var eiAsserted = v(inputs, "nEI") == Value.FALSE;
            var code = -1;
            if (eiAsserted) {
                for (var i = 7; i >= 0; i--) {
                    if (v(inputs, "nI" + i) == Value.FALSE) {
                        code = i;
                        break;
                    }
                }
            }
            final var encoding = code >= 0;
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("nA0", bit(!(encoding && (code & 1) != 0)));
            outMap.put("nA1", bit(!(encoding && (code & 2) != 0)));
            outMap.put("nA2", bit(!(encoding && (code & 4) != 0)));
            outMap.put("nGS", bit(!encoding));
            outMap.put("nEO", bit(!(eiAsserted && !encoding)));
            return outMap;
        });
    }

    private static Definition ttl74151(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "D3"), in(2, "D2"), in(3, "D1"), in(4, "D0"),
                out(5, "Y"), out(6, "W"), in(7, "nG"), in(9, "C"), in(10, "B"),
                in(11, "A"), in(12, "D7"), in(13, "D6"), in(14, "D5"), in(15, "D4"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var g = v(inputs, "nG");
            final var a = v(inputs, "A");
            final var b = v(inputs, "B");
            final var c = v(inputs, "C");
            if (g == Value.TRUE) {
                outMap.put("Y", Value.FALSE);
                outMap.put("W", Value.TRUE);
                return outMap;
            }
            if (g == Value.ERROR) {
                outMap.put("Y", Value.ERROR);
                outMap.put("W", Value.ERROR);
                return outMap;
            }
            if (g != Value.FALSE || !a.isFullyDefined() || !b.isFullyDefined()
                    || !c.isFullyDefined()) {
                outMap.put("Y", Value.UNKNOWN);
                outMap.put("W", Value.UNKNOWN);
                return outMap;
            }
            final var select = (a == Value.TRUE ? 1 : 0)
                    | (b == Value.TRUE ? 2 : 0)
                    | (c == Value.TRUE ? 4 : 0);
            final var data = v(inputs, "D" + select);
            outMap.put("Y", data);
            outMap.put("W", data.width() == 1 ? data.not() : Value.ERROR);
            return outMap;
        });
    }

    private static Definition ttl74153(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "n1E"), in(2, "S1"), in(3, "1D3"), in(4, "1D2"),
                in(5, "1D1"), in(6, "1D0"), out(7, "1Y"), out(9, "2Y"),
                in(10, "2D0"), in(11, "2D1"), in(12, "2D2"), in(13, "2D3"),
                in(14, "S0"), in(15, "n2E"));
        return build(id, 16, 80, 8, 16, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var s0 = v(inputs, "S0");
            final var s1 = v(inputs, "S1");
            final var selectKnown = s0.isFullyDefined() && s1.isFullyDefined();
            final var select = (s0 == Value.TRUE ? 1 : 0) | (s1 == Value.TRUE ? 2 : 0);
            for (var half = 1; half <= 2; half++) {
                final var en = v(inputs, "n" + half + "E");
                final var yName = half + "Y";
                if (en == Value.TRUE) {
                    outMap.put(yName, Value.FALSE);
                    continue;
                }
                if (en == Value.ERROR) {
                    outMap.put(yName, Value.ERROR);
                    continue;
                }
                if (en != Value.FALSE || !selectKnown) {
                    outMap.put(yName, Value.UNKNOWN);
                    continue;
                }
                outMap.put(yName, v(inputs, half + "D" + select));
            }
            return outMap;
        });
    }

    private static Definition ttl74157(String id, String name, boolean invertOutput,
            boolean vccGnd) {
        final var pins = List.of(
                in(1, "SELECT"), in(2, "1A"), in(3, "1B"), out(4, "1Y"),
                in(5, "2A"), in(6, "2B"), out(7, "2Y"), out(9, "3Y"),
                in(10, "3B"), in(11, "3A"), out(12, "4Y"), in(13, "4B"),
                in(14, "4A"), in(15, "nSTROBE (active LOW)"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var strobe = v(inputs, "nSTROBE (active LOW)");
            final var select = v(inputs, "SELECT");
            for (var i = 1; i <= 4; i++) {
                final var outName = i + "Y";
                if (strobe == Value.TRUE) {
                    outMap.put(outName, bit(invertOutput));
                    continue;
                }
                if (strobe == Value.ERROR) {
                    outMap.put(outName, Value.ERROR);
                    continue;
                }
                if (strobe != Value.FALSE) {
                    outMap.put(outName, Value.UNKNOWN);
                    continue;
                }
                final var a = v(inputs, i + "A");
                final var b = v(inputs, i + "B");
                final Value chosen;
                if (select == Value.TRUE) {
                    chosen = b;
                } else if (select == Value.FALSE) {
                    chosen = a;
                } else if (select == Value.ERROR) {
                    chosen = Value.ERROR;
                } else if (a == b) {
                    chosen = a;
                } else {
                    chosen = Value.UNKNOWN;
                }
                outMap.put(outName, invertOutput ? (chosen.width() == 1 ? chosen.not() : Value.ERROR)
                        : chosen);
            }
            return outMap;
        });
    }

    private static Definition ttl74257(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "S"), in(2, "1I0"), in(3, "1I1"), out(4, "1Y"),
                in(5, "2I0"), in(6, "2I1"), out(7, "2Y"), out(9, "3Y"),
                in(10, "3I1"), in(11, "3I0"), out(12, "4Y"), in(13, "4I1"),
                in(14, "4I0"), in(15, "nOE (Output enable, active low)"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var oe = v(inputs, "nOE (Output enable, active low)");
            final var select = v(inputs, "S");
            for (var i = 1; i <= 4; i++) {
                final var s0 = v(inputs, i + "I0");
                final var s1 = v(inputs, i + "I1");
                final Value driven;
                if (select == Value.TRUE) {
                    driven = s1;
                } else if (select == Value.FALSE) {
                    driven = s0;
                } else if (s0 == s1) {
                    driven = s0;
                } else if (select == Value.ERROR || s0 == Value.ERROR || s1 == Value.ERROR) {
                    driven = Value.ERROR;
                } else {
                    driven = Value.UNKNOWN;
                }
                final Value result;
                if (oe == Value.TRUE) {
                    result = Value.UNKNOWN;
                } else if (oe == Value.FALSE) {
                    result = driven;
                } else if (driven == Value.UNKNOWN && oe == Value.UNKNOWN) {
                    result = Value.UNKNOWN;
                } else if (oe == Value.ERROR || driven == Value.ERROR) {
                    result = Value.ERROR;
                } else {
                    result = Value.UNKNOWN;
                }
                outMap.put(i + "Y", result);
            }
            return outMap;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Arithmetic and comparison

    private static Definition ttl74181(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "B0"), in(2, "A0"), in(3, "S3"), in(4, "S2"), in(5, "S1"),
                in(6, "S0"), in(7, "nCi"), in(8, "M"), out(9, "F0"), out(10, "F1"),
                out(11, "F2"), out(13, "F3"), out(14, "A=B"), out(15, "Pn"),
                out(16, "Co"), out(17, "Gn"), in(18, "B3"), in(19, "A3"),
                in(20, "B2"), in(21, "A2"), in(22, "B1"), in(23, "A1"));
        return build(id, 24, 60, 12, 24, pins, vccGnd, inputs -> {
            final var a = new boolean[4];
            final var b = new boolean[4];
            final var bn = new boolean[4];
            final var s = new boolean[4];
            for (var i = 0; i < 4; i++) {
                a[i] = v(inputs, "A" + i) == Value.TRUE;
                b[i] = v(inputs, "B" + i) == Value.TRUE;
                bn[i] = !b[i];
                s[i] = v(inputs, "S" + i) == Value.TRUE;
            }
            final var ci = v(inputs, "nCi") == Value.TRUE;
            final var m = v(inputs, "M") == Value.TRUE;
            final var level1 = new ArrayList<Boolean>(32);
            for (var i = 0; i < 4; i++) {
                level1.add(a[i]);
            }
            for (var i = 0; i < 4; i++) {
                level1.add(b[i]);
            }
            for (var i = 0; i < 4; i++) {
                level1.add(bn[i]);
            }
            for (var i = 0; i < 4; i++) {
                level1.add(s[i]);
            }
            final var x = new boolean[4];
            final var y = new boolean[4];
            final int[][] xProducts = {
                    {0x00008011, 0x00004101},
                    {0x00008022, 0x00004202},
                    {0x00008044, 0x00004404},
                    {0x00008088, 0x00004808}
            };
            final int[][] yProducts = {
                    {0x00002100, 0x00001010, 0x00000001},
                    {0x00002200, 0x00001020, 0x00000002},
                    {0x00002400, 0x00001040, 0x00000004},
                    {0x00002800, 0x00001080, 0x00000008}
            };
            for (var i = 0; i < 4; i++) {
                x[i] = pal32L1(level1, xProducts[i]);
                y[i] = pal32L1(level1, yProducts[i]);
            }
            final var level2 = new ArrayList<Boolean>(10);
            for (var i = 0; i < 4; i++) {
                level2.add(x[i]);
            }
            for (var i = 0; i < 4; i++) {
                level2.add(y[i]);
            }
            level2.add(!m);
            level2.add(ci);
            final var z = new boolean[4];
            final int[][] zProducts = {
                    {0x00000300},
                    {0x00000301, 0x00000110},
                    {0x00000303, 0x00000112, 0x00000120},
                    {0x00000307, 0x00000116, 0x00000124, 0x00000140}
            };
            for (var i = 0; i < 4; i++) {
                z[i] = pal32L1(level2, zProducts[i]);
            }
            final var p = pal32L1(level2, new int[] {0x0000000f});
            final var g = pal32L1(level2, new int[] {
                    0x00000080, 0x00000048, 0x0000002c, 0x0000001e
            });
            final var co = !pal32L1(level2, new int[] {0x0000020f}) || !g;
            final var f = new boolean[4];
            for (var i = 0; i < 4; i++) {
                f[i] = x[i] ^ y[i] ^ z[i];
            }
            final var eq = f[0] && f[1] && f[2] && f[3];
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("F0", bit(f[0]));
            outMap.put("F1", bit(f[1]));
            outMap.put("F2", bit(f[2]));
            outMap.put("F3", bit(f[3]));
            outMap.put("Pn", bit(p));
            outMap.put("Gn", bit(g));
            outMap.put("Co", bit(co));
            outMap.put("A=B", eq ? Value.UNKNOWN : Value.FALSE);
            return outMap;
        });
    }

    private static boolean pal32L1(List<Boolean> inputs, int[] products) {
        var or = false;
        for (var i = 0; i < products.length && !or; i++) {
            final var product = products[i];
            var and = true;
            for (var j = 0; j < 32 && and; j++) {
                if ((product & (1 << j)) != 0) {
                    and = inputs.get(j);
                }
            }
            or = and;
        }
        return !or;
    }

    private static Definition ttl74182(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "G1"), in(2, "P1"), in(3, "G0"), in(4, "P0"),
                in(5, "G3"), in(6, "P3"), out(7, "P"), out(9, "Cnz"),
                out(10, "G"), out(11, "Cny"), out(12, "Cnx"), in(13, "Cn"),
                in(14, "G2"), in(15, "P2"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var p = new boolean[] {
                    v(inputs, "P0") != Value.TRUE,
                    v(inputs, "P1") != Value.TRUE,
                    v(inputs, "P2") != Value.TRUE,
                    v(inputs, "P3") != Value.TRUE
            };
            final var g = new boolean[] {
                    v(inputs, "G0") != Value.TRUE,
                    v(inputs, "G1") != Value.TRUE,
                    v(inputs, "G2") != Value.TRUE,
                    v(inputs, "G3") != Value.TRUE
            };
            final var ci = v(inputs, "Cn") == Value.TRUE;
            final var po = p[3] && p[2] && p[1] && p[0];
            final var go = g[3] || (p[3] && g[2]) || (p[3] && p[2] && g[1])
                    || (p[3] && p[2] && p[1] && g[0]);
            final var cx = g[0] || (p[0] && ci);
            final var cy = g[1] || (p[1] && g[0]) || (p[1] && p[0] && ci);
            final var cz = g[2] || (p[2] && g[1]) || (p[2] && p[1] && g[0])
                    || (p[2] && p[1] && p[0] && ci);
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("P", bit(!po));
            outMap.put("G", bit(!go));
            outMap.put("Cnx", bit(cx));
            outMap.put("Cny", bit(cy));
            outMap.put("Cnz", bit(cz));
            return outMap;
        });
    }

    private static Definition ttl74688(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "nE"), in(2, "P0"), in(3, "Q0"), in(4, "P1"), in(5, "Q1"),
                in(6, "P2"), in(7, "Q2"), in(8, "P3"), in(9, "Q3"),
                in(11, "P4"), in(12, "Q4"), in(13, "P5"), in(14, "Q5"),
                in(15, "P6"), in(16, "Q6"), in(17, "P7"), in(18, "Q7"),
                out(19, "nP=Q"));
        return build(id, 20, 60, 10, 20, pins, vccGnd, inputs -> {
            var match = true;
            for (var i = 0; i < 8; i++) {
                final var p = v(inputs, "P" + i);
                final var q = v(inputs, "Q" + i);
                if (!p.isFullyDefined() || !q.isFullyDefined() || p != q) {
                    match = false;
                    break;
                }
            }
            final var enabled = v(inputs, "nE") == Value.FALSE;
            final var outMap = new LinkedHashMap<String, Value>();
            outMap.put("nP=Q", bit(!(enabled && match)));
            return outMap;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Three-state buffers and transceivers

    private static Value bufferOutput(Value enable, Value active, Value data, boolean inverted) {
        if (enable == active) {
            return inverted ? data.not() : data;
        }
        if (enable == Value.ERROR) {
            return Value.ERROR;
        }
        return Value.UNKNOWN;
    }

    private static Definition octalBuffer(String id, String name, boolean outputInverted,
            boolean ch1Inverted, boolean ch2Inverted, boolean vccGnd) {
        final var n1g = ch1Inverted ? "n1G" : "1G";
        final var n2g = ch2Inverted ? "n2G" : "2G";
        final var y1Prefix = outputInverted ? "n1" : "1";
        final var y2Prefix = outputInverted ? "n2" : "2";
        final var pins = List.of(
                in(1, n1g), in(2, "1A1"), out(3, y2Prefix + "Y4"),
                in(4, "1A2"), out(5, y2Prefix + "Y3"), in(6, "1A3"),
                out(7, y2Prefix + "Y2"), in(8, "1A4"), out(9, y2Prefix + "Y1"),
                in(11, "2A1"), out(12, y1Prefix + "Y4"), in(13, "2A2"),
                out(14, y1Prefix + "Y3"), in(15, "2A3"), out(16, y1Prefix + "Y2"),
                in(17, "2A4"), out(18, y1Prefix + "Y1"), in(19, n2g));
        return build(id, 20, 60, 10, 20, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var e1 = v(inputs, n1g);
            final var e2 = v(inputs, n2g);
            final var active1 = ch1Inverted ? Value.FALSE : Value.TRUE;
            final var active2 = ch2Inverted ? Value.FALSE : Value.TRUE;
            for (var i = 1; i <= 4; i++) {
                final var y1 = bufferOutput(e1, active1, v(inputs, "1A" + i), outputInverted);
                final var y2 = bufferOutput(e2, active2, v(inputs, "2A" + i), outputInverted);
                outMap.put(y1Prefix + "Y" + i, y1);
                outMap.put(y2Prefix + "Y" + i, y2);
            }
            return outMap;
        });
    }

    private static Definition transceiver(String id, String name, boolean inverting,
            boolean vccGnd) {
        final var pins = List.of(
                in(1, "DIR"), io(2, "A1"), io(3, "A2"), io(4, "A3"), io(5, "A4"),
                io(6, "A5"), io(7, "A6"), io(8, "A7"), io(9, "A8"),
                io(11, "B8"), io(12, "B7"), io(13, "B6"), io(14, "B5"),
                io(15, "B4"), io(16, "B3"), io(17, "B2"), io(18, "B1"),
                in(19, "nOE"));
        return build(id, 20, 60, 10, 20, pins, vccGnd, inputs -> {
            final var outMap = new LinkedHashMap<String, Value>();
            final var oe = v(inputs, "nOE");
            final var dir = v(inputs, "DIR");
            final var driveAtoB = oe == Value.FALSE && dir == Value.TRUE;
            final var driveBtoA = oe == Value.FALSE && dir == Value.FALSE;
            for (var i = 1; i <= 8; i++) {
                final var a = v(inputs, "A" + i);
                final var b = v(inputs, "B" + i);
                if (driveAtoB) {
                    outMap.put("B" + i, inverting ? a.not() : a);
                    outMap.put("A" + i, Value.UNKNOWN);
                } else if (driveBtoA) {
                    outMap.put("A" + i, inverting ? b.not() : b);
                    outMap.put("B" + i, Value.UNKNOWN);
                } else if (oe == Value.ERROR || (oe == Value.FALSE && dir == Value.ERROR)) {
                    outMap.put("A" + i, Value.ERROR);
                    outMap.put("B" + i, Value.ERROR);
                } else {
                    outMap.put("A" + i, Value.UNKNOWN);
                    outMap.put("B" + i, Value.UNKNOWN);
                }
            }
            return outMap;
        });
    }

    private static Definition ttl74365(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "nOE1"), in(2, "1A"), out(3, "1Y"), in(4, "2A"), out(5, "2Y"),
                in(6, "3A"), out(7, "3Y"), out(9, "4Y"), in(10, "4A"),
                out(11, "5Y"), in(12, "5A"), out(13, "6Y"), in(14, "6A"),
                in(15, "nOE2"));
        return build(id, 16, 60, 8, 16, pins, vccGnd, inputs -> {
            final var oe1 = v(inputs, "nOE1");
            final var oe2 = v(inputs, "nOE2");
            final var outMap = new LinkedHashMap<String, Value>();
            for (var i = 1; i <= 6; i++) {
                final Value y;
                if (oe1 == Value.ERROR || oe2 == Value.ERROR) {
                    y = Value.ERROR;
                } else if (oe1 == Value.FALSE && oe2 == Value.FALSE) {
                    y = v(inputs, i + "A");
                } else {
                    y = Value.UNKNOWN;
                }
                outMap.put(i + "Y", y);
            }
            return outMap;
        });
    }

    private static Definition ttl74541(String id, boolean vccGnd) {
        final var pins = List.of(
                in(1, "nOE1"), in(2, "A1"), in(3, "A2"), in(4, "A3"), in(5, "A4"),
                in(6, "A5"), in(7, "A6"), in(8, "A7"), in(9, "A8"),
                out(11, "Y8"), out(12, "Y7"), out(13, "Y6"), out(14, "Y5"),
                out(15, "Y4"), out(16, "Y3"), out(17, "Y2"), out(18, "Y1"),
                in(19, "nOE2"));
        return build(id, 20, 60, 10, 20, pins, vccGnd, inputs -> {
            final var oe1 = v(inputs, "nOE1");
            final var oe2 = v(inputs, "nOE2");
            final var outMap = new LinkedHashMap<String, Value>();
            for (var i = 1; i <= 8; i++) {
                final Value y;
                if (oe1 == Value.ERROR || oe2 == Value.ERROR) {
                    y = Value.ERROR;
                } else if (oe1 == Value.FALSE && oe2 == Value.FALSE) {
                    y = v(inputs, "A" + i);
                } else {
                    y = Value.UNKNOWN;
                }
                outMap.put("Y" + i, y);
            }
            return outMap;
        });
    }
}
