package com.logisim.evolution.mobile;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Iterative four-state simulator.
 *
 * Every non-input component starts at ZERO so feedback cycles can be observed.
 * In each pass, drivers on each input port are merged and gate outputs are
 * recomputed. The simulation stops when the state repeats (stable or cyclic).
 * A repeated non-equal state is reported as oscillation.
 */
public final class CircuitSimulator {
    public static final int MAX_ITERATIONS = 256;
    private static final String PORT_SEPARATOR = "\u0000";

    public static final class Result {
        private final Map<String, LogicValue> values;
        public final boolean oscillating;
        public final int iterations;
        private final String fallbackReason;

        Result(Map<String, LogicValue> values, boolean oscillating, int iterations) {
            this(values, oscillating, iterations, null);
        }

        Result(Map<String, LogicValue> values, boolean oscillating, int iterations,
                String fallbackReason) {
            this.values = Collections.unmodifiableMap(values);
            this.oscillating = oscillating;
            this.iterations = iterations;
            this.fallbackReason = fallbackReason;
        }

        public LogicValue valueOf(String componentId) {
            LogicValue value = values.get(componentId);
            return value == null ? LogicValue.UNKNOWN : value;
        }

        /** True when the legacy single-bit simulator produced this result as a fallback. */
        public boolean legacyFallback() {
            return fallbackReason != null;
        }

        /** Reason the new core could not simulate the circuit, or null when it did. */
        public String fallbackReason() {
            return fallbackReason;
        }
    }

    private CircuitSimulator() {
    }

    public static Result simulate(Circuit circuit) {
        Map<String, LogicValue> state = new HashMap<>();
        for (CircuitComponent component : circuit.components) {
            LogicValue initial = component.type == ComponentType.INPUT
                    ? LogicValue.of(component.value)
                    : LogicValue.ZERO;
            state.put(component.id, initial);
        }

        Set<String> seen = new HashSet<>();
        boolean stable = false;
        boolean oscillating = false;
        int iterations = 0;

        while (iterations < MAX_ITERATIONS) {
            String signature = signature(circuit, state);
            if (!seen.add(signature)) {
                oscillating = true;
                break;
            }
            Map<String, LogicValue> next = step(circuit, state);
            iterations++;
            if (next.equals(state)) {
                state = next;
                stable = true;
                break;
            }
            state = next;
        }
        if (!stable && !oscillating) {
            oscillating = true;
        }
        return new Result(new HashMap<>(state), oscillating, iterations);
    }

    private static Map<String, LogicValue> step(Circuit circuit,
                                                Map<String, LogicValue> state) {
        Map<String, List<LogicValue>> drivers = new HashMap<>();
        for (Connection connection : circuit.connections) {
            LogicValue source = state.get(connection.from);
            if (source == null) {
                source = LogicValue.UNKNOWN;
            }
            String key = connection.to + PORT_SEPARATOR + connection.input;
            List<LogicValue> list = drivers.get(key);
            if (list == null) {
                list = new ArrayList<>();
                drivers.put(key, list);
            }
            list.add(source);
        }

        Map<String, LogicValue> next = new HashMap<>();
        for (CircuitComponent component : circuit.components) {
            if (component.type == ComponentType.INPUT) {
                next.put(component.id, LogicValue.of(component.value));
                continue;
            }

            int count = component.type.inputCount();
            LogicValue[] inputs = new LogicValue[count];
            for (int i = 0; i < count; i++) {
                inputs[i] = LogicValue.merge(
                        drivers.get(component.id + PORT_SEPARATOR + i));
            }

            if (component.type == ComponentType.OUTPUT) {
                next.put(component.id, inputs[0]);
            } else {
                next.put(component.id, component.type.compute(inputs));
            }
        }
        return next;
    }

    private static String signature(Circuit circuit, Map<String, LogicValue> state) {
        StringBuilder builder = new StringBuilder(circuit.components.size() * 3);
        for (CircuitComponent component : circuit.components) {
            LogicValue value = state.get(component.id);
            builder.append(value == null ? '?' : value.symbol().charAt(0));
        }
        return builder.toString();
    }
}
