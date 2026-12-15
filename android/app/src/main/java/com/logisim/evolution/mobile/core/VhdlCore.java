package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * VHDL subset model, parser, validator, serializer and simulator.
 *
 * <p>Supported subset: entity declarations (optional generics, ports with in/out/inout,
 * std_logic/std_ulogic/std_logic_vector/std_ulogic_vector and literal downto/to ranges),
 * architectures with signal and constant declarations, component declarations and
 * instantiations (port maps), concurrent conditional/selected signal assignments
 * (=, /=, and, or, xor, nand, nor, xnor, not, &amp;, bit-select and slices) and clocked
 * processes (rising_edge(clk) or clk'event; optional asynchronous reset). Comments and
 * library/use clauses are ignored. Everything else is reported with line-numbered
 * diagnostics.
 */
public final class VhdlCore {

    private VhdlCore() {
    }

    public enum Direction {
        IN,
        OUT,
        INOUT
    }

    public enum PortType {
        STD_LOGIC,
        STD_ULOGIC,
        STD_LOGIC_VECTOR,
        STD_ULOGIC_VECTOR
    }

    public enum TargetKind {
        WHOLE,
        BIT,
        SLICE
    }

    public enum ExprKind {
        BIT,
        STRING,
        HEX,
        INT,
        IDENT,
        INDEX,
        SLICE,
        UNARY,
        BINARY
    }

    public enum StmtKind {
        CONDITIONAL_ASSIGN,
        SELECTED_ASSIGN,
        PROCESS,
        INSTANCE
    }

    public enum SeqKind {
        ASSIGN,
        IF
    }

    /** Line/column diagnostic. */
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

    /** Literal vector range; left is the MSB side and right is the LSB side. */
    public static final class Range {
        public final int left;
        public final int right;
        public final boolean downto;

        public Range(int left, int right, boolean downto) {
            this.left = left;
            this.right = right;
            this.downto = downto;
        }

        public int width() {
            return downto ? left - right + 1 : right - left + 1;
        }

        public boolean isVector() {
            return width() > 1;
        }

        /** Maps a VHDL index to a Value bit position (0 = LSB); -1 when out of range. */
        public int indexToBit(int index) {
            final int pos = downto ? index - right : right - index;
            return pos < 0 || pos >= width() ? -1 : pos;
        }

        public int bitToIndex(int bit) {
            return downto ? right + bit : right - bit;
        }

        public String text() {
            return left + (downto ? " downto " : " to ") + right;
        }

        @Override
        public String toString() {
            return text();
        }
    }

    public static final class Port {
        public final String name;
        public final Direction direction;
        public final PortType type;
        public final Range range;
        public final int line;

        public Port(String name, Direction direction, PortType type, Range range, int line) {
            this.name = name;
            this.direction = direction;
            this.type = type;
            this.range = range;
            this.line = line;
        }

        public int width() {
            return range.width();
        }

        public boolean isVector() {
            return range.isVector();
        }
    }

    public static final class GenericDecl {
        public final String name;
        public final String typeName;
        public final Expr defaultValue;
        public final int line;

        public GenericDecl(String name, String typeName, Expr defaultValue, int line) {
            this.name = name;
            this.typeName = typeName;
            this.defaultValue = defaultValue;
            this.line = line;
        }
    }

    public static final class SignalDecl {
        public final String name;
        public final PortType type;
        public final Range range;
        public final Expr initExpr;
        public final int line;

        public SignalDecl(String name, PortType type, Range range, Expr initExpr, int line) {
            this.name = name;
            this.type = type;
            this.range = range;
            this.initExpr = initExpr;
            this.line = line;
        }

        public int width() {
            return range.width();
        }
    }

    public static final class ConstantDecl {
        public final String name;
        public final PortType type;
        public final Range range;
        public final Expr value;
        public final int line;

        public ConstantDecl(String name, PortType type, Range range, Expr value, int line) {
            this.name = name;
            this.type = type;
            this.range = range;
            this.value = value;
            this.line = line;
        }

        public int width() {
            return range.width();
        }
    }

    public static final class ComponentDecl {
        public final String name;
        public final List<GenericDecl> generics;
        public final List<Port> ports;
        public final int line;

        public ComponentDecl(String name, List<GenericDecl> generics, List<Port> ports, int line) {
            this.name = name;
            this.generics = List.copyOf(generics);
            this.ports = List.copyOf(ports);
            this.line = line;
        }
    }

    public static final class Target {
        public String name;
        public TargetKind kind = TargetKind.WHOLE;
        public int index;
        public int left;
        public int right;
        public boolean downto = true;
        public int line;

        public Target() {
        }

        public Target(String name, TargetKind kind, int line) {
            this.name = name;
            this.kind = kind;
            this.line = line;
        }

        public int sliceWidth() {
            return downto ? left - right + 1 : right - left + 1;
        }
    }

    public static final class Expr {
        public ExprKind kind;
        public String name;
        public String text;
        public int intValue;
        public Expr left;
        public Expr right;
        public int index;
        public int sliceLeft;
        public int sliceRight;
        public boolean downto = true;
        public int line;

        public static Expr bit(String bit, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.BIT;
            e.text = bit.toLowerCase(Locale.ROOT);
            e.line = line;
            return e;
        }

        public static Expr string(String bits, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.STRING;
            e.text = bits;
            e.line = line;
            return e;
        }

        public static Expr hex(String digits, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.HEX;
            e.text = digits.toLowerCase(Locale.ROOT);
            e.line = line;
            return e;
        }

        public static Expr integer(int value, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.INT;
            e.intValue = value;
            e.text = String.valueOf(value);
            e.line = line;
            return e;
        }

        public static Expr ident(String name, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.IDENT;
            e.name = name;
            e.line = line;
            return e;
        }

        public static Expr indexOf(String name, int index, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.INDEX;
            e.name = name;
            e.index = index;
            e.line = line;
            return e;
        }

        public static Expr sliceOf(String name, int left, int right, boolean downto, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.SLICE;
            e.name = name;
            e.sliceLeft = left;
            e.sliceRight = right;
            e.downto = downto;
            e.line = line;
            return e;
        }

        public static Expr unary(String op, Expr operand, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.UNARY;
            e.name = op;
            e.left = operand;
            e.line = line;
            return e;
        }

        public static Expr binary(String op, Expr left, Expr right, int line) {
            final Expr e = new Expr();
            e.kind = ExprKind.BINARY;
            e.name = op;
            e.left = left;
            e.right = right;
            e.line = line;
            return e;
        }
    }

    public static final class AssignArm {
        public Expr value;
        public Expr condition;
        public List<Expr> choices;
        public boolean others;
        public int line;
    }

    public static final class PortMap {
        public String formal;
        public Expr actual;
        public int line;

        public PortMap(String formal, Expr actual, int line) {
            this.formal = formal;
            this.actual = actual;
            this.line = line;
        }
    }

    public static final class SeqStmt {
        public SeqKind kind;
        public int line;
        public Target target;
        public Expr value;
        public Expr condition;
        public List<SeqStmt> thenBody;
        public List<SeqStmt> elseBody;
    }

    public static final class Stmt {
        public StmtKind kind;
        public int line;
        public Target target;
        public List<AssignArm> arms;
        public Expr selector;
        public String label;
        public List<String> sensitivity;
        public String clock;
        public Expr asyncResetCondition;
        public List<SeqStmt> resetBody;
        public List<SeqStmt> clockBody;
        public String componentName;
        public List<PortMap> portMaps;
    }

    public static final class Entity {
        public final String name;
        public final List<GenericDecl> generics;
        public final List<Port> ports;
        public final int line;

        public Entity(String name, List<GenericDecl> generics, List<Port> ports, int line) {
            this.name = name;
            this.generics = List.copyOf(generics);
            this.ports = List.copyOf(ports);
            this.line = line;
        }
    }

    public static final class Architecture {
        public final String name;
        public final String entityName;
        public final int line;
        public final List<SignalDecl> signals = new ArrayList<>();
        public final List<ConstantDecl> constants = new ArrayList<>();
        public final List<ComponentDecl> components = new ArrayList<>();
        public final List<Stmt> statements = new ArrayList<>();

        public Architecture(String name, String entityName, int line) {
            this.name = name;
            this.entityName = entityName;
            this.line = line;
        }
    }

    public static final class VhdlModel {
        public final List<Entity> entities;
        public final List<Architecture> architectures;

        public VhdlModel(List<Entity> entities, List<Architecture> architectures) {
            this.entities = List.copyOf(entities);
            this.architectures = List.copyOf(architectures);
        }

        public Entity entity(String name) {
            if (name == null) {
                return null;
            }
            for (final Entity e : entities) {
                if (e.name.equalsIgnoreCase(name)) {
                    return e;
                }
            }
            return null;
        }

        public Architecture architectureFor(String entityName) {
            if (entityName == null) {
                return null;
            }
            for (final Architecture a : architectures) {
                if (a.entityName.equalsIgnoreCase(entityName)) {
                    return a;
                }
            }
            return null;
        }

        public String toVhdl() {
            return VhdlCore.toVhdl(this);
        }

        public List<Diagnostic> validate() {
            return VhdlCore.validate(this);
        }
    }

    public static final class VhdlParseResult {
        public final VhdlModel model;
        public final List<Diagnostic> diagnostics;

        public VhdlParseResult(VhdlModel model, List<Diagnostic> diagnostics) {
            this.model = model;
            this.diagnostics = List.copyOf(diagnostics);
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
            for (final Diagnostic d : diagnostics) {
                if (sb.length() > 0) {
                    sb.append('\n');
                }
                sb.append(d.format());
            }
            return sb.toString();
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Public API                                                              */
    /* ---------------------------------------------------------------------- */

    public static VhdlParseResult parse(String text) {
        return new Parser(text == null ? "" : text).parseDesign();
    }

    public static List<Diagnostic> validate(VhdlModel model) {
        return Validator.validate(model);
    }

    public static String toVhdl(VhdlModel model) {
        return Generator.prettyPrint(model);
    }

    public static String template(String entityName, List<Port> ports) {
        return Generator.prettyPrint(templateModel(entityName, ports));
    }

    public static VhdlModel templateModel(String entityName, List<Port> ports) {
        final String name = entityName == null || entityName.isBlank()
                ? "circuit" : entityName.trim().toLowerCase(Locale.ROOT);
        return new VhdlModel(
                List.of(new Entity(name, List.of(), ports == null ? List.of() : ports, 1)),
                List.of(new Architecture("rtl", name, 1)));
    }

    /** Convenience factory for a port specification (width 1 = std_logic). */
    public static Port port(String name, Direction direction, int width) {
        final int w = Math.max(1, Math.min(Value.MAX_WIDTH, width));
        final Range range = new Range(w - 1, 0, true);
        return new Port(name.toLowerCase(Locale.ROOT), direction,
                w > 1 ? PortType.STD_LOGIC_VECTOR : PortType.STD_LOGIC, range, 1);
    }

    public static VhdlSimulator simulator(VhdlModel model) {
        return new VhdlSimulator(model);
    }

    /* ---------------------------------------------------------------------- */
    /* Lexer / parser                                                          */
    /* ---------------------------------------------------------------------- */

    private enum TokKind {
        IDENT,
        NUMBER,
        STRING,
        CHAR,
        SYMBOL,
        EOF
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

    private static final class Parser {
        private final List<Token> tokens = new ArrayList<>();
        private final List<Diagnostic> diagnostics = new ArrayList<>();
        private final List<Entity> entities = new ArrayList<>();
        private final List<Architecture> architectures = new ArrayList<>();
        private int pos;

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
                if (c == '-' && i + 1 < n && src.charAt(i + 1) == '-') {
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
                if (Character.isLetter(c) || c == '_') {
                    final int start = i;
                    final int startCol = col;
                    while (i < n && (Character.isLetterOrDigit(src.charAt(i))
                            || src.charAt(i) == '_')) {
                        i++;
                        col++;
                    }
                    tokens.add(new Token(TokKind.IDENT,
                            src.substring(start, i).toLowerCase(Locale.ROOT), line, startCol));
                    continue;
                }
                if (Character.isDigit(c)) {
                    final int start = i;
                    final int startCol = col;
                    while (i < n && Character.isDigit(src.charAt(i))) {
                        i++;
                        col++;
                    }
                    tokens.add(new Token(TokKind.NUMBER, src.substring(start, i), line, startCol));
                    continue;
                }
                if (c == '"') {
                    final int startCol = col;
                    i++;
                    col++;
                    final StringBuilder sb = new StringBuilder();
                    boolean closed = false;
                    while (i < n) {
                        final char d = src.charAt(i);
                        if (d == '\n') {
                            break;
                        }
                        if (d == '"') {
                            if (i + 1 < n && src.charAt(i + 1) == '"') {
                                sb.append('"');
                                i += 2;
                                col += 2;
                                continue;
                            }
                            i++;
                            col++;
                            closed = true;
                            break;
                        }
                        sb.append(d);
                        i++;
                        col++;
                    }
                    if (!closed) {
                        diagnostics.add(new Diagnostic(line, startCol, true,
                                "unterminated string literal"));
                    }
                    tokens.add(new Token(TokKind.STRING, sb.toString(), line, startCol));
                    continue;
                }
                if (c == '\'') {
                    if (i + 2 < n && src.charAt(i + 2) == '\'' && src.charAt(i + 1) != '\n') {
                        tokens.add(new Token(TokKind.CHAR,
                                String.valueOf(src.charAt(i + 1)).toLowerCase(Locale.ROOT),
                                line, col));
                        i += 3;
                        col += 3;
                        continue;
                    }
                    tokens.add(new Token(TokKind.SYMBOL, "'", line, col));
                    i++;
                    col++;
                    continue;
                }
                final String two = i + 1 < n ? src.substring(i, i + 2) : "";
                if (two.equals("<=") || two.equals("=>") || two.equals("/=")
                        || two.equals(">=") || two.equals(":=") || two.equals("**")) {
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
            return peek(0);
        }

        private Token peek(int ahead) {
            final int idx = Math.min(tokens.size() - 1, pos + ahead);
            return tokens.get(idx);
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

        private int expectInt() {
            if (peek().kind != TokKind.NUMBER) {
                fail("expected integer literal but found '" + describe(peek()) + "'");
            }
            final Token t = next();
            try {
                return Integer.parseInt(t.text);
            } catch (NumberFormatException ex) {
                throw new ParseError(t.line, t.column, "invalid integer literal: " + t.text);
            }
        }

        private static String describe(Token t) {
            return t.kind == TokKind.EOF ? "<end of file>" : t.text;
        }

        private void fail(String message) {
            final Token t = peek();
            throw new ParseError(t.line, t.column, message);
        }

        VhdlParseResult parseDesign() {
            while (peek().kind != TokKind.EOF) {
                try {
                    if (isWord("library") || isWord("use")) {
                        skipToSemicolon();
                    } else if (isWord("entity")) {
                        entities.add(parseEntity());
                    } else if (isWord("architecture")) {
                        architectures.add(parseArchitecture());
                    } else {
                        final Token t = peek();
                        diagnostics.add(new Diagnostic(t.line, t.column, true,
                                "unsupported design unit or stray token: '" + describe(t) + "'"));
                        skipToNextUnit();
                    }
                } catch (ParseError err) {
                    diagnostics.add(new Diagnostic(err.line, err.column, true, err.getMessage()));
                    skipToNextUnit();
                }
            }
            return new VhdlParseResult(new VhdlModel(entities, architectures), diagnostics);
        }

        private void skipToSemicolon() {
            while (peek().kind != TokKind.EOF && !peek().isSym(";")) {
                next();
            }
            if (peek().isSym(";")) {
                next();
            }
        }

        private void skipToNextUnit() {
            while (peek().kind != TokKind.EOF) {
                if (isWord("entity") || isWord("architecture")) {
                    return;
                }
                next();
            }
        }

        private Entity parseEntity() {
            final Token start = peek();
            expectWord("entity");
            final String name = expectIdent();
            expectWord("is");
            final List<GenericDecl> generics = new ArrayList<>();
            final List<Port> ports = new ArrayList<>();
            while (!isWord("end")) {
                if (peek().kind == TokKind.EOF) {
                    fail("unterminated entity " + name);
                }
                if (isWord("generic")) {
                    generics.addAll(parseGenericClause());
                } else if (isWord("port")) {
                    ports.addAll(parsePortClause());
                } else {
                    fail("unsupported entity declaration item: '" + describe(peek()) + "'");
                }
            }
            expectWord("end");
            matchWord("entity");
            if (peek().kind == TokKind.IDENT) {
                next();
            }
            expectSym(";");
            return new Entity(name, generics, ports, start.line);
        }

        private List<GenericDecl> parseGenericClause() {
            expectWord("generic");
            expectSym("(");
            final List<GenericDecl> out = new ArrayList<>();
            if (!peek().isSym(")")) {
                while (true) {
                    final List<String> names = new ArrayList<>();
                    final Token first = peek();
                    names.add(expectIdent());
                    while (matchSym(",")) {
                        names.add(expectIdent());
                    }
                    expectSym(":");
                    String typeName = expectIdent();
                    if (typeName.equals("std_logic_vector") || typeName.equals("std_ulogic_vector")) {
                        expectSym("(");
                        final int l = expectInt();
                        final boolean dn = isWord("downto");
                        if (dn || isWord("to")) {
                            next();
                        } else {
                            fail("expected downto or to in generic range");
                        }
                        final int r = expectInt();
                        expectSym(")");
                        typeName = typeName + "(" + l + (dn ? " downto " : " to ") + r + ")";
                    }
                    Expr def = null;
                    if (matchSym(":=")) {
                        def = parseExpr();
                    }
                    for (final String n : names) {
                        out.add(new GenericDecl(n, typeName, def, first.line));
                    }
                    if (matchSym(";")) {
                        continue;
                    }
                    break;
                }
            }
            expectSym(")");
            expectSym(";");
            return out;
        }

        private List<Port> parsePortClause() {
            expectWord("port");
            expectSym("(");
            final List<Port> out = new ArrayList<>();
            if (!peek().isSym(")")) {
                while (true) {
                    final Token first = peek();
                    final List<String> names = new ArrayList<>();
                    names.add(expectIdent());
                    while (matchSym(",")) {
                        names.add(expectIdent());
                    }
                    expectSym(":");
                    final String mode = expectIdent();
                    Direction dir;
                    if (mode.equals("in")) {
                        dir = Direction.IN;
                    } else if (mode.equals("out")) {
                        dir = Direction.OUT;
                    } else if (mode.equals("inout")) {
                        dir = Direction.INOUT;
                    } else {
                        throw new ParseError(first.line, first.column,
                                "unsupported port mode: " + mode);
                    }
                    final TypeInfo type = parseType();
                    if (matchSym(":=")) {
                        // Port default values are parsed for syntax but not simulated.
                        parseExpr();
                    }
                    for (final String n : names) {
                        out.add(new Port(n, dir, type.type, type.range, first.line));
                    }
                    if (matchSym(";")) {
                        continue;
                    }
                    break;
                }
            }
            expectSym(")");
            expectSym(";");
            return out;
        }

        private static final class TypeInfo {
            final PortType type;
            final Range range;

            TypeInfo(PortType type, Range range) {
                this.type = type;
                this.range = range;
            }
        }

        private TypeInfo parseType() {
            final Token tok = peek();
            final String name = expectIdent();
            if (name.equals("std_logic")) {
                return new TypeInfo(PortType.STD_LOGIC, new Range(0, 0, true));
            }
            if (name.equals("std_ulogic")) {
                return new TypeInfo(PortType.STD_ULOGIC, new Range(0, 0, true));
            }
            if (name.equals("std_logic_vector") || name.equals("std_ulogic_vector")) {
                expectSym("(");
                final int left = expectInt();
                final boolean downto;
                if (isWord("downto")) {
                    next();
                    downto = true;
                } else if (isWord("to")) {
                    next();
                    downto = false;
                } else {
                    fail("expected downto or to in vector range");
                    return null;
                }
                final int right = expectInt();
                expectSym(")");
                final Range range = new Range(left, right, downto);
                final int width = range.width();
                if (width < 1 || width > Value.MAX_WIDTH) {
                    throw new ParseError(tok.line, tok.column,
                            "unsupported vector range " + range.text()
                                    + " (width must be 1.." + Value.MAX_WIDTH + ")");
                }
                return new TypeInfo(name.equals("std_logic_vector")
                        ? PortType.STD_LOGIC_VECTOR : PortType.STD_ULOGIC_VECTOR, range);
            }
            throw new ParseError(tok.line, tok.column, "unsupported type: " + name);
        }

        private Architecture parseArchitecture() {
            final Token start = peek();
            expectWord("architecture");
            final String name = expectIdent();
            expectWord("of");
            final String entityName = expectIdent();
            expectWord("is");
            final Architecture arch = new Architecture(name, entityName, start.line);
            while (!isWord("begin")) {
                if (peek().kind == TokKind.EOF) {
                    fail("unterminated architecture " + name);
                }
                if (isWord("signal")) {
                    parseSignalDecls(arch);
                } else if (isWord("constant")) {
                    parseConstantDecls(arch);
                } else if (isWord("component")) {
                    arch.components.add(parseComponentDecl());
                } else {
                    fail("unsupported architecture declaration: '" + describe(peek()) + "'");
                }
            }
            expectWord("begin");
            while (!isWord("end")) {
                if (peek().kind == TokKind.EOF) {
                    fail("unterminated architecture " + name);
                }
                arch.statements.add(parseConcurrentStmt());
            }
            expectWord("end");
            matchWord("architecture");
            if (peek().kind == TokKind.IDENT) {
                next();
            }
            expectSym(";");
            return arch;
        }

        private void parseSignalDecls(Architecture arch) {
            final Token start = peek();
            expectWord("signal");
            final List<String> names = new ArrayList<>();
            names.add(expectIdent());
            while (matchSym(",")) {
                names.add(expectIdent());
            }
            expectSym(":");
            final TypeInfo type = parseType();
            Expr init = null;
            if (matchSym(":=")) {
                init = parseExpr();
            }
            expectSym(";");
            for (final String n : names) {
                arch.signals.add(new SignalDecl(n, type.type, type.range, init, start.line));
            }
        }

        private void parseConstantDecls(Architecture arch) {
            final Token start = peek();
            expectWord("constant");
            final List<String> names = new ArrayList<>();
            names.add(expectIdent());
            while (matchSym(",")) {
                names.add(expectIdent());
            }
            expectSym(":");
            final TypeInfo type = parseType();
            if (!matchSym(":=")) {
                fail("constant declaration requires ':=' value");
            }
            final Expr value = parseExpr();
            expectSym(";");
            for (final String n : names) {
                arch.constants.add(new ConstantDecl(n, type.type, type.range, value, start.line));
            }
        }

        private ComponentDecl parseComponentDecl() {
            final Token start = peek();
            expectWord("component");
            final String name = expectIdent();
            matchWord("is");
            final List<GenericDecl> generics = new ArrayList<>();
            final List<Port> ports = new ArrayList<>();
            while (!isWord("end")) {
                if (peek().kind == TokKind.EOF) {
                    fail("unterminated component declaration " + name);
                }
                if (isWord("generic")) {
                    generics.addAll(parseGenericClause());
                } else if (isWord("port")) {
                    ports.addAll(parsePortClause());
                } else {
                    fail("unsupported component declaration item: '" + describe(peek()) + "'");
                }
            }
            expectWord("end");
            matchWord("component");
            if (peek().kind == TokKind.IDENT) {
                next();
            }
            expectSym(";");
            return new ComponentDecl(name, generics, ports, start.line);
        }

        private Stmt parseConcurrentStmt() {
            if (isWord("with")) {
                return parseSelectedAssignment();
            }
            if (isWord("process")) {
                return parseProcess(null);
            }
            if (peek().kind == TokKind.IDENT && peek(1).isSym(":")) {
                final Token labelTok = next();
                next();
                if (isWord("process")) {
                    return parseProcess(labelTok.text);
                }
                return parseInstance(labelTok);
            }
            if (isWord("assert") || isWord("if") || isWord("for") || isWord("case")
                    || isWord("block")) {
                fail("unsupported concurrent statement: '" + describe(peek()) + "'");
            }
            final Token start = peek();
            final Target target = parseTarget();
            expectSym("<=");
            final Stmt stmt = new Stmt();
            stmt.kind = StmtKind.CONDITIONAL_ASSIGN;
            stmt.line = start.line;
            stmt.target = target;
            stmt.arms = new ArrayList<>();
            Expr value = parseExpr();
            Expr condition = null;
            if (isWord("when")) {
                next();
                condition = parseExpr();
            }
            stmt.arms.add(makeCondArm(value, condition, start.line));
            while (condition != null && isWord("else")) {
                next();
                value = parseExpr();
                condition = null;
                if (isWord("when")) {
                    next();
                    condition = parseExpr();
                }
                stmt.arms.add(makeCondArm(value, condition, start.line));
            }
            expectSym(";");
            return stmt;
        }

        private static AssignArm makeCondArm(Expr value, Expr condition, int line) {
            final AssignArm arm = new AssignArm();
            arm.value = value;
            arm.condition = condition;
            arm.line = line;
            return arm;
        }

        private Stmt parseSelectedAssignment() {
            final Token start = peek();
            expectWord("with");
            final Expr selector = parseExpr();
            expectWord("select");
            final Target target = parseTarget();
            expectSym("<=");
            final Stmt stmt = new Stmt();
            stmt.kind = StmtKind.SELECTED_ASSIGN;
            stmt.line = start.line;
            stmt.target = target;
            stmt.selector = selector;
            stmt.arms = new ArrayList<>();
            while (true) {
                final AssignArm arm = new AssignArm();
                arm.line = peek().line;
                arm.value = parseExpr();
                expectWord("when");
                if (isWord("others")) {
                    next();
                    arm.others = true;
                } else {
                    arm.choices = new ArrayList<>();
                    while (true) {
                        arm.choices.add(parseChoiceLiteral());
                        if (matchSym("|")) {
                            continue;
                        }
                        break;
                    }
                }
                stmt.arms.add(arm);
                if (matchSym(",")) {
                    continue;
                }
                break;
            }
            expectSym(";");
            return stmt;
        }

        private Expr parseChoiceLiteral() {
            final Token t = peek();
            final Expr e = parsePrimary();
            if (e.kind != ExprKind.BIT && e.kind != ExprKind.STRING && e.kind != ExprKind.HEX
                    && e.kind != ExprKind.INT) {
                throw new ParseError(t.line, t.column,
                        "selected assignment choice must be a literal");
            }
            return e;
        }

        private Target parseTarget() {
            final Token t = peek();
            final String name = expectIdent();
            final Target target = new Target();
            target.name = name;
            target.line = t.line;
            if (matchSym("(")) {
                final int first = expectInt();
                if (isWord("downto") || isWord("to")) {
                    target.kind = TargetKind.SLICE;
                    target.downto = next().text.equals("downto");
                    target.left = first;
                    target.right = expectInt();
                    if (target.left < 0 || target.right < 0) {
                        throw new ParseError(t.line, t.column, "negative slice bound");
                    }
                    expectSym(")");
                } else {
                    target.kind = TargetKind.BIT;
                    target.index = first;
                    expectSym(")");
                }
            } else {
                target.kind = TargetKind.WHOLE;
            }
            return target;
        }

        private Stmt parseProcess(String label) {
            final Token start = peek();
            expectWord("process");
            final Stmt stmt = new Stmt();
            stmt.kind = StmtKind.PROCESS;
            stmt.line = start.line;
            stmt.label = label;
            stmt.sensitivity = new ArrayList<>();
            if (matchSym("(")) {
                if (!peek().isSym(")")) {
                    while (true) {
                        stmt.sensitivity.add(expectIdent());
                        if (!matchSym(",")) {
                            break;
                        }
                    }
                }
                expectSym(")");
            }
            matchWord("is");
            if (!isWord("begin")) {
                fail("unsupported process declaration (variables/constants in process): '"
                        + describe(peek()) + "'");
            }
            expectWord("begin");
            if (!isWord("if")) {
                fail("unsupported process: only clocked if rising_edge(clk) is supported");
            }
            next();
            final String edge = tryParseRisingEdge();
            if (edge != null) {
                expectWord("then");
                stmt.clock = edge;
                stmt.clockBody = parseSeqBody();
                expectWord("end");
                expectWord("if");
                expectSym(";");
            } else {
                stmt.asyncResetCondition = parseExpr();
                expectWord("then");
                stmt.resetBody = parseSeqBody();
                expectWord("elsif");
                final String edge2 = tryParseRisingEdge();
                if (edge2 == null) {
                    fail("unsupported process: elsif must be rising_edge(clk) or clk'event");
                }
                stmt.clock = edge2;
                expectWord("then");
                stmt.clockBody = parseSeqBody();
                expectWord("end");
                expectWord("if");
                expectSym(";");
            }
            expectWord("end");
            matchWord("process");
            if (peek().kind == TokKind.IDENT) {
                next();
            }
            expectSym(";");
            return stmt;
        }

        private String tryParseRisingEdge() {
            final int save = pos;
            if (isWord("rising_edge")) {
                next();
                if (!matchSym("(") || peek().kind != TokKind.IDENT) {
                    pos = save;
                    return null;
                }
                final String clk = next().text;
                if (!matchSym(")")) {
                    pos = save;
                    return null;
                }
                return clk;
            }
            // clk'event [and clk = '1']
            if (peek().kind == TokKind.IDENT && peek(1).isSym("'")
                    && peek(2).isWord("event")) {
                final String clk = next().text;
                next();
                next();
                if (isWord("and")) {
                    if (peek(1).kind == TokKind.IDENT && peek(2).isSym("=")
                            && peek(3).kind == TokKind.CHAR) {
                        final String c2 = peek(1).text;
                        final String bit = peek(3).text;
                        if (!c2.equals(clk) || !bit.equals("1")) {
                            pos = save;
                            return null;
                        }
                        next();
                        next();
                        next();
                        next();
                    } else {
                        pos = save;
                        return null;
                    }
                }
                return clk;
            }
            // clk = '1' and clk'event
            if (peek().kind == TokKind.IDENT && peek(1).isSym("=")
                    && peek(2).kind == TokKind.CHAR && peek(3).isWord("and")
                    && peek(4).kind == TokKind.IDENT && peek(5).isSym("'")
                    && peek(6).isWord("event")) {
                final String clk = peek().text;
                final String bit = peek(2).text;
                final String clk2 = peek(4).text;
                if (bit.equals("1") && clk2.equals(clk)) {
                    for (int i = 0; i < 7; i++) {
                        next();
                    }
                    return clk;
                }
            }
            pos = save;
            return null;
        }

        private List<SeqStmt> parseSeqBody() {
            final List<SeqStmt> out = new ArrayList<>();
            while (peek().kind != TokKind.EOF && !isWord("end")
                    && !isWord("elsif") && !isWord("else")) {
                if (isWord("null")) {
                    next();
                    expectSym(";");
                    continue;
                }
                if (isWord("if")) {
                    final Token t = next();
                    final SeqStmt s = new SeqStmt();
                    s.kind = SeqKind.IF;
                    s.line = t.line;
                    s.condition = parseExpr();
                    expectWord("then");
                    s.thenBody = parseSeqBody();
                    if (isWord("elsif")) {
                        fail("unsupported elsif in sequential if");
                    }
                    if (isWord("else")) {
                        next();
                        s.elseBody = parseSeqBody();
                    }
                    expectWord("end");
                    expectWord("if");
                    expectSym(";");
                    out.add(s);
                    continue;
                }
                if (isWord("for") || isWord("while") || isWord("case") || isWord("loop")) {
                    fail("unsupported sequential statement: '" + describe(peek()) + "'");
                }
                if (peek().kind != TokKind.IDENT) {
                    fail("expected sequential statement but found '" + describe(peek()) + "'");
                }
                final Token t = peek();
                final Target target = parseTarget();
                if (peek().isSym(":=")) {
                    fail("unsupported variable assignment ':=' in process");
                }
                expectSym("<=");
                final Expr value = parseExpr();
                expectSym(";");
                final SeqStmt s = new SeqStmt();
                s.kind = SeqKind.ASSIGN;
                s.line = t.line;
                s.target = target;
                s.value = value;
                out.add(s);
            }
            return out;
        }

        private Stmt parseInstance(Token labelTok) {
            final Stmt stmt = new Stmt();
            stmt.kind = StmtKind.INSTANCE;
            stmt.line = labelTok.line;
            stmt.label = labelTok.text;
            stmt.componentName = expectIdent();
            if (isWord("generic")) {
                fail("generic map is not supported in component instantiation");
            }
            expectWord("port");
            expectWord("map");
            expectSym("(");
            stmt.portMaps = new ArrayList<>();
            if (!peek().isSym(")")) {
                while (true) {
                    final Token t = peek();
                    if (peek().kind == TokKind.IDENT && peek(1).isSym("=>")) {
                        final String formal = next().text;
                        next();
                        final Expr actual = parseExpr();
                        stmt.portMaps.add(new PortMap(formal, actual, t.line));
                    } else {
                        final Expr actual = parseExpr();
                        stmt.portMaps.add(new PortMap(null, actual, t.line));
                    }
                    if (!matchSym(",")) {
                        break;
                    }
                }
            }
            expectSym(")");
            expectSym(";");
            return stmt;
        }

        private Expr parseExpr() {
            return parseLogical();
        }

        private Expr parseLogical() {
            Expr left = parseRelational();
            while (peek().kind == TokKind.IDENT) {
                final String op = peek().text;
                if (!op.equals("and") && !op.equals("or") && !op.equals("xor")
                        && !op.equals("nand") && !op.equals("nor") && !op.equals("xnor")) {
                    break;
                }
                final Token t = next();
                final Expr right = parseRelational();
                left = Expr.binary(op, left, right, t.line);
            }
            return left;
        }

        private Expr parseRelational() {
            Expr left = parseConcat();
            if (peek().isSym("=") || peek().isSym("/=")) {
                final Token t = next();
                final Expr right = parseConcat();
                left = Expr.binary(t.text, left, right, t.line);
            } else if (peek().isSym("<") || peek().isSym(">") || peek().isSym("<=")
                    || peek().isSym(">=")) {
                fail("unsupported relational operator: '" + peek().text + "'");
            }
            return left;
        }

        private Expr parseConcat() {
            Expr left = parseUnary();
            while (peek().isSym("&")) {
                final Token t = next();
                final Expr right = parseUnary();
                left = Expr.binary("&", left, right, t.line);
            }
            return left;
        }

        private Expr parseUnary() {
            if (isWord("not")) {
                final Token t = next();
                final Expr operand = parseUnary();
                return Expr.unary("not", operand, t.line);
            }
            if (peek().isSym("-")) {
                fail("unsupported unary operator '-'");
            }
            if (peek().isSym("+")) {
                fail("unsupported unary operator '+'");
            }
            return parsePrimary();
        }

        private Expr parsePrimary() {
            final Token t = peek();
            if (matchSym("(")) {
                final Expr inner = parseExpr();
                expectSym(")");
                return inner;
            }
            if (t.kind == TokKind.CHAR) {
                next();
                return Expr.bit(t.text, t.line);
            }
            if (t.kind == TokKind.STRING) {
                next();
                if (t.text.length() > Value.MAX_WIDTH) {
                    throw new ParseError(t.line, t.column,
                            "string literal wider than " + Value.MAX_WIDTH + " bits");
                }
                for (int i = 0; i < t.text.length(); i++) {
                    final char c = t.text.charAt(i);
                    if (c != '0' && c != '1' && c != 'x' && c != 'X' && c != 'z' && c != 'Z'
                            && c != 'u' && c != 'U' && c != '-' && c != 'w' && c != 'W'
                            && c != 'l' && c != 'L' && c != 'h' && c != 'H') {
                        throw new ParseError(t.line, t.column,
                                "invalid character in bit string literal: '" + c + "'");
                    }
                }
                return Expr.string(t.text, t.line);
            }
            if (t.kind == TokKind.NUMBER) {
                next();
                return Expr.integer(expectIntFrom(t), t.line);
            }
            if (t.kind == TokKind.IDENT) {
                if ((t.text.equals("x") || t.text.equals("b") || t.text.equals("o"))
                        && peek(1).kind == TokKind.STRING) {
                    next();
                    final Token s = next();
                    if (t.text.equals("o")) {
                        throw new ParseError(t.line, t.column,
                                "unsupported octal bit string literal");
                    }
                    if (t.text.equals("b")) {
                        return Expr.string(s.text, t.line);
                    }
                    if (s.text.isEmpty() || s.text.length() * 4 > Value.MAX_WIDTH) {
                        throw new ParseError(s.line, s.column, "invalid hex literal width");
                    }
                    for (int i = 0; i < s.text.length(); i++) {
                        if (Character.digit(s.text.charAt(i), 16) < 0) {
                            throw new ParseError(s.line, s.column,
                                    "invalid hex literal digit: '" + s.text.charAt(i) + "'");
                        }
                    }
                    return Expr.hex(s.text, t.line);
                }
                next();
                if (matchSym("(")) {
                    final int first = expectInt();
                    if (isWord("downto") || isWord("to")) {
                        final boolean downto = next().text.equals("downto");
                        final int second = expectInt();
                        expectSym(")");
                        return Expr.sliceOf(t.text, first, second, downto, t.line);
                    }
                    if (isWord("'")) {
                        fail("unsupported attribute expression");
                    }
                    // Any remaining identifier/keyword inside parentheses is a dynamic index.
                    if (peek().kind != TokKind.SYMBOL || peek().isSym(")")) {
                        expectSym(")");
                        return Expr.indexOf(t.text, first, t.line);
                    }
                    throw new ParseError(t.line, t.column,
                            "unsupported dynamic index or range expression on '" + t.text + "'");
                }
                return Expr.ident(t.text, t.line);
            }
            throw new ParseError(t.line, t.column,
                    "unexpected token in expression: '" + describe(t) + "'");
        }

        private int expectIntFrom(Token t) {
            try {
                return Integer.parseInt(t.text);
            } catch (NumberFormatException ex) {
                throw new ParseError(t.line, t.column, "invalid integer literal: " + t.text);
            }
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Serializer / generator                                                  */
    /* ---------------------------------------------------------------------- */

    private static final class Generator {

        static String prettyPrint(VhdlModel model) {
            final StringBuilder sb = new StringBuilder();
            sb.append("library ieee;\n");
            sb.append("use ieee.std_logic_1164.all;\n");
            for (final Entity e : model.entities) {
                sb.append('\n');
                appendEntity(sb, e);
            }
            for (final Architecture a : model.architectures) {
                sb.append('\n');
                appendArchitecture(sb, a);
            }
            return sb.toString();
        }

        private static void appendEntity(StringBuilder sb, Entity e) {
            sb.append("entity ").append(e.name).append(" is\n");
            if (!e.generics.isEmpty()) {
                sb.append("  generic (\n");
                for (int i = 0; i < e.generics.size(); i++) {
                    final GenericDecl g = e.generics.get(i);
                    sb.append("    ").append(g.name).append(" : ").append(g.typeName);
                    if (g.defaultValue != null) {
                        sb.append(" := ").append(exprText(g.defaultValue));
                    }
                    sb.append(i + 1 < e.generics.size() ? ";\n" : "\n");
                }
                sb.append("  );\n");
            }
            if (!e.ports.isEmpty()) {
                sb.append("  port (\n");
                for (int i = 0; i < e.ports.size(); i++) {
                    sb.append("    ").append(portText(e.ports.get(i)));
                    sb.append(i + 1 < e.ports.size() ? ";\n" : "\n");
                }
                sb.append("  );\n");
            }
            sb.append("end entity ").append(e.name).append(";\n");
        }

        private static void appendArchitecture(StringBuilder sb, Architecture a) {
            sb.append("architecture ").append(a.name).append(" of ")
                    .append(a.entityName).append(" is\n");
            for (final SignalDecl s : a.signals) {
                sb.append("  signal ").append(s.name).append(" : ")
                        .append(typeText(s.type, s.range));
                if (s.initExpr != null) {
                    sb.append(" := ").append(exprText(s.initExpr));
                }
                sb.append(";\n");
            }
            for (final ConstantDecl c : a.constants) {
                sb.append("  constant ").append(c.name).append(" : ")
                        .append(typeText(c.type, c.range)).append(" := ")
                        .append(exprText(c.value)).append(";\n");
            }
            for (final ComponentDecl comp : a.components) {
                sb.append("  component ").append(comp.name).append('\n');
                if (!comp.generics.isEmpty()) {
                    sb.append("    generic (\n");
                    for (int i = 0; i < comp.generics.size(); i++) {
                        final GenericDecl g = comp.generics.get(i);
                        sb.append("      ").append(g.name).append(" : ").append(g.typeName);
                        if (g.defaultValue != null) {
                            sb.append(" := ").append(exprText(g.defaultValue));
                        }
                        sb.append(i + 1 < comp.generics.size() ? ";\n" : "\n");
                    }
                    sb.append("    );\n");
                }
                if (!comp.ports.isEmpty()) {
                    sb.append("    port (\n");
                    for (int i = 0; i < comp.ports.size(); i++) {
                        sb.append("      ").append(portText(comp.ports.get(i)));
                        sb.append(i + 1 < comp.ports.size() ? ";\n" : "\n");
                    }
                    sb.append("    );\n");
                }
                sb.append("  end component;\n");
            }
            sb.append("begin\n");
            for (final Stmt stmt : a.statements) {
                appendStmt(sb, stmt, "  ");
            }
            sb.append("end architecture ").append(a.name).append(";\n");
        }

        private static void appendStmt(StringBuilder sb, Stmt stmt, String indent) {
            if (stmt.kind == StmtKind.CONDITIONAL_ASSIGN) {
                sb.append(indent).append(targetText(stmt.target)).append(" <= ");
                for (int i = 0; i < stmt.arms.size(); i++) {
                    final AssignArm arm = stmt.arms.get(i);
                    if (i > 0) {
                        sb.append(" else ");
                    }
                    sb.append(exprText(arm.value));
                    if (arm.condition != null) {
                        sb.append(" when ").append(exprText(arm.condition));
                    }
                }
                sb.append(";\n");
            } else if (stmt.kind == StmtKind.SELECTED_ASSIGN) {
                sb.append(indent).append("with ").append(exprText(stmt.selector))
                        .append(" select ").append(targetText(stmt.target)).append(" <= ");
                for (int i = 0; i < stmt.arms.size(); i++) {
                    final AssignArm arm = stmt.arms.get(i);
                    if (i > 0) {
                        sb.append(", ");
                    }
                    sb.append(exprText(arm.value)).append(" when ");
                    if (arm.others) {
                        sb.append("others");
                    } else {
                        for (int j = 0; j < arm.choices.size(); j++) {
                            if (j > 0) {
                                sb.append(" | ");
                            }
                            sb.append(exprText(arm.choices.get(j)));
                        }
                    }
                }
                sb.append(";\n");
            } else if (stmt.kind == StmtKind.INSTANCE) {
                sb.append(indent);
                if (stmt.label != null) {
                    sb.append(stmt.label).append(" : ");
                }
                sb.append(stmt.componentName).append(" port map (");
                for (int i = 0; i < stmt.portMaps.size(); i++) {
                    final PortMap pm = stmt.portMaps.get(i);
                    if (i > 0) {
                        sb.append(", ");
                    }
                    if (pm.formal != null) {
                        sb.append(pm.formal).append(" => ");
                    }
                    sb.append(exprText(pm.actual));
                }
                sb.append(");\n");
            } else if (stmt.kind == StmtKind.PROCESS) {
                sb.append(indent);
                if (stmt.label != null) {
                    sb.append(stmt.label).append(" : ");
                }
                sb.append("process(");
                if (stmt.sensitivity != null && !stmt.sensitivity.isEmpty()) {
                    for (int i = 0; i < stmt.sensitivity.size(); i++) {
                        if (i > 0) {
                            sb.append(", ");
                        }
                        sb.append(stmt.sensitivity.get(i));
                    }
                } else if (stmt.clock != null) {
                    sb.append(stmt.clock);
                }
                sb.append(")\n").append(indent).append("begin\n");
                final String inner = indent + "  ";
                if (stmt.asyncResetCondition != null) {
                    sb.append(inner).append("if ")
                            .append(exprText(stmt.asyncResetCondition))
                            .append(" then\n");
                    appendSeqBody(sb, stmt.resetBody, inner + "  ");
                    sb.append(inner).append("elsif rising_edge(")
                            .append(stmt.clock).append(") then\n");
                    appendSeqBody(sb, stmt.clockBody, inner + "  ");
                } else {
                    sb.append(inner).append("if rising_edge(")
                            .append(stmt.clock).append(") then\n");
                    appendSeqBody(sb, stmt.clockBody, inner + "  ");
                }
                sb.append(inner).append("end if;\n");
                sb.append(indent).append("end process;\n");
            }
        }

        private static void appendSeqBody(StringBuilder sb, List<SeqStmt> body, String indent) {
            if (body == null) {
                return;
            }
            for (final SeqStmt s : body) {
                if (s.kind == SeqKind.ASSIGN) {
                    sb.append(indent).append(targetText(s.target)).append(" <= ")
                            .append(exprText(s.value)).append(";\n");
                } else {
                    sb.append(indent).append("if ").append(exprText(s.condition))
                            .append(" then\n");
                    appendSeqBody(sb, s.thenBody, indent + "  ");
                    if (s.elseBody != null && !s.elseBody.isEmpty()) {
                        sb.append(indent).append("else\n");
                        appendSeqBody(sb, s.elseBody, indent + "  ");
                    }
                    sb.append(indent).append("end if;\n");
                }
            }
        }

        static String typeText(PortType type, Range range) {
            if (type == PortType.STD_LOGIC) {
                return "std_logic";
            }
            if (type == PortType.STD_ULOGIC) {
                return "std_ulogic";
            }
            final String base = type == PortType.STD_LOGIC_VECTOR
                    ? "std_logic_vector" : "std_ulogic_vector";
            return base + "(" + range.text() + ")";
        }

        static String portText(Port p) {
            return p.name + " : " + directionText(p.direction) + " "
                    + typeText(p.type, p.range);
        }

        static String directionText(Direction d) {
            if (d == Direction.IN) {
                return "in";
            }
            if (d == Direction.OUT) {
                return "out";
            }
            return "inout";
        }

        static String targetText(Target t) {
            if (t.kind == TargetKind.WHOLE) {
                return t.name;
            }
            if (t.kind == TargetKind.BIT) {
                return t.name + "(" + t.index + ")";
            }
            return t.name + "(" + t.left + (t.downto ? " downto " : " to ")
                    + t.right + ")";
        }

        static String exprText(Expr e) {
            if (e == null) {
                return "";
            }
            switch (e.kind) {
                case BIT:
                    return "'" + e.text + "'";
                case STRING:
                    return "\"" + e.text + "\"";
                case HEX:
                    return "x\"" + e.text + "\"";
                case INT:
                    return String.valueOf(e.intValue);
                case IDENT:
                    return e.name;
                case INDEX:
                    return e.name + "(" + e.index + ")";
                case SLICE:
                    return e.name + "(" + e.sliceLeft
                            + (e.downto ? " downto " : " to ") + e.sliceRight + ")";
                case UNARY: {
                    final String inner = exprText(e.left);
                    if (e.left.kind == ExprKind.BINARY || e.left.kind == ExprKind.UNARY) {
                        return "not (" + inner + ")";
                    }
                    return "not " + inner;
                }
                case BINARY: {
                    String l = exprText(e.left);
                    String r = exprText(e.right);
                    if (e.left.kind == ExprKind.BINARY) {
                        l = "(" + l + ")";
                    }
                    if (e.right.kind == ExprKind.BINARY) {
                        r = "(" + r + ")";
                    }
                    return l + " " + e.name + " " + r;
                }
                default:
                    return "";
            }
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Validator                                                               */
    /* ---------------------------------------------------------------------- */

    private static final class Validator {
        private final List<Diagnostic> out = new ArrayList<>();

        static List<Diagnostic> validate(VhdlModel model) {
            final Validator v = new Validator();
            if (model == null) {
                v.add(0, true, "model is null");
                return v.out;
            }
            final Set<String> entityNames = new LinkedHashSet<>();
            for (final Entity e : model.entities) {
                if (!entityNames.add(e.name)) {
                    v.add(e.line, true, "duplicate entity declaration: " + e.name);
                }
                v.checkPorts(e.ports, "entity " + e.name);
            }
            final Set<String> keys = new LinkedHashSet<>();
            for (final Architecture a : model.architectures) {
                final String key = a.entityName + "." + a.name;
                if (!keys.add(key)) {
                    v.add(a.line, true,
                            "duplicate architecture " + a.name + " of " + a.entityName);
                }
                v.validateArchitecture(model, a);
            }
            return v.out;
        }

        private void checkPorts(List<Port> ports, String where) {
            final Set<String> names = new LinkedHashSet<>();
            for (final Port p : ports) {
                if (!names.add(p.name)) {
                    add(p.line, true, "duplicate port '" + p.name + "' in " + where);
                }
            }
        }

        private void validateArchitecture(VhdlModel model, Architecture a) {
            final Entity ent = model.entity(a.entityName);
            if (ent == null) {
                add(a.line, true, "architecture " + a.name
                        + " references unknown entity: " + a.entityName);
            }
            final Map<String, Port> portMap = new LinkedHashMap<>();
            if (ent != null) {
                for (final Port p : ent.ports) {
                    portMap.put(p.name, p);
                }
            }
            final Map<String, Range> ranges = new LinkedHashMap<>();
            final Set<String> declared = new LinkedHashSet<>();
            for (final Port p : portMap.values()) {
                declared.add(p.name);
                ranges.put(p.name, p.range);
            }
            for (final SignalDecl s : a.signals) {
                if (!declared.add(s.name)) {
                    add(s.line, true, "duplicate declaration: " + s.name);
                }
                ranges.put(s.name, s.range);
            }
            for (final ConstantDecl c : a.constants) {
                if (!declared.add(c.name)) {
                    add(c.line, true, "duplicate declaration: " + c.name);
                }
                ranges.put(c.name, c.range);
                checkExpr(c.value, declared, ranges);
            }
            final Map<String, ComponentDecl> comps = new LinkedHashMap<>();
            for (final ComponentDecl comp : a.components) {
                comps.put(comp.name, comp);
                checkPorts(comp.ports, "component " + comp.name);
            }
            for (final Stmt stmt : a.statements) {
                if (stmt.kind == StmtKind.CONDITIONAL_ASSIGN
                        || stmt.kind == StmtKind.SELECTED_ASSIGN) {
                    checkTarget(stmt.target, declared, ranges, portMap, stmt.line);
                    for (final AssignArm arm : stmt.arms) {
                        checkExpr(arm.value, declared, ranges);
                        checkExpr(arm.condition, declared, ranges);
                        if (arm.choices != null) {
                            for (final Expr c : arm.choices) {
                                checkExpr(c, declared, ranges);
                            }
                        }
                    }
                    if (stmt.selector != null) {
                        checkExpr(stmt.selector, declared, ranges);
                    }
                } else if (stmt.kind == StmtKind.PROCESS) {
                    if (stmt.clock == null) {
                        add(stmt.line, true, "process has no rising-edge clock");
                    } else if (!declared.contains(stmt.clock)) {
                        add(stmt.line, true,
                                "clock signal '" + stmt.clock + "' is not declared");
                    }
                    if (stmt.asyncResetCondition != null) {
                        checkExpr(stmt.asyncResetCondition, declared, ranges);
                    }
                    checkSeqBody(stmt.resetBody, declared, ranges, portMap);
                    checkSeqBody(stmt.clockBody, declared, ranges, portMap);
                } else if (stmt.kind == StmtKind.INSTANCE) {
                    validateInstance(model, stmt, comps, declared, ranges, portMap);
                }
            }
        }

        private void validateInstance(VhdlModel model, Stmt stmt,
                Map<String, ComponentDecl> comps, Set<String> declared,
                Map<String, Range> ranges, Map<String, Port> portMap) {
            ComponentDecl comp = comps.get(stmt.componentName);
            List<Port> ports;
            if (comp != null) {
                ports = comp.ports;
            } else {
                final Entity e = model.entity(stmt.componentName);
                if (e == null) {
                    add(stmt.line, true,
                            "unknown component or entity: " + stmt.componentName);
                    return;
                }
                ports = e.ports;
            }
            final Map<String, Port> formalMap = new LinkedHashMap<>();
            for (final Port p : ports) {
                formalMap.put(p.name, p);
            }
            final Set<String> mapped = new LinkedHashSet<>();
            int positional = 0;
            for (final PortMap pm : stmt.portMaps) {
                Port formal;
                if (pm.formal != null) {
                    formal = formalMap.get(pm.formal);
                    if (formal == null) {
                        add(pm.line, true, "component " + stmt.componentName
                                + " has no port '" + pm.formal + "'");
                        continue;
                    }
                } else {
                    if (positional >= ports.size()) {
                        add(pm.line, true, "too many positional port map associations for "
                                + stmt.componentName);
                        continue;
                    }
                    formal = ports.get(positional++);
                }
                if (!mapped.add(formal.name)) {
                    add(pm.line, true, "port '" + formal.name + "' mapped more than once");
                }
                checkExpr(pm.actual, declared, ranges);
                if (formal.direction != Direction.IN) {
                    final Target t = exprToTarget(pm.actual);
                    if (t == null) {
                        add(pm.line, true, "actual for output port '" + formal.name
                                + "' must be a signal name, bit or slice");
                    } else {
                        checkTarget(t, declared, ranges, portMap, pm.line);
                    }
                }
            }
            for (final Port p : ports) {
                if (!mapped.contains(p.name)) {
                    add(stmt.line, false, "port '" + p.name + "' of " + stmt.componentName
                            + " is not mapped");
                }
            }
        }

        private static Target exprToTarget(Expr e) {
            final Target t = new Target();
            t.line = e.line;
            if (e.kind == ExprKind.IDENT) {
                t.name = e.name;
                t.kind = TargetKind.WHOLE;
                return t;
            }
            if (e.kind == ExprKind.INDEX) {
                t.name = e.name;
                t.kind = TargetKind.BIT;
                t.index = e.index;
                return t;
            }
            if (e.kind == ExprKind.SLICE) {
                t.name = e.name;
                t.kind = TargetKind.SLICE;
                t.left = e.sliceLeft;
                t.right = e.sliceRight;
                t.downto = e.downto;
                return t;
            }
            return null;
        }

        private void checkSeqBody(List<SeqStmt> body, Set<String> declared,
                Map<String, Range> ranges, Map<String, Port> portMap) {
            if (body == null) {
                return;
            }
            for (final SeqStmt s : body) {
                if (s.kind == SeqKind.ASSIGN) {
                    checkTarget(s.target, declared, ranges, portMap, s.line);
                    checkExpr(s.value, declared, ranges);
                } else {
                    checkExpr(s.condition, declared, ranges);
                    checkSeqBody(s.thenBody, declared, ranges, portMap);
                    checkSeqBody(s.elseBody, declared, ranges, portMap);
                }
            }
        }

        private void checkTarget(Target t, Set<String> declared, Map<String, Range> ranges,
                Map<String, Port> portMap, int line) {
            if (t == null) {
                add(line, true, "missing assignment target");
                return;
            }
            if (!declared.contains(t.name)) {
                add(t.line > 0 ? t.line : line, true, "undeclared target: " + t.name);
                return;
            }
            final Port p = portMap.get(t.name);
            if (p != null && p.direction == Direction.IN) {
                add(t.line > 0 ? t.line : line, true,
                        "cannot assign to input port: " + t.name);
            }
            final Range range = ranges.get(t.name);
            if (range != null) {
                if (t.kind == TargetKind.BIT && range.indexToBit(t.index) < 0) {
                    add(t.line > 0 ? t.line : line, true,
                            "bit index " + t.index + " out of range for " + t.name);
                }
                if (t.kind == TargetKind.SLICE) {
                    final int w = t.sliceWidth();
                    if (w < 1 || range.indexToBit(t.left) < 0
                            || range.indexToBit(t.right) < 0) {
                        add(t.line > 0 ? t.line : line, true,
                                "slice out of range for " + t.name);
                    }
                }
            }
        }

        private void checkExpr(Expr e, Set<String> declared, Map<String, Range> ranges) {
            if (e == null) {
                return;
            }
            if (e.kind == ExprKind.IDENT || e.kind == ExprKind.INDEX
                    || e.kind == ExprKind.SLICE) {
                if (!declared.contains(e.name)) {
                    add(e.line, true, "undeclared identifier: " + e.name);
                    return;
                }
                final Range range = ranges.get(e.name);
                if (e.kind == ExprKind.INDEX && range != null
                        && range.indexToBit(e.index) < 0) {
                    add(e.line, true, "bit index " + e.index + " out of range for " + e.name);
                }
                if (e.kind == ExprKind.SLICE && range != null) {
                    final int w = (e.downto ? e.sliceLeft - e.sliceRight
                            : e.sliceRight - e.sliceLeft) + 1;
                    if (w < 1 || range.indexToBit(e.sliceLeft) < 0
                            || range.indexToBit(e.sliceRight) < 0) {
                        add(e.line, true, "slice out of range for " + e.name);
                    }
                }
                return;
            }
            if (e.kind == ExprKind.UNARY) {
                checkExpr(e.left, declared, ranges);
                return;
            }
            if (e.kind == ExprKind.BINARY) {
                checkExpr(e.left, declared, ranges);
                checkExpr(e.right, declared, ranges);
            }
        }

        private void add(int line, boolean error, String message) {
            out.add(new Diagnostic(line, 1, error, message));
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Simulator                                                               */
    /* ---------------------------------------------------------------------- */

    /** Deterministic four-state evaluator for the supported VHDL subset. */
    public static final class VhdlSimulator {
        private static final class SignalMeta {
            final String name;
            final Range range;
            final Direction direction;
            final int width;

            SignalMeta(String name, Range range, Direction direction) {
                this.name = name;
                this.range = range;
                this.direction = direction;
                this.width = range.width();
            }
        }

        private static final class EvalFailure extends RuntimeException {
            EvalFailure(String message) {
                super(message);
            }
        }

        private static final class Pending {
            final Target target;
            final Value value;

            Pending(Target target, Value value) {
                this.target = target;
                this.value = value;
            }
        }

        private final VhdlModel model;
        private final Entity entity;
        private final Architecture arch;
        private final Map<String, SignalMeta> meta = new LinkedHashMap<>();
        private final Map<String, Value> regState = new LinkedHashMap<>();
        private final Set<String> registerTargets = new LinkedHashSet<>();
        private boolean prevClock;
        private String lastError = "";

        public VhdlSimulator(VhdlModel model) {
            this(model, null);
        }

        public VhdlSimulator(VhdlModel model, String entityName) {
            if (model == null) {
                throw new IllegalArgumentException("model must not be null");
            }
            this.model = model;
            final List<Diagnostic> diagnostics = validate(model);
            final List<Diagnostic> errors = new ArrayList<>();
            for (final Diagnostic d : diagnostics) {
                if (d.error) {
                    errors.add(d);
                }
            }
            if (!errors.isEmpty()) {
                throw new IllegalArgumentException("invalid VHDL model: " + errors.get(0).format());
            }
            Entity found = entityName == null ? null : model.entity(entityName);
            if (found == null && entityName == null && !model.entities.isEmpty()) {
                found = model.entities.get(0);
            }
            if (found == null) {
                throw new IllegalArgumentException("entity not found: " + entityName);
            }
            this.entity = found;
            this.arch = model.architectureFor(found.name);
            if (this.arch == null) {
                throw new IllegalArgumentException(
                        "no architecture found for entity: " + found.name);
            }
            for (final Port p : found.ports) {
                meta.put(p.name, new SignalMeta(p.name, p.range, p.direction));
            }
            for (final SignalDecl s : arch.signals) {
                meta.put(s.name, new SignalMeta(s.name, s.range, Direction.OUT));
            }
            for (final Stmt stmt : arch.statements) {
                if (stmt.kind == StmtKind.PROCESS) {
                    collectTargets(stmt.resetBody, registerTargets);
                    collectTargets(stmt.clockBody, registerTargets);
                }
            }
            for (final String name : registerTargets) {
                final SignalMeta m = meta.get(name);
                regState.put(name, Value.unknown(m == null ? 1 : m.width));
            }
        }

        private static void collectTargets(List<SeqStmt> body, Set<String> out) {
            if (body == null) {
                return;
            }
            for (final SeqStmt s : body) {
                if (s.kind == SeqKind.ASSIGN) {
                    out.add(s.target.name);
                } else {
                    collectTargets(s.thenBody, out);
                    collectTargets(s.elseBody, out);
                }
            }
        }

        public VhdlModel model() {
            return model;
        }

        public String entityName() {
            return entity.name;
        }

        public String lastError() {
            return lastError;
        }

        public boolean isSequential() {
            return !registerTargets.isEmpty();
        }

        public List<String> outputPortNames() {
            final List<String> out = new ArrayList<>();
            for (final Port p : entity.ports) {
                if (p.direction != Direction.IN) {
                    out.add(p.name);
                }
            }
            return out;
        }

        public List<String> inputPortNames() {
            final List<String> out = new ArrayList<>();
            for (final Port p : entity.ports) {
                if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                    out.add(p.name);
                }
            }
            return out;
        }

        /** Current register state snapshot. */
        public Map<String, Value> state() {
            return Collections.unmodifiableMap(new LinkedHashMap<>(regState));
        }

        public void reset() {
            prevClock = false;
            lastError = "";
            for (final String name : registerTargets) {
                final SignalMeta m = meta.get(name);
                regState.put(name, Value.unknown(m == null ? 1 : m.width));
            }
        }

        /** Combinational evaluation without a clock edge. */
        public Map<String, Value> evaluate(Map<String, Value> inputs) {
            return evaluate(inputs, false);
        }

        public Map<String, Value> evaluate(Map<String, Value> inputs, boolean clock) {
            return evaluateInternal(inputs, null, clock);
        }

        /**
         * Evaluates one step. If {@code state} is non-null it is loaded as the initial
         * register state and updated in place with the post-step register values.
         */
        public Map<String, Value> evaluate(Map<String, Value> inputs,
                Map<String, Value> state, boolean clock) {
            if (state != null) {
                for (final String name : registerTargets) {
                    final Value v = state.get(name);
                    if (v != null) {
                        regState.put(name, v);
                    }
                }
            }
            final Map<String, Value> result = evaluateInternal(inputs, state, clock);
            if (state != null) {
                for (final String name : registerTargets) {
                    state.put(name, regState.get(name));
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
            for (final SignalMeta m : meta.values()) {
                final Value reg = regState.get(m.name);
                env.put(m.name, reg != null ? fit(reg, m.width) : Value.unknown(m.width));
            }
            if (inputs != null) {
                final Map<String, Value> lower = new LinkedHashMap<>();
                for (final Map.Entry<String, Value> e : inputs.entrySet()) {
                    if (e.getKey() != null) {
                        lower.put(e.getKey().toLowerCase(Locale.ROOT), e.getValue());
                    }
                }
                for (final Port p : entity.ports) {
                    if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                        Value raw = inputs.get(p.name);
                        if (raw == null) {
                            raw = lower.get(p.name);
                        }
                        if (raw != null) {
                            env.put(p.name, fit(raw, p.width()));
                        }
                    }
                }
            }
            for (final ConstantDecl c : arch.constants) {
                try {
                    env.put(c.name, fit(evalExpr(c.value, env, meta), c.width()));
                } catch (EvalFailure failure) {
                    lastError = failure.getMessage();
                }
            }
            settle(arch, env, meta, 0);

            final boolean risingEdge = clock && !prevClock;
            boolean asyncActive = false;
            for (final Stmt stmt : arch.statements) {
                if (stmt.kind != StmtKind.PROCESS || stmt.asyncResetCondition == null) {
                    continue;
                }
                boolean resetNow = false;
                try {
                    resetNow = truthy(evalExpr(stmt.asyncResetCondition, env, meta));
                } catch (EvalFailure failure) {
                    lastError = failure.getMessage();
                }
                if (resetNow) {
                    asyncActive = true;
                    final List<Pending> pending = new ArrayList<>();
                    collectSeq(stmt.resetBody, env, meta, pending);
                    applyPending(pending, env, meta);
                }
            }
            if (asyncActive) {
                settle(arch, env, meta, 0);
            }
            if (risingEdge) {
                for (final Stmt stmt : arch.statements) {
                    if (stmt.kind != StmtKind.PROCESS) {
                        continue;
                    }
                    if (stmt.asyncResetCondition != null) {
                        boolean resetNow = false;
                        try {
                            resetNow = truthy(evalExpr(stmt.asyncResetCondition, env, meta));
                        } catch (EvalFailure failure) {
                            lastError = failure.getMessage();
                        }
                        if (resetNow) {
                            continue;
                        }
                    }
                    final List<Pending> pending = new ArrayList<>();
                    collectSeq(stmt.clockBody, env, meta, pending);
                    applyPending(pending, env, meta);
                }
                settle(arch, env, meta, 0);
            }
            prevClock = clock;

            final Map<String, Value> outputs = new LinkedHashMap<>();
            for (final Port p : entity.ports) {
                if (p.direction == Direction.IN) {
                    continue;
                }
                final Value v = env.get(p.name);
                outputs.put(p.name, fit(v == null ? Value.unknown(p.width()) : v, p.width()));
            }
            return outputs;
        }

        private void collectSeq(List<SeqStmt> body, Map<String, Value> env,
                Map<String, SignalMeta> metaMap, List<Pending> pending) {
            if (body == null) {
                return;
            }
            for (final SeqStmt s : body) {
                if (s.kind == SeqKind.ASSIGN) {
                    try {
                        final Value v = evalExpr(s.value, env, metaMap);
                        pending.add(new Pending(s.target, v));
                    } catch (EvalFailure failure) {
                        lastError = failure.getMessage();
                    }
                } else {
                    boolean take = false;
                    try {
                        take = truthy(evalExpr(s.condition, env, metaMap));
                    } catch (EvalFailure failure) {
                        lastError = failure.getMessage();
                    }
                    if (take) {
                        collectSeq(s.thenBody, env, metaMap, pending);
                    } else {
                        collectSeq(s.elseBody, env, metaMap, pending);
                    }
                }
            }
        }

        private void applyPending(List<Pending> pending, Map<String, Value> env,
                Map<String, SignalMeta> metaMap) {
            for (final Pending p : pending) {
                if (applyTarget(p.target, p.value, env, metaMap)) {
                    if (registerTargets.contains(p.target.name)) {
                        regState.put(p.target.name, env.get(p.target.name));
                    }
                }
            }
        }

        private void settle(Architecture a, Map<String, Value> env,
                Map<String, SignalMeta> metaMap, int depth) {
            if (depth > 16) {
                lastError = "component instantiation is nested too deeply (cycle?)";
                return;
            }
            final int maxIter = Math.min(1024, Math.max(32, a.statements.size() * 8
                    + env.size() * 2));
            for (int iteration = 0; iteration < maxIter; iteration++) {
                boolean changed = false;
                for (final Stmt stmt : a.statements) {
                    if (stmt.kind == StmtKind.PROCESS) {
                        continue;
                    }
                    try {
                        if (stmt.kind == StmtKind.CONDITIONAL_ASSIGN) {
                            final Value v = evalConditional(stmt, env, metaMap);
                            if (v != null && applyTarget(stmt.target, v, env, metaMap)) {
                                changed = true;
                            }
                        } else if (stmt.kind == StmtKind.SELECTED_ASSIGN) {
                            final Value v = evalSelected(stmt, env, metaMap);
                            if (v != null && applyTarget(stmt.target, v, env, metaMap)) {
                                changed = true;
                            }
                        } else if (stmt.kind == StmtKind.INSTANCE) {
                            if (evalInstance(stmt, env, metaMap, depth)) {
                                changed = true;
                            }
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

        private Value evalConditional(Stmt stmt, Map<String, Value> env,
                Map<String, SignalMeta> metaMap) {
            for (final AssignArm arm : stmt.arms) {
                if (arm.condition == null) {
                    return evalExpr(arm.value, env, metaMap);
                }
                final Value cond;
                try {
                    cond = evalExpr(arm.condition, env, metaMap);
                } catch (EvalFailure failure) {
                    lastError = failure.getMessage();
                    continue;
                }
                if (truthy(cond)) {
                    return evalExpr(arm.value, env, metaMap);
                }
                if (cond.width() == 1 && cond.get(0) == Value.Signal.UNKNOWN) {
                    final Range targetRange = rangeOf(stmt.target.name, metaMap);
                    if (targetRange != null) {
                        return Value.unknown(targetRange.width());
                    }
                }
            }
            return null;
        }

        private Value evalSelected(Stmt stmt, Map<String, Value> env,
                Map<String, SignalMeta> metaMap) {
            final Value sel = evalExpr(stmt.selector, env, metaMap);
            for (final AssignArm arm : stmt.arms) {
                if (arm.others) {
                    return evalExpr(arm.value, env, metaMap);
                }
                for (final Expr choice : arm.choices) {
                    final Value cv = evalExpr(choice, env, metaMap);
                    final Value eq = compareEq(sel, cv);
                    if (truthy(eq)) {
                        return evalExpr(arm.value, env, metaMap);
                    }
                }
            }
            return null;
        }

        private boolean evalInstance(Stmt stmt, Map<String, Value> env,
                Map<String, SignalMeta> metaMap, int depth) {
            final ComponentDecl comp = componentDecl(stmt.componentName);
            final Entity childEntity = model.entity(stmt.componentName);
            final List<Port> ports;
            if (comp != null) {
                ports = comp.ports;
            } else if (childEntity != null) {
                ports = childEntity.ports;
            } else {
                throw new EvalFailure("unknown component or entity: " + stmt.componentName);
            }
            final Entity targetEntity = childEntity;
            if (targetEntity == null) {
                throw new EvalFailure("component '" + stmt.componentName
                        + "' has no matching entity declaration to simulate");
            }
            final Architecture childArch = model.architectureFor(targetEntity.name);
            if (childArch == null) {
                throw new EvalFailure("no architecture for component entity: "
                        + targetEntity.name);
            }
            for (final Stmt s : childArch.statements) {
                if (s.kind == StmtKind.PROCESS) {
                    throw new EvalFailure("sequential component instantiation is not supported: "
                            + stmt.componentName);
                }
            }
            final Map<String, Port> formal = new LinkedHashMap<>();
            for (final Port p : ports) {
                formal.put(p.name, p);
            }
            final Map<Port, Expr> actuals = new LinkedHashMap<>();
            int positional = 0;
            for (final PortMap pm : stmt.portMaps) {
                final Port port;
                if (pm.formal != null) {
                    port = formal.get(pm.formal);
                    if (port == null) {
                        throw new EvalFailure("component " + stmt.componentName
                                + " has no port '" + pm.formal + "'");
                    }
                } else {
                    if (positional >= ports.size()) {
                        throw new EvalFailure("too many port map associations for "
                                + stmt.componentName);
                    }
                    port = ports.get(positional++);
                }
                actuals.put(port, pm.actual);
            }
            final Map<String, Value> childInputs = new LinkedHashMap<>();
            for (final Port p : ports) {
                if (p.direction == Direction.IN || p.direction == Direction.INOUT) {
                    final Expr actual = actuals.get(p);
                    Value v = Value.unknown(p.width());
                    if (actual != null) {
                        v = fit(evalExpr(actual, env, metaMap), p.width());
                    }
                    childInputs.put(p.name, v);
                }
            }
            final Map<String, Value> childEnv = new LinkedHashMap<>();
            final Map<String, SignalMeta> childMeta = new LinkedHashMap<>();
            for (final Port p : targetEntity.ports) {
                childMeta.put(p.name, new SignalMeta(p.name, p.range, p.direction));
                childEnv.put(p.name, p.direction == Direction.IN
                        ? Value.unknown(p.width()) : Value.unknown(p.width()));
            }
            for (final SignalDecl s : childArch.signals) {
                childMeta.put(s.name, new SignalMeta(s.name, s.range, Direction.OUT));
                childEnv.put(s.name, Value.unknown(s.width()));
            }
            for (final Map.Entry<String, Value> e : childInputs.entrySet()) {
                childEnv.put(e.getKey(), e.getValue());
                final SignalMeta m = childMeta.get(e.getKey());
                if (m != null) {
                    childEnv.put(e.getKey(), fit(e.getValue(), m.width));
                }
            }
            // Evaluate child with a temporary simulator context that shares model but
            // uses child-local env. Implemented by a small inline pass.
            final Map<String, Value> childOut = evalChild(childEntity, childArch, childEnv,
                    childMeta, depth + 1);
            boolean changed = false;
            for (final Port p : ports) {
                if (p.direction == Direction.IN) {
                    continue;
                }
                final Expr actual = actuals.get(p);
                if (actual == null) {
                    continue;
                }
                final Target t = Validator.exprToTarget(actual);
                if (t == null) {
                    throw new EvalFailure("output port '" + p.name
                            + "' actual must be a signal name, bit or slice");
                }
                final Value v = childOut.get(p.name);
                if (v != null && applyTarget(t, v, env, metaMap)) {
                    changed = true;
                }
            }
            return changed;
        }

        private Map<String, Value> evalChild(Entity ce, Architecture ca,
                Map<String, Value> env, Map<String, SignalMeta> childMeta, int depth) {
            // Constants
            for (final ConstantDecl c : ca.constants) {
                try {
                    env.put(c.name, fit(evalExpr(c.value, env, childMeta), c.width()));
                } catch (EvalFailure failure) {
                    lastError = failure.getMessage();
                }
            }
            settle(ca, env, childMeta, depth);
            final Map<String, Value> out = new LinkedHashMap<>();
            for (final Port p : ce.ports) {
                if (p.direction == Direction.IN) {
                    continue;
                }
                final Value v = env.get(p.name);
                out.put(p.name, fit(v == null ? Value.unknown(p.width()) : v, p.width()));
            }
            return out;
        }

        private ComponentDecl componentDecl(String name) {
            for (final ComponentDecl c : arch.components) {
                if (c.name.equalsIgnoreCase(name)) {
                    return c;
                }
            }
            return null;
        }

        private Range rangeOf(String name, Map<String, SignalMeta> metaMap) {
            final SignalMeta m = metaMap.get(name);
            return m == null ? null : m.range;
        }

        /* ------------------------- Expression evaluation ------------------------- */

        private Value evalExpr(Expr e, Map<String, Value> env,
                Map<String, SignalMeta> metaMap) {
            switch (e.kind) {
                case BIT:
                    return bitValue(e.text);
                case STRING: {
                    final String s = e.text;
                    if (s.isEmpty()) {
                        return Value.NIL;
                    }
                    final Value.Signal[] bits = new Value.Signal[s.length()];
                    for (int i = 0; i < s.length(); i++) {
                        bits[i] = charSignal(s.charAt(s.length() - 1 - i));
                    }
                    return valueFromBits(bits);
                }
                case HEX: {
                    final String s = e.text;
                    final Value.Signal[] bits = new Value.Signal[s.length() * 4];
                    for (int i = 0; i < s.length(); i++) {
                        final char ch = s.charAt(s.length() - 1 - i);
                        final int digit = Character.digit(ch, 16);
                        for (int b = 0; b < 4; b++) {
                            bits[i * 4 + b] = ((digit >> b) & 1) != 0
                                    ? Value.Signal.TRUE : Value.Signal.FALSE;
                        }
                    }
                    return valueFromBits(bits);
                }
                case INT: {
                    if (e.intValue < 0) {
                        throw new EvalFailure("negative integer literal is not supported");
                    }
                    int width = 1;
                    while (width < 32 && (e.intValue >>> width) != 0) {
                        width++;
                    }
                    final Value.Signal[] bits = new Value.Signal[width];
                    for (int i = 0; i < width; i++) {
                        bits[i] = ((e.intValue >>> i) & 1) != 0
                                ? Value.Signal.TRUE : Value.Signal.FALSE;
                    }
                    return valueFromBits(bits);
                }
                case IDENT: {
                    final Value v = env.get(e.name);
                    if (v == null) {
                        throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
                    }
                    return v;
                }
                case INDEX: {
                    final Value v = env.get(e.name);
                    if (v == null) {
                        throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
                    }
                    final Range range = rangeOf(e.name, metaMap);
                    if (range == null) {
                        throw new EvalFailure("no range for signal: " + e.name);
                    }
                    final int bit = range.indexToBit(e.index);
                    if (bit < 0 || bit >= v.width()) {
                        throw new EvalFailure("bit index " + e.index + " out of range for "
                                + e.name);
                    }
                    return singleBit(v.get(bit));
                }
                case SLICE: {
                    final Value v = env.get(e.name);
                    if (v == null) {
                        throw new EvalFailure("evaluation referenced unknown signal: " + e.name);
                    }
                    final Range range = rangeOf(e.name, metaMap);
                    if (range == null) {
                        throw new EvalFailure("no range for signal: " + e.name);
                    }
                    final int w = (e.downto ? e.sliceLeft - e.sliceRight
                            : e.sliceRight - e.sliceLeft) + 1;
                    if (w < 1 || w > Value.MAX_WIDTH) {
                        throw new EvalFailure("invalid slice width on " + e.name);
                    }
                    final Value.Signal[] bits = new Value.Signal[w];
                    for (int i = 0; i < w; i++) {
                        final int idx = e.downto ? e.sliceLeft - i : e.sliceLeft + i;
                        final int bit = range.indexToBit(idx);
                        if (bit < 0 || bit >= v.width()) {
                            throw new EvalFailure("slice index " + idx
                                    + " out of range for " + e.name);
                        }
                        bits[w - 1 - i] = v.get(bit);
                    }
                    return valueFromBits(bits);
                }
                case UNARY: {
                    if (!e.name.equals("not")) {
                        throw new EvalFailure("unsupported unary operator: " + e.name);
                    }
                    return notValue(evalExpr(e.left, env, metaMap));
                }
                case BINARY: {
                    final Value l = evalExpr(e.left, env, metaMap);
                    final Value r = evalExpr(e.right, env, metaMap);
                    switch (e.name) {
                        case "and":
                            return bitwise(l, r, "and");
                        case "or":
                            return bitwise(l, r, "or");
                        case "xor":
                            return bitwise(l, r, "xor");
                        case "nand":
                            return notValue(bitwise(l, r, "and"));
                        case "nor":
                            return notValue(bitwise(l, r, "or"));
                        case "xnor":
                            return notValue(bitwise(l, r, "xor"));
                        case "&":
                            return concat(l, r);
                        case "=":
                            return compareEq(l, r);
                        case "/=":
                            return notValue(compareEq(l, r));
                        default:
                            throw new EvalFailure("unsupported binary operator: " + e.name);
                    }
                }
                default:
                    throw new EvalFailure("unsupported expression");
            }
        }

        private boolean applyTarget(Target t, Value value, Map<String, Value> env,
                Map<String, SignalMeta> metaMap) {
            final SignalMeta m = metaMap.get(t.name);
            if (m == null) {
                throw new EvalFailure("undeclared target: " + t.name);
            }
            final Value current = env.getOrDefault(t.name, Value.unknown(m.width));
            Value updated;
            if (t.kind == TargetKind.WHOLE) {
                updated = fit(value, m.width);
            } else if (t.kind == TargetKind.BIT) {
                final int bit = m.range.indexToBit(t.index);
                if (bit < 0) {
                    throw new EvalFailure("bit index " + t.index + " out of range for " + t.name);
                }
                final Value one = fit(value, 1);
                updated = current.set(bit, one.get(0));
            } else {
                final int w = t.sliceWidth();
                if (w < 1) {
                    throw new EvalFailure("invalid slice width for " + t.name);
                }
                final Value fitted = fit(value, w);
                updated = current;
                for (int k = 0; k < w; k++) {
                    final int idx = t.downto ? t.right + k : t.right - k;
                    final int bit = m.range.indexToBit(idx);
                    if (bit < 0) {
                        throw new EvalFailure("slice index " + idx + " out of range for "
                                + t.name);
                    }
                    updated = updated.set(bit, fitted.get(k));
                }
            }
            if (!updated.equals(current)) {
                env.put(t.name, updated);
                return true;
            }
            return false;
        }
    }

    /* ---------------------------------------------------------------------- */
    /* Value helpers                                                           */
    /* ---------------------------------------------------------------------- */

    private static Value.Signal charSignal(char c) {
        switch (Character.toLowerCase(c)) {
            case '0':
            case 'l':
                return Value.Signal.FALSE;
            case '1':
            case 'h':
                return Value.Signal.TRUE;
            case 'e':
                return Value.Signal.ERROR;
            default:
                return Value.Signal.UNKNOWN;
        }
    }

    private static Value bitValue(String text) {
        if (text.isEmpty()) {
            return Value.UNKNOWN;
        }
        return singleBit(charSignal(text.charAt(0)));
    }

    private static Value singleBit(Value.Signal s) {
        switch (s) {
            case FALSE:
                return Value.FALSE;
            case TRUE:
                return Value.TRUE;
            case ERROR:
                return Value.ERROR;
            default:
                return Value.UNKNOWN;
        }
    }

    private static Value valueFromBits(Value.Signal[] bits) {
        if (bits.length == 0) {
            return Value.NIL;
        }
        Value v = Value.unknown(bits.length);
        for (int i = 0; i < bits.length; i++) {
            v = v.set(i, bits[i]);
        }
        return v;
    }

    private static Value fit(Value v, int width) {
        if (width < 1 || width > Value.MAX_WIDTH) {
            return Value.UNKNOWN;
        }
        final Value src = v == null ? Value.unknown(width) : v;
        if (src.width() == width) {
            return src;
        }
        final Value.Signal[] bits = new Value.Signal[width];
        for (int i = 0; i < width; i++) {
            bits[i] = i < src.width() ? src.get(i) : Value.Signal.FALSE;
        }
        return valueFromBits(bits);
    }

    private static Value notValue(Value v) {
        final Value.Signal[] bits = new Value.Signal[v.width()];
        for (int i = 0; i < v.width(); i++) {
            final Value.Signal s = v.get(i);
            if (s == Value.Signal.FALSE) {
                bits[i] = Value.Signal.TRUE;
            } else if (s == Value.Signal.TRUE) {
                bits[i] = Value.Signal.FALSE;
            } else {
                bits[i] = s;
            }
        }
        return valueFromBits(bits);
    }

    private static Value bitwise(Value a, Value b, String op) {
        final int width = Math.max(a.width(), b.width());
        if (width < 1) {
            return Value.NIL;
        }
        final Value.Signal[] bits = new Value.Signal[width];
        for (int i = 0; i < width; i++) {
            final Value.Signal x = i < a.width() ? a.get(i) : Value.Signal.FALSE;
            final Value.Signal y = i < b.width() ? b.get(i) : Value.Signal.FALSE;
            if (op.equals("and")) {
                if (x == Value.Signal.FALSE || y == Value.Signal.FALSE) {
                    bits[i] = Value.Signal.FALSE;
                } else if (x == Value.Signal.TRUE && y == Value.Signal.TRUE) {
                    bits[i] = Value.Signal.TRUE;
                } else if (x == Value.Signal.ERROR || y == Value.Signal.ERROR) {
                    bits[i] = Value.Signal.ERROR;
                } else {
                    bits[i] = Value.Signal.UNKNOWN;
                }
            } else if (op.equals("or")) {
                if (x == Value.Signal.TRUE || y == Value.Signal.TRUE) {
                    bits[i] = Value.Signal.TRUE;
                } else if (x == Value.Signal.FALSE && y == Value.Signal.FALSE) {
                    bits[i] = Value.Signal.FALSE;
                } else if (x == Value.Signal.ERROR || y == Value.Signal.ERROR) {
                    bits[i] = Value.Signal.ERROR;
                } else {
                    bits[i] = Value.Signal.UNKNOWN;
                }
            } else {
                if (x == Value.Signal.ERROR || y == Value.Signal.ERROR) {
                    bits[i] = Value.Signal.ERROR;
                } else if (!x.isKnown() || !y.isKnown()) {
                    bits[i] = Value.Signal.UNKNOWN;
                } else {
                    bits[i] = x != y ? Value.Signal.TRUE : Value.Signal.FALSE;
                }
            }
        }
        return valueFromBits(bits);
    }

    private static Value concat(Value left, Value right) {
        final int width = left.width() + right.width();
        if (width > Value.MAX_WIDTH) {
            throw new VhdlSimulator.EvalFailure("concatenation wider than "
                    + Value.MAX_WIDTH + " bits");
        }
        if (width == 0) {
            return Value.NIL;
        }
        final Value.Signal[] bits = new Value.Signal[width];
        for (int i = 0; i < right.width(); i++) {
            bits[i] = right.get(i);
        }
        for (int i = 0; i < left.width(); i++) {
            bits[right.width() + i] = left.get(i);
        }
        return valueFromBits(bits);
    }

    private static Value compareEq(Value a, Value b) {
        final int width = Math.max(a.width(), b.width());
        boolean unknown = false;
        for (int i = 0; i < width; i++) {
            final Value.Signal x = i < a.width() ? a.get(i) : Value.Signal.FALSE;
            final Value.Signal y = i < b.width() ? b.get(i) : Value.Signal.FALSE;
            if (!x.isKnown() || !y.isKnown()) {
                unknown = true;
            } else if (x != y) {
                return Value.FALSE;
            }
        }
        return unknown ? Value.UNKNOWN : Value.TRUE;
    }

    private static boolean truthy(Value v) {
        return v != null && v.width() == 1 && v.get(0) == Value.Signal.TRUE;
    }
}
