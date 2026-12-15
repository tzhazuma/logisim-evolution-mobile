package com.logisim.evolution.mobile.core;

import java.util.Objects;

/**
 * Per-tick capture decision for the chronogram.
 *
 * <p>Mobile's {@link Simulator} settles each tick in one pass, so there is no intra-tick
 * transient phase distinct from the settled snapshot. Fine granularity therefore records every
 * settled tick in every mode. Coarse granularity also records every settled tick in step and
 * real-time modes, and in clock mode it records only on the selected clock discipline (cycle
 * edges, or while a level-sensitive discipline is active), matching upstream
 * {@code Model.updateSignalsClockMode} coarse capture.
 */
public final class ChronogramSampler {

    private ChronogramSampler() {
    }

    /**
     * Returns whether the snapshot after the current tick should be recorded.
     *
     * @param options collection options
     * @param clockNow clock value after the tick, {@code null} when unavailable
     * @param clockPrevious clock value before the tick, {@code null} on the first tick
     */
    public static boolean shouldRecord(ChronogramOptions.Config options,
            Value clockNow, Value clockPrevious) {
        Objects.requireNonNull(options, "options must not be null");
        if (options.mode() != ChronogramOptions.Mode.CLOCK
                || options.granularity() == ChronogramOptions.Granularity.FINE) {
            return true;
        }
        if (clockNow == null) {
            return false;
        }
        final boolean high = Value.TRUE.equals(clockNow);
        final boolean low = Value.FALSE.equals(clockNow);
        final boolean wasHigh = Value.TRUE.equals(clockPrevious);
        final boolean wasLow = Value.FALSE.equals(clockPrevious);
        return switch (options.discipline()) {
            case DUAL -> clockPrevious == null || !clockNow.equals(clockPrevious);
            case RISING -> high && !wasHigh;
            case FALLING -> low && !wasLow;
            case HIGH -> high;
            case LOW -> low;
        };
    }
}
