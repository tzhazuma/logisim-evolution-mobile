package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * A simulated circuit component: a stable id, named input and output ports, and a pure
 * {@link Evaluator} that turns input values into output values.
 *
 * <p>Port ids are the indices of {@link #inputs()} and {@link #outputs()}, matching
 * {@link Net.Endpoint#portId()}. Values travel by port name: the evaluator reads inputs keyed by
 * input name and returns outputs keyed by output name. An output missing from the returned map is
 * treated as unchanged by {@link Simulator}; entries with unknown names are ignored.
 */
public final class ComponentNode {

    /** Computes output port values from input port values. Implementations must be pure. */
    @FunctionalInterface
    public interface Evaluator {
        Map<String, Value> evaluate(Map<String, Value> inputs);
    }

    private final String id;
    private final List<String> inputs;
    private final List<String> outputs;
    private final Evaluator evaluator;

    /**
     * Creates a component. Input and output names must be unique within their own list; a name may
     * appear once as an input and once as an output.
     *
     * @throws IllegalArgumentException if the id is blank, a name is blank or repeated, or a list
     *     is null
     */
    public ComponentNode(String id, List<String> inputs, List<String> outputs,
            Evaluator evaluator) {
        if (id == null || id.isBlank()) {
            throw new IllegalArgumentException("id must not be blank");
        }
        this.id = id;
        this.inputs = copyPorts(inputs, "inputs");
        this.outputs = copyPorts(outputs, "outputs");
        this.evaluator = Objects.requireNonNull(evaluator, "evaluator must not be null");
    }

    private static List<String> copyPorts(List<String> ports, String which) {
        if (ports == null) {
            throw new IllegalArgumentException(which + " must not be null");
        }
        final var copy = new ArrayList<String>(ports.size());
        final var names = new HashSet<String>();
        for (final var name : ports) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(which + " must not contain blank names");
            }
            if (!names.add(name)) {
                throw new IllegalArgumentException("duplicate " + which + " name: " + name);
            }
            copy.add(name);
        }
        return List.copyOf(copy);
    }

    public String id() {
        return id;
    }

    /** Input port names; the index of a name is its port id. */
    public List<String> inputs() {
        return inputs;
    }

    /** Output port names; the index of a name is its port id. */
    public List<String> outputs() {
        return outputs;
    }

    public Evaluator evaluator() {
        return evaluator;
    }

    public String inputName(int portId) {
        return portId >= 0 && portId < inputs.size() ? inputs.get(portId) : null;
    }

    public String outputName(int portId) {
        return portId >= 0 && portId < outputs.size() ? outputs.get(portId) : null;
    }

    /**
     * Runs the evaluator. The input map is read-only; implementations must not retain or mutate
     * it.
     */
    public Map<String, Value> evaluate(Map<String, Value> inputs) {
        return evaluator.evaluate(inputs == null ? Map.of() : inputs);
    }

    @Override
    public String toString() {
        return "ComponentNode{id=" + id + ", inputs=" + inputs + ", outputs=" + outputs + "}";
    }
}
