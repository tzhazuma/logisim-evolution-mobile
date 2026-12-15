package com.logisim.evolution.mobile.core;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;

/**
 * Bounded chronological record of signal value changes for the
 * chronogram (waveform) view.
 *
 * <p>Times must be recorded in non-decreasing order. When a net is recorded
 * again at a time that already holds a sample for that net, the earlier value
 * is replaced by the newest one. At most {@link #MAX_SAMPLES} samples are
 * retained; the oldest samples are dropped first.
 *
 * <p>{@link Value} instances are immutable and shared between samples.
 *
 * <p>Storage is a fixed-capacity ring buffer for global time order plus a
 * per-net deque index, so recording, oldest-sample eviction and per-net
 * history extraction are O(1) amortized.
 */
public final class SignalTrace {

    public static final int MAX_SAMPLES = 10_000;

    /** A single value change of {@code netId} at {@code time}. */
    public record Sample(long time, int netId, Value value) {
        public Sample {
            if (value == null) {
                throw new IllegalArgumentException("value must not be null");
            }
        }
    }

    /** Inclusive range of recorded times. */
    public record TimeRange(long start, long end) {
    }

    private final Sample[] ring = new Sample[MAX_SAMPLES];
    private final TreeMap<Integer, ArrayDeque<Sample>> byNet = new TreeMap<>();
    private int head;
    private int size;

    /**
     * Records {@code value} for {@code netId} at {@code time}.
     *
     * <p>A sample already recorded for the same net at the same time is
     * overwritten, so the last value wins.
     *
     * @throws IllegalArgumentException if {@code value} is {@code null} or
     *         {@code time} is earlier than the latest recorded time
     */
    public void record(long time, int netId, Value value) {
        if (value == null) {
            throw new IllegalArgumentException("value must not be null");
        }
        if (size > 0) {
            final long lastTime = ring[(head + size - 1) % MAX_SAMPLES].time();
            if (time < lastTime) {
                throw new IllegalArgumentException(
                        "time must be non-decreasing: " + time + " < " + lastTime);
            }
            if (time == lastTime) {
                final Sample replacement = new Sample(time, netId, value);
                for (int offset = 0; offset < size; offset++) {
                    final int index = Math.floorMod(head + size - 1 - offset, MAX_SAMPLES);
                    final Sample sample = ring[index];
                    if (sample.time() != time) {
                        break;
                    }
                    if (sample.netId() == netId) {
                        ring[index] = replacement;
                        final ArrayDeque<Sample> history = byNet.get(netId);
                        if (history != null && !history.isEmpty()) {
                            history.removeLast();
                            history.addLast(replacement);
                        }
                        return;
                    }
                }
            }
        }
        final Sample sample = new Sample(time, netId, value);
        if (size == MAX_SAMPLES) {
            final Sample dropped = ring[head];
            ring[head] = sample;
            head = (head + 1) % MAX_SAMPLES;
            removeFromNet(dropped);
        } else {
            ring[(head + size) % MAX_SAMPLES] = sample;
            size++;
        }
        byNet.computeIfAbsent(netId, key -> new ArrayDeque<>()).addLast(sample);
    }

    private void removeFromNet(Sample sample) {
        final ArrayDeque<Sample> history = byNet.get(sample.netId());
        if (history == null) {
            return;
        }
        if (!history.isEmpty() && history.peekFirst() == sample) {
            history.removeFirst();
        } else {
            history.remove(sample);
        }
        if (history.isEmpty()) {
            byNet.remove(sample.netId());
        }
    }

    /** Net identifiers that currently have at least one sample, ascending. */
    public Set<Integer> netIds() {
        return Collections.unmodifiableSet(new TreeSet<>(byNet.keySet()));
    }

    /** Immutable history of {@code netId} in time order. */
    public List<Sample> history(int netId) {
        final ArrayDeque<Sample> history = byNet.get(netId);
        if (history == null || history.isEmpty()) {
            return Collections.unmodifiableList(new ArrayList<>(0));
        }
        return Collections.unmodifiableList(new ArrayList<>(history));
    }

    /** Time range covered by the retained samples, or {@code null} when empty. */
    public TimeRange timeRange() {
        if (size == 0) {
            return null;
        }
        return new TimeRange(
                ring[head].time(),
                ring[(head + size - 1) % MAX_SAMPLES].time());
    }

    /**
     * CSV with a {@code time,netId,value} header followed by one line per
     * sample in time order. Values are rendered with
     * {@link Value#toBinaryString()}.
     */
    public String toCsv() {
        final var result = new StringBuilder();
        result.append("time,netId,value");
        for (int i = 0; i < size; i++) {
            final Sample sample = ring[(head + i) % MAX_SAMPLES];
            result.append('\n')
                    .append(sample.time()).append(',')
                    .append(sample.netId()).append(',')
                    .append(sample.value().toBinaryString());
        }
        return result.toString();
    }

    /** Drops every recorded sample. */
    public void clear() {
        if (size > 0) {
            for (int i = 0; i < size; i++) {
                ring[(head + i) % MAX_SAMPLES] = null;
            }
        }
        head = 0;
        size = 0;
        byNet.clear();
    }

    /** Number of retained samples. */
    public int size() {
        return size;
    }

    public boolean isEmpty() {
        return size == 0;
    }
}
