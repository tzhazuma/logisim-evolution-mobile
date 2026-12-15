package com.logisim.evolution.mobile.core;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * Reads and writes truth-table analysis files in the Logisim-evolution formats.
 *
 * <p>CSV follows the upstream {@code TruthtableCsvFile} layout: a header row with quoted
 * variable names, a quoted {@code "|"} column marking the boundary between input and output
 * columns, and one data row per input combination. TXT follows the upstream {@code
 * TruthtableTextFile} layout: {@code #} comments, blank lines and {@code ~-_=} separator rules are
 * ignored, the header and rows are whitespace separated, and {@code |} again separates inputs
 * from outputs. Values are single-bit entries {@code 0}, {@code 1}, {@code X} (unknown) and
 * {@code E} (error); input columns must be {@code 0} or {@code 1} because the mobile truth table
 * is exhaustive, with one row for each of the {@code 2^n} combinations.
 *
 * <p>Malformed files are rejected with the 1-based physical line number instead of being
 * repaired: missing/extra columns, an incorrect separator, invalid symbols, duplicate input
 * combinations, missing input combinations and duplicate header names are all errors.
 */
public final class AnalysisTableIO {

    public static final int MAX_FILE_BYTES = 4 * 1024 * 1024;
    public static final int MAX_INPUTS = TruthTable.MAX_INPUTS;
    public static final int MAX_OUTPUTS = 64;

    private static final Pattern TXT_SEPARATOR = Pattern.compile("[-~_=][- ~_=|]*");

    private AnalysisTableIO() {
    }

    /** Error in an analysis table file. {@code lineNumber} is 1-based, or 0 if file-wide. */
    public static final class FormatException extends Exception {
        private final int lineNumber;

        public FormatException(int lineNumber, String message) {
            super(lineNumber > 0 ? "line " + lineNumber + ": " + message : message);
            this.lineNumber = lineNumber;
        }

        public int lineNumber() {
            return lineNumber;
        }
    }

    /** One single-bit row of an analysis table. Immutable. */
    public static final class Row {
        private final List<Value> inputs;
        private final List<Value> outputs;

        private Row(List<Value> inputs, List<Value> outputs) {
            this.inputs = List.copyOf(inputs);
            this.outputs = List.copyOf(outputs);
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

        @Override
        public boolean equals(Object other) {
            return other instanceof Row row && inputs.equals(row.inputs)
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

    /** Validated analysis table with canonical truth-table row order. Immutable. */
    public static final class Table {
        private final List<String> inputNames;
        private final List<String> outputNames;
        private final List<Row> rows;

        private Table(List<String> inputNames, List<String> outputNames, List<Row> rows) {
            this.inputNames = List.copyOf(inputNames);
            this.outputNames = List.copyOf(outputNames);
            this.rows = List.copyOf(rows);
        }

        public List<String> inputNames() {
            return inputNames;
        }

        public List<String> outputNames() {
            return outputNames;
        }

        public List<String> header() {
            final var names = new ArrayList<String>(inputNames.size() + outputNames.size());
            names.addAll(inputNames);
            names.addAll(outputNames);
            return List.copyOf(names);
        }

        public int inputCount() {
            return inputNames.size();
        }

        public int outputCount() {
            return outputNames.size();
        }

        public int rowCount() {
            return rows.size();
        }

        public List<Row> rows() {
            return rows;
        }

        /** Rebuilds the mobile {@link TruthTable} in canonical input-combination order. */
        public TruthTable toTruthTable() {
            final var byCombination = new LinkedHashMap<Integer, Row>();
            for (final var row : rows) {
                int combination = 0;
                for (final var input : row.inputs()) {
                    final var signal = input.get(0);
                    if (signal != Value.Signal.FALSE && signal != Value.Signal.TRUE) {
                        throw new IllegalStateException("input is not binary: " + input);
                    }
                    combination = (combination << 1) | (signal == Value.Signal.TRUE ? 1 : 0);
                }
                byCombination.put(combination, row);
            }
            final var names = List.copyOf(inputNames);
            return new TruthTable(names, inputs -> {
                int combination = 0;
                for (final var name : names) {
                    combination = (combination << 1)
                            | (inputs.get(name) == Value.TRUE ? 1 : 0);
                }
                final var row = byCombination.get(combination);
                if (row == null) {
                    throw new IllegalStateException(
                            "missing input combination: " + combination);
                }
                final var result = new LinkedHashMap<String, Value>();
                for (int i = 0; i < outputNames.size(); i++) {
                    result.put(outputNames.get(i), row.output(i));
                }
                return result;
            });
        }

        public String toCsv() {
            return AnalysisTableIO.toCsv(this);
        }

        public String toTxt() {
            return AnalysisTableIO.toTxt(this);
        }

        public String toLatex() {
            return AnalysisTableIO.toLatex(this);
        }

        @Override
        public boolean equals(Object other) {
            return other instanceof Table table && inputNames.equals(table.inputNames)
                    && outputNames.equals(table.outputNames) && rows.equals(table.rows);
        }

        @Override
        public int hashCode() {
            return Objects.hash(inputNames, outputNames, rows);
        }

        @Override
        public String toString() {
            return "Table{inputs=" + inputNames + ", outputs=" + outputNames
                    + ", rows=" + rows.size() + "}";
        }
    }

    /** Builds an analysis table from a canonical {@link TruthTable}. */
    public static Table fromTruthTable(TruthTable table) {
        Objects.requireNonNull(table, "table must not be null");
        final var rows = new ArrayList<Row>(table.size());
        for (final var source : table.rows()) {
            final var inputs = new ArrayList<Value>(source.inputs().size());
            for (final var value : source.inputs()) {
                inputs.add(singleBit(value));
            }
            final var outputs = new ArrayList<Value>(source.outputs().size());
            for (final var value : source.outputs()) {
                outputs.add(singleBit(value));
            }
            rows.add(new Row(inputs, outputs));
        }
        return new Table(table.inputNames(), table.outputNames(), rows);
    }

    private static Value singleBit(Value value) {
        if (value == null || value.width() != 1) {
            throw new IllegalArgumentException("expected a single-bit value: " + value);
        }
        return switch (value.get(0)) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    /**
     * Reads a UTF-8 CSV or TXT file. The format is chosen from the filename extension
     * ({@code .csv} or {@code .txt}); other names are detected from the first content line.
     */
    public static Table read(InputStream input, String fileName)
            throws IOException, FormatException {
        Objects.requireNonNull(input, "input must not be null");
        final var buffer = new ByteArrayOutputStream();
        final var chunk = new byte[8192];
        var total = 0;
        int count;
        while ((count = input.read(chunk)) >= 0) {
            total += count;
            if (total > MAX_FILE_BYTES) {
                throw new FormatException(0,
                        "file exceeds maximum size of " + MAX_FILE_BYTES + " bytes");
            }
            buffer.write(chunk, 0, count);
        }
        var text = new String(buffer.toByteArray(), StandardCharsets.UTF_8);
        if (!text.isEmpty() && text.charAt(0) == '\uFEFF') {
            text = text.substring(1);
        }
        return parse(text, fileName);
    }

    /**
     * Parses CSV or TXT text. The format is selected by the extension of {@code fileName};
     * when it is absent or not {@code .csv}/{@code .txt}, a comma or quote in the first content
     * line selects CSV and everything else selects TXT.
     */
    public static Table parse(String text, String fileName) throws FormatException {
        Objects.requireNonNull(text, "text must not be null");
        if (!text.isEmpty() && text.charAt(0) == '\uFEFF') {
            text = text.substring(1);
        }
        final boolean csv;
        if (fileName != null) {
            final var lower = fileName.toLowerCase(Locale.ROOT);
            if (lower.endsWith(".csv")) {
                csv = true;
            } else if (lower.endsWith(".txt") || lower.endsWith(".text")
                    || lower.endsWith(".tab")) {
                csv = false;
            } else {
                csv = looksLikeCsv(text);
            }
        } else {
            csv = looksLikeCsv(text);
        }
        return csv ? parseCsv(text) : parseTxt(text);
    }

    private static boolean looksLikeCsv(String text) {
        for (final var raw : text.split("\\r\\n|\\r|\\n", -1)) {
            final var line = raw.trim();
            if (line.isEmpty() || line.startsWith("#")) {
                continue;
            }
            return line.indexOf(',') >= 0 || line.indexOf('"') >= 0;
        }
        return false;
    }

    /** Parses CSV text in the upstream truth-table CSV layout. */
    public static Table parseCsv(String text) throws FormatException {
        Objects.requireNonNull(text, "text must not be null");
        final var records = readCsvRecords(text);
        if (records.isEmpty()) {
            throw new FormatException(0, "empty CSV file");
        }
        final var header = records.get(0);
        final var headerInfo = parseHeader(header.cells, header.line, "CSV");
        final var parsed = new ArrayList<ParsedRow>(records.size() - 1);
        for (int index = 1; index < records.size(); index++) {
            final var record = records.get(index);
            parsed.add(parseRow(record.line, record.cells, headerInfo));
        }
        return buildTable(headerInfo, parsed, "CSV");
    }

    /** Parses TXT text in the upstream truth-table text layout. */
    public static Table parseTxt(String text) throws FormatException {
        Objects.requireNonNull(text, "text must not be null");
        final var lines = text.split("\\r\\n|\\r|\\n", -1);
        final var records = new ArrayList<TextRecord>();
        for (int index = 0; index < lines.length; index++) {
            final var lineNumber = index + 1;
            var line = lines[index];
            final int hash = line.indexOf('#');
            if (hash >= 0) {
                line = line.substring(0, hash);
            }
            line = line.trim();
            if (line.isEmpty() || TXT_SEPARATOR.matcher(line).matches()) {
                continue;
            }
            records.add(new TextRecord(lineNumber, Arrays.asList(line.split("\\s+"))));
        }
        if (records.isEmpty()) {
            throw new FormatException(0, "empty TXT file");
        }
        final var headerRecord = records.get(0);
        final var headerInfo = parseHeader(headerRecord.cells, headerRecord.line, "TXT");
        final var parsed = new ArrayList<ParsedRow>(records.size() - 1);
        for (int index = 1; index < records.size(); index++) {
            final var record = records.get(index);
            parsed.add(parseRow(record.line, record.cells, headerInfo));
        }
        return buildTable(headerInfo, parsed, "TXT");
    }

    private static final class CsvRecord {
        final int line;
        final List<String> cells;

        CsvRecord(int line, List<String> cells) {
            this.line = line;
            this.cells = cells;
        }
    }

    private static final class TextRecord {
        final int line;
        final List<String> cells;

        TextRecord(int line, List<String> cells) {
            this.line = line;
            this.cells = cells;
        }
    }

    private static List<CsvRecord> readCsvRecords(String text) throws FormatException {
        final var records = new ArrayList<CsvRecord>();
        final int length = text.length();
        int i = 0;
        int line = 1;
        while (i < length) {
            // Skip whitespace-only lines.
            int scan = i;
            while (scan < length && (text.charAt(scan) == ' ' || text.charAt(scan) == '\t')) {
                scan++;
            }
            if (scan >= length) {
                break;
            }
            final char next = text.charAt(scan);
            if (next == '\r' || next == '\n') {
                i = scan + (next == '\r' && scan + 1 < length
                        && text.charAt(scan + 1) == '\n' ? 2 : 1);
                line++;
                continue;
            }
            final int recordLine = line;
            final var fields = new ArrayList<String>();
            final var field = new StringBuilder();
            boolean inQuotes = false;
            boolean quotedField = false;
            boolean done = false;
            while (i < length && !done) {
                final char c = text.charAt(i);
                if (inQuotes) {
                    if (c == '"') {
                        if (i + 1 < length && text.charAt(i + 1) == '"') {
                            field.append('"');
                            i += 2;
                        } else {
                            inQuotes = false;
                            i++;
                        }
                    } else if (c == '\r') {
                        i += (i + 1 < length && text.charAt(i + 1) == '\n') ? 2 : 1;
                        line++;
                        field.append('\n');
                    } else if (c == '\n') {
                        i++;
                        line++;
                        field.append('\n');
                    } else {
                        field.append(c);
                        i++;
                    }
                    continue;
                }
                if (c == '"') {
                    if (!quotedField && field.length() == 0) {
                        inQuotes = true;
                        quotedField = true;
                        i++;
                    } else if (!quotedField && field.toString().trim().isEmpty()) {
                        field.setLength(0);
                        inQuotes = true;
                        quotedField = true;
                        i++;
                    } else {
                        throw new FormatException(line, "unexpected quote in CSV field");
                    }
                } else if (c == ',') {
                    fields.add(field.toString().trim());
                    field.setLength(0);
                    quotedField = false;
                    i++;
                } else if (c == '\r' || c == '\n') {
                    i += (c == '\r' && i + 1 < length && text.charAt(i + 1) == '\n') ? 2 : 1;
                    line++;
                    fields.add(field.toString().trim());
                    field.setLength(0);
                    done = true;
                } else {
                    if (quotedField) {
                        if (c == ' ' || c == '\t') {
                            i++;
                            continue;
                        }
                        throw new FormatException(line,
                                "unexpected character after quoted CSV field");
                    }
                    field.append(c);
                    i++;
                }
            }
            if (inQuotes) {
                throw new FormatException(recordLine, "unterminated quoted CSV field");
            }
            if (!done) {
                fields.add(field.toString().trim());
            }
            records.add(new CsvRecord(recordLine, fields));
        }
        return records;
    }

    private static final class HeaderInfo {
        final int line;
        final List<String> inputNames;
        final List<String> outputNames;
        final int columnCount;
        final int separatorIndex;

        HeaderInfo(int line, List<String> inputNames, List<String> outputNames,
                int separatorIndex) {
            this.line = line;
            this.inputNames = List.copyOf(inputNames);
            this.outputNames = List.copyOf(outputNames);
            this.columnCount = inputNames.size() + outputNames.size() + 1;
            this.separatorIndex = separatorIndex;
        }
    }

    private static HeaderInfo parseHeader(List<String> cells, int line, String format)
            throws FormatException {
        int marker = -1;
        int markers = 0;
        for (int i = 0; i < cells.size(); i++) {
            if ("|".equals(cells.get(i))) {
                marker = i;
                markers++;
            }
        }
        if (markers == 0) {
            throw new FormatException(line,
                    format + " header is missing the '|' input/output separator");
        }
        if (markers > 1) {
            throw new FormatException(line,
                    format + " header contains more than one '|' separator");
        }
        if (marker == 0) {
            throw new FormatException(line, format + " header has no input columns before '|'");
        }
        if (marker == cells.size() - 1) {
            throw new FormatException(line, format + " header has no output columns after '|'");
        }
        final var inputNames = new ArrayList<String>(marker);
        final var outputNames = new ArrayList<String>(cells.size() - marker - 1);
        final Set<String> seen = new LinkedHashSet<>();
        for (int i = 0; i < cells.size(); i++) {
            if (i == marker) {
                continue;
            }
            final var name = cells.get(i).trim();
            if (name.isEmpty()) {
                throw new FormatException(line, "blank column name at column " + (i + 1));
            }
            if (name.indexOf('|') >= 0) {
                throw new FormatException(line,
                        "column name must not contain '|': " + name);
            }
            if (!seen.add(name)) {
                throw new FormatException(line, "duplicate column name: " + name);
            }
            if (i < marker) {
                inputNames.add(name);
            } else {
                outputNames.add(name);
            }
        }
        if (inputNames.size() > MAX_INPUTS) {
            throw new FormatException(line, "too many input columns: " + inputNames.size()
                    + " (maximum " + MAX_INPUTS + ")");
        }
        if (outputNames.size() > MAX_OUTPUTS) {
            throw new FormatException(line, "too many output columns: " + outputNames.size()
                    + " (maximum " + MAX_OUTPUTS + ")");
        }
        return new HeaderInfo(line, inputNames, outputNames, marker);
    }

    private static final class ParsedRow {
        final int line;
        final List<Value> inputs;
        final List<Value> outputs;

        ParsedRow(int line, List<Value> inputs, List<Value> outputs) {
            this.line = line;
            this.inputs = inputs;
            this.outputs = outputs;
        }
    }

    private static ParsedRow parseRow(int line, List<String> cells, HeaderInfo header)
            throws FormatException {
        if (cells.size() != header.columnCount) {
            throw new FormatException(line, "expected " + header.columnCount
                    + " columns, found " + cells.size());
        }
        if (!"|".equals(cells.get(header.separatorIndex))) {
            throw new FormatException(line, "expected '|' at column "
                    + (header.separatorIndex + 1));
        }
        final var inputs = new ArrayList<Value>(header.inputNames.size());
        for (int i = 0; i < header.inputNames.size(); i++) {
            final var token = cells.get(i);
            final Value value;
            if ("0".equals(token)) {
                value = Value.FALSE;
            } else if ("1".equals(token)) {
                value = Value.TRUE;
            } else {
                throw new FormatException(line, "input column '" + header.inputNames.get(i)
                        + "' must be 0 or 1, found \"" + token + "\"");
            }
            inputs.add(value);
        }
        final var outputs = new ArrayList<Value>(header.outputNames.size());
        for (int i = 0; i < header.outputNames.size(); i++) {
            final var token = cells.get(header.separatorIndex + 1 + i);
            final Value value;
            switch (token) {
                case "0" -> value = Value.FALSE;
                case "1" -> value = Value.TRUE;
                case "X" -> value = Value.UNKNOWN;
                case "E" -> value = Value.ERROR;
                default -> throw new FormatException(line, "output column '"
                        + header.outputNames.get(i)
                        + "' must be 0, 1, X or E, found \"" + token + "\"");
            }
            outputs.add(value);
        }
        return new ParsedRow(line, inputs, outputs);
    }

    private static Table buildTable(HeaderInfo header, List<ParsedRow> parsed, String format)
            throws FormatException {
        final int inputCount = header.inputNames.size();
        final int expectedRows = 1 << inputCount;
        if (parsed.isEmpty()) {
            throw new FormatException(0, format + " truth table contains no data rows");
        }
        final var byCombination = new LinkedHashMap<Integer, ParsedRow>();
        final var lines = new int[expectedRows];
        for (final var row : parsed) {
            int combination = 0;
            for (final var input : row.inputs) {
                combination = (combination << 1)
                        | (input == Value.TRUE ? 1 : 0);
            }
            final var previous = byCombination.putIfAbsent(combination, row);
            if (previous != null) {
                throw new FormatException(row.line, "duplicate input combination "
                        + combinationBits(combination, inputCount)
                        + " (first row at line " + lines[combination] + ")");
            }
            lines[combination] = row.line;
        }
        if (byCombination.size() != expectedRows) {
            final var missing = new StringBuilder();
            int listed = 0;
            for (int combination = 0; combination < expectedRows; combination++) {
                if (!byCombination.containsKey(combination)) {
                    if (listed > 0) {
                        missing.append(", ");
                    }
                    if (listed == 4) {
                        missing.append("...");
                        break;
                    }
                    missing.append(combinationBits(combination, inputCount));
                    listed++;
                }
            }
            throw new FormatException(0, "expected " + expectedRows
                    + " rows for " + inputCount + " input(s), found " + byCombination.size()
                    + "; missing input combinations: " + missing);
        }
        final var rows = new ArrayList<Row>(expectedRows);
        for (int combination = 0; combination < expectedRows; combination++) {
            final var source = byCombination.get(combination);
            final var inputs = new ArrayList<Value>(inputCount);
            for (int bit = 0; bit < inputCount; bit++) {
                final int shift = inputCount - 1 - bit;
                inputs.add(((combination >> shift) & 1) != 0 ? Value.TRUE : Value.FALSE);
            }
            final var outputs = new ArrayList<Value>(header.outputNames.size());
            for (final var value : source.outputs) {
                outputs.add(value);
            }
            rows.add(new Row(inputs, outputs));
        }
        return new Table(header.inputNames, header.outputNames, rows);
    }

    private static String combinationBits(int combination, int bits) {
        final var text = new StringBuilder(bits);
        for (int i = bits - 1; i >= 0; i--) {
            text.append(((combination >> i) & 1) != 0 ? '1' : '0');
        }
        return text.toString();
    }

    /** Exports {@code table} as CSV matching the upstream truth-table CSV layout. */
    public static String toCsv(Table table) {
        Objects.requireNonNull(table, "table must not be null");
        final var out = new StringBuilder();
        final var inputCount = table.inputCount();
        for (int i = 0; i < inputCount; i++) {
            out.append(csvQuote(table.inputNames().get(i))).append(',');
        }
        out.append("\"|\"");
        for (final var name : table.outputNames()) {
            out.append(',').append(csvQuote(name));
        }
        for (final var row : table.rows()) {
            out.append('\n');
            for (int i = 0; i < inputCount; i++) {
                out.append(row.input(i).get(0).symbol()).append(',');
            }
            out.append("\"|\"");
            for (int i = 0; i < table.outputCount(); i++) {
                out.append(',').append(row.output(i).get(0).symbol());
            }
        }
        return out.toString();
    }

    private static String csvQuote(String value) {
        return '"' + value.replace("\"", "\"\"") + '"';
    }

    /**
     * Exports {@code table} as whitespace-separated TXT matching the upstream truth-table text
     * layout.
     *
     * @throws IllegalArgumentException if a column name contains whitespace or {@code |}
     */
    public static String toTxt(Table table) {
        Objects.requireNonNull(table, "table must not be null");
        for (final var name : table.header()) {
            if (name.isEmpty() || name.chars().anyMatch(Character::isWhitespace)
                    || name.indexOf('|') >= 0) {
                throw new IllegalArgumentException(
                        "TXT export cannot represent column name with whitespace or '|': \""
                                + name + "\"; use CSV instead");
            }
        }
        final var out = new StringBuilder();
        for (int i = 0; i < table.inputCount(); i++) {
            if (i > 0) {
                out.append(' ');
            }
            out.append(table.inputNames().get(i));
        }
        out.append(" |");
        for (final var name : table.outputNames()) {
            out.append(' ').append(name);
        }
        for (final var row : table.rows()) {
            out.append('\n');
            for (int i = 0; i < table.inputCount(); i++) {
                if (i > 0) {
                    out.append(' ');
                }
                out.append(row.input(i).get(0).symbol());
            }
            out.append(" |");
            for (int i = 0; i < table.outputCount(); i++) {
                out.append(' ').append(row.output(i).get(0).symbol());
            }
        }
        return out.toString();
    }

    /** Exports {@code table} as a LaTeX {@code tabular} with an input/output column rule. */
    public static String toLatex(Table table) {
        Objects.requireNonNull(table, "table must not be null");
        final var out = new StringBuilder();
        out.append("\\begin{center}\n");
        out.append("\\begin{tabular}{");
        final int inputs = table.inputCount();
        final int outputs = table.outputCount();
        for (int i = 0; i < inputs; i++) {
            out.append('c');
        }
        if (inputs > 0 && outputs > 0) {
            out.append('|');
        }
        for (int i = 0; i < outputs; i++) {
            out.append('c');
        }
        out.append("}\n");
        for (int i = 0; i < inputs; i++) {
            if (i > 0) {
                out.append(" & ");
            }
            out.append(escapeLatex(table.inputNames().get(i)));
        }
        if (inputs > 0 && outputs > 0) {
            out.append(" & ");
        }
        for (int i = 0; i < outputs; i++) {
            if (i > 0) {
                out.append(" & ");
            }
            out.append(escapeLatex(table.outputNames().get(i)));
        }
        out.append(" \\\\\n");
        out.append("\\hline\n");
        final int rowCount = table.rowCount();
        for (int rowIndex = 0; rowIndex < rowCount; rowIndex++) {
            final var row = table.rows().get(rowIndex);
            for (int i = 0; i < inputs; i++) {
                if (i > 0) {
                    out.append(" & ");
                }
                out.append(row.input(i).get(0).symbol());
            }
            if (inputs > 0 && outputs > 0) {
                out.append(" & ");
            }
            for (int i = 0; i < outputs; i++) {
                if (i > 0) {
                    out.append(" & ");
                }
                out.append(row.output(i).get(0).symbol());
            }
            out.append(" \\\\");
            if (rowIndex + 1 < rowCount) {
                out.append('\n');
            }
        }
        out.append("\n\\end{tabular}\n\\end{center}");
        return out.toString();
    }

    /** Escapes LaTeX text-mode special characters in a column name. */
    public static String escapeLatex(String text) {
        if (text == null) {
            throw new IllegalArgumentException("text must not be null");
        }
        final var out = new StringBuilder(text.length() + 16);
        for (int i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            switch (c) {
                case '\\' -> out.append("\\textbackslash{}");
                case '&' -> out.append("\\&");
                case '%' -> out.append("\\%");
                case '$' -> out.append("\\$");
                case '#' -> out.append("\\#");
                case '_' -> out.append("\\_");
                case '{' -> out.append("\\{");
                case '}' -> out.append("\\}");
                case '~' -> out.append("\\textasciitilde{}");
                case '^' -> out.append("\\textasciicircum{}");
                default -> out.append(c);
            }
        }
        return out.toString();
    }
}
