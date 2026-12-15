package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.TreeMap;
import java.util.TreeSet;

/**
 * Event-driven four-state simulator over a fixed set of {@link Net}s and
 * {@link ComponentNode}s.
 *
 * <p>A run starts with every net at {@link Value#unknown(int)}, offered to an {@link EventQueue}
 * with a one-tick delay. Each batch commits the delivered net values, evaluates the sink
 * components of every touched net (all components in the first batch, so source components fire),
 * and schedules changed outputs onto their driver nets one tick later. A net with several drivers
 * is resolved through {@link Net#resolve(Map)}, which also normalizes width mismatches.
 *
 * <p>Evaluation within a batch is simultaneous: all affected outputs are computed from the
 * committed net values before any new event is scheduled. The run is single-threaded; create one
 * {@code Simulator} per circuit.
 */
public final class Simulator {

    /** Maximum number of batches before a non-settling run is reported as oscillating. */
    public static final int MAX_BATCHES = 1000;

    /**
     * Outcome of one simulation run.
     *
     * @param values final value of every net, keyed by net id
     * @param oscillatingNetIds nets still scheduled when the run stopped; empty when the circuit
     *     settled within the configured simulation limit
     * @param iterations number of batches processed
     * @param limitExceeded true when the run stopped because the propagation limit or event
     *     queue capacity was reached with events still pending
     */
    public record Result(Map<Integer, Value> values, List<Integer> oscillatingNetIds,
            int iterations, boolean limitExceeded) {

        public Result(Map<Integer, Value> values, List<Integer> oscillatingNetIds,
                int iterations) {
            this(values, oscillatingNetIds, iterations, false);
        }

        public Result {
            if (iterations < 0) {
                throw new IllegalArgumentException(
                        "iterations must be non-negative: " + iterations);
            }
            final var sortedValues = new TreeMap<Integer, Value>();
            for (final var entry : Objects.requireNonNull(values, "values must not be null")
                    .entrySet()) {
                if (entry.getKey() == null || entry.getValue() == null) {
                    throw new IllegalArgumentException("values must not contain null entries");
                }
                sortedValues.put(entry.getKey(), entry.getValue());
            }
            values = Collections.unmodifiableMap(sortedValues);

            final var sortedNets = new TreeSet<Integer>();
            for (final var netId : Objects.requireNonNull(oscillatingNetIds,
                    "oscillatingNetIds must not be null")) {
                if (netId == null) {
                    throw new IllegalArgumentException(
                            "oscillatingNetIds must not contain null entries");
                }
                sortedNets.add(netId);
            }
            oscillatingNetIds = List.copyOf(sortedNets);
        }

        public boolean oscillating() {
            return !oscillatingNetIds.isEmpty();
        }

        /** Returns the final value of {@code netId}, or {@code null} for an unknown net. */
        public Value value(int netId) {
            return values.get(netId);
        }
    }

    private final List<Net> nets;
    private final SimulationOptions.Config options;
    private final Map<Integer, Net> netsById;
    private final Map<String, ComponentNode> componentsById;
    private final Map<String, Integer> sinkNetByEndpoint;
    private final Map<String, List<Net>> driverNetsByEndpoint;

    /**
     * Validates the topology and prepares the id mappings used by {@link #simulate()}.
     *
     * @throws IllegalArgumentException if an id is duplicated, an endpoint names an unknown
     *     component or port, or an input port is connected to more than one net
     */
    public Simulator(List<Net> nets, List<ComponentNode> components) {
        this(nets, components, SimulationOptions.defaults());
    }

    /**
     * Creates a simulator using explicit project/circuit simulation options.
     *
     * @throws IllegalArgumentException if an id is duplicated, an endpoint names an unknown
     *     component or port, an input port is connected to more than one net, or the options are
     *     invalid
     */
    public Simulator(List<Net> nets, List<ComponentNode> components,
            SimulationOptions.Config options) {
        Objects.requireNonNull(nets, "nets must not be null");
        Objects.requireNonNull(components, "components must not be null");

        final var netList = new ArrayList<Net>(nets.size());
        final var byNetId = new LinkedHashMap<Integer, Net>();
        for (final var net : nets) {
            Objects.requireNonNull(net, "net must not be null");
            if (byNetId.putIfAbsent(net.id(), net) != null) {
                throw new IllegalArgumentException("duplicate net id: " + net.id());
            }
            netList.add(net);
        }

        final var byComponentId = new LinkedHashMap<String, ComponentNode>();
        for (final var component : components) {
            Objects.requireNonNull(component, "component must not be null");
            if (byComponentId.putIfAbsent(component.id(), component) != null) {
                throw new IllegalArgumentException(
                        "duplicate component id: " + component.id());
            }
        }

        final var sinkNets = new LinkedHashMap<String, Integer>();
        final var driverNets = new LinkedHashMap<String, List<Net>>();
        for (final var net : netList) {
            for (final var driver : net.drivers()) {
                final var component = byComponentId.get(driver.componentId());
                if (component == null) {
                    throw new IllegalArgumentException("net " + net.id()
                            + " drives unknown component: " + driver.componentId());
                }
                if (component.outputName(driver.portId()) == null) {
                    throw new IllegalArgumentException("net " + net.id()
                            + " drives unknown output port " + driver.portId()
                            + " of component " + driver.componentId());
                }
                driverNets.computeIfAbsent(endpointKey(driver), ignored -> new ArrayList<>())
                        .add(net);
            }
            for (final var sink : net.sinks()) {
                final var component = byComponentId.get(sink.componentId());
                if (component == null) {
                    throw new IllegalArgumentException("net " + net.id()
                            + " sinks into unknown component: " + sink.componentId());
                }
                if (component.inputName(sink.portId()) == null) {
                    throw new IllegalArgumentException("net " + net.id()
                            + " sinks into unknown input port " + sink.portId()
                            + " of component " + sink.componentId());
                }
                final var previous = sinkNets.putIfAbsent(endpointKey(sink), net.id());
                if (previous != null) {
                    throw new IllegalArgumentException("input port " + endpointKey(sink)
                            + " is connected to both net " + previous + " and net " + net.id());
                }
            }
        }

        final var frozenDriverNets = new LinkedHashMap<String, List<Net>>();
        for (final var entry : driverNets.entrySet()) {
            frozenDriverNets.put(entry.getKey(), List.copyOf(entry.getValue()));
        }

        final var checkedOptions = Objects.requireNonNull(options,
                "options must not be null");
        final var optionsError = SimulationOptions.validate(checkedOptions);
        if (optionsError != null) {
            throw new IllegalArgumentException(
                    "invalid simulation options: " + optionsError);
        }
        this.options = checkedOptions;
        this.nets = List.copyOf(netList);
        this.netsById = Collections.unmodifiableMap(byNetId);
        this.componentsById = Collections.unmodifiableMap(byComponentId);
        this.sinkNetByEndpoint = Collections.unmodifiableMap(sinkNets);
        this.driverNetsByEndpoint = Collections.unmodifiableMap(frozenDriverNets);
    }

    /** Effective simulation options used by this simulator. */
    public SimulationOptions.Config options() {
        return options;
    }

    /**
     * Runs the circuit until the event queue drains or the configured simulation limit
     * ({@link SimulationOptions.Config#simulationLimit()}) batches have been processed,
     * whichever comes first. Undefined input bits are transformed according to the configured
     * {@link SimulationOptions.UndefinedInputPolicy} before each component evaluation.
     */
    public Result simulate() {
        final var driverValues = new LinkedHashMap<String, Value>();
        for (final var component : componentsById.values()) {
            for (var portId = 0; portId < component.outputs().size(); portId++) {
                driverValues.put(endpointKey(component.id(), portId), Value.UNKNOWN);
            }
        }

        final var netValues = new LinkedHashMap<Integer, Value>();
        for (final var net : nets) {
            netValues.put(net.id(), Value.unknown(net.width()));
        }

        final var latestEvents = new HashMap<Integer, CircuitEvent>();
        final var pendingNets = new TreeSet<Integer>();
        final var queue = new EventQueue();
        var saturated = false;

        for (final var net : nets) {
            try {
                latestEvents.put(net.id(),
                        queue.offer(net.id(), netValues.get(net.id()), EventQueue.MIN_DELAY));
                pendingNets.add(net.id());
            } catch (IllegalStateException capacity) {
                pendingNets.add(net.id());
                saturated = true;
                break;
            }
        }

        final int limit = options.simulationLimit();
        var iterations = 0;
        while (!saturated && !queue.isEmpty() && iterations < limit) {
            final var batch = queue.drainBatch();
            iterations++;

            final var touched = new LinkedHashSet<Integer>();
            for (final var event : batch) {
                if (latestEvents.get(event.netId()) != event) {
                    continue;
                }
                latestEvents.remove(event.netId());
                pendingNets.remove(event.netId());
                netValues.put(event.netId(), event.value());
                touched.add(event.netId());
            }
            if (touched.isEmpty()) {
                continue;
            }

            final var affected = new LinkedHashSet<String>();
            if (iterations == 1) {
                affected.addAll(componentsById.keySet());
            }
            for (final var netId : touched) {
                final var net = netsById.get(netId);
                if (net == null) {
                    continue;
                }
                for (final var sink : net.sinks()) {
                    affected.add(sink.componentId());
                }
            }

            final var changedEndpoints = new LinkedHashSet<String>();
            for (final var componentId : affected) {
                final var component = componentsById.get(componentId);
                final var inputs = new LinkedHashMap<String, Value>();
                for (var portId = 0; portId < component.inputs().size(); portId++) {
                    final var netId = sinkNetByEndpoint.get(endpointKey(componentId, portId));
                    final var value = netId == null ? null : netValues.get(netId);
                    inputs.put(component.inputs().get(portId),
                            SimulationOptions.applyUndefinedPolicy(
                                    value == null ? Value.UNKNOWN : value,
                                    options.undefinedPolicy()));
                }

                final var outputs = Objects.requireNonNull(
                        component.evaluate(Collections.unmodifiableMap(inputs)),
                        "component " + componentId + " returned null outputs");
                for (var portId = 0; portId < component.outputs().size(); portId++) {
                    final var value = outputs.get(component.outputs().get(portId));
                    if (value == null) {
                        continue;
                    }
                    final var endpoint = endpointKey(componentId, portId);
                    if (value.equals(driverValues.get(endpoint))) {
                        continue;
                    }
                    driverValues.put(endpoint, value);
                    changedEndpoints.add(endpoint);
                }
            }

            final var touchedNets = new LinkedHashSet<Integer>();
            for (final var endpoint : changedEndpoints) {
                final var drivenNets = driverNetsByEndpoint.get(endpoint);
                if (drivenNets == null) {
                    continue;
                }
                for (final var net : drivenNets) {
                    touchedNets.add(net.id());
                }
            }

            for (final var netId : touchedNets) {
                final var net = netsById.get(netId);
                if (net == null) {
                    continue;
                }
                final var resolved = net.resolve(driverValues);
                final var lastEvent = latestEvents.get(netId);
                final var expected = lastEvent != null
                        ? lastEvent.value()
                        : netValues.get(netId);
                if (resolved.equals(expected)) {
                    continue;
                }
                try {
                    latestEvents.put(netId,
                            queue.offer(netId, resolved, EventQueue.MIN_DELAY));
                    pendingNets.add(netId);
                } catch (IllegalStateException capacity) {
                    pendingNets.add(netId);
                    saturated = true;
                    break;
                }
            }
        }

        final boolean limitExceeded = saturated
                || (iterations >= limit && !queue.isEmpty());
        return new Result(netValues, new ArrayList<>(pendingNets), iterations,
                limitExceeded);
    }

    private static String endpointKey(Net.Endpoint endpoint) {
        return endpointKey(endpoint.componentId(), endpoint.portId());
    }

    private static String endpointKey(String componentId, int portId) {
        return componentId + ":" + portId;
    }
}
