package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * WaveDrom JSON export for chronogram histories, mirroring upstream
 * {@code gui/chrono/ChronoPanel.exportWaveDrom}.
 *
 * <p>Output is a JSON object with a {@code signal} array. Each signal line carries
 * {@code name}, {@code wave}, {@code period} and, for known multi-bit values, a {@code data}
 * array whose entries correspond to {@code 2} glyphs. Single-bit values render as {@code 0} or
 * {@code 1}; values containing X/E/U map to {@code x}; repeated consecutive values collapse to
 * {@code .}. Sampling is on a fixed tick grid where {@code period} is the number of ticks per
 * WaveDrom column.
 */
public final class WaveDromExporter {

    /** One exported waveform row. */
    public record Column(String name, int netId, int width) {
        public Column {
            name = name == null ? "" : name;
            if (width < 1) {
                width = 1;
            }
        }
    }

    private WaveDromExporter() {
    }

    /**
     * Builds WaveDrom JSON over the inclusive tick range {@code [startTick, endTick]}.
     *
     * @param histories per-net change histories, may be {@code null}
     * @param columns signals to export, in display order
     * @param startTick first sampled tick (clamped to zero)
     * @param endTick last sampled tick, clamped to be at least {@code startTick}
     * @param period ticks per WaveDrom column ({@code < 1} is treated as 1)
     * @param title diagram title
     */
    public static String buildJson(Map<Integer, List<SignalTrace.Sample>> histories,
            List<Column> columns, long startTick, long endTick, long period, String title) {
        final long step = Math.max(1L, period);
        final long start = Math.max(0L, startTick);
        final long end = Math.max(start, endTick);
        final List<Column> rows = columns == null ? List.of() : columns;
        final StringBuilder json = new StringBuilder();
        json.append("{\n  \"signal\": [\n");
        for (int i = 0; i < rows.size(); i++) {
            final Column column = rows.get(i);
            final List<SignalTrace.Sample> history = histories == null
                    ? null : histories.get(column.netId());
            final Line line = encode(column, history, start, end, step);
            json.append("    { \"name\": ").append(jsonQuote(line.name()))
                    .append(", \"wave\": ").append(jsonQuote(line.wave()))
                    .append(", \"period\": ").append(step);
            if (!line.data().isEmpty()) {
                json.append(", \"data\": [");
                for (int d = 0; d < line.data().size(); d++) {
                    if (d > 0) {
                        json.append(", ");
                    }
                    json.append(jsonQuote(line.data().get(d)));
                }
                json.append(']');
            }
            json.append(" }");
            if (i + 1 < rows.size()) {
                json.append(',');
            }
            json.append('\n');
        }
        json.append("  ],\n");
        json.append("  \"head\": { \"text\": ").append(jsonQuote(title)).append(" },\n");
        json.append("  \"foot\": { \"text\": \"Logisim Mobile Chronogram\" },\n");
        json.append("  \"period\": ").append(step).append("\n}");
        return json.toString();
    }

    private record Line(String name, String wave, List<String> data) {
    }

    private static Line encode(Column column, List<SignalTrace.Sample> history,
            long start, long end, long step) {
        final StringBuilder wave = new StringBuilder();
        final List<String> data = new ArrayList<>();
        char lastChar = '\0';
        String lastText = "";
        for (long t = start; t <= end; ) {
            final Value value = valueAtTick(history, t);
            char glyph;
            String text;
            String busData = null;
            if (value == null) {
                glyph = 'x';
                text = "x";
            } else {
                final String binary = value.toBinaryString();
                if (hasUnknownOrError(binary)) {
                    glyph = 'x';
                    text = binary;
                } else if (column.width() <= 1 && binary.length() <= 1) {
                    glyph = "1".equals(binary) ? '1' : '0';
                    text = String.valueOf(glyph);
                } else {
                    glyph = '2';
                    text = value.toHexString();
                    busData = text;
                }
            }
            if (glyph == lastChar && text.equals(lastText)) {
                wave.append('.');
            } else {
                wave.append(glyph);
                if (busData != null) {
                    data.add(busData);
                }
                lastChar = glyph;
                lastText = text;
            }
            if (t > end - step) {
                break;
            }
            t += step;
        }
        if (wave.length() == 0) {
            wave.append('x');
        }
        return new Line(column.name(), wave.toString(), data);
    }

    private static boolean hasUnknownOrError(String binary) {
        return binary.indexOf('X') >= 0 || binary.indexOf('E') >= 0
                || binary.indexOf('U') >= 0 || binary.indexOf('-') >= 0;
    }

    private static Value valueAtTick(List<SignalTrace.Sample> history, long tick) {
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

    /** JSON string quoting for labels with quotes, backslashes or control characters. */
    static String jsonQuote(String text) {
        final String value = Objects.requireNonNullElse(text, "");
        final StringBuilder out = new StringBuilder(value.length() + 2);
        out.append('"');
        for (int i = 0; i < value.length(); i++) {
            final char ch = value.charAt(i);
            switch (ch) {
                case '"' -> out.append("\\\"");
                case '\\' -> out.append("\\\\");
                case '\n' -> out.append("\\n");
                case '\r' -> out.append("\\r");
                case '\t' -> out.append("\\t");
                default -> {
                    if (ch < 32) {
                        out.append(String.format("\\u%04x", (int) ch));
                    } else {
                        out.append(ch);
                    }
                }
            }
        }
        out.append('"');
        return out.toString();
    }
}
