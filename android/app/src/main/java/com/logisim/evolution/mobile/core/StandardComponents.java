package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.function.BinaryOperator;

/**
 * Static factories for the standard circuit components built directly on {@link ComponentNode}.
 *
 * <p>Port naming follows the circuit conventions: data inputs are {@code in0..inN-1}, a single
 * result is {@code out}, and multi-output components name their outputs {@code out0..outN-1}. A
 * selector input is called {@code sel}. A {@link #probe(String, int) probe} has the single input
 * {@code in} and no outputs. A {@link #dFlipFlop(String) flip-flop} exposes the control inputs
 * {@code clock}, {@code d}, {@code enable}, {@code set} and {@code reset}, with outputs {@code q}
 * and {@code qbar}.
 *
 * <p>Multi-bit logic is evaluated bit by bit through {@link Value}: gates fold whole values,
 * while arithmetic and the plexers delegate to {@link Arithmetic} and {@link Plexers}. Inputs
 * narrower than the declared width are padded with unknown bits; unknown and error bits keep the
 * four-state behaviour of {@link Value}.
 *
 * <p>Pins and flip-flops are stateful: an {@link #inputPin(String, int, boolean[]) input pin}
 * reads its caller-supplied {@code boolean[]} on every evaluation, so the editor can flip it in
 * place, and a {@link #dFlipFlop(String) flip-flop} keeps the last evaluated state inside the
 * component. A stateful component belongs to exactly one circuit and must be evaluated by one
 * simulator at a time.
 */
public final class StandardComponents {

    /** Smallest accepted input or output count of a multi-input component. */
    public static final int MIN_COUNT = 1;

    /** Largest accepted input or output count of a multi-input component. */
    public static final int MAX_COUNT = Value.MAX_WIDTH;

    private StandardComponents() {
    }

    /**
     * A constant with the given width and value. The returned outputs the low {@code width} bits
     * of {@code value}.
     */
    public static ComponentNode constant(String id, int width, long value) {
        checkWidth(width);
        final var fixed = Value.known(width, value);
        return new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", fixed));
    }

    /** A constant with the given width; {@code value} is fitted to that width. */
    public static ComponentNode constant(String id, int width, Value value) {
        checkWidth(width);
        Objects.requireNonNull(value, "value must not be null");
        final var fixed = fitToWidth(value, width);
        return new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", fixed));
    }

    /**
     * A pin whose {@code width} bits all start at {@code initial}. The pin owns a fresh
     * {@code boolean[]}; see {@link #inputPin(String, int, boolean[])} for a shared state.
     */
    public static ComponentNode inputPin(String id, int width, boolean initial) {
        checkWidth(width);
        final var state = new boolean[width];
        Arrays.fill(state, initial);
        return inputPin(id, width, state);
    }

    /**
     * A pin backed by {@code state}: the array is retained by reference and read on every
     * evaluation, so setting {@code state[i]} changes bit {@code i} of the next output. Bit 0 is
     * the least significant bit.
     *
     * @throws IllegalArgumentException if {@code state} is null or its length is not {@code width}
     */
    public static ComponentNode inputPin(String id, int width, boolean[] state) {
        checkWidth(width);
        Objects.requireNonNull(state, "state must not be null");
        if (state.length != width) {
            throw new IllegalArgumentException(
                    "state length " + state.length + " does not match width " + width);
        }
        return new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", fromBits(state)));
    }

    /** A probe: the single input {@code in}, no outputs, so it only observes its net. */
    public static ComponentNode probe(String id, int width) {
        checkWidth(width);
        return new ComponentNode(id, List.of("in"), List.of(), inputs -> Map.of());
    }

    /** Bitwise AND of {@code inputCount} inputs. */
    public static ComponentNode and(String id, int width, int inputCount) {
        return and(id, width, inputCount, null);
    }

    /**
     * Bitwise AND of {@code inputCount} inputs, inverting each input whose
     * {@code negated[i]} flag is true before folding.
     */
    public static ComponentNode and(String id, int width, int inputCount, boolean[] negated) {
        return gate(id, width, inputCount, Value::and, -1L, false, negated);
    }

    /** Bitwise OR of {@code inputCount} inputs. */
    public static ComponentNode or(String id, int width, int inputCount) {
        return or(id, width, inputCount, null);
    }

    /** Bitwise OR of {@code inputCount} inputs with optional per-input inversion. */
    public static ComponentNode or(String id, int width, int inputCount, boolean[] negated) {
        return gate(id, width, inputCount, Value::or, 0L, false, negated);
    }

    /** Bitwise XOR of {@code inputCount} inputs. */
    public static ComponentNode xor(String id, int width, int inputCount) {
        return xor(id, width, inputCount, null);
    }

    /** Bitwise XOR of {@code inputCount} inputs with optional per-input inversion. */
    public static ComponentNode xor(String id, int width, int inputCount, boolean[] negated) {
        return gate(id, width, inputCount, Value::xor, 0L, false, negated);
    }

    /** Bitwise NAND of {@code inputCount} inputs. */
    public static ComponentNode nand(String id, int width, int inputCount) {
        return nand(id, width, inputCount, null);
    }

    /** Bitwise NAND of {@code inputCount} inputs with optional per-input inversion. */
    public static ComponentNode nand(String id, int width, int inputCount, boolean[] negated) {
        return gate(id, width, inputCount, Value::and, -1L, true, negated);
    }

    /** Bitwise NOR of {@code inputCount} inputs. */
    public static ComponentNode nor(String id, int width, int inputCount) {
        return nor(id, width, inputCount, null);
    }

    /** Bitwise NOR of {@code inputCount} inputs with optional per-input inversion. */
    public static ComponentNode nor(String id, int width, int inputCount, boolean[] negated) {
        return gate(id, width, inputCount, Value::or, 0L, true, negated);
    }

    /** Bitwise XNOR (exactly-one inverted) of {@code inputCount} inputs. */
    public static ComponentNode xnor(String id, int width, int inputCount) {
        return xnor(id, width, inputCount, false, null);
    }

    /** Bitwise XNOR with optional per-input inversion. */
    public static ComponentNode xnor(String id, int width, int inputCount, boolean[] negated) {
        return xnor(id, width, inputCount, false, negated);
    }

    /**
     * Bitwise XNOR of {@code inputCount} inputs. With {@code oddParityMode} false the output is
     * the complement of exactly-one; with {@code oddParityMode} true it is the complement of odd
     * parity, matching upstream XNOR Gate's {@code xor} attribute.
     */
    public static ComponentNode xnor(String id, int width, int inputCount,
            boolean oddParityMode) {
        return xnor(id, width, inputCount, oddParityMode, null);
    }

    /**
     * Bitwise XNOR of {@code inputCount} inputs, inverting each input whose
     * {@code negated[i]} flag is true before evaluating.
     */
    public static ComponentNode xnor(String id, int width, int inputCount,
            boolean oddParityMode, boolean[] negated) {
        if (oddParityMode) {
            return gate(id, width, inputCount, Value::xor, 0L, true, negated);
        }
        checkWidth(width);
        checkCount(inputCount, "inputCount");
        final var negatedInputs = normalizeNegated(negated, inputCount);
        final var ports = numbered("in", inputCount);
        return new ComponentNode(id, ports, List.of("out"), inputs -> {
            final var values = new Value[inputCount];
            for (var i = 0; i < inputCount; i++) {
                var value = lowBits(inputs.get(ports.get(i)), width);
                if (negatedInputs[i]) {
                    value = value.not();
                }
                values[i] = value;
            }
            var result = Value.known(width, 0L);
            for (var bit = 0; bit < width; bit++) {
                var count = 0;
                var invalid = false;
                for (final var value : values) {
                    final var signal = value.get(bit);
                    if (signal == Value.Signal.TRUE) {
                        count++;
                    } else if (signal != Value.Signal.FALSE) {
                        invalid = true;
                        break;
                    }
                }
                final Value.Signal out;
                if (invalid) {
                    out = Value.Signal.ERROR;
                } else {
                    out = count == 1 ? Value.Signal.FALSE : Value.Signal.TRUE;
                }
                result = result.set(bit, out);
            }
            return Map.of("out", result);
        });
    }

    /** Bitwise odd parity (XOR fold) of {@code inputCount} inputs. */
    public static ComponentNode oddParity(String id, int width, int inputCount) {
        return oddParity(id, width, inputCount, null);
    }

    /** Bitwise odd parity with optional per-input inversion. */
    public static ComponentNode oddParity(String id, int width, int inputCount,
            boolean[] negated) {
        return gate(id, width, inputCount, Value::xor, 0L, false, negated);
    }

    /** Bitwise even parity (inverted XOR fold) of {@code inputCount} inputs. */
    public static ComponentNode evenParity(String id, int width, int inputCount) {
        return evenParity(id, width, inputCount, null);
    }

    /** Bitwise even parity with optional per-input inversion. */
    public static ComponentNode evenParity(String id, int width, int inputCount,
            boolean[] negated) {
        return gate(id, width, inputCount, Value::xor, 0L, true, negated);
    }

    /** Live PLA states created by {@link #pla(String, PlaTable)} for editor binding. */
    private static final Map<ComponentNode, PlaTable> PLA_TABLES =
            java.util.Collections.synchronizedMap(new java.util.WeakHashMap<>());

    /**
     * A programmable logic array following upstream {@code Pla} / {@code PlaTable} semantics.
     *
     * <p>The single input port is {@code in0} (width {@code inWidth}) and the output port is
     * {@code out} (width {@code outWidth}). The table is parsed from the upstream compact
     * ({@code "01x 10"}) and flexible ({@code "0 1 || 1 0"}) line syntaxes. Comments start at
     * {@code #}; blank/comment lines are ignored. The first matching row determines the output;
     * with no match the output is all zeroes. A row bit pattern is matched LSB-first (leftmost
     * character is the most significant bit). An input containing {@code X} or {@code E} yields
     * the same value as upstream {@code Value.toLongValue()}, namely {@code -1L} (all ones).
     *
     * <p>The returned node retains a live {@link PlaTable}; edits made through
     * {@link #plaTable(ComponentNode)} (or the PLA editor) are seen by the evaluator immediately.
     *
     * @throws IllegalArgumentException if a table line is malformed or its width does not match
     *     the declared input/output widths
     */
    public static ComponentNode pla(String id, int inWidth, int outWidth, String table) {
        checkWidth(inWidth);
        checkWidth(outWidth);
        final var parsed = PlaTable.parse(table, inWidth, outWidth);
        return pla(id, parsed);
    }

    /**
     * Creates a PLA backed by {@code table}. The table is retained by reference so later edits
     * (cells, added/removed terms, width or polarity changes) take effect on the next evaluation.
     */
    public static ComponentNode pla(String id, PlaTable table) {
        Objects.requireNonNull(table, "table must not be null");
        table.validate();
        final var node = new ComponentNode(id, List.of("in0"), List.of("out"), inputs -> {
            final int inWidth = table.inSize();
            final int outWidth = table.outSize();
            final var value = lowBits(inputs.get("in0"), inWidth);
            long input = 0L;
            var unknown = false;
            for (var bit = 0; bit < inWidth; bit++) {
                final var signal = value.get(bit);
                if (signal == Value.Signal.TRUE) {
                    input |= 1L << bit;
                } else if (signal != Value.Signal.FALSE) {
                    unknown = true;
                    break;
                }
            }
            if (unknown) {
                input = -1L;
            }
            return Map.of("out", Value.known(outWidth, table.valueFor(input)));
        });
        PLA_TABLES.put(node, table);
        return node;
    }

    /**
     * Returns the live {@link PlaTable} behind a node created by
     * {@link #pla(String, int, int, String)} or {@link #pla(String, PlaTable)}, or {@code null}
     * when {@code node} is not a PLA.
     */
    public static PlaTable plaTable(ComponentNode node) {
        return node == null ? null : PLA_TABLES.get(node);
    }

    /** Alias for {@link #plaTable(ComponentNode)} exposing the PLA state object. */
    public static PlaTable plaState(ComponentNode node) {
        return plaTable(node);
    }

    /** A buffer passing the single input {@code in} to {@code out}. */
    public static ComponentNode buffer(String id, int width) {
        checkWidth(width);
        return new ComponentNode(id, List.of("in"), List.of("out"),
                inputs -> Map.of("out", lowBits(inputs.get("in"), width)));
    }

    /**
     * A controlled buffer with data input {@code in}, one-bit control input {@code control} and
     * output {@code out}. A true control passes data (inverted when {@code inverter} is true); a
     * false or unknown control drives all-unknown, which represents high impedance. An error
     * control drives all-error.
     */
    public static ComponentNode controlledBuffer(String id, int width, boolean inverter) {
        checkWidth(width);
        return new ComponentNode(id, List.of("in", "control"), List.of("out"), inputs -> {
            final var control = inputs.get("control");
            final Value.Signal signal = control == null || control.width() < 1
                    ? Value.Signal.UNKNOWN
                    : control.get(0);
            if (signal == Value.Signal.TRUE) {
                final var data = lowBits(inputs.get("in"), width);
                return Map.of("out", inverter ? data.not() : data);
            }
            if (signal == Value.Signal.ERROR) {
                return Map.of("out", Value.error(width));
            }
            return Map.of("out", Value.unknown(width));
        });
    }

    /** A controlled buffer that inverts its data input. */
    public static ComponentNode controlledInverter(String id, int width) {
        return controlledBuffer(id, width, true);
    }

    /** Bitwise NOT of the single input {@code in}. */
    public static ComponentNode not(String id, int width) {
        checkWidth(width);
        return new ComponentNode(id, List.of("in"), List.of("out"),
                inputs -> Map.of("out", lowBits(inputs.get("in"), width).not()));
    }

    /**
     * Bitwise NOT with an explicit input count.
     *
     * @throws IllegalArgumentException unless {@code inputCount} is 1
     */
    public static ComponentNode not(String id, int width, int inputCount) {
        if (inputCount != 1) {
            throw new IllegalArgumentException(
                    "a NOT gate has exactly one input: " + inputCount);
        }
        return not(id, width);
    }

    /**
     * A multiplexer selecting one of {@code inputCount} inputs through {@code sel}. Inputs are
     * {@code in0..inN-1} plus {@code sel}; the output {@code out} has the declared width. An
     * unknown or out-of-range selector yields an all-error output.
     */
    public static ComponentNode mux(String id, int width, int inputCount) {
        checkWidth(width);
        checkCount(inputCount, "inputCount");
        final var dataPorts = numbered("in", inputCount);
        final var ports = new ArrayList<String>(dataPorts);
        ports.add("sel");
        final var selectorWidth = selectorWidth(inputCount);
        return new ComponentNode(id, ports, List.of("out"), inputs -> {
            final var values = new Value[inputCount];
            for (var i = 0; i < inputCount; i++) {
                values[i] = lowBits(inputs.get(dataPorts.get(i)), width);
            }
            final var selector = lowBits(inputs.get("sel"), selectorWidth);
            return Map.of("out", Plexers.multiplex(values, selector));
        });
    }

    /**
     * A demultiplexer routing {@code in0} to the output selected by {@code sel}. Outputs are
     * {@code out0..outN-1}; an unknown selector makes every output all-error and an out-of-range
     * selector leaves every output at zero.
     */
    public static ComponentNode demux(String id, int width, int outputCount) {
        checkWidth(width);
        checkCount(outputCount, "outputCount");
        final var ports = numbered("out", outputCount);
        final var selectorWidth = selectorWidth(outputCount);
        return new ComponentNode(id, List.of("in0", "sel"), ports, inputs -> {
            final var input = lowBits(inputs.get("in0"), width);
            final var selector = lowBits(inputs.get("sel"), selectorWidth);
            final var values = Plexers.demultiplex(input, selector, outputCount);
            return route(ports, values);
        });
    }

    /**
     * A decoder asserting one of {@code outputCount} outputs through {@code sel}. Outputs are
     * {@code out0..outN-1}; an unknown selector makes every output error and an out-of-range
     * selector leaves every output low.
     */
    public static ComponentNode decoder(String id, int outputCount) {
        checkCount(outputCount, "outputCount");
        final var ports = numbered("out", outputCount);
        final var selectorWidth = selectorWidth(outputCount);
        return new ComponentNode(id, List.of("sel"), ports, inputs -> {
            final var selector = lowBits(inputs.get("sel"), selectorWidth);
            return route(ports, Plexers.decode(selector, outputCount));
        });
    }

    /** An adder whose sum is truncated to the declared width; the carry-out is dropped. */
    public static ComponentNode add(String id, int width) {
        return arithmetic(id, width, true);
    }

    /** A subtracter whose difference is truncated to the declared width. */
    public static ComponentNode subtract(String id, int width) {
        return arithmetic(id, width, false);
    }

    /**
     * A single-bit D flip-flop with asynchronous set and reset, delegating to {@link DFlipFlop}.
     * The component keeps the flip-flop state between evaluations, so evaluating it again is the
     * next simulation step.
     */
    public static ComponentNode dFlipFlop(String id) {
        final var state = new DFlipFlop[] {new DFlipFlop()};
        return new ComponentNode(id,
                List.of("clock", "d", "enable", "set", "reset"),
                List.of("q", "qbar"),
                inputs -> {
                    final var next = state[0].update(
                            inputs.get("clock"),
                            inputs.get("d"),
                            inputs.get("enable"),
                            inputs.get("set"),
                            inputs.get("reset"));
                    state[0] = next;
                    return Map.of("q", next.getQ(), "qbar", next.getQBar());
                });
    }

    private static ComponentNode gate(String id, int width, int inputCount,
            BinaryOperator<Value> operation, long identityBits, boolean negate,
            boolean[] negated) {
        checkWidth(width);
        checkCount(inputCount, "inputCount");
        final var negatedInputs = normalizeNegated(negated, inputCount);
        final var ports = numbered("in", inputCount);
        return new ComponentNode(id, ports, List.of("out"), inputs -> {
            var result = Value.known(width, identityBits);
            for (var i = 0; i < inputCount; i++) {
                var value = lowBits(inputs.get(ports.get(i)), width);
                if (negatedInputs[i]) {
                    value = value.not();
                }
                result = operation.apply(result, value);
            }
            return Map.of("out", negate ? result.not() : result);
        });
    }

    private static boolean[] normalizeNegated(boolean[] negated, int inputCount) {
        if (negated == null) {
            return new boolean[inputCount];
        }
        if (negated.length != inputCount) {
            throw new IllegalArgumentException(
                    "negated length " + negated.length + " does not match inputCount "
                            + inputCount);
        }
        return negated.clone();
    }

    private static ComponentNode arithmetic(String id, int width, boolean add) {
        checkWidth(width);
        return new ComponentNode(id, List.of("in0", "in1"), List.of("out"), inputs -> {
            final var a = fitToWidth(inputs.get("in0"), width);
            final var b = fitToWidth(inputs.get("in1"), width);
            final var result = add
                    ? Arithmetic.add(a, b, Value.FALSE)
                    : Arithmetic.subtract(a, b, Value.FALSE);
            return Map.of("out", fitToWidth(result, width));
        });
    }

    private static Map<String, Value> route(List<String> ports, Value[] values) {
        final var result = new LinkedHashMap<String, Value>(ports.size());
        for (var i = 0; i < ports.size(); i++) {
            result.put(ports.get(i), values[i]);
        }
        return result;
    }

    private static int selectorWidth(int count) {
        return count <= 1 ? 1 : Integer.SIZE - Integer.numberOfLeadingZeros(count - 1);
    }

    private static List<String> numbered(String prefix, int count) {
        final var names = new ArrayList<String>(count);
        for (var i = 0; i < count; i++) {
            names.add(prefix + i);
        }
        return names;
    }

    private static Value fromBits(boolean[] bits) {
        var result = Value.known(bits.length, 0L);
        for (var i = 0; i < bits.length; i++) {
            result = result.set(i, bits[i] ? Value.Signal.TRUE : Value.Signal.FALSE);
        }
        return result;
    }

    /**
     * Returns {@code width} bits of {@code value}: low bits are kept, missing high bits are
     * unknown.
     */
    private static Value lowBits(Value value, int width) {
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

    /**
     * Returns {@code width} bits of {@code value}: low bits are kept, missing high bits are
     * {@code 0}.
     */
    private static Value fitToWidth(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        if (value.width() < width) {
            return value.extendWidth(width, Value.Signal.FALSE);
        }
        var result = Value.known(width, 0L);
        for (var i = 0; i < width; i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    private static void checkWidth(int width) {
        if (width < 1 || width > Value.MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
        }
    }

    private static void checkCount(int count, String name) {
        if (count < MIN_COUNT || count > MAX_COUNT) {
            throw new IllegalArgumentException(
                    name + " must be between " + MIN_COUNT + " and " + MAX_COUNT + ": " + count);
        }
    }
}
