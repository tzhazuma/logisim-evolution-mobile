package com.logisim.evolution.mobile.core;

import java.util.Collection;
import java.util.Objects;

/**
 * Collection options for the chronogram, mirroring upstream
 * {@code gui/log/OptionsPanel} and {@code gui/log/Model}.
 *
 * <p>Upstream models durations in nanoseconds ({@code timeScale}, {@code gateDelay}). Mobile
 * simulation time is expressed in simulation ticks, so the options keep the upstream mode,
 * granularity, clock discipline/source and per-signal history limit, while the timeline unit is
 * one simulation tick.
 */
public final class ChronogramOptions {

    /** Capture trigger: one simulation step, continuous real-time, or a selected clock. */
    public enum Mode {
        STEP,
        REAL,
        CLOCK
    }

    /** Upstream {@code Model.COARSE} / {@code Model.FINE}. */
    public enum Granularity {
        COARSE,
        FINE
    }

    /** Upstream clocked modes: dual-edge plus rising/falling/high/low disciplines. */
    public enum Discipline {
        DUAL,
        RISING,
        FALLING,
        HIGH,
        LOW
    }

    /** Upstream {@code setHistoryLimit(0)} means unlimited. */
    public static final int UNLIMITED_HISTORY = 0;
    /** Upstream spinner minimum history size. */
    public static final int MIN_HISTORY_LIMIT = 10;
    /** Upstream default history limit. */
    public static final int DEFAULT_HISTORY_LIMIT = 400;
    /** Mobile retains at most {@link SignalTrace#MAX_SAMPLES} samples in total. */
    public static final int MAX_HISTORY_LIMIT = SignalTrace.MAX_SAMPLES;

    /** Immutable option snapshot. A {@code null} clock source means none selected yet. */
    public record Config(Mode mode, Granularity granularity, Discipline discipline,
            String clockSource, int historyLimit) {
        public Config {
            Objects.requireNonNull(mode, "mode must not be null");
            Objects.requireNonNull(granularity, "granularity must not be null");
            Objects.requireNonNull(discipline, "discipline must not be null");
            if (historyLimit < 0) {
                throw new IllegalArgumentException("historyLimit must not be negative");
            }
        }

        public Config withMode(Mode value) {
            return new Config(value, granularity, discipline, clockSource, historyLimit);
        }

        public Config withGranularity(Granularity value) {
            return new Config(mode, value, discipline, clockSource, historyLimit);
        }

        public Config withDiscipline(Discipline value) {
            return new Config(mode, granularity, value, clockSource, historyLimit);
        }

        public Config withClockSource(String value) {
            final String normalized = value == null || value.isBlank() ? null : value;
            return new Config(mode, granularity, discipline, normalized, historyLimit);
        }

        public Config withHistoryLimit(int value) {
            return new Config(mode, granularity, discipline, clockSource, value);
        }
    }

    /** Validation failures mapped to localized messages by the UI layer. */
    public enum Error {
        HISTORY_LIMIT_RANGE,
        CLOCK_SOURCE_REQUIRED,
        CLOCK_SOURCE_UNKNOWN
    }

    private ChronogramOptions() {
    }

    public static Config defaults() {
        return new Config(Mode.STEP, Granularity.COARSE, Discipline.DUAL, null,
                DEFAULT_HISTORY_LIMIT);
    }

    /**
     * Validates {@code config}. Returns {@code null} when valid.
     *
     * @param availableClocks mapped clock component ids; ignored unless mode is CLOCK
     */
    public static Error validate(Config config, Collection<String> availableClocks) {
        Objects.requireNonNull(config, "config must not be null");
        final int limit = config.historyLimit();
        if (limit != UNLIMITED_HISTORY
                && (limit < MIN_HISTORY_LIMIT || limit > MAX_HISTORY_LIMIT)) {
            return Error.HISTORY_LIMIT_RANGE;
        }
        if (config.mode() == Mode.CLOCK) {
            final String source = config.clockSource();
            if (source == null || source.isBlank()) {
                return Error.CLOCK_SOURCE_REQUIRED;
            }
            if (availableClocks != null && !availableClocks.contains(source)) {
                return Error.CLOCK_SOURCE_UNKNOWN;
            }
        }
        return null;
    }

    /**
     * Parses a history limit field: {@code 0} is unlimited, otherwise an integer in
     * {@code [MIN_HISTORY_LIMIT, MAX_HISTORY_LIMIT]}.
     *
     * @throws IllegalArgumentException when the text is not a valid limit
     */
    public static int parseHistoryLimit(String text) {
        final String trimmed = text == null ? "" : text.trim();
        if (trimmed.isEmpty()) {
            throw new IllegalArgumentException("empty history limit");
        }
        final int value;
        try {
            value = Integer.parseInt(trimmed);
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException("not an integer: " + trimmed, error);
        }
        if (value == UNLIMITED_HISTORY) {
            return UNLIMITED_HISTORY;
        }
        if (value < MIN_HISTORY_LIMIT || value > MAX_HISTORY_LIMIT) {
            throw new IllegalArgumentException("history limit out of range: " + value);
        }
        return value;
    }
}
