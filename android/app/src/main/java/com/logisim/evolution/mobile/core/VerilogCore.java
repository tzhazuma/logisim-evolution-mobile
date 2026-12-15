package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Logisim Mobile - Verilog-2001 synthesizable subset model, parser, validator,
 * canonical printer and simulator.
 *
 * <p>Supported subset: module/endmodule with ANSI-style or non-ANSI port declarations
 * (input/output/inout, optional wire/reg, vector ranges [msb:lsb]), wire/reg
 * declarations with optional initializers, parameter/localparam integer constants,
 * assign statements with bitwise &amp; | ^ ~ ~^, logical &amp;&amp; || !, equality == !=,
 * relational &lt; &lt;= &gt; &gt;=, ?: conditional, concatenation {a,b}, replication {n{a}},
 * bit selects and constant part selects, sized/unsized literals, module instantiations
 * with named or positional connections, clocked always @(posedge/negedge clk) blocks
 * with blocking/non-blocking assignments and simple if/else reset branches, and
 * combinational always @(*) / @* blocks. Everything else is reported with
 * line/column-numbered diagnostics.
 */
public final class VerilogCore {

    private VerilogCore() {
    }

    public enum Direction {
        IN("in"), OUT("out"), INOUT("inout");

        public final String text;

        Direction(String text) {
            this.text = text;
        }
    }

    public enum SignalKind {
        WIRE("wire"), REG("reg");

        public final String text;

        SignalKind(String text) {
            this.text = text;
        }
    }

    public enum AlwaysKind {
        COMB, CLOCKED
    }

    public enum TargetKind {
        WHOLE, BIT, SLICE
    }

    public enum ExprKind {
        LITERAL, IDENT, BIT_SELECT, SLICE, CONCAT, REPLICATE, UNARY, BINARY, CONDITIONAL
    }

    public enum SeqKind {
        ASSIGN, IF, BLOCK
    }

    public static final class Diagnostic {
        public final int line;
        public final int column;
        public final boolean error;
        public final String message;

        public Diagnostic(int line, int column, boolean error, String message) {
            this.line = line;
            this.column = column;
            this.error = error;
            this.message = message;
        }

        public String format() {
            return (error ? "error" : "warning") + ":" + line + ":" + column + ": " + message;
        }

        @Override
        public String toString() {
            return format();
        }
    }

    public static final class Range {
        public final int msb;
        public final int lsb;
        public final int width;

        public Range(int msb, int lsb) {
            this.msb = msb;
            this.lsb = lsb;
            this.width = Math.abs(msb - lsb) + 1;
        }

        public int indexToBit(int index) {
            final int pos = msb >= lsb ? index - lsb : lsb - index;
            return pos < 0 || pos >= width ? -1 : pos;
        }

        public String text() {
            return "[" + msb + ":" + lsb + "]";
        }
    }

    public static final class Port {
        public String name;
        public Direction direction;
        public Range range;
        public boolean isReg;
        public boolean declared;
        public int line;

        public Port(String name, Direction direction, Range range, boolean isReg,
                boolean declared, int line) {
            this.name = name;
            this.direction = direction;
            this.range = range;
            this.isReg = isReg;
            this.declared = declared;
            this.line = line;
        }

        public int width() {
            return range.width;
        }
    }

    public static final class SignalDecl {
        public final String name;
        public final SignalKind kind;
        public final Range range;
        public final Expr init;
        public final int line;

        public SignalDecl(String name, SignalKind kind, Range range, Expr init, int line) {
            this.name = name;
            this.kind = kind;
            this.range = range;
            this.init = init;
            this.line = line;
        }

        public int width() {
            return range.width;
        }
    }

    public static final class ParamDecl {
        public final String name;
        public final int value;
        public final boolean local;
        public final int line;

        public ParamDecl(String name, int value, boolean local, int line) {
            this.name = name;
            this.value = value;
            this.local = local;
            this.line = line;
        }
    }

    public static final class Target {
        public String name = "";
        public TargetKind kind = TargetKind.WHOLE;
        public int index;
        public int msb;
        public int lsb;
        public int line;

        public Target() {
        }

        public Target(String name, TargetKind kind, int line) {
            this.name = name;
            this.kind = kind;
            this.line = line;
        }

        public int sliceWidth() {
            return Math.abs(msb - lsb) + 1;
        }
    }

    public static final class Expr {
        public ExprKind kind = ExprKind.IDENT;
        public int line;
        public int column;
        public String op = "";
        public String name = "";
        public String bits = "";
        public int width;
        public int intValue;
        public Expr left;
        public Expr right;
        public Expr third;
        public List<Expr> items = new ArrayList<>();
        public int index;
        public int sliceMsb;
        public int sliceLsb;
        public int repCount;

        public static Expr literal(LiteralData data, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.LITERAL;
            e.bits = data.bits;
            e.width = data.width;
            e.intValue = data.intValue;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr ident(String name, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.IDENT;
            e.name = name;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr bitSelect(String name, int index, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.BIT_SELECT;
            e.name = name;
            e.index = index;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr sliceSelect(String name, int msb, int lsb, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.SLICE;
            e.name = name;
            e.sliceMsb = msb;
            e.sliceLsb = lsb;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr concat(List<Expr> items, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.CONCAT;
            e.items = new ArrayList<>(items);
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr replicate(int count, Expr inner, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.REPLICATE;
            e.repCount = count;
            e.left = inner;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr unary(String op, Expr operand, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.UNARY;
            e.op = op;
            e.left = operand;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr binary(String op, Expr left, Expr right, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.BINARY;
            e.op = op;
            e.left = left;
            e.right = right;
            e.line = line;
            e.column = column;
            return e;
        }

        public static Expr conditional(Expr cond, Expr yes, Expr no, int line, int column) {
            final Expr e = new Expr();
            e.kind = ExprKind.CONDITIONAL;
            e.left = cond;
            e.right = yes;
            e.third = no;
            e.line = line;
            e.column = column;
            return e;
        }
    }

    public static final class LiteralData {
        public final int width;
        public final String bits;
        public final boolean hasUnknown;
        public final int intValue;

        public LiteralData(int width, String bits, boolean hasUnknown, int intValue) {
            this.width = width;
            this.bits = bits;
            this.hasUnknown = hasUnknown;
            this.intValue = intValue;
        }
    }

    public static final class ContAssign {
        public final Target target;
        public final Expr value;
        public final int line;

        public ContAssign(Target target, Expr value, int line) {
            this.target = target;
            this.value = value;
            this.line = line;
        }
    }

    public static final class SeqStmt {
        public SeqKind kind = SeqKind.ASSIGN;
        public int line;
        public Target target;
        public Expr value;
        public boolean nonBlocking;
        public Expr condition;
        public SeqStmt thenBody;
        public SeqStmt elseBody;
        public List<SeqStmt> body = new ArrayList<>();
    }

    public static final class AlwaysBlock {
        public final AlwaysKind kind;
        public final String clock;
        public final String edge;
        public final SeqStmt body;
        public final int line;

        public AlwaysBlock(AlwaysKind kind, String clock, String edge, SeqStmt body, int line) {
            this.kind = kind;
            this.clock = clock;
            this.edge = edge;
            this.body = body;
            this.line = line;
        }
    }

    public static final class PortConnection {
        public final String formal;
        public final Expr actual;
        public final int line;

        public PortConnection(String formal, Expr actual, int line) {
            this.formal = formal;
            this.actual = actual;
            this.line = line;
        }
    }

    public static final class Instance {
        public final String moduleName;
        public final String instanceName;
        public final List<PortConnection> connections;
        public final int line;

        public Instance(String moduleName, String instanceName,
                List<PortConnection> connections, int line) {
            this.moduleName = moduleName;
            this.instanceName = instanceName;
            this.connections = new ArrayList<>(connections);
            this.line = line;
        }
    }

    public static final class VerilogModule {
        public final String name;
        public final int line;
        public final List<Port> ports = new ArrayList<>();
        public final List<SignalDecl> signals = new ArrayList<>();
        public final List<ParamDecl> params = new ArrayList<>();
        public final Map<String, Integer> paramValues = new LinkedHashMap<>();
        public final List<ContAssign> assigns = new ArrayList<>();
        public final List<AlwaysBlock> alwaysBlocks = new ArrayList<>();
        public final List<Instance> instances = new ArrayList<>();

        public VerilogModule(String name, int line) {
            this.name = name;
            this.line = line;
        }

        public Port port(String name) {
            for (final Port p : ports) {
                if (p.name.equals(name)) {
                    return p;
                }
            }
            return null;
        }

        public SignalDecl signal(String name) {
            for (final SignalDecl s : signals) {
                if (s.name.equals(name)) {
                    return s;
                }
            }
            return null;
        }

        public ParamDecl param(String name) {
            for (final ParamDecl p : params) {
                if (p.name.equals(name)) {
                    return p;
                }
            }
            return null;
        }

        public Range rangeOf(String name) {
            final Port p = port(name);
            if (p != null) {
                return p.range;
            }
            final SignalDecl s = signal(name);
            return s == null ? null : s.range;
        }

        public boolean hasClockedAlways() {
            for (final AlwaysBlock block : alwaysBlocks) {
                if (block.kind == AlwaysKind.CLOCKED) {
                    return true;
                }
            }
            return false;
        }

        public boolean isAssignedInAlways(String name) {
            for (final AlwaysBlock block : alwaysBlocks) {
                if (bodyAssigns(block.body, name)) {
                    return true;
                }
            }
            return false;
        }

        private static boolean bodyAssigns(SeqStmt stmt, String name) {
            if (stmt.kind == SeqKind.ASSIGN) {
                return stmt.target != null && stmt.target.name.equals(name);
            }
            if (stmt.kind == SeqKind.BLOCK) {
                for (final SeqStmt s : stmt.body) {
                    if (bodyAssigns(s, name)) {
                        return true;
                    }
                }
            }
            if (stmt.kind == SeqKind.IF) {
                if (stmt.thenBody != null && bodyAssigns(stmt.thenBody, name)) {
                    return true;
                }
                if (stmt.elseBody != null && bodyAssigns(stmt.elseBody, name)) {
                    return true;
                }
            }
            return false;
        }
    }

    public static final class VerilogModel {
        public final List<VerilogModule> modules;

        public VerilogModel(List<VerilogModule> modules) {
            this.modules = new ArrayList<>(modules);
        }

        public VerilogModule module(String name) {
            if (name == null) {
                return null;
            }
            for (final VerilogModule m : modules) {
                if (m.name.equals(name)) {
                    return m;
                }
            }
            return null;
        }

        public String toVerilog() {
            return VerilogPrinter.prettyPrint(this);
        }

        public List<Diagnostic> validate() {
            return VerilogValidator.validate(this);
        }
    }

    public static final class VerilogParseResult {
        public final VerilogModel model;
        public final List<Diagnostic> diagnostics;

        public VerilogParseResult(VerilogModel model, List<Diagnostic> diagnostics) {
            this.model = model;
            this.diagnostics = new ArrayList<>(diagnostics);
        }

        public boolean ok() {
            for (final Diagnostic d : diagnostics) {
                if (d.error) {
                    return false;
                }
            }
            return true;
        }

        public List<Diagnostic> errors() {
            final List<Diagnostic> out = new ArrayList<>();
            for (final Diagnostic d : diagnostics) {
                if (d.error) {
                    out.add(d);
                }
            }
            return out;
        }

        public String errorText() {
            final StringBuilder sb = new StringBuilder();
            for (int i = 0; i < diagnostics.size(); i++) {
                if (i > 0) {
                    sb.append('\n');
                }
                sb.append(diagnostics.get(i).format());
            }
            return sb.toString();
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Lexer / parser                                                         */
    /* ---------------------------------------------------------------------- */

    private enum TokKind {
        IDENT, NUMBER, SYMBOL, EOF
    }

    private static final class Token {
        final TokKind kind;
        final String text;
        final int line;
        final int column;

        Token(TokKind kind, String text, int line, int column) {
            this.kind = kind;
            this.text = text;
            this.line = line;
            this.column = column;
        }

        boolean isSym(String s) {
            return kind == TokKind.SYMBOL && text.equals(s);
        }

        boolean isWord(String w) {
            return kind == TokKind.IDENT && text.equals(w);
        }
    }

    private static final class ParseError extends RuntimeException {
        final int line;
        final int column;

        ParseError(int line, int column, String message) {
            super(message);
            this.line = line;
            this.column = column;
        }
    }

    private static final class EvalFailure extends RuntimeException {
        EvalFailure(String message) {
            super(message);
        }
    }

    private static final class SensItem {
        final String edge;
        final String name;

        SensItem(String edge, String name) {
            this.edge = edge;
            this.name = name;
        }
    }

    private static boolean isAlphaCode(int c) {
        return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
    }

    private static boolean isDigitCode(int c) {
        return c >= 48 && c <= 57;
    }

    private static boolean isIdentCode(int c) {
        return isAlphaCode(c) || isDigitCode(c) || c == 36;
    }

    private static boolean isHexDigit(char ch) {
        return (ch >= '0' && ch <= '9') || (ch >= 'A' && ch <= 'F')
                || (ch >= 'a' && ch <= 'f');
    }

    private static boolean isValueChar(char ch) {
        return isHexDigit(ch) || ch == '_' || ch == 'x' || ch == 'X' || ch == 'z'
                || ch == 'Z' || ch == '?';
    }

    private static LiteralData parseLiteralData(Token t) {
        final String raw = t.text;
        final StringBuilder noUnderscore = new StringBuilder();
        for (int i = 0; i < raw.length(); i++) {
            if (raw.charAt(i) != '_') {
                noUnderscore.append(raw.charAt(i));
            }
        }
        final String s = noUnderscore.toString();
        if (s.isEmpty()) {
            throw new ParseError(t.line, t.column, "invalid number literal: " + raw);
        }
        final int quote = s.indexOf('\'');
        if (quote < 0) {
            for (int i = 0; i < s.length(); i++) {
                if (!isDigitCode(s.charAt(i))) {
                    throw new ParseError(t.line, t.column, "invalid decimal literal: " + raw);
                }
            }
            final long value;
            try {
                value = Long.parseLong(s);
            } catch (NumberFormatException ex) {
                throw new ParseError(t.line, t.column, "invalid decimal literal: " + raw);
            }
            String bin = Long.toBinaryString(Math.max(0L, value));
            final int width = Math.max(32, bin.length());
            if (width > Value.MAX_WIDTH) {
                throw new ParseError(t.line, t.column,
                        "literal wider than " + Value.MAX_WIDTH + " bits");
            }
            final StringBuilder padded = new StringBuilder();
            for (int i = bin.length(); i < width; i++) {
                padded.append('0');
            }
            padded.append(bin);
            return new LiteralData(width, padded.toString(), false, (int) value);
        }
        boolean sized = false;
        int size = 0;
        if (quote > 0) {
            final String sizeText = s.substring(0, quote);
            for (int i = 0; i < sizeText.length(); i++) {
                if (!isDigitCode(sizeText.charAt(i))) {
                    throw new ParseError(t.line, t.column, "invalid literal size: " + raw);
                }
            }
            size = Integer.parseInt(sizeText);
            sized = true;
        }
        String rest = s.substring(quote + 1);
        if (!rest.isEmpty() && (rest.charAt(0) == 's' || rest.charAt(0) == 'S')) {
            rest = rest.substring(1);
        }
        if (rest.isEmpty()) {
            throw new ParseError(t.line, t.column, "invalid literal: " + raw);
        }
        final char base = Character.toLowerCase(rest.charAt(0));
        final String digits = rest.substring(1);
        if (!sized && digits.isEmpty() && (base == '0' || base == '1' || base == 'x'
                || base == 'z')) {
            return buildBasedLiteral('b', String.valueOf(base), true, 1, t);
        }
        if (base == 'b' || base == 'o' || base == 'h' || base == 'd') {
            return buildBasedLiteral(base, digits, sized, size, t);
        }
        throw new ParseError(t.line, t.column, "invalid literal base in: " + raw);
    }

    private static LiteralData buildBasedLiteral(char base, String digitsRaw, boolean sized,
            int size, Token t) {
        if (digitsRaw.isEmpty()) {
            throw new ParseError(t.line, t.column, "literal has no digits: " + t.text);
        }
        if (sized && (size < 1 || size > Value.MAX_WIDTH)) {
            throw new ParseError(t.line, t.column,
                    "literal width must be 1.." + Value.MAX_WIDTH + ": " + t.text);
        }
        if (base == 'd') {
            boolean unknown = false;
            final StringBuilder decText = new StringBuilder();
            for (int i = 0; i < digitsRaw.length(); i++) {
                final char ch = Character.toLowerCase(digitsRaw.charAt(i));
                if (ch == 'x' || ch == 'z' || ch == '?') {
                    unknown = true;
                } else if (ch >= '0' && ch <= '9') {
                    decText.append(ch);
                } else {
                    throw new ParseError(t.line, t.column,
                            "invalid decimal digit in literal: " + t.text);
                }
            }
            if (unknown) {
                final int width = sized ? size : 32;
                final StringBuilder bits = new StringBuilder();
                for (int i = 0; i < width; i++) {
                    bits.append('x');
                }
                return new LiteralData(width, bits.toString(), true, 0);
            }
            final long value;
            try {
                value = Long.parseLong(decText.toString());
            } catch (NumberFormatException ex) {
                throw new ParseError(t.line, t.column, "invalid decimal literal: " + t.text);
            }
            String bin = Long.toBinaryString(Math.max(0L, value));
            final int width = sized ? size : Math.max(32, bin.length());
            if (width > Value.MAX_WIDTH) {
                throw new ParseError(t.line, t.column,
                        "literal wider than " + Value.MAX_WIDTH + " bits");
            }
            if (bin.length() > width) {
                bin = bin.substring(bin.length() - width);
            }
            final StringBuilder padded = new StringBuilder();
            for (int i = bin.length(); i < width; i++) {
                padded.append('0');
            }
            padded.append(bin);
            return new LiteralData(width, padded.toString(), false, (int) value);
        }
        final int unit = base == 'b' ? 1 : (base == 'o' ? 3 : 4);
        final StringBuilder rawBits = new StringBuilder();
        for (int i = 0; i < digitsRaw.length(); i++) {
            final char ch = digitsRaw.charAt(i);
            if (ch == 'x' || ch == 'X') {
                for (int k = 0; k < unit; k++) {
                    rawBits.append('x');
                }
            } else if (ch == 'z' || ch == 'Z' || ch == '?') {
                for (int k = 0; k < unit; k++) {
                    rawBits.append('z');
                }
            } else if (base == 'b' && (ch == '0' || ch == '1')) {
                rawBits.append(ch);
            } else if (base == 'o' && ch >= '0' && ch <= '7') {
                final int v = ch - '0';
                for (int k = 2; k >= 0; k--) {
                    rawBits.append(((v >> k) & 1) != 0 ? '1' : '0');
                }
            } else if (base == 'h' && isHexDigit(ch)) {
                final char lc = Character.toLowerCase(ch);
                final int v = lc >= '0' && lc <= '9' ? lc - '0' : lc - 'a' + 10;
                for (int k = 3; k >= 0; k--) {
                    rawBits.append(((v >> k) & 1) != 0 ? '1' : '0');
                }
            } else {
                throw new ParseError(t.line, t.column,
                        "invalid digit '" + ch + "' in literal: " + t.text);
            }
        }
        String bits = rawBits.toString();
        final int width;
        if (sized) {
            width = size;
            if (bits.length() > width) {
                bits = bits.substring(bits.length() - width);
            }
            final StringBuilder padded = new StringBuilder();
            for (int i = bits.length(); i < width; i++) {
                padded.append('0');
            }
            padded.append(bits);
            bits = padded.toString();
        } else {
            width = bits.length();
        }
        if (width > Value.MAX_WIDTH) {
            throw new ParseError(t.line, t.column,
                    "literal wider than " + Value.MAX_WIDTH + " bits");
        }
        boolean hasUnknown = false;
        long value = 0;
        for (int i = 0; i < bits.length(); i++) {
            final char ch = bits.charAt(i);
            if (ch == 'x' || ch == 'z') {
                hasUnknown = true;
            } else if (!hasUnknown) {
                value = value * 2 + (ch == '1' ? 1 : 0);
            }
        }
        return new LiteralData(width, bits, hasUnknown, (int) value);
    }

    private static final class Parser {
        private final List<Token> tokens = new ArrayList<>();
        private final List<Diagnostic> diagnostics = new ArrayList<>();
        private int pos;
        private Map<String, Integer> currentParams = new LinkedHashMap<>();

        Parser(String source) {
            lex(source);
        }

        private void lex(String src) {
            int i = 0;
            int line = 1;
            int col = 1;
            final int n = src.length();
            while (i < n) {
                final char c = src.charAt(i);
                final int code = c;
                if (c == '\n') {
                    i++;
                    line++;
                    col = 1;
                    continue;
                }
                if (c == '\r' || c == '\t' || c == ' ') {
                    i++;
                    col++;
                    continue;
                }
                if (c == '/' && i + 1 < n && src.charAt(i + 1) == '/') {
                    while (i < n && src.charAt(i) != '\n') {
                        i++;
                        col++;
                    }
                    continue;
                }
                if (c == '/' && i + 1 < n && src.charAt(i + 1) == '*') {
                    i += 2;
                    col += 2;
                    while (i + 1 < n && !(src.charAt(i) == '*' && src.charAt(i + 1) == '/')) {
                        if (src.charAt(i) == '\n') {
                            line++;
                            col = 1;
                        } else {
                            col++;
                        }
                        i++;
                    }
                    if (i + 1 < n) {
                        i += 2;
                        col += 2;
                    }
                    continue;
                }
                if (c == '`') {
                    final int startCol = col;
                    final StringBuilder name = new StringBuilder();
                    i++;
                    col++;
                    while (i < n && isIdentCode(src.charAt(i))) {
                        name.append(src.charAt(i));
                        i++;
                        col++;
                    }
                    while (i < n && src.charAt(i) != '\n') {
                        i++;
                        col++;
                    }
                    diagnostics.add(new Diagnostic(line, startCol, false,
                            "ignored compiler directive '`" + name + "'"));
                    continue;
                }
                if (isAlphaCode(code) || (c == '$' && i + 1 < n
                        && isAlphaCode(src.charAt(i + 1)))) {
                    final int start = i;
                    final int startCol = col;
                    while (i < n && isIdentCode(src.charAt(i))) {
                        i++;
                        col++;
                    }
                    tokens.add(new Token(TokKind.IDENT, src.substring(start, i), line,
                            startCol));
                    continue;
                }
                if (isDigitCode(code)) {
                    final int start = i;
                    final int startCol = col;
                    while (i < n && (isDigitCode(src.charAt(i)) || src.charAt(i) == '_')) {
                        i++;
                        col++;
                    }
                    if (i < n && src.charAt(i) == '\'') {
                        i++;
                        col++;
                        if (i < n && (src.charAt(i) == 's' || src.charAt(i) == 'S')) {
                            i++;
                            col++;
                        }
                        if (i < n) {
                            final char b = Character.toLowerCase(src.charAt(i));
                            if (b == 'b' || b == 'o' || b == 'd' || b == 'h') {
                                i++;
                                col++;
                                while (i < n && isValueChar(src.charAt(i))) {
                                    i++;
                                    col++;
                                }
                            }
                        }
                    }
                    tokens.add(new Token(TokKind.NUMBER, src.substring(start, i), line,
                            startCol));
                    continue;
                }
                if (c == '\'') {
                    final int startCol = col;
                    int j = i + 1;
                    if (j < n && (src.charAt(j) == 's' || src.charAt(j) == 'S')) {
                        j++;
                    }
                    if (j < n) {
                        final char b = Character.toLowerCase(src.charAt(j));
                        if (b == 'b' || b == 'o' || b == 'd' || b == 'h') {
                            j++;
                            while (j < n && isValueChar(src.charAt(j))) {
                                j++;
                            }
                            col += j - i;
                            tokens.add(new Token(TokKind.NUMBER, src.substring(i, j), line,
                                    startCol));
                            i = j;
                            continue;
                        }
                        if (b == '0' || b == '1' || b == 'x' || b == 'z') {
                            col += 2;
                            tokens.add(new Token(TokKind.NUMBER, src.substring(i, i + 2),
                                    line, startCol));
                            i += 2;
                            continue;
                        }
                    }
                    tokens.add(new Token(TokKind.SYMBOL, "'", line, col));
                    i++;
                    col++;
                    continue;
                }
                final String two = i + 1 < n ? src.substring(i, i + 2) : "";
                if (two.equals("<=") || two.equals(">=") || two.equals("==")
                        || two.equals("!=") || two.equals("&&") || two.equals("||")
                        || two.equals("~^") || two.equals("^~") || two.equals("<<")
                        || two.equals(">>")) {
                    tokens.add(new Token(TokKind.SYMBOL, two, line, col));
                    i += 2;
                    col += 2;
                    continue;
                }
                tokens.add(new Token(TokKind.SYMBOL, String.valueOf(c), line, col));
                i++;
                col++;
            }
            tokens.add(new Token(TokKind.EOF, "", line, col));
        }

        private Token peek() {
            return peekAhead(0);
        }

        private Token peekAhead(int ahead) {
            final int idx = Math.min(tokens.size() - 1, pos + ahead);
            return tokens.get(Math.max(0, idx));
        }

        private Token next() {
            final Token t = peek();
            if (pos < tokens.size() - 1) {
                pos++;
            }
            return t;
        }

        private boolean isWord(String w) {
            return peek().isWord(w);
        }

        private boolean matchWord(String w) {
            if (isWord(w)) {
                next();
                return true;
            }
            return false;
        }

        private void expectWord(String w) {
            if (!isWord(w)) {
                fail("expected '" + w + "' but found '" + describe(peek()) + "'");
            }
            next();
        }

        private boolean matchSym(String s) {
            if (peek().isSym(s)) {
                next();
                return true;
            }
            return false;
        }

        private void expectSym(String s) {
            if (!peek().isSym(s)) {
                fail("expected '" + s + "' but found '" + describe(peek()) + "'");
            }
            next();
        }

        private String expectIdent() {
            if (peek().kind != TokKind.IDENT) {
                fail("expected identifier but found '" + describe(peek()) + "'");
            }
            return next().text;
        }

        private static String describe(Token t) {
            return t.kind == TokKind.EOF ? "<end of file>" : t.text;
        }

        private void fail(String message) {
            final Token t = peek();
            throw new ParseError(t.line, t.column, message);
        }

        VerilogParseResult parseDesign() {
            final List<VerilogModule> modules = new ArrayList<>();
            while (peek().kind != TokKind.EOF) {
                try {
                    if (isWord("module")) {
                        modules.add(parseModule());
                    } else if (matchSym(";")) {
                        // stray semicolon
                    } else {
                        final Token t = peek();
                        diagnostics.add(new Diagnostic(t.line, t.column, true,
                                "unsupported top-level token: '" + describe(t) + "'"));
                        next();
                    }
                } catch (ParseError pe) {
                    diagnostics.add(new Diagnostic(pe.line, pe.column, true, pe.getMessage()));
                    skipToNextModule();
                }
            }
            return new VerilogParseResult(new VerilogModel(modules), diagnostics);
        }

        private void skipToNextModule() {
            while (peek().kind != TokKind.EOF) {
                if (isWord("module")) {
                    return;
                }
                next();
            }
        }

        private void skipBeginEnd() {
            if (!isWord("begin")) {
                return;
            }
            next();
            int depth = 1;
            while (peek().kind != TokKind.EOF && depth > 0) {
                if (isWord("begin")) {
                    depth++;
                    next();
                } else if (isWord("end")) {
                    depth--;
                    next();
                } else if (isWord("endmodule")) {
                    return;
                } else {
                    next();
                }
            }
        }

        private void skipCaseEnd() {
            int depth = 0;
            while (peek().kind != TokKind.EOF) {
                if (isWord("case") || isWord("casez") || isWord("casex")) {
                    depth++;
                    next();
                } else if (isWord("endcase")) {
                    depth--;
                    next();
                    if (depth <= 0) {
                        return;
                    }
                } else if (isWord("endmodule")) {
                    return;
                } else {
                    next();
                }
            }
        }

        private void recoverBodyItem() {
            if (peek().kind == TokKind.EOF) {
                return;
            }
            if (isWord("begin")) {
                skipBeginEnd();
                return;
            }
            if (isWord("case") || isWord("casez") || isWord("casex")) {
                skipCaseEnd();
                return;
            }
            while (peek().kind != TokKind.EOF) {
                if (isWord("endmodule")) {
                    return;
                }
                if (isWord("begin")) {
                    skipBeginEnd();
                    return;
                }
                if (isWord("case") || isWord("casez") || isWord("casex")) {
                    skipCaseEnd();
                    return;
                }
                if (peek().isSym(";")) {
                    next();
                    return;
                }
                if (isWord("end") || isWord("endcase") || isWord("endgenerate")) {
                    next();
                    return;
                }
                next();
            }
        }

        private VerilogModule parseModule() {
            final Token start = peek();
            expectWord("module");
            final String name = expectIdent();
            final VerilogModule mod = new VerilogModule(name, start.line);
            currentParams = mod.paramValues;
            if (matchSym("#")) {
                parseHeaderParams(mod);
            }
            if (matchSym("(")) {
                if (isWord("input") || isWord("output") || isWord("inout")) {
                    parseAnsiPorts(mod);
                } else {
                    parseNonAnsiPortList(mod);
                }
            }
            expectSym(";");
            while (peek().kind != TokKind.EOF && !isWord("endmodule")) {
                if (isWord("end") || isWord("endcase") || isWord("endgenerate")) {
                    final Token stray = next();
                    diagnostics.add(new Diagnostic(stray.line, stray.column, true,
                            "unexpected token in module body: " + stray.text));
                    continue;
                }
                try {
                    parseBodyItem(mod);
                } catch (ParseError pe) {
                    diagnostics.add(new Diagnostic(pe.line, pe.column, true, pe.getMessage()));
                    recoverBodyItem();
                }
            }
            if (!matchWord("endmodule")) {
                fail("unterminated module " + name + " (missing endmodule)");
            }
            if (matchSym(":")) {
                expectIdent();
            }
            return mod;
        }

        private void parseHeaderParams(VerilogModule mod) {
            expectSym("(");
            if (!peek().isSym(")")) {
                while (true) {
                    matchWord("parameter");
                    matchWord("localparam");
                    if (isWord("integer")) {
                        next();
                    }
                    if (isWord("signed")) {
                        next();
                    }
                    if (peek().isSym("[")) {
                        fail("vector parameter ranges are not supported");
                    }
                    final Token t = peek();
                    final String pname = expectIdent();
                    expectSym("=");
                    final int value = parseIntConst();
                    mod.params.add(new ParamDecl(pname, value, false, t.line));
                    mod.paramValues.put(pname, value);
                    if (!matchSym(",")) {
                        break;
                    }
                }
            }
            expectSym(")");
        }

        private void parseAnsiPorts(VerilogModule mod) {
            Direction curDir = Direction.IN;
            boolean curReg = false;
            Range curRange = new Range(0, 0);
            boolean haveDir = false;
            while (true) {
                if (isWord("input") || isWord("output") || isWord("inout")) {
                    final Token dirTok = next();
                    curDir = dirTok.text.equals("input") ? Direction.IN
                            : (dirTok.text.equals("output") ? Direction.OUT
                                    : Direction.INOUT);
                    curReg = false;
                    curRange = new Range(0, 0);
                    haveDir = true;
                    if (matchWord("reg")) {
                        curReg = true;
                    } else {
                        matchWord("wire");
                    }
                    if (matchWord("signed")) {
                        // signedness accepted, treated as unsigned
                    }
                    if (peek().isSym("[")) {
                        curRange = parseRange();
                    }
                } else if (!haveDir) {
                    fail("expected port direction but found '" + describe(peek()) + "'");
                }
                final Token t = peek();
                final String pname = expectIdent();
                mod.ports.add(new Port(pname, curDir, curRange, curReg, true, t.line));
                if (matchSym(",")) {
                    if (peek().isSym(")")) {
                        fail("trailing comma in port list");
                    }
                    continue;
                }
                break;
            }
            expectSym(")");
        }

        private void parseNonAnsiPortList(VerilogModule mod) {
            if (!peek().isSym(")")) {
                while (true) {
                    final Token t = peek();
                    final String pname = expectIdent();
                    mod.ports.add(new Port(pname, Direction.IN, new Range(0, 0), false,
                            false, t.line));
                    if (!matchSym(",")) {
                        break;
                    }
                }
            }
            expectSym(")");
        }

        private Range parseRange() {
            expectSym("[");
            final int msb = parseIntConst();
            expectSym(":");
            final int lsb = parseIntConst();
            expectSym("]");
            final Range range = new Range(msb, lsb);
            if (range.width < 1 || range.width > Value.MAX_WIDTH) {
                throw new ParseError(peek().line, peek().column,
                        "unsupported vector range " + range.text() + " (width must be 1.."
                                + Value.MAX_WIDTH + ")");
            }
            return range;
        }

        private int parseIntConst() {
            return parseConstAdditive();
        }

        private int parseConstAdditive() {
            int left = parseConstMultiplicative();
            while (peek().isSym("+") || peek().isSym("-")) {
                final String op = next().text;
                final int right = parseConstMultiplicative();
                left = op.equals("+") ? left + right : left - right;
            }
            return left;
        }

        private int parseConstMultiplicative() {
            int left = parseConstShift();
            while (peek().isSym("*") || peek().isSym("/") || peek().isSym("%")) {
                final Token t = next();
                final int right = parseConstShift();
                if ((t.text.equals("/") || t.text.equals("%")) && right == 0) {
                    throw new ParseError(t.line, t.column,
                            "division by zero in constant expression");
                }
                if (t.text.equals("*")) {
                    left = left * right;
                } else if (t.text.equals("/")) {
                    left = left / right;
                } else {
                    left = left - (left / right) * right;
                }
            }
            return left;
        }

        private int parseConstShift() {
            int left = parseConstUnary();
            while (peek().isSym("<<") || peek().isSym(">>")) {
                final String op = next().text;
                final int right = parseConstUnary();
                left = op.equals("<<") ? left * (1 << right) : left >> right;
            }
            return left;
        }

        private int parseConstUnary() {
            if (matchSym("-")) {
                return -parseConstUnary();
            }
            if (matchSym("+")) {
                return parseConstUnary();
            }
            if (matchSym("(")) {
                final int v = parseIntConst();
                expectSym(")");
                return v;
            }
            final Token t = peek();
            if (t.kind == TokKind.NUMBER) {
                next();
                final LiteralData data = parseLiteralData(t);
                if (data.hasUnknown) {
                    throw new ParseError(t.line, t.column,
                            "constant expression cannot contain x/z literal: " + t.text);
                }
                return data.intValue;
            }
            if (t.kind == TokKind.IDENT) {
                next();
                final Integer found = currentParams.get(t.text);
                if (found == null) {
                    throw new ParseError(t.line, t.column, "unknown parameter: " + t.text);
                }
                return found;
            }
            fail("expected constant expression but found '" + describe(t) + "'");
            return 0;
        }

        private void parseBodyItem(VerilogModule mod) {
            final Token t = peek();
            if (isWord("parameter") || isWord("localparam")) {
                parseParamDecl(mod);
                return;
            }
            if (isWord("input") || isWord("output") || isWord("inout")) {
                parsePortDecl(mod);
                return;
            }
            if (isWord("wire") || isWord("reg")) {
                parseNetDecl(mod);
                return;
            }
            if (isWord("assign")) {
                parseAssign(mod);
                return;
            }
            if (isWord("always")) {
                parseAlways(mod);
                return;
            }
            if (isWord("initial") || isWord("function") || isWord("task")
                    || isWord("generate") || isWord("defparam") || isWord("specify")
                    || isWord("always_ff") || isWord("always_comb")
                    || isWord("always_latch") || isWord("event")) {
                throw new ParseError(t.line, t.column, "unsupported construct: '" + t.text + "'");
            }
            if (isWord("real") || isWord("realtime") || isWord("time")
                    || isWord("integer") || isWord("genvar")) {
                throw new ParseError(t.line, t.column, "unsupported declaration: '" + t.text
                        + "'");
            }
            if (isWord("case") || isWord("casez") || isWord("casex") || isWord("for")
                    || isWord("while") || isWord("repeat")) {
                throw new ParseError(t.line, t.column, "unsupported construct: '" + t.text + "'");
            }
            if (t.kind == TokKind.IDENT) {
                if (!t.text.isEmpty() && t.text.charAt(0) == '$') {
                    throw new ParseError(t.line, t.column, "unsupported system task: " + t.text);
                }
                parseInstance(mod);
                return;
            }
            throw new ParseError(t.line, t.column,
                    "unexpected token in module body: '" + describe(t) + "'");
        }

        private void parseParamDecl(VerilogModule mod) {
            final Token start = next();
            final boolean local = start.text.equals("localparam");
            if (isWord("integer")) {
                next();
            }
            if (isWord("signed")) {
                next();
            }
            if (peek().isSym("[")) {
                fail("vector parameter declarations are not supported");
            }
            while (true) {
                final Token t = peek();
                final String pname = expectIdent();
                expectSym("=");
                final int value = parseIntConst();
                mod.params.add(new ParamDecl(pname, value, local, t.line));
                mod.paramValues.put(pname, value);
                if (!matchSym(",")) {
                    break;
                }
            }
            expectSym(";");
        }

        private void parsePortDecl(VerilogModule mod) {
            final Token dirTok = next();
            final Direction dir = dirTok.text.equals("input") ? Direction.IN
                    : (dirTok.text.equals("output") ? Direction.OUT : Direction.INOUT);
            boolean isReg = false;
            if (matchWord("reg")) {
                isReg = true;
            } else {
                matchWord("wire");
            }
            if (matchWord("signed")) {
                // accepted, treated as unsigned
            }
            Range range = new Range(0, 0);
            if (peek().isSym("[")) {
                range = parseRange();
            }
            while (true) {
                final Token t = peek();
                final String name = expectIdent();
                final Port existing = mod.port(name);
                if (existing == null) {
                    throw new ParseError(t.line, t.column, "port declaration '" + name
                            + "' is not in the module port list");
                }
                existing.direction = dir;
                existing.range = range;
                existing.isReg = isReg;
                existing.declared = true;
                if (!matchSym(",")) {
                    break;
                }
            }
            expectSym(";");
        }

        private void parseNetDecl(VerilogModule mod) {
            final Token kw = next();
            final SignalKind kind = kw.text.equals("reg") ? SignalKind.REG : SignalKind.WIRE;
            if (matchWord("signed")) {
                // accepted, treated as unsigned
            }
            Range range = new Range(0, 0);
            if (peek().isSym("[")) {
                range = parseRange();
            }
            while (true) {
                final Token t = peek();
                final String name = expectIdent();
                Expr init = null;
                if (matchSym("=")) {
                    init = parseExpr();
                }
                final Port existingPort = mod.port(name);
                if (existingPort != null) {
                    if (kind == SignalKind.REG) {
                        existingPort.isReg = true;
                    }
                } else {
                    mod.signals.add(new SignalDecl(name, kind, range, init, t.line));
                    if (kind == SignalKind.WIRE && init != null) {
                        mod.assigns.add(new ContAssign(new Target(name, TargetKind.WHOLE,
                                t.line), init, t.line));
                    }
                }
                if (!matchSym(",")) {
                    break;
                }
            }
            expectSym(";");
        }

        private void parseAssign(VerilogModule mod) {
            next();
            while (true) {
                final Token t = peek();
                final Target target = parseTarget();
                expectSym("=");
                final Expr value = parseExpr();
                mod.assigns.add(new ContAssign(target, value, t.line));
                if (!matchSym(",")) {
                    break;
                }
            }
            expectSym(";");
        }

        private Target parseTarget() {
            final Token t = peek();
            if (t.kind != TokKind.IDENT) {
                fail("expected assignment target but found '" + describe(t) + "'");
            }
            final String name = next().text;
            final Target target = new Target(name, TargetKind.WHOLE, t.line);
            if (matchSym("[")) {
                final int first = parseIntConst();
                if (matchSym(":")) {
                    final int second = parseIntConst();
                    target.kind = TargetKind.SLICE;
                    target.msb = first;
                    target.lsb = second;
                } else {
                    target.kind = TargetKind.BIT;
                    target.index = first;
                }
                expectSym("]");
            }
            return target;
        }

        private void parseAlways(VerilogModule mod) {
            final Token start = next();
            expectSym("@");
            boolean star = false;
            final List<SensItem> items = new ArrayList<>();
            if (matchSym("*")) {
                star = true;
            } else {
                expectSym("(");
                if (matchSym("*")) {
                    star = true;
                } else {
                    while (true) {
                        String edge = "";
                        if (isWord("posedge") || isWord("negedge")) {
                            edge = next().text;
                        } else if (isWord("edge")) {
                            throw new ParseError(peek().line, peek().column,
                                    "unsupported edge keyword in sensitivity list");
                        }
                        final String name = expectIdent();
                        items.add(new SensItem(edge, name));
                        if (isWord("or") || peek().isSym(",")) {
                            next();
                            continue;
                        }
                        break;
                    }
                }
                expectSym(")");
            }
            AlwaysKind kind = AlwaysKind.COMB;
            String clock = "";
            String edgeOut = "";
            if (!star) {
                if (items.size() == 1 && !items.get(0).edge.isEmpty()) {
                    kind = AlwaysKind.CLOCKED;
                    clock = items.get(0).name;
                    edgeOut = items.get(0).edge;
                } else {
                    boolean allLevel = !items.isEmpty();
                    for (final SensItem item : items) {
                        if (!item.edge.isEmpty()) {
                            allLevel = false;
                        }
                    }
                    if (!allLevel) {
                        throw new ParseError(start.line, start.column,
                                "unsupported always sensitivity list: only a single "
                                        + "posedge/negedge clock or @(*) is supported");
                    }
                }
            }
            final SeqStmt body = parseSeqStmt();
            mod.alwaysBlocks.add(new AlwaysBlock(kind, clock, edgeOut, body, start.line));
        }

        private SeqStmt parseSeqStmt() {
            final Token t = peek();
            if (isWord("begin")) {
                next();
                if (matchSym(":")) {
                    expectIdent();
                }
                final SeqStmt stmt = new SeqStmt();
                stmt.kind = SeqKind.BLOCK;
                stmt.line = t.line;
                while (peek().kind != TokKind.EOF && !isWord("end")) {
                    if (isWord("endmodule")) {
                        throw new ParseError(t.line, t.column,
                                "unterminated begin block in always");
                    }
                    stmt.body.add(parseSeqStmt());
                }
                if (!matchWord("end")) {
                    throw new ParseError(t.line, t.column,
                            "unterminated begin block in always");
                }
                if (matchSym(":")) {
                    expectIdent();
                }
                return stmt;
            }
            if (isWord("if")) {
                next();
                expectSym("(");
                final Expr cond = parseExpr();
                expectSym(")");
                final SeqStmt thenBody = parseSeqStmt();
                SeqStmt elseBody = null;
                if (matchWord("else")) {
                    elseBody = parseSeqStmt();
                }
                final SeqStmt stmt = new SeqStmt();
                stmt.kind = SeqKind.IF;
                stmt.line = t.line;
                stmt.condition = cond;
                stmt.thenBody = thenBody;
                stmt.elseBody = elseBody;
                return stmt;
            }
            if (isWord("case") || isWord("casez") || isWord("casex") || isWord("for")
                    || isWord("while") || isWord("repeat") || isWord("forever")
                    || isWord("fork")) {
                throw new ParseError(t.line, t.column,
                        "unsupported sequential statement: '" + t.text + "'");
            }
            if (peek().isSym("#")) {
                throw new ParseError(t.line, t.column,
                        "unsupported delay control in always block");
            }
            if (t.kind == TokKind.IDENT && !t.text.isEmpty() && t.text.charAt(0) == '$') {
                throw new ParseError(t.line, t.column, "unsupported system task: " + t.text);
            }
            if (t.kind != TokKind.IDENT) {
                throw new ParseError(t.line, t.column,
                        "expected sequential statement but found '" + describe(t) + "'");
            }
            final Target target = parseTarget();
            boolean nonBlocking = false;
            if (matchSym("<=")) {
                nonBlocking = true;
            } else if (matchSym("=")) {
                nonBlocking = false;
            } else {
                fail("expected '=' or '<=' in procedural assignment but found '"
                        + describe(peek()) + "'");
            }
            final Expr value = parseExpr();
            expectSym(";");
            final SeqStmt stmt = new SeqStmt();
            stmt.kind = SeqKind.ASSIGN;
            stmt.line = t.line;
            stmt.target = target;
            stmt.value = value;
            stmt.nonBlocking = nonBlocking;
            return stmt;
        }

        private void parseInstance(VerilogModule mod) {
            final Token t = peek();
            final String moduleName = expectIdent();
            if (peek().isSym("#")) {
                throw new ParseError(peek().line, peek().column,
                        "parameter override on module instance is not supported");
            }
            final String instName = expectIdent();
            expectSym("(");
            final List<PortConnection> connections = new ArrayList<>();
            if (!peek().isSym(")")) {
                while (true) {
                    final Token ct = peek();
                    if (matchSym(".")) {
                        final String formal = expectIdent();
                        expectSym("(");
                        if (peek().isSym(")")) {
                            throw new ParseError(ct.line, ct.column,
                                    "empty port connection ." + formal + "() is not supported");
                        }
                        final Expr actual = parseExpr();
                        expectSym(")");
                        connections.add(new PortConnection(formal, actual, ct.line));
                    } else {
                        final Expr actual = parseExpr();
                        connections.add(new PortConnection(null, actual, ct.line));
                    }
                    if (!matchSym(",")) {
                        break;
                    }
                }
            }
            expectSym(")");
            expectSym(";");
            mod.instances.add(new Instance(moduleName, instName, connections, t.line));
        }

        private Expr parseExpr() {
            return parseConditional();
        }

        private Expr parseConditional() {
            final Expr cond = parseLogicalOr();
            if (matchSym("?")) {
                final Expr yes = parseConditional();
                expectSym(":");
                final Expr no = parseConditional();
                return Expr.conditional(cond, yes, no, cond.line, cond.column);
            }
            return cond;
        }

        private Expr parseLogicalOr() {
            Expr left = parseLogicalAnd();
            while (matchSym("||")) {
                final Token t = peekAhead(-1);
                final Expr right = parseLogicalAnd();
                left = Expr.binary("||", left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseLogicalAnd() {
            Expr left = parseBitOr();
            while (matchSym("&&")) {
                final Token t = peekAhead(-1);
                final Expr right = parseBitOr();
                left = Expr.binary("&&", left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseBitOr() {
            Expr left = parseBitXor();
            while (matchSym("|")) {
                final Token t = peekAhead(-1);
                final Expr right = parseBitXor();
                left = Expr.binary("|", left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseBitXor() {
            Expr left = parseBitAnd();
            while (peek().isSym("^") || peek().isSym("~^") || peek().isSym("^~")) {
                final Token t = next();
                final Expr right = parseBitAnd();
                final String norm = t.text.equals("^") ? "^" : "~^";
                left = Expr.binary(norm, left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseBitAnd() {
            Expr left = parseEquality();
            while (matchSym("&")) {
                final Token t = peekAhead(-1);
                final Expr right = parseEquality();
                left = Expr.binary("&", left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseEquality() {
            Expr left = parseRelational();
            while (peek().isSym("==") || peek().isSym("!=")) {
                final Token t = next();
                final Expr right = parseRelational();
                left = Expr.binary(t.text, left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseRelational() {
            final Expr left = parseAdditive();
            if (peek().isSym("<") || peek().isSym("<=") || peek().isSym(">")
                    || peek().isSym(">=")) {
                final Token t = next();
                final Expr right = parseAdditive();
                return Expr.binary(t.text, left, right, t.line, t.column);
            }
            return left;
        }

        private Expr parseAdditive() {
            final Expr left = parseUnary();
            if (peek().isSym("+") || peek().isSym("-") || peek().isSym("*")
                    || peek().isSym("/") || peek().isSym("%") || peek().isSym("<<")
                    || peek().isSym(">>")) {
                final Token t = peek();
                fail("unsupported arithmetic operator '" + t.text
                        + "' in expression (only constant parameters support arithmetic)");
            }
            return left;
        }

        private Expr parseUnary() {
            final Token t = peek();
            if (matchSym("!") || matchSym("~")) {
                final String op = t.text;
                final Expr operand = parseUnary();
                return Expr.unary(op, operand, t.line, t.column);
            }
            if (peek().isSym("+") || peek().isSym("-")) {
                fail("unsupported unary operator '" + peek().text + "'");
            }
            return parsePrimary();
        }

        private Expr parsePrimary() {
            final Token t = peek();
            if (t.kind == TokKind.NUMBER) {
                next();
                final LiteralData data = parseLiteralData(t);
                return Expr.literal(data, t.line, t.column);
            }
            if (matchSym("(")) {
                final Expr inner = parseExpr();
                expectSym(")");
                return inner;
            }
            if (matchSym("{")) {
                if (peek().kind == TokKind.NUMBER && peekAhead(1).isSym("{")) {
                    final Token nt = next();
                    final LiteralData data = parseLiteralData(nt);
                    if (data.hasUnknown) {
                        throw new ParseError(nt.line, nt.column,
                                "replication count must be a constant");
                    }
                    final int count = data.intValue;
                    if (count < 1) {
                        throw new ParseError(nt.line, nt.column,
                                "replication count must be >= 1");
                    }
                    expectSym("{");
                    final Expr inner = parseExpr();
                    expectSym("}");
                    expectSym("}");
                    return Expr.replicate(count, inner, t.line, t.column);
                }
                final List<Expr> items = new ArrayList<>();
                if (peek().isSym("}")) {
                    fail("empty concatenation is not supported");
                }
                while (true) {
                    items.add(parseExpr());
                    if (!matchSym(",")) {
                        break;
                    }
                }
                expectSym("}");
                return Expr.concat(items, t.line, t.column);
            }
            if (t.kind == TokKind.IDENT) {
                next();
                if (matchSym("[")) {
                    final int first = parseIntConst();
                    if (matchSym(":")) {
                        final int second = parseIntConst();
                        expectSym("]");
                        return Expr.sliceSelect(t.text, first, second, t.line, t.column);
                    }
                    expectSym("]");
                    return Expr.bitSelect(t.text, first, t.line, t.column);
                }
                return Expr.ident(t.text, t.line, t.column);
            }
            throw new ParseError(t.line, t.column,
                    "unexpected token in expression: '" + describe(t) + "'");
        }
    }

    public static VerilogParseResult parseVerilog(String source) {
        return new Parser(source).parseDesign();
    }

    public static VerilogParseResult parseVerilogSources(List<String> sources) {
        final List<VerilogModule> modules = new ArrayList<>();
        final List<Diagnostic> diagnostics = new ArrayList<>();
        for (final String source : sources) {
            final VerilogParseResult result = new Parser(source).parseDesign();
            modules.addAll(result.model.modules);
            diagnostics.addAll(result.diagnostics);
        }
        return new VerilogParseResult(new VerilogModel(modules), diagnostics);
    }

    /* ---------------------------------------------------------------------- */
    /* Canonical printer                                                      */
    /* ---------------------------------------------------------------------- */

    private static final class VerilogPrinter {
        static String prettyPrint(VerilogModel model) {
            final StringBuilder out = new StringBuilder();
            for (int i = 0; i < model.modules.size(); i++) {
                if (i > 0) {
                    out.append('\n');
                }
                out.append(moduleText(model.modules.get(i)));
            }
            return out.toString();
        }

        private static String moduleText(VerilogModule mod) {
            final StringBuilder out = new StringBuilder();
            out.append("module ").append(mod.name);
            if (mod.ports.isEmpty()) {
                out.append(";\n");
            } else {
                out.append(" (\n");
                for (int i = 0; i < mod.ports.size(); i++) {
                    out.append("  ").append(portText(mod, mod.ports.get(i)));
                    out.append(i + 1 < mod.ports.size() ? ",\n" : "\n");
                }
                out.append(");\n");
            }
            for (final ParamDecl p : mod.params) {
                out.append("  ").append(p.local ? "localparam " : "parameter ")
                        .append(p.name).append(" = ").append(p.value).append(";\n");
            }
            for (final SignalDecl s : mod.signals) {
                out.append("  ").append(s.kind.text).append(' ');
                if (s.range.width > 1) {
                    out.append(s.range.text()).append(' ');
                }
                out.append(s.name);
                if (s.init != null) {
                    out.append(" = ").append(exprText(s.init));
                }
                out.append(";\n");
            }
            if (!mod.params.isEmpty() || !mod.signals.isEmpty()) {
                out.append('\n');
            }
            for (final ContAssign a : mod.assigns) {
                out.append("  assign ").append(targetText(a.target)).append(" = ")
                        .append(exprText(a.value)).append(";\n");
            }
            for (final Instance inst : mod.instances) {
                out.append(instanceText(inst));
            }
            for (final AlwaysBlock block : mod.alwaysBlocks) {
                out.append(alwaysText(block));
            }
            out.append("endmodule\n");
            return out.toString();
        }

        private static String portText(VerilogModule mod, Port p) {
            final StringBuilder text = new StringBuilder();
            text.append(p.direction == Direction.IN ? "input "
                    : (p.direction == Direction.OUT ? "output " : "inout "));
            final boolean isReg = (p.isReg || mod.isAssignedInAlways(p.name))
                    && p.direction == Direction.OUT;
            if (isReg) {
                text.append("reg ");
            }
            if (p.range.width > 1) {
                text.append(p.range.text()).append(' ');
            }
            return text.append(p.name).toString();
        }

        private static String targetText(Target t) {
            if (t.kind == TargetKind.WHOLE) {
                return t.name;
            }
            if (t.kind == TargetKind.BIT) {
                return t.name + "[" + t.index + "]";
            }
            return t.name + "[" + t.msb + ":" + t.lsb + "]";
        }

        static String exprText(Expr e) {
            if (e.kind == ExprKind.LITERAL) {
                return e.width + "'b" + e.bits;
            }
            if (e.kind == ExprKind.IDENT) {
                return e.name;
            }
            if (e.kind == ExprKind.BIT_SELECT) {
                return e.name + "[" + e.index + "]";
            }
            if (e.kind == ExprKind.SLICE) {
                return e.name + "[" + e.sliceMsb + ":" + e.sliceLsb + "]";
            }
            if (e.kind == ExprKind.CONCAT) {
                final StringBuilder text = new StringBuilder("{");
                for (int i = 0; i < e.items.size(); i++) {
                    if (i > 0) {
                        text.append(", ");
                    }
                    text.append(exprText(e.items.get(i)));
                }
                return text.append('}').toString();
            }
            if (e.kind == ExprKind.REPLICATE) {
                return "{" + e.repCount + "{" + exprText(requireExpr(e.left)) + "}}";
            }
            if (e.kind == ExprKind.UNARY) {
                final Expr operand = requireExpr(e.left);
                String inner = exprText(operand);
                if (operand.kind == ExprKind.BINARY || operand.kind == ExprKind.CONDITIONAL) {
                    inner = "(" + inner + ")";
                }
                return e.op + inner;
            }
            if (e.kind == ExprKind.BINARY) {
                final Expr left = requireExpr(e.left);
                final Expr right = requireExpr(e.right);
                String l = exprText(left);
                String r = exprText(right);
                if (left.kind == ExprKind.BINARY || left.kind == ExprKind.CONDITIONAL) {
                    l = "(" + l + ")";
                }
                if (right.kind == ExprKind.BINARY || right.kind == ExprKind.CONDITIONAL) {
                    r = "(" + r + ")";
                }
                return l + " " + e.op + " " + r;
            }
            if (e.kind == ExprKind.CONDITIONAL) {
                final Expr cond = requireExpr(e.left);
                final Expr yes = requireExpr(e.right);
                final Expr no = requireExpr(e.third);
                String c = exprText(cond);
                String y = exprText(yes);
                String n = exprText(no);
                if (cond.kind == ExprKind.CONDITIONAL) {
                    c = "(" + c + ")";
                }
                if (yes.kind == ExprKind.CONDITIONAL) {
                    y = "(" + y + ")";
                }
                if (no.kind == ExprKind.CONDITIONAL) {
                    n = "(" + n + ")";
                }
                return c + " ? " + y + " : " + n;
            }
            return "";
        }

        private static Expr requireExpr(Expr e) {
            return e == null ? new Expr() : e;
        }

        private static String instanceText(Instance inst) {
            final StringBuilder text = new StringBuilder();
            text.append("  ").append(inst.moduleName).append(' ').append(inst.instanceName)
                    .append(" (");
            for (int i = 0; i < inst.connections.size(); i++) {
                if (i > 0) {
                    text.append(", ");
                }
                final PortConnection c = inst.connections.get(i);
                if (c.formal != null) {
                    text.append('.').append(c.formal).append('(').append(exprText(c.actual))
                            .append(')');
                } else {
                    text.append(exprText(c.actual));
                }
            }
            return text.append(");\n").toString();
        }

        private static String alwaysText(AlwaysBlock block) {
            final StringBuilder out = new StringBuilder();
            if (block.kind == AlwaysKind.CLOCKED) {
                out.append("  always @(").append(block.edge).append(' ').append(block.clock)
                        .append(") begin\n");
            } else {
                out.append("  always @(*) begin\n");
            }
            out.append(seqText(block.body, "    "));
            out.append("  end\n");
            return out.toString();
        }

        private static String seqText(SeqStmt stmt, String indent) {
            if (stmt.kind == SeqKind.BLOCK) {
                final StringBuilder text = new StringBuilder();
                for (final SeqStmt s : stmt.body) {
                    text.append(seqText(s, indent));
                }
                return text.toString();
            }
            if (stmt.kind == SeqKind.IF) {
                final StringBuilder text = new StringBuilder();
                text.append(indent).append("if (").append(exprText(requireExpr(stmt.condition)))
                        .append(") begin\n");
                if (stmt.thenBody != null) {
                    text.append(seqText(stmt.thenBody, indent + "  "));
                }
                text.append(indent).append("end");
                if (stmt.elseBody != null) {
                    text.append(" else begin\n").append(seqText(stmt.elseBody, indent + "  "))
                            .append(indent).append("end");
                }
                return text.append('\n').toString();
            }
            if (stmt.kind == SeqKind.ASSIGN) {
                final Target target = stmt.target == null ? new Target() : stmt.target;
                final String op = stmt.nonBlocking ? " <= " : " = ";
                return indent + targetText(target) + op + exprText(requireExpr(stmt.value))
                        + ";\n";
            }
            return "";
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Validator                                                              */
    /* ---------------------------------------------------------------------- */

    private static final class ScopeInfo {
        final int width;
        final Range range;
        final boolean isParam;
        final boolean isInput;
        final boolean isReg;

        ScopeInfo(int width, Range range, boolean isParam, boolean isInput, boolean isReg) {
            this.width = width;
            this.range = range;
            this.isParam = isParam;
            this.isInput = isInput;
            this.isReg = isReg;
        }
    }

    private static final class VerilogValidator {
        private final List<Diagnostic> out = new ArrayList<>();

        static List<Diagnostic> validate(VerilogModel model) {
            final VerilogValidator v = new VerilogValidator();
            if (model == null) {
                v.add(0, true, "model is null");
                return v.out;
            }
            final Set<String> names = new HashSet<>();
            for (final VerilogModule mod : model.modules) {
                if (names.contains(mod.name)) {
                    v.add(mod.line, true, "duplicate module declaration: " + mod.name);
                }
                names.add(mod.name);
            }
            for (final VerilogModule mod : model.modules) {
                v.validateModule(model, mod);
            }
            return v.out;
        }

        private void add(int line, boolean error, String message) {
            out.add(new Diagnostic(line, 1, error, message));
        }

        private void validateModule(VerilogModel model, VerilogModule mod) {
            final Map<String, ScopeInfo> scope = new LinkedHashMap<>();
            final Set<String> portNames = new HashSet<>();
            for (final Port p : mod.ports) {
                if (portNames.contains(p.name)) {
                    add(p.line, true, "duplicate port '" + p.name + "' in module " + mod.name);
                }
                portNames.add(p.name);
                if (!p.declared) {
                    add(p.line, true, "port '" + p.name + "' in module " + mod.name
                            + " has no direction declaration");
                }
                if (p.range.width < 1 || p.range.width > Value.MAX_WIDTH) {
                    add(p.line, true, "port '" + p.name + "' width out of range");
                }
                scope.put(p.name, new ScopeInfo(p.range.width, p.range, false,
                        p.direction == Direction.IN, p.isReg));
            }
            for (final ParamDecl p : mod.params) {
                if (scope.containsKey(p.name)) {
                    add(p.line, true, "duplicate declaration: " + p.name);
                }
                scope.put(p.name, new ScopeInfo(32, null, true, false, false));
            }
            for (final SignalDecl s : mod.signals) {
                if (scope.containsKey(s.name)) {
                    add(s.line, true, "duplicate declaration: " + s.name);
                }
                if (s.range.width < 1 || s.range.width > Value.MAX_WIDTH) {
                    add(s.line, true, "signal '" + s.name + "' width out of range");
                }
                scope.put(s.name, new ScopeInfo(s.range.width, s.range, false, false,
                        s.kind == SignalKind.REG));
                if (s.init != null) {
                    checkExpr(s.init, scope);
                }
            }
            for (final ContAssign a : mod.assigns) {
                checkTarget(a.target, scope, a.line);
                final ScopeInfo info = scope.get(a.target.name);
                if (info != null && info.isReg) {
                    add(a.line, true, "continuous assignment to reg '" + a.target.name
                            + "' (use wire or an always block)");
                }
                checkExpr(a.value, scope);
            }
            for (final AlwaysBlock block : mod.alwaysBlocks) {
                if (block.kind == AlwaysKind.CLOCKED) {
                    final ScopeInfo cinfo = scope.get(block.clock);
                    if (cinfo == null) {
                        add(block.line, true, "clock signal '" + block.clock
                                + "' is not declared");
                    } else if (cinfo.isParam) {
                        add(block.line, true, "clock signal '" + block.clock
                                + "' cannot be a parameter");
                    }
                }
                checkSeq(block.body, scope);
            }
            for (final Instance inst : mod.instances) {
                validateInstance(model, mod, inst, scope);
            }
        }

        private void validateInstance(VerilogModel model, VerilogModule mod, Instance inst,
                Map<String, ScopeInfo> scope) {
            final VerilogModule child = model.module(inst.moduleName);
            if (child == null) {
                add(inst.line, true, "unknown module: " + inst.moduleName);
                return;
            }
            if (child.hasClockedAlways()) {
                add(inst.line, false, "instantiated module " + inst.moduleName
                        + " contains sequential logic; simulation of sequential instances"
                        + " is not supported");
            }
            final Set<String> mapped = new HashSet<>();
            int positional = 0;
            for (final PortConnection c : inst.connections) {
                Port formal = null;
                if (c.formal != null) {
                    formal = child.port(c.formal);
                    if (formal == null) {
                        add(c.line, true, "module " + inst.moduleName + " has no port '"
                                + c.formal + "'");
                        continue;
                    }
                } else {
                    if (positional >= child.ports.size()) {
                        add(c.line, true, "too many positional port connections for "
                                + inst.moduleName);
                        continue;
                    }
                    formal = child.ports.get(positional);
                    positional++;
                }
                if (mapped.contains(formal.name)) {
                    add(c.line, true, "port '" + formal.name
                            + "' connected more than once");
                }
                mapped.add(formal.name);
                checkExpr(c.actual, scope);
                if (formal.direction != Direction.IN) {
                    final Target target = exprToTarget(c.actual);
                    if (target == null) {
                        add(c.line, true, "actual for output port '" + formal.name
                                + "' must be a signal name, bit or slice");
                    } else {
                        checkTarget(target, scope, c.line);
                    }
                }
            }
            for (final Port p : child.ports) {
                if (!mapped.contains(p.name)) {
                    add(inst.line, false, "port '" + p.name + "' of " + inst.moduleName
                            + " is not connected");
                }
            }
            if (mod.name.isEmpty()) {
                return;
            }
        }

        static Target exprToTarget(Expr e) {
            final Target t = new Target();
            t.line = e.line;
            if (e.kind == ExprKind.IDENT) {
                t.name = e.name;
                t.kind = TargetKind.WHOLE;
                return t;
            }
            if (e.kind == ExprKind.BIT_SELECT) {
                t.name = e.name;
                t.kind = TargetKind.BIT;
                t.index = e.index;
                return t;
            }
            if (e.kind == ExprKind.SLICE) {
                t.name = e.name;
                t.kind = TargetKind.SLICE;
                t.msb = e.sliceMsb;
                t.lsb = e.sliceLsb;
                return t;
            }
            return null;
        }

        private void checkSeq(SeqStmt stmt, Map<String, ScopeInfo> scope) {
            if (stmt.kind == SeqKind.BLOCK) {
                for (final SeqStmt s : stmt.body) {
                    checkSeq(s, scope);
                }
                return;
            }
            if (stmt.kind == SeqKind.IF) {
                if (stmt.condition != null) {
                    checkExpr(stmt.condition, scope);
                }
                if (stmt.thenBody != null) {
                    checkSeq(stmt.thenBody, scope);
                }
                if (stmt.elseBody != null) {
                    checkSeq(stmt.elseBody, scope);
                }
                return;
            }
            if (stmt.kind == SeqKind.ASSIGN) {
                if (stmt.target == null) {
                    add(stmt.line, true, "missing assignment target");
                } else {
                    checkTarget(stmt.target, scope, stmt.line);
                }
                if (stmt.value != null) {
                    checkExpr(stmt.value, scope);
                }
            }
        }

        private void checkTarget(Target t, Map<String, ScopeInfo> scope, int line) {
            final ScopeInfo info = scope.get(t.name);
            if (info == null) {
                add(t.line > 0 ? t.line : line, true, "undeclared target: " + t.name);
                return;
            }
            if (info.isParam) {
                add(t.line > 0 ? t.line : line, true, "cannot assign to parameter: " + t.name);
                return;
            }
            if (info.isInput) {
                add(t.line > 0 ? t.line : line, true,
                        "cannot assign to input port: " + t.name);
            }
            if (t.kind == TargetKind.BIT) {
                if (info.range == null || info.range.indexToBit(t.index) < 0) {
                    add(t.line > 0 ? t.line : line, true,
                            "bit index " + t.index + " out of range for " + t.name);
                }
            }
            if (t.kind == TargetKind.SLICE) {
                final int w = t.sliceWidth();
                if (info.range == null || w < 1 || w > Value.MAX_WIDTH
                        || info.range.indexToBit(t.msb) < 0
                        || info.range.indexToBit(t.lsb) < 0) {
                    add(t.line > 0 ? t.line : line, true, "slice out of range for " + t.name);
                }
            }
        }

        private void checkExpr(Expr e, Map<String, ScopeInfo> scope) {
            if (e.kind == ExprKind.LITERAL) {
                return;
            }
            if (e.kind == ExprKind.IDENT) {
                if (!scope.containsKey(e.name)) {
                    add(e.line, true, "undeclared identifier: " + e.name);
                }
                return;
            }
            if (e.kind == ExprKind.BIT_SELECT) {
                final ScopeInfo info = scope.get(e.name);
                if (info == null) {
                    add(e.line, true, "undeclared identifier: " + e.name);
                    return;
                }
                if (info.isParam) {
                    add(e.line, true, "cannot bit-select parameter: " + e.name);
                    return;
                }
                if (info.range == null || info.range.indexToBit(e.index) < 0) {
                    add(e.line, true, "bit index " + e.index + " out of range for " + e.name);
                }
                return;
            }
            if (e.kind == ExprKind.SLICE) {
                final ScopeInfo info = scope.get(e.name);
                if (info == null) {
                    add(e.line, true, "undeclared identifier: " + e.name);
                    return;
                }
                if (info.isParam) {
                    add(e.line, true, "cannot slice parameter: " + e.name);
                    return;
                }
                final int w = Math.abs(e.sliceMsb - e.sliceLsb) + 1;
                if (info.range == null || w < 1 || w > Value.MAX_WIDTH
                        || info.range.indexToBit(e.sliceMsb) < 0
                        || info.range.indexToBit(e.sliceLsb) < 0) {
                    add(e.line, true, "slice out of range for " + e.name);
                }
                return;
            }
            if (e.kind == ExprKind.CONCAT) {
                int total = 0;
                boolean known = true;
                for (final Expr item : e.items) {
                    checkExpr(item, scope);
                    final int w = widthOf(item, scope);
                    if (w < 0) {
                        known = false;
                    } else {
                        total += w;
                    }
                }
                if (known && total > Value.MAX_WIDTH) {
                    add(e.line, true, "concatenation wider than " + Value.MAX_WIDTH + " bits");
                }
                return;
            }
            if (e.kind == ExprKind.REPLICATE) {
                if (e.repCount < 1) {
                    add(e.line, true, "replication count must be >= 1");
                }
                if (e.left != null) {
                    checkExpr(e.left, scope);
                    final int w = widthOf(e.left, scope);
                    if (w >= 0 && w * e.repCount > Value.MAX_WIDTH) {
                        add(e.line, true, "replication wider than " + Value.MAX_WIDTH + " bits");
                    }
                }
                return;
            }
            if (e.kind == ExprKind.UNARY) {
                if (e.left != null) {
                    checkExpr(e.left, scope);
                }
                return;
            }
            if (e.kind == ExprKind.BINARY) {
                if (e.left != null) {
                    checkExpr(e.left, scope);
                }
                if (e.right != null) {
                    checkExpr(e.right, scope);
                }
                return;
            }
            if (e.kind == ExprKind.CONDITIONAL) {
                if (e.left != null) {
                    checkExpr(e.left, scope);
                }
                if (e.right != null) {
                    checkExpr(e.right, scope);
                }
                if (e.third != null) {
                    checkExpr(e.third, scope);
                }
            }
        }

        private int widthOf(Expr e, Map<String, ScopeInfo> scope) {
            if (e.kind == ExprKind.LITERAL) {
                return e.width;
            }
            if (e.kind == ExprKind.IDENT) {
                final ScopeInfo info = scope.get(e.name);
                return info == null ? -1 : info.width;
            }
            if (e.kind == ExprKind.BIT_SELECT) {
                return 1;
            }
            if (e.kind == ExprKind.SLICE) {
                return Math.abs(e.sliceMsb - e.sliceLsb) + 1;
            }
            if (e.kind == ExprKind.CONCAT) {
                int total = 0;
                for (final Expr item : e.items) {
                    final int w = widthOf(item, scope);
                    if (w < 0) {
                        return -1;
                    }
                    total += w;
                }
                return total;
            }
            if (e.kind == ExprKind.REPLICATE) {
                if (e.left == null) {
                    return -1;
                }
                final int w = widthOf(e.left, scope);
                return w < 0 ? -1 : w * e.repCount;
            }
            if (e.kind == ExprKind.UNARY) {
                if (e.op.equals("!")) {
                    return 1;
                }
                return e.left == null ? -1 : widthOf(e.left, scope);
            }
            if (e.kind == ExprKind.BINARY) {
                if (e.op.equals("&&") || e.op.equals("||") || e.op.equals("==")
                        || e.op.equals("!=") || e.op.equals("<") || e.op.equals("<=")
                        || e.op.equals(">") || e.op.equals(">=")) {
                    return 1;
                }
                final int lw = e.left == null ? -1 : widthOf(e.left, scope);
                final int rw = e.right == null ? -1 : widthOf(e.right, scope);
                if (lw < 0 || rw < 0) {
                    return -1;
                }
                return Math.max(lw, rw);
            }
            if (e.kind == ExprKind.CONDITIONAL) {
                final int yw = e.right == null ? -1 : widthOf(e.right, scope);
                final int nw = e.third == null ? -1 : widthOf(e.third, scope);
                if (yw < 0 || nw < 0) {
                    return -1;
                }
                return Math.max(yw, nw);
            }
            return -1;
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Simulator                                                              */
    /* ---------------------------------------------------------------------- */

    private static final class SigMeta {
        final String name;
        final Range range;
        final Direction direction;

        SigMeta(String name, Range range, Direction direction) {
            this.name = name;
            this.range = range;
            this.direction = direction;
        }

        int width() {
            return range.width;
        }
    }

    private static final class PendingUpdate {
        final Target target;
        final Value value;

        PendingUpdate(Target target, Value value) {
            this.target = target;
            this.value = value;
        }
    }

    /** Deterministic four-state evaluator for the supported Verilog subset. */
    public static final class VerilogSimulator {
        private final VerilogModel model;
        private final VerilogModule mod;
        private final Map<String, SigMeta> meta = new LinkedHashMap<>();
        private final Map<String, Value> regState = new LinkedHashMap<>();
        private final Set<String> registerTargets = new LinkedHashSet<>();
        private boolean prevClock;
        private String lastError = "";

        public VerilogSimulator(VerilogModel model) {
            this(model, null);
        }

        public VerilogSimulator(VerilogModel model, String moduleName) {
            if (model == null) {
                throw new IllegalArgumentException("model must not be null");
            }
            this.model = model;
            VerilogModule found = null;
            if (moduleName != null) {
                found = model.module(moduleName);
            } else if (!model.modules.isEmpty()) {
                found = model.modules.get(0);
            }
            if (found == null) {
                throw new IllegalArgumentException("module not found: "
                        + (moduleName == null ? "<none>" : moduleName));
            }
            this.mod = found;
            final List<Diagnostic> diagnostics = VerilogValidator.validate(model);
            for (final Diagnostic d : diagnostics) {
                if (d.error) {
                    throw new IllegalArgumentException("invalid Verilog model: " + d.format());
                }
            }
            for (final Port p : mod.ports) {
                meta.put(p.name, new SigMeta(p.name, p.range, p.direction));
            }
            for (final SignalDecl s : mod.signals) {
                meta.put(s.name, new SigMeta(s.name, s.range, Direction.OUT));
            }
            for (final AlwaysBlock block : mod.alwaysBlocks) {
                if (block.kind == AlwaysKind.CLOCKED) {
                    collectTargets(block.body, registerTargets);
                }
            }
            for (final String name : registerTargets) {
                final SigMeta m = meta.get(name);
                regState.put(name, Value.unknown(m == null ? 1 : m.width()));
            }
        }

        private static void collectTargets(SeqStmt stmt, Set<String> out) {
            if (stmt.kind == SeqKind.ASSIGN) {
                if (stmt.target != null) {
                    out.add(stmt.target.name);
                }
                return;
            }
            if (stmt.kind == SeqKind.BLOCK) {
                for (final SeqStmt s : stmt.body) {
                    collectTargets(s, out);
                }
                return;
            }
            if (stmt.kind == SeqKind.IF) {
                if (stmt.thenBody != null) {
                    collectTargets(stmt.thenBody, out);
                }
                if (stmt.elseBody != null) {
                    collectTargets(stmt.elseBody, out);
                }
            }
        }

        public String moduleName() {
            return mod.name;
        }

        public String lastErrorMessage() {
            return lastError;
        }

        public boolean isSequential() {
            return !registerTargets.isEmpty();
        }

        public List<String> inputPortNames() {
            final List<String> out = new ArrayList<>();
            for (final Port p : mod.ports) {
                if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                    out.add(p.name);
                }
            }
            return out;
        }

        public List<String> outputPortNames() {
            final List<String> out = new ArrayList<>();
            for (final Port p : mod.ports) {
                if (p.direction != Direction.IN) {
                    out.add(p.name);
                }
            }
            return out;
        }

        public Map<String, Value> state() {
            return new LinkedHashMap<>(regState);
        }

        public void reset() {
            prevClock = false;
            lastError = "";
            for (final String name : registerTargets) {
                final SigMeta m = meta.get(name);
                regState.put(name, Value.unknown(m == null ? 1 : m.width()));
            }
        }

        public Map<String, Value> evaluate(Map<String, Value> inputs) {
            return evaluateInternal(inputs, null, false);
        }

        public Map<String, Value> evaluateClock(Map<String, Value> inputs, boolean clock) {
            return evaluateInternal(inputs, null, clock);
        }

        public Map<String, Value> step(Map<String, Value> inputs, boolean clock) {
            return evaluateInternal(inputs, null, clock);
        }

        public Map<String, Value> evaluateState(Map<String, Value> inputs,
                Map<String, Value> state, boolean clock) {
            final Map<String, Value> result = evaluateInternal(inputs, state, clock);
            for (final String name : registerTargets) {
                final Value v = regState.get(name);
                if (v != null) {
                    state.put(name, v);
                }
            }
            return result;
        }

        private Map<String, Value> evaluateInternal(Map<String, Value> inputs,
                Map<String, Value> state, boolean clock) {
            lastError = "";
            if (state != null) {
                for (final String name : registerTargets) {
                    final Value v = state.get(name);
                    if (v != null) {
                        regState.put(name, v);
                    }
                }
            }
            final Map<String, Value> env = new LinkedHashMap<>();
            for (final SigMeta m : meta.values()) {
                final Value reg = regState.get(m.name);
                env.put(m.name, reg != null ? fitWidth(reg, m.width())
                        : Value.unknown(m.width()));
            }
            if (inputs != null) {
                for (final Port p : mod.ports) {
                    if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                        final Value raw = inputs.get(p.name);
                        if (raw != null) {
                            env.put(p.name, fitWidth(raw, p.width()));
                        }
                    }
                }
            }
            settle(mod, env, meta, mod.paramValues, 0);
            final boolean rising = clock && !prevClock;
            final boolean falling = !clock && prevClock;
            boolean clockedFired = false;
            if (rising || falling) {
                for (final AlwaysBlock block : mod.alwaysBlocks) {
                    if (block.kind != AlwaysKind.CLOCKED) {
                        continue;
                    }
                    final boolean trigger = (block.edge.equals("posedge") && rising)
                            || (block.edge.equals("negedge") && falling);
                    if (!trigger) {
                        continue;
                    }
                    clockedFired = true;
                    final List<PendingUpdate> pending = new ArrayList<>();
                    collectPending(block.body, env, meta, mod.paramValues, pending);
                    applyPending(pending, env, meta);
                }
                if (clockedFired) {
                    settle(mod, env, meta, mod.paramValues, 0);
                }
            }
            prevClock = clock;
            final Map<String, Value> outputs = new LinkedHashMap<>();
            for (final Port p : mod.ports) {
                if (p.direction == Direction.IN) {
                    continue;
                }
                final Value v = env.get(p.name);
                outputs.put(p.name, fitWidth(v == null ? Value.unknown(p.width()) : v,
                        p.width()));
            }
            return outputs;
        }

        private void settle(VerilogModule module, Map<String, Value> env,
                Map<String, SigMeta> metaMap, Map<String, Integer> params, int depth) {
            if (depth > 16) {
                lastError = "component instantiation is nested too deeply (cycle?)";
                return;
            }
            final int maxIter = Math.min(1024, Math.max(32,
                    (module.assigns.size() + module.alwaysBlocks.size()
                            + module.instances.size()) * 8 + env.size() * 2));
            for (int iteration = 0; iteration < maxIter; iteration++) {
                boolean changed = false;
                for (final ContAssign a : module.assigns) {
                    try {
                        final Value v = evalExpr(a.value, env, metaMap, params);
                        if (applyTarget(a.target, v, env, metaMap)) {
                            changed = true;
                        }
                    } catch (EvalFailure failure) {
                        lastError = failure.getMessage();
                    }
                }
                for (final AlwaysBlock block : module.alwaysBlocks) {
                    if (block.kind != AlwaysKind.COMB) {
                        continue;
                    }
                    try {
                        if (execCombBody(block.body, env, metaMap, params)) {
                            changed = true;
                        }
                    } catch (EvalFailure failure) {
                        lastError = failure.getMessage();
                    }
                }
                for (final Instance inst : module.instances) {
                    try {
                        if (evalInstance(inst, env, metaMap, params, depth)) {
                            changed = true;
                        }
                    } catch (EvalFailure failure) {
                        lastError = failure.getMessage();
                    }
                }
                if (!changed) {
                    return;
                }
            }
            lastError = "combinational logic did not settle (combinational loop?)";
        }

        private boolean execCombBody(SeqStmt stmt, Map<String, Value> env,
                Map<String, SigMeta> metaMap, Map<String, Integer> params) {
            if (stmt.kind == SeqKind.BLOCK) {
                boolean changed = false;
                for (final SeqStmt s : stmt.body) {
                    if (execCombBody(s, env, metaMap, params)) {
                        changed = true;
                    }
                }
                return changed;
            }
            if (stmt.kind == SeqKind.IF) {
                final Expr cond = stmt.condition == null ? new Expr() : stmt.condition;
                final boolean take = truthyTri(evalExpr(cond, env, metaMap, params)) == 1;
                if (take) {
                    return stmt.thenBody != null
                            && execCombBody(stmt.thenBody, env, metaMap, params);
                }
                return stmt.elseBody != null
                        && execCombBody(stmt.elseBody, env, metaMap, params);
            }
            if (stmt.kind == SeqKind.ASSIGN) {
                if (stmt.target == null) {
                    throw new EvalFailure("missing assignment target");
                }
                final Expr value = stmt.value == null ? new Expr() : stmt.value;
                final Value v = evalExpr(value, env, metaMap, params);
                return applyTarget(stmt.target, v, env, metaMap);
            }
            return false;
        }

        private void collectPending(SeqStmt stmt, Map<String, Value> env,
                Map<String, SigMeta> metaMap, Map<String, Integer> params,
                List<PendingUpdate> pending) {
            if (stmt.kind == SeqKind.BLOCK) {
                for (final SeqStmt s : stmt.body) {
                    collectPending(s, env, metaMap, params, pending);
                }
                return;
            }
            if (stmt.kind == SeqKind.IF) {
                final Expr cond = stmt.condition == null ? new Expr() : stmt.condition;
                final boolean take = truthyTri(evalExpr(cond, env, metaMap, params)) == 1;
                if (take) {
                    if (stmt.thenBody != null) {
                        collectPending(stmt.thenBody, env, metaMap, params, pending);
                    }
                } else if (stmt.elseBody != null) {
                    collectPending(stmt.elseBody, env, metaMap, params, pending);
                }
                return;
            }
            if (stmt.kind == SeqKind.ASSIGN) {
                if (stmt.target == null) {
                    throw new EvalFailure("missing assignment target");
                }
                final Expr value = stmt.value == null ? new Expr() : stmt.value;
                final Value v = evalExpr(value, env, metaMap, params);
                pending.add(new PendingUpdate(stmt.target, v));
            }
        }

        private void applyPending(List<PendingUpdate> pending, Map<String, Value> env,
                Map<String, SigMeta> metaMap) {
            for (final PendingUpdate p : pending) {
                if (applyTarget(p.target, p.value, env, metaMap)) {
                    if (registerTargets.contains(p.target.name)) {
                        final SigMeta m = metaMap.get(p.target.name);
                        final Value updated = env.get(p.target.name);
                        if (updated != null && m != null) {
                            regState.put(p.target.name, fitWidth(updated, m.width()));
                        }
                    }
                }
            }
        }

        private boolean applyTarget(Target target, Value value, Map<String, Value> env,
                Map<String, SigMeta> metaMap) {
            final SigMeta m = metaMap.get(target.name);
            if (m == null) {
                throw new EvalFailure("assignment to undeclared signal: " + target.name);
            }
            final Value old = env.get(target.name);
            final Value base = old == null ? Value.unknown(m.width()) : old;
            if (target.kind == TargetKind.WHOLE) {
                final Value fit = fitWidth(value, m.width());
                if (!fit.equals(base)) {
                    env.put(target.name, fit);
                    return true;
                }
                return false;
            }
            if (target.kind == TargetKind.BIT) {
                final int pos = m.range.indexToBit(target.index);
                if (pos < 0 || pos >= base.width()) {
                    throw new EvalFailure("bit index " + target.index + " out of range for "
                            + target.name);
                }
                final Value fit = fitWidth(value, 1);
                if (base.get(pos) != fit.get(0)) {
                    env.put(target.name, base.set(pos, fit.get(0)));
                    return true;
                }
                return false;
            }
            final int w = target.sliceWidth();
            final int posMsb = m.range.indexToBit(target.msb);
            final int posLsb = m.range.indexToBit(target.lsb);
            if (posMsb < 0 || posLsb < 0 || w < 1) {
                throw new EvalFailure("slice out of range for " + target.name);
            }
            final Value fit = fitWidth(value, w);
            Value result = base;
            boolean changed = false;
            for (int k = 0; k < w; k++) {
                final int idx = target.msb >= target.lsb ? target.lsb + k : target.lsb - k;
                final int pos = m.range.indexToBit(idx);
                if (pos < 0 || pos >= result.width()) {
                    throw new EvalFailure("slice index out of range for " + target.name);
                }
                final Value.Signal bit = fit.get(k);
                if (result.get(pos) != bit) {
                    result = result.set(pos, bit);
                    changed = true;
                }
            }
            if (changed) {
                env.put(target.name, result);
            }
            return changed;
        }

        private boolean evalInstance(Instance inst, Map<String, Value> env,
                Map<String, SigMeta> metaMap, Map<String, Integer> params, int depth) {
            final VerilogModule child = model.module(inst.moduleName);
            if (child == null) {
                throw new EvalFailure("unknown module: " + inst.moduleName);
            }
            if (child.hasClockedAlways()) {
                throw new EvalFailure("sequential module instantiation is not supported: "
                        + inst.moduleName);
            }
            final Map<String, Expr> actuals = new LinkedHashMap<>();
            int positional = 0;
            for (final PortConnection c : inst.connections) {
                Port formal = null;
                if (c.formal != null) {
                    formal = child.port(c.formal);
                    if (formal == null) {
                        throw new EvalFailure("module " + inst.moduleName + " has no port '"
                                + c.formal + "'");
                    }
                } else {
                    if (positional >= child.ports.size()) {
                        throw new EvalFailure("too many positional connections for "
                                + inst.moduleName);
                    }
                    formal = child.ports.get(positional);
                    positional++;
                }
                actuals.put(formal.name, c.actual);
            }
            final Map<String, SigMeta> childMeta = new LinkedHashMap<>();
            final Map<String, Value> childEnv = new LinkedHashMap<>();
            for (final Port p : child.ports) {
                childMeta.put(p.name, new SigMeta(p.name, p.range, p.direction));
                childEnv.put(p.name, Value.unknown(p.width()));
            }
            for (final SignalDecl s : child.signals) {
                childMeta.put(s.name, new SigMeta(s.name, s.range, Direction.OUT));
                childEnv.put(s.name, Value.unknown(s.width()));
            }
            for (final Port p : child.ports) {
                if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                    final Expr actual = actuals.get(p.name);
                    Value v = Value.unknown(p.width());
                    if (actual != null) {
                        v = fitWidth(evalExpr(actual, env, metaMap, params), p.width());
                    }
                    childEnv.put(p.name, v);
                }
            }
            settle(child, childEnv, childMeta, child.paramValues, depth + 1);
            boolean changed = false;
            for (final Port p : child.ports) {
                if (p.direction == Direction.IN) {
                    continue;
                }
                final Expr actual = actuals.get(p.name);
                if (actual == null) {
                    continue;
                }
                final Target target = VerilogValidator.exprToTarget(actual);
                if (target == null) {
                    throw new EvalFailure("output port '" + p.name
                            + "' actual must be a signal name, bit or slice");
                }
                final Value v = childEnv.get(p.name);
                if (v != null) {
                    final Value fit = fitWidth(v, p.width());
                    if (applyTarget(target, fit, env, metaMap)) {
                        changed = true;
                    }
                }
            }
            return changed;
        }

        private Value evalExpr(Expr e, Map<String, Value> env, Map<String, SigMeta> metaMap,
                Map<String, Integer> params) {
            if (e.kind == ExprKind.LITERAL) {
                return literalValue(e.bits, e.width);
            }
            if (e.kind == ExprKind.IDENT) {
                final Value v = env.get(e.name);
                if (v != null) {
                    return v;
                }
                final Integer p = params.get(e.name);
                if (p != null) {
                    return intToValue(p);
                }
                throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
            }
            if (e.kind == ExprKind.BIT_SELECT) {
                final SigMeta m = metaMap.get(e.name);
                final Value v = env.get(e.name);
                if (m == null || v == null) {
                    throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
                }
                final int pos = m.range.indexToBit(e.index);
                if (pos < 0 || pos >= v.width()) {
                    return Value.UNKNOWN;
                }
                return singleBit(v.get(pos));
            }
            if (e.kind == ExprKind.SLICE) {
                final SigMeta m = metaMap.get(e.name);
                final Value v = env.get(e.name);
                if (m == null || v == null) {
                    throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
                }
                final int w = Math.abs(e.sliceMsb - e.sliceLsb) + 1;
                if (w < 1 || w > Value.MAX_WIDTH) {
                    throw new EvalFailure("invalid slice width on " + e.name);
                }
                Value out = Value.unknown(w);
                for (int k = 0; k < w; k++) {
                    final int idx = e.sliceMsb >= e.sliceLsb ? e.sliceLsb + k : e.sliceLsb - k;
                    final int pos = m.range.indexToBit(idx);
                    final Value.Signal bit = pos >= 0 && pos < v.width()
                            ? v.get(pos) : Value.Signal.UNKNOWN;
                    out = out.set(k, bit);
                }
                return out;
            }
            if (e.kind == ExprKind.CONCAT) {
                int total = 0;
                final List<Value> vals = new ArrayList<>();
                for (final Expr item : e.items) {
                    final Value v = evalExpr(item, env, metaMap, params);
                    vals.add(v);
                    total += v.width();
                }
                if (total < 1 || total > Value.MAX_WIDTH) {
                    throw new EvalFailure("concatenation width " + total + " out of range");
                }
                Value out = Value.unknown(total);
                int bitPos = total - 1;
                for (final Value v : vals) {
                    for (int k = v.width() - 1; k >= 0; k--) {
                        out = out.set(bitPos, v.get(k));
                        bitPos--;
                    }
                }
                return out;
            }
            if (e.kind == ExprKind.REPLICATE) {
                final Expr inner = e.left == null ? new Expr() : e.left;
                final Value v = evalExpr(inner, env, metaMap, params);
                final int count = e.repCount;
                if (count < 1) {
                    throw new EvalFailure("replication count must be >= 1");
                }
                final int total = v.width() * count;
                if (total < 1 || total > Value.MAX_WIDTH) {
                    throw new EvalFailure("replication width " + total + " out of range");
                }
                Value out = Value.unknown(total);
                for (int rep = 0; rep < count; rep++) {
                    final int base = (count - 1 - rep) * v.width();
                    for (int k = 0; k < v.width(); k++) {
                        out = out.set(base + k, v.get(k));
                    }
                }
                return out;
            }
            if (e.kind == ExprKind.UNARY) {
                final Expr operand = e.left == null ? new Expr() : e.left;
                final Value v = evalExpr(operand, env, metaMap, params);
                if (e.op.equals("~")) {
                    return v.not();
                }
                if (e.op.equals("!")) {
                    final int tri = truthyTri(v);
                    if (tri == 1) {
                        return Value.FALSE;
                    }
                    if (tri == 0) {
                        return Value.TRUE;
                    }
                    return Value.UNKNOWN;
                }
                throw new EvalFailure("unsupported unary operator: " + e.op);
            }
            if (e.kind == ExprKind.BINARY) {
                final Expr leftE = e.left == null ? new Expr() : e.left;
                final Expr rightE = e.right == null ? new Expr() : e.right;
                final Value a = evalExpr(leftE, env, metaMap, params);
                final Value b = evalExpr(rightE, env, metaMap, params);
                if (e.op.equals("&")) {
                    return a.and(b);
                }
                if (e.op.equals("|")) {
                    return a.or(b);
                }
                if (e.op.equals("^")) {
                    return a.xor(b);
                }
                if (e.op.equals("~^")) {
                    return a.xor(b).not();
                }
                if (e.op.equals("&&")) {
                    final int ta = truthyTri(a);
                    final int tb = truthyTri(b);
                    if (ta == 0 || tb == 0) {
                        return Value.FALSE;
                    }
                    if (ta == 1 && tb == 1) {
                        return Value.TRUE;
                    }
                    return Value.UNKNOWN;
                }
                if (e.op.equals("||")) {
                    final int ta = truthyTri(a);
                    final int tb = truthyTri(b);
                    if (ta == 1 || tb == 1) {
                        return Value.TRUE;
                    }
                    if (ta == 0 && tb == 0) {
                        return Value.FALSE;
                    }
                    return Value.UNKNOWN;
                }
                if (e.op.equals("==") || e.op.equals("!=") || e.op.equals("<")
                        || e.op.equals("<=") || e.op.equals(">") || e.op.equals(">=")) {
                    return compareValues(a, b, e.op);
                }
                throw new EvalFailure("unsupported binary operator: " + e.op);
            }
            if (e.kind == ExprKind.CONDITIONAL) {
                final Expr cond = e.left == null ? new Expr() : e.left;
                final Expr yes = e.right == null ? new Expr() : e.right;
                final Expr no = e.third == null ? new Expr() : e.third;
                final int tri = truthyTri(evalExpr(cond, env, metaMap, params));
                final Value yv = evalExpr(yes, env, metaMap, params);
                final Value nv = evalExpr(no, env, metaMap, params);
                final int w = Math.max(yv.width(), nv.width());
                if (tri == 1) {
                    return fitWidth(yv, w);
                }
                if (tri == 0) {
                    return fitWidth(nv, w);
                }
                return Value.unknown(w);
            }
            throw new EvalFailure("cannot evaluate expression kind");
        }

        private int truthyTri(Value v) {
            boolean unknown = false;
            for (int i = 0; i < v.width(); i++) {
                final Value.Signal bit = v.get(i);
                if (bit == Value.Signal.TRUE) {
                    return 1;
                }
                if (bit != Value.Signal.FALSE) {
                    unknown = true;
                }
            }
            return unknown ? -1 : 0;
        }

        private Value compareValues(Value a, Value b, String op) {
            final int w = Math.max(a.width(), b.width());
            final Value av = fitWidth(a, w);
            final Value bv = fitWidth(b, w);
            boolean anyUnknown = false;
            int cmp = 0;
            for (int i = w - 1; i >= 0; i--) {
                final Value.Signal ab = av.get(i);
                final Value.Signal bb = bv.get(i);
                if (ab != Value.Signal.TRUE && ab != Value.Signal.FALSE) {
                    anyUnknown = true;
                }
                if (bb != Value.Signal.TRUE && bb != Value.Signal.FALSE) {
                    anyUnknown = true;
                }
                if (cmp == 0 && !anyUnknown) {
                    final int ai = ab == Value.Signal.TRUE ? 1 : 0;
                    final int bi = bb == Value.Signal.TRUE ? 1 : 0;
                    if (ai != bi) {
                        cmp = ai > bi ? 1 : -1;
                    }
                }
            }
            if (anyUnknown) {
                return Value.UNKNOWN;
            }
            final boolean result;
            if (op.equals("==")) {
                result = cmp == 0;
            } else if (op.equals("!=")) {
                result = cmp != 0;
            } else if (op.equals("<")) {
                result = cmp < 0;
            } else if (op.equals("<=")) {
                result = cmp <= 0;
            } else if (op.equals(">")) {
                result = cmp > 0;
            } else {
                result = cmp >= 0;
            }
            return result ? Value.TRUE : Value.FALSE;
        }

        private static Value singleBit(Value.Signal sig) {
            if (sig == Value.Signal.TRUE) {
                return Value.TRUE;
            }
            if (sig == Value.Signal.FALSE) {
                return Value.FALSE;
            }
            if (sig == Value.Signal.UNKNOWN) {
                return Value.UNKNOWN;
            }
            return Value.ERROR;
        }

        private static Value literalValue(String bits, int width) {
            Value out = Value.unknown(width);
            for (int k = 0; k < width; k++) {
                final char ch = bits.charAt(width - 1 - k);
                if (ch == '1') {
                    out = out.set(k, Value.Signal.TRUE);
                } else if (ch == '0') {
                    out = out.set(k, Value.Signal.FALSE);
                } else {
                    out = out.set(k, Value.Signal.UNKNOWN);
                }
            }
            return out;
        }

        private static Value intToValue(int value) {
            return Value.known(32, (long) value);
        }

        private static Value fitWidth(Value v, int width) {
            if (v.width() == width) {
                return v;
            }
            if (v.width() < width) {
                return v.extendWidth(width, Value.FALSE);
            }
            Value out = Value.unknown(width);
            for (int i = 0; i < width; i++) {
                out = out.set(i, v.get(i));
            }
            return out;
        }
    }
}
