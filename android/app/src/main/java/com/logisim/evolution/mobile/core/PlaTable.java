package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Objects;

/**
 * Mutable model of an upstream Logisim-evolution PLA program table ({@code std/gates/PlaTable}).
 *
 * <p>The table stores product terms as rows. Each row has input bits and output bits in LSB-first
 * array order, exactly like upstream {@code PlaTable.Row}; the standard string form prints the
 * most significant bit on the left. Input cells accept {@code 0}, {@code 1} and the don't-care
 * characters {@code x}/{@code X}/{@code -}. Output cells accept {@code 0}, {@code 1} and
 * {@code x}/{@code X}/{@code -}, where only {@code 1} contributes a set bit to the OR array
 * (upstream {@code Row.getOutput()}). Each row may carry a trailing {@code # comment}.
 *
 * <p>In addition to the upstream table the model exposes the PLA input/output polarity controls:
 * {@code inputNegations} invert individual input columns before the AND array and
 * {@code outputNegations} invert individual outputs after the OR array (the programmable XOR
 * output stage). They round-trip through standard-string metadata comment lines:
 *
 * <pre>
 * # input_negations 0101
 * # output_negations 0010
 * </pre>
 *
 * <p>The standard string form is the upstream {@code in out # comment} compact syntax (MSB on the
 * left, LSB-first internally). Parsing also accepts the flexible {@code in || out} syntax and
 * ignores ordinary comment lines.
 */
public final class PlaTable {

    public static final int MIN_BITS = 1;
    public static final int MAX_INPUTS = Value.MAX_WIDTH;
    public static final int MAX_OUTPUTS = Value.MAX_WIDTH;
    public static final int MAX_TERMS = 1024;

    public static final char ZERO = '0';
    public static final char ONE = '1';
    public static final char DONTCARE = 'x';

    private final List<Row> rows = new ArrayList<>();
    private int inSize;
    private int outSize;
    private String label = "PLA";
    private boolean[] inputNegations;
    private boolean[] outputNegations;

    public PlaTable(int inSz, int outSz, String l) {
        checkSizes(inSz, outSz);
        inSize = inSz;
        outSize = outSz;
        label = l == null ? "" : l;
        inputNegations = new boolean[inSz];
        outputNegations = new boolean[outSz];
    }

    public PlaTable(int inSz, int outSz) {
        this(inSz, outSz, "PLA");
    }

    public PlaTable(PlaTable other) {
        Objects.requireNonNull(other, "other must not be null");
        this.inSize = other.inSize;
        this.outSize = other.outSize;
        this.label = other.label;
        this.inputNegations = other.inputNegations.clone();
        this.outputNegations = other.outputNegations.clone();
        copyFrom(other);
    }

    private static void checkSizes(int inSz, int outSz) {
        if (inSz < MIN_BITS || inSz > MAX_INPUTS) {
            throw new IllegalArgumentException(
                    "input count must be between " + MIN_BITS + " and " + MAX_INPUTS + ": "
                            + inSz);
        }
        if (outSz < MIN_BITS || outSz > MAX_OUTPUTS) {
            throw new IllegalArgumentException(
                    "output count must be between " + MIN_BITS + " and " + MAX_OUTPUTS + ": "
                            + outSz);
        }
    }

    private void checkTermLimit(int nextCount) {
        if (nextCount > MAX_TERMS) {
            throw new IllegalArgumentException(
                    "PLA term count " + nextCount + " exceeds maximum " + MAX_TERMS);
        }
    }

    public void setLabel(String l) {
        label = l == null ? "" : l;
    }

    public String label() {
        return label;
    }

    public List<Row> rows() {
        return rows;
    }

    public int rowCount() {
        return rows.size();
    }

    public int termCount() {
        return rows.size();
    }

    public int inSize() {
        return inSize;
    }

    public int outSize() {
        return outSize;
    }

    public int inputCount() {
        return inSize;
    }

    public int outputCount() {
        return outSize;
    }

    public void copyFrom(PlaTable other) {
        Objects.requireNonNull(other, "other must not be null");
        rows.clear();
        inSize = other.inSize;
        outSize = other.outSize;
        inputNegations = other.inputNegations.clone();
        outputNegations = other.outputNegations.clone();
        for (final var otherRow : other.rows) {
            final var r = addTableRow();
            r.copyFrom(otherRow);
        }
    }

    public void resize(int newInSize, int newOutSize) {
        checkSizes(newInSize, newOutSize);
        inSize = newInSize;
        outSize = newOutSize;
        inputNegations = resizeBooleans(inputNegations, newInSize);
        outputNegations = resizeBooleans(outputNegations, newOutSize);
        for (final var r : rows) {
            r.truncate(inSize, outSize);
        }
    }

    public void setInSize(int sz) {
        resize(sz, outSize);
    }

    public void setOutSize(int sz) {
        resize(inSize, sz);
    }

    private static boolean[] resizeBooleans(boolean[] source, int size) {
        final var result = new boolean[size];
        if (source != null) {
            System.arraycopy(source, 0, result, 0, Math.min(size, source.length));
        }
        return result;
    }

    public Row addTableRow() {
        checkTermLimit(rows.size() + 1);
        final var r = new Row(inSize, outSize);
        rows.add(r);
        return r;
    }

    /** Inserts a new all-zero product term at {@code index}. */
    public Row insertTableRow(int index) {
        if (index < 0 || index > rows.size()) {
            throw new IndexOutOfBoundsException("term index out of range: " + index);
        }
        checkTermLimit(rows.size() + 1);
        final var r = new Row(inSize, outSize);
        rows.add(index, r);
        return r;
    }

    public void deleteTableRow(Row row) {
        rows.remove(row);
    }

    public Row deleteTableRow(int index) {
        final var removed = rows.remove(index);
        return removed;
    }

    public void clearRows() {
        rows.clear();
    }

    // ---------------------------------------------------------------------------------------------
    // Input/output negation (AND input polarity and OR/XOR output polarity)

    /** Returns whether output/array bit {@code index} (LSB-first) is negated. */
    public boolean inputNegated(int index) {
        checkBitIndex(index, inSize, "input");
        return inputNegations[index];
    }

    public void setInputNegated(int index, boolean negated) {
        checkBitIndex(index, inSize, "input");
        inputNegations[index] = negated;
    }

    public boolean outputNegated(int index) {
        checkBitIndex(index, outSize, "output");
        return outputNegations[index];
    }

    /** Sets the XOR polarity of output bit {@code index} (LSB-first). */
    public void setOutputNegated(int index, boolean negated) {
        checkBitIndex(index, outSize, "output");
        outputNegations[index] = negated;
    }

    public boolean[] inputNegations() {
        return inputNegations.clone();
    }

    public boolean[] outputNegations() {
        return outputNegations.clone();
    }

    /** Alias for the programmable output XOR array. */
    public boolean[] xorArray() {
        return outputNegations();
    }

    /** Sets all input negations from an LSB-first array. */
    public void setInputNegations(boolean[] values) {
        Objects.requireNonNull(values, "values must not be null");
        if (values.length != inSize) {
            throw new IllegalArgumentException(
                    "input negation count " + values.length + " does not match " + inSize);
        }
        inputNegations = values.clone();
    }

    public void setOutputNegations(boolean[] values) {
        Objects.requireNonNull(values, "values must not be null");
        if (values.length != outSize) {
            throw new IllegalArgumentException(
                    "output negation count " + values.length + " does not match " + outSize);
        }
        outputNegations = values.clone();
    }

    public boolean hasNegations() {
        for (final var b : inputNegations) {
            if (b) {
                return true;
            }
        }
        for (final var b : outputNegations) {
            if (b) {
                return true;
            }
        }
        return false;
    }

    private static void checkBitIndex(int index, int size, String kind) {
        if (index < 0 || index >= size) {
            throw new IndexOutOfBoundsException(kind + " bit out of range: " + index);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Cell editing

    /**
     * Sets an input cell using the MSB-left display column ({@code 0} is the leftmost character of
     * the standard string, i.e. bit {@code inSize - 1} in LSB-first storage).
     */
    public void setInputCell(int rowIndex, int displayColumn, char value) {
        final var row = requireRow(rowIndex);
        row.setDisplayInputBit(displayColumn, value);
    }

    public void setOutputCell(int rowIndex, int displayColumn, char value) {
        final var row = requireRow(rowIndex);
        row.setDisplayOutputBit(displayColumn, value);
    }

    public void setInputBit(int rowIndex, int bitIndex, char value) {
        requireRow(rowIndex).setInputBit(bitIndex, value);
    }

    public void setOutputBit(int rowIndex, int bitIndex, char value) {
        requireRow(rowIndex).setOutputBit(bitIndex, value);
    }

    public Row requireRow(int rowIndex) {
        if (rowIndex < 0 || rowIndex >= rows.size()) {
            throw new IndexOutOfBoundsException("term index out of range: " + rowIndex);
        }
        return rows.get(rowIndex);
    }

    // ---------------------------------------------------------------------------------------------
    // Evaluation

    private long applyInputNegations(long input) {
        var value = input;
        for (var i = 0; i < inSize; i++) {
            if (inputNegations[i]) {
                value ^= 1L << i;
            }
        }
        return value;
    }

    private long applyOutputNegations(long output) {
        var value = output;
        for (var i = 0; i < outSize; i++) {
            if (outputNegations[i]) {
                value ^= 1L << i;
            }
        }
        final var mask = outSize >= 64 ? -1L : (1L << outSize) - 1L;
        return value & mask;
    }

    /** First matching row value (LSB-first), with input/output polarity applied. */
    public long valueFor(long input) {
        final var transformed = applyInputNegations(input);
        var output = 0L;
        for (final var row : rows) {
            if (row.matches(transformed)) {
                output = row.getOutput();
                break;
            }
        }
        return applyOutputNegations(output);
    }

    public String commentFor(long input) {
        final var transformed = applyInputNegations(input);
        for (final var row : rows) {
            if (row.matches(transformed)) {
                return row.comment;
            }
        }
        return "n/a";
    }

    // ---------------------------------------------------------------------------------------------
    // Parsing and formatting

    /** Returns the canonical upstream text form, including metadata comments when negations exist. */
    public String toStandardString() {
        final var ret = new StringBuilder();
        if (hasAny(inputNegations)) {
            ret.append("# input_negations ").append(negationString(inputNegations)).append("\n");
        }
        if (hasAny(outputNegations)) {
            ret.append("# output_negations ").append(negationString(outputNegations)).append("\n");
        }
        for (final var r : rows) {
            ret.append(r.toStandardString()).append("\n");
        }
        return ret.toString();
    }

    /** Text form written by upstream {@code PlaTable.save}: header comment plus the table. */
    public String toFileString() {
        return "# Logisim PLA program table\n" + toStandardString();
    }

    private static boolean hasAny(boolean[] values) {
        for (final var b : values) {
            if (b) {
                return true;
            }
        }
        return false;
    }

    private static String negationString(boolean[] values) {
        final var sb = new StringBuilder(values.length);
        for (var i = values.length - 1; i >= 0; i--) {
            sb.append(values[i] ? '1' : '0');
        }
        return sb.toString();
    }

    private static boolean[] parseNegationString(String bits, int size, String kind,
            int lineNumber) {
        if (bits.length() != size) {
            throw new IllegalArgumentException("PLA " + kind + " negation width " + bits.length()
                    + " does not match " + size + " in metadata line " + lineNumber);
        }
        final var result = new boolean[size];
        for (var i = 0; i < size; i++) {
            final char ch = bits.charAt(size - 1 - i);
            if (ch != '0' && ch != '1') {
                throw new IllegalArgumentException("Invalid PLA " + kind + " negation bit '" + ch
                        + "' in metadata line " + lineNumber);
            }
            result[i] = ch == '1';
        }
        return result;
    }

    /** LaTeX tabular rendering of the product-term table (MSB on the left). */
    public String toLatex() {
        final var out = new StringBuilder();
        out.append("\\begin{center}\n");
        out.append("\\begin{tabular}{");
        for (var i = 0; i < inSize; i++) {
            out.append('c');
        }
        out.append('|');
        for (var i = 0; i < outSize; i++) {
            out.append('c');
        }
        out.append("}\n");
        for (var i = 0; i < inSize; i++) {
            if (i > 0) {
                out.append(" & ");
            }
            out.append("$I_").append(inSize - 1 - i).append('$');
        }
        for (var i = 0; i < outSize; i++) {
            out.append(" & $O_").append(outSize - 1 - i).append('$');
        }
        out.append(" \\\\\n\\hline\n");
        for (final var row : rows) {
            for (var i = 0; i < inSize; i++) {
                if (i > 0) {
                    out.append(" & ");
                }
                out.append(latexCell(row.inBits[inSize - 1 - i]));
            }
            for (var i = 0; i < outSize; i++) {
                out.append(" & ").append(latexCell(row.outBits[outSize - 1 - i]));
            }
            out.append(" \\\\\n");
        }
        out.append("\\end{tabular}\n\\end{center}");
        return out.toString();
    }

    private static String latexCell(char c) {
        if (c == '-') {
            return "$-$";
        }
        if (c == 'x' || c == 'X') {
            return "$x$";
        }
        return String.valueOf(c);
    }

    private static final class ParsedLine {
        String inBits;
        String outBits;
        String comment;
    }

    @Override
    public String toString() {
        return toStandardString();
    }

    /**
     * Parses the upstream {@code PlaTable.parse} text form with {@code inSize}/{@code outSize}
     * constraints. Unlike the upstream GUI parser this throws {@link IllegalArgumentException} on
     * malformed input instead of showing a dialog.
     */
    public static PlaTable parse(String str, int inSize, int outSize) {
        final var tt = new PlaTable(inSize, outSize, "PLA");
        parseInto(tt, str, true);
        return tt;
    }

    /** Parses a table whose dimensions are taken from the first row, defaulting to 2x2 if empty. */
    public static PlaTable parse(String str) {
        final var directives = new ArrayList<String[]>();
        final var lines = str == null ? new String[] {""} : str.split("\\r?\\n|\\r", -1);
        for (var i = 0; i < lines.length; i++) {
            final var directive = parseDirective(lines[i], i + 1);
            if (directive != null) {
                directives.add(directive);
                continue;
            }
            final var parsed = parseTableLine(lines[i], i + 1);
            if (parsed == null) {
                continue;
            }
            final var tt = new PlaTable(parsed.inBits.length(), parsed.outBits.length(), "PLA");
            appendParsedRow(tt, parsed, i + 1);
            for (var j = i + 1; j < lines.length; j++) {
                final var nextDirective = parseDirective(lines[j], j + 1);
                if (nextDirective != null) {
                    directives.add(nextDirective);
                    continue;
                }
                final var next = parseTableLine(lines[j], j + 1);
                if (next != null) {
                    appendParsedRow(tt, next, j + 1);
                }
            }
            applyDirectives(tt, directives);
            return tt;
        }
        final var empty = new PlaTable(2, 2, "PLA");
        applyDirectives(empty, directives);
        return empty;
    }

    private static void parseInto(PlaTable tt, String str, boolean strict) {
        final var directives = new ArrayList<String[]>();
        final var lines = str == null ? new String[] {""} : str.split("\\r?\\n|\\r", -1);
        for (var i = 0; i < lines.length; i++) {
            final var directive = parseDirective(lines[i], i + 1);
            if (directive != null) {
                directives.add(directive);
                continue;
            }
            final var parsed = parseTableLine(lines[i], i + 1);
            if (parsed == null) {
                continue;
            }
            if (parsed.inBits.length() != tt.inSize) {
                throw new IllegalArgumentException("PLA table line " + (i + 1)
                        + " input width " + parsed.inBits.length() + " does not match in_width "
                        + tt.inSize);
            }
            if (parsed.outBits.length() != tt.outSize) {
                throw new IllegalArgumentException("PLA table line " + (i + 1)
                        + " output width " + parsed.outBits.length() + " does not match out_width "
                        + tt.outSize);
            }
            appendParsedRow(tt, parsed, i + 1);
        }
        applyDirectives(tt, directives);
    }

    private static void applyDirectives(PlaTable tt, List<String[]> directives) {
        for (final var directive : directives) {
            final var kind = directive[0];
            final var bits = directive[1];
            final int line = Integer.parseInt(directive[2]);
            if ("input".equals(kind)) {
                tt.setInputNegations(parseNegationString(bits, tt.inSize, "input", line));
            } else {
                tt.setOutputNegations(parseNegationString(bits, tt.outSize, "output", line));
            }
        }
    }

    /**
     * Recognises {@code # input_negations bits} / {@code # output_negations bits} metadata. Other
     * comment lines return {@code null} and are ignored as ordinary comments.
     */
    private static String[] parseDirective(String rawLine, int lineNumber) {
        final var line = rawLine == null ? "" : rawLine.trim();
        if (!line.startsWith("#")) {
            return null;
        }
        final var body = line.substring(1).trim();
        final var lower = body.toLowerCase(Locale.ROOT);
        String kind = null;
        String rest = null;
        for (final var prefix : new String[] {"input_negations", "input-negations",
                "input negations", "negate_inputs", "negate-inputs", "negate_input"}) {
            if (lower.startsWith(prefix)) {
                kind = "input";
                rest = body.substring(prefix.length()).trim();
                break;
            }
        }
        if (kind == null) {
            for (final var prefix : new String[] {"output_negations", "output-negations",
                    "output negations", "negate_outputs", "negate-outputs", "negate_output"}) {
                if (lower.startsWith(prefix)) {
                    kind = "output";
                    rest = body.substring(prefix.length()).trim();
                    break;
                }
            }
        }
        if (kind == null) {
            return null;
        }
        if (rest.startsWith("=") || rest.startsWith(":")) {
            rest = rest.substring(1).trim();
        }
        if (rest.isEmpty()) {
            throw new IllegalArgumentException(
                    "Missing PLA " + kind + " negation bits on line " + lineNumber);
        }
        if (!rest.matches("[01]+")) {
            throw new IllegalArgumentException("Invalid PLA " + kind + " negation bits '" + rest
                    + "' on line " + lineNumber);
        }
        return new String[] {kind, rest, String.valueOf(lineNumber)};
    }

    private static ParsedLine parseTableLine(String rawLine, int lineNumber) {
        final var text = rawLine == null ? "" : rawLine;
        final var hash = text.indexOf('#');
        final var code = (hash >= 0 ? text.substring(0, hash) : text).trim();
        final var comment = hash >= 0 ? text.substring(hash + 1).trim() : "";
        if (code.isEmpty()) {
            return null;
        }
        final String inBits;
        final String outBits;
        if (code.contains("||")) {
            final var sep = code.indexOf("||");
            inBits = stripPlaSeparators(code.substring(0, sep));
            outBits = stripPlaSeparators(code.substring(sep + 1));
        } else {
            final var parts = code.split("\\s+");
            if (parts.length != 2) {
                throw new IllegalArgumentException(
                        "Invalid PLA table line " + lineNumber + ": '" + text + "'");
            }
            inBits = parts[0];
            outBits = parts[1];
        }
        if (inBits.isEmpty() || outBits.isEmpty()) {
            throw new IllegalArgumentException(
                    "Invalid PLA table line " + lineNumber + ": '" + text + "'");
        }
        validateBits(inBits, "input", lineNumber, text);
        validateBits(outBits, "output", lineNumber, text);
        final var parsed = new ParsedLine();
        parsed.inBits = inBits;
        parsed.outBits = outBits;
        parsed.comment = comment;
        return parsed;
    }

    private static void appendParsedRow(PlaTable tt, ParsedLine parsed, int lineNumber) {
        tt.checkTermLimit(tt.rows.size() + 1);
        final var r = tt.addTableRow();
        r.inBits = toLogicArray(parsed.inBits, "input", lineNumber, parsed.inBits);
        r.outBits = toLogicArray(parsed.outBits, "output", lineNumber, parsed.outBits);
        r.comment = parsed.comment;
    }

    private static String stripPlaSeparators(String text) {
        return text.replaceAll("[|\\s]", "").trim();
    }

    private static void validateBits(String bits, String kind, int lineNumber, String line) {
        for (var i = 0; i < bits.length(); i++) {
            final char ch = bits.charAt(i);
            if (!isValidBit(ch)) {
                throw new IllegalArgumentException("Invalid PLA " + kind + " bit '" + ch
                        + "' in table line " + lineNumber + ": '" + line + "'");
            }
        }
    }

    private static char[] toLogicArray(String bits, String kind, int lineNumber, String line) {
        final var result = new char[bits.length()];
        for (var i = 0; i < bits.length(); i++) {
            final char ch = bits.charAt(bits.length() - 1 - i);
            if (!isValidBit(ch)) {
                throw new IllegalArgumentException("Invalid PLA " + kind + " bit '" + ch
                        + "' in table line " + lineNumber + ": '" + line + "'");
            }
            result[i] = ch;
        }
        return result;
    }

    private static boolean isValidBit(char ch) {
        return ch == '0' || ch == '1' || ch == 'x' || ch == 'X' || ch == '-';
    }

    /** Validates dimensions, row widths, cell characters and the term limit. */
    public void validate() {
        checkSizes(inSize, outSize);
        if (inputNegations.length != inSize) {
            throw new IllegalArgumentException("input negation width mismatch");
        }
        if (outputNegations.length != outSize) {
            throw new IllegalArgumentException("output negation width mismatch");
        }
        checkTermLimit(rows.size());
        for (var i = 0; i < rows.size(); i++) {
            final var row = rows.get(i);
            if (row.inBits.length != inSize) {
                throw new IllegalArgumentException("PLA term " + (i + 1) + " input width "
                        + row.inBits.length + " does not match " + inSize);
            }
            if (row.outBits.length != outSize) {
                throw new IllegalArgumentException("PLA term " + (i + 1) + " output width "
                        + row.outBits.length + " does not match " + outSize);
            }
            for (final var ch : row.inBits) {
                if (!isValidBit(ch)) {
                    throw new IllegalArgumentException(
                            "Invalid PLA input bit '" + ch + "' in term " + (i + 1));
                }
            }
            for (final var ch : row.outBits) {
                if (!isValidBit(ch)) {
                    throw new IllegalArgumentException(
                            "Invalid PLA output bit '" + ch + "' in term " + (i + 1));
                }
            }
        }
    }

    /** Immutable list view used by read-only callers. */
    public List<Row> unmodifiableRows() {
        return Collections.unmodifiableList(rows);
    }

    /** A single product term (row) of the PLA table. */
    public static final class Row {
        public char[] inBits;
        public char[] outBits;
        public String comment = "";

        public Row(int inSize, int outSize) {
            inBits = new char[inSize];
            outBits = new char[outSize];
            Arrays.fill(inBits, ZERO);
            Arrays.fill(outBits, ZERO);
        }

        public void copyFrom(Row other) {
            System.arraycopy(other.inBits, 0, inBits, 0, inBits.length);
            System.arraycopy(other.outBits, 0, outBits, 0, outBits.length);
            comment = other.comment == null ? "" : other.comment;
        }

        public int inputSize() {
            return inBits.length;
        }

        public int outputSize() {
            return outBits.length;
        }

        /** Input cell by LSB-first bit index. */
        public char inputBit(int bitIndex) {
            checkBitIndex(bitIndex, inBits.length, "input");
            return inBits[bitIndex];
        }

        public void setInputBit(int bitIndex, char value) {
            checkBitIndex(bitIndex, inBits.length, "input");
            if (!isValidBit(value)) {
                throw new IllegalArgumentException("Invalid PLA input bit '" + value + "'");
            }
            inBits[bitIndex] = value;
        }

        public char outputBit(int bitIndex) {
            checkBitIndex(bitIndex, outBits.length, "output");
            return outBits[bitIndex];
        }

        public void setOutputBit(int bitIndex, char value) {
            checkBitIndex(bitIndex, outBits.length, "output");
            if (!isValidBit(value)) {
                throw new IllegalArgumentException("Invalid PLA output bit '" + value + "'");
            }
            outBits[bitIndex] = value;
        }

        /** Input cell by MSB-left display column. */
        public char displayInputBit(int column) {
            checkBitIndex(column, inBits.length, "input column");
            return inBits[inBits.length - 1 - column];
        }

        public void setDisplayInputBit(int column, char value) {
            checkBitIndex(column, inBits.length, "input column");
            if (!isValidBit(value)) {
                throw new IllegalArgumentException("Invalid PLA input bit '" + value + "'");
            }
            inBits[inBits.length - 1 - column] = value;
        }

        public char displayOutputBit(int column) {
            checkBitIndex(column, outBits.length, "output column");
            return outBits[outBits.length - 1 - column];
        }

        public void setDisplayOutputBit(int column, char value) {
            checkBitIndex(column, outBits.length, "output column");
            if (!isValidBit(value)) {
                throw new IllegalArgumentException("Invalid PLA output bit '" + value + "'");
            }
            outBits[outBits.length - 1 - column] = value;
        }

        /** Cycles an input cell 0 -> 1 -> x -> 0, as upstream {@code changeInBit}. */
        public char changeInBit(int i) {
            if (inBits[i] == ZERO) {
                inBits[i] = ONE;
            } else if (inBits[i] == ONE) {
                inBits[i] = DONTCARE;
            } else {
                inBits[i] = ZERO;
            }
            return inBits[i];
        }

        /** Cycles an output cell 0 -> 1 -> 0, as upstream {@code changeOutBit}. */
        public char changeOutBit(int i) {
            if (outBits[i] == ZERO) {
                outBits[i] = ONE;
            } else if (outBits[i] == ONE) {
                outBits[i] = ZERO;
            } else {
                outBits[i] = ONE;
            }
            return outBits[i];
        }

        /** Cycles an output cell through 0 -> 1 -> x -> 0 (editor convenience). */
        public char cycleOutputBit(int i) {
            if (outBits[i] == ZERO) {
                outBits[i] = ONE;
            } else if (outBits[i] == ONE) {
                outBits[i] = DONTCARE;
            } else {
                outBits[i] = ZERO;
            }
            return outBits[i];
        }

        public char cycleInputBit(int i) {
            if (inBits[i] == ZERO) {
                inBits[i] = ONE;
            } else if (inBits[i] == ONE) {
                inBits[i] = DONTCARE;
            } else {
                inBits[i] = ZERO;
            }
            return inBits[i];
        }

        void truncate(int newInSize, int newOutSize) {
            inBits = truncate(inBits, newInSize);
            outBits = truncate(outBits, newOutSize);
        }

        private static char[] truncate(char[] b, int n) {
            if (b.length == n) {
                return b;
            }
            final var a = new char[n];
            Arrays.fill(a, ZERO);
            System.arraycopy(b, 0, a, 0, Math.min(n, b.length));
            return a;
        }

        public String inputString() {
            return reversed(inBits);
        }

        public String outputString() {
            return reversed(outBits);
        }

        private static String reversed(char[] bits) {
            final var sb = new StringBuilder(bits.length);
            for (var i = bits.length - 1; i >= 0; i--) {
                sb.append(bits[i]);
            }
            return sb.toString();
        }

        @Override
        public String toString() {
            return toStandardString();
        }

        public String toStandardString() {
            var ret = inputString() + " " + outputString();
            if (comment != null && !comment.trim().isEmpty()) {
                ret += " # " + comment.trim();
            }
            return ret;
        }

        public boolean matches(long input) {
            var value = input;
            for (final var bit : inBits) {
                final long b = value & 1L;
                if ((bit == ONE && b != 1L) || (bit == ZERO && b != 0L)) {
                    return false;
                }
                value >>= 1;
            }
            return true;
        }

        public long getOutput() {
            var out = 0L;
            var bit = 1L;
            for (final var c : outBits) {
                if (c == ONE) {
                    out |= bit;
                }
                bit <<= 1;
            }
            return out;
        }
    }
}
