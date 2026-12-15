package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.SignalTrace;
import com.logisim.evolution.mobile.core.Value;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/** Pure helpers for chronogram filtering, cursor lookup, and filtered CSV output. */
final class ChronogramModel {
    private ChronogramModel() {
    }

    static boolean matchesFilter(String label, String query) {
        if (query == null) {
            return true;
        }
        final String needle = query.trim().toLowerCase(Locale.ROOT);
        if (needle.isEmpty()) {
            return true;
        }
        return label != null && label.toLowerCase(Locale.ROOT).contains(needle);
    }

    /**
     * Value held by a signal at {@code tick}: the newest sample at or before
     * the tick, so unchanged intervals inherit the previous value. Returns
     * {@code null} when the tick precedes the first recorded sample.
     */
    static Value valueAtTick(List<SignalTrace.Sample> history, long tick) {
        if (history == null || history.isEmpty()) {
            return null;
        }
        int low = 0;
        int high = history.size() - 1;
        int found = -1;
        while (low <= high) {
            final int mid = (low + high) >>> 1;
            if (history.get(mid).time() <= tick) {
                found = mid;
                low = mid + 1;
            } else {
                high = mid - 1;
            }
        }
        return found < 0 ? null : history.get(found).value();
    }

    /** CSV in the original {@code time,netId,value} format restricted to {@code netIds}, time ordered. */
    static String csvForNets(Map<Integer, List<SignalTrace.Sample>> histories,
            Collection<Integer> netIds) {
        final StringBuilder result = new StringBuilder("time,netId,value");
        final Set<Integer> wanted = new LinkedHashSet<>(netIds);
        final List<SignalTrace.Sample> merged = new ArrayList<>();
        for (Integer netId : wanted) {
            final List<SignalTrace.Sample> history = histories.get(netId);
            if (history != null) {
                merged.addAll(history);
            }
        }
        merged.sort(Comparator.comparingLong(SignalTrace.Sample::time));
        for (SignalTrace.Sample sample : merged) {
            result.append('\n')
                    .append(sample.time()).append(',')
                    .append(sample.netId()).append(',')
                    .append(sample.value().toBinaryString());
        }
        return result.toString();
    }

    static String valueLabel(Value value) {
        return value == null ? "—" : value.toBinaryString();
    }

    /**
     * Trims each retained history to the newest {@code limit} samples when {@code limit > 0}.
     * A limit of zero means unlimited.
     *
     * @return {@code true} when at least one history was trimmed
     */
    static boolean trimHistories(Map<Integer, List<SignalTrace.Sample>> histories, int limit) {
        if (histories == null || limit <= 0) {
            return false;
        }
        boolean changed = false;
        for (List<SignalTrace.Sample> history : histories.values()) {
            if (history == null || history.size() <= limit) {
                continue;
            }
            history.subList(0, history.size() - limit).clear();
            changed = true;
        }
        return changed;
    }

    /** Rebuilds {@code trace} from the retained per-net histories in time order. */
    static void rebuildTrace(SignalTrace trace,
            Map<Integer, List<SignalTrace.Sample>> histories) {
        trace.clear();
        if (histories == null) {
            return;
        }
        final List<SignalTrace.Sample> merged = new ArrayList<>();
        for (List<SignalTrace.Sample> history : histories.values()) {
            if (history != null) {
                merged.addAll(history);
            }
        }
        merged.sort(Comparator.comparingLong(SignalTrace.Sample::time)
                .thenComparingInt(SignalTrace.Sample::netId));
        for (SignalTrace.Sample sample : merged) {
            trace.record(sample.time(), sample.netId(), sample.value());
        }
    }
}
