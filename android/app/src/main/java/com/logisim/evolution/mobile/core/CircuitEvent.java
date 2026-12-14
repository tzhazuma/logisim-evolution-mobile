package com.logisim.evolution.mobile.core;

import java.util.Objects;

/**
 * Immutable snapshot of a net value change at a simulation time.
 * Ordering is deterministic: time, then serial, then net id.
 */
public final class CircuitEvent implements Comparable<CircuitEvent> {

    private final long time;
    private final long serial;
    private final int netId;
    private final Value value;

    public CircuitEvent(long time, long serial, int netId, Value value) {
        if (netId < 0) {
            throw new IllegalArgumentException("netId must be non-negative: " + netId);
        }
        this.time = time;
        this.serial = serial;
        this.netId = netId;
        this.value = Objects.requireNonNull(value, "value must not be null");
    }

    public long time() {
        return time;
    }

    public long serial() {
        return serial;
    }

    public int netId() {
        return netId;
    }

    public Value value() {
        return value;
    }

    @Override
    public int compareTo(CircuitEvent other) {
        var result = Long.compare(time, other.time);
        if (result != 0) {
            return result;
        }
        result = Long.compare(serial, other.serial);
        if (result != 0) {
            return result;
        }
        return Integer.compare(netId, other.netId);
    }

    @Override
    public boolean equals(Object other) {
        return other instanceof CircuitEvent event
                && time == event.time
                && serial == event.serial
                && netId == event.netId
                && value.equals(event.value);
    }

    @Override
    public int hashCode() {
        return Objects.hash(time, serial, netId, value);
    }

    @Override
    public String toString() {
        return "CircuitEvent{time=" + time + ", serial=" + serial
                + ", netId=" + netId + ", value=" + value + "}";
    }
}
