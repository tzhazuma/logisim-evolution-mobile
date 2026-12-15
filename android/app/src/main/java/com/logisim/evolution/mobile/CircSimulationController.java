package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.CircSimulationMapper;
import com.logisim.evolution.mobile.core.TimedSimulation;
import com.logisim.evolution.mobile.core.WiringStateComponents;

import java.util.Locale;
import java.util.Objects;

/**
 * Android-independent controller for a {@link TimedSimulation} session.
 *
 * <p>Uses {@link TimedSimulation#advanceTime(long, long)}, {@link TimedSimulation#resetTime()}
 * and {@link TimedSimulation#simulate()} for every state change. Auto-running repeats one
 * simulation tick per scheduled period; the period is derived from the selected speed.
 */
public final class CircSimulationController {

    public interface Scheduler {
        void schedule(Runnable task, long delayMillis);

        void cancel(Runnable task);
    }

    public interface Listener {
        void onAutoTick(TimedSimulation.Snapshot snapshot);

        void onSimulationError(RuntimeException error);
    }

    /** Tick period at 1x speed, in wall-clock milliseconds. */
    public static final long BASE_TICK_INTERVAL_MILLIS = 200L;
    private static final double[] SPEEDS = {0.5, 1.0, 2.0, 4.0};
    private static final int DEFAULT_SPEED_INDEX = 1;

    private final Scheduler scheduler;
    private Listener listener;
    private CircSimulationMapper.MappingResult mapping;
    private TimedSimulation simulation;
    private int speedIndex = DEFAULT_SPEED_INDEX;
    private boolean running;

    private final Runnable tickTask = this::onTick;

    public CircSimulationController(Scheduler scheduler) {
        this.scheduler = Objects.requireNonNull(scheduler, "scheduler");
    }

    public void setListener(Listener listener) {
        this.listener = listener;
    }

    /** Stops any old session and attaches a new circuit mapping and simulation. */
    public void attach(CircSimulationMapper.MappingResult mapping, TimedSimulation simulation) {
        stop();
        this.mapping = Objects.requireNonNull(mapping, "mapping");
        this.simulation = Objects.requireNonNull(simulation, "simulation");
    }

    /** Stops the session and releases the simulation reference. */
    public void detach() {
        stop();
        mapping = null;
        simulation = null;
    }

    public boolean hasSimulation() {
        return simulation != null;
    }

    public boolean isRunning() {
        return running;
    }

    public double speed() {
        return SPEEDS[speedIndex];
    }

    /** Returns a compact speed label such as {@code 0.5x}, {@code 1x} or {@code 4x}. */
    public String speedLabel() {
        final double value = speed();
        final String number = value == Math.rint(value)
                ? String.format(Locale.US, "%.0f", value)
                : String.format(Locale.US, "%.1f", value);
        return number + "x";
    }

    /** Delay between auto-run ticks at the current speed. */
    public long tickIntervalMillis() {
        return Math.max(1L, Math.round(BASE_TICK_INTERVAL_MILLIS / speed()));
    }

    /** Cycles 0.5x -> 1x -> 2x -> 4x and returns the new label. */
    public String cycleSpeed() {
        speedIndex = (speedIndex + 1) % SPEEDS.length;
        if (running) {
            scheduler.cancel(tickTask);
            scheduleNext();
        }
        return speedLabel();
    }

    public void start() {
        if (simulation == null || running) {
            return;
        }
        running = true;
        scheduleNext();
    }

    public void pause() {
        stop();
    }

    public void stop() {
        running = false;
        scheduler.cancel(tickTask);
    }

    public TimedSimulation.Snapshot stepTick() {
        final TimedSimulation active = requireSimulation();
        return active.advanceTime(1, 1);
    }

    /**
     * Advances to the earliest clock edge across all mapped clocks. With no clock present this
     * behaves like a single tick.
     */
    public TimedSimulation.Snapshot stepHalfCycle() {
        final TimedSimulation active = requireSimulation();
        final long delta = ticksToNextClockEdge(active.ticks());
        return active.advanceTime(delta, delta);
    }

    public TimedSimulation.Snapshot resetTime() {
        stop();
        return requireSimulation().resetTime();
    }

    public TimedSimulation.Snapshot simulateNow() {
        return requireSimulation().simulate();
    }

    /** Ticks from {@code currentTick} until the next clock edge; at least 1. */
    long ticksToNextClockEdge(long currentTick) {
        if (mapping == null) {
            return 1;
        }
        long best = Long.MAX_VALUE;
        for (String id : mapping.clockIds()) {
            final WiringStateComponents.ClockState state = mapping.clockState(id);
            if (state == null) {
                continue;
            }
            final long cycle = state.cycle();
            final long position = Math.floorMod(
                    currentTick + Math.floorMod(state.phaseOffset(), cycle), cycle);
            final long delta = position < state.lowDuration()
                    ? state.lowDuration() - position
                    : cycle - position;
            if (delta > 0 && delta < best) {
                best = delta;
            }
        }
        return best == Long.MAX_VALUE ? 1 : best;
    }

    private TimedSimulation requireSimulation() {
        if (simulation == null) {
            throw new IllegalStateException("no simulation attached");
        }
        return simulation;
    }

    private void scheduleNext() {
        if (running) {
            scheduler.schedule(tickTask, tickIntervalMillis());
        }
    }

    private void onTick() {
        if (!running || simulation == null) {
            return;
        }
        final TimedSimulation.Snapshot snapshot;
        try {
            snapshot = simulation.advanceTime(1, 1);
        } catch (RuntimeException error) {
            running = false;
            if (listener != null) {
                listener.onSimulationError(error);
            }
            return;
        }
        if (listener != null) {
            listener.onAutoTick(snapshot);
        }
        if (running) {
            scheduleNext();
        }
    }
}
