package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Incremental four-state propagation over a {@link CircSimulationMapper.MappingResult} that keeps
 * stable net and driver values between steps.
 *
 * <p>{@link Simulator#simulate()} restarts every net at unknown on each call, which loses clock
 * edges for sequential circuits across test vector rows. This stepper instead seeds its nets from
 * a settled {@link Simulator.Result}, then re-evaluates components from the retained net values.
 * The evaluation order, multi-driver resolution through {@link Net#resolve(Map)} and oscillation
 * bound match {@link Simulator}.
 */
final class TestVectorSimulation {

    private final List<Net> nets;
    private final Map<Integer, Net> netsById;
    private final List<ComponentNode> components;
    private final Map<String, Integer> sinkNetByEndpoint = new LinkedHashMap<>();
    private final Map<String, List<Net>> driverNetsByEndpoint = new LinkedHashMap<>();
    private final Map<Integer, Value> netValues = new LinkedHashMap<>();
    private final Map<String, Value> driverValues = new LinkedHashMap<>();
    private long ticks;

    TestVectorSimulation(CircSimulationMapper.MappingResult mapping,
            Map<Integer, Value> seedNetValues) {
        Objects.requireNonNull(mapping, "mapping must not be null");
        this.nets = List.copyOf(mapping.nets());
        this.components = List.copyOf(mapping.components());
        final var byNetId = new LinkedHashMap<Integer, Net>();
        for (final var net : nets) {
            byNetId.put(net.id(), net);
            final var seeded = seedNetValues == null ? null : seedNetValues.get(net.id());
            netValues.put(net.id(), seeded == null ? Value.unknown(net.width()) : seeded);
        }
        this.netsById = Collections.unmodifiableMap(byNetId);
        final var byComponentId = new LinkedHashMap<String, ComponentNode>();
        for (final var component : components) {
            byComponentId.put(component.id(), component);
            for (var portId = 0; portId < component.outputs().size(); portId++) {
                driverValues.put(endpointKey(component.id(), portId), Value.UNKNOWN);
            }
        }
        for (final var net : nets) {
            for (final var driver : net.drivers()) {
                driverNetsByEndpoint
                        .computeIfAbsent(endpointKey(driver), ignored -> new ArrayList<>())
                        .add(net);
            }
            for (final var sink : net.sinks()) {
                sinkNetByEndpoint.putIfAbsent(endpointKey(sink), net.id());
            }
        }
    }

    long ticks() {
        return ticks;
    }

    /**
     * Advances simulation ticks to the next edge of any mapped clock and updates every clock
     * state synchronously, matching {@link TimedSimulation#setTime(long, long)}.
     *
     * @return true when at least one mapped clock exists and time advanced
     */
    boolean advanceToNextClockEdge(List<String> clockIds,
            CircSimulationMapper.MappingResult mapping) {
        if (clockIds.isEmpty()) {
            return false;
        }
        var best = Long.MAX_VALUE;
        for (final var id : clockIds) {
            final var state = mapping.clockState(id);
            if (state == null) {
                continue;
            }
            final var cycle = state.cycle();
            final var position = Math.floorMod(
                    ticks + Math.floorMod(state.phaseOffset(), cycle), cycle);
            final var delta = position < state.lowDuration()
                    ? state.lowDuration() - position
                    : cycle - position;
            if (delta > 0 && delta < best) {
                best = delta;
            }
        }
        ticks += best == Long.MAX_VALUE ? 1 : best;
        for (final var id : clockIds) {
            final var state = mapping.clockState(id);
            if (state != null) {
                state.tick(ticks);
            }
        }
        return true;
    }

    /** Settles the circuit from the retained net values and returns a {@link Simulator.Result}. */
    Simulator.Result propagate() {
        var iterations = 0;
        var pendingNets = new LinkedHashSet<Integer>();
        while (iterations < Simulator.MAX_BATCHES) {
            iterations++;
            final var driverUpdates = new LinkedHashMap<String, Value>();
            for (final var component : components) {
                final var inputs = new LinkedHashMap<String, Value>();
                for (var portId = 0; portId < component.inputs().size(); portId++) {
                    final var netId = sinkNetByEndpoint.get(
                            endpointKey(component.id(), portId));
                    final var value = netId == null ? null : netValues.get(netId);
                    inputs.put(component.inputs().get(portId),
                            value == null ? Value.UNKNOWN : value);
                }
                final var outputs = Objects.requireNonNull(
                        component.evaluate(Collections.unmodifiableMap(inputs)),
                        "component " + component.id() + " returned null outputs");
                for (var portId = 0; portId < component.outputs().size(); portId++) {
                    final var value = outputs.get(component.outputs().get(portId));
                    if (value == null) {
                        continue;
                    }
                    final var endpoint = endpointKey(component.id(), portId);
                    final var previous = driverValues.get(endpoint);
                    if (!value.equals(previous)) {
                        driverUpdates.put(endpoint, value);
                    }
                }
            }
            if (driverUpdates.isEmpty()) {
                pendingNets = new LinkedHashSet<>();
                break;
            }
            driverValues.putAll(driverUpdates);
            final var changedNets = new LinkedHashSet<Integer>();
            for (final var net : nets) {
                final var resolved = net.resolve(driverValues);
                final var previous = netValues.get(net.id());
                if (!resolved.equals(previous)) {
                    netValues.put(net.id(), resolved);
                    changedNets.add(net.id());
                }
            }
            pendingNets = changedNets;
            if (changedNets.isEmpty()) {
                break;
            }
        }
        final var oscillating = iterations >= Simulator.MAX_BATCHES && !pendingNets.isEmpty()
                ? new ArrayList<>(pendingNets) : List.<Integer>of();
        return new Simulator.Result(netValues, oscillating, iterations);
    }

    private static String endpointKey(String componentId, int portId) {
        return componentId + ":" + portId;
    }

    private static String endpointKey(Net.Endpoint endpoint) {
        return endpointKey(endpoint.componentId(), endpoint.portId());
    }
}
