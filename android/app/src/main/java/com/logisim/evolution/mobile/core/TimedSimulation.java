package com.logisim.evolution.mobile.core;

import java.util.Objects;

/** Deterministic time-domain session around a mapped circuit and its Simulator. */
public final class TimedSimulation {

    public record Snapshot(long ticks, long millis, Simulator.Result result) {
        public Snapshot {
            if (ticks < 0 || millis < 0) {
                throw new IllegalArgumentException("simulation time must be non-negative");
            }
            Objects.requireNonNull(result, "result");
        }
    }

    private final CircSimulationMapper.MappingResult mapping;
    private final SimulationOptions.Config options;
    private long ticks;
    private long millis;

    public TimedSimulation(CircSimulationMapper.MappingResult mapping) {
        this(mapping, SimulationOptions.defaults());
    }

    public TimedSimulation(CircSimulationMapper.MappingResult mapping,
            SimulationOptions.Config options) {
        this.mapping = Objects.requireNonNull(mapping, "mapping");
        this.options = Objects.requireNonNull(options, "options");
        final SimulationOptions.Error error = SimulationOptions.validate(options);
        if (error != null) {
            throw new IllegalArgumentException("invalid simulation options: " + error);
        }
    }

    public SimulationOptions.Config options() {
        return options;
    }

    public Snapshot simulate() {
        return new Snapshot(ticks, millis,
                new Simulator(mapping.nets(), mapping.components(), options).simulate());
    }

    /** Advances clock ticks and wall-clock milliseconds independently and propagates once. */
    public Snapshot advanceTime(long deltaTicks, long deltaMillis) {
        if (deltaTicks < 0 || deltaMillis < 0) {
            throw new IllegalArgumentException("time deltas must be non-negative");
        }
        return setTime(ticks + deltaTicks, millis + deltaMillis);
    }

    public Snapshot setTime(long absoluteTicks, long absoluteMillis) {
        if (absoluteTicks < 0 || absoluteMillis < 0) {
            throw new IllegalArgumentException("simulation time must be non-negative");
        }
        ticks = absoluteTicks;
        millis = absoluteMillis;
        for (var id : mapping.clockIds()) {
            final var state = mapping.clockState(id);
            if (state != null) {
                state.tick(ticks);
            }
        }
        for (var id : mapping.porIds()) {
            final var state = mapping.porState(id);
            if (state != null) {
                state.tick(millis);
            }
        }
        return simulate();
    }

    public Snapshot resetTime() {
        return setTime(0, 0);
    }

    /** Reads an output pin or probe by its circuit label. */
    public Value output(Snapshot snapshot, String label) {
        Objects.requireNonNull(snapshot, "snapshot");
        final var id = mapping.componentIdForLabel(label);
        if (id == null) {
            throw new IllegalArgumentException("no component with label: " + label);
        }
        return mapping.read(snapshot.result(), id);
    }

    public long ticks() {
        return ticks;
    }

    public long millis() {
        return millis;
    }
}
