package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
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
 * with a one-tick delay. Source components (components with no input ports) are evaluated once
 * before the first batch so that stateful sinks observe source values instead of initial unknown
 * nets on their first evaluation. Each batch commits the delivered net values, evaluates the sink
 * components of every touched net (all components in the first batch), and schedules changed
 * outputs onto their driver nets one tick later. A net with several drivers is resolved through
 * {@link Net#resolve(Map)}, which also normalizes width mismatches.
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

    private final Net[] nets;
    private final int[] netIds;
    private final Map<Integer, Integer> netIndexById;
    private final SimulationOptions.Config options;

    private final String[] componentIds;
    private final ComponentNode[] components;
    private final String[][] inputNames;
    private final String[][] outputNames;
    private final int[][] inputNetIndices;
    private final int[][] drivenNetsByFlat;
    private final String[] outputKeys;
    private final int[] outputOffset;
    private final int totalOutputs;
    private final int[][] netSinkComponents;
    private final int[] sourceOrder;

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

        final var checkedOptions = Objects.requireNonNull(options,
                "options must not be null");
        final var optionsError = SimulationOptions.validate(checkedOptions);
        if (optionsError != null) {
            throw new IllegalArgumentException(
                    "invalid simulation options: " + optionsError);
        }
        this.options = checkedOptions;

        final int netCount = netList.size();
        this.nets = netList.toArray(new Net[0]);
        this.netIds = new int[netCount];
        final var netIndex = new HashMap<Integer, Integer>(netCount * 2);
        for (int i = 0; i < netCount; i++) {
            final var net = this.nets[i];
            this.netIds[i] = net.id();
            netIndex.put(net.id(), i);
        }
        this.netIndexById = netIndex;

        final int compCount = byComponentId.size();
        this.componentIds = new String[compCount];
        this.components = new ComponentNode[compCount];
        this.inputNames = new String[compCount][];
        this.outputNames = new String[compCount][];
        this.inputNetIndices = new int[compCount][];
        this.outputOffset = new int[compCount];
        final var componentIndexById = new HashMap<String, Integer>(compCount * 2);
        int compIdx = 0;
        for (final var entry : byComponentId.entrySet()) {
            final var component = entry.getValue();
            this.componentIds[compIdx] = entry.getKey();
            componentIndexById.put(entry.getKey(), compIdx);
            this.components[compIdx] = component;
            final var inNames = component.inputs();
            final var inNameArray = new String[inNames.size()];
            final int[] inNets = new int[inNames.size()];
            for (int p = 0; p < inNames.size(); p++) {
                inNameArray[p] = inNames.get(p);
                final var netId = sinkNets.get(endpointKey(entry.getKey(), p));
                inNets[p] = netId == null ? -1 : netIndex.get(netId);
            }
            this.inputNames[compIdx] = inNameArray;
            this.inputNetIndices[compIdx] = inNets;
            final var outNames = component.outputs();
            final var outNameArray = new String[outNames.size()];
            for (int p = 0; p < outNames.size(); p++) {
                outNameArray[p] = outNames.get(p);
            }
            this.outputNames[compIdx] = outNameArray;
            compIdx++;
        }

        int flat = 0;
        for (int c = 0; c < compCount; c++) {
            this.outputOffset[c] = flat;
            flat += this.outputNames[c].length;
        }
        this.totalOutputs = flat;
        this.drivenNetsByFlat = new int[totalOutputs][];
        this.outputKeys = new String[totalOutputs];
        for (int c = 0; c < compCount; c++) {
            final int base = this.outputOffset[c];
            for (int p = 0; p < this.outputNames[c].length; p++) {
                final String key = endpointKey(this.componentIds[c], p);
                final int flatIdx = base + p;
                this.outputKeys[flatIdx] = key;
                final var driven = driverNets.get(key);
                if (driven == null || driven.isEmpty()) {
                    this.drivenNetsByFlat[flatIdx] = EMPTY_INTS;
                } else {
                    final int[] indices = new int[driven.size()];
                    for (int i = 0; i < driven.size(); i++) {
                        indices[i] = netIndex.get(driven.get(i).id());
                    }
                    this.drivenNetsByFlat[flatIdx] = indices;
                }
            }
        }

        this.netSinkComponents = new int[netCount][];
        final boolean[] seenComp = new boolean[compCount];
        final var sinkBuffer = new ArrayList<Integer>();
        for (int n = 0; n < netCount; n++) {
            sinkBuffer.clear();
            for (final var sink : this.nets[n].sinks()) {
                final Integer c = componentIndexById.get(sink.componentId());
                if (c != null && !seenComp[c]) {
                    seenComp[c] = true;
                    sinkBuffer.add(c);
                }
            }
            final int[] comps = new int[sinkBuffer.size()];
            for (int i = 0; i < comps.length; i++) {
                comps[i] = sinkBuffer.get(i);
                seenComp[comps[i]] = false;
            }
            this.netSinkComponents[n] = comps;
        }

        final var sources = new ArrayList<Integer>();
        for (int c = 0; c < compCount; c++) {
            if (this.inputNames[c].length == 0) {
                sources.add(c);
            }
        }
        sources.sort((left, right) -> this.componentIds[left]
                .compareTo(this.componentIds[right]));
        this.sourceOrder = new int[sources.size()];
        for (int i = 0; i < sourceOrder.length; i++) {
            this.sourceOrder[i] = sources.get(i);
        }
    }

    private static final int[] EMPTY_INTS = new int[0];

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
        final int netCount = nets.length;
        final int compCount = components.length;
        final var netValues = new Value[netCount];
        for (int i = 0; i < netCount; i++) {
            netValues[i] = Value.unknown(nets[i].width());
        }

        final var drivenState = new Value[totalOutputs];
        final var driverValues = new HashMap<String, Value>(totalOutputs * 2 + 1);
        for (int flat = 0; flat < totalOutputs; flat++) {
            drivenState[flat] = Value.UNKNOWN;
            driverValues.put(outputKeys[flat], Value.UNKNOWN);
        }

        final var latestEvents = new CircuitEvent[netCount];
        final var pending = new boolean[netCount];
        final var queue = new EventQueue();
        boolean saturated = false;

        for (int i = 0; i < netCount; i++) {
            try {
                latestEvents[i] = queue.offer(netIds[i], netValues[i], EventQueue.MIN_DELAY);
                pending[i] = true;
            } catch (IllegalStateException capacity) {
                pending[i] = true;
                saturated = true;
                break;
            }
        }

        final var changedOuts = new int[totalOutputs];
        final var touchedNets = new int[netCount];
        final var touchedNetStamp = new int[netCount];
        final var batchTouched = new int[netCount];
        final var batchTouchedStamp = new int[netCount];
        final var affected = new int[compCount];
        final var compStamp = new int[compCount];
        final var undefinedPolicy = options.undefinedPolicy();
        int token = 0;

        // Sources have no input ports; apply their outputs before the first batch so that
        // stateful sinks and feedback nets resolve from driven source values, matching ArkTS.
        if (!saturated && sourceOrder.length > 0) {
            int changedCount = 0;
            for (final int c : sourceOrder) {
                changedCount = evaluateComponent(c, netValues, drivenState, driverValues,
                        changedOuts, changedCount, undefinedPolicy);
            }
            if (changedCount > 0) {
                token++;
                saturated = scheduleChanged(changedCount, changedOuts, drivenNetsByFlat,
                        touchedNets, touchedNetStamp, token, driverValues, netValues,
                        latestEvents, pending, queue);
            }
        }

        final int limit = options.simulationLimit();
        var iterations = 0;
        while (!saturated && !queue.isEmpty() && iterations < limit) {
            final var batch = queue.drainBatch();
            iterations++;
            token++;

            int touchedCount = 0;
            for (final var event : batch) {
                final Integer netIdx = netIndexById.get(event.netId());
                if (netIdx == null || latestEvents[netIdx] != event) {
                    continue;
                }
                final int idx = netIdx;
                latestEvents[idx] = null;
                pending[idx] = false;
                netValues[idx] = event.value();
                if (batchTouchedStamp[idx] != token) {
                    batchTouchedStamp[idx] = token;
                    batchTouched[touchedCount++] = idx;
                }
            }
            if (touchedCount == 0) {
                continue;
            }

            int affectedCount = 0;
            if (iterations == 1) {
                for (int c = 0; c < compCount; c++) {
                    compStamp[c] = token;
                    affected[affectedCount++] = c;
                }
            }
            for (int i = 0; i < touchedCount; i++) {
                for (final int c : netSinkComponents[batchTouched[i]]) {
                    if (compStamp[c] != token) {
                        compStamp[c] = token;
                        affected[affectedCount++] = c;
                    }
                }
            }

            int changedCount = 0;
            for (int i = 0; i < affectedCount; i++) {
                changedCount = evaluateComponent(affected[i], netValues, drivenState,
                        driverValues, changedOuts, changedCount, undefinedPolicy);
            }
            if (changedCount == 0) {
                continue;
            }
            saturated = scheduleChanged(changedCount, changedOuts, drivenNetsByFlat,
                    touchedNets, touchedNetStamp, token, driverValues, netValues,
                    latestEvents, pending, queue);
        }

        final boolean limitExceeded = saturated
                || (iterations >= limit && !queue.isEmpty());
        final var finalValues = new LinkedHashMap<Integer, Value>(netCount * 2 + 1);
        final var oscillating = new ArrayList<Integer>();
        for (int i = 0; i < netCount; i++) {
            finalValues.put(netIds[i], netValues[i]);
            if (pending[i]) {
                oscillating.add(netIds[i]);
            }
        }
        return new Result(finalValues, oscillating, iterations, limitExceeded);
    }

    private int evaluateComponent(int componentIndex, Value[] netValues,
            Value[] drivenState, Map<String, Value> driverValues, int[] changedOuts,
            int changedCount, SimulationOptions.UndefinedInputPolicy undefinedPolicy) {
        final String[] inNames = inputNames[componentIndex];
        final int[] inNets = inputNetIndices[componentIndex];
        final var inputs = new LinkedHashMap<String, Value>(
                inNames.length == 0 ? 1 : inNames.length * 2);
        for (int p = 0; p < inNames.length; p++) {
            final int netIdx = inNets[p];
            final Value raw = netIdx < 0 ? Value.UNKNOWN : netValues[netIdx];
            inputs.put(inNames[p],
                    SimulationOptions.applyUndefinedPolicy(raw, undefinedPolicy));
        }
        final ComponentNode component = components[componentIndex];
        final var outputs = Objects.requireNonNull(
                component.evaluate(Collections.unmodifiableMap(inputs)),
                "component " + componentIds[componentIndex] + " returned null outputs");
        final String[] outNames = outputNames[componentIndex];
        final int base = outputOffset[componentIndex];
        for (int p = 0; p < outNames.length; p++) {
            final Value value = outputs.get(outNames[p]);
            if (value == null) {
                continue;
            }
            final int flat = base + p;
            if (value.equals(drivenState[flat])) {
                continue;
            }
            drivenState[flat] = value;
            driverValues.put(outputKeys[flat], value);
            changedOuts[changedCount++] = flat;
        }
        return changedCount;
    }

    private boolean scheduleChanged(int changedCount, int[] changedOuts,
            int[][] drivenNetsByFlat, int[] touchedNets, int[] touchedNetStamp, int token,
            Map<String, Value> driverValues, Value[] netValues,
            CircuitEvent[] latestEvents, boolean[] pending, EventQueue queue) {
        int touchedCount = 0;
        for (int i = 0; i < changedCount; i++) {
            for (final int ni : drivenNetsByFlat[changedOuts[i]]) {
                if (touchedNetStamp[ni] != token) {
                    touchedNetStamp[ni] = token;
                    touchedNets[touchedCount++] = ni;
                }
            }
        }
        for (int i = 0; i < touchedCount; i++) {
            final int ni = touchedNets[i];
            final var net = nets[ni];
            final var resolved = net.resolve(driverValues);
            final var lastEvent = latestEvents[ni];
            final var expected = lastEvent != null ? lastEvent.value() : netValues[ni];
            if (resolved.equals(expected)) {
                continue;
            }
            try {
                latestEvents[ni] = queue.offer(net.id(), resolved, EventQueue.MIN_DELAY);
                pending[ni] = true;
            } catch (IllegalStateException capacity) {
                pending[ni] = true;
                return true;
            }
        }
        return false;
    }

    private static String endpointKey(Net.Endpoint endpoint) {
        return endpointKey(endpoint.componentId(), endpoint.portId());
    }

    private static String endpointKey(String componentId, int portId) {
        return componentId + ":" + portId;
    }
}
