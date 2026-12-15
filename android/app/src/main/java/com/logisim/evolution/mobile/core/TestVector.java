package com.logisim.evolution.mobile.core;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Objects;

/**
 * Parsed Logisim-evolution test vector file.
 *
 * <p>Format follows upstream {@code data/TestVector.java}: {@code #} starts a comment to the end
 * of the line, blank lines are ignored, the first non-empty line is the header and remaining
 * lines are data rows. Header columns are pin/clock labels, optionally with a width
 * ({@code A[4]}), plus the special {@code <set>} and {@code <seq>} columns. Data cells accept
 * four-state values ({@code 0}, {@code 1}, {@code X}/{@code Z} unknown bits, {@code 0b}, {@code
 * 0x}, {@code 0o} and signed decimal), {@code <DC>} (don't care) and {@code <FLOAT>} (expected
 * floating/unknown).
 *
 * <p>Combinational rows use {@code <set>=0}, {@code <seq>=0}. Sequential rows use increasing
 * {@code <set>} numbers starting at 1 and increasing {@code <seq>} numbers within each set
 * starting at 1.
 */
public final class TestVector {

    public static final int MAX_WIDTH = 64;

    /** Thrown for malformed test vector text. */
    public static final class FormatException extends Exception {
        private final int lineNumber;

        public FormatException(int lineNumber, String message) {
            super(lineNumber > 0 ? "line " + lineNumber + ": " + message : message);
            this.lineNumber = lineNumber;
        }

        public FormatException(String message) {
            this(0, message);
        }

        /** 1-based source line number, or 0 when not tied to a line. */
        public int lineNumber() {
            return lineNumber;
        }
    }

    public enum CellKind {
        VALUE,
        DONT_CARE,
        FLOATING
    }

    public record Column(String name, int width) {
        public Column {
            if (name == null || name.isEmpty()) {
                throw new IllegalArgumentException("column name must not be empty");
            }
            if (width < 1 || width > MAX_WIDTH) {
                throw new IllegalArgumentException("invalid column width: " + width);
            }
        }
    }

    public static final class Cell {
        private final CellKind kind;
        private final Value value;
        private final String token;

        private Cell(CellKind kind, Value value, String token) {
            this.kind = Objects.requireNonNull(kind, "kind");
            this.value = Objects.requireNonNull(value, "value");
            this.token = token;
        }

        public CellKind kind() {
            return kind;
        }

        public boolean isDontCare() {
            return kind == CellKind.DONT_CARE;
        }

        public boolean isFloating() {
            return kind == CellKind.FLOATING;
        }

        /** Parsed value; unknown-width value for {@code <DC>} and {@code <FLOAT>}. */
        public Value value() {
            return value;
        }

        public String token() {
            return token;
        }
    }

    public static final class Row {
        private final int lineNumber;
        private final int setNumber;
        private final int seqNumber;
        private final List<Cell> cells;

        private Row(int lineNumber, int setNumber, int seqNumber, List<Cell> cells) {
            this.lineNumber = lineNumber;
            this.setNumber = setNumber;
            this.seqNumber = seqNumber;
            this.cells = Collections.unmodifiableList(cells);
        }

        /** 1-based source line number in the original text. */
        public int lineNumber() {
            return lineNumber;
        }

        public int setNumber() {
            return setNumber;
        }

        public int seqNumber() {
            return seqNumber;
        }

        public boolean combinational() {
            return seqNumber == 0;
        }

        public List<Cell> cells() {
            return cells;
        }

        public Cell cell(int columnIndex) {
            return cells.get(columnIndex);
        }
    }

    private final List<Column> columns;
    private final List<Row> rows;
    private final boolean hasSetColumn;
    private final boolean hasSeqColumn;
    private final int setColumnPosition;
    private final int seqColumnPosition;

    private TestVector(List<Column> columns, List<Row> rows, boolean hasSetColumn,
            boolean hasSeqColumn, int setColumnPosition, int seqColumnPosition) {
        this.columns = Collections.unmodifiableList(columns);
        this.rows = Collections.unmodifiableList(rows);
        this.hasSetColumn = hasSetColumn;
        this.hasSeqColumn = hasSeqColumn;
        this.setColumnPosition = setColumnPosition;
        this.seqColumnPosition = seqColumnPosition;
    }

    public List<Column> columns() {
        return columns;
    }

    public List<Row> rows() {
        return rows;
    }

    public boolean hasSetColumn() {
        return hasSetColumn;
    }

    public boolean hasSeqColumn() {
        return hasSeqColumn;
    }

    /** Position of {@code <set>} in the raw header, or -1 when absent. */
    public int setColumnPosition() {
        return setColumnPosition;
    }

    /** Position of {@code <seq>} in the raw header, or -1 when absent. */
    public int seqColumnPosition() {
        return seqColumnPosition;
    }

    public static TestVector parse(String text) throws FormatException {
        Objects.requireNonNull(text, "text must not be null");
        final var lines = text.split("\\r\\n|\\r|\\n", -1);
        final var headerTokens = new ArrayList<String>();
        final var headerLine = new int[1];
        var headerFound = false;
        var lineIndex = 0;
        for (; lineIndex < lines.length; lineIndex++) {
            final var stripped = stripComment(lines[lineIndex]).trim();
            if (stripped.isEmpty()) {
                continue;
            }
            headerTokens.addAll(List.of(stripped.split("\\s+")));
            headerLine[0] = lineIndex + 1;
            headerFound = true;
            lineIndex++;
            break;
        }
        if (!headerFound) {
            throw new FormatException("empty file");
        }

        final var columns = new ArrayList<Column>();
        var hasSet = false;
        var hasSeq = false;
        var setPos = -1;
        var seqPos = -1;
        final var headerKinds = new ArrayList<HeaderKind>();
        for (var i = 0; i < headerTokens.size(); i++) {
            final var token = headerTokens.get(i);
            final var upper = token.toUpperCase(Locale.ROOT);
            if ("<SET>".equals(upper)) {
                if (hasSet) {
                    throw new FormatException(headerLine[0], "duplicate <set> column");
                }
                hasSet = true;
                setPos = i;
                headerKinds.add(HeaderKind.SET);
            } else if ("<SEQ>".equals(upper)) {
                if (hasSeq) {
                    throw new FormatException(headerLine[0], "duplicate <seq> column");
                }
                hasSeq = true;
                seqPos = i;
                headerKinds.add(HeaderKind.SEQ);
            } else {
                final var column = parseColumn(token, headerLine[0]);
                for (final var existing : columns) {
                    if (existing.name().equals(column.name())) {
                        throw new FormatException(headerLine[0],
                                "duplicate column name: " + column.name());
                    }
                }
                columns.add(column);
                headerKinds.add(HeaderKind.PIN);
            }
        }
        if (columns.isEmpty()) {
            throw new FormatException(headerLine[0], "header contains no pin columns");
        }
        if (!hasSet && hasSeq) {
            throw new FormatException(headerLine[0],
                    "<seq> column requires a <set> column");
        }

        final var rows = new ArrayList<Row>();
        var lastSet = 0;
        var lastSeq = 0;
        for (; lineIndex < lines.length; lineIndex++) {
            final var lineNumber = lineIndex + 1;
            final var stripped = stripComment(lines[lineIndex]).trim();
            if (stripped.isEmpty()) {
                continue;
            }
            final var tokens = stripped.split("\\s+");
            if (tokens.length != headerTokens.size()) {
                throw new FormatException(lineNumber, "expected " + headerTokens.size()
                        + " values, found " + tokens.length);
            }
            var setNumber = 0;
            var seqNumber = 0;
            final var cells = new ArrayList<Cell>(columns.size());
            var pinIndex = 0;
            for (var tokenIndex = 0; tokenIndex < tokens.length; tokenIndex++) {
                final var kind = headerKinds.get(tokenIndex);
                final var token = tokens[tokenIndex];
                if (kind == HeaderKind.SET) {
                    setNumber = parseInteger(token, lineNumber, "<set>");
                    continue;
                }
                if (kind == HeaderKind.SEQ) {
                    seqNumber = parseInteger(token, lineNumber, "<seq>");
                    continue;
                }
                final var column = columns.get(pinIndex);
                cells.add(parseCell(token, column.width(), lineNumber));
                pinIndex++;
            }
            if (setNumber < 0) {
                throw new FormatException(lineNumber, "<set> must be non-negative: " + setNumber);
            }
            if (seqNumber < 0) {
                throw new FormatException(lineNumber, "<seq> must be non-negative: " + seqNumber);
            }
            if (setNumber == 0 && seqNumber != 0) {
                throw new FormatException(lineNumber,
                        "<set> is 0 but <seq> is " + seqNumber + ", expected 0");
            }
            if (setNumber != 0 && seqNumber == 0) {
                throw new FormatException(lineNumber,
                        "<set> is " + setNumber + " but <seq> is 0");
            }
            if (setNumber < lastSet) {
                throw new FormatException(lineNumber,
                        "<set> out of order: " + lastSet + " before " + setNumber);
            }
            if (setNumber == lastSet && setNumber > 0 && seqNumber <= lastSeq) {
                throw new FormatException(lineNumber,
                        "<seq> out of order in set " + setNumber + ": " + lastSeq
                                + " before " + seqNumber);
            }
            lastSet = setNumber;
            lastSeq = seqNumber;
            rows.add(new Row(lineNumber, setNumber, seqNumber, cells));
        }
        if (rows.isEmpty()) {
            throw new FormatException(headerLine[0], "test vector contains no data rows");
        }
        return new TestVector(columns, rows, hasSet, hasSeq, setPos, seqPos);
    }

    /** Reads UTF-8 test vector text from {@code input}; the caller owns the stream. */
    public static TestVector read(InputStream input) throws IOException, FormatException {
        Objects.requireNonNull(input, "input must not be null");
        final var buffer = new ByteArrayOutputStream();
        final var chunk = new byte[8192];
        int count;
        while ((count = input.read(chunk)) >= 0) {
            buffer.write(chunk, 0, count);
        }
        var text = new String(buffer.toByteArray(), StandardCharsets.UTF_8);
        if (!text.isEmpty() && text.charAt(0) == '\uFEFF') {
            text = text.substring(1);
        }
        return parse(text);
    }

    private enum HeaderKind {
        PIN,
        SET,
        SEQ
    }

    private static String stripComment(String line) {
        final var hash = line.indexOf('#');
        return hash >= 0 ? line.substring(0, hash) : line;
    }

    private static Column parseColumn(String token, int lineNumber) throws FormatException {
        final var open = token.indexOf('[');
        if (open < 0) {
            return new Column(token, 1);
        }
        final var close = token.indexOf(']');
        if (close != token.length() - 1 || open == 0 || close == open + 1) {
            throw new FormatException(lineNumber, "bad header spec: " + token);
        }
        final var name = token.substring(0, open);
        final int width;
        try {
            width = Integer.parseInt(token.substring(open + 1, close));
        } catch (NumberFormatException invalid) {
            throw new FormatException(lineNumber, "bad width in header: " + token);
        }
        if (width < 1 || width > MAX_WIDTH) {
            throw new FormatException(lineNumber,
                    "width must be between 1 and " + MAX_WIDTH + ": " + token);
        }
        return new Column(name, width);
    }

    private static int parseInteger(String token, int lineNumber, String columnName)
            throws FormatException {
        try {
            return Integer.parseInt(token);
        } catch (NumberFormatException invalid) {
            throw new FormatException(lineNumber,
                    "invalid " + columnName + " value: " + token);
        }
    }

    private static Cell parseCell(String token, int width, int lineNumber)
            throws FormatException {
        final var upper = token.toUpperCase(Locale.ROOT);
        if ("<DC>".equals(upper)) {
            return new Cell(CellKind.DONT_CARE, Value.unknown(width), token);
        }
        if ("<FLOAT>".equals(upper)) {
            return new Cell(CellKind.FLOATING, Value.unknown(width), token);
        }
        final var parsed = parseValue(token, width, lineNumber);
        return new Cell(CellKind.VALUE, parsed, token);
    }

    /**
     * Parses one Logisim log string into a {@link Value}. Bare strings of exactly {@code width}
     * characters are binary; other bare strings are signed decimal. Explicit {@code 0b}, {@code
     * 0o} and {@code 0x} prefixes select a radix. {@code X}/{@code Z} mark unknown bits in
     * non-decimal radixes.
     */
    public static Value parseValue(String token, int width, int lineNumber)
            throws FormatException {
        if (width < 1 || width > MAX_WIDTH) {
            throw new FormatException(lineNumber, "invalid column width: " + width);
        }
        final var cleaned = token.replace("_", "");
        if (cleaned.isEmpty()) {
            throw new FormatException(lineNumber, "empty value");
        }
        final var lower = cleaned.toLowerCase(Locale.ROOT);
        int radix;
        int offset = 0;
        if (lower.startsWith("0x")) {
            radix = 16;
            offset = 2;
        } else if (lower.startsWith("0o")) {
            radix = 8;
            offset = 2;
        } else if (lower.startsWith("0b")) {
            radix = 2;
            offset = 2;
        } else if (cleaned.length() == width) {
            radix = 2;
        } else {
            radix = 10;
        }
        if (radix == 10) {
            return parseDecimal(cleaned, width, token, lineNumber);
        }
        final var digits = cleaned.substring(offset);
        if (digits.isEmpty()) {
            throw new FormatException(lineNumber, "expected digits in \"" + token + "\"");
        }
        final var bitsPerDigit = switch (radix) {
            case 2 -> 1;
            case 8 -> 3;
            default -> 4;
        };
        if ((long) digits.length() * bitsPerDigit > width) {
            throw new FormatException(lineNumber, "too many bits in \"" + token
                    + "\" for width " + width);
        }
        final var signals = new Value.Signal[width];
        java.util.Arrays.fill(signals, Value.Signal.FALSE);
        final var maxDigits = (width + bitsPerDigit - 1) / bitsPerDigit;
        if (digits.length() > maxDigits) {
            throw new FormatException(lineNumber, "too many bits in \"" + token
                    + "\" for width " + width);
        }
        for (var i = 0; i < digits.length(); i++) {
            final var c = digits.charAt(digits.length() - 1 - i);
            final int digit;
            if (c == 'x' || c == 'X' || c == 'z' || c == 'Z') {
                digit = -1;
            } else {
                final var value = Character.digit(c, radix);
                if (value < 0) {
                    throw new FormatException(lineNumber, "unexpected character '" + c
                            + "' in \"" + token + "\"");
                }
                digit = value;
            }
            for (var bit = 0; bit < bitsPerDigit; bit++) {
                final var position = i * bitsPerDigit + bit;
                if (position >= width) {
                    if (digit >= 0 && ((digit >> bit) & 1) != 0) {
                        throw new FormatException(lineNumber, "too many bits in \"" + token
                                + "\" for width " + width);
                    }
                    continue;
                }
                if (digit < 0) {
                    signals[position] = Value.Signal.UNKNOWN;
                } else {
                    signals[position] = ((digit >> bit) & 1) != 0
                            ? Value.Signal.TRUE : Value.Signal.FALSE;
                }
            }
        }
        return valueFromSignals(signals);
    }

    private static Value parseDecimal(String cleaned, int width, String token, int lineNumber)
            throws FormatException {
        final var negative = cleaned.startsWith("-");
        final var digits = negative ? cleaned.substring(1) : cleaned;
        if (digits.isEmpty()) {
            throw new FormatException(lineNumber, "expected digits in \"" + token + "\"");
        }
        for (var i = 0; i < digits.length(); i++) {
            if (!Character.isDigit(digits.charAt(i))) {
                throw new FormatException(lineNumber, "unexpected character '"
                        + digits.charAt(i) + "' in \"" + token + "\"");
            }
        }
        final BigInteger magnitude;
        try {
            magnitude = new BigInteger(digits);
        } catch (NumberFormatException invalid) {
            throw new FormatException(lineNumber, "invalid number \"" + token + "\"");
        }
        final var signed = negative ? magnitude.negate() : magnitude;
        final var limit = BigInteger.ONE.shiftLeft(width - 1);
        if (negative) {
            if (signed.compareTo(limit.negate()) < 0) {
                throw new FormatException(lineNumber, "too many bits in \"" + token
                        + "\" for width " + width);
            }
        } else if (signed.compareTo(limit.subtract(BigInteger.ONE)) > 0) {
            throw new FormatException(lineNumber, "too many bits in \"" + token
                    + "\" for width " + width);
        }
        final var mask = BigInteger.ONE.shiftLeft(width).subtract(BigInteger.ONE);
        final var encoded = signed.and(mask);
        final var signals = new Value.Signal[width];
        for (var i = 0; i < width; i++) {
            signals[i] = encoded.testBit(i) ? Value.Signal.TRUE : Value.Signal.FALSE;
        }
        return valueFromSignals(signals);
    }

    private static Value valueFromSignals(Value.Signal[] signals) {
        var value = Value.known(signals.length, 0);
        for (var i = 0; i < signals.length; i++) {
            if (signals[i] != Value.Signal.FALSE) {
                value = value.set(i, signals[i]);
            }
        }
        return value;
    }
}
