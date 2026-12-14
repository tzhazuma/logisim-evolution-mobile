package com.logisim.evolution.mobile.core;

import java.util.HashSet;
import java.util.Objects;
import java.util.Set;

/**
 * Single-bit clock source driven by {@link EventQueue}.
 *
 * <p>The generator keeps the current clock value, the number of half cycles already emitted and a
 * {@code halfPeriod} expressed in simulation ticks. Calling {@link #start(EventQueue, int)}
 * publishes the current value for the given net and arms the next toggle; when that event is
 * drained, {@link #tick(EventQueue, int)} flips the value and schedules the following half cycle.
 *
 * <p>At most one event per net is pending at any time, so repeated {@code start} calls for the
 * same net never accumulate duplicate events. {@link EventQueue} clamps delays below
 * {@link EventQueue#MIN_DELAY}, which {@code halfPeriod >= 1} already satisfies.
 */
public final class ClockGenerator {

    /** Smallest permitted half period in simulation ticks. */
    public static final long MIN_HALF_PERIOD = 1L;

    private final long halfPeriod;
    private final Set<Integer> pendingNets = new HashSet<>();

    private boolean enabled;
    private Value value;
    private long halfCycle;

    /** Creates a disabled generator with a half period of one tick and a rising initial value. */
    public ClockGenerator() {
        this(MIN_HALF_PERIOD);
    }

    /**
     * Creates a disabled generator.
     *
     * @param halfPeriod ticks between two consecutive toggles; must be at least
     *     {@link #MIN_HALF_PERIOD}
     * @throws IllegalArgumentException if {@code halfPeriod} is not positive
     */
    public ClockGenerator(long halfPeriod) {
        if (halfPeriod < MIN_HALF_PERIOD) {
            throw new IllegalArgumentException(
                    "halfPeriod must be at least " + MIN_HALF_PERIOD + ": " + halfPeriod);
        }
        this.halfPeriod = halfPeriod;
        this.value = Value.FALSE;
    }

    public long halfPeriod() {
        return halfPeriod;
    }

    public boolean isEnabled() {
        return enabled;
    }

    public Value value() {
        return value;
    }

    public long halfCycle() {
        return halfCycle;
    }

    /** Returns whether an event for {@code netId} is still waiting in the queue. */
    public boolean isPending(int netId) {
        return pendingNets.contains(netId);
    }

    /**
     * Enables the generator and schedules the current value for {@code netId}. The returned event
     * is the trigger for the next toggle; call {@link #tick(EventQueue, int)} when it is drained.
     * Does nothing when an event for that net is already pending.
     */
    public void start(EventQueue queue, int netId) {
        Objects.requireNonNull(queue, "queue must not be null");
        enabled = true;
        schedule(queue, netId);
    }

    /**
     * Handles a drained clock event: marks the net as no longer pending, flips the current value
     * and schedules the next half cycle while the generator remains enabled.
     */
    public void tick(EventQueue queue, int netId) {
        Objects.requireNonNull(queue, "queue must not be null");
        pendingNets.remove(netId);
        if (!enabled) {
            return;
        }
        value = value == Value.TRUE ? Value.FALSE : Value.TRUE;
        halfCycle++;
        schedule(queue, netId);
    }

    /** Stops emitting new half cycles; already queued events are left untouched. */
    public void stop() {
        enabled = false;
    }

    /**
     * Restores the initial state: disabled, value {@code FALSE}, zero half cycles and no pending
     * nets. Call after clearing the associated {@link EventQueue} so stale events are discarded.
     */
    public void reset() {
        enabled = false;
        value = Value.FALSE;
        halfCycle = 0;
        pendingNets.clear();
    }

    private void schedule(EventQueue queue, int netId) {
        if (pendingNets.contains(netId)) {
            return;
        }
        final var delay = Math.max(EventQueue.MIN_DELAY, halfPeriod);
        queue.offer(netId, value, delay);
        pendingNets.add(netId);
    }
}
