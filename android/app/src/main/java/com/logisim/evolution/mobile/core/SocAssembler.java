package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/**
 * Line-oriented RV32IM assembler for the SoC RISC-V simulator.
 *
 * <p>Syntax summary:
 * <ul>
 *   <li>Comments start with {@code #}, {@code ;} or {@code //} and run to end of line.</li>
 *   <li>Labels are {@code name:} at the start of a line (optionally followed by code).</li>
 *   <li>Literals: decimal, {@code 0x} hex, {@code 0b} binary, optional sign.</li>
 *   <li>Expressions: {@code + - * / % << >> & | ^ ~} and parentheses, using labels/constants.</li>
 *   <li>Registers: {@code x0}..{@code x31} or ABI names ({@code zero, ra, sp, ..., t6}).</li>
 *   <li>Directives: {@code .org}, {@code .align}, {@code .word}, {@code .half}, {@code .byte},
 *       {@code .ascii}, {@code .asciz}, {@code .space}, {@code .equ}/{@code .set}.</li>
 *   <li>Pseudo-instructions: {@code li, la, mv, nop, j, jr, ret, call, tail, not, neg, seqz,
 *       snez, sltz, sgtz, beqz, bnez, blez, bgez, bltz, bgtz, bgt, ble, bgtu, bleu, csrr, csrw,
 *       csrs, csrc, csrwi, csrsi, csrci}.</li>
 * </ul>
 *
 * <p>Branch and {@code jal}/{@code j} targets are absolute addresses (a label or an address
 * expression); the assembler computes the PC-relative displacement. Loads/stores use
 * {@code offset(base)} where the offset is a signed 12-bit immediate. All instruction addresses
 * must be 4-byte aligned; data directives may be placed at any byte address.
 */
public final class SocAssembler {

    private static final int MAX_SOURCE_LENGTH = 4 * 1024 * 1024;

    private SocAssembler() {
    }

    /** One assembly diagnostic with 1-based line and column. */
    public static final class SocDiagnostic {
        public final int line;
        public final int column;
        public final String message;

        SocDiagnostic(int line, int column, String message) {
            this.line = line;
            this.column = column;
            this.message = message;
        }

        @Override
        public String toString() {
            return "line " + line + ":" + column + ": " + message;
        }
    }

    /** Maps a source line to the address range of the bytes it emitted. */
    public static final class SocLineMapEntry {
        public final int line;
        public final int address;
        public final int length;

        SocLineMapEntry(int line, int address, int length) {
            this.line = line;
            this.address = address;
            this.length = length;
        }
    }

    /** Result of assembling a source string. Immutable once returned. */
    public static final class SocAssemblyResult {
        private final int origin;
        private final int[] words;
        private final Map<Integer, Integer> memoryBytes;
        private final Map<String, Integer> labels;
        private final List<SocDiagnostic> errors;
        private final List<SocLineMapEntry> lineMap;
        private final List<String> sourceLines;

        SocAssemblyResult(int origin, int[] words, Map<Integer, Integer> memoryBytes,
                Map<String, Integer> labels, List<SocDiagnostic> errors,
                List<SocLineMapEntry> lineMap, List<String> sourceLines) {
            this.origin = origin;
            this.words = words;
            this.memoryBytes = Collections.unmodifiableMap(memoryBytes);
            this.labels = Collections.unmodifiableMap(labels);
            this.errors = Collections.unmodifiableList(errors);
            this.lineMap = Collections.unmodifiableList(lineMap);
            this.sourceLines = Collections.unmodifiableList(sourceLines);
        }

        public boolean ok() {
            return errors.isEmpty();
        }

        /** Load address of the first word in {@link #words()} (4-byte aligned). */
        public int origin() {
            return origin;
        }

        /** Word image covering origin..end; gaps between emitted bytes are zero-filled. */
        public int[] words() {
            return words.clone();
        }

        public int wordCount() {
            return words.length;
        }

        public int wordAt(int address) {
            final int index = (address - origin) >>> 2;
            if (((address - origin) & 3) != 0 || index < 0 || index >= words.length) {
                return 0;
            }
            return words[index];
        }

        /** Sparse emitted bytes keyed by absolute address. */
        public Map<Integer, Integer> memoryBytes() {
            return memoryBytes;
        }

        public Map<String, Integer> labels() {
            return labels;
        }

        public List<SocDiagnostic> errors() {
            return errors;
        }

        public List<SocLineMapEntry> lineMap() {
            return lineMap;
        }

        public List<String> sourceLines() {
            return sourceLines;
        }

        /** First error as an exception message-friendly string, or empty when ok. */
        public String errorSummary() {
            final StringBuilder builder = new StringBuilder();
            for (final SocDiagnostic diagnostic : errors) {
                if (builder.length() > 0) {
                    builder.append("; ");
                }
                builder.append(diagnostic);
            }
            return builder.toString();
        }

        /** CRC-32 (IEEE 802.3) over the emitted word image (little-endian bytes). */
        public int crc32() {
            int crc = 0xFFFFFFFF;
            for (final int word : words) {
                for (int shift = 0; shift < 32; shift += 8) {
                    crc ^= (word >>> shift) & 0xFF;
                    for (int bit = 0; bit < 8; bit++) {
                        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : crc >>> 1;
                    }
                }
            }
            return ~crc;
        }
    }

    /** Assembles with default initial address 0. */
    public static SocAssemblyResult assemble(String source) {
        return assemble(source, 0);
    }

    /** Assembles starting at {@code defaultOrigin}; never throws for source errors. */
    public static SocAssemblyResult assemble(String source, int defaultOrigin) {
        final String text = source == null ? "" : source;
        final List<SocDiagnostic> errors = new ArrayList<>();
        final List<String> sourceLines = new ArrayList<>();
        if (text.length() > MAX_SOURCE_LENGTH) {
            errors.add(new SocDiagnostic(1, 1, "Source exceeds maximum length"));
            return new SocAssemblyResult(defaultOrigin & ~3, new int[0], new TreeMap<>(),
                    new LinkedHashMap<>(), errors, new ArrayList<>(), sourceLines);
        }
        String[] splitLines = text.split("\r?\n", -1);
        if (splitLines.length == 1 && splitLines[0].isEmpty()) {
            splitLines = new String[0];
        }
        for (final String line : splitLines) {
            sourceLines.add(line);
        }

        final Map<String, Integer> labels = new LinkedHashMap<>();
        final Map<String, Long> constants = new LinkedHashMap<>();
        final List<Statement> statements = new ArrayList<>();
        final int startOrigin = defaultOrigin & ~3;
        int address = startOrigin;

        // Pass 1: parse structure, collect labels/constants, choose instruction sizes.
        for (int lineIndex = 0; lineIndex < sourceLines.size(); lineIndex++) {
            final int lineNumber = lineIndex + 1;
            final String rawLine = sourceLines.get(lineIndex);
            try {
                final String line = stripComment(rawLine);
                final ParsedLine parsed = parseLine(line);
                for (final String label : parsed.labels) {
                    validateLabel(label, lineNumber);
                    if (labels.containsKey(label) || constants.containsKey(label)) {
                        errors.add(new SocDiagnostic(lineNumber, 1,
                                "Duplicate symbol '" + label + "'"));
                    } else {
                        labels.put(label, address);
                    }
                }
                if (parsed.mnemonic.isEmpty()) {
                    continue;
                }
                final String mnemonic = parsed.mnemonic.toLowerCase(Locale.ROOT);
                if (mnemonic.startsWith(".")) {
                    final Statement statement = new Statement(lineNumber, address, 0,
                            Statement.Kind.DIRECTIVE, mnemonic, parsed.operands, rawLine);
                    applyDirectivePass1(statement, address, labels, constants, errors);
                    statements.add(statement);
                    address = statement.address + statement.size;
                } else {
                    final int size = instructionSize(mnemonic, parsed.operands, labels, constants,
                            lineNumber, errors);
                    if ((address & 3) != 0) {
                        errors.add(new SocDiagnostic(lineNumber, 1,
                                "Instruction address 0x" + Integer.toHexString(address)
                                        + " is not 4-byte aligned"));
                    }
                    final Statement statement = new Statement(lineNumber, address, size,
                            Statement.Kind.INSTRUCTION, mnemonic, parsed.operands, rawLine);
                    statements.add(statement);
                    address += size * 4;
                }
            } catch (AsmException exception) {
                errors.add(new SocDiagnostic(lineNumber, exception.column, exception.getMessage()));
            }
        }

        // Pass 2: encode bytes.
        final TreeMap<Integer, Integer> bytes = new TreeMap<>();
        final List<SocLineMapEntry> lineMap = new ArrayList<>();
        for (final Statement statement : statements) {
            try {
                if (statement.kind == Statement.Kind.DIRECTIVE) {
                    emitDirectivePass2(statement, labels, constants, bytes);
                    if (statement.size > 0) {
                        lineMap.add(new SocLineMapEntry(statement.line, statement.address,
                                statement.size));
                    }
                } else {
                    final int[] encoded = encodeInstruction(statement, labels, constants);
                    if (encoded.length != statement.size) {
                        throw new AsmException(1, "Internal size mismatch for '"
                                + statement.mnemonic + "'");
                    }
                    for (int i = 0; i < encoded.length; i++) {
                        final int instructionAddress = statement.address + i * 4;
                        final int word = encoded[i];
                        for (int b = 0; b < 4; b++) {
                            bytes.put(instructionAddress + b, (word >>> (b * 8)) & 0xFF);
                        }
                    }
                    if (encoded.length > 0) {
                        lineMap.add(new SocLineMapEntry(statement.line, statement.address,
                                encoded.length * 4));
                    }
                }
            } catch (AsmException exception) {
                errors.add(new SocDiagnostic(statement.line, exception.column,
                        exception.getMessage()));
            } catch (RuntimeException exception) {
                errors.add(new SocDiagnostic(statement.line, 1,
                        "Internal assembler error: " + exception.getMessage()));
            }
        }

        int origin = startOrigin;
        int[] words = new int[0];
        if (!bytes.isEmpty()) {
            final int min = bytes.firstKey();
            final int max = bytes.lastKey();
            origin = min & ~3;
            final int end = (max + 4) & ~3;
            if (end < origin) {
                errors.add(new SocDiagnostic(1, 1, "Address range overflow"));
            } else {
                final int count = (end - origin) / 4;
                words = new int[count];
                for (int i = 0; i < count; i++) {
                    int word = 0;
                    for (int b = 0; b < 4; b++) {
                        final Integer value = bytes.get(origin + i * 4 + b);
                        if (value != null) {
                            word |= (value & 0xFF) << (b * 8);
                        }
                    }
                    words[i] = word;
                }
            }
        }
        final Map<String, Integer> sortedLabels = new TreeMap<>(labels);
        return new SocAssemblyResult(origin, words, bytes, sortedLabels, errors, lineMap,
                sourceLines);
    }

    /** Assembles and throws IllegalArgumentException when diagnostics are present. */
    public static SocAssemblyResult assembleOrThrow(String source) {
        final SocAssemblyResult result = assemble(source);
        if (!result.ok()) {
            throw new IllegalArgumentException(result.errorSummary());
        }
        return result;
    }

    // ---------------------------------------------------------------------------------------------
    // Parsing helpers

    private static final class AsmException extends Exception {
        private static final long serialVersionUID = 1L;
        final int column;

        AsmException(int column, String message) {
            super(message);
            this.column = column;
        }
    }

    private static final class UnresolvedSymbol extends RuntimeException {
        private static final long serialVersionUID = 1L;

        UnresolvedSymbol(String name) {
            super(name);
        }
    }

    private static final class ParsedLine {
        final List<String> labels = new ArrayList<>();
        String mnemonic = "";
        final List<String> operands = new ArrayList<>();
    }

    private static final class Statement {
        enum Kind { INSTRUCTION, DIRECTIVE }

        final int line;
        int address;
        int size;
        final Kind kind;
        final String mnemonic;
        final List<String> operands;
        final String rawLine;

        Statement(int line, int address, int size, Kind kind, String mnemonic,
                List<String> operands, String rawLine) {
            this.line = line;
            this.address = address;
            this.size = size;
            this.kind = kind;
            this.mnemonic = mnemonic;
            this.operands = operands;
            this.rawLine = rawLine;
        }
    }

    private static String stripComment(String line) {
        boolean inString = false;
        boolean inChar = false;
        for (int i = 0; i < line.length(); i++) {
            final char c = line.charAt(i);
            if (inString) {
                if (c == '\\' && i + 1 < line.length()) {
                    i++;
                } else if (c == '"') {
                    inString = false;
                }
                continue;
            }
            if (inChar) {
                if (c == '\\' && i + 1 < line.length()) {
                    i++;
                } else if (c == '\'') {
                    inChar = false;
                }
                continue;
            }
            if (c == '"') {
                inString = true;
            } else if (c == '\'') {
                inChar = true;
            } else if (c == '#' || c == ';') {
                return line.substring(0, i);
            } else if (c == '/' && i + 1 < line.length() && line.charAt(i + 1) == '/') {
                return line.substring(0, i);
            }
        }
        return line;
    }

    private static ParsedLine parseLine(String line) throws AsmException {
        final ParsedLine result = new ParsedLine();
        String rest = line.trim();
        while (!rest.isEmpty()) {
            final int colon = labelColonIndex(rest);
            if (colon <= 0) {
                break;
            }
            final String label = rest.substring(0, colon).trim();
            result.labels.add(label);
            rest = rest.substring(colon + 1).trim();
        }
        if (rest.isEmpty()) {
            return result;
        }
        final int whitespace = firstWhitespace(rest);
        if (whitespace < 0) {
            result.mnemonic = rest;
        } else {
            result.mnemonic = rest.substring(0, whitespace);
            final String operandsText = rest.substring(whitespace).trim();
            if (!operandsText.isEmpty()) {
                result.operands.addAll(splitOperands(operandsText));
            }
        }
        return result;
    }

    private static int labelColonIndex(String text) {
        final char first = text.charAt(0);
        if (!(Character.isLetter(first) || first == '_' || first == '.' || first == '$')) {
            return -1;
        }
        for (int i = 1; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (c == ':') {
                return i;
            }
            if (!(Character.isLetterOrDigit(c) || c == '_' || c == '.' || c == '$')) {
                return -1;
            }
        }
        return -1;
    }

    private static int firstWhitespace(String text) {
        for (int i = 0; i < text.length(); i++) {
            if (Character.isWhitespace(text.charAt(i))) {
                return i;
            }
        }
        return -1;
    }

    private static void validateLabel(String label, int line) throws AsmException {
        if (label.isEmpty()) {
            throw new AsmException(1, "Empty label");
        }
        final char first = label.charAt(0);
        if (!(Character.isLetter(first) || first == '_' || first == '$')) {
            throw new AsmException(1, "Invalid label '" + label + "'");
        }
        for (int i = 1; i < label.length(); i++) {
            final char c = label.charAt(i);
            if (!(Character.isLetterOrDigit(c) || c == '_' || c == '$')) {
                throw new AsmException(1, "Invalid label '" + label + "'");
            }
        }
        if (SocInstructionSet.tryParseRegister(label) >= 0
                || SocInstructionSet.lookup(label) != null
                || SocInstructionSet.csrTable().containsKey(label.toLowerCase(Locale.ROOT))) {
            throw new AsmException(1, "Label '" + label + "' conflicts with a register, opcode or CSR name");
        }
    }

    private static List<String> splitOperands(String text) throws AsmException {
        final List<String> result = new ArrayList<>();
        final StringBuilder current = new StringBuilder();
        int depth = 0;
        boolean inString = false;
        boolean inChar = false;
        for (int i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (inString) {
                current.append(c);
                if (c == '\\' && i + 1 < text.length()) {
                    current.append(text.charAt(++i));
                } else if (c == '"') {
                    inString = false;
                }
                continue;
            }
            if (inChar) {
                current.append(c);
                if (c == '\\' && i + 1 < text.length()) {
                    current.append(text.charAt(++i));
                } else if (c == '\'') {
                    inChar = false;
                }
                continue;
            }
            if (c == '"') {
                inString = true;
                current.append(c);
            } else if (c == '\'') {
                inChar = true;
                current.append(c);
            } else if (c == '(') {
                depth++;
                current.append(c);
            } else if (c == ')') {
                depth--;
                if (depth < 0) {
                    throw new AsmException(i + 1, "Unmatched ')'");
                }
                current.append(c);
            } else if (c == ',' && depth == 0) {
                final String operand = current.toString().trim();
                if (operand.isEmpty()) {
                    throw new AsmException(i + 1, "Empty operand");
                }
                result.add(operand);
                current.setLength(0);
            } else {
                current.append(c);
            }
        }
        if (inString || inChar) {
            throw new AsmException(text.length(), "Unterminated string or character literal");
        }
        if (depth != 0) {
            throw new AsmException(text.length(), "Unmatched '('");
        }
        final String operand = current.toString().trim();
        if (!operand.isEmpty()) {
            result.add(operand);
        }
        return result;
    }

    // ---------------------------------------------------------------------------------------------
    // Expression evaluation

    private static final class ExprParser {
        private final String text;
        private final Map<String, Integer> labels;
        private final Map<String, Long> constants;
        private int pos;

        ExprParser(String text, Map<String, Integer> labels, Map<String, Long> constants) {
            this.text = text;
            this.labels = labels;
            this.constants = constants;
        }

        long parse() throws AsmException {
            skipSpace();
            if (pos >= text.length()) {
                throw new AsmException(pos + 1, "Expected expression");
            }
            final long value = parseBitOr();
            skipSpace();
            if (pos < text.length()) {
                throw new AsmException(pos + 1,
                        "Unexpected character '" + text.charAt(pos) + "' in expression");
            }
            return value;
        }

        private void skipSpace() {
            while (pos < text.length() && Character.isWhitespace(text.charAt(pos))) {
                pos++;
            }
        }

        private long parseBitOr() throws AsmException {
            long value = parseBitXor();
            while (true) {
                skipSpace();
                if (pos < text.length() && text.charAt(pos) == '|') {
                    pos++;
                    value |= parseBitXor();
                } else {
                    return value;
                }
            }
        }

        private long parseBitXor() throws AsmException {
            long value = parseBitAnd();
            while (true) {
                skipSpace();
                if (pos < text.length() && text.charAt(pos) == '^') {
                    pos++;
                    value ^= parseBitAnd();
                } else {
                    return value;
                }
            }
        }

        private long parseBitAnd() throws AsmException {
            long value = parseShift();
            while (true) {
                skipSpace();
                if (pos < text.length() && text.charAt(pos) == '&') {
                    pos++;
                    value &= parseShift();
                } else {
                    return value;
                }
            }
        }

        private long parseShift() throws AsmException {
            long value = parseAdd();
            while (true) {
                skipSpace();
                if (peek("<<")) {
                    pos += 2;
                    value <<= (int) (parseAdd() & 63);
                } else if (peek(">>")) {
                    pos += 2;
                    value >>= (int) (parseAdd() & 63);
                } else {
                    return value;
                }
            }
        }

        private boolean peek(String token) {
            return text.startsWith(token, pos);
        }

        private long parseAdd() throws AsmException {
            long value = parseMul();
            while (true) {
                skipSpace();
                if (pos < text.length() && text.charAt(pos) == '+') {
                    pos++;
                    value += parseMul();
                } else if (pos < text.length() && text.charAt(pos) == '-') {
                    pos++;
                    value -= parseMul();
                } else {
                    return value;
                }
            }
        }

        private long parseMul() throws AsmException {
            long value = parseUnary();
            while (true) {
                skipSpace();
                if (pos < text.length() && text.charAt(pos) == '*') {
                    pos++;
                    value *= parseUnary();
                } else if (pos < text.length() && text.charAt(pos) == '/') {
                    pos++;
                    final long divisor = parseUnary();
                    if (divisor == 0) {
                        throw new AsmException(pos, "Division by zero in expression");
                    }
                    value /= divisor;
                } else if (pos < text.length() && text.charAt(pos) == '%') {
                    pos++;
                    final long divisor = parseUnary();
                    if (divisor == 0) {
                        throw new AsmException(pos, "Division by zero in expression");
                    }
                    value %= divisor;
                } else {
                    return value;
                }
            }
        }

        private long parseUnary() throws AsmException {
            skipSpace();
            if (pos >= text.length()) {
                throw new AsmException(pos + 1, "Expected expression");
            }
            final char c = text.charAt(pos);
            if (c == '+') {
                pos++;
                return parseUnary();
            }
            if (c == '-') {
                pos++;
                return -parseUnary();
            }
            if (c == '~') {
                pos++;
                return ~parseUnary();
            }
            return parsePrimary();
        }

        private long parsePrimary() throws AsmException {
            skipSpace();
            if (pos >= text.length()) {
                throw new AsmException(pos + 1, "Expected expression");
            }
            final char c = text.charAt(pos);
            if (c == '(') {
                final int start = pos;
                pos++;
                final long value = parseBitOr();
                skipSpace();
                if (pos >= text.length() || text.charAt(pos) != ')') {
                    throw new AsmException(start + 1, "Unmatched '('");
                }
                pos++;
                return value;
            }
            if (c == '\'') {
                pos++;
                if (pos >= text.length()) {
                    throw new AsmException(pos + 1, "Unterminated character literal");
                }
                char value = text.charAt(pos++);
                if (value == '\\') {
                    value = parseEscape();
                }
                if (pos >= text.length() || text.charAt(pos) != '\'') {
                    throw new AsmException(pos + 1, "Unterminated character literal");
                }
                pos++;
                return value;
            }
            if (Character.isDigit(c)) {
                final int start = pos;
                while (pos < text.length()
                        && (Character.isLetterOrDigit(text.charAt(pos)) || text.charAt(pos) == '_')) {
                    pos++;
                }
                final String token = text.substring(start, pos).replace("_", "");
                return parseNumber(token, start + 1);
            }
            if (Character.isLetter(c) || c == '_' || c == '.' || c == '$') {
                final int start = pos;
                while (pos < text.length()) {
                    final char ch = text.charAt(pos);
                    if (Character.isLetterOrDigit(ch) || ch == '_' || ch == '.' || ch == '$') {
                        pos++;
                    } else {
                        break;
                    }
                }
                final String name = text.substring(start, pos);
                final Long constant = constants.get(name);
                if (constant != null) {
                    return constant;
                }
                final Integer label = labels.get(name);
                if (label != null) {
                    return label & 0xFFFFFFFFL;
                }
                throw new UnresolvedSymbol(name);
            }
            throw new AsmException(pos + 1, "Unexpected character '" + c + "' in expression");
        }

        private char parseEscape() throws AsmException {
            if (pos >= text.length()) {
                throw new AsmException(pos + 1, "Bad escape sequence");
            }
            final char c = text.charAt(pos++);
            switch (c) {
                case 'n': return '\n';
                case 't': return '\t';
                case 'r': return '\r';
                case '0': return '\0';
                case '\\': return '\\';
                case '\'': return '\'';
                case '"': return '"';
                default:
                    throw new AsmException(pos, "Unknown escape sequence '\\" + c + "'");
            }
        }

        private long parseNumber(String token, int column) throws AsmException {
            try {
                if (token.startsWith("0x") || token.startsWith("0X")) {
                    return Long.parseLong(token.substring(2), 16);
                }
                if (token.startsWith("0b") || token.startsWith("0B")) {
                    return Long.parseLong(token.substring(2), 2);
                }
                return Long.parseLong(token, 10);
            } catch (NumberFormatException exception) {
                throw new AsmException(column, "Invalid number '" + token + "'");
            }
        }
    }

    private static long evalExpr(String expr, Map<String, Integer> labels,
            Map<String, Long> constants) throws AsmException {
        try {
            return new ExprParser(expr.trim(), labels, constants).parse();
        } catch (UnresolvedSymbol exception) {
            throw new AsmException(1, "Unknown symbol '" + exception.getMessage() + "'");
        }
    }

    private static String[] parseMemoryOperand(String operand) throws AsmException {
        final String text = operand.trim();
        if (!text.endsWith(")")) {
            throw new AsmException(1, "Expected memory operand of form offset(base), got '"
                    + operand + "'");
        }
        int depth = 0;
        int open = -1;
        for (int i = text.length() - 1; i >= 0; i--) {
            final char c = text.charAt(i);
            if (c == ')') {
                depth++;
            } else if (c == '(') {
                depth--;
                if (depth == 0) {
                    open = i;
                    break;
                }
            }
        }
        if (open < 0) {
            throw new AsmException(1, "Unmatched ')' in memory operand '" + operand + "'");
        }
        final String baseText = text.substring(open + 1, text.length() - 1).trim();
        if (SocInstructionSet.tryParseRegister(baseText) < 0) {
            throw new AsmException(1, "Invalid base register '" + baseText + "'");
        }
        final String offsetText = text.substring(0, open).trim();
        return new String[] {offsetText.isEmpty() ? "0" : offsetText, baseText};
    }

    // ---------------------------------------------------------------------------------------------
    // Pass 1 sizing and directives

    private static int instructionSize(String mnemonic, List<String> operands,
            Map<String, Integer> labels, Map<String, Long> constants, int line,
            List<SocDiagnostic> errors) throws AsmException {
        final SocInstructionSet.Instruction base = SocInstructionSet.lookup(mnemonic);
        if (base != null) {
            return 1;
        }
        switch (mnemonic) {
            case "li": {
                if (operands.size() != 2) {
                    throw new AsmException(1, "li expects 2 operands: rd, imm");
                }
                try {
                    final long value = evalExpr(operands.get(1), labels, constants);
                    return fitsSigned(value, 12) ? 1 : 2;
                } catch (AsmException exception) {
                    if (exception.getMessage() != null
                            && exception.getMessage().startsWith("Unknown symbol")) {
                        return 2;
                    }
                    throw exception;
                }
            }
            case "la":
            case "call":
            case "tail":
                return 2;
            case "mv":
            case "nop":
            case "j":
            case "jr":
            case "ret":
            case "not":
            case "neg":
            case "seqz":
            case "snez":
            case "sltz":
            case "sgtz":
            case "beqz":
            case "bnez":
            case "blez":
            case "bgez":
            case "bltz":
            case "bgtz":
            case "bgt":
            case "ble":
            case "bgtu":
            case "bleu":
            case "csrr":
            case "csrw":
            case "csrs":
            case "csrc":
            case "csrwi":
            case "csrsi":
            case "csrci":
                return 1;
            default:
                throw new AsmException(1, "Unknown instruction or directive '" + mnemonic + "'");
        }
    }

    private static boolean fitsSigned(long value, int bits) {
        final long min = -(1L << (bits - 1));
        final long max = (1L << (bits - 1)) - 1;
        return value >= min && value <= max;
    }

    private static void applyDirectivePass1(Statement statement, int address,
            Map<String, Integer> labels, Map<String, Long> constants,
            List<SocDiagnostic> errors) throws AsmException {
        final List<String> operands = statement.operands;
        switch (statement.mnemonic) {
            case ".org": {
                if (operands.size() != 1) {
                    throw new AsmException(1, ".org expects one address expression");
                }
                final long value = evalExpr(operands.get(0), labels, constants);
                if (value < 0 || value > 0x7FFFFFFCL) {
                    throw new AsmException(1, ".org address out of supported range 0..0x7FFFFFFC: " + value);
                }
                if (value < address) {
                    throw new AsmException(1, ".org 0x" + Long.toHexString(value)
                            + " moves backwards from 0x" + Integer.toHexString(address));
                }
                statement.address = (int) value;
                statement.size = 0;
                return;
            }
            case ".equ":
            case ".set": {
                if (operands.size() != 2) {
                    throw new AsmException(1, statement.mnemonic + " expects name, value");
                }
                final String name = operands.get(0).trim();
                validateLabel(name, statement.line);
                if (labels.containsKey(name) || constants.containsKey(name)) {
                    throw new AsmException(1, "Duplicate symbol '" + name + "'");
                }
                final long value = evalExpr(operands.get(1), labels, constants);
                constants.put(name, value);
                statement.size = 0;
                statement.address = address;
                return;
            }
            case ".word":
            case ".half":
            case ".byte": {
                final int width = statement.mnemonic.equals(".word") ? 4
                        : (statement.mnemonic.equals(".half") ? 2 : 1);
                if (operands.isEmpty()) {
                    throw new AsmException(1, statement.mnemonic + " requires at least one value");
                }
                statement.address = address;
                statement.size = operands.size() * width;
                return;
            }
            case ".space": {
                if (operands.size() != 1) {
                    throw new AsmException(1, ".space expects one byte count");
                }
                final long count = evalExpr(operands.get(0), labels, constants);
                if (count < 0 || count > MAX_SOURCE_LENGTH) {
                    throw new AsmException(1, ".space size out of range: " + count);
                }
                statement.address = address;
                statement.size = (int) count;
                return;
            }
            case ".align": {
                if (operands.size() != 1) {
                    throw new AsmException(1, ".align expects a power-of-two exponent");
                }
                final long exponent = evalExpr(operands.get(0), labels, constants);
                if (exponent < 0 || exponent > 16) {
                    throw new AsmException(1, ".align exponent out of range 0..16: " + exponent);
                }
                final int alignment = 1 << (int) exponent;
                final int padding = (alignment - (address & (alignment - 1))) & (alignment - 1);
                statement.address = address;
                statement.size = padding;
                return;
            }
            case ".ascii":
            case ".asciz": {
                if (operands.size() != 1) {
                    throw new AsmException(1, statement.mnemonic + " expects one quoted string");
                }
                final byte[] data = decodeString(operands.get(0), statement.mnemonic.equals(".asciz"));
                statement.address = address;
                statement.size = data.length;
                return;
            }
            default:
                throw new AsmException(1, "Unknown directive '" + statement.mnemonic + "'");
        }
    }

    private static byte[] decodeString(String operand, boolean zeroTerminate) throws AsmException {
        final String text = operand.trim();
        if (text.length() < 2 || text.charAt(0) != '"'
                || text.charAt(text.length() - 1) != '"') {
            throw new AsmException(1, "Expected quoted string, got '" + operand + "'");
        }
        final List<Integer> values = new ArrayList<>();
        for (int i = 1; i < text.length() - 1; i++) {
            char c = text.charAt(i);
            if (c == '\\') {
                i++;
                if (i >= text.length() - 1) {
                    throw new AsmException(1, "Bad escape in string literal");
                }
                final char esc = text.charAt(i);
                switch (esc) {
                    case 'n': values.add((int) '\n'); break;
                    case 't': values.add((int) '\t'); break;
                    case 'r': values.add((int) '\r'); break;
                    case '0': values.add(0); break;
                    case '\\': values.add((int) '\\'); break;
                    case '"': values.add((int) '"'); break;
                    case 'x': {
                        if (i + 2 >= text.length()) {
                            throw new AsmException(1, "Bad \\x escape in string literal");
                        }
                        final String hex = text.substring(i + 1, i + 3);
                        try {
                            values.add(Integer.parseInt(hex, 16));
                        } catch (NumberFormatException exception) {
                            throw new AsmException(1, "Bad \\x escape in string literal");
                        }
                        i += 2;
                        break;
                    }
                    default:
                        throw new AsmException(1, "Unknown escape '\\" + esc + "' in string literal");
                }
            } else {
                if (c > 0xFF) {
                    throw new AsmException(1, "Non-byte character in string literal");
                }
                values.add((int) c);
            }
        }
        if (zeroTerminate) {
            values.add(0);
        }
        final byte[] data = new byte[values.size()];
        for (int i = 0; i < data.length; i++) {
            data[i] = (byte) (values.get(i) & 0xFF);
        }
        return data;
    }

    // ---------------------------------------------------------------------------------------------
    // Pass 2 emission

    private static void emitDirectivePass2(Statement statement, Map<String, Integer> labels,
            Map<String, Long> constants, Map<Integer, Integer> bytes) throws AsmException {
        final List<String> operands = statement.operands;
        switch (statement.mnemonic) {
            case ".org":
            case ".equ":
            case ".set":
                return;
            case ".word":
            case ".half":
            case ".byte": {
                final int width = statement.mnemonic.equals(".word") ? 4
                        : (statement.mnemonic.equals(".half") ? 2 : 1);
                int offset = 0;
                for (final String operand : operands) {
                    final long value = evalExpr(operand, labels, constants);
                    final long min = width == 4 ? -0x80000000L : (width == 2 ? -32768L : -128L);
                    final long max = width == 4 ? 0xFFFFFFFFL : (width == 2 ? 0xFFFFL : 0xFFL);
                    if (value < min || value > max) {
                        throw new AsmException(1, "Value " + value + " does not fit in "
                                + (width * 8) + " bits: " + operand);
                    }
                    for (int b = 0; b < width; b++) {
                        bytes.put(statement.address + offset + b, (int) ((value >>> (b * 8)) & 0xFF));
                    }
                    offset += width;
                }
                return;
            }
            case ".space":
            case ".align": {
                for (int i = 0; i < statement.size; i++) {
                    bytes.put(statement.address + i, 0);
                }
                return;
            }
            case ".ascii":
            case ".asciz": {
                final byte[] data = decodeString(operands.get(0), statement.mnemonic.equals(".asciz"));
                for (int i = 0; i < data.length; i++) {
                    bytes.put(statement.address + i, data[i] & 0xFF);
                }
                return;
            }
            default:
                throw new AsmException(1, "Unknown directive '" + statement.mnemonic + "'");
        }
    }

    private static final class RegOperand {
        final int index;
        final int column;

        RegOperand(int index, int column) {
            this.index = index;
            this.column = column;
        }
    }

    private static RegOperand reg(String token) throws AsmException {
        final int index = SocInstructionSet.tryParseRegister(token);
        if (index < 0) {
            throw new AsmException(1, "Expected register, got '" + token + "'");
        }
        return new RegOperand(index, 1);
    }

    private static void requireOperands(Statement statement, int expected) throws AsmException {
        if (statement.operands.size() != expected) {
            throw new AsmException(1, statement.mnemonic + " expects " + expected
                    + " operand" + (expected == 1 ? "" : "s") + ", got "
                    + statement.operands.size());
        }
    }

    private static int encodeR(Statement statement, int funct3, int funct7)
            throws AsmException {
        requireOperands(statement, 3);
        final int rd = reg(statement.operands.get(0)).index;
        final int rs1 = reg(statement.operands.get(1)).index;
        final int rs2 = reg(statement.operands.get(2)).index;
        return encodeR(rd, rs1, rs2, funct3, funct7);
    }

    private static int encodeR(int rd, int rs1, int rs2, int funct3, int funct7) {
        return ((funct7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15)
                | ((funct3 & 7) << 12) | ((rd & 0x1F) << 7) | SocInstructionSet.OPCODE_OP;
    }

    private static int encodeI(int rd, int funct3, int rs1, long imm, int opcode,
            Statement statement, String what) throws AsmException {
        if (!fitsSigned(imm, 12)) {
            throw new AsmException(1, what + " " + imm + " out of signed 12-bit range");
        }
        return ((int) (imm & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12)
                | ((rd & 0x1F) << 7) | opcode;
    }

    private static int encodeS(int rs1, int rs2, int funct3, long imm, Statement statement)
            throws AsmException {
        if (!fitsSigned(imm, 12)) {
            throw new AsmException(1, "Store offset " + imm + " out of signed 12-bit range");
        }
        final int value = (int) imm & 0xFFF;
        return ((value >>> 5) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15)
                | ((funct3 & 7) << 12) | ((value & 0x1F) << 7) | SocInstructionSet.OPCODE_STORE;
    }

    private static int encodeB(int rs1, int rs2, int funct3, long offset, int line)
            throws AsmException {
        if ((offset & 1) != 0) {
            throw new AsmException(1, "Branch target displacement must be even: " + offset);
        }
        if (!fitsSigned(offset, 13)) {
            throw new AsmException(1, "Branch target out of range (+/-4 KiB): " + offset);
        }
        final int value = (int) offset & 0x1FFF;
        return (((value >>> 12) & 1) << 31)
                | (((value >>> 5) & 0x3F) << 25)
                | ((rs2 & 0x1F) << 20)
                | ((rs1 & 0x1F) << 15)
                | ((funct3 & 7) << 12)
                | (((value >>> 1) & 0xF) << 8)
                | (((value >>> 11) & 1) << 7)
                | SocInstructionSet.OPCODE_BRANCH;
    }

    private static int encodeU(int rd, long imm20, int opcode, Statement statement)
            throws AsmException {
        if (imm20 < -(1L << 19) || imm20 > 0xFFFFFL) {
            throw new AsmException(1, "U-type immediate " + imm20 + " out of 20-bit range");
        }
        return (((int) (imm20 & 0xFFFFF)) << 12) | ((rd & 0x1F) << 7) | opcode;
    }

    private static int encodeJ(int rd, long offset) throws AsmException {
        if ((offset & 1) != 0) {
            throw new AsmException(1, "Jump target displacement must be even: " + offset);
        }
        if (!fitsSigned(offset, 21)) {
            throw new AsmException(1, "Jump target out of range (+/-1 MiB): " + offset);
        }
        final int value = (int) offset & 0x1FFFFF;
        return (((value >>> 20) & 1) << 31)
                | (((value >>> 1) & 0x3FF) << 21)
                | (((value >>> 11) & 1) << 20)
                | (((value >>> 12) & 0xFF) << 12)
                | ((rd & 0x1F) << 7)
                | SocInstructionSet.OPCODE_JAL;
    }

    private static int[] encodeInstruction(Statement statement, Map<String, Integer> labels,
            Map<String, Long> constants) throws AsmException {
        final String mnemonic = statement.mnemonic;
        final List<String> operands = statement.operands;
        final SocInstructionSet.Instruction info = SocInstructionSet.lookup(mnemonic);
        if (info != null) {
            return new int[] {encodeBase(info, statement, labels, constants)};
        }
        switch (mnemonic) {
            case "nop":
                requireOperands(statement, 0);
                return new int[] {0x00000013};
            case "ret":
                requireOperands(statement, 0);
                return new int[] {encodeI(0, 0, 1, 0, SocInstructionSet.OPCODE_JALR, statement, "offset")};
            case "mv": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeI(rd, 0, rs, 0, SocInstructionSet.OPCODE_OP_IMM, statement, "imm")};
            }
            case "li": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final long value = evalExpr(operands.get(1), labels, constants);
                final int word = (int) value;
                if (statement.size == 1) {
                    if (!fitsSigned(value, 12)) {
                        throw new AsmException(1, "Immediate " + value + " does not fit in 12 bits");
                    }
                    return new int[] {encodeI(rd, 0, 0, value, SocInstructionSet.OPCODE_OP_IMM, statement, "immediate")};
                }
                final int hi = ((word + 0x800) >>> 12) & 0xFFFFF;
                final int lo = (word << 20) >> 20;
                return new int[] {
                    encodeU(rd, hi, SocInstructionSet.OPCODE_LUI, statement),
                    encodeI(rd, 0, rd, lo, SocInstructionSet.OPCODE_OP_IMM, statement, "immediate")
                };
            }
            case "la": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final long target = evalExpr(operands.get(1), labels, constants);
                final long delta = target - (statement.address & 0xFFFFFFFFL);
                final long hi = (delta + 0x800) >> 12;
                final long lo = delta - (hi << 12);
                if (!fitsSigned(hi, 20) || !fitsSigned(lo, 12)) {
                    throw new AsmException(1, "Address out of PC-relative range for la");
                }
                return new int[] {
                    encodeU(rd, hi & 0xFFFFF, SocInstructionSet.OPCODE_AUIPC, statement),
                    encodeI(rd, 0, rd, lo, SocInstructionSet.OPCODE_OP_IMM, statement, "immediate")
                };
            }
            case "call":
            case "tail": {
                requireOperands(statement, 1);
                final long target = evalExpr(operands.get(0), labels, constants);
                final long delta = target - (statement.address & 0xFFFFFFFFL);
                final long hi = (delta + 0x800) >> 12;
                final long lo = delta - (hi << 12);
                if (!fitsSigned(hi, 20) || !fitsSigned(lo, 12)) {
                    throw new AsmException(1, "Address out of PC-relative range for " + mnemonic);
                }
                final int temp = mnemonic.equals("call") ? 1 : 6;
                final int link = mnemonic.equals("call") ? 1 : 0;
                return new int[] {
                    encodeU(temp, hi & 0xFFFFF, SocInstructionSet.OPCODE_AUIPC, statement),
                    encodeI(link, 0, temp, lo, SocInstructionSet.OPCODE_JALR, statement, "offset")
                };
            }
            case "j": {
                requireOperands(statement, 1);
                final long target = evalExpr(operands.get(0), labels, constants);
                return new int[] {encodeJ(0, target - (statement.address & 0xFFFFFFFFL))};
            }
            case "jr": {
                requireOperands(statement, 1);
                final int rs = reg(operands.get(0)).index;
                return new int[] {encodeI(0, 0, rs, 0, SocInstructionSet.OPCODE_JALR, statement, "offset")};
            }
            case "not": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeI(rd, 4, rs, -1, SocInstructionSet.OPCODE_OP_IMM, statement, "imm")};
            }
            case "neg": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeR(rd, 0, rs, 0, 0x20)};
            }
            case "seqz": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeI(rd, 3, rs, 1, SocInstructionSet.OPCODE_OP_IMM, statement, "imm")};
            }
            case "snez": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeR(rd, 0, rs, 3, 0)};
            }
            case "sltz": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeR(rd, rs, 0, 2, 0)};
            }
            case "sgtz": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int rs = reg(operands.get(1)).index;
                return new int[] {encodeR(rd, 0, rs, 2, 0)};
            }
            case "beqz":
            case "bnez":
            case "blez":
            case "bgez":
            case "bltz":
            case "bgtz": {
                requireOperands(statement, 2);
                final int rs = reg(operands.get(0)).index;
                final long target = evalExpr(operands.get(1), labels, constants);
                final long offset = target - (statement.address & 0xFFFFFFFFL);
                switch (mnemonic) {
                    case "beqz": return new int[] {encodeB(rs, 0, 0, offset, statement.line)};
                    case "bnez": return new int[] {encodeB(rs, 0, 1, offset, statement.line)};
                    case "blez": return new int[] {encodeB(0, rs, 5, offset, statement.line)};
                    case "bgez": return new int[] {encodeB(rs, 0, 5, offset, statement.line)};
                    case "bltz": return new int[] {encodeB(rs, 0, 4, offset, statement.line)};
                    default: return new int[] {encodeB(0, rs, 4, offset, statement.line)};
                }
            }
            case "bgt":
            case "ble":
            case "bgtu":
            case "bleu": {
                requireOperands(statement, 3);
                final int rs1 = reg(operands.get(0)).index;
                final int rs2 = reg(operands.get(1)).index;
                final long target = evalExpr(operands.get(2), labels, constants);
                final long offset = target - (statement.address & 0xFFFFFFFFL);
                final int funct3 = mnemonic.equals("bgt") ? 4
                        : (mnemonic.equals("ble") ? 5 : (mnemonic.equals("bgtu") ? 6 : 7));
                // "rs1 > rs2" == "rs2 < rs1"; "rs1 <= rs2" == "rs2 >= rs1".
                return new int[] {encodeB(rs2, rs1, funct3, offset, statement.line)};
            }
            case "csrr": {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final int csr = parseCsrOperand(operands.get(1));
                return new int[] {encodeSystem(rd, 2, 0, csr)};
            }
            case "csrw":
            case "csrs":
            case "csrc": {
                requireOperands(statement, 2);
                final int csr = parseCsrOperand(operands.get(0));
                final int rs = reg(operands.get(1)).index;
                final int funct3 = mnemonic.equals("csrw") ? 1 : (mnemonic.equals("csrs") ? 2 : 3);
                return new int[] {encodeSystem(0, funct3, rs, csr)};
            }
            case "csrwi":
            case "csrsi":
            case "csrci": {
                requireOperands(statement, 2);
                final int csr = parseCsrOperand(operands.get(0));
                final long uimm = evalExpr(operands.get(1), labels, constants);
                if (uimm < 0 || uimm > 31) {
                    throw new AsmException(1, "CSR immediate out of range 0..31: " + uimm);
                }
                final int funct3 = mnemonic.equals("csrwi") ? 5
                        : (mnemonic.equals("csrsi") ? 6 : 7);
                return new int[] {encodeSystem(0, funct3, (int) uimm, csr)};
            }
            default:
                throw new AsmException(1, "Unknown instruction '" + mnemonic + "'");
        }
    }

    private static int encodeSystem(int rd, int funct3, int rs1, int csr) {
        return ((csr & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12)
                | ((rd & 0x1F) << 7) | SocInstructionSet.OPCODE_SYSTEM;
    }

    private static int parseCsrOperand(String token) throws AsmException {
        try {
            return SocInstructionSet.parseCsr(token);
        } catch (IllegalArgumentException exception) {
            throw new AsmException(1, exception.getMessage());
        }
    }

    private static int encodeBase(SocInstructionSet.Instruction info, Statement statement,
            Map<String, Integer> labels, Map<String, Long> constants) throws AsmException {
        final String mnemonic = info.mnemonic;
        final List<String> operands = statement.operands;
        switch (info.format) {
            case R:
                return encodeR(statement, info.funct3, info.funct7);
            case I: {
                if (info.opcode == SocInstructionSet.OPCODE_LOAD) {
                    requireOperands(statement, 2);
                    final int rd = reg(operands.get(0)).index;
                    final String[] memory = parseMemoryOperand(operands.get(1));
                    final int rs1 = reg(memory[1]).index;
                    final long offset = evalExpr(memory[0], labels, constants);
                    return encodeI(rd, info.funct3, rs1, offset, info.opcode, statement, "load offset");
                }
                if (info.opcode == SocInstructionSet.OPCODE_JALR) {
                    final int rd;
                    final int rs1;
                    final long offset;
                    if (operands.size() == 2 && operands.get(1).contains("(")) {
                        rd = reg(operands.get(0)).index;
                        final String[] memory = parseMemoryOperand(operands.get(1));
                        rs1 = reg(memory[1]).index;
                        offset = evalExpr(memory[0], labels, constants);
                    } else if (operands.size() == 3) {
                        rd = reg(operands.get(0)).index;
                        rs1 = reg(operands.get(1)).index;
                        offset = evalExpr(operands.get(2), labels, constants);
                    } else {
                        throw new AsmException(1, "jalr expects rd, offset(rs1) or rd, rs1, imm");
                    }
                    return encodeI(rd, info.funct3, rs1, offset, info.opcode, statement, "jalr offset");
                }
                requireOperands(statement, 3);
                final int rd = reg(operands.get(0)).index;
                final int rs1 = reg(operands.get(1)).index;
                final long imm = evalExpr(operands.get(2), labels, constants);
                return encodeI(rd, info.funct3, rs1, imm, info.opcode, statement, "immediate");
            }
            case SHIFT: {
                requireOperands(statement, 3);
                final int rd = reg(operands.get(0)).index;
                final int rs1 = reg(operands.get(1)).index;
                final long shamt = evalExpr(operands.get(2), labels, constants);
                if (shamt < 0 || shamt > 31) {
                    throw new AsmException(1, "Shift amount out of range 0..31: " + shamt);
                }
                return ((info.funct7 & 0x7F) << 25) | ((int) shamt << 20) | (rs1 << 15)
                        | ((info.funct3 & 7) << 12) | (rd << 7) | info.opcode;
            }
            case S: {
                requireOperands(statement, 2);
                final int rs2 = reg(operands.get(0)).index;
                final String[] memory = parseMemoryOperand(operands.get(1));
                final int rs1 = reg(memory[1]).index;
                final long offset = evalExpr(memory[0], labels, constants);
                return encodeS(rs1, rs2, info.funct3, offset, statement);
            }
            case B: {
                requireOperands(statement, 3);
                final int rs1 = reg(operands.get(0)).index;
                final int rs2 = reg(operands.get(1)).index;
                final long target = evalExpr(operands.get(2), labels, constants);
                return encodeB(rs1, rs2, info.funct3,
                        target - (statement.address & 0xFFFFFFFFL), statement.line);
            }
            case U: {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final long imm = evalExpr(operands.get(1), labels, constants);
                return encodeU(rd, imm, info.opcode, statement);
            }
            case J: {
                requireOperands(statement, 2);
                final int rd = reg(operands.get(0)).index;
                final long target = evalExpr(operands.get(1), labels, constants);
                return encodeJ(rd, target - (statement.address & 0xFFFFFFFFL));
            }
            case SYSTEM: {
                requireOperands(statement, 0);
                switch (mnemonic) {
                    case "ecall": return 0x00000073;
                    case "ebreak": return 0x00100073;
                    case "mret": return 0x30200073;
                    case "wfi": return 0x10500073;
                    case "fence": return 0x0FF0000F;
                    case "fence.i": return 0x0000100F;
                    default: throw new AsmException(1, "Unknown system instruction '" + mnemonic + "'");
                }
            }
            case CSR:
            case CSR_I: {
                requireOperands(statement, 3);
                final int rd = reg(operands.get(0)).index;
                final int csr = parseCsrOperand(operands.get(1));
                final int rs1;
                if (info.format == SocInstructionSet.Format.CSR_I) {
                    final long source = evalExpr(operands.get(2), labels, constants);
                    if (source < 0 || source > 31) {
                        throw new AsmException(1, "CSR immediate out of range 0..31: " + source);
                    }
                    rs1 = (int) source;
                } else {
                    rs1 = reg(operands.get(2)).index;
                }
                return encodeSystem(rd, info.funct3, rs1, csr);
            }
            default:
                throw new AsmException(1, "Unsupported encoding format for '" + mnemonic + "'");
        }
    }
}
