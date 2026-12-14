package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Exhaustive single-bit truth table for a component evaluator.
 *
 * <p>Input columns follow the caller-supplied order exactly. Row {@code r} assigns input {@code i}
 * the bit {@code (r >> (n - 1 - i)) & 1}, so the first input is the most significant column and the
 * last input toggles fastest. Every input is driven with {@link Value#FALSE} or
 * {@link Value#TRUE}; outputs are whatever the evaluator returns, including {@code X} and
 * {@code E}.
 *
 * <p>Output columns are discovered from the evaluator results in first-seen order. A row whose
 * result omits a column keeps that column as {@link Value#UNKNOWN}; keys that no row produced are
 * never reported.
 */
public final class TruthTable {

    public static final int MAX_INPUTS = 10;

    /** One evaluated input combination: inputs and outputs aligned with the table columns. */
    public static final class Row {

        private final List<Value> inputs;
        private final List<Value> outputs;

        public Row(List<Value> inputs, List<Value> outputs) {
            this.inputs = immutableValues(inputs, "inputs");
            this.outputs = immutableValues(outputs, "outputs");
        }

        private static List<Value> immutableValues(List<Value> values, String which) {
            if (values == null) {
                throw new IllegalArgumentException(which + " must not be null");
            }
            final var copy = new ArrayList<Value>(values.size());
            for (final var value : values) {
                copy.add(Objects.requireNonNull(value, which + " must not contain null values"));
            }
            return List.copyOf(copy);
        }

        public List<Value> inputs() {
            return inputs;
        }

        public List<Value> outputs() {
            return outputs;
        }

        public Value input(int index) {
            return inputs.get(index);
        }

        public Value output(int index) {
            return outputs.get(index);
        }

        /** CSV line combining inputs and outputs in column order. */
        public String toCsv() {
            final var cells = new ArrayList<String>(inputs.size() + outputs.size());
            for (final var value : inputs) {
                cells.add(csvCell(value.toBinaryString()));
            }
            for (final var value : outputs) {
                cells.add(csvCell(value.toBinaryString()));
            }
            return String.join(",", cells);
        }

        @Override
        public boolean equals(Object other) {
            return other instanceof Row row
                    && inputs.equals(row.inputs)
                    && outputs.equals(row.outputs);
        }

        @Override
        public int hashCode() {
            return 31 * inputs.hashCode() + outputs.hashCode();
        }

        @Override
        public String toString() {
            return "Row{inputs=" + inputs + ", outputs=" + outputs + "}";
        }
    }

    private final List<String> inputNames;
    private final List<String> outputNames;
    private final List<Row> rows;

    /**
     * Evaluates every input combination.
     *
     * @throws IllegalArgumentException if the input names are null, empty, more than
     *     {@link #MAX_INPUTS}, blank, or repeated, or if the evaluator is null
     */
    public TruthTable(List<String> inputNames, ComponentNode.Evaluator evaluator) {
        this.inputNames = copyNames(inputNames);
        Objects.requireNonNull(evaluator, "evaluator must not be null");

        final var combinations = 1 << this.inputNames.size();
        final var results = new ArrayList<Map<String, Value>>(combinations);
        final var columns = new LinkedHashSet<String>();
        for (var combination = 0; combination < combinations; combination++) {
            final var inputs = new LinkedHashMap<String, Value>(this.inputNames.size());
            for (var port = 0; port < this.inputNames.size(); port++) {
                final var bit = (combination >> (this.inputNames.size() - 1 - port)) & 1;
                inputs.put(this.inputNames.get(port), bit != 0 ? Value.TRUE : Value.FALSE);
            }
            final var result = evaluator.evaluate(Collections.unmodifiableMap(inputs));
            final var outputs = result == null ? Map.<String, Value>of() : result;
            columns.addAll(outputs.keySet());
            results.add(outputs);
        }

        this.outputNames = List.copyOf(columns);
        final var built = new ArrayList<Row>(combinations);
        for (var combination = 0; combination < combinations; combination++) {
            final var rowInputs = new ArrayList<Value>(this.inputNames.size());
            for (var port = 0; port < this.inputNames.size(); port++) {
                final var bit = (combination >> (this.inputNames.size() - 1 - port)) & 1;
                rowInputs.add(bit != 0 ? Value.TRUE : Value.FALSE);
            }
            final var result = results.get(combination);
            final var rowOutputs = new ArrayList<Value>(this.outputNames.size());
            for (final var name : this.outputNames) {
                final var value = result.get(name);
                rowOutputs.add(value == null ? Value.UNKNOWN : value);
            }
            built.add(new Row(rowInputs, rowOutputs));
        }
        this.rows = List.copyOf(built);
    }

    private static List<String> copyNames(List<String> names) {
        if (names == null) {
            throw new IllegalArgumentException("input names must not be null");
        }
        if (names.isEmpty()) {
            throw new IllegalArgumentException("at least one input name is required");
        }
        if (names.size() > MAX_INPUTS) {
            throw new IllegalArgumentException(
                    "at most " + MAX_INPUTS + " inputs are supported: " + names.size());
        }
        final var copy = new ArrayList<String>(names.size());
        final var seen = new HashSet<String>();
        for (final var name : names) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("input names must not be blank");
            }
            if (!seen.add(name)) {
                throw new IllegalArgumentException("duplicate input name: " + name);
            }
            copy.add(name);
        }
        return List.copyOf(copy);
    }

    private static String csvCell(String text) {
        if (text.indexOf(',') < 0 && text.indexOf('"') < 0 && text.indexOf('\n') < 0
                && text.indexOf('\r') < 0) {
            return text;
        }
        return '"' + text.replace("\"", "\"\"") + '"';
    }

    /** Input names in fixed column order. */
    public List<String> inputNames() {
        return inputNames;
    }

    /** Output names in fixed column order. */
    public List<String> outputNames() {
        return outputNames;
    }

    /** Column titles: inputs followed by outputs. */
    public List<String> header() {
        final var titles = new ArrayList<String>(inputNames.size() + outputNames.size());
        titles.addAll(inputNames);
        titles.addAll(outputNames);
        return List.copyOf(titles);
    }

    /** Number of enumerated combinations, {@code 2^inputs}. */
    public int size() {
        return rows.size();
    }

    public List<Row> rows() {
        return rows;
    }

    /** CSV text with the header line first and one line per row. */
    public String toCsv() {
        final var builder = new StringBuilder();
        final var titles = header();
        for (var column = 0; column < titles.size(); column++) {
            if (column > 0) {
                builder.append(',');
            }
            builder.append(csvCell(titles.get(column)));
        }
        for (final var row : rows) {
            builder.append('\n').append(row.toCsv());
        }
        return builder.toString();
    }

    @Override
    public String toString() {
        return "TruthTable{inputs=" + inputNames + ", outputs=" + outputNames + ", rows="
                + rows.size() + "}";
    }
}
