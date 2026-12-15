package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Component nodes for the Wiring library helpers that need more than a simple
 * single-input/single-output combinational shape: {@code Splitter}, {@code Tunnel},
 * {@code Pull Resistor} and {@code Bit Extender}.
 *
 * <p>Port naming follows {@link CircSimulationMapper}: a splitter exposes the combined end as
 * {@code combined} and the fanout ends as {@code end1..endN}; every splitter port is
 * bidirectional and appears once in both {@link ComponentNode#inputs()} and
 * {@link ComponentNode#outputs()}. A tunnel is a passive labelled wire alias, a pull resistor
 * exposes the single port {@code inout}, and a bit extender uses {@code in}, {@code out} and,
 * for the {@code input} type only, {@code ext}.
 */
public final class WiringComponents {

    private WiringComponents() {
    }

    /** Computes the number of bits landing on each end; index 0 is the combined end. */
    public static int[] splitterEndWidths(int incomingWidth, int fanout, int[] bitEnd) {
        final var widths = new int[fanout + 1];
        widths[0] = incomingWidth;
        for (var i = 0; i < incomingWidth; i++) {
            final var end = bitEnd[i];
            if (end > 0) {
                if (end > fanout) {
                    throw new IllegalArgumentException(
                            "splitter bit " + i + " targets end " + end + " > " + fanout);
                }
                widths[end]++;
            }
        }
        return widths;
    }

    /**
     * A bidirectional splitter connecting the combined bus to {@code fanout} end nets according to
     * {@code bitEnd}: bit {@code i} of the combined bus belongs to end {@code bitEnd[i]} (0 means
     * unconnected). Each end port receives the value of its net and drives the bits contributed by
     * the other ends, mirroring upstream {@code CircuitWires.SplitterData}.
     */
    public static ComponentNode splitter(String id, int incomingWidth, int fanout, int[] bitEnd) {
        final var directions = new int[incomingWidth];
        java.util.Arrays.fill(directions, 3);
        return splitter(id, incomingWidth, fanout, bitEnd, directions);
    }

    /**
     * Directional splitter used by the mapper: {@code bitDirections[i]} describes how bit
     * {@code i} flows: 0 unoriented, 1 combined-to-branch, 2 branch-to-combined, 3 both.
     */
    public static ComponentNode splitter(String id, int incomingWidth, int fanout, int[] bitEnd,
            int[] bitDirections) {
        final var totalEnds = fanout + 1;
        final var endWidths = splitterEndWidths(incomingWidth, fanout, bitEnd);
        final var bitThread = new int[incomingWidth];
        final var endCounters = new int[totalEnds];
        for (var i = 0; i < incomingWidth; i++) {
            final var end = bitEnd[i];
            if (end > 0) {
                bitThread[i] = endCounters[end]++;
            } else {
                bitThread[i] = -1;
            }
        }
        final var combinedBitForEnd = new int[totalEnds][];
        for (var end = 1; end <= fanout; end++) {
            combinedBitForEnd[end] = new int[endWidths[end]];
        }
        for (var i = 0; i < incomingWidth; i++) {
            final var end = bitEnd[i];
            if (end > 0) {
                combinedBitForEnd[end][bitThread[i]] = i;
            }
        }

        final var names = new ArrayList<String>(totalEnds);
        names.add("combined");
        for (var end = 1; end <= fanout; end++) {
            names.add("end" + end);
        }
        final var portNames = List.copyOf(names);
        final var widths = endWidths.clone();
        final var directions = bitDirections == null ? new int[incomingWidth] : bitDirections;

        return new ComponentNode(id, portNames, portNames, inputs -> {
            final var result = new LinkedHashMap<String, Value>(totalEnds);
            final var combinedInput = inputs.get("combined");
            var combinedOutput = Value.unknown(Math.max(1, widths[0]));
            for (var i = 0; i < incomingWidth; i++) {
                final var end = bitEnd[i];
                if (end > 0 && (directions[i] & 2) != 0) {
                    final var branch = inputs.get("end" + end);
                    combinedOutput = combinedOutput.set(i,
                            bitAt(branch, bitThread[i]));
                }
            }
            result.put("combined", combinedOutput);
            for (var end = 1; end <= fanout; end++) {
                final var width = widths[end];
                final var name = "end" + end;
                if (width <= 0) {
                    result.put(name, Value.unknown(1));
                    continue;
                }
                var value = Value.unknown(width);
                for (var bit = 0; bit < width; bit++) {
                    final var combinedBit = combinedBitForEnd[end][bit];
                    if ((directions[combinedBit] & 1) != 0) {
                        value = value.set(bit, bitAt(combinedInput, combinedBit));
                    }
                }
                result.put(name, value);
            }
            return result;
        });
    }

    /** A tunnel marker node: tunnels are merged into one net by the mapper, not evaluated. */
    public static ComponentNode tunnel(String id) {
        return new ComponentNode(id, List.of(), List.of(), inputs -> Map.of());
    }

    /** Mutable pull configuration shared between the mapper and a pull resistor node. */
    public static final class PullState {
        private Value.Signal signal;
        private int[] errorStates = new int[0];

        public PullState(Value.Signal signal) {
            this.signal = signal == null ? Value.Signal.UNKNOWN : signal;
        }

        public Value.Signal signal() {
            return signal;
        }

        public void setSignal(Value.Signal signal) {
            this.signal = signal == null ? Value.Signal.UNKNOWN : signal;
        }

        Value evaluate(Value input) {
            final var width = input == null ? 1 : Math.max(1, input.width());
            if (errorStates.length < width) {
                errorStates = new int[width];
            }
            final var pull = signal;
            var output = Value.unknown(width);
            for (var i = 0; i < width; i++) {
                final var current = input == null || i >= input.width()
                        ? Value.Signal.UNKNOWN
                        : input.get(i);
                final Value.Signal driven;
                if (pull == Value.Signal.FALSE || pull == Value.Signal.TRUE) {
                    if (current == Value.Signal.UNKNOWN) {
                        driven = pull;
                    } else if (current == pull) {
                        driven = pull;
                    } else {
                        // Known bits, conflicts and opposite levels stay untouched: a high
                        // impedance/neutral output lets the other drivers resolve the net.
                        driven = Value.Signal.UNKNOWN;
                    }
                } else if (pull == Value.Signal.ERROR) {
                    driven = evaluateErrorPull(i, current);
                } else {
                    driven = Value.Signal.UNKNOWN;
                }
                output = output.set(i, driven);
            }
            return output;
        }

        private Value.Signal evaluateErrorPull(int bit, Value.Signal current) {
            final var state = errorStates[bit];
            if (current == Value.Signal.TRUE || current == Value.Signal.FALSE) {
                errorStates[bit] = 0;
                return Value.Signal.UNKNOWN;
            }
            if (current == Value.Signal.UNKNOWN) {
                if (state == 2) {
                    errorStates[bit] = 3;
                    return Value.Signal.ERROR;
                }
                if (state == 3) {
                    return Value.Signal.ERROR;
                }
                errorStates[bit] = 1;
                return Value.Signal.ERROR;
            }
            // current == ERROR
            if (state == 1) {
                errorStates[bit] = 2;
                return Value.Signal.UNKNOWN;
            }
            if (state == 3) {
                return Value.Signal.ERROR;
            }
            errorStates[bit] = 2;
            return Value.Signal.UNKNOWN;
        }
    }

    /**
     * Combines two pull levels like upstream {@code WireBundle.addPullValue}.
     */
    public static Value.Signal combinePullSignals(Value.Signal first, Value.Signal second) {
        final var a = first == null ? Value.Signal.UNKNOWN : first;
        final var b = second == null ? Value.Signal.UNKNOWN : second;
        return switch (a) {
            case ERROR -> Value.Signal.ERROR;
            case UNKNOWN -> b;
            case FALSE -> b == Value.Signal.UNKNOWN || b == Value.Signal.FALSE
                    ? Value.Signal.FALSE : Value.Signal.ERROR;
            case TRUE -> b == Value.Signal.UNKNOWN || b == Value.Signal.TRUE
                    ? Value.Signal.TRUE : Value.Signal.ERROR;
        };
    }

    /**
     * A pull resistor node. It observes the net on its {@code inout} port and drives the pull
     * value only into bits that would otherwise stay {@code X}; known drivers and conflicts are
     * preserved by the net resolution.
     */
    public static ComponentNode pullResistor(String id, PullState state) {
        final var port = List.of("inout");
        return new ComponentNode(id, port, port, inputs -> Map.of(
                "inout", state.evaluate(inputs.get("inout"))));
    }

    /**
     * A bit extender following upstream {@code BitExtender}: {@code zero}, {@code one},
     * {@code sign} and {@code input} extension types.
     */
    public static ComponentNode bitExtender(String id, int inWidth, int outWidth, String type) {
        final var normalizedType = type == null ? "sign" : type.trim().toLowerCase(java.util.Locale.ROOT);
        final var inputNames = new ArrayList<String>();
        inputNames.add("in");
        final var inputExtension = normalizedType.equals("input");
        if (inputExtension) {
            inputNames.add("ext");
        }
        return new ComponentNode(id, inputNames, List.of("out"), inputs -> {
            final var rawIn = inputs.get("in");
            final var in = fitInput(rawIn, inWidth);
            final Value.Signal extend;
            switch (normalizedType) {
                case "zero" -> extend = Value.Signal.FALSE;
                case "one" -> extend = Value.Signal.TRUE;
                case "sign" -> extend = in.get(inWidth - 1);
                case "input" -> {
                    final var ext = inputs.get("ext");
                    extend = ext == null || ext.width() != 1
                            ? Value.Signal.ERROR : ext.get(0);
                }
                default -> extend = Value.Signal.UNKNOWN;
            }
            var out = Value.unknown(outWidth);
            for (var bit = 0; bit < outWidth; bit++) {
                if (bit < inWidth) {
                    out = out.set(bit, in.get(bit));
                } else {
                    out = out.set(bit, extend);
                }
            }
            return Map.of("out", out);
        });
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

    private static Value.Signal bitAt(Value value, int bit) {
        if (value == null || bit < 0 || bit >= value.width()) {
            return Value.Signal.UNKNOWN;
        }
        return value.get(bit);
    }
}
