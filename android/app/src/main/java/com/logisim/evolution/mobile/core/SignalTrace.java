package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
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

    private final List<Sample> samples = new ArrayList<>();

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
        if (!samples.isEmpty()) {
            final var lastTime = samples.get(samples.size() - 1).time();
            if (time < lastTime) {
                throw new IllegalArgumentException(
                        "time must be non-decreasing: " + time + " < " + lastTime);
            }
            for (var i = samples.size() - 1; i >= 0; i--) {
                final var sample = samples.get(i);
                if (sample.time() != time) {
                    break;
                }
                if (sample.netId() == netId) {
                    samples.set(i, new Sample(time, netId, value));
                    return;
                }
            }
        }
        samples.add(new Sample(time, netId, value));
        while (samples.size() > MAX_SAMPLES) {
            samples.remove(0);
        }
    }

    /** Net identifiers that currently have at least one sample, ascending. */
    public Set<Integer> netIds() {
        final var result = new TreeSet<Integer>();
        for (final var sample : samples) {
            result.add(sample.netId());
        }
        return Collections.unmodifiableSet(result);
    }

    /** Immutable history of {@code netId} in time order. */
    public List<Sample> history(int netId) {
        final var result = new ArrayList<Sample>();
        for (final var sample : samples) {
            if (sample.netId() == netId) {
                result.add(sample);
            }
        }
        return Collections.unmodifiableList(result);
    }

    /** Time range covered by the retained samples, or {@code null} when empty. */
    public TimeRange timeRange() {
        if (samples.isEmpty()) {
            return null;
        }
        return new TimeRange(
                samples.get(0).time(),
                samples.get(samples.size() - 1).time());
    }

    /**
     * CSV with a {@code time,netId,value} header followed by one line per
     * sample in time order. Values are rendered with
     * {@link Value#toBinaryString()}.
     */
    public String toCsv() {
        final var result = new StringBuilder();
        result.append("time,netId,value");
        for (final var sample : samples) {
            result.append('\n')
                    .append(sample.time()).append(',')
                    .append(sample.netId()).append(',')
                    .append(sample.value().toBinaryString());
        }
        return result.toString();
    }

    /** Drops every recorded sample. */
    public void clear() {
        samples.clear();
    }

    /** Number of retained samples. */
    public int size() {
        return samples.size();
    }

    public boolean isEmpty() {
        return samples.isEmpty();
    }
}
