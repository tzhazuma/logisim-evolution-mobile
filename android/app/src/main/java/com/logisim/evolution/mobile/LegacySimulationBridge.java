package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.CircProject;
import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.LegacyCircMigrator;
import com.logisim.evolution.mobile.core.Simulator;
import com.logisim.evolution.mobile.core.Value;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Runs the legacy single-bit {@link Circuit} model on the multi-bit four-state
 * core by migrating it to a {@link CircProject}, mapping it with
 * {@link CircSimulationMapper} and evaluating it with {@link Simulator}.
 *
 * <p>Legacy input toggles are synced into the mapped input pins before every
 * run, and mapped output pin / gate values are copied back into the legacy
 * per-component {@link CircuitSimulator.Result}. Any circuit the core cannot
 * map falls back to {@link CircuitSimulator} with a recorded reason.
 */
public final class LegacySimulationBridge {

    private LegacySimulationBridge() {
    }

    public static CircuitSimulator.Result simulate(Circuit circuit) {
        if (circuit == null) {
            return new CircuitSimulator.Result(new HashMap<>(), false, 0);
        }
        if (hasFeedbackCycle(circuit)) {
            return legacyFallback(circuit, "combinational feedback cycle");
        }
        try {
            return simulateWithCore(circuit);
        } catch (RuntimeException exception) {
            return legacyFallback(circuit, describe(exception));
        }
    }

    private static CircuitSimulator.Result legacyFallback(Circuit circuit, String reason) {
        CircuitSimulator.Result fallback = CircuitSimulator.simulate(circuit);
        return new CircuitSimulator.Result(copyValues(circuit, fallback),
                fallback.oscillating, fallback.iterations, reason);
    }

    /**
     * The legacy simulator reports combinational loops as oscillating from an
     * all-zero start, while the four-state core settles them to a stable value
     * (usually X/E) from an all-unknown start. Keep the legacy outcome for
     * feedback circuits by routing them to the legacy simulator.
     */
    private static boolean hasFeedbackCycle(Circuit circuit) {
        Map<String, List<String>> adjacency = new HashMap<>();
        for (CircuitComponent component : circuit.components) {
            adjacency.put(component.id, new ArrayList<>());
        }
        for (Connection connection : circuit.connections) {
            if (adjacency.containsKey(connection.from)
                    && adjacency.containsKey(connection.to)) {
                adjacency.get(connection.from).add(connection.to);
            }
        }
        Map<String, Integer> state = new HashMap<>();
        for (CircuitComponent component : circuit.components) {
            if (visit(component.id, adjacency, state)) {
                return true;
            }
        }
        return false;
    }

    private static boolean visit(String id, Map<String, List<String>> adjacency,
            Map<String, Integer> state) {
        Integer current = state.get(id);
        if (current != null) {
            return current == 1;
        }
        state.put(id, 1);
        for (String next : adjacency.getOrDefault(id, List.of())) {
            if (visit(next, adjacency, state)) {
                return true;
            }
        }
        state.put(id, 2);
        return false;
    }

    private static CircuitSimulator.Result simulateWithCore(Circuit circuit) {
        CircProject project = LegacyCircMigrator.toProject(circuit);
        CircSimulationMapper.MappingResult mapping = CircSimulationMapper.map(project);

        int count = circuit.components.size();
        if (mapping.components().size() != count) {
            throw new IllegalStateException("mapped component count mismatch: expected "
                    + count + " but was " + mapping.components().size());
        }

        String[] mappedIds = new String[count];
        for (int i = 0; i < count; i++) {
            String mappedId = "c" + i;
            if (mapping.info(mappedId) == null) {
                throw new IllegalStateException("missing mapped component " + mappedId);
            }
            mappedIds[i] = mappedId;
        }

        for (int i = 0; i < count; i++) {
            CircuitComponent component = circuit.components.get(i);
            if (component.type == ComponentType.INPUT) {
                mapping.setPin(mappedIds[i], component.value ? 1L : 0L);
            }
        }

        Simulator simulator = new Simulator(mapping.nets(), mapping.components());
        Simulator.Result result = simulator.simulate();

        Map<String, LogicValue> values = new HashMap<>();
        for (int i = 0; i < count; i++) {
            CircuitComponent component = circuit.components.get(i);
            String mappedId = mappedIds[i];
            Value value;
            switch (component.type) {
                case INPUT -> value = mapping.pinValue(mappedId);
                case OUTPUT -> value = mapping.read(result, mappedId);
                default -> {
                    CircSimulationMapper.PortPlacement outputPort =
                            mapping.port(mappedId, "out");
                    value = outputPort == null ? null : result.value(outputPort.netId());
                }
            }
            values.put(component.id, toLogicValue(value));
        }

        boolean oscillating = result.oscillating() || result.limitExceeded();
        return new CircuitSimulator.Result(values, oscillating, result.iterations());
    }

    private static LogicValue toLogicValue(Value value) {
        if (value == null || value.width() == 0) {
            return LogicValue.UNKNOWN;
        }
        return switch (value.get(0)) {
            case FALSE -> LogicValue.ZERO;
            case TRUE -> LogicValue.ONE;
            case UNKNOWN -> LogicValue.UNKNOWN;
            case ERROR -> LogicValue.ERROR;
        };
    }

    private static Map<String, LogicValue> copyValues(Circuit circuit,
            CircuitSimulator.Result result) {
        Map<String, LogicValue> values = new HashMap<>();
        for (CircuitComponent component : circuit.components) {
            values.put(component.id, result.valueOf(component.id));
        }
        return values;
    }

    private static String describe(RuntimeException exception) {
        String message = exception.getMessage();
        if (message == null || message.isBlank()) {
            return exception.getClass().getSimpleName();
        }
        return message;
    }
}
