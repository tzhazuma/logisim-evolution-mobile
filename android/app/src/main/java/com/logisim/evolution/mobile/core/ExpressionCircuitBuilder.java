package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Builds a native {@link CircProject} from Boolean expressions.
 *
 * <p>The expression language is the one produced by {@link BooleanExpression}: constants
 * {@code 0}/{@code 1}, input names, {@code ¬} (NOT), {@code ·} (AND), {@code +} (OR), with
 * parentheses accepted as optional grouping. Precedence is {@code ¬} &gt; {@code ·} &gt;
 * {@code +}. Each output expression is synthesised with binary two-input AND/OR gates, single
 * input NOT gates and Wiring Constant components for constant outputs. Inputs and outputs are
 * single-bit Pin components labelled with the truth-table column names.
 *
 * <p>The generated project uses canonical library names in its library table and only standard
 * Wiring/Gates components, so it can be opened directly by {@code CircDocumentActivity} and
 * simulated by {@link CircSimulationMapper}. Wires are routed on unique vertical channels with
 * one globally unique Y coordinate per port, which keeps independent nets from touching at
 * crossings.
 */
public final class ExpressionCircuitBuilder {

    public static final String DEFAULT_CIRCUIT_NAME = "Generated";
    public static final int MAX_EXPRESSION_LENGTH = 200_000;
    public static final int MAX_DEPTH = 512;
    public static final int MAX_COMPONENTS = 200_000;

    private static final int INPUT_X = 100;
    private static final int GATE_X = 420;
    private static final int OUTPUT_X = 760;
    private static final int START_Y = 100;
    private static final int ROW_STEP = 140;

    private ExpressionCircuitBuilder() {
    }

    /** Malformed expression syntax or an output whose column cannot be expressed. */
    public static final class ExpressionException extends Exception {
        private final int position;

        public ExpressionException(int position, String message) {
            super(position > 0 ? message + " (at position " + position + ")" : message);
            this.position = position;
        }

        /** 1-based character offset in the expression, or 0 for file/output-level errors. */
        public int position() {
            return position;
        }
    }

    /**
     * Generates expressions for every output of {@code table} and builds the equivalent circuit.
     *
     * @throws ExpressionException if an output column contains {@code X}/{@code E} and therefore
     *     has no expression
     */
    public static CircProject buildFromTruthTable(TruthTable table) throws ExpressionException {
        Objects.requireNonNull(table, "table must not be null");
        final var results = BooleanExpression.generateAll(table);
        final var expressions = new ArrayList<String>(results.size());
        for (final var result : results) {
            if (!result.isAvailable()) {
                throw new ExpressionException(0, "output '" + result.outputName()
                        + "' contains X/E and has no Boolean expression: " + result.message());
            }
            expressions.add(result.expression());
        }
        return buildFromExpressions(table.inputNames(), table.outputNames(), expressions);
    }

    /** Alias for {@link #buildFromExpressions(List, List, List)}. */
    public static CircProject build(List<String> inputNames, List<String> outputNames,
            List<String> expressions) throws ExpressionException {
        return buildFromExpressions(inputNames, outputNames, expressions);
    }

    /**
     * Builds a circuit whose input pins are {@code inputNames}, whose output pins are
     * {@code outputNames}, and whose output {@code i} is driven by {@code expressions.get(i)}.
     *
     * @throws IllegalArgumentException if the column lists are invalid
     * @throws ExpressionException if an expression is malformed or uses an unknown variable
     */
    public static CircProject buildFromExpressions(List<String> inputNames,
            List<String> outputNames, List<String> expressions) throws ExpressionException {
        if (inputNames == null || inputNames.isEmpty()) {
            throw new IllegalArgumentException("at least one input name is required");
        }
        if (inputNames.size() > TruthTable.MAX_INPUTS) {
            throw new IllegalArgumentException("too many input names: " + inputNames.size());
        }
        if (outputNames == null || outputNames.isEmpty()) {
            throw new IllegalArgumentException("at least one output name is required");
        }
        if (expressions == null || expressions.size() != outputNames.size()) {
            throw new IllegalArgumentException(
                    "expressions must match output names: expected " + outputNames.size()
                            + ", got " + (expressions == null ? "null" : expressions.size()));
        }
        final var inputs = new ArrayList<String>(inputNames.size());
        final var seenInputs = new HashSet<String>();
        for (final var name : inputNames) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("input names must not be blank");
            }
            if (!seenInputs.add(name)) {
                throw new IllegalArgumentException("duplicate input name: " + name);
            }
            validateExpressionName(name, "input");
            inputs.add(name);
        }
        final var outputs = new ArrayList<String>(outputNames.size());
        final var seenOutputs = new HashSet<String>();
        for (final var name : outputNames) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("output names must not be blank");
            }
            if (!seenOutputs.add(name)) {
                throw new IllegalArgumentException("duplicate output name: " + name);
            }
            outputs.add(name);
        }
        for (int i = 0; i < expressions.size(); i++) {
            final var expression = expressions.get(i);
            if (expression == null) {
                throw new IllegalArgumentException(
                        "expression for output '" + outputs.get(i) + "' is null");
            }
            if (expression.length() > MAX_EXPRESSION_LENGTH) {
                throw new IllegalArgumentException("expression for output '" + outputs.get(i)
                        + "' exceeds " + MAX_EXPRESSION_LENGTH + " characters");
            }
        }

        final var builder = new Builder(inputs);
        final var parser = new Parser(inputs);
        for (int i = 0; i < outputs.size(); i++) {
            if (Thread.currentThread().isInterrupted()) {
                throw new IllegalStateException("cancelled");
            }
            final var node = parser.parse(expressions.get(i));
            final var signal = builder.realize(node);
            builder.addOutput(outputs.get(i), signal);
        }
        return builder.finish();
    }

    private static void validateExpressionName(String name, String kind) {
        if ("0".equals(name) || "1".equals(name)) {
            throw new IllegalArgumentException(kind + " name conflicts with a constant: " + name);
        }
        for (int i = 0; i < name.length(); i++) {
            final char c = name.charAt(i);
            if (Character.isWhitespace(c) || "¬·+()".indexOf(c) >= 0) {
                throw new IllegalArgumentException(kind + " name cannot be represented in the "
                        + "expression syntax: \"" + name + "\"");
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Expression AST

    private interface Node {
    }

    private static final class ConstNode implements Node {
        final boolean value;

        ConstNode(boolean value) {
            this.value = value;
        }
    }

    private static final class VarNode implements Node {
        final String name;

        VarNode(String name) {
            this.name = name;
        }
    }

    private static final class NotNode implements Node {
        final Node child;

        NotNode(Node child) {
            this.child = child;
        }
    }

    private static final class AndNode implements Node {
        final List<Node> children;

        AndNode(List<Node> children) {
            this.children = List.copyOf(children);
        }
    }

    private static final class OrNode implements Node {
        final List<Node> children;

        OrNode(List<Node> children) {
            this.children = List.copyOf(children);
        }
    }

    private static Node makeNot(Node child) {
        if (child instanceof ConstNode constant) {
            return new ConstNode(!constant.value);
        }
        if (child instanceof NotNode outer) {
            return outer.child;
        }
        return new NotNode(child);
    }

    private static Node makeAnd(List<Node> parts) {
        final var flattened = new ArrayList<Node>();
        for (final var part : parts) {
            if (part instanceof ConstNode constant) {
                if (!constant.value) {
                    return new ConstNode(false);
                }
                continue;
            }
            if (part instanceof AndNode nested) {
                flattened.addAll(nested.children);
            } else {
                flattened.add(part);
            }
        }
        if (flattened.isEmpty()) {
            return new ConstNode(true);
        }
        if (flattened.size() == 1) {
            return flattened.get(0);
        }
        return new AndNode(flattened);
    }

    private static Node makeOr(List<Node> parts) {
        final var flattened = new ArrayList<Node>();
        for (final var part : parts) {
            if (part instanceof ConstNode constant) {
                if (constant.value) {
                    return new ConstNode(true);
                }
                continue;
            }
            if (part instanceof OrNode nested) {
                flattened.addAll(nested.children);
            } else {
                flattened.add(part);
            }
        }
        if (flattened.isEmpty()) {
            return new ConstNode(false);
        }
        if (flattened.size() == 1) {
            return flattened.get(0);
        }
        return new OrNode(flattened);
    }

    private static final class Parser {
        private final String[] names;
        private final Set<String> knownNames;
        private String text = "";
        private int pos;
        private int depth;

        Parser(List<String> inputNames) {
            final var sorted = new ArrayList<String>(inputNames);
            sorted.sort(Comparator.comparingInt(String::length).reversed()
                    .thenComparing(Comparator.naturalOrder()));
            this.names = sorted.toArray(new String[0]);
            this.knownNames = new HashSet<>(inputNames);
        }

        Node parse(String expression) throws ExpressionException {
            this.text = expression;
            this.pos = 0;
            this.depth = 0;
            skipWhitespace();
            if (pos >= text.length()) {
                throw error("empty expression");
            }
            final var node = parseOr();
            skipWhitespace();
            if (pos < text.length()) {
                throw error("unexpected character '" + text.charAt(pos) + "'");
            }
            return node;
        }

        private Node parseOr() throws ExpressionException {
            final var terms = new ArrayList<Node>();
            terms.add(parseAnd());
            while (true) {
                skipWhitespace();
                if (pos < text.length() && text.charAt(pos) == '+') {
                    pos++;
                    terms.add(parseAnd());
                } else {
                    break;
                }
            }
            return makeOr(terms);
        }

        private Node parseAnd() throws ExpressionException {
            final var factors = new ArrayList<Node>();
            factors.add(parseUnary());
            while (true) {
                skipWhitespace();
                if (pos < text.length() && text.charAt(pos) == '·') {
                    pos++;
                    factors.add(parseUnary());
                } else {
                    break;
                }
            }
            return makeAnd(factors);
        }

        private Node parseUnary() throws ExpressionException {
            depth++;
            if (depth > MAX_DEPTH) {
                throw error("expression nesting exceeds " + MAX_DEPTH);
            }
            try {
                skipWhitespace();
                if (pos >= text.length()) {
                    throw error("unexpected end of expression");
                }
                final char c = text.charAt(pos);
                if (c == '¬') {
                    pos++;
                    return makeNot(parseUnary());
                }
                if (c == '(') {
                    pos++;
                    final var inner = parseOr();
                    skipWhitespace();
                    if (pos >= text.length() || text.charAt(pos) != ')') {
                        throw error("missing ')'");
                    }
                    pos++;
                    return inner;
                }
                return parseAtom();
            } finally {
                depth--;
            }
        }

        private Node parseAtom() throws ExpressionException {
            skipWhitespace();
            for (final var name : names) {
                if (text.startsWith(name, pos)) {
                    pos += name.length();
                    return new VarNode(name);
                }
            }
            if (pos >= text.length()) {
                throw error("unexpected end of expression");
            }
            final char c = text.charAt(pos);
            if (c == '0' || c == '1') {
                pos++;
                return new ConstNode(c == '1');
            }
            if (Character.isLetter(c) || c == '_' || c == '[') {
                final int start = pos;
                while (pos < text.length()) {
                    final char next = text.charAt(pos);
                    if (Character.isLetterOrDigit(next) || next == '_' || next == '['
                            || next == ']' || next == '.') {
                        pos++;
                    } else {
                        break;
                    }
                }
                final var token = text.substring(start, pos);
                if (!knownNames.contains(token)) {
                    throw new ExpressionException(start + 1,
                            "unknown input variable '" + token + "'");
                }
                return new VarNode(token);
            }
            throw error("unexpected character '" + c + "'");
        }

        private void skipWhitespace() {
            while (pos < text.length() && Character.isWhitespace(text.charAt(pos))) {
                pos++;
            }
        }

        private ExpressionException error(String message) {
            return new ExpressionException(pos + 1, message);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Circuit synthesis

    private static final class Builder {
        private final List<CircProject.Component> components = new ArrayList<>();
        private final List<CircProject.Wire> wires = new ArrayList<>();
        private final Map<CircProject.Point, List<CircProject.Point>> nets =
                new LinkedHashMap<>();
        private final Map<String, CircProject.Point> inputPorts = new HashMap<>();
        private int nextSlot;
        private int maxPortX;
        private int maxPortY;

        Builder(List<String> inputNames) {
            for (final var name : inputNames) {
                final var point = new CircProject.Point(INPUT_X, rowY(nextSlot++));
                final var attributes = new LinkedHashMap<String, String>();
                attributes.put("label", name);
                attributes.put("facing", "east");
                attributes.put("width", "1");
                attributes.put("output", "false");
                addComponent("0", "Pin", point, attributes);
                inputPorts.put(name, point);
                trackPort(point);
            }
        }

        CircProject.Point realize(Node node) {
            if (node instanceof ConstNode constant) {
                return addConstant(constant.value);
            }
            if (node instanceof VarNode variable) {
                final var point = inputPorts.get(variable.name);
                if (point == null) {
                    throw new IllegalStateException("unknown variable: " + variable.name);
                }
                return point;
            }
            if (node instanceof NotNode not) {
                final var input = realize(not.child);
                return addNot(input);
            }
            if (node instanceof AndNode and) {
                return realizeAssociative(and.children, "AND Gate");
            }
            if (node instanceof OrNode or) {
                return realizeAssociative(or.children, "OR Gate");
            }
            throw new IllegalStateException("unsupported expression node: " + node);
        }

        private CircProject.Point realizeAssociative(List<Node> children, String gateName) {
            var current = realize(children.get(0));
            for (int i = 1; i < children.size(); i++) {
                final var next = realize(children.get(i));
                current = addBinaryGate(gateName, current, next);
            }
            return current;
        }

        private CircProject.Point addConstant(boolean value) {
            ensureCapacity();
            final var point = new CircProject.Point(GATE_X, rowY(nextSlot++));
            final var attributes = new LinkedHashMap<String, String>();
            attributes.put("facing", "east");
            attributes.put("width", "1");
            attributes.put("value", value ? "0x1" : "0x0");
            addComponent("0", "Constant", point, attributes);
            trackPort(point);
            return point;
        }

        private CircProject.Point addNot(CircProject.Point input) {
            ensureCapacity();
            final var output = new CircProject.Point(GATE_X, rowY(nextSlot++));
            final var gateInput = new CircProject.Point(GATE_X - 30, output.y());
            final var attributes = new LinkedHashMap<String, String>();
            attributes.put("facing", "east");
            attributes.put("width", "1");
            attributes.put("size", "30");
            addComponent("1", "NOT Gate", output, attributes);
            trackPort(output);
            trackPort(gateInput);
            connect(input, gateInput);
            return output;
        }

        private CircProject.Point addBinaryGate(String gateName, CircProject.Point first,
                CircProject.Point second) {
            ensureCapacity();
            final var output = new CircProject.Point(GATE_X, rowY(nextSlot++));
            final var input0 = new CircProject.Point(GATE_X - 50, output.y() - 20);
            final var input1 = new CircProject.Point(GATE_X - 50, output.y() + 20);
            final var attributes = new LinkedHashMap<String, String>();
            attributes.put("facing", "east");
            attributes.put("width", "1");
            attributes.put("size", "50");
            attributes.put("inputs", "2");
            addComponent("1", gateName, output, attributes);
            trackPort(output);
            trackPort(input0);
            trackPort(input1);
            connect(first, input0);
            connect(second, input1);
            return output;
        }

        void addOutput(String name, CircProject.Point signal) {
            final var point = new CircProject.Point(OUTPUT_X, rowY(nextSlot++));
            final var attributes = new LinkedHashMap<String, String>();
            attributes.put("label", name);
            attributes.put("facing", "west");
            attributes.put("width", "1");
            attributes.put("output", "true");
            addComponent("0", "Pin", point, attributes);
            trackPort(point);
            connect(signal, point);
        }

        private void connect(CircProject.Point source, CircProject.Point sink) {
            nets.computeIfAbsent(source, key -> new ArrayList<>()).add(sink);
        }

        private void addComponent(String library, String name, CircProject.Point location,
                Map<String, String> attributes) {
            ensureCapacity();
            components.add(new CircProject.Component(library, name, location, attributes));
        }

        private void ensureCapacity() {
            if (components.size() >= MAX_COMPONENTS) {
                throw new IllegalStateException(
                        "generated circuit exceeds " + MAX_COMPONENTS + " components");
            }
        }

        private void trackPort(CircProject.Point point) {
            if (point.x() > maxPortX) {
                maxPortX = point.x();
            }
            if (point.y() > maxPortY) {
                maxPortY = point.y();
            }
        }

        private void addWire(CircProject.Point from, CircProject.Point to) {
            if (from.equals(to)) {
                return;
            }
            if (from.x() != to.x() && from.y() != to.y()) {
                throw new IllegalStateException("non-orthogonal wire: " + from + " -> " + to);
            }
            wires.add(new CircProject.Wire(from, to));
        }

        CircProject finish() {
            final int netCount = nets.size();
            // Leave room on the left for one vertical sink channel per net.
            final int shift = 100 + 20 * netCount;
            final int rightBase = shift + maxPortX + 100;
            final int trackBase = maxPortY + 100;
            int index = 0;
            for (final var entry : nets.entrySet()) {
                final var driver = shift(entry.getKey(), shift);
                final var sinks = entry.getValue();
                // Sinks escape to the left, drivers to the right: this avoids crossing the
                // paired input/output ports of a NOT gate, which share the same y coordinate.
                final int leftChannelX = shift - 20 * (index + 1);
                final int rightChannelX = rightBase + 20 * index;
                final int trackY = trackBase + 20 * index;
                addWire(driver, new CircProject.Point(rightChannelX, driver.y()));
                addWire(new CircProject.Point(rightChannelX, driver.y()),
                        new CircProject.Point(rightChannelX, trackY));
                addWire(new CircProject.Point(rightChannelX, trackY),
                        new CircProject.Point(leftChannelX, trackY));
                int minSinkY = Integer.MAX_VALUE;
                for (final var raw : sinks) {
                    final var sink = shift(raw, shift);
                    minSinkY = Math.min(minSinkY, sink.y());
                    addWire(new CircProject.Point(leftChannelX, sink.y()), sink);
                }
                addWire(new CircProject.Point(leftChannelX, trackY),
                        new CircProject.Point(leftChannelX, minSinkY));
                index++;
            }
            final var shiftedComponents =
                    new ArrayList<CircProject.Component>(components.size());
            for (final var component : components) {
                shiftedComponents.add(new CircProject.Component(component.lib(),
                        component.name(), shift(component.location(), shift),
                        component.attributes()));
            }
            final var projectAttributes = new LinkedHashMap<String, String>();
            projectAttributes.put("source", "4.1.0");
            projectAttributes.put("version", "1.0");
            final var circuitAttributes = new LinkedHashMap<String, String>();
            circuitAttributes.put("circuit", DEFAULT_CIRCUIT_NAME);
            final var circuit = new CircProject.Circuit(DEFAULT_CIRCUIT_NAME, circuitAttributes,
                    shiftedComponents, wires);
            return new CircProject(projectAttributes, DEFAULT_CIRCUIT_NAME,
                    List.of(new CircProject.Library("#Wiring", "0"),
                            new CircProject.Library("#Gates", "1")),
                    List.of(circuit));
        }

        private static CircProject.Point shift(CircProject.Point point, int dx) {
            return new CircProject.Point(point.x() + dx, point.y());
        }

        private static int rowY(int slot) {
            return START_Y + slot * ROW_STEP;
        }
    }
}
