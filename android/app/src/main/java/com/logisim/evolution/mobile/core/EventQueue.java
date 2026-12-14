package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.PriorityQueue;

/**
 * Deterministic time-ordered queue of {@link CircuitEvent}s.
 *
 * <p>Events are scheduled relative to the queue's current simulation time. A serial number is
 * assigned in offer order so that events scheduled for the same time are replayed in a stable
 * sequence, regardless of priority-queue internals.
 */
public final class EventQueue {

    public static final int DEFAULT_MAX_EVENTS = 10000;

    /** Minimum scheduled delay in simulation ticks; zero or negative delays are clamped to it. */
    public static final long MIN_DELAY = 1L;

    private final PriorityQueue<CircuitEvent> events = new PriorityQueue<>();
    private final int maxEvents;

    private long time;
    private long serial;

    public EventQueue() {
        this(DEFAULT_MAX_EVENTS);
    }

    public EventQueue(int maxEvents) {
        if (maxEvents < 1) {
            throw new IllegalArgumentException("maxEvents must be positive: " + maxEvents);
        }
        this.maxEvents = maxEvents;
    }

    /**
     * Schedules a net value change {@code delay} ticks after the current time and returns the
     * resulting event. Non-positive delays are treated as {@link #MIN_DELAY}.
     *
     * @throws IllegalStateException if the queue already holds the maximum number of events, or
     *     if the scheduled time would overflow
     */
    public CircuitEvent offer(int netId, Value value, long delay) {
        if (events.size() >= maxEvents) {
            throw new IllegalStateException(
                    "event queue capacity exceeded (max " + maxEvents + "); possible oscillation");
        }
        final var scheduledDelay = Math.max(MIN_DELAY, delay);
        final long eventTime;
        try {
            eventTime = Math.addExact(time, scheduledDelay);
        } catch (ArithmeticException overflow) {
            throw new IllegalStateException(
                    "event time overflow at time " + time + " with delay " + scheduledDelay,
                    overflow);
        }
        final var event = new CircuitEvent(eventTime, serial++, netId, value);
        events.offer(event);
        return event;
    }

    /**
     * Returns the time of the earliest pending event, or the current time when the queue is empty.
     */
    public long peekTime() {
        final var head = events.peek();
        return head == null ? time : head.time();
    }

    /**
     * Removes and returns every event sharing the earliest pending time, in deterministic order,
     * and advances the queue's current time to that instant. Returns an empty list when idle.
     */
    public List<CircuitEvent> drainBatch() {
        final var head = events.peek();
        if (head == null) {
            return List.of();
        }
        final var batchTime = head.time();
        time = batchTime;
        final var batch = new ArrayList<CircuitEvent>();
        while (!events.isEmpty() && events.peek().time() == batchTime) {
            batch.add(events.poll());
        }
        return batch;
    }

    public boolean isEmpty() {
        return events.isEmpty();
    }

    public int size() {
        return events.size();
    }

    public void clear() {
        events.clear();
    }

    public long time() {
        return time;
    }

    public int maxEvents() {
        return maxEvents;
    }
}
