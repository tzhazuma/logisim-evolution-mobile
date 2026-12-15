package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.UnaryOperator;

/**
 * Parser, generator and four-state evaluator for BLIF.
 *
 * <p>Supported syntax: {@code .model}, {@code .inputs}, {@code .outputs}, {@code .names} with
 * {@code 0}/{@code 1}/{@code -} input cubes and {@code 0}/{@code 1}/{@code X} outputs (an omitted
 * output field means 1), {@code .latch}, {@code .subckt}, {@code .end}, {@code #} comments
 * anywhere on a line, and backslash line continuations. Unknown dot directives are preserved in
 * order and emitted by {@link #toBlif()}. Each {@code .names} node has exactly one output;
 * multi-output functions use multiple {@code .names} nodes.
 *
 * <p>Four-state evaluation follows Logisim signal semantics: missing inputs and undriven
 * intermediate nets are UNKNOWN, uncovered outputs default to FALSE, explicit {@code X} rows
 * output UNKNOWN, and ERROR propagates with definite mismatch dominating error and a definite 1
 * dominating error at the cover output.
 *
 * <p>Sequential elements are {@code .latch <input> <output> <type> <control> [<init>]} (and its
 * alias {@code .mlatch}) with types {@code re} (rising edge), {@code fe} (falling edge), {@code ah}
 * (active high level), {@code al} (active low level), {@code as} (asynchronous, transparent to
 * input), {@code high} and {@code low} (constant devices). Hierarchical instantiations are
 * {@code .subckt <model> <formal>=<actual>...} and are resolved/flattened through a
 * {@link ModelResolver}, a model map, or {@link #flatten()}.
 *
 * <p>Declared clock metadata is {@code .clock <name> <period>} and is used by
 * {@link #stepClock(Map, SequentialState)} to perform a deterministic low-then-high clock cycle.
 * {@code .gate <name> <inputs...> <output>} is parsed, validated, exposed as metadata and
 * synthesized into {@code .names} nodes when {@code <name>} matches a known primitive
 * ({@code AND/OR/XOR/NAND/NOR/XNOR/NOT/BUF} plus the aliases {@code and/or/xor/nand/nor/xnor/inv/buf},
 * case-insensitive). Unknown gate names and unsupported arities produce diagnostics instead of
 * silently doing nothing. The synthesized nodes participate in evaluation, stepping, flattening
 * and round-trip output alongside the preserved {@code .gate} line.
 *
 * <p>{@code .exdc [<args...>]} starts a don't-care context that owns subsequent {@code .names}
 * networks (and their truth rows) until the next non-{@code .names} dot directive. Each block is
 * exposed through {@link #exdcBlocks()} and its output names through {@link #exdcOutputs()}.
 * {@link #minimizeWithExdc()} (alias {@link #synthesize()}) simplifies each primary node whose
 * output has a matching exdc network over the union of their inputs (bounded to 12 inputs) using
 * Quine-McCluskey with the exdc on-set as don't-cares. FSM directives ({@code .exdc},
 * {@code .encode}, {@code .code}, {@code .default_input_arrangement}, {@code .i/.o/.p/.s/.r}
 * outside a block, and {@code .start_kiss} ... {@code .end_kiss} blocks) are validated,
 * represented and preserved verbatim for round-tripping. KISS blocks are parsed into structured
 * {@link FsmSpec} values by {@link #extractFsm()}; {@link #synthesizeFsm()} produces a bounded
 * binary-state-encoded sequential {@link BlifModel}.
 */
public final class BlifModel {

    public static final int MAX_CONTENT_CHARS = 1_000_000;

    public static final List<String> LATCH_TYPES = List.of(
            "re", "fe", "ah", "al", "as", "high", "low");

    public static final List<String> LIMITATIONS = List.of(
            "BLIF: supported commands are .model/.inputs/.outputs/.names/.latch/.mlatch/.subckt/.gate/.exdc/.end; "
                    + "known .gate primitives are synthesized into .names nodes, FSM directives and "
                    + ".start_kiss/.end_kiss blocks are validated and preserved, and unknown dot directives "
                    + "and comments are preserved",
            "BLIF: .clock drives stepClock(Map, SequentialState) which runs one low-then-high cycle; "
                    + "multiple .clock declarations require using step(...) directly",
            "BLIF: .gate AND/OR/XOR/NAND/NOR/XNOR/NOT/BUF (case-insensitive plus inv alias) are "
                    + "synthesized; unknown gate names or wrong arities produce diagnostics and are skipped",
            "BLIF: .exdc blocks scope .names networks until the next non-.names directive; "
                    + "minimizeWithExdc() simplifies matching outputs with Quine-McCluskey over up to "
                    + "12 union inputs and keeps the original node with a diagnostic above that bound",
            "BLIF: extractFsm() parses .start_kiss blocks; synthesizeFsm() emits binary-encoded "
                    + "state bits (one-bit minimum, re latches controlled by NIL) and next-state/output "
                    + "covers from KISS transition rows; incomplete or overlapping rows rely on default-0 semantics",
            "BLIF: .latch types are re, fe, ah, al, as, high and low; edge latches evolve only "
                    + "when step() sees a definite control transition",
            "BLIF: .subckt instances reference other parsed BlifModel values and must be "
                    + "resolved with flatten(Map/ModelResolver) before evaluation",
            "BLIF: a .names node has one output; use multiple .names nodes for multiple outputs; "
                    + "missing inputs and undriven intermediate nets are UNKNOWN, "
                    + "uncovered outputs default to 0, and explicit X rows output UNKNOWN");

    /** One implicant row of a {@code .names} cover. */
    public static final class Cube {
        private final String pattern;
        private final char output;

        Cube(String pattern, char output) {
            this.pattern = pattern;
            this.output = output;
        }

        public String pattern() {
            return pattern;
        }

        public boolean output() {
            return output == '1';
        }

        public char outputChar() {
            return output;
        }

        @Override
        public String toString() {
            return "Cube[" + pattern + " -> " + outputChar() + "]";
        }
    }

    /** One {@code .names} node: a single-output cover over zero or more input signals. */
    public static final class Node {
        private final String output;
        private final List<String> inputs;
        private final List<Cube> cubes;

        Node(String output, List<String> inputs, List<Cube> cubes) {
            this.output = output;
            this.inputs = List.copyOf(inputs);
            this.cubes = List.copyOf(cubes);
        }

        public String output() {
            return output;
        }

        public List<String> inputs() {
            return inputs;
        }

        public List<Cube> cubes() {
            return cubes;
        }

        /**
         * Evaluates the cover using four-state signals. Missing inputs are UNKNOWN; rows not
         * covered default to FALSE. A definite mismatch makes a cube FALSE, otherwise ERROR
         * dominates UNKNOWN; a definite 1 output dominates both at the cover output.
         */
        Value.Signal evaluate(Map<String, Value.Signal> env) {
            var sawUnknown = false;
            var sawError = false;
            for (final var cube : cubes) {
                if (cube.output == '0') {
                    continue;
                }
                var sawCubeError = false;
                var sawCubeUnknown = false;
                var mismatch = false;
                for (var i = 0; i < inputs.size(); i++) {
                    final char want = cube.pattern.charAt(i);
                    if (want == '-') {
                        continue;
                    }
                    final Value.Signal actual = env.getOrDefault(inputs.get(i),
                            Value.Signal.UNKNOWN);
                    if (actual == Value.Signal.FALSE) {
                        if (want == '1') {
                            mismatch = true;
                            break;
                        }
                    } else if (actual == Value.Signal.TRUE) {
                        if (want == '0') {
                            mismatch = true;
                            break;
                        }
                    } else if (actual == Value.Signal.ERROR) {
                        sawCubeError = true;
                    } else {
                        sawCubeUnknown = true;
                    }
                }
                if (mismatch) {
                    continue;
                }
                final Value.Signal cubeValue = sawCubeError ? Value.Signal.ERROR
                        : sawCubeUnknown ? Value.Signal.UNKNOWN : Value.Signal.TRUE;
                final Value.Signal rowValue = cube.output == 'X'
                        && cubeValue != Value.Signal.ERROR ? Value.Signal.UNKNOWN : cubeValue;
                if (rowValue == Value.Signal.TRUE) {
                    return Value.Signal.TRUE;
                }
                if (rowValue == Value.Signal.ERROR) {
                    sawError = true;
                } else if (rowValue == Value.Signal.UNKNOWN) {
                    sawUnknown = true;
                }
            }
            if (sawError) {
                return Value.Signal.ERROR;
            }
            if (sawUnknown) {
                return Value.Signal.UNKNOWN;
            }
            return Value.Signal.FALSE;
        }

        @Override
        public String toString() {
            return ".names " + String.join(" ", inputs) + " " + output + " rows=" + cubes.size();
        }
    }

    /** One {@code .latch <input> <output> <type> <control> [<init>]} element. */
    public static final class Latch {
        private final String input;
        private final String output;
        private final String type;
        private final String control;
        private final char init;
        private final boolean hasControl;
        private final boolean hasInit;
        private final boolean mlatch;
        private final int line;

        Latch(String input, String output, String type, String control, char init,
                boolean hasControl, boolean hasInit, boolean mlatch, int line) {
            this.input = input;
            this.output = output;
            this.type = type;
            this.control = control == null ? "" : control;
            this.init = init;
            this.hasControl = hasControl;
            this.hasInit = hasInit;
            this.mlatch = mlatch;
            this.line = line;
        }

        public String input() {
            return input;
        }

        public String output() {
            return output;
        }

        public String type() {
            return type;
        }

        public String control() {
            return control;
        }

        public char init() {
            return init;
        }

        public boolean hasControl() {
            return hasControl;
        }

        public boolean hasInit() {
            return hasInit;
        }

        /** True when declared with the {@code .mlatch} alias of {@code .latch}. */
        public boolean isMlatch() {
            return mlatch;
        }

        public int line() {
            return line;
        }

        /** Initial value for the latch output: 0 -> FALSE, 1 -> TRUE, 2/3 -> UNKNOWN. */
        public Value.Signal initialSignal() {
            if (init == '0') {
                return Value.Signal.FALSE;
            }
            if (init == '1') {
                return Value.Signal.TRUE;
            }
            return Value.Signal.UNKNOWN;
        }

        public boolean isConstant() {
            return "high".equals(type) || "low".equals(type);
        }

        @Override
        public String toString() {
            return (mlatch ? ".mlatch " : ".latch ") + input + " " + output + " " + type
                    + (hasControl ? " " + control : "")
                    + (hasInit ? " " + init : "");
        }
    }

    /** One {@code .subckt <model> <formal>=<actual>...} instantiation. */
    public static final class Subcircuit {
        private final String modelName;
        private final List<String> formals;
        private final List<String> actuals;
        private final Map<String, String> bindings;
        private final int line;

        Subcircuit(String modelName, List<String> formals, List<String> actuals, int line) {
            this.modelName = modelName;
            this.formals = List.copyOf(formals);
            this.actuals = List.copyOf(actuals);
            final var map = new LinkedHashMap<String, String>();
            for (var i = 0; i < formals.size(); i++) {
                map.put(formals.get(i), actuals.get(i));
            }
            this.bindings = Collections.unmodifiableMap(map);
            this.line = line;
        }

        public String modelName() {
            return modelName;
        }

        public List<String> formals() {
            return formals;
        }

        public List<String> actuals() {
            return actuals;
        }

        /** Formal-to-actual mapping in declaration order. */
        public Map<String, String> bindings() {
            return bindings;
        }

        public int line() {
            return line;
        }

        @Override
        public String toString() {
            final var out = new StringBuilder(".subckt ").append(modelName);
            for (var i = 0; i < formals.size(); i++) {
                out.append(' ').append(formals.get(i)).append('=').append(actuals.get(i));
            }
            return out.toString();
        }
    }

    /** A declared clock: {@code .clock <name> <period>}. */
    public static final class Clock {
        private final String name;
        private final double period;
        private final int line;

        Clock(String name, double period, int line) {
            this.name = name;
            this.period = period;
            this.line = line;
        }

        public String name() {
            return name;
        }

        public double period() {
            return period;
        }

        public int line() {
            return line;
        }

        public String text() {
            final var periodText = period == Math.rint(period)
                    && Math.abs(period) < 1e15
                    ? Long.toString((long) period) : Double.toString(period);
            return ".clock " + name + " " + periodText;
        }

        @Override
        public String toString() {
            return text();
        }
    }

    /** A declared gate: {@code .gate <name> <inputs...> <output>} (metadata only). */
    public static final class Gate {
        private final String name;
        private final List<String> inputs;
        private final String output;
        private final int line;

        Gate(String name, List<String> inputs, String output, int line) {
            this.name = name;
            this.inputs = List.copyOf(inputs);
            this.output = output;
            this.line = line;
        }

        public String name() {
            return name;
        }

        public List<String> inputs() {
            return inputs;
        }

        public String output() {
            return output;
        }

        public int line() {
            return line;
        }

        public String text() {
            final var out = new StringBuilder(".gate ").append(name);
            for (final var input : inputs) {
                out.append(' ').append(input);
            }
            out.append(' ').append(output);
            return out.toString();
        }

        @Override
        public String toString() {
            return text();
        }
    }

    /**
     * One FSM-related directive or block. Block items represent {@code .start_kiss} ...
     * {@code .end_kiss}; directives represent {@code .exdc}, {@code .encode}, {@code .code},
     * {@code .default_input_arrangement}, or {@code .i/.o/.p/.s/.r} outside a kiss block.
     */
    public static final class FsmItem {
        private final String command;
        private final List<String> args;
        private final List<String> bodyLines;
        private final boolean block;
        private final int line;

        FsmItem(String command, List<String> args, List<String> bodyLines, boolean block,
                int line) {
            this.command = command;
            this.args = List.copyOf(args);
            this.bodyLines = List.copyOf(bodyLines);
            this.block = block;
            this.line = line;
        }

        /** Lower-case command including the leading dot. */
        public String command() {
            return command;
        }

        public List<String> args() {
            return args;
        }

        public List<String> bodyLines() {
            return bodyLines;
        }

        public boolean isBlock() {
            return block;
        }

        public int line() {
            return line;
        }

        public String text() {
            final var out = new StringBuilder(command);
            for (final var arg : args) {
                out.append(' ').append(arg);
            }
            if (!block) {
                return out.toString();
            }
            out.append('\n');
            for (final var bodyLine : bodyLines) {
                out.append(bodyLine).append('\n');
            }
            out.append(".end_kiss");
            return out.toString();
        }

        @Override
        public String toString() {
            return text();
        }
    }

    /** One {@code .exdc [<args...>]} don't-care context with its scoped {@code .names} networks. */
    public static final class ExdcBlock {
        private final List<String> args;
        private final List<Node> nodes;
        private final int line;

        ExdcBlock(List<String> args, List<Node> nodes, int line) {
            this.args = List.copyOf(args);
            this.nodes = List.copyOf(nodes);
            this.line = line;
        }

        public List<String> args() {
            return args;
        }

        public List<Node> nodes() {
            return nodes;
        }

        public int line() {
            return line;
        }

        public List<String> outputs() {
            final var out = new ArrayList<String>();
            for (final var node : nodes) {
                if (!out.contains(node.output)) {
                    out.add(node.output);
                }
            }
            return Collections.unmodifiableList(out);
        }

        public String text() {
            final var out = new StringBuilder(".exdc");
            for (final var arg : args) {
                out.append(' ').append(arg);
            }
            for (final var node : nodes) {
                out.append('\n');
                out.append(".names");
                for (final var input : node.inputs) {
                    out.append(' ').append(input);
                }
                out.append(' ').append(node.output).append('\n');
                final var cubes = new ArrayList<Cube>(node.cubes);
                cubes.sort(Comparator.comparing(Cube::pattern)
                        .thenComparing(Cube::outputChar));
                for (final var cube : cubes) {
                    if (node.inputs.isEmpty()) {
                        out.append(cube.outputChar()).append('\n');
                    } else {
                        out.append(cube.pattern()).append(' ')
                                .append(cube.outputChar()).append('\n');
                    }
                }
            }
            return out.toString();
        }

        @Override
        public String toString() {
            return text();
        }
    }

    /** One row of a KISS transition table. */
    public static final class FsmTransition {
        private final String inputPattern;
        private final String currentState;
        private final String nextState;
        private final String outputPattern;
        private final int line;

        FsmTransition(String inputPattern, String currentState, String nextState,
                String outputPattern, int line) {
            this.inputPattern = inputPattern;
            this.currentState = currentState;
            this.nextState = nextState;
            this.outputPattern = outputPattern;
            this.line = line;
        }

        public String inputPattern() {
            return inputPattern;
        }

        public String currentState() {
            return currentState;
        }

        public String nextState() {
            return nextState;
        }

        public String outputPattern() {
            return outputPattern;
        }

        public int line() {
            return line;
        }

        @Override
        public String toString() {
            return inputPattern + " " + currentState + " " + nextState + " "
                    + outputPattern;
        }
    }

    /** Structured representation of one {@code .start_kiss} ... {@code .end_kiss} block. */
    public static final class FsmSpec {
        private final int inputCount;
        private final int outputCount;
        private final int declaredProductCount;
        private final int declaredStateCount;
        private final boolean hasProductCount;
        private final boolean hasStateCount;
        private final List<String> resetStates;
        private final List<String> inputSignals;
        private final List<String> outputSignals;
        private final List<String> stateNames;
        private final List<FsmTransition> transitions;
        private final int line;
        private String error;

        FsmSpec(int inputCount, int outputCount, int declaredProductCount,
                int declaredStateCount, boolean hasProductCount, boolean hasStateCount,
                List<String> resetStates, List<String> inputSignals,
                List<String> outputSignals, List<String> stateNames,
                List<FsmTransition> transitions, int line, String error) {
            this.inputCount = inputCount;
            this.outputCount = outputCount;
            this.declaredProductCount = declaredProductCount;
            this.declaredStateCount = declaredStateCount;
            this.hasProductCount = hasProductCount;
            this.hasStateCount = hasStateCount;
            this.resetStates = List.copyOf(resetStates);
            this.inputSignals = List.copyOf(inputSignals);
            this.outputSignals = List.copyOf(outputSignals);
            this.stateNames = List.copyOf(stateNames);
            this.transitions = List.copyOf(transitions);
            this.line = line;
            this.error = error;
        }

        public int inputCount() {
            return inputCount;
        }

        public int outputCount() {
            return outputCount;
        }

        public int declaredProductCount() {
            return declaredProductCount;
        }

        public int declaredStateCount() {
            return declaredStateCount;
        }

        public boolean hasProductCount() {
            return hasProductCount;
        }

        public boolean hasStateCount() {
            return hasStateCount;
        }

        public List<String> resetStates() {
            return resetStates;
        }

        public List<String> inputSignals() {
            return inputSignals;
        }

        public List<String> outputSignals() {
            return outputSignals;
        }

        public List<String> stateNames() {
            return stateNames;
        }

        public List<FsmTransition> transitions() {
            return transitions;
        }

        public int line() {
            return line;
        }

        public String error() {
            return error;
        }

        public boolean valid() {
            return error == null;
        }
    }

    /** An unrecognized dot directive preserved verbatim for round-tripping. */
    public static final class UnknownDirective {
        private final String text;
        private final int line;

        UnknownDirective(String text, int line) {
            this.text = text;
            this.line = line;
        }

        public String text() {
            return text;
        }

        public int line() {
            return line;
        }

        @Override
        public String toString() {
            return text;
        }
    }

    /** Callback used by {@link #flatten(ModelResolver)} to look up referenced models. */
    @FunctionalInterface
    public interface ModelResolver {
        BlifModel resolveModel(String modelName);
    }

    /** Mutable latch state snapshot used by {@link #step}. */
    public static final class SequentialState {
        private Map<String, Value.Signal> latchValues;
        private Map<String, Value.Signal> previousControls;

        SequentialState(Map<String, Value.Signal> latchValues,
                Map<String, Value.Signal> previousControls) {
            this.latchValues = new LinkedHashMap<>(latchValues);
            this.previousControls = new LinkedHashMap<>(previousControls);
        }

        public Map<String, Value.Signal> latchValues() {
            return Collections.unmodifiableMap(latchValues);
        }

        public Value.Signal latchValue(String output) {
            return latchValues.getOrDefault(output, Value.Signal.UNKNOWN);
        }

        public Value.Signal previousControl(String output) {
            return previousControls.getOrDefault(output, Value.Signal.UNKNOWN);
        }

        public SequentialState copy() {
            return new SequentialState(latchValues, previousControls);
        }
    }

    private final String modelName;
    private final List<String> inputNames;
    private final List<String> outputNames;
    private final List<String> nodeOrder;
    private final List<Node> nodes;
    private final List<Latch> latches;
    private final List<Subcircuit> subcircuits;
    private final List<Clock> clocks;
    private final List<Gate> gates;
    private final List<FsmItem> fsmItems;
    private final List<ExdcBlock> exdcBlocks;
    private final List<UnknownDirective> unknownDirectives;
    private final List<String> comments;
    private final List<String> diagnostics;
    private final String parseError;

    private BlifModel(String modelName, List<String> inputNames, List<String> outputNames,
            List<String> nodeOrder, List<Node> nodes, List<Latch> latches,
            List<Subcircuit> subcircuits, List<Clock> clocks, List<Gate> gates,
            List<FsmItem> fsmItems, List<ExdcBlock> exdcBlocks,
            List<UnknownDirective> unknownDirectives, List<String> comments,
            List<String> diagnostics, String parseError) {
        this.modelName = modelName == null ? "" : modelName;
        this.inputNames = List.copyOf(inputNames);
        this.outputNames = List.copyOf(outputNames);
        this.nodeOrder = List.copyOf(nodeOrder);
        this.nodes = List.copyOf(nodes);
        this.latches = List.copyOf(latches);
        this.subcircuits = List.copyOf(subcircuits);
        this.clocks = List.copyOf(clocks);
        this.gates = List.copyOf(gates);
        this.fsmItems = List.copyOf(fsmItems);
        this.exdcBlocks = List.copyOf(exdcBlocks);
        this.unknownDirectives = List.copyOf(unknownDirectives);
        this.comments = List.copyOf(comments);
        this.diagnostics = List.copyOf(diagnostics);
        this.parseError = parseError;
    }

    private static BlifModel invalid(String message) {
        return new BlifModel("", List.of(), List.of(), List.of(), List.of(), List.of(),
                List.of(), List.of(), List.of(), List.of(), List.of(), List.of(), List.of(),
                List.of(message), message);
    }

    /**
     * Parses BLIF source, returning a model whose {@link #parseError()} is non-null when invalid.
     */
    public static BlifModel parse(String source) {
        try {
            return parseInternal(source);
        } catch (IllegalArgumentException exception) {
            return invalid(exception.getMessage());
        }
    }

    /** Parses BLIF source, throwing {@link IllegalArgumentException} when invalid. */
    public static BlifModel parseStrict(String source) {
        final var model = parse(source);
        if (model.parseError != null) {
            throw new IllegalArgumentException(model.parseError);
        }
        return model;
    }

    public String modelName() {
        return modelName;
    }

    public String name() {
        return modelName;
    }

    public List<String> inputNames() {
        return inputNames;
    }

    public List<String> outputNames() {
        return outputNames;
    }

    public List<Node> nodes() {
        return nodes;
    }

    public List<Latch> latches() {
        return latches;
    }

    public List<Subcircuit> subcircuits() {
        return subcircuits;
    }

    public List<Clock> clocks() {
        return clocks;
    }

    /** Returns the clock with the given signal name, or null when none is declared. */
    public Clock clock(String clockName) {
        for (final var clock : clocks) {
            if (clock.name.equals(clockName)) {
                return clock;
            }
        }
        return null;
    }

    public List<Gate> gates() {
        return gates;
    }

    /** All FSM directives and kiss blocks in source order. */
    public List<FsmItem> fsmItems() {
        return fsmItems;
    }

    /** Only {@code .start_kiss} ... {@code .end_kiss} blocks. */
    public List<FsmItem> fsmBlocks() {
        final var blocks = new ArrayList<FsmItem>();
        for (final var item : fsmItems) {
            if (item.isBlock()) {
                blocks.add(item);
            }
        }
        return Collections.unmodifiableList(blocks);
    }

    /** Only standalone FSM directives (including {@code .exdc}). */
    public List<FsmItem> fsmDirectives() {
        final var directives = new ArrayList<FsmItem>();
        for (final var item : fsmItems) {
            if (!item.isBlock()) {
                directives.add(item);
            }
        }
        return Collections.unmodifiableList(directives);
    }

    public List<FsmItem> exdcDirectives() {
        final var result = new ArrayList<FsmItem>();
        for (final var item : fsmItems) {
            if (!item.isBlock() && ".exdc".equals(item.command)) {
                result.add(item);
            }
        }
        return Collections.unmodifiableList(result);
    }

    /** Parsed {@code .exdc} blocks in source order. */
    public List<ExdcBlock> exdcBlocks() {
        return exdcBlocks;
    }

    /** Unique output signal names of all parsed exdc networks, in source order. */
    public List<String> exdcOutputs() {
        final var result = new ArrayList<String>();
        for (final var block : exdcBlocks) {
            for (final var output : block.outputs()) {
                if (!result.contains(output)) {
                    result.add(output);
                }
            }
        }
        return Collections.unmodifiableList(result);
    }

    /** Synthesis/evaluation diagnostics gathered during parsing or synthesis. */
    public List<String> diagnostics() {
        return diagnostics;
    }

    /** Alias of {@link #diagnostics()}. */
    public List<String> warnings() {
        return diagnostics;
    }

    public List<UnknownDirective> unknownDirectives() {
        return unknownDirectives;
    }

    public List<String> comments() {
        return comments;
    }

    public boolean hasLatches() {
        return !latches.isEmpty();
    }

    public boolean hasClock() {
        return !clocks.isEmpty();
    }

    public boolean hasGates() {
        return !gates.isEmpty();
    }

    public boolean hasFsm() {
        return !fsmItems.isEmpty();
    }

    public boolean hasSubcircuits() {
        return !subcircuits.isEmpty();
    }

    public boolean sequential() {
        return !latches.isEmpty();
    }

    public String parseError() {
        return parseError;
    }

    public boolean valid() {
        return parseError == null;
    }

    public List<String> limitations() {
        return LIMITATIONS;
    }

    public Set<String> signalNames() {
        final var names = new LinkedHashSet<String>();
        names.addAll(inputNames);
        names.addAll(outputNames);
        for (final var node : nodes) {
            names.add(node.output);
            names.addAll(node.inputs);
        }
        for (final var latch : latches) {
            names.add(latch.input);
            names.add(latch.output);
            if (latch.hasControl && !"NIL".equalsIgnoreCase(latch.control)) {
                names.add(latch.control);
            }
        }
        for (final var sub : subcircuits) {
            names.addAll(sub.actuals);
        }
        for (final var clock : clocks) {
            names.add(clock.name);
        }
        for (final var gate : gates) {
            names.addAll(gate.inputs);
            names.add(gate.output);
        }
        for (final var block : exdcBlocks) {
            for (final var node : block.nodes) {
                names.add(node.output);
                names.addAll(node.inputs);
            }
        }
        return Collections.unmodifiableSet(names);
    }

    /**
     * Evaluates all signals of a valid model from input signal values. Missing input values and
     * undriven intermediate nets are UNKNOWN; uncovered outputs default to FALSE (logic 0).
     *
     * <p>For sequential models the latch outputs default to their initial values unless the
     * input map explicitly supplies a value for the latch output net. Use
     * {@link #evaluateSignals(Map, SequentialState)} and {@link #step} for stateful simulation.
     */
    public Map<String, Value.Signal> evaluateSignals(Map<String, Value.Signal> inputValues) {
        if (!subcircuits.isEmpty()) {
            throw new IllegalStateException("model '" + modelName
                    + "' has unresolved .subckt references; flatten it before evaluation");
        }
        final var latchState = new LinkedHashMap<String, Value.Signal>();
        for (final var latch : latches) {
            Value.Signal supplied = null;
            if (inputValues != null && inputValues.containsKey(latch.output)) {
                supplied = inputValues.get(latch.output);
            }
            latchState.put(latch.output, supplied == null
                    ? effectiveInitial(latch) : supplied);
        }
        return evaluateInternal(inputValues, latchState);
    }

    /** Evaluates combinational signals using latch outputs from the given state snapshot. */
    public Map<String, Value.Signal> evaluateSignals(Map<String, Value.Signal> inputValues,
            SequentialState state) {
        if (!subcircuits.isEmpty()) {
            throw new IllegalStateException("model '" + modelName
                    + "' has unresolved .subckt references; flatten it before evaluation");
        }
        if (state == null) {
            return evaluateSignals(inputValues);
        }
        final var latchState = new LinkedHashMap<String, Value.Signal>();
        for (final var latch : latches) {
            if (latch.isConstant()) {
                latchState.put(latch.output, constantValue(latch));
            } else {
                latchState.put(latch.output,
                        state.latchValues.getOrDefault(latch.output, latch.initialSignal()));
            }
        }
        return evaluateInternal(inputValues, latchState);
    }

    /** Returns the initial latch state snapshot (all latch outputs at their init values). */
    public SequentialState initialState() {
        final var values = new LinkedHashMap<String, Value.Signal>();
        final var controls = new LinkedHashMap<String, Value.Signal>();
        for (final var latch : latches) {
            values.put(latch.output, effectiveInitial(latch));
            controls.put(latch.output, Value.Signal.UNKNOWN);
        }
        return new SequentialState(values, controls);
    }

    /**
     * Advances the sequential model by one simulation step. Combinational logic is evaluated
     * with the current latch state to obtain latch inputs/controls, each latch next state is
     * computed according to its type, the state snapshot is updated in place, and the returned
     * map is the combinational evaluation using the new latch state. A null clock is UNKNOWN.
     */
    public Map<String, Value.Signal> step(Map<String, Value.Signal> inputValues,
            SequentialState state, Value.Signal clock) {
        if (!subcircuits.isEmpty()) {
            throw new IllegalStateException("model '" + modelName
                    + "' has unresolved .subckt references; flatten it before evaluation");
        }
        if (state == null) {
            throw new IllegalArgumentException("state must not be null");
        }
        final var currentLatches = new LinkedHashMap<String, Value.Signal>();
        for (final var latch : latches) {
            if (latch.isConstant()) {
                currentLatches.put(latch.output, constantValue(latch));
            } else {
                currentLatches.put(latch.output,
                        state.latchValues.getOrDefault(latch.output, latch.initialSignal()));
            }
        }
        final var env = evaluateInternal(inputValues, currentLatches);
        final var nextLatches = new LinkedHashMap<String, Value.Signal>();
        final var nextControls = new LinkedHashMap<String, Value.Signal>();
        for (final var latch : latches) {
            final var data = env.getOrDefault(latch.input, Value.Signal.UNKNOWN);
            final Value.Signal control = resolveControl(latch, env, clock);
            final var oldQ = currentLatches.getOrDefault(latch.output, latch.initialSignal());
            final Value.Signal previous = state.previousControls.getOrDefault(
                    latch.output, Value.Signal.UNKNOWN);
            final Value.Signal next = nextLatchValue(latch, data, control, previous, oldQ);
            nextLatches.put(latch.output, next);
            nextControls.put(latch.output, control);
        }
        state.latchValues = nextLatches;
        state.previousControls = nextControls;
        return evaluateInternal(inputValues, state.latchValues);
    }

    /** Alias of {@link #step(Map, SequentialState, Value.Signal)} with a boolean clock. */
    public Map<String, Value.Signal> step(Map<String, Value.Signal> inputValues,
            SequentialState state, boolean clockHigh) {
        return step(inputValues, state,
                clockHigh ? Value.Signal.TRUE : Value.Signal.FALSE);
    }

    /**
     * Advances the model by one deterministic full cycle of the single clock declared with
     * {@code .clock <name> <period>}. The declared clock net is driven low for one step and then
     * high for one step (rising edge at the second step); both explicit clock values and the
     * declared clock signal net are supplied to latches controlled by that clock.
     */
    public Map<String, Value.Signal> stepClock(Map<String, Value.Signal> inputValues,
            SequentialState state) {
        if (clocks.size() != 1) {
            throw new IllegalStateException("stepClock requires exactly one .clock declaration, found "
                    + clocks.size());
        }
        final var clockName = clocks.get(0).name;
        final var lowInputs = new LinkedHashMap<String, Value.Signal>();
        if (inputValues != null) {
            lowInputs.putAll(inputValues);
        }
        lowInputs.put(clockName, Value.Signal.FALSE);
        step(lowInputs, state, Value.Signal.FALSE);
        final var highInputs = new LinkedHashMap<String, Value.Signal>(lowInputs);
        highInputs.put(clockName, Value.Signal.TRUE);
        return step(highInputs, state, Value.Signal.TRUE);
    }

    /** Convenience overload of {@link #stepClock(Map, SequentialState)} with no input values. */
    public Map<String, Value.Signal> stepClock(SequentialState state) {
        return stepClock(Map.of(), state);
    }

    private static Value.Signal resolveControl(Latch latch, Map<String, Value.Signal> env,
            Value.Signal clock) {
        if (latch.hasControl && !"NIL".equalsIgnoreCase(latch.control)) {
            return env.getOrDefault(latch.control, Value.Signal.UNKNOWN);
        }
        return clock == null ? Value.Signal.UNKNOWN : clock;
    }

    private static Value.Signal nextLatchValue(Latch latch, Value.Signal data,
            Value.Signal control, Value.Signal previous, Value.Signal oldQ) {
        switch (latch.type) {
            case "high":
                return Value.Signal.TRUE;
            case "low":
                return Value.Signal.FALSE;
            case "as":
                return data;
            case "ah":
                return control == Value.Signal.TRUE ? data : oldQ;
            case "al":
                return control == Value.Signal.FALSE ? data : oldQ;
            case "re":
                return previous == Value.Signal.FALSE && control == Value.Signal.TRUE
                        ? data : oldQ;
            case "fe":
                return previous == Value.Signal.TRUE && control == Value.Signal.FALSE
                        ? data : oldQ;
            default:
                return oldQ;
        }
    }

    private static Value.Signal constantValue(Latch latch) {
        return "high".equals(latch.type) ? Value.Signal.TRUE : Value.Signal.FALSE;
    }

    private static Value.Signal effectiveInitial(Latch latch) {
        if (latch.isConstant()) {
            return constantValue(latch);
        }
        return latch.initialSignal();
    }

    private Map<String, Value.Signal> evaluateInternal(Map<String, Value.Signal> inputValues,
            Map<String, Value.Signal> latchState) {
        final var env = new LinkedHashMap<String, Value.Signal>();
        for (final var input : inputNames) {
            final Value.Signal supplied = inputValues == null ? null : inputValues.get(input);
            env.put(input, supplied == null ? Value.Signal.UNKNOWN : supplied);
        }
        for (final var latch : latches) {
            env.put(latch.output, latchState.getOrDefault(latch.output,
                    effectiveInitial(latch)));
        }
        for (final var node : nodes) {
            env.put(node.output, Value.Signal.UNKNOWN);
        }
        final int maxIterations = Math.max(16, Math.min(4096, nodes.size() * 8 + 32));
        for (var iteration = 0; iteration < maxIterations; iteration++) {
            var changed = false;
            for (final var node : nodes) {
                final var next = node.evaluate(env);
                final var previous = env.get(node.output);
                if (previous != next) {
                    env.put(node.output, next);
                    changed = true;
                }
            }
            if (!changed) {
                break;
            }
        }
        for (final var output : outputNames) {
            env.putIfAbsent(output, Value.Signal.FALSE);
        }
        return env;
    }

    /** Extracts the first {@code .start_kiss} block as a structured {@link FsmSpec}, or null. */
    public FsmSpec extractFsm() {
        for (final var item : fsmItems) {
            if (item.isBlock()) {
                return parseFsmSpec(item);
            }
        }
        return null;
    }

    /** Extracts every {@code .start_kiss} block as structured {@link FsmSpec} values. */
    public List<FsmSpec> extractFsms() {
        final var result = new ArrayList<FsmSpec>();
        for (final var item : fsmItems) {
            if (item.isBlock()) {
                result.add(parseFsmSpec(item));
            }
        }
        return Collections.unmodifiableList(result);
    }

    private static FsmSpec parseFsmSpec(FsmItem item) {
        var inputCount = 0;
        var outputCount = 0;
        var productCount = 0;
        var stateCount = 0;
        var hasProductCount = false;
        var hasStateCount = false;
        var sawInputs = false;
        var sawOutputs = false;
        final var resetStates = new ArrayList<String>();
        final var inputSignals = new ArrayList<String>();
        final var outputSignals = new ArrayList<String>();
        final var transitions = new ArrayList<FsmTransition>();
        final var stateNames = new ArrayList<String>();
        final var stateSet = new LinkedHashSet<String>();
        final var seenRows = new LinkedHashSet<String>();
        String error = null;
        for (final var bodyLine : item.bodyLines) {
            final var tokens = bodyLine.trim().split("\\s+");
            if (tokens.length == 0 || tokens[0].isEmpty()) {
                continue;
            }
            if (tokens[0].startsWith(".")) {
                final var cmd = tokens[0].toLowerCase(java.util.Locale.ROOT);
                switch (cmd) {
                    case ".i" -> {
                        if (tokens.length != 2 || !tokens[1].matches("[0-9]+")) {
                            if (error == null) {
                                error = ".i requires one non-negative integer";
                            }
                        } else {
                            inputCount = Integer.parseInt(tokens[1]);
                            sawInputs = true;
                        }
                    }
                    case ".o" -> {
                        if (tokens.length != 2 || !tokens[1].matches("[0-9]+")) {
                            if (error == null) {
                                error = ".o requires one non-negative integer";
                            }
                        } else {
                            outputCount = Integer.parseInt(tokens[1]);
                            sawOutputs = true;
                        }
                    }
                    case ".p" -> {
                        if (tokens.length != 2 || !tokens[1].matches("[0-9]+")) {
                            if (error == null) {
                                error = ".p requires one non-negative integer";
                            }
                        } else {
                            productCount = Integer.parseInt(tokens[1]);
                            hasProductCount = true;
                        }
                    }
                    case ".s" -> {
                        if (tokens.length != 2 || !tokens[1].matches("[0-9]+")) {
                            if (error == null) {
                                error = ".s requires one non-negative integer";
                            }
                        } else {
                            stateCount = Integer.parseInt(tokens[1]);
                            hasStateCount = true;
                        }
                    }
                    case ".r" -> {
                        if (tokens.length < 2) {
                            if (error == null) {
                                error = ".r requires at least one state name";
                            }
                        } else {
                            for (var t = 1; t < tokens.length; t++) {
                                resetStates.add(tokens[t]);
                            }
                        }
                    }
                    case ".ilb" -> {
                        inputSignals.clear();
                        for (var t = 1; t < tokens.length; t++) {
                            inputSignals.add(tokens[t]);
                        }
                    }
                    case ".ob" -> {
                        outputSignals.clear();
                        for (var t = 1; t < tokens.length; t++) {
                            outputSignals.add(tokens[t]);
                        }
                    }
                    case ".end_kiss" -> {
                    }
                    default -> {
                        if (error == null) {
                            error = "unsupported KISS directive '" + tokens[0] + "'";
                        }
                    }
                }
                continue;
            }
            if (tokens.length != 4) {
                if (error == null) {
                    error = "KISS transition row must have 4 fields "
                            + "(<input> <present-state> <next-state> <output>): " + bodyLine;
                }
                continue;
            }
            final var inputPattern = tokens[0];
            final var currentState = tokens[1];
            final var nextState = tokens[2];
            final var outputPattern = tokens[3];
            if (sawInputs && inputPattern.length() != inputCount) {
                if (error == null) {
                    error = "KISS input pattern '" + inputPattern + "' has width "
                            + inputPattern.length() + ", expected " + inputCount;
                }
            }
            for (var c = 0; c < inputPattern.length(); c++) {
                final char ch = inputPattern.charAt(c);
                if (ch != '0' && ch != '1' && ch != '-') {
                    if (error == null) {
                        error = "KISS input pattern '" + inputPattern
                                + "' contains invalid character '" + ch + "'";
                    }
                }
            }
            if (sawOutputs && outputPattern.length() != outputCount) {
                if (error == null) {
                    error = "KISS output pattern '" + outputPattern + "' has width "
                            + outputPattern.length() + ", expected " + outputCount;
                }
            }
            for (var c = 0; c < outputPattern.length(); c++) {
                final char ch = outputPattern.charAt(c);
                if (ch != '0' && ch != '1' && ch != '-') {
                    if (error == null) {
                        error = "KISS output pattern '" + outputPattern
                                + "' contains invalid character '" + ch + "'";
                    }
                }
            }
            final var rowKey = inputPattern + "|" + currentState;
            if (!seenRows.add(rowKey) && error == null) {
                error = "duplicate KISS transition for input '" + inputPattern
                        + "' in state '" + currentState + "'";
            }
            if (stateSet.add(currentState)) {
                stateNames.add(currentState);
            }
            if (stateSet.add(nextState)) {
                stateNames.add(nextState);
            }
            transitions.add(new FsmTransition(inputPattern, currentState, nextState,
                    outputPattern, item.line()));
        }
        if (!sawInputs && error == null) {
            error = "KISS block is missing .i <inputs>";
        }
        if (!sawOutputs && error == null) {
            error = "KISS block is missing .o <outputs>";
        }
        if (hasProductCount && transitions.size() != productCount && error == null) {
            error = ".p declares " + productCount + " transitions but "
                    + transitions.size() + " rows were found";
        }
        for (final var reset : resetStates) {
            if (stateSet.add(reset)) {
                stateNames.add(reset);
            }
        }
        if (hasStateCount && stateNames.size() != stateCount && error == null) {
            error = ".s declares " + stateCount + " states but "
                    + stateNames.size() + " states were found";
        }
        if (stateNames.isEmpty() && error == null) {
            error = "KISS block has no states or transitions";
        }
        if (inputSignals.size() > 0 && sawInputs && inputSignals.size() != inputCount
                && error == null) {
            error = ".ilb lists " + inputSignals.size() + " inputs, expected " + inputCount;
        }
        if (outputSignals.size() > 0 && sawOutputs && outputSignals.size() != outputCount
                && error == null) {
            error = ".ob lists " + outputSignals.size() + " outputs, expected "
                    + outputCount;
        }
        return new FsmSpec(inputCount, outputCount, productCount, stateCount,
                hasProductCount, hasStateCount, resetStates, inputSignals,
                outputSignals, stateNames, transitions, item.line(), error);
    }

    private static String uniqueSignal(String base, Set<String> used) {
        var candidate = base;
        var suffix = 0;
        while (!used.add(candidate)) {
            suffix++;
            candidate = base + suffix;
        }
        return candidate;
    }

    private static String stateCode(int index, int width) {
        final var bits = new StringBuilder();
        for (var b = width - 1; b >= 0; b--) {
            bits.append(((index >> b) & 1) != 0 ? '1' : '0');
        }
        return bits.toString();
    }

    /**
     * Synthesizes the first {@code .start_kiss} block into a binary-state-encoded sequential
     * model: one {@code re} latch per state bit (control NIL, reset state as initial value),
     * and {@code .names} covers for each next-state bit and each output bit derived from the
     * KISS transition rows. Inputs are the FSM input signals and outputs are the FSM output
     * signals. Throws when the block is missing or invalid.
     */
    public BlifModel synthesizeFsm() {
        if (parseError != null) {
            throw new IllegalStateException("cannot synthesize FSM from invalid model: "
                    + parseError);
        }
        final var spec = extractFsm();
        if (spec == null) {
            throw new IllegalArgumentException("model '" + modelName
                    + "' has no .start_kiss block to synthesize");
        }
        if (!spec.valid()) {
            throw new IllegalArgumentException("invalid .start_kiss block: " + spec.error());
        }
        final var newDiagnostics = new ArrayList<String>(diagnostics);
        final var states = spec.stateNames;
        final var stateCount = states.size();
        final var width = stateCount <= 1 ? 1 : 32 - Integer.numberOfLeadingZeros(stateCount - 1);
        if (width > 16) {
            throw new IllegalArgumentException("FSM has " + stateCount
                    + " states, exceeding the supported 65536-state synthesis bound");
        }
        final var stateIndex = new LinkedHashMap<String, Integer>();
        for (var i = 0; i < stateCount; i++) {
            stateIndex.put(states.get(i), i);
        }
        final var usedNets = new LinkedHashSet<String>();
        final var fsmInputs = new ArrayList<String>();
        for (var i = 0; i < spec.inputCount; i++) {
            final String base = i < spec.inputSignals.size()
                    ? spec.inputSignals.get(i) : "in" + i;
            fsmInputs.add(uniqueSignal(base, usedNets));
        }
        final var fsmOutputs = new ArrayList<String>();
        for (var i = 0; i < spec.outputCount; i++) {
            final String base = i < spec.outputSignals.size()
                    ? spec.outputSignals.get(i) : "out" + i;
            fsmOutputs.add(uniqueSignal(base, usedNets));
        }
        final var stateNets = new ArrayList<String>();
        final var nextStateNets = new ArrayList<String>();
        for (var b = 0; b < width; b++) {
            stateNets.add(uniqueSignal("$state" + b, usedNets));
        }
        for (var b = 0; b < width; b++) {
            nextStateNets.add(uniqueSignal("$next_state" + b, usedNets));
        }
        final var coverInputs = new ArrayList<String>(fsmInputs);
        coverInputs.addAll(stateNets);
        final var nextPatterns = new ArrayList<List<String>>();
        final var outputPatterns = new ArrayList<List<String>>();
        for (var b = 0; b < width; b++) {
            nextPatterns.add(new ArrayList<String>());
        }
        for (var o = 0; o < spec.outputCount; o++) {
            outputPatterns.add(new ArrayList<String>());
        }
        for (final var transition : spec.transitions) {
            final Integer currentIndex = stateIndex.get(transition.currentState());
            final Integer nextIndex = stateIndex.get(transition.nextState());
            if (currentIndex == null || nextIndex == null) {
                continue;
            }
            final var stateBits = stateCode(currentIndex, width);
            final var nextBits = stateCode(nextIndex, width);
            final var pattern = transition.inputPattern() + stateBits;
            for (var b = 0; b < width; b++) {
                if (nextBits.charAt(b) == '1'
                        && !nextPatterns.get(b).contains(pattern)) {
                    nextPatterns.get(b).add(pattern);
                }
            }
            for (var o = 0; o < spec.outputCount; o++) {
                if (transition.outputPattern().charAt(o) == '1'
                        && !outputPatterns.get(o).contains(pattern)) {
                    outputPatterns.get(o).add(pattern);
                }
            }
        }
        final var newNodes = new ArrayList<Node>();
        final var newOrder = new ArrayList<String>();
        for (var b = 0; b < width; b++) {
            final var cubes = new ArrayList<Cube>();
            for (final var pattern : nextPatterns.get(b)) {
                cubes.add(new Cube(pattern, '1'));
            }
            newNodes.add(new Node(nextStateNets.get(b), coverInputs, cubes));
            newOrder.add(nextStateNets.get(b));
        }
        for (var o = 0; o < spec.outputCount; o++) {
            final var cubes = new ArrayList<Cube>();
            for (final var pattern : outputPatterns.get(o)) {
                cubes.add(new Cube(pattern, '1'));
            }
            newNodes.add(new Node(fsmOutputs.get(o), coverInputs, cubes));
            newOrder.add(fsmOutputs.get(o));
        }
        final var resetName = spec.resetStates.isEmpty()
                ? states.get(0) : spec.resetStates.get(0);
        var resetIndex = 0;
        final Integer resolvedReset = stateIndex.get(resetName);
        if (resolvedReset != null) {
            resetIndex = resolvedReset;
        }
        final var resetBits = stateCode(resetIndex, width);
        final var newLatches = new ArrayList<Latch>();
        for (var b = 0; b < width; b++) {
            newLatches.add(new Latch(nextStateNets.get(b), stateNets.get(b), "re", "NIL",
                    resetBits.charAt(b), true, true, false, spec.line()));
        }
        final var clockUsed = new LinkedHashSet<String>(usedNets);
        final var clockName = uniqueSignal("clk", clockUsed);
        final var newClocks = new ArrayList<Clock>();
        newClocks.add(new Clock(clockName, 1, spec.line()));
        newDiagnostics.add("fsm: synthesized " + stateCount + " state(s) using " + width
                + " binary state bit(s), reset state '" + resetName
                + "' (no one-hot encoding; incomplete/overlapping rows use default-0 semantics)");
        final var synthName = modelName.isEmpty() ? "fsm" : modelName;
        return new BlifModel(synthName, fsmInputs, fsmOutputs, newOrder, newNodes,
                newLatches, List.of(), newClocks, List.of(), fsmItems, exdcBlocks,
                unknownDirectives, comments, newDiagnostics, null);
    }

    /**
     * Resolves and flattens this model when it has no {@code .subckt} references. Models with
     * subcircuits require {@link #flatten(Map)} or {@link #flatten(ModelResolver)}.
     */
    public BlifModel flatten() {
        if (parseError != null) {
            throw new IllegalStateException("cannot flatten invalid model: " + parseError);
        }
        if (subcircuits.isEmpty()) {
            return this;
        }
        throw new IllegalArgumentException("model '" + modelName
                + "' contains .subckt references; use flatten(Map) or flatten(ModelResolver)");
    }

    /** Flattens all {@code .subckt} instances using models looked up by model name. */
    public BlifModel flatten(Map<String, BlifModel> models) {
        if (models == null) {
            throw new IllegalArgumentException("models must not be null");
        }
        return flatten(modelName -> models.get(modelName));
    }

    /** Flattens all {@code .subckt} instances using the callback resolver. */
    public BlifModel flatten(ModelResolver resolver) {
        if (parseError != null) {
            throw new IllegalStateException("cannot flatten invalid model: " + parseError);
        }
        if (subcircuits.isEmpty()) {
            return this;
        }
        if (resolver == null) {
            throw new IllegalArgumentException("resolver must not be null");
        }
        final var ctx = new FlattenContext(resolver);
        ctx.stack.add(modelName);
        expandInto(ctx, this, UnaryOperator.identity(), "");
        final var order = new ArrayList<String>();
        for (final var node : ctx.nodes) {
            order.add(node.output);
        }
        return new BlifModel(modelName, inputNames, outputNames, order, ctx.nodes,
                ctx.latches, List.of(), clocks, gates, fsmItems, exdcBlocks,
                unknownDirectives, comments, diagnostics, null);
    }

    private static final class FlattenContext {
        final ModelResolver resolver;
        final List<Node> nodes = new ArrayList<>();
        final List<Latch> latches = new ArrayList<>();
        final Set<String> driven = new LinkedHashSet<>();
        final Set<String> stack = new LinkedHashSet<>();

        FlattenContext(ModelResolver resolver) {
            this.resolver = resolver;
        }
    }

    private static String renameNet(String net, UnaryOperator<String> rename) {
        return rename.apply(net);
    }

    private static void expandInto(FlattenContext ctx, BlifModel source,
            UnaryOperator<String> rename, String prefix) {
        for (final var node : source.nodes) {
            final var out = renameNet(node.output, rename);
            if (!ctx.driven.add(out)) {
                throw new IllegalArgumentException("flatten: duplicate driver for signal '"
                        + out + "'");
            }
            final var inputs = new ArrayList<String>();
            for (final var in : node.inputs) {
                inputs.add(renameNet(in, rename));
            }
            ctx.nodes.add(new Node(out, inputs, node.cubes));
        }
        for (final var latch : source.latches) {
            final var out = renameNet(latch.output, rename);
            if (!ctx.driven.add(out)) {
                throw new IllegalArgumentException("flatten: duplicate driver for signal '"
                        + out + "'");
            }
            final var in = renameNet(latch.input, rename);
            final var control = latch.hasControl && !"NIL".equalsIgnoreCase(latch.control)
                    ? renameNet(latch.control, rename) : latch.control;
            ctx.latches.add(new Latch(in, out, latch.type, control, latch.init,
                    latch.hasControl, latch.hasInit, latch.mlatch, latch.line));
        }
        for (var index = 0; index < source.subcircuits.size(); index++) {
            final var sub = source.subcircuits.get(index);
            final var child = ctx.resolver.resolveModel(sub.modelName);
            if (child == null) {
                throw new IllegalArgumentException("unresolved .subckt model '"
                        + sub.modelName + "'");
            }
            if (child.parseError != null) {
                throw new IllegalArgumentException("invalid .subckt model '" + sub.modelName
                        + "': " + child.parseError);
            }
            if (!ctx.stack.add(child.modelName)) {
                throw new IllegalArgumentException("cyclic .subckt reference involving model '"
                        + child.modelName + "'");
            }
            final var childPorts = new LinkedHashSet<String>();
            childPorts.addAll(child.inputNames);
            childPorts.addAll(child.outputNames);
            final var childBindings = new LinkedHashMap<String, String>();
            for (var b = 0; b < sub.formals.size(); b++) {
                final var formal = sub.formals.get(b);
                if (!childPorts.contains(formal)) {
                    throw new IllegalArgumentException("unknown formal '" + formal
                            + "' in .subckt instance of model '" + sub.modelName + "'");
                }
                childBindings.put(formal,
                        renameNet(sub.actuals.get(b), rename));
            }
            final var childPrefix = prefix + sub.modelName + "$" + index + "/";
            final UnaryOperator<String> childRename = name -> {
                final var bound = childBindings.get(name);
                if (bound != null) {
                    return bound;
                }
                return childPrefix + name;
            };
            expandInto(ctx, child, childRename, childPrefix);
            ctx.stack.remove(child.modelName);
        }
    }

    /** Returns a deterministic, readable BLIF representation of this model. */
    public String toBlif() {
        if (parseError != null) {
            throw new IllegalStateException("cannot generate BLIF from invalid model: "
                    + parseError);
        }
        final var out = new StringBuilder();
        for (final var comment : comments) {
            out.append(comment).append('\n');
        }
        out.append(".model ").append(modelName).append('\n');
        out.append(".inputs");
        for (final var input : inputNames) {
            out.append(' ').append(input);
        }
        out.append('\n');
        out.append(".outputs");
        for (final var output : outputNames) {
            out.append(' ').append(output);
        }
        out.append('\n');
        final var sorted = new ArrayList<Node>(nodes);
        sorted.sort(Comparator.comparing(Node::output));
        for (final var node : sorted) {
            out.append('\n');
            out.append(".names");
            for (final var input : node.inputs) {
                out.append(' ').append(input);
            }
            out.append(' ').append(node.output).append('\n');
            final var cubes = new ArrayList<Cube>(node.cubes);
            cubes.sort(Comparator.comparing(Cube::pattern).thenComparing(Cube::outputChar));
            for (final var cube : cubes) {
                if (node.inputs.isEmpty()) {
                    out.append(cube.outputChar()).append('\n');
                } else {
                    out.append(cube.pattern()).append(' ').append(cube.outputChar()).append('\n');
                }
            }
        }
        if (!sorted.isEmpty()) {
            out.append('\n');
        }
        final var sortedLatches = new ArrayList<Latch>(latches);
        sortedLatches.sort(Comparator.comparing(Latch::output)
                .thenComparing(Latch::type)
                .thenComparing(Latch::input)
                .thenComparing(Latch::control));
        for (final var latch : sortedLatches) {
            out.append(latch.mlatch ? ".mlatch " : ".latch ")
                    .append(latch.input).append(' ').append(latch.output)
                    .append(' ').append(latch.type);
            if (latch.hasControl) {
                out.append(' ').append(latch.control);
            } else if (latch.hasInit) {
                out.append(" NIL");
            }
            if (latch.hasInit) {
                out.append(' ').append(latch.init);
            }
            out.append('\n');
        }
        if (!sortedLatches.isEmpty()) {
            out.append('\n');
        }
        final var sortedClocks = new ArrayList<Clock>(clocks);
        sortedClocks.sort(Comparator.comparing(Clock::name));
        for (final var clock : sortedClocks) {
            out.append(clock.text()).append('\n');
        }
        if (!sortedClocks.isEmpty()) {
            out.append('\n');
        }
        final var sortedGates = new ArrayList<Gate>(gates);
        sortedGates.sort(Comparator.comparing(Gate::name)
                .thenComparing(Gate::output)
                .thenComparing(gate -> String.join(" ", gate.inputs)));
        for (final var gate : sortedGates) {
            out.append(gate.text()).append('\n');
        }
        if (!sortedGates.isEmpty()) {
            out.append('\n');
        }
        var exdcIndex = 0;
        for (final var item : fsmItems) {
            if (!item.isBlock() && ".exdc".equals(item.command)
                    && exdcIndex < exdcBlocks.size()) {
                out.append(exdcBlocks.get(exdcIndex).text()).append('\n');
                exdcIndex++;
            } else {
                out.append(item.text()).append('\n');
            }
        }
        if (!fsmItems.isEmpty()) {
            out.append('\n');
        }
        final var sortedSubckts = new ArrayList<Subcircuit>(subcircuits);
        sortedSubckts.sort(Comparator.comparing(BlifModel::subcktSortKey));
        for (final var sub : sortedSubckts) {
            out.append(".subckt ").append(sub.modelName);
            final var pairs = new ArrayList<String>();
            for (var i = 0; i < sub.formals.size(); i++) {
                pairs.add(sub.formals.get(i) + "=" + sub.actuals.get(i));
            }
            pairs.sort(Comparator.naturalOrder());
            for (final var pair : pairs) {
                out.append(' ').append(pair);
            }
            out.append('\n');
        }
        if (!sortedSubckts.isEmpty()) {
            out.append('\n');
        }
        for (final var directive : unknownDirectives) {
            out.append(directive.text).append('\n');
        }
        if (!unknownDirectives.isEmpty()) {
            out.append('\n');
        }
        out.append(".end\n");
        return out.toString();
    }

    private static String subcktSortKey(Subcircuit sub) {
        final var pairs = new ArrayList<String>();
        for (var i = 0; i < sub.formals.size(); i++) {
            pairs.add(sub.formals.get(i) + "=" + sub.actuals.get(i));
        }
        pairs.sort(Comparator.naturalOrder());
        return sub.modelName + " " + String.join(" ", pairs);
    }

    /**
     * Returns a model whose primary {@code .names} nodes with a matching exdc output network are
     * re-synthesized by Quine-McCluskey using the exdc on-set as don't-cares. Nodes whose union
     * of inputs exceeds 12 variables, or that contain explicit X rows, are kept unchanged with a
     * diagnostic. The original model is not mutated.
     */
    public BlifModel minimizeWithExdc() {
        if (parseError != null) {
            throw new IllegalStateException("cannot synthesize invalid model: " + parseError);
        }
        if (exdcBlocks.isEmpty()) {
            return this;
        }
        final var extraDiagnostics = new ArrayList<String>(diagnostics);
        final var exdcByOutput = new LinkedHashMap<String, Node>();
        for (final var block : exdcBlocks) {
            for (final var exdcNode : block.nodes) {
                if (!exdcByOutput.containsKey(exdcNode.output)) {
                    exdcByOutput.put(exdcNode.output, exdcNode);
                } else {
                    extraDiagnostics.add("exdc: duplicate don't-care network for output '"
                            + exdcNode.output + "'; first network used");
                }
            }
        }
        final var newNodes = new ArrayList<Node>();
        var changed = false;
        for (final var node : nodes) {
            final var exdcNode = exdcByOutput.get(node.output);
            if (exdcNode == null) {
                newNodes.add(node);
                continue;
            }
            final var simplified = minimizeNodeWithExdc(node, exdcNode, extraDiagnostics);
            if (simplified == null) {
                newNodes.add(node);
            } else {
                newNodes.add(simplified);
                changed = true;
            }
        }
        if (!changed) {
            if (extraDiagnostics.size() == diagnostics.size()) {
                return this;
            }
            return new BlifModel(modelName, inputNames, outputNames, nodeOrder, nodes,
                    latches, subcircuits, clocks, gates, fsmItems, exdcBlocks,
                    unknownDirectives, comments, extraDiagnostics, null);
        }
        final var newOrder = new ArrayList<String>();
        for (final var node : newNodes) {
            newOrder.add(node.output);
        }
        return new BlifModel(modelName, inputNames, outputNames, newOrder, newNodes,
                latches, subcircuits, clocks, gates, fsmItems, exdcBlocks,
                unknownDirectives, comments, extraDiagnostics, null);
    }

    /** Alias of {@link #minimizeWithExdc()}. */
    public BlifModel synthesize() {
        return minimizeWithExdc();
    }

    private static final class QmImplicant {
        final int value;
        final int mask;

        QmImplicant(int value, int mask) {
            this.value = value;
            this.mask = mask;
        }

        String key() {
            return mask + ":" + value;
        }

        boolean covers(int minterm) {
            return (minterm & mask) == value;
        }
    }

    private static boolean cubeMatches(Cube cube, int[] positions, int minterm) {
        for (var i = 0; i < positions.length; i++) {
            final char want = cube.pattern.charAt(i);
            if (want == '-') {
                continue;
            }
            final boolean bit = ((minterm >> positions[i]) & 1) != 0;
            if ((want == '1') != bit) {
                return false;
            }
        }
        return true;
    }

    private static Node minimizeNodeWithExdc(Node node, Node exdcNode,
            List<String> diagnostics) {
        for (final var cube : node.cubes) {
            if (cube.outputChar() == 'X') {
                diagnostics.add("exdc: node '" + node.output
                        + "' contains explicit X rows; kept unchanged");
                return null;
            }
        }
        final var variables = new LinkedHashSet<String>();
        variables.addAll(node.inputs);
        variables.addAll(exdcNode.inputs);
        if (variables.size() > 12) {
            diagnostics.add("exdc: node '" + node.output + "' has " + variables.size()
                    + " union inputs, exceeding the 12-input minimization bound; kept unchanged");
            return null;
        }
        final var varList = new ArrayList<String>(variables);
        final var indexByVar = new LinkedHashMap<String, Integer>();
        for (var i = 0; i < varList.size(); i++) {
            indexByVar.put(varList.get(i), i);
        }
        final var nodePos = new int[node.inputs.size()];
        for (var i = 0; i < node.inputs.size(); i++) {
            nodePos[i] = indexByVar.get(node.inputs.get(i));
        }
        final var exdcPos = new int[exdcNode.inputs.size()];
        for (var i = 0; i < exdcNode.inputs.size(); i++) {
            exdcPos[i] = indexByVar.get(exdcNode.inputs.get(i));
        }
        final var n = varList.size();
        final var size = 1 << n;
        final var on = new boolean[size];
        final var dc = new boolean[size];
        for (var m = 0; m < size; m++) {
            var isOn = false;
            for (final var cube : node.cubes) {
                if (cube.outputChar() == '1' && cubeMatches(cube, nodePos, m)) {
                    isOn = true;
                    break;
                }
            }
            on[m] = isOn;
            if (!isOn) {
                var isDc = false;
                for (final var cube : exdcNode.cubes) {
                    if (cube.outputChar() == '1' && cubeMatches(cube, exdcPos, m)) {
                        isDc = true;
                        break;
                    }
                }
                dc[m] = isDc;
            }
        }
        final var primes = quineMcCluskey(on, dc, n);
        final var required = new ArrayList<Integer>();
        for (var m = 0; m < size; m++) {
            if (on[m]) {
                required.add(m);
            }
        }
        final var selected = new boolean[primes.size()];
        if (!required.isEmpty()) {
            for (final var minterm : required) {
                var coverCount = 0;
                var coverIndex = -1;
                for (var p = 0; p < primes.size(); p++) {
                    if (primes.get(p).covers(minterm)) {
                        coverCount++;
                        coverIndex = p;
                    }
                }
                if (coverCount == 1) {
                    selected[coverIndex] = true;
                }
            }
            while (true) {
                var allCovered = true;
                for (final var minterm : required) {
                    var covered = false;
                    for (var p = 0; p < primes.size(); p++) {
                        if (selected[p] && primes.get(p).covers(minterm)) {
                            covered = true;
                            break;
                        }
                    }
                    if (!covered) {
                        allCovered = false;
                        break;
                    }
                }
                if (allCovered) {
                    break;
                }
                var best = -1;
                var bestUncovered = -1;
                var bestLiterals = -1;
                for (var p = 0; p < primes.size(); p++) {
                    if (selected[p]) {
                        continue;
                    }
                    var uncovered = 0;
                    for (final var minterm : required) {
                        if (!primes.get(p).covers(minterm)) {
                            continue;
                        }
                        var already = false;
                        for (var q = 0; q < primes.size(); q++) {
                            if (selected[q] && primes.get(q).covers(minterm)) {
                                already = true;
                                break;
                            }
                        }
                        if (!already) {
                            uncovered++;
                        }
                    }
                    final var literals = Integer.bitCount(primes.get(p).mask);
                    if (uncovered > bestUncovered
                            || (uncovered == bestUncovered && literals > bestLiterals)) {
                        best = p;
                        bestUncovered = uncovered;
                        bestLiterals = literals;
                    }
                }
                if (best < 0 || bestUncovered <= 0) {
                    break;
                }
                selected[best] = true;
            }
        }
        final var cubes = new ArrayList<Cube>();
        final var seen = new LinkedHashSet<String>();
        for (var p = 0; p < primes.size(); p++) {
            if (!selected[p]) {
                continue;
            }
            final var imp = primes.get(p);
            final var pattern = new StringBuilder();
            for (var i = 0; i < n; i++) {
                if ((imp.mask & (1 << i)) == 0) {
                    pattern.append('-');
                } else {
                    pattern.append((imp.value & (1 << i)) != 0 ? '1' : '0');
                }
            }
            if (seen.add(pattern.toString())) {
                cubes.add(new Cube(pattern.toString(), '1'));
            }
        }
        return new Node(node.output, varList, cubes);
    }

    private static List<QmImplicant> quineMcCluskey(boolean[] on, boolean[] dc, int n) {
        final var fullMask = (1 << n) - 1;
        final var current = new ArrayList<QmImplicant>();
        for (var m = 0; m < on.length; m++) {
            if (on[m] || dc[m]) {
                current.add(new QmImplicant(m, fullMask));
            }
        }
        final var primes = new ArrayList<QmImplicant>();
        final var primeKeys = new LinkedHashSet<String>();
        while (!current.isEmpty()) {
            final var groups = new LinkedHashMap<Integer, List<QmImplicant>>();
            for (final var imp : current) {
                groups.computeIfAbsent(imp.mask, k -> new ArrayList<QmImplicant>())
                        .add(imp);
            }
            final var nextMap = new LinkedHashMap<String, QmImplicant>();
            final var combined = new boolean[current.size()];
            final var byIndex = new LinkedHashMap<QmImplicant, Integer>();
            for (var i = 0; i < current.size(); i++) {
                byIndex.put(current.get(i), i);
            }
            for (final var entry : groups.entrySet()) {
                final var group = entry.getValue();
                for (var i = 0; i < group.size(); i++) {
                    for (var j = i + 1; j < group.size(); j++) {
                        final var a = group.get(i);
                        final var b = group.get(j);
                        final var diff = a.value ^ b.value;
                        if (diff == 0 || (diff & (diff - 1)) != 0) {
                            continue;
                        }
                        if ((diff & a.mask) == 0) {
                            continue;
                        }
                        final var newMask = a.mask & ~diff;
                        final var newValue = a.value & newMask;
                        final var candidate = new QmImplicant(newValue, newMask);
                        nextMap.putIfAbsent(candidate.key(), candidate);
                        combined[byIndex.get(a)] = true;
                        combined[byIndex.get(b)] = true;
                    }
                }
            }
            for (var i = 0; i < current.size(); i++) {
                if (!combined[i]) {
                    final var imp = current.get(i);
                    if (primeKeys.add(imp.key())) {
                        primes.add(imp);
                    }
                }
            }
            current.clear();
            current.addAll(nextMap.values());
        }
        return primes;
    }

    /** Alias of {@link #toBlif()}. */
    public String generate() {
        return toBlif();
    }

    /** Alias of {@link #toBlif()}. */
    public String generateBlif() {
        return toBlif();
    }

    public static String generate(BlifModel model) {
        if (model == null) {
            throw new IllegalArgumentException("model must not be null");
        }
        return model.toBlif();
    }

    public static String generateFromSource(String source) {
        return parseStrict(source).toBlif();
    }

    /** Structural equality of model name, port order and generated canonical BLIF. */
    public boolean sameAs(BlifModel other) {
        if (other == null || parseError != null || other.parseError != null) {
            return false;
        }
        return modelName.equals(other.modelName)
                && inputNames.equals(other.inputNames)
                && outputNames.equals(other.outputNames)
                && toBlif().equals(other.toBlif());
    }

    private static BlifModel parseInternal(String sourceText) {
        if (sourceText == null) {
            throw new IllegalArgumentException("empty BLIF source");
        }
        if (sourceText.length() > MAX_CONTENT_CHARS) {
            throw new IllegalArgumentException("BLIF content exceeds "
                    + MAX_CONTENT_CHARS + " characters");
        }
        final var comments = new ArrayList<String>();
        final var lines = logicalLines(sourceText, comments);
        String modelName = null;
        var sawInputs = false;
        var sawOutputs = false;
        var sawEnd = false;
        final var inputNames = new ArrayList<String>();
        final var outputNames = new ArrayList<String>();
        final var declared = new LinkedHashSet<String>();
        final var nodeOrder = new ArrayList<String>();
        final var nodes = new ArrayList<Node>();
        final var latches = new ArrayList<Latch>();
        final var subcircuits = new ArrayList<Subcircuit>();
        final var clocks = new ArrayList<Clock>();
        final var gates = new ArrayList<Gate>();
        final var fsmItems = new ArrayList<FsmItem>();
        final var exdcBlocks = new ArrayList<ExdcBlock>();
        final var diagnostics = new ArrayList<String>();
        final var clockNames = new LinkedHashSet<String>();
        final var unknownDirectives = new ArrayList<UnknownDirective>();
        final var driven = new LinkedHashSet<String>();
        var inExdc = false;
        var exdcLine = 0;
        var exdcArgs = new ArrayList<String>();
        var exdcNodes = new ArrayList<Node>();
        final var exdcDriven = new LinkedHashSet<String>();
        var currentExdc = false;
        NodeBuilder current = null;
        var inKiss = false;
        final var kissLines = new ArrayList<String>();
        var kissCommand = "";
        final var kissArgs = new ArrayList<String>();
        var kissLine = 0;
        for (final var logical : lines) {
            final var text = logical.text.trim();
            if (text.isEmpty()) {
                continue;
            }
            if (sawEnd) {
                throw error(logical.line, "content after .end");
            }
            if (inKiss) {
                final var kissWords = text.split("\\s+");
                if (".end_kiss".equals(kissWords[0].toLowerCase(java.util.Locale.ROOT))) {
                    if (kissWords.length != 1) {
                        throw error(logical.line, ".end_kiss takes no arguments");
                    }
                    fsmItems.add(new FsmItem(kissCommand, kissArgs, kissLines, true,
                            kissLine));
                    kissLines.clear();
                    kissArgs.clear();
                    inKiss = false;
                } else if (".start_kiss".equals(kissWords[0].toLowerCase(java.util.Locale.ROOT))) {
                    throw error(logical.line, "nested .start_kiss inside .start_kiss block");
                } else {
                    kissLines.add(text);
                }
                continue;
            }
            if (!text.startsWith(".")) {
                if (current == null) {
                    throw error(logical.line, "truth table row outside .names: " + text);
                }
                current.addRow(text, logical.line);
                continue;
            }
            final var words = text.split("\\s+");
            final var command = words[0].toLowerCase(java.util.Locale.ROOT);
            if (current != null) {
                final var node = current.finish();
                if (currentExdc) {
                    if (!exdcDriven.add(node.output)) {
                        throw error(current.line, "duplicate .exdc .names driver for signal '"
                                + node.output + "'");
                    }
                    exdcNodes.add(node);
                } else {
                    if (!driven.add(node.output)) {
                        throw error(current.line, "duplicate .names driver for signal '"
                                + node.output + "'");
                    }
                    nodeOrder.add(node.output);
                    nodes.add(node);
                }
                current = null;
                currentExdc = false;
            }
            if (inExdc && !".names".equals(command)) {
                exdcBlocks.add(new ExdcBlock(exdcArgs, exdcNodes, exdcLine));
                exdcArgs = new ArrayList<String>();
                exdcNodes = new ArrayList<Node>();
                exdcDriven.clear();
                inExdc = false;
            }
            switch (command) {
                case ".model" -> {
                    if (words.length != 2) {
                        throw error(logical.line, ".model requires exactly one model name");
                    }
                    if (modelName != null) {
                        throw error(logical.line, "duplicate .model command");
                    }
                    modelName = checkSignalName(words[1], logical.line);
                }
                case ".inputs" -> {
                    if (sawInputs) {
                        throw error(logical.line, "duplicate .inputs command");
                    }
                    sawInputs = true;
                    for (var i = 1; i < words.length; i++) {
                        final var name = checkSignalName(words[i], logical.line);
                        if (!declared.add(name)) {
                            throw error(logical.line, "duplicate signal declaration: " + name);
                        }
                        inputNames.add(name);
                    }
                }
                case ".outputs" -> {
                    if (sawOutputs) {
                        throw error(logical.line, "duplicate .outputs command");
                    }
                    sawOutputs = true;
                    for (var i = 1; i < words.length; i++) {
                        final var name = checkSignalName(words[i], logical.line);
                        if (!declared.add(name)) {
                            throw error(logical.line, "duplicate signal declaration: " + name);
                        }
                        outputNames.add(name);
                    }
                }
                case ".names" -> {
                    if (words.length < 2) {
                        throw error(logical.line, ".names requires an output signal");
                    }
                    final var output = checkSignalName(words[words.length - 1], logical.line);
                    final var nodeInputs = new ArrayList<String>();
                    final var seenInputs = new LinkedHashSet<String>();
                    for (var i = 1; i < words.length - 1; i++) {
                        final var input = checkSignalName(words[i], logical.line);
                        if (!seenInputs.add(input)) {
                            throw error(logical.line, "duplicate .names input '" + input
                                    + "' for output '" + output + "'");
                        }
                        nodeInputs.add(input);
                    }
                    if (inExdc) {
                        if (exdcDriven.contains(output)) {
                            throw error(logical.line, "duplicate .exdc .names driver for signal '"
                                    + output + "'");
                        }
                        current = new NodeBuilder(output, nodeInputs, logical.line);
                        currentExdc = true;
                    } else {
                        if (driven.contains(output)) {
                            throw error(logical.line, "duplicate .names driver for signal '"
                                    + output + "'");
                        }
                        current = new NodeBuilder(output, nodeInputs, logical.line);
                        currentExdc = false;
                    }
                }
                case ".latch" -> {
                    final var latch = parseLatch(words, logical.line, false);
                    if (!driven.add(latch.output)) {
                        throw error(logical.line, "duplicate driver for signal '"
                                + latch.output + "'");
                    }
                    latches.add(latch);
                }
                case ".subckt" -> {
                    subcircuits.add(parseSubcircuit(words, logical.line));
                }
                case ".mlatch" -> {
                    final var latch = parseLatch(words, logical.line, true);
                    if (!driven.add(latch.output)) {
                        throw error(logical.line, "duplicate driver for signal '"
                                + latch.output + "'");
                    }
                    latches.add(latch);
                }
                case ".clock" -> {
                    final var clock = parseClock(words, logical.line);
                    if (!clockNames.add(clock.name)) {
                        throw error(logical.line, "duplicate .clock declaration for '"
                                + clock.name + "'");
                    }
                    clocks.add(clock);
                }
                case ".gate" -> {
                    final var gate = parseGate(words, logical.line);
                    gates.add(gate);
                    if (driven.contains(gate.output)) {
                        // A round-tripped model already carries the synthesized .names node
                        // for this gate, so no extra node is generated.
                    } else {
                        final var synthesized = synthesizeGate(gate, driven, inputNames,
                                diagnostics);
                        for (final var node : synthesized) {
                            driven.add(node.output);
                            nodeOrder.add(node.output);
                            nodes.add(node);
                        }
                    }
                }
                case ".start_kiss" -> {
                    inKiss = true;
                    kissCommand = command;
                    kissLine = logical.line;
                    kissArgs.clear();
                    for (var k = 1; k < words.length; k++) {
                        kissArgs.add(words[k]);
                    }
                    kissLines.clear();
                }
                case ".end_kiss" -> throw error(logical.line,
                        ".end_kiss without matching .start_kiss");
                case ".exdc" -> {
                    final var args = new ArrayList<String>();
                    for (var k = 1; k < words.length; k++) {
                        args.add(words[k]);
                    }
                    validateFsmDirective(command, args, logical.line);
                    fsmItems.add(new FsmItem(command, args, List.of(), false,
                            logical.line));
                    inExdc = true;
                    exdcLine = logical.line;
                    exdcArgs = new ArrayList<String>(args);
                    exdcNodes = new ArrayList<Node>();
                    exdcDriven.clear();
                }
                case ".encode", ".code", ".default_input_arrangement",
                        ".i", ".o", ".p", ".s", ".r" -> {
                    final var args = new ArrayList<String>();
                    for (var k = 1; k < words.length; k++) {
                        args.add(words[k]);
                    }
                    validateFsmDirective(command, args, logical.line);
                    fsmItems.add(new FsmItem(command, args, List.of(), false,
                            logical.line));
                }
                case ".end" -> {
                    if (words.length != 1) {
                        throw error(logical.line, ".end takes no arguments");
                    }
                    sawEnd = true;
                }
                default -> {
                    unknownDirectives.add(new UnknownDirective(text, logical.line));
                }
            }
        }
        if (inKiss) {
            throw error(kissLine, "unterminated .start_kiss block (missing .end_kiss)");
        }
        if (current != null) {
            final var node = current.finish();
            if (currentExdc) {
                if (!exdcDriven.add(node.output)) {
                    throw error(current.line, "duplicate .exdc .names driver for signal '"
                            + node.output + "'");
                }
                exdcNodes.add(node);
            } else {
                if (!driven.add(node.output)) {
                    throw error(current.line, "duplicate .names driver for signal '"
                            + node.output + "'");
                }
                nodeOrder.add(node.output);
                nodes.add(node);
            }
        }
        if (inExdc) {
            exdcBlocks.add(new ExdcBlock(exdcArgs, exdcNodes, exdcLine));
            inExdc = false;
        }
        if (modelName == null) {
            throw new IllegalArgumentException("missing .model command");
        }
        if (!sawInputs) {
            throw new IllegalArgumentException("missing .inputs command");
        }
        if (!sawOutputs) {
            throw new IllegalArgumentException("missing .outputs command");
        }
        if (!sawEnd) {
            throw new IllegalArgumentException("missing .end command");
        }
        final var inputSet = new LinkedHashSet<>(inputNames);
        for (final var node : nodes) {
            if (inputSet.contains(node.output)) {
                throw new IllegalArgumentException(".names drives declared input signal '"
                        + node.output + "'");
            }
        }
        for (final var latch : latches) {
            if (inputSet.contains(latch.output)) {
                throw error(latch.line, ".latch drives declared input signal '"
                        + latch.output + "'");
            }
        }
        for (final var gate : gates) {
            if (inputSet.contains(gate.output)) {
                throw error(gate.line, ".gate drives declared input signal '"
                        + gate.output + "'");
            }
        }
        return new BlifModel(modelName, inputNames, outputNames, nodeOrder, nodes, latches,
                subcircuits, clocks, gates, fsmItems, exdcBlocks, unknownDirectives, comments,
                diagnostics, null);
    }

    private static Latch parseLatch(String[] words, int line, boolean mlatch) {
        if (words.length < 4) {
            throw error(line, ".latch requires <input> <output> <type> <control> [<init>]");
        }
        final var input = checkSignalName(words[1], line);
        final var output = checkSignalName(words[2], line);
        final var type = words[3].toLowerCase(java.util.Locale.ROOT);
        if (!LATCH_TYPES.contains(type)) {
            throw error(line, "unknown .latch type '" + words[3]
                    + "' (supported: re, fe, ah, al, as, high, low)");
        }
        final boolean constant = "high".equals(type) || "low".equals(type);
        String control = "";
        var hasControl = false;
        char init = '3';
        var hasInit = false;
        final var rest = words.length - 4;
        if (constant) {
            if (rest > 2) {
                throw error(line, ".latch " + type
                        + " takes [<control>] [<init>] with at most two extra tokens");
            }
            if (rest >= 1) {
                control = words[4];
                if (!"NIL".equalsIgnoreCase(control)) {
                    checkSignalName(control, line);
                }
                hasControl = true;
            }
            if (rest == 2) {
                init = parseInit(words[5], line);
                hasInit = true;
            }
        } else {
            if (rest < 1) {
                throw error(line, ".latch " + type + " requires a control signal");
            }
            if (rest > 2) {
                throw error(line, ".latch takes <input> <output> <type> <control> [<init>]");
            }
            control = words[4];
            if (!"NIL".equalsIgnoreCase(control)) {
                checkSignalName(control, line);
            }
            hasControl = true;
            if (rest == 2) {
                init = parseInit(words[5], line);
                hasInit = true;
            }
        }
        return new Latch(input, output, type, control, init, hasControl, hasInit, mlatch, line);
    }

    private static Clock parseClock(String[] words, int line) {
        if (words.length != 3) {
            throw error(line, ".clock requires <name> <period>");
        }
        final var name = checkSignalName(words[1], line);
        final double period;
        try {
            period = Double.parseDouble(words[2]);
        } catch (NumberFormatException exception) {
            throw error(line, "invalid .clock period '" + words[2]
                    + "' (expected a positive number)");
        }
        if (Double.isNaN(period) || Double.isInfinite(period) || period <= 0) {
            throw error(line, "invalid .clock period '" + words[2]
                    + "' (expected a positive number)");
        }
        return new Clock(name, period, line);
    }

    private static Gate parseGate(String[] words, int line) {
        if (words.length < 4) {
            throw error(line, ".gate requires <name> <inputs...> <output>");
        }
        final var name = checkSignalName(words[1], line);
        final var output = checkSignalName(words[words.length - 1], line);
        final var inputs = new ArrayList<String>();
        for (var k = 2; k < words.length - 1; k++) {
            inputs.add(checkSignalName(words[k], line));
        }
        return new Gate(name, inputs, output, line);
    }

    private static String normalizeGatePrimitive(String name) {
        return name.toLowerCase(java.util.Locale.ROOT);
    }

    private static Node gateNode(String output, List<String> inputs, List<Cube> cubes) {
        return new Node(output, inputs, cubes);
    }

    private static List<String> gateInputList(String... names) {
        final var result = new ArrayList<String>();
        for (final var name : names) {
            result.add(name);
        }
        return result;
    }

    private static List<Cube> andCubes(int arity) {
        final var pattern = new StringBuilder();
        for (var i = 0; i < arity; i++) {
            pattern.append('1');
        }
        return new ArrayList<Cube>(List.of(new Cube(pattern.toString(), '1')));
    }

    private static List<Cube> orCubes(int arity) {
        final var cubes = new ArrayList<Cube>();
        for (var i = 0; i < arity; i++) {
            final var pattern = new StringBuilder();
            for (var j = 0; j < arity; j++) {
                pattern.append(i == j ? '1' : '-');
            }
            cubes.add(new Cube(pattern.toString(), '1'));
        }
        return cubes;
    }

    private static List<Cube> notCube() {
        return new ArrayList<Cube>(List.of(new Cube("0", '1')));
    }

    private static List<Cube> bufCube() {
        return new ArrayList<Cube>(List.of(new Cube("1", '1')));
    }

    private static List<Cube> xor2Cubes() {
        return new ArrayList<Cube>(List.of(new Cube("10", '1'), new Cube("01", '1')));
    }

    private static List<Node> synthesizeGate(Gate gate, Set<String> driven,
            List<String> inputNames, List<String> diagnostics) {
        final var primitive = normalizeGatePrimitive(gate.name);
        final String op;
        switch (primitive) {
            case "and" -> op = "AND";
            case "or" -> op = "OR";
            case "xor" -> op = "XOR";
            case "nand" -> op = "NAND";
            case "nor" -> op = "NOR";
            case "xnor" -> op = "XNOR";
            case "not", "inv", "invert" -> op = "NOT";
            case "buf", "buffer" -> op = "BUF";
            default -> {
                diagnostics.add("line " + gate.line + ": unsupported .gate primitive '"
                        + gate.name + "' (supported: AND, OR, XOR, NAND, NOR, XNOR, NOT, BUF, INV); "
                        + "gate not synthesized");
                return List.of();
            }
        }
        final var arity = gate.inputs.size();
        if (("NOT".equals(op) || "BUF".equals(op)) && arity != 1) {
            diagnostics.add("line " + gate.line + ": .gate " + gate.name
                    + " requires exactly 1 input, found " + arity + "; gate not synthesized");
            return List.of();
        }
        final var used = new LinkedHashSet<String>(driven);
        used.addAll(inputNames);
        used.add(gate.output);
        final var result = new ArrayList<Node>();
        var tempCounter = 0;
        switch (op) {
            case "BUF" -> result.add(gateNode(gate.output, gate.inputs, bufCube()));
            case "NOT" -> result.add(gateNode(gate.output, gate.inputs, notCube()));
            case "AND" -> result.add(gateNode(gate.output, gate.inputs, andCubes(arity)));
            case "OR" -> result.add(gateNode(gate.output, gate.inputs, orCubes(arity)));
            case "XOR", "XNOR" -> {
                final boolean invert = "XNOR".equals(op);
                if (arity == 1) {
                    result.add(gateNode(gate.output, gate.inputs,
                            invert ? notCube() : bufCube()));
                } else {
                    String prev = gate.inputs.get(0);
                    for (var i = 1; i < arity; i++) {
                        final boolean last = i == arity - 1;
                        String nextOut;
                        if (last && !invert) {
                            nextOut = gate.output;
                        } else {
                            do {
                                tempCounter++;
                                nextOut = "$gate$" + gate.name + "$" + gate.output + "$"
                                        + tempCounter;
                            } while (!used.add(nextOut));
                        }
                        result.add(gateNode(nextOut,
                                gateInputList(prev, gate.inputs.get(i)), xor2Cubes()));
                        prev = nextOut;
                    }
                    if (invert) {
                        result.add(gateNode(gate.output, gateInputList(prev), notCube()));
                    }
                }
            }
            case "NAND", "NOR" -> {
                final var innerCubes = "NAND".equals(op) ? andCubes(arity) : orCubes(arity);
                if (arity == 1) {
                    // NOT of a single input.
                    result.add(gateNode(gate.output, gate.inputs, notCube()));
                } else {
                    final var innerOut = "$gate$" + gate.name + "$" + gate.output + "$"
                            + (++tempCounter);
                    used.add(innerOut);
                    result.add(gateNode(innerOut, gate.inputs, innerCubes));
                    result.add(gateNode(gate.output, gateInputList(innerOut), notCube()));
                }
            }
            default -> {
                return List.of();
            }
        }
        return result;
    }

    private static void validateFsmDirective(String command, List<String> args, int line) {
        switch (command) {
            case ".i", ".o", ".p", ".s" -> {
                if (args.size() != 1 || !args.get(0).matches("[0-9]+")) {
                    throw error(line, command + " requires exactly one non-negative integer");
                }
            }
            case ".r" -> {
                if (args.isEmpty()) {
                    throw error(line, ".r requires at least one state name");
                }
                for (final var arg : args) {
                    checkSignalName(arg, line);
                }
            }
            case ".encode" -> {
                if (args.size() < 2) {
                    throw error(line, ".encode requires at least two arguments");
                }
            }
            case ".code" -> {
                if (args.isEmpty()) {
                    throw error(line, ".code requires at least one argument");
                }
            }
            case ".default_input_arrangement" -> {
                if (args.size() != 1) {
                    throw error(line,
                            ".default_input_arrangement requires exactly one argument");
                }
            }
            case ".exdc" -> {
                for (final var arg : args) {
                    checkSignalName(arg, line);
                }
            }
            default -> {
            }
        }
    }

    private static char parseInit(String token, int line) {
        if ("0".equals(token)) {
            return '0';
        }
        if ("1".equals(token)) {
            return '1';
        }
        if ("2".equals(token)) {
            return '2';
        }
        if ("3".equals(token)) {
            return '3';
        }
        throw error(line, "invalid .latch init value '" + token
                + "' (expected 0, 1, 2 or 3)");
    }

    private static Subcircuit parseSubcircuit(String[] words, int line) {
        if (words.length < 2) {
            throw error(line, ".subckt requires a model name");
        }
        final var model = checkSignalName(words[1], line);
        final var formals = new ArrayList<String>();
        final var actuals = new ArrayList<String>();
        final var seen = new LinkedHashSet<String>();
        for (var i = 2; i < words.length; i++) {
            final var pair = words[i];
            final int eq = pair.indexOf('=');
            if (eq <= 0 || eq == pair.length() - 1) {
                throw error(line, ".subckt binding '" + pair
                        + "' must have the form <formal>=<actual>");
            }
            final var formal = checkSignalName(pair.substring(0, eq), line);
            final var actual = checkSignalName(pair.substring(eq + 1), line);
            if (!seen.add(formal)) {
                throw error(line, "duplicate .subckt formal binding '" + formal + "'");
            }
            formals.add(formal);
            actuals.add(actual);
        }
        return new Subcircuit(model, formals, actuals, line);
    }

    private static String checkSignalName(String name, int line) {
        if (name == null || name.isEmpty()) {
            throw error(line, "empty signal name");
        }
        if (name.startsWith(".") || name.contains("#")) {
            throw error(line, "invalid signal name '" + name + "'");
        }
        return name;
    }

    private static IllegalArgumentException error(int line, String message) {
        return new IllegalArgumentException("line " + line + ": " + message);
    }

    private record LogicalLine(String text, int line) {
    }

    private static List<LogicalLine> logicalLines(String source, List<String> comments) {
        final var result = new ArrayList<LogicalLine>();
        final var physical = source.split("\r?\n", -1);
        final var pending = new StringBuilder();
        var pendingLine = -1;
        for (var i = 0; i < physical.length; i++) {
            var line = physical[i];
            final int hash = line.indexOf('#');
            if (hash >= 0) {
                comments.add(line.substring(hash).stripTrailing());
                line = line.substring(0, hash);
            }
            var continued = false;
            var end = line.length();
            while (end > 0 && Character.isWhitespace(line.charAt(end - 1))) {
                end--;
            }
            if (end > 0 && line.charAt(end - 1) == '\\') {
                continued = true;
                line = line.substring(0, end - 1);
            }
            if (pendingLine < 0) {
                pendingLine = i + 1;
            }
            pending.append(line);
            if (!continued) {
                result.add(new LogicalLine(pending.toString(), pendingLine));
                pending.setLength(0);
                pendingLine = -1;
            }
        }
        if (pendingLine >= 0) {
            throw error(pendingLine, "dangling line continuation at end of file");
        }
        return result;
    }

    private static final class NodeBuilder {
        final String output;
        final List<String> inputs;
        final int line;
        final List<Cube> cubes = new ArrayList<>();
        final Set<String> patterns = new LinkedHashSet<>();

        NodeBuilder(String output, List<String> inputs, int line) {
            this.output = output;
            this.inputs = List.copyOf(inputs);
            this.line = line;
        }

        void addRow(String text, int rowLine) {
            final var tokens = text.split("\\s+");
            final String pattern;
            final char outChar;
            if (inputs.isEmpty()) {
                if (tokens.length != 1) {
                    throw error(rowLine, "constant .names row for '" + output
                            + "' must be a single 0, 1 or X");
                }
                pattern = "";
                outChar = parseOutput(tokens[0], rowLine, output);
            } else {
                if (tokens.length > 2) {
                    throw error(rowLine, "invalid .names row for '" + output + "': " + text);
                }
                pattern = tokens[0];
                if (pattern.length() != inputs.size()) {
                    throw error(rowLine, ".names row for '" + output + "' has "
                            + pattern.length() + " input characters, expected "
                            + inputs.size());
                }
                for (var i = 0; i < pattern.length(); i++) {
                    final char c = pattern.charAt(i);
                    if (c != '0' && c != '1' && c != '-') {
                        throw error(rowLine, "invalid .names input character '" + c
                                + "' for '" + output + "' (expected 0, 1 or -)");
                    }
                }
                if (tokens.length == 2) {
                    outChar = parseOutput(tokens[1], rowLine, output);
                } else {
                    outChar = '1';
                }
            }
            if (!patterns.add(pattern)) {
                throw error(rowLine, "duplicate .names row pattern '" + pattern
                        + "' for '" + output + "'");
            }
            cubes.add(new Cube(pattern, outChar));
        }

        private static char parseOutput(String token, int rowLine, String output) {
            if (token.equals("0")) {
                return '0';
            }
            if (token.equals("1")) {
                return '1';
            }
            if (token.equals("X") || token.equals("x")) {
                return 'X';
            }
            throw error(rowLine, "invalid .names output '" + token + "' for '" + output
                    + "' (expected 0, 1 or X)");
        }

        Node finish() {
            return new Node(output, inputs, new ArrayList<>(cubes));
        }
    }
}
