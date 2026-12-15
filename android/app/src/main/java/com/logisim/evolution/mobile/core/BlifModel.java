package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Parser, generator and four-state evaluator for the standard combinational BLIF subset.
 *
 * <p>Supported syntax: {@code .model}, {@code .inputs}, {@code .outputs}, {@code .names} with
 * {@code 0}/{@code 1}/{@code -} input cubes and {@code 0}/{@code 1}/{@code X} outputs (an omitted
 * output field means 1), {@code .end}, {@code #} comments anywhere on a line, and backslash line
 * continuations. Each {@code .names} node has exactly one output; multi-output functions use
 * multiple {@code .names} nodes.
 *
 * <p>Four-state evaluation follows Logisim signal semantics: missing inputs and undriven
 * intermediate nets are UNKNOWN, uncovered outputs default to FALSE, explicit {@code X} rows
 * output UNKNOWN, and ERROR propagates with definite mismatch dominating error and a definite 1
 * dominating error at the cover output.
 *
 * <p>Sequential and hierarchical BLIF ({@code .latch}, {@code .subckt}, {@code .gate},
 * {@code .conn}, blackboxes and other commands) is deliberately rejected with an explicit parse
 * error instead of being ignored or approximated.
 */
public final class BlifModel {

    public static final int MAX_CONTENT_CHARS = 1_000_000;

    public static final List<String> LIMITATIONS = List.of(
            "BLIF: only the standard combinational subset "
                    + "(.model/.inputs/.outputs/.names/.end) is evaluated",
            "BLIF: .latch and other sequential elements are not supported and are rejected",
            "BLIF: .subckt/.gate/.conn, blackboxes and hierarchical models are not supported "
                    + "and are rejected",
            "BLIF: a .names node has one output; use multiple .names nodes for multiple outputs; "
                    + "missing inputs and undriven intermediate nets are UNKNOWN, "
                    + "uncovered outputs default to 0, and explicit X rows output UNKNOWN");

    private static final Set<String> UNSUPPORTED_HIERARCHICAL = Set.of(
            ".subckt", ".gate", ".conn", ".blackbox");
    private static final Set<String> UNSUPPORTED_SEQUENTIAL = Set.of(
            ".latch", ".mlatch", ".ff", ".dff", ".dffsr", ".dlatch");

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

    private final String modelName;
    private final List<String> inputNames;
    private final List<String> outputNames;
    private final List<String> nodeOrder;
    private final List<Node> nodes;
    private final String parseError;

    private BlifModel(String modelName, List<String> inputNames, List<String> outputNames,
            List<String> nodeOrder, List<Node> nodes, String parseError) {
        this.modelName = modelName == null ? "" : modelName;
        this.inputNames = List.copyOf(inputNames);
        this.outputNames = List.copyOf(outputNames);
        this.nodeOrder = List.copyOf(nodeOrder);
        this.nodes = List.copyOf(nodes);
        this.parseError = parseError;
    }

    /**
     * Parses BLIF source, returning a model whose {@link #parseError()} is non-null when invalid.
     */
    public static BlifModel parse(String source) {
        try {
            return parseInternal(source);
        } catch (IllegalArgumentException exception) {
            return new BlifModel("", List.of(), List.of(), List.of(), List.of(),
                    exception.getMessage());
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
        return Collections.unmodifiableSet(names);
    }

    /**
     * Evaluates all signals of a valid model from input signal values. Missing input values and
     * undriven intermediate nets are UNKNOWN; uncovered outputs default to FALSE (logic 0).
     */
    public Map<String, Value.Signal> evaluateSignals(Map<String, Value.Signal> inputValues) {
        final var env = new LinkedHashMap<String, Value.Signal>();
        for (final var input : inputNames) {
            final Value.Signal supplied = inputValues == null ? null : inputValues.get(input);
            env.put(input, supplied == null ? Value.Signal.UNKNOWN : supplied);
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

    /** Returns a deterministic, readable BLIF representation of this model. */
    public String toBlif() {
        if (parseError != null) {
            throw new IllegalStateException("cannot generate BLIF from invalid model: "
                    + parseError);
        }
        final var out = new StringBuilder();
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
        out.append(".end\n");
        return out.toString();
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
        final var lines = logicalLines(sourceText);
        String modelName = null;
        var sawInputs = false;
        var sawOutputs = false;
        var sawEnd = false;
        final var inputNames = new ArrayList<String>();
        final var outputNames = new ArrayList<String>();
        final var declared = new LinkedHashSet<String>();
        final var nodeOrder = new ArrayList<String>();
        final var nodes = new ArrayList<Node>();
        final var driven = new LinkedHashSet<String>();
        NodeBuilder current = null;
        for (final var logical : lines) {
            final var text = logical.text.trim();
            if (text.isEmpty()) {
                continue;
            }
            if (sawEnd) {
                throw error(logical.line, "content after .end");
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
            if (UNSUPPORTED_SEQUENTIAL.contains(command)) {
                throw error(logical.line, "unsupported BLIF command " + words[0]
                        + ": sequential elements are not supported (combinational BLIF subset "
                        + "only)");
            }
            if (UNSUPPORTED_HIERARCHICAL.contains(command)) {
                throw error(logical.line, "unsupported BLIF command " + words[0]
                        + ": hierarchical/blackbox models and gate subcircuits are not "
                        + "supported (combinational BLIF subset only)");
            }
            if (current != null) {
                final var node = current.finish();
                if (!driven.add(node.output)) {
                    throw error(current.line, "duplicate .names driver for signal '"
                            + node.output + "'");
                }
                nodeOrder.add(node.output);
                nodes.add(node);
                current = null;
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
                    current = new NodeBuilder(output, nodeInputs, logical.line);
                }
                case ".end" -> {
                    if (words.length != 1) {
                        throw error(logical.line, ".end takes no arguments");
                    }
                    sawEnd = true;
                }
                default -> throw error(logical.line, "unknown BLIF command: " + words[0]);
            }
        }
        if (current != null) {
            final var node = current.finish();
            if (!driven.add(node.output)) {
                throw error(current.line, "duplicate .names driver for signal '"
                        + node.output + "'");
            }
            nodeOrder.add(node.output);
            nodes.add(node);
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
        return new BlifModel(modelName, inputNames, outputNames, nodeOrder, nodes, null);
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

    private static List<LogicalLine> logicalLines(String source) {
        final var result = new ArrayList<LogicalLine>();
        final var physical = source.split("\r?\n", -1);
        final var pending = new StringBuilder();
        var pendingLine = -1;
        for (var i = 0; i < physical.length; i++) {
            var line = physical[i];
            final int hash = line.indexOf('#');
            if (hash >= 0) {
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
