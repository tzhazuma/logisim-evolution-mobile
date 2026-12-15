/**
 * Logisim Mobile - Verilog-2001 synthesizable subset model, parser, validator,
 * canonical printer and simulator.
 *
 * Supported subset:
 *  - module/endmodule with ANSI-style or non-ANSI port declarations
 *    (input/output/inout, optional wire/reg, vector ranges [msb:lsb])
 *  - wire/reg declarations (scalar or vector) with optional initializers
 *  - parameter/localparam integer constants (module header or body)
 *  - assign statements with bitwise & | ^ ~ ~^, logical && || !, equality
 *    == !=, relational < <= > >=, ?: conditional, concatenation {a,b},
 *    replication {n{a}}, bit selects and constant part selects
 *  - sized/unsized literals: plain decimal, 'b/'h/'d/'o, 0x-underscored digits
 *  - module instantiations with named (.port(expr)) or positional connections
 *  - always @(posedge clk) / @(negedge clk) register blocks with blocking or
 *    non-blocking assignments and simple if/else (synchronous reset branches),
 *    and combinational always @(*) / @* blocks with blocking assignments
 *
 * Everything else is reported with line/column-numbered diagnostics.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export class IllegalArgumentException extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'IllegalArgumentException';
  }
}

export enum Direction {
  IN = 'in',
  OUT = 'out',
  INOUT = 'inout'
}

export enum SignalKind {
  WIRE = 'wire',
  REG = 'reg'
}

export enum AlwaysKind {
  COMB = 0,
  CLOCKED = 1
}

export enum TargetKind {
  WHOLE = 0,
  BIT = 1,
  SLICE = 2
}

export enum ExprKind {
  LITERAL = 0,
  IDENT = 1,
  BIT_SELECT = 2,
  SLICE = 3,
  CONCAT = 4,
  REPLICATE = 5,
  UNARY = 6,
  BINARY = 7,
  CONDITIONAL = 8
}

export enum SeqKind {
  ASSIGN = 0,
  IF = 1,
  BLOCK = 2
}

export class Diagnostic {
  line: number;
  column: number;
  error: boolean;
  message: string;

  constructor(line: number, column: number, error: boolean, message: string) {
    this.line = line;
    this.column = column;
    this.error = error;
    this.message = message;
  }

  format(): string {
    return (this.error ? 'error' : 'warning') + ':' + this.line + ':' + this.column + ': '
      + this.message;
  }

  toString(): string {
    return this.format();
  }
}

export class Range {
  msb: number;
  lsb: number;
  width: number;

  constructor(msb: number, lsb: number) {
    this.msb = msb;
    this.lsb = lsb;
    this.width = Math.abs(msb - lsb) + 1;
  }

  indexToBit(index: number): number {
    const pos: number = this.msb >= this.lsb ? index - this.lsb : this.lsb - index;
    return pos < 0 || pos >= this.width ? -1 : pos;
  }

  text(): string {
    return '[' + this.msb + ':' + this.lsb + ']';
  }
}

export class Port {
  name: string;
  direction: Direction;
  range: Range;
  isReg: boolean;
  declared: boolean;
  line: number;

  constructor(name: string, direction: Direction, range: Range, isReg: boolean,
    declared: boolean, line: number) {
    this.name = name;
    this.direction = direction;
    this.range = range;
    this.isReg = isReg;
    this.declared = declared;
    this.line = line;
  }

  width(): number {
    return this.range.width;
  }
}

export class SignalDecl {
  name: string;
  kind: SignalKind;
  range: Range;
  init: Expr | null;
  line: number;

  constructor(name: string, kind: SignalKind, range: Range, init: Expr | null, line: number) {
    this.name = name;
    this.kind = kind;
    this.range = range;
    this.init = init;
    this.line = line;
  }

  width(): number {
    return this.range.width;
  }
}

export class ParamDecl {
  name: string;
  value: number;
  local: boolean;
  line: number;

  constructor(name: string, value: number, local: boolean, line: number) {
    this.name = name;
    this.value = value;
    this.local = local;
    this.line = line;
  }
}

export class Target {
  name: string = '';
  kind: TargetKind = TargetKind.WHOLE;
  index: number = 0;
  msb: number = 0;
  lsb: number = 0;
  line: number = 0;

  constructor(name?: string, kind?: TargetKind, line?: number) {
    if (name !== undefined) {
      this.name = name;
    }
    if (kind !== undefined) {
      this.kind = kind;
    }
    if (line !== undefined) {
      this.line = line;
    }
  }

  startsAt(msb: number, lsb: number): Target {
    this.kind = TargetKind.SLICE;
    this.msb = msb;
    this.lsb = lsb;
    return this;
  }

  sliceWidth(): number {
    return Math.abs(this.msb - this.lsb) + 1;
  }
}

export class Expr {
  kind: ExprKind = ExprKind.IDENT;
  line: number = 0;
  column: number = 0;
  op: string = '';
  name: string = '';
  bits: string = '';
  width: number = 0;
  intValue: number = 0;
  left: Expr | null = null;
  right: Expr | null = null;
  third: Expr | null = null;
  items: Expr[] = [];
  index: number = 0;
  sliceMsb: number = 0;
  sliceLsb: number = 0;
  repCount: number = 0;

  static literal(data: LiteralData, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.LITERAL;
    e.bits = data.bits;
    e.width = data.width;
    e.intValue = data.intValue;
    e.line = line;
    e.column = column;
    return e;
  }

  static ident(name: string, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.IDENT;
    e.name = name;
    e.line = line;
    e.column = column;
    return e;
  }

  static bitSelect(name: string, index: number, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.BIT_SELECT;
    e.name = name;
    e.index = index;
    e.line = line;
    e.column = column;
    return e;
  }

  static sliceSelect(name: string, msb: number, lsb: number, line: number,
    column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.SLICE;
    e.name = name;
    e.sliceMsb = msb;
    e.sliceLsb = lsb;
    e.line = line;
    e.column = column;
    return e;
  }

  static concat(items: Expr[], line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.CONCAT;
    e.items = items.slice();
    e.line = line;
    e.column = column;
    return e;
  }

  static replicate(count: number, inner: Expr, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.REPLICATE;
    e.repCount = count;
    e.left = inner;
    e.line = line;
    e.column = column;
    return e;
  }

  static unary(op: string, operand: Expr, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.UNARY;
    e.op = op;
    e.left = operand;
    e.line = line;
    e.column = column;
    return e;
  }

  static binary(op: string, left: Expr, right: Expr, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.BINARY;
    e.op = op;
    e.left = left;
    e.right = right;
    e.line = line;
    e.column = column;
    return e;
  }

  static conditional(cond: Expr, yes: Expr, no: Expr, line: number, column: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.CONDITIONAL;
    e.left = cond;
    e.right = yes;
    e.third = no;
    e.line = line;
    e.column = column;
    return e;
  }
}

export class LiteralData {
  width: number;
  bits: string;
  hasUnknown: boolean;
  intValue: number;

  constructor(width: number, bits: string, hasUnknown: boolean, intValue: number) {
    this.width = width;
    this.bits = bits;
    this.hasUnknown = hasUnknown;
    this.intValue = intValue;
  }
}

export class ContAssign {
  target: Target;
  value: Expr;
  line: number;

  constructor(target: Target, value: Expr, line: number) {
    this.target = target;
    this.value = value;
    this.line = line;
  }
}

export class SeqStmt {
  kind: SeqKind = SeqKind.ASSIGN;
  line: number = 0;
  target: Target | null = null;
  value: Expr | null = null;
  nonBlocking: boolean = false;
  condition: Expr | null = null;
  thenBody: SeqStmt | null = null;
  elseBody: SeqStmt | null = null;
  body: SeqStmt[] = [];
}

export class AlwaysBlock {
  kind: AlwaysKind;
  clock: string;
  edge: string;
  body: SeqStmt;
  line: number;

  constructor(kind: AlwaysKind, clock: string, edge: string, body: SeqStmt, line: number) {
    this.kind = kind;
    this.clock = clock;
    this.edge = edge;
    this.body = body;
    this.line = line;
  }
}

export class PortConnection {
  formal: string | null;
  actual: Expr;
  line: number;

  constructor(formal: string | null, actual: Expr, line: number) {
    this.formal = formal;
    this.actual = actual;
    this.line = line;
  }
}

export class Instance {
  moduleName: string;
  instanceName: string;
  connections: PortConnection[];
  line: number;

  constructor(moduleName: string, instanceName: string, connections: PortConnection[],
    line: number) {
    this.moduleName = moduleName;
    this.instanceName = instanceName;
    this.connections = connections.slice();
    this.line = line;
  }
}

export class VerilogModule {
  name: string;
  line: number;
  ports: Port[] = [];
  signals: SignalDecl[] = [];
  params: ParamDecl[] = [];
  paramValues: Map<string, number> = new Map<string, number>();
  assigns: ContAssign[] = [];
  alwaysBlocks: AlwaysBlock[] = [];
  instances: Instance[] = [];

  constructor(name: string, line: number) {
    this.name = name;
    this.line = line;
  }

  port(name: string): Port | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name) {
        return this.ports[i];
      }
    }
    return null;
  }

  signal(name: string): SignalDecl | null {
    for (let i: number = 0; i < this.signals.length; i++) {
      if (this.signals[i].name === name) {
        return this.signals[i];
      }
    }
    return null;
  }

  param(name: string): ParamDecl | null {
    for (let i: number = 0; i < this.params.length; i++) {
      if (this.params[i].name === name) {
        return this.params[i];
      }
    }
    return null;
  }

  rangeOf(name: string): Range | null {
    const p: Port | null = this.port(name);
    if (p !== null) {
      return p.range;
    }
    const s: SignalDecl | null = this.signal(name);
    if (s !== null) {
      return s.range;
    }
    return null;
  }

  hasClockedAlways(): boolean {
    for (let i: number = 0; i < this.alwaysBlocks.length; i++) {
      if (this.alwaysBlocks[i].kind === AlwaysKind.CLOCKED) {
        return true;
      }
    }
    return false;
  }

  isAssignedInAlways(name: string): boolean {
    for (let i: number = 0; i < this.alwaysBlocks.length; i++) {
      if (VerilogModule.bodyAssigns(this.alwaysBlocks[i].body, name)) {
        return true;
      }
    }
    return false;
  }

  private static bodyAssigns(stmt: SeqStmt, name: string): boolean {
    if (stmt.kind === SeqKind.ASSIGN) {
      return stmt.target !== null && stmt.target.name === name;
    }
    if (stmt.kind === SeqKind.BLOCK) {
      for (let i: number = 0; i < stmt.body.length; i++) {
        if (VerilogModule.bodyAssigns(stmt.body[i], name)) {
          return true;
        }
      }
    }
    if (stmt.kind === SeqKind.IF) {
      if (stmt.thenBody !== null && VerilogModule.bodyAssigns(stmt.thenBody, name)) {
        return true;
      }
      if (stmt.elseBody !== null && VerilogModule.bodyAssigns(stmt.elseBody, name)) {
        return true;
      }
    }
    return false;
  }
}

export class VerilogModel {
  modules: VerilogModule[];

  constructor(modules: VerilogModule[]) {
    this.modules = modules.slice();
  }

  module(name: string | null): VerilogModule | null {
    if (name === null) {
      return null;
    }
    for (let i: number = 0; i < this.modules.length; i++) {
      if (this.modules[i].name === name) {
        return this.modules[i];
      }
    }
    return null;
  }

  toVerilog(): string {
    return VerilogPrinter.prettyPrint(this);
  }

  validate(): Diagnostic[] {
    return VerilogValidator.validate(this);
  }
}

export class VerilogParseResult {
  model: VerilogModel;
  diagnostics: Diagnostic[];

  constructor(model: VerilogModel, diagnostics: Diagnostic[]) {
    this.model = model;
    this.diagnostics = diagnostics.slice();
  }

  ok(): boolean {
    for (let i: number = 0; i < this.diagnostics.length; i++) {
      if (this.diagnostics[i].error) {
        return false;
      }
    }
    return true;
  }

  errors(): Diagnostic[] {
    const out: Diagnostic[] = [];
    for (let i: number = 0; i < this.diagnostics.length; i++) {
      if (this.diagnostics[i].error) {
        out.push(this.diagnostics[i]);
      }
    }
    return out;
  }

  errorText(): string {
    const parts: string[] = [];
    for (let i: number = 0; i < this.diagnostics.length; i++) {
      parts.push(this.diagnostics[i].format());
    }
    return parts.join('\n');
  }
}

/* -------------------------------------------------------------------------- */
/* Lexer / parser                                                             */
/* -------------------------------------------------------------------------- */

enum TokKind {
  IDENT = 0,
  NUMBER = 1,
  SYMBOL = 2,
  EOF = 3
}

class Token {
  kind: TokKind;
  text: string;
  line: number;
  column: number;

  constructor(kind: TokKind, text: string, line: number, column: number) {
    this.kind = kind;
    this.text = text;
    this.line = line;
    this.column = column;
  }

  isSym(s: string): boolean {
    return this.kind === TokKind.SYMBOL && this.text === s;
  }

  isWord(w: string): boolean {
    return this.kind === TokKind.IDENT && this.text === w;
  }
}

class ParseError extends Error {
  line: number;
  column: number;

  constructor(line: number, column: number, message: string) {
    super(message);
    this.name = 'ParseError';
    this.line = line;
    this.column = column;
  }
}

class EvalFailure extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'EvalFailure';
  }
}

class SensItem {
  edge: string;
  name: string;

  constructor(edge: string, name: string) {
    this.edge = edge;
    this.name = name;
  }
}

function isAlphaCode(c: number): boolean {
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95;
}

function isDigitCode(c: number): boolean {
  return c >= 48 && c <= 57;
}

function isIdentCode(c: number): boolean {
  return isAlphaCode(c) || isDigitCode(c) || c === 36;
}

function isHexDigit(ch: string): boolean {
  const c: number = ch.charCodeAt(0);
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102);
}

function isValueChar(ch: string): boolean {
  return isHexDigit(ch) || ch === '_' || ch === 'x' || ch === 'X' || ch === 'z' || ch === 'Z'
    || ch === '?';
}

function parseLiteralData(t: Token): LiteralData {
  const raw: string = t.text;
  let s: string = '';
  for (let i: number = 0; i < raw.length; i++) {
    if (raw.charAt(i) !== '_') {
      s += raw.charAt(i);
    }
  }
  if (s.length === 0) {
    throw new ParseError(t.line, t.column, 'invalid number literal: ' + raw);
  }
  const quote: number = s.indexOf("'");
  if (quote < 0) {
    let ok: boolean = true;
    for (let i: number = 0; i < s.length; i++) {
      if (!isDigitCode(s.charCodeAt(i))) {
        ok = false;
      }
    }
    if (!ok) {
      throw new ParseError(t.line, t.column, 'invalid decimal literal: ' + raw);
    }
    const value: number = Number(s);
    if (!Number.isFinite(value)) {
      throw new ParseError(t.line, t.column, 'invalid decimal literal: ' + raw);
    }
    let bin: string = Math.floor(value).toString(2);
    const width: number = Math.max(32, bin.length);
    if (width > MAX_WIDTH) {
      throw new ParseError(t.line, t.column, 'literal wider than ' + MAX_WIDTH + ' bits');
    }
    while (bin.length < width) {
      bin = '0' + bin;
    }
    return new LiteralData(width, bin, false, Math.floor(value));
  }
  let size: number = 0;
  let sized: boolean = false;
  let rest: string = s.substring(quote + 1);
  if (quote > 0) {
    const sizeText: string = s.substring(0, quote);
    for (let i: number = 0; i < sizeText.length; i++) {
      if (!isDigitCode(sizeText.charCodeAt(i))) {
        throw new ParseError(t.line, t.column, 'invalid literal size: ' + raw);
      }
    }
    size = Number(sizeText);
    sized = true;
  }
  if (rest.length > 0 && (rest.charAt(0) === 's' || rest.charAt(0) === 'S')) {
    rest = rest.substring(1);
  }
  if (rest.length === 0) {
    throw new ParseError(t.line, t.column, 'invalid literal: ' + raw);
  }
  const base: string = rest.charAt(0).toLowerCase();
  let digits: string = rest.substring(1);
  if (!sized && digits.length === 0 && (base === '0' || base === '1'
    || base === 'x' || base === 'z')) {
    // SystemVerilog-style fill literal '0 / '1 / 'x / 'z
    digits = base;
    return Parser.buildBasedLiteral('b', digits, true, 1, t);
  }
  if (base === 'b' || base === 'o' || base === 'h' || base === 'd') {
    return Parser.buildBasedLiteral(base, digits, sized, size, t);
  }
  throw new ParseError(t.line, t.column, 'invalid literal base in: ' + raw);
}

class Parser {
  private tokens: Token[] = [];
  private diagnostics: Diagnostic[] = [];
  private pos: number = 0;
  private currentParams: Map<string, number> = new Map<string, number>();

  constructor(source: string) {
    this.lex(source);
  }

  private lex(src: string): void {
    let i: number = 0;
    let line: number = 1;
    let col: number = 1;
    const n: number = src.length;
    while (i < n) {
      const c: string = src.charAt(i);
      const code: number = src.charCodeAt(i);
      if (c === '\n') {
        i++;
        line++;
        col = 1;
        continue;
      }
      if (c === '\r' || c === '\t' || c === ' ') {
        i++;
        col++;
        continue;
      }
      if (c === '/' && i + 1 < n && src.charAt(i + 1) === '/') {
        while (i < n && src.charAt(i) !== '\n') {
          i++;
          col++;
        }
        continue;
      }
      if (c === '/' && i + 1 < n && src.charAt(i + 1) === '*') {
        i += 2;
        col += 2;
        while (i + 1 < n && !(src.charAt(i) === '*' && src.charAt(i + 1) === '/')) {
          if (src.charAt(i) === '\n') {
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
      if (c === '`') {
        const startCol: number = col;
        let name: string = '';
        i++;
        col++;
        while (i < n && isIdentCode(src.charCodeAt(i))) {
          name += src.charAt(i);
          i++;
          col++;
        }
        while (i < n && src.charAt(i) !== '\n') {
          i++;
          col++;
        }
        this.diagnostics.push(new Diagnostic(line, startCol, false,
          'ignored compiler directive \'`' + name + '\''));
        continue;
      }
      if (isAlphaCode(code) || (c === '$' && i + 1 < n
        && isAlphaCode(src.charCodeAt(i + 1)))) {
        const start: number = i;
        const startCol: number = col;
        while (i < n && isIdentCode(src.charCodeAt(i))) {
          i++;
          col++;
        }
        this.tokens.push(new Token(TokKind.IDENT, src.substring(start, i), line, startCol));
        continue;
      }
      if (isDigitCode(code)) {
        const start: number = i;
        const startCol: number = col;
        while (i < n && (isDigitCode(src.charCodeAt(i)) || src.charAt(i) === '_')) {
          i++;
          col++;
        }
        if (i < n && src.charAt(i) === "'") {
          i++;
          col++;
          if (i < n && (src.charAt(i) === 's' || src.charAt(i) === 'S')) {
            i++;
            col++;
          }
          if (i < n) {
            const b: string = src.charAt(i).toLowerCase();
            if (b === 'b' || b === 'o' || b === 'd' || b === 'h') {
              i++;
              col++;
              while (i < n && isValueChar(src.charAt(i))) {
                i++;
                col++;
              }
            }
          }
        }
        this.tokens.push(new Token(TokKind.NUMBER, src.substring(start, i), line, startCol));
        continue;
      }
      if (c === "'") {
        const startCol: number = col;
        let j: number = i + 1;
        if (j < n && (src.charAt(j) === 's' || src.charAt(j) === 'S')) {
          j++;
        }
        if (j < n) {
          const b: string = src.charAt(j).toLowerCase();
          if (b === 'b' || b === 'o' || b === 'd' || b === 'h') {
            j++;
            while (j < n && isValueChar(src.charAt(j))) {
              j++;
            }
            col += j - i;
            this.tokens.push(new Token(TokKind.NUMBER, src.substring(i, j), line, startCol));
            i = j;
            continue;
          }
          if (b === '0' || b === '1' || b === 'x' || b === 'z') {
            col += 2;
            this.tokens.push(new Token(TokKind.NUMBER, src.substring(i, i + 2), line,
              startCol));
            i += 2;
            continue;
          }
        }
        this.tokens.push(new Token(TokKind.SYMBOL, "'", line, col));
        i++;
        col++;
        continue;
      }
      const two: string = i + 1 < n ? src.substring(i, i + 2) : '';
      if (two === '<=' || two === '>=' || two === '==' || two === '!='
        || two === '&&' || two === '||' || two === '~^' || two === '^~'
        || two === '<<' || two === '>>') {
        this.tokens.push(new Token(TokKind.SYMBOL, two, line, col));
        i += 2;
        col += 2;
        continue;
      }
      this.tokens.push(new Token(TokKind.SYMBOL, c, line, col));
      i++;
      col++;
    }
    this.tokens.push(new Token(TokKind.EOF, '', line, col));
  }

  private peek(): Token {
    return this.peekAhead(0);
  }

  private peekAhead(ahead: number): Token {
    const idx: number = Math.min(this.tokens.length - 1, this.pos + ahead);
    return this.tokens[idx];
  }

  private next(): Token {
    const t: Token = this.peek();
    if (this.pos < this.tokens.length - 1) {
      this.pos++;
    }
    return t;
  }

  private isWord(w: string): boolean {
    return this.peek().isWord(w);
  }

  private matchWord(w: string): boolean {
    if (this.isWord(w)) {
      this.next();
      return true;
    }
    return false;
  }

  private expectWord(w: string): void {
    if (!this.isWord(w)) {
      this.fail('expected \'' + w + '\' but found \'' + Parser.describe(this.peek()) + '\'');
    }
    this.next();
  }

  private matchSym(s: string): boolean {
    if (this.peek().isSym(s)) {
      this.next();
      return true;
    }
    return false;
  }

  private expectSym(s: string): void {
    if (!this.peek().isSym(s)) {
      this.fail('expected \'' + s + '\' but found \'' + Parser.describe(this.peek()) + '\'');
    }
    this.next();
  }

  private expectIdent(): string {
    if (this.peek().kind !== TokKind.IDENT) {
      this.fail('expected identifier but found \'' + Parser.describe(this.peek()) + '\'');
    }
    return this.next().text;
  }

  private static describe(t: Token): string {
    return t.kind === TokKind.EOF ? '<end of file>' : t.text;
  }

  private fail(message: string): void {
    const t: Token = this.peek();
    throw new ParseError(t.line, t.column, message);
  }

  static buildBasedLiteral(base: string, digitsRaw: string, sized: boolean, size: number,
    t: Token): LiteralData {
    if (digitsRaw.length === 0) {
      throw new ParseError(t.line, t.column, 'literal has no digits: ' + t.text);
    }
    if (sized && (size < 1 || size > MAX_WIDTH)) {
      throw new ParseError(t.line, t.column,
        'literal width must be 1..' + MAX_WIDTH + ': ' + t.text);
    }
    if (base === 'd') {
      let unknown: boolean = false;
      let decText: string = '';
      for (let i: number = 0; i < digitsRaw.length; i++) {
        const ch: string = digitsRaw.charAt(i).toLowerCase();
        if (ch === 'x' || ch === 'z' || ch === '?') {
          unknown = true;
        } else if (ch >= '0' && ch <= '9') {
          decText += ch;
        } else {
          throw new ParseError(t.line, t.column, 'invalid decimal digit in literal: ' + t.text);
        }
      }
      if (unknown) {
        const width: number = sized ? size : 32;
        let bits: string = '';
        for (let i: number = 0; i < width; i++) {
          bits += 'x';
        }
        return new LiteralData(width, bits, true, 0);
      }
      const value: number = Number(decText);
      if (!Number.isFinite(value)) {
        throw new ParseError(t.line, t.column, 'invalid decimal literal: ' + t.text);
      }
      let bin: string = Math.floor(value).toString(2);
      const width: number = sized ? size : Math.max(32, bin.length);
      if (width > MAX_WIDTH) {
        throw new ParseError(t.line, t.column, 'literal wider than ' + MAX_WIDTH + ' bits');
      }
      if (bin.length > width) {
        bin = bin.substring(bin.length - width);
      }
      while (bin.length < width) {
        bin = '0' + bin;
      }
      return new LiteralData(width, bin, false, Math.floor(value));
    }
    const unit: number = base === 'b' ? 1 : (base === 'o' ? 3 : 4);
    let rawBits: string = '';
    for (let i: number = 0; i < digitsRaw.length; i++) {
      const ch: string = digitsRaw.charAt(i);
      if (ch === 'x' || ch === 'X') {
        for (let k: number = 0; k < unit; k++) {
          rawBits += 'x';
        }
      } else if (ch === 'z' || ch === 'Z' || ch === '?') {
        for (let k: number = 0; k < unit; k++) {
          rawBits += 'z';
        }
      } else if (base === 'b' && (ch === '0' || ch === '1')) {
        rawBits += ch;
      } else if (base === 'o' && ch >= '0' && ch <= '7') {
        let v: number = ch.charCodeAt(0) - 48;
        let piece: string = '';
        for (let k: number = 0; k < 3; k++) {
          piece = ((v >> k) & 1) !== 0 ? '1' + piece : '0' + piece;
        }
        rawBits += piece;
      } else if (base === 'h' && isHexDigit(ch)) {
        let v: number = 0;
        const lc: string = ch.toLowerCase();
        if (lc >= '0' && lc <= '9') {
          v = lc.charCodeAt(0) - 48;
        } else {
          v = lc.charCodeAt(0) - 97 + 10;
        }
        let piece: string = '';
        for (let k: number = 0; k < 4; k++) {
          piece = ((v >> k) & 1) !== 0 ? '1' + piece : '0' + piece;
        }
        rawBits += piece;
      } else {
        throw new ParseError(t.line, t.column, 'invalid digit \'' + ch + '\' in literal: '
          + t.text);
      }
    }
    let bits: string = rawBits;
    let width: number = bits.length;
    if (sized) {
      width = size;
      if (bits.length > width) {
        bits = bits.substring(bits.length - width);
      }
      while (bits.length < width) {
        bits = '0' + bits;
      }
    }
    if (width > MAX_WIDTH) {
      throw new ParseError(t.line, t.column, 'literal wider than ' + MAX_WIDTH + ' bits');
    }
    let hasUnknown: boolean = false;
    let value: number = 0;
    for (let i: number = 0; i < bits.length; i++) {
      const ch: string = bits.charAt(i);
      if (ch === 'x' || ch === 'z') {
        hasUnknown = true;
      } else if (!hasUnknown) {
        value = value * 2 + (ch === '1' ? 1 : 0);
      }
    }
    return new LiteralData(width, bits, hasUnknown, value);
  }

  parseDesign(): VerilogParseResult {
    const modules: VerilogModule[] = [];
    while (this.peek().kind !== TokKind.EOF) {
      try {
        if (this.isWord('module')) {
          modules.push(this.parseModule());
        } else if (this.matchSym(';')) {
          // stray semicolon
        } else {
          const t: Token = this.peek();
          this.diagnostics.push(new Diagnostic(t.line, t.column, true,
            'unsupported top-level token: \'' + Parser.describe(t) + '\''));
          this.next();
        }
      } catch (err) {
        const pe: ParseError = err as ParseError;
        this.diagnostics.push(new Diagnostic(pe.line, pe.column, true, pe.message));
        this.skipToNextModule();
      }
    }
    return new VerilogParseResult(new VerilogModel(modules), this.diagnostics);
  }

  private skipToNextModule(): void {
    while (this.peek().kind !== TokKind.EOF) {
      if (this.isWord('module')) {
        return;
      }
      this.next();
    }
  }

  private skipBeginEnd(): void {
    if (!this.isWord('begin')) {
      return;
    }
    this.next();
    let depth: number = 1;
    while (this.peek().kind !== TokKind.EOF && depth > 0) {
      if (this.isWord('begin')) {
        depth++;
        this.next();
      } else if (this.isWord('end')) {
        depth--;
        this.next();
      } else if (this.isWord('endmodule')) {
        return;
      } else {
        this.next();
      }
    }
  }

  private skipCaseEnd(): void {
    let depth: number = 0;
    while (this.peek().kind !== TokKind.EOF) {
      if (this.isWord('case') || this.isWord('casez') || this.isWord('casex')) {
        depth++;
        this.next();
      } else if (this.isWord('endcase')) {
        depth--;
        this.next();
        if (depth <= 0) {
          return;
        }
      } else if (this.isWord('endmodule')) {
        return;
      } else {
        this.next();
      }
    }
  }

  private recoverBodyItem(): void {
    if (this.peek().kind === TokKind.EOF) {
      return;
    }
    if (this.isWord('begin')) {
      this.skipBeginEnd();
      return;
    }
    if (this.isWord('case') || this.isWord('casez') || this.isWord('casex')) {
      this.skipCaseEnd();
      return;
    }
    while (this.peek().kind !== TokKind.EOF) {
      if (this.isWord('endmodule')) {
        return;
      }
      if (this.isWord('begin')) {
        this.skipBeginEnd();
        return;
      }
      if (this.isWord('case') || this.isWord('casez') || this.isWord('casex')) {
        this.skipCaseEnd();
        return;
      }
      if (this.peek().isSym(';')) {
        this.next();
        return;
      }
      if (this.isWord('end') || this.isWord('endcase') || this.isWord('endgenerate')) {
        this.next();
        return;
      }
      this.next();
    }
  }

  private parseModule(): VerilogModule {
    const start: Token = this.peek();
    this.expectWord('module');
    const name: string = this.expectIdent();
    const mod: VerilogModule = new VerilogModule(name, start.line);
    this.currentParams = mod.paramValues;
    if (this.matchSym('#')) {
      this.parseHeaderParams(mod);
    }
    if (this.matchSym('(')) {
      if (this.isWord('input') || this.isWord('output') || this.isWord('inout')) {
        this.parseAnsiPorts(mod);
      } else {
        this.parseNonAnsiPortList(mod);
      }
    }
    this.expectSym(';');
    while (this.peek().kind !== TokKind.EOF && !this.isWord('endmodule')) {
      if (this.isWord('end') || this.isWord('endcase') || this.isWord('endgenerate')) {
        const stray: Token = this.next();
        this.diagnostics.push(new Diagnostic(stray.line, stray.column, true,
          'unexpected token in module body: ' + stray.text));
        continue;
      }
      try {
        this.parseBodyItem(mod);
      } catch (err) {
        const pe: ParseError = err as ParseError;
        this.diagnostics.push(new Diagnostic(pe.line, pe.column, true, pe.message));
        this.recoverBodyItem();
      }
    }
    if (!this.matchWord('endmodule')) {
      this.fail('unterminated module ' + name + ' (missing endmodule)');
    }
    if (this.matchSym(':')) {
      this.expectIdent();
    }
    return mod;
  }

  private parseHeaderParams(mod: VerilogModule): void {
    this.expectSym('(');
    if (!this.peek().isSym(')')) {
      while (true) {
        this.matchWord('parameter');
        this.matchWord('localparam');
        if (this.isWord('integer')) {
          this.next();
        }
        if (this.isWord('signed')) {
          this.next();
        }
        if (this.peek().isSym('[')) {
          this.fail('vector parameter ranges are not supported');
        }
        const t: Token = this.peek();
        const pname: string = this.expectIdent();
        this.expectSym('=');
        const value: number = this.parseIntConst();
        mod.params.push(new ParamDecl(pname, value, false, t.line));
        mod.paramValues.set(pname, value);
        if (!this.matchSym(',')) {
          break;
        }
      }
    }
    this.expectSym(')');
  }

  private parseAnsiPorts(mod: VerilogModule): void {
    let curDir: Direction = Direction.IN;
    let curReg: boolean = false;
    let curRange: Range = new Range(0, 0);
    let haveDir: boolean = false;
    while (true) {
      if (this.isWord('input') || this.isWord('output') || this.isWord('inout')) {
        const dirTok: Token = this.next();
        curDir = dirTok.text === 'input' ? Direction.IN
          : (dirTok.text === 'output' ? Direction.OUT : Direction.INOUT);
        curReg = false;
        curRange = new Range(0, 0);
        haveDir = true;
        if (this.matchWord('reg')) {
          curReg = true;
        } else {
          this.matchWord('wire');
        }
        if (this.matchWord('signed')) {
          // signedness is accepted but treated as unsigned
        }
        if (this.peek().isSym('[')) {
          curRange = this.parseRange();
        }
      } else if (!haveDir) {
        this.fail('expected port direction but found \''
          + Parser.describe(this.peek()) + '\'');
      }
      const t: Token = this.peek();
      const pname: string = this.expectIdent();
      mod.ports.push(new Port(pname, curDir, curRange, curReg, true, t.line));
      if (this.matchSym(',')) {
        if (this.peek().isSym(')')) {
          this.fail('trailing comma in port list');
        }
        continue;
      }
      break;
    }
    this.expectSym(')');
  }

  private parseNonAnsiPortList(mod: VerilogModule): void {
    if (!this.peek().isSym(')')) {
      while (true) {
        const t: Token = this.peek();
        const pname: string = this.expectIdent();
        mod.ports.push(new Port(pname, Direction.IN, new Range(0, 0), false, false, t.line));
        if (!this.matchSym(',')) {
          break;
        }
      }
    }
    this.expectSym(')');
  }

  private parseRange(): Range {
    this.expectSym('[');
    const msb: number = this.parseIntConst();
    this.expectSym(':');
    const lsb: number = this.parseIntConst();
    this.expectSym(']');
    const range: Range = new Range(msb, lsb);
    if (range.width < 1 || range.width > MAX_WIDTH) {
      throw new ParseError(this.peek().line, this.peek().column,
        'unsupported vector range ' + range.text() + ' (width must be 1..' + MAX_WIDTH + ')');
    }
    return range;
  }

  private parseIntConst(): number {
    return this.parseConstAdditive();
  }

  private parseConstAdditive(): number {
    let left: number = this.parseConstMultiplicative();
    while (this.peek().isSym('+') || this.peek().isSym('-')) {
      const op: string = this.next().text;
      const right: number = this.parseConstMultiplicative();
      left = op === '+' ? left + right : left - right;
    }
    return left;
  }

  private parseConstMultiplicative(): number {
    let left: number = this.parseConstShift();
    while (this.peek().isSym('*') || this.peek().isSym('/') || this.peek().isSym('%')) {
      const t: Token = this.next();
      const right: number = this.parseConstShift();
      if ((t.text === '/' || t.text === '%') && right === 0) {
        throw new ParseError(t.line, t.column, 'division by zero in constant expression');
      }
      if (t.text === '*') {
        left = left * right;
      } else if (t.text === '/') {
        left = Math.trunc(left / right);
      } else {
        left = left - Math.trunc(left / right) * right;
      }
    }
    return left;
  }

  private parseConstShift(): number {
    let left: number = this.parseConstUnary();
    while (this.peek().isSym('<<') || this.peek().isSym('>>')) {
      const op: string = this.next().text;
      const right: number = this.parseConstUnary();
      left = op === '<<' ? left * Math.pow(2, right) : Math.floor(left / Math.pow(2, right));
    }
    return left;
  }

  private parseConstUnary(): number {
    if (this.matchSym('-')) {
      return -this.parseConstUnary();
    }
    if (this.matchSym('+')) {
      return this.parseConstUnary();
    }
    if (this.matchSym('(')) {
      const v: number = this.parseIntConst();
      this.expectSym(')');
      return v;
    }
    const t: Token = this.peek();
    if (t.kind === TokKind.NUMBER) {
      this.next();
      const data: LiteralData = parseLiteralData(t);
      if (data.hasUnknown) {
        throw new ParseError(t.line, t.column,
          'constant expression cannot contain x/z literal: ' + t.text);
      }
      return data.intValue;
    }
    if (t.kind === TokKind.IDENT) {
      this.next();
      const found: number | undefined = this.currentParams.get(t.text);
      if (found === undefined) {
        throw new ParseError(t.line, t.column, 'unknown parameter: ' + t.text);
      }
      return found;
    }
    this.fail('expected constant expression but found \'' + Parser.describe(t) + '\'');
    return 0;
  }

  private parseBodyItem(mod: VerilogModule): void {
    const t: Token = this.peek();
    if (this.isWord('parameter') || this.isWord('localparam')) {
      this.parseParamDecl(mod);
      return;
    }
    if (this.isWord('input') || this.isWord('output') || this.isWord('inout')) {
      this.parsePortDecl(mod);
      return;
    }
    if (this.isWord('wire') || this.isWord('reg')) {
      this.parseNetDecl(mod);
      return;
    }
    if (this.isWord('assign')) {
      this.parseAssign(mod);
      return;
    }
    if (this.isWord('always')) {
      this.parseAlways(mod);
      return;
    }
    if (this.isWord('initial') || this.isWord('function') || this.isWord('task')
      || this.isWord('generate') || this.isWord('defparam') || this.isWord('specify')
      || this.isWord('always_ff') || this.isWord('always_comb')
      || this.isWord('always_latch') || this.isWord('event')) {
      throw new ParseError(t.line, t.column, 'unsupported construct: \'' + t.text + '\'');
    }
    if (this.isWord('real') || this.isWord('realtime') || this.isWord('time')
      || this.isWord('integer') || this.isWord('genvar')) {
      throw new ParseError(t.line, t.column, 'unsupported declaration: \'' + t.text + '\'');
    }
    if (this.isWord('case') || this.isWord('casez') || this.isWord('casex')
      || this.isWord('for') || this.isWord('while') || this.isWord('repeat')) {
      throw new ParseError(t.line, t.column, 'unsupported construct: \'' + t.text + '\'');
    }
    if (t.kind === TokKind.IDENT) {
      if (t.text.length > 0 && t.text.charAt(0) === '$') {
        throw new ParseError(t.line, t.column, 'unsupported system task: ' + t.text);
      }
      this.parseInstance(mod);
      return;
    }
    throw new ParseError(t.line, t.column,
      'unexpected token in module body: \'' + Parser.describe(t) + '\'');
  }

  private parseParamDecl(mod: VerilogModule): void {
    const start: Token = this.next();
    const local: boolean = start.text === 'localparam';
    if (this.isWord('integer')) {
      this.next();
    }
    if (this.isWord('signed')) {
      this.next();
    }
    if (this.peek().isSym('[')) {
      this.fail('vector parameter declarations are not supported');
    }
    while (true) {
      const t: Token = this.peek();
      const pname: string = this.expectIdent();
      this.expectSym('=');
      const value: number = this.parseIntConst();
      mod.params.push(new ParamDecl(pname, value, local, t.line));
      mod.paramValues.set(pname, value);
      if (!this.matchSym(',')) {
        break;
      }
    }
    this.expectSym(';');
  }

  private parsePortDecl(mod: VerilogModule): void {
    const dirTok: Token = this.next();
    const dir: Direction = dirTok.text === 'input' ? Direction.IN
      : (dirTok.text === 'output' ? Direction.OUT : Direction.INOUT);
    let isReg: boolean = false;
    if (this.matchWord('reg')) {
      isReg = true;
    } else {
      this.matchWord('wire');
    }
    if (this.matchWord('signed')) {
      // accepted, treated as unsigned
    }
    let range: Range = new Range(0, 0);
    if (this.peek().isSym('[')) {
      range = this.parseRange();
    }
    while (true) {
      const t: Token = this.peek();
      const name: string = this.expectIdent();
      const existing: Port | null = mod.port(name);
      if (existing === null) {
        throw new ParseError(t.line, t.column,
          'port declaration \'' + name + '\' is not in the module port list');
      }
      existing.direction = dir;
      existing.range = range;
      existing.isReg = isReg;
      existing.declared = true;
      if (!this.matchSym(',')) {
        break;
      }
    }
    this.expectSym(';');
  }

  private parseNetDecl(mod: VerilogModule): void {
    const kw: Token = this.next();
    const kind: SignalKind = kw.text === 'reg' ? SignalKind.REG : SignalKind.WIRE;
    if (this.matchWord('signed')) {
      // accepted, treated as unsigned
    }
    let range: Range = new Range(0, 0);
    if (this.peek().isSym('[')) {
      range = this.parseRange();
    }
    while (true) {
      const t: Token = this.peek();
      const name: string = this.expectIdent();
      let init: Expr | null = null;
      if (this.matchSym('=')) {
        init = this.parseExpr();
      }
      const existingPort: Port | null = mod.port(name);
      if (existingPort !== null) {
        if (kind === SignalKind.REG) {
          existingPort.isReg = true;
        }
      } else {
        mod.signals.push(new SignalDecl(name, kind, range, init, t.line));
        if (kind === SignalKind.WIRE && init !== null) {
          const target: Target = new Target(name, TargetKind.WHOLE, t.line);
          mod.assigns.push(new ContAssign(target, init, t.line));
        }
      }
      if (!this.matchSym(',')) {
        break;
      }
    }
    this.expectSym(';');
  }

  private parseAssign(mod: VerilogModule): void {
    const start: Token = this.next();
    while (true) {
      const t: Token = this.peek();
      const target: Target = this.parseTarget();
      this.expectSym('=');
      const value: Expr = this.parseExpr();
      mod.assigns.push(new ContAssign(target, value, t.line));
      if (!this.matchSym(',')) {
        break;
      }
    }
    this.expectSym(';');
    if (start.line < 0) {
      return;
    }
  }

  private parseTarget(): Target {
    const t: Token = this.peek();
    if (t.kind !== TokKind.IDENT) {
      this.fail('expected assignment target but found \'' + Parser.describe(t) + '\'');
    }
    const name: string = this.next().text;
    const target: Target = new Target(name, TargetKind.WHOLE, t.line);
    if (this.matchSym('[')) {
      const first: number = this.parseIntConst();
      if (this.matchSym(':')) {
        const second: number = this.parseIntConst();
        target.kind = TargetKind.SLICE;
        target.msb = first;
        target.lsb = second;
      } else {
        target.kind = TargetKind.BIT;
        target.index = first;
      }
      this.expectSym(']');
    }
    return target;
  }

  private parseAlways(mod: VerilogModule): void {
    const start: Token = this.next();
    this.expectSym('@');
    let star: boolean = false;
    const items: SensItem[] = [];
    if (this.matchSym('*')) {
      star = true;
    } else {
      this.expectSym('(');
      if (this.matchSym('*')) {
        star = true;
      } else {
        while (true) {
          let edge: string = '';
          if (this.isWord('posedge') || this.isWord('negedge')) {
            edge = this.next().text;
          } else if (this.isWord('edge')) {
            throw new ParseError(this.peek().line, this.peek().column,
              'unsupported edge keyword in sensitivity list');
          }
          const name: string = this.expectIdent();
          items.push(new SensItem(edge, name));
          if (this.isWord('or') || this.peek().isSym(',')) {
            this.next();
            continue;
          }
          break;
        }
      }
      this.expectSym(')');
    }
    let kind: AlwaysKind = AlwaysKind.COMB;
    let clock: string = '';
    let edgeOut: string = '';
    if (!star) {
      if (items.length === 1 && items[0].edge !== '') {
        kind = AlwaysKind.CLOCKED;
        clock = items[0].name;
        edgeOut = items[0].edge;
      } else {
        let allLevel: boolean = items.length > 0;
        for (let i: number = 0; i < items.length; i++) {
          if (items[i].edge !== '') {
            allLevel = false;
          }
        }
        if (!allLevel) {
          throw new ParseError(start.line, start.column,
            'unsupported always sensitivity list: only a single posedge/negedge clock '
            + 'or @(*) is supported');
        }
      }
    }
    const body: SeqStmt = this.parseSeqStmt();
    mod.alwaysBlocks.push(new AlwaysBlock(kind, clock, edgeOut, body, start.line));
  }

  private parseSeqStmt(): SeqStmt {
    const t: Token = this.peek();
    if (this.isWord('begin')) {
      this.next();
      if (this.matchSym(':')) {
        this.expectIdent();
      }
      const stmt: SeqStmt = new SeqStmt();
      stmt.kind = SeqKind.BLOCK;
      stmt.line = t.line;
      while (this.peek().kind !== TokKind.EOF && !this.isWord('end')) {
        if (this.isWord('endmodule')) {
          throw new ParseError(t.line, t.column, 'unterminated begin block in always');
        }
        stmt.body.push(this.parseSeqStmt());
      }
      if (!this.matchWord('end')) {
        throw new ParseError(t.line, t.column, 'unterminated begin block in always');
      }
      if (this.matchSym(':')) {
        this.expectIdent();
      }
      return stmt;
    }
    if (this.isWord('if')) {
      this.next();
      this.expectSym('(');
      const cond: Expr = this.parseExpr();
      this.expectSym(')');
      const thenBody: SeqStmt = this.parseSeqStmt();
      let elseBody: SeqStmt | null = null;
      if (this.matchWord('else')) {
        elseBody = this.parseSeqStmt();
      }
      const stmt: SeqStmt = new SeqStmt();
      stmt.kind = SeqKind.IF;
      stmt.line = t.line;
      stmt.condition = cond;
      stmt.thenBody = thenBody;
      stmt.elseBody = elseBody;
      return stmt;
    }
    if (this.isWord('case') || this.isWord('casez') || this.isWord('casex')
      || this.isWord('for') || this.isWord('while') || this.isWord('repeat')
      || this.isWord('forever') || this.isWord('fork')) {
      throw new ParseError(t.line, t.column,
        'unsupported sequential statement: \'' + t.text + '\'');
    }
    if (this.peek().isSym('#')) {
      throw new ParseError(t.line, t.column, 'unsupported delay control in always block');
    }
    if (t.kind === TokKind.IDENT && t.text.length > 0 && t.text.charAt(0) === '$') {
      throw new ParseError(t.line, t.column, 'unsupported system task: ' + t.text);
    }
    if (t.kind !== TokKind.IDENT) {
      throw new ParseError(t.line, t.column,
        'expected sequential statement but found \'' + Parser.describe(t) + '\'');
    }
    const target: Target = this.parseTarget();
    let nonBlocking: boolean = false;
    if (this.matchSym('<=')) {
      nonBlocking = true;
    } else if (this.matchSym('=')) {
      nonBlocking = false;
    } else {
      this.fail('expected \'=\' or \'<=\' in procedural assignment but found \''
        + Parser.describe(this.peek()) + '\'');
    }
    const value: Expr = this.parseExpr();
    this.expectSym(';');
    const stmt: SeqStmt = new SeqStmt();
    stmt.kind = SeqKind.ASSIGN;
    stmt.line = t.line;
    stmt.target = target;
    stmt.value = value;
    stmt.nonBlocking = nonBlocking;
    return stmt;
  }

  private parseInstance(mod: VerilogModule): void {
    const t: Token = this.peek();
    const moduleName: string = this.expectIdent();
    if (this.peek().isSym('#')) {
      throw new ParseError(this.peek().line, this.peek().column,
        'parameter override on module instance is not supported');
    }
    const instName: string = this.expectIdent();
    this.expectSym('(');
    const connections: PortConnection[] = [];
    if (!this.peek().isSym(')')) {
      while (true) {
        const ct: Token = this.peek();
        if (this.matchSym('.')) {
          const formal: string = this.expectIdent();
          this.expectSym('(');
          if (this.peek().isSym(')')) {
            throw new ParseError(ct.line, ct.column,
              'empty port connection .' + formal + '() is not supported');
          }
          const actual: Expr = this.parseExpr();
          this.expectSym(')');
          connections.push(new PortConnection(formal, actual, ct.line));
        } else {
          const actual: Expr = this.parseExpr();
          connections.push(new PortConnection(null, actual, ct.line));
        }
        if (!this.matchSym(',')) {
          break;
        }
      }
    }
    this.expectSym(')');
    this.expectSym(';');
    mod.instances.push(new Instance(moduleName, instName, connections, t.line));
  }

  private parseExpr(): Expr {
    return this.parseConditional();
  }

  private parseConditional(): Expr {
    const cond: Expr = this.parseLogicalOr();
    if (this.matchSym('?')) {
      const yes: Expr = this.parseConditional();
      this.expectSym(':');
      const no: Expr = this.parseConditional();
      return Expr.conditional(cond, yes, no, cond.line, cond.column);
    }
    return cond;
  }

  private parseLogicalOr(): Expr {
    let left: Expr = this.parseLogicalAnd();
    while (this.matchSym('||')) {
      const t: Token = this.peekAhead(-1);
      const right: Expr = this.parseLogicalAnd();
      left = Expr.binary('||', left, right, t.line, t.column);
    }
    return left;
  }

  private parseLogicalAnd(): Expr {
    let left: Expr = this.parseBitOr();
    while (this.matchSym('&&')) {
      const t: Token = this.peekAhead(-1);
      const right: Expr = this.parseBitOr();
      left = Expr.binary('&&', left, right, t.line, t.column);
    }
    return left;
  }

  private parseBitOr(): Expr {
    let left: Expr = this.parseBitXor();
    while (this.matchSym('|')) {
      const t: Token = this.peekAhead(-1);
      const right: Expr = this.parseBitXor();
      left = Expr.binary('|', left, right, t.line, t.column);
    }
    return left;
  }

  private parseBitXor(): Expr {
    let left: Expr = this.parseBitAnd();
    while (this.peek().isSym('^') || this.peek().isSym('~^') || this.peek().isSym('^~')) {
      const t: Token = this.next();
      const right: Expr = this.parseBitAnd();
      const norm: string = t.text === '^' ? '^' : '~^';
      left = Expr.binary(norm, left, right, t.line, t.column);
    }
    return left;
  }

  private parseBitAnd(): Expr {
    let left: Expr = this.parseEquality();
    while (this.matchSym('&')) {
      const t: Token = this.peekAhead(-1);
      const right: Expr = this.parseEquality();
      left = Expr.binary('&', left, right, t.line, t.column);
    }
    return left;
  }

  private parseEquality(): Expr {
    let left: Expr = this.parseRelational();
    while (this.peek().isSym('==') || this.peek().isSym('!=')) {
      const t: Token = this.next();
      const right: Expr = this.parseRelational();
      left = Expr.binary(t.text, left, right, t.line, t.column);
    }
    return left;
  }

  private parseRelational(): Expr {
    const left: Expr = this.parseAdditive();
    if (this.peek().isSym('<') || this.peek().isSym('<=') || this.peek().isSym('>')
      || this.peek().isSym('>=')) {
      const t: Token = this.next();
      const right: Expr = this.parseAdditive();
      return Expr.binary(t.text, left, right, t.line, t.column);
    }
    return left;
  }

  private parseAdditive(): Expr {
    let left: Expr = this.parseUnary();
    while (this.peek().isSym('+') || this.peek().isSym('-') || this.peek().isSym('*')
      || this.peek().isSym('/') || this.peek().isSym('%')
      || this.peek().isSym('<<') || this.peek().isSym('>>')) {
      const t: Token = this.peek();
      this.fail('unsupported arithmetic operator \'' + t.text
        + '\' in expression (only constant parameters support arithmetic)');
    }
    return left;
  }

  private parseUnary(): Expr {
    const t: Token = this.peek();
    if (this.matchSym('!') || this.matchSym('~')) {
      const op: string = t.text;
      const operand: Expr = this.parseUnary();
      return Expr.unary(op, operand, t.line, t.column);
    }
    if (this.peek().isSym('+') || this.peek().isSym('-')) {
      this.fail('unsupported unary operator \'' + this.peek().text + '\'');
    }
    return this.parsePrimary();
  }

  private parsePrimary(): Expr {
    const t: Token = this.peek();
    if (t.kind === TokKind.NUMBER) {
      this.next();
      const data: LiteralData = parseLiteralData(t);
      return Expr.literal(data, t.line, t.column);
    }
    if (this.matchSym('(')) {
      const inner: Expr = this.parseExpr();
      this.expectSym(')');
      return inner;
    }
    if (this.matchSym('{')) {
      if (this.peek().kind === TokKind.NUMBER && this.peekAhead(1).isSym('{')) {
        const nt: Token = this.next();
        const data: LiteralData = parseLiteralData(nt);
        if (data.hasUnknown) {
          throw new ParseError(nt.line, nt.column, 'replication count must be a constant');
        }
        const count: number = data.intValue;
        if (count < 1) {
          throw new ParseError(nt.line, nt.column, 'replication count must be >= 1');
        }
        this.expectSym('{');
        const inner: Expr = this.parseExpr();
        this.expectSym('}');
        this.expectSym('}');
        return Expr.replicate(count, inner, t.line, t.column);
      }
      const items: Expr[] = [];
      if (this.peek().isSym('}')) {
        this.fail('empty concatenation is not supported');
      }
      while (true) {
        items.push(this.parseExpr());
        if (!this.matchSym(',')) {
          break;
        }
      }
      this.expectSym('}');
      return Expr.concat(items, t.line, t.column);
    }
    if (t.kind === TokKind.IDENT) {
      this.next();
      if (this.matchSym('[')) {
        const first: number = this.parseIntConst();
        if (this.matchSym(':')) {
          const second: number = this.parseIntConst();
          this.expectSym(']');
          return Expr.sliceSelect(t.text, first, second, t.line, t.column);
        }
        this.expectSym(']');
        return Expr.bitSelect(t.text, first, t.line, t.column);
      }
      return Expr.ident(t.text, t.line, t.column);
    }
    throw new ParseError(t.line, t.column,
      'unexpected token in expression: \'' + Parser.describe(t) + '\'');
  }
}

export function parseVerilog(source: string): VerilogParseResult {
  const parser: Parser = new Parser(source);
  return parser.parseDesign();
}

export function parseVerilogSources(sources: string[]): VerilogParseResult {
  const modules: VerilogModule[] = [];
  const diagnostics: Diagnostic[] = [];
  for (let i: number = 0; i < sources.length; i++) {
    const parser: Parser = new Parser(sources[i]);
    const result: VerilogParseResult = parser.parseDesign();
    for (let k: number = 0; k < result.model.modules.length; k++) {
      modules.push(result.model.modules[k]);
    }
    for (let k: number = 0; k < result.diagnostics.length; k++) {
      diagnostics.push(result.diagnostics[k]);
    }
  }
  return new VerilogParseResult(new VerilogModel(modules), diagnostics);
}

/* -------------------------------------------------------------------------- */
/* Canonical printer                                                          */
/* -------------------------------------------------------------------------- */

class VerilogPrinter {
  static prettyPrint(model: VerilogModel): string {
    let out: string = '';
    for (let i: number = 0; i < model.modules.length; i++) {
      if (i > 0) {
        out += '\n';
      }
      out += VerilogPrinter.moduleText(model.modules[i]);
    }
    return out;
  }

  private static moduleText(mod: VerilogModule): string {
    let out: string = 'module ' + mod.name;
    if (mod.ports.length === 0) {
      out += ';\n';
    } else {
      out += ' (\n';
      for (let i: number = 0; i < mod.ports.length; i++) {
        const p: Port = mod.ports[i];
        out += '  ' + VerilogPrinter.portText(mod, p);
        out += i + 1 < mod.ports.length ? ',\n' : '\n';
      }
      out += ');\n';
    }
    for (let i: number = 0; i < mod.params.length; i++) {
      const p: ParamDecl = mod.params[i];
      out += '  ' + (p.local ? 'localparam ' : 'parameter ') + p.name + ' = '
        + String(p.value) + ';\n';
    }
    for (let i: number = 0; i < mod.signals.length; i++) {
      const s: SignalDecl = mod.signals[i];
      out += '  ' + s.kind + ' ';
      if (s.range.width > 1) {
        out += s.range.text() + ' ';
      }
      out += s.name;
      if (s.init !== null) {
        out += ' = ' + VerilogPrinter.exprText(s.init);
      }
      out += ';\n';
    }
    if (mod.params.length > 0 || mod.signals.length > 0) {
      out += '\n';
    }
    for (let i: number = 0; i < mod.assigns.length; i++) {
      const a: ContAssign = mod.assigns[i];
      out += '  assign ' + VerilogPrinter.targetText(a.target) + ' = '
        + VerilogPrinter.exprText(a.value) + ';\n';
    }
    for (let i: number = 0; i < mod.instances.length; i++) {
      out += VerilogPrinter.instanceText(mod.instances[i]);
    }
    for (let i: number = 0; i < mod.alwaysBlocks.length; i++) {
      out += VerilogPrinter.alwaysText(mod.alwaysBlocks[i]);
    }
    out += 'endmodule\n';
    return out;
  }

  private static portText(mod: VerilogModule, p: Port): string {
    let text: string = p.direction === Direction.IN ? 'input '
      : (p.direction === Direction.OUT ? 'output ' : 'inout ');
    const isReg: boolean = p.isReg && p.direction === Direction.OUT
      || mod.isAssignedInAlways(p.name) && p.direction === Direction.OUT;
    if (isReg) {
      text += 'reg ';
    }
    if (p.range.width > 1) {
      text += p.range.text() + ' ';
    }
    return text + p.name;
  }

  private static targetText(t: Target): string {
    if (t.kind === TargetKind.WHOLE) {
      return t.name;
    }
    if (t.kind === TargetKind.BIT) {
      return t.name + '[' + t.index + ']';
    }
    return t.name + '[' + t.msb + ':' + t.lsb + ']';
  }

  static exprText(e: Expr): string {
    if (e.kind === ExprKind.LITERAL) {
      return e.width + "'b" + e.bits;
    }
    if (e.kind === ExprKind.IDENT) {
      return e.name;
    }
    if (e.kind === ExprKind.BIT_SELECT) {
      return e.name + '[' + e.index + ']';
    }
    if (e.kind === ExprKind.SLICE) {
      return e.name + '[' + e.sliceMsb + ':' + e.sliceLsb + ']';
    }
    if (e.kind === ExprKind.CONCAT) {
      let text: string = '{';
      for (let i: number = 0; i < e.items.length; i++) {
        if (i > 0) {
          text += ', ';
        }
        text += VerilogPrinter.exprText(e.items[i]);
      }
      return text + '}';
    }
    if (e.kind === ExprKind.REPLICATE) {
      const inner: Expr = VerilogPrinter.requireExpr(e.left);
      return '{' + String(e.repCount) + '{' + VerilogPrinter.exprText(inner) + '}}';
    }
    if (e.kind === ExprKind.UNARY) {
      const operand: Expr = VerilogPrinter.requireExpr(e.left);
      let inner: string = VerilogPrinter.exprText(operand);
      if (operand.kind === ExprKind.BINARY || operand.kind === ExprKind.CONDITIONAL) {
        inner = '(' + inner + ')';
      }
      return e.op + inner;
    }
    if (e.kind === ExprKind.BINARY) {
      const left: Expr = VerilogPrinter.requireExpr(e.left);
      const right: Expr = VerilogPrinter.requireExpr(e.right);
      let l: string = VerilogPrinter.exprText(left);
      let r: string = VerilogPrinter.exprText(right);
      if (left.kind === ExprKind.BINARY || left.kind === ExprKind.CONDITIONAL) {
        l = '(' + l + ')';
      }
      if (right.kind === ExprKind.BINARY || right.kind === ExprKind.CONDITIONAL) {
        r = '(' + r + ')';
      }
      return l + ' ' + e.op + ' ' + r;
    }
    if (e.kind === ExprKind.CONDITIONAL) {
      const cond: Expr = VerilogPrinter.requireExpr(e.left);
      const yes: Expr = VerilogPrinter.requireExpr(e.right);
      const no: Expr = VerilogPrinter.requireExpr(e.third);
      let c: string = VerilogPrinter.exprText(cond);
      let y: string = VerilogPrinter.exprText(yes);
      let n: string = VerilogPrinter.exprText(no);
      if (cond.kind === ExprKind.CONDITIONAL) {
        c = '(' + c + ')';
      }
      if (yes.kind === ExprKind.CONDITIONAL) {
        y = '(' + y + ')';
      }
      if (no.kind === ExprKind.CONDITIONAL) {
        n = '(' + n + ')';
      }
      return c + ' ? ' + y + ' : ' + n;
    }
    return '';
  }

  private static requireExpr(e: Expr | null): Expr {
    if (e === null) {
      return new Expr();
    }
    return e;
  }

  private static instanceText(inst: Instance): string {
    let text: string = '  ' + inst.moduleName + ' ' + inst.instanceName + ' (';
    for (let i: number = 0; i < inst.connections.length; i++) {
      if (i > 0) {
        text += ', ';
      }
      const c: PortConnection = inst.connections[i];
      if (c.formal !== null) {
        text += '.' + c.formal + '(' + VerilogPrinter.exprText(c.actual) + ')';
      } else {
        text += VerilogPrinter.exprText(c.actual);
      }
    }
    return text + ');\n';
  }

  private static alwaysText(block: AlwaysBlock): string {
    let head: string;
    if (block.kind === AlwaysKind.CLOCKED) {
      head = '  always @(' + block.edge + ' ' + block.clock + ') begin\n';
    } else {
      head = '  always @(*) begin\n';
    }
    return head + VerilogPrinter.seqText(block.body, '    ') + '  end\n';
  }

  private static seqText(stmt: SeqStmt, indent: string): string {
    if (stmt.kind === SeqKind.BLOCK) {
      let text: string = '';
      for (let i: number = 0; i < stmt.body.length; i++) {
        text += VerilogPrinter.seqText(stmt.body[i], indent);
      }
      return text;
    }
    if (stmt.kind === SeqKind.IF) {
      const cond: Expr = VerilogPrinter.requireExpr(stmt.condition);
      let text: string = indent + 'if (' + VerilogPrinter.exprText(cond) + ') begin\n';
      if (stmt.thenBody !== null) {
        text += VerilogPrinter.seqText(stmt.thenBody, indent + '  ');
      }
      text += indent + 'end';
      if (stmt.elseBody !== null) {
        text += ' else begin\n' + VerilogPrinter.seqText(stmt.elseBody, indent + '  ')
          + indent + 'end';
      }
      return text + '\n';
    }
    if (stmt.kind === SeqKind.ASSIGN) {
      const target: Target = stmt.target === null ? new Target() : stmt.target;
      const value: Expr = VerilogPrinter.requireExpr(stmt.value);
      const op: string = stmt.nonBlocking ? ' <= ' : ' = ';
      return indent + VerilogPrinter.targetText(target) + op
        + VerilogPrinter.exprText(value) + ';\n';
    }
    return '';
  }
}

/* -------------------------------------------------------------------------- */
/* Validator                                                                  */
/* -------------------------------------------------------------------------- */

class ScopeInfo {
  width: number;
  range: Range | null;
  isParam: boolean;
  isInput: boolean;
  isReg: boolean;

  constructor(width: number, range: Range | null, isParam: boolean, isInput: boolean,
    isReg: boolean) {
    this.width = width;
    this.range = range;
    this.isParam = isParam;
    this.isInput = isInput;
    this.isReg = isReg;
  }
}

class VerilogValidator {
  private out: Diagnostic[] = [];

  static validate(model: VerilogModel | null): Diagnostic[] {
    const v: VerilogValidator = new VerilogValidator();
    if (model === null) {
      v.add(0, true, 'model is null');
      return v.out;
    }
    const names: Set<string> = new Set<string>();
    for (let i: number = 0; i < model.modules.length; i++) {
      const mod: VerilogModule = model.modules[i];
      if (names.has(mod.name)) {
        v.add(mod.line, true, 'duplicate module declaration: ' + mod.name);
      }
      names.add(mod.name);
    }
    for (let i: number = 0; i < model.modules.length; i++) {
      v.validateModule(model, model.modules[i]);
    }
    return v.out;
  }

  private add(line: number, error: boolean, message: string): void {
    this.out.push(new Diagnostic(line, 1, error, message));
  }

  private validateModule(model: VerilogModel, mod: VerilogModule): void {
    const scope: Map<string, ScopeInfo> = new Map<string, ScopeInfo>();
    const portNames: Set<string> = new Set<string>();
    for (let i: number = 0; i < mod.ports.length; i++) {
      const p: Port = mod.ports[i];
      if (portNames.has(p.name)) {
        this.add(p.line, true, 'duplicate port \'' + p.name + '\' in module ' + mod.name);
      }
      portNames.add(p.name);
      if (!p.declared) {
        this.add(p.line, true, 'port \'' + p.name + '\' in module ' + mod.name
          + ' has no direction declaration');
      }
      if (p.range.width < 1 || p.range.width > MAX_WIDTH) {
        this.add(p.line, true, 'port \'' + p.name + '\' width out of range');
      }
      scope.set(p.name, new ScopeInfo(p.range.width, p.range, false,
        p.direction === Direction.IN, p.isReg));
    }
    for (let i: number = 0; i < mod.params.length; i++) {
      const p: ParamDecl = mod.params[i];
      if (scope.has(p.name)) {
        this.add(p.line, true, 'duplicate declaration: ' + p.name);
      }
      scope.set(p.name, new ScopeInfo(32, null, true, false, false));
    }
    for (let i: number = 0; i < mod.signals.length; i++) {
      const s: SignalDecl = mod.signals[i];
      if (scope.has(s.name)) {
        this.add(s.line, true, 'duplicate declaration: ' + s.name);
      }
      if (s.range.width < 1 || s.range.width > MAX_WIDTH) {
        this.add(s.line, true, 'signal \'' + s.name + '\' width out of range');
      }
      scope.set(s.name, new ScopeInfo(s.range.width, s.range, false, false,
        s.kind === SignalKind.REG));
      if (s.init !== null) {
        this.checkExpr(s.init, scope);
      }
    }
    for (let i: number = 0; i < mod.assigns.length; i++) {
      const a: ContAssign = mod.assigns[i];
      this.checkTarget(a.target, scope, a.line);
      const info: ScopeInfo | undefined = scope.get(a.target.name);
      if (info !== undefined && info.isReg) {
        this.add(a.line, true, 'continuous assignment to reg \'' + a.target.name
          + '\' (use wire or an always block)');
      }
      this.checkExpr(a.value, scope);
    }
    for (let i: number = 0; i < mod.alwaysBlocks.length; i++) {
      const block: AlwaysBlock = mod.alwaysBlocks[i];
      if (block.kind === AlwaysKind.CLOCKED) {
        const cinfo: ScopeInfo | undefined = scope.get(block.clock);
        if (cinfo === undefined) {
          this.add(block.line, true, 'clock signal \'' + block.clock + '\' is not declared');
        } else if (cinfo.isParam) {
          this.add(block.line, true, 'clock signal \'' + block.clock + '\' cannot be a parameter');
        }
      }
      this.checkSeq(block.body, scope);
    }
    for (let i: number = 0; i < mod.instances.length; i++) {
      this.validateInstance(model, mod, mod.instances[i], scope);
    }
  }

  private validateInstance(model: VerilogModel, mod: VerilogModule, inst: Instance,
    scope: Map<string, ScopeInfo>): void {
    const child: VerilogModule | null = model.module(inst.moduleName);
    if (child === null) {
      this.add(inst.line, true, 'unknown module: ' + inst.moduleName);
      return;
    }
    if (child.hasClockedAlways()) {
      this.add(inst.line, false, 'instantiated module ' + inst.moduleName
        + ' contains sequential logic; simulation of sequential instances is not supported');
    }
    const mapped: Set<string> = new Set<string>();
    let positional: number = 0;
    for (let i: number = 0; i < inst.connections.length; i++) {
      const c: PortConnection = inst.connections[i];
      let formal: Port | null = null;
      if (c.formal !== null) {
        formal = child.port(c.formal);
        if (formal === null) {
          this.add(c.line, true, 'module ' + inst.moduleName + ' has no port \''
            + c.formal + '\'');
          continue;
        }
      } else {
        if (positional >= child.ports.length) {
          this.add(c.line, true, 'too many positional port connections for '
            + inst.moduleName);
          continue;
        }
        formal = child.ports[positional];
        positional++;
      }
      if (mapped.has(formal.name)) {
        this.add(c.line, true, 'port \'' + formal.name + '\' connected more than once');
      }
      mapped.add(formal.name);
      this.checkExpr(c.actual, scope);
      if (formal.direction !== Direction.IN) {
        const target: Target | null = VerilogValidator.exprToTarget(c.actual);
        if (target === null) {
          this.add(c.line, true, 'actual for output port \'' + formal.name
            + '\' must be a signal name, bit or slice');
        } else {
          this.checkTarget(target, scope, c.line);
        }
      }
    }
    for (let i: number = 0; i < child.ports.length; i++) {
      if (!mapped.has(child.ports[i].name)) {
        this.add(inst.line, false, 'port \'' + child.ports[i].name + '\' of '
          + inst.moduleName + ' is not connected');
      }
    }
    if (mod.name === '') {
      return;
    }
  }

  static exprToTarget(e: Expr): Target | null {
    const t: Target = new Target();
    t.line = e.line;
    if (e.kind === ExprKind.IDENT) {
      t.name = e.name;
      t.kind = TargetKind.WHOLE;
      return t;
    }
    if (e.kind === ExprKind.BIT_SELECT) {
      t.name = e.name;
      t.kind = TargetKind.BIT;
      t.index = e.index;
      return t;
    }
    if (e.kind === ExprKind.SLICE) {
      t.name = e.name;
      t.kind = TargetKind.SLICE;
      t.msb = e.sliceMsb;
      t.lsb = e.sliceLsb;
      return t;
    }
    return null;
  }

  private checkSeq(stmt: SeqStmt, scope: Map<string, ScopeInfo>): void {
    if (stmt.kind === SeqKind.BLOCK) {
      for (let i: number = 0; i < stmt.body.length; i++) {
        this.checkSeq(stmt.body[i], scope);
      }
      return;
    }
    if (stmt.kind === SeqKind.IF) {
      if (stmt.condition !== null) {
        this.checkExpr(stmt.condition, scope);
      }
      if (stmt.thenBody !== null) {
        this.checkSeq(stmt.thenBody, scope);
      }
      if (stmt.elseBody !== null) {
        this.checkSeq(stmt.elseBody, scope);
      }
      return;
    }
    if (stmt.kind === SeqKind.ASSIGN) {
      if (stmt.target === null) {
        this.add(stmt.line, true, 'missing assignment target');
      } else {
        this.checkTarget(stmt.target, scope, stmt.line);
      }
      if (stmt.value !== null) {
        this.checkExpr(stmt.value, scope);
      }
    }
  }

  private checkTarget(t: Target, scope: Map<string, ScopeInfo>, line: number): void {
    const info: ScopeInfo | undefined = scope.get(t.name);
    if (info === undefined) {
      this.add(t.line > 0 ? t.line : line, true, 'undeclared target: ' + t.name);
      return;
    }
    if (info.isParam) {
      this.add(t.line > 0 ? t.line : line, true, 'cannot assign to parameter: ' + t.name);
      return;
    }
    if (info.isInput) {
      this.add(t.line > 0 ? t.line : line, true, 'cannot assign to input port: ' + t.name);
    }
    if (t.kind === TargetKind.BIT) {
      if (info.range === null || info.range.indexToBit(t.index) < 0) {
        this.add(t.line > 0 ? t.line : line, true,
          'bit index ' + t.index + ' out of range for ' + t.name);
      }
    }
    if (t.kind === TargetKind.SLICE) {
      const w: number = t.sliceWidth();
      if (info.range === null || w < 1 || w > MAX_WIDTH
        || info.range.indexToBit(t.msb) < 0 || info.range.indexToBit(t.lsb) < 0) {
        this.add(t.line > 0 ? t.line : line, true, 'slice out of range for ' + t.name);
      }
    }
  }

  private checkExpr(e: Expr, scope: Map<string, ScopeInfo>): void {
    if (e.kind === ExprKind.LITERAL) {
      return;
    }
    if (e.kind === ExprKind.IDENT) {
      if (!scope.has(e.name)) {
        this.add(e.line, true, 'undeclared identifier: ' + e.name);
      }
      return;
    }
    if (e.kind === ExprKind.BIT_SELECT) {
      const info: ScopeInfo | undefined = scope.get(e.name);
      if (info === undefined) {
        this.add(e.line, true, 'undeclared identifier: ' + e.name);
        return;
      }
      if (info.isParam) {
        this.add(e.line, true, 'cannot bit-select parameter: ' + e.name);
        return;
      }
      if (info.range === null || info.range.indexToBit(e.index) < 0) {
        this.add(e.line, true, 'bit index ' + e.index + ' out of range for ' + e.name);
      }
      return;
    }
    if (e.kind === ExprKind.SLICE) {
      const info: ScopeInfo | undefined = scope.get(e.name);
      if (info === undefined) {
        this.add(e.line, true, 'undeclared identifier: ' + e.name);
        return;
      }
      if (info.isParam) {
        this.add(e.line, true, 'cannot slice parameter: ' + e.name);
        return;
      }
      const w: number = Math.abs(e.sliceMsb - e.sliceLsb) + 1;
      if (info.range === null || w < 1 || w > MAX_WIDTH
        || info.range.indexToBit(e.sliceMsb) < 0 || info.range.indexToBit(e.sliceLsb) < 0) {
        this.add(e.line, true, 'slice out of range for ' + e.name);
      }
      return;
    }
    if (e.kind === ExprKind.CONCAT) {
      let total: number = 0;
      let known: boolean = true;
      for (let i: number = 0; i < e.items.length; i++) {
        this.checkExpr(e.items[i], scope);
        const w: number = this.widthOf(e.items[i], scope);
        if (w < 0) {
          known = false;
        } else {
          total += w;
        }
      }
      if (known && total > MAX_WIDTH) {
        this.add(e.line, true, 'concatenation wider than ' + MAX_WIDTH + ' bits');
      }
      return;
    }
    if (e.kind === ExprKind.REPLICATE) {
      if (e.repCount < 1) {
        this.add(e.line, true, 'replication count must be >= 1');
      }
      const inner: Expr | null = e.left;
      if (inner !== null) {
        this.checkExpr(inner, scope);
        const w: number = this.widthOf(inner, scope);
        if (w >= 0 && w * e.repCount > MAX_WIDTH) {
          this.add(e.line, true, 'replication wider than ' + MAX_WIDTH + ' bits');
        }
      }
      return;
    }
    if (e.kind === ExprKind.UNARY) {
      if (e.left !== null) {
        this.checkExpr(e.left, scope);
      }
      return;
    }
    if (e.kind === ExprKind.BINARY) {
      if (e.left !== null) {
        this.checkExpr(e.left, scope);
      }
      if (e.right !== null) {
        this.checkExpr(e.right, scope);
      }
      return;
    }
    if (e.kind === ExprKind.CONDITIONAL) {
      if (e.left !== null) {
        this.checkExpr(e.left, scope);
      }
      if (e.right !== null) {
        this.checkExpr(e.right, scope);
      }
      if (e.third !== null) {
        this.checkExpr(e.third, scope);
      }
    }
  }

  private widthOf(e: Expr, scope: Map<string, ScopeInfo>): number {
    if (e.kind === ExprKind.LITERAL) {
      return e.width;
    }
    if (e.kind === ExprKind.IDENT) {
      const info: ScopeInfo | undefined = scope.get(e.name);
      return info === undefined ? -1 : info.width;
    }
    if (e.kind === ExprKind.BIT_SELECT) {
      return 1;
    }
    if (e.kind === ExprKind.SLICE) {
      return Math.abs(e.sliceMsb - e.sliceLsb) + 1;
    }
    if (e.kind === ExprKind.CONCAT) {
      let total: number = 0;
      for (let i: number = 0; i < e.items.length; i++) {
        const w: number = this.widthOf(e.items[i], scope);
        if (w < 0) {
          return -1;
        }
        total += w;
      }
      return total;
    }
    if (e.kind === ExprKind.REPLICATE) {
      if (e.left === null) {
        return -1;
      }
      const w: number = this.widthOf(e.left, scope);
      return w < 0 ? -1 : w * e.repCount;
    }
    if (e.kind === ExprKind.UNARY) {
      if (e.op === '!') {
        return 1;
      }
      return e.left === null ? -1 : this.widthOf(e.left, scope);
    }
    if (e.kind === ExprKind.BINARY) {
      if (e.op === '&&' || e.op === '||' || e.op === '==' || e.op === '!='
        || e.op === '<' || e.op === '<=' || e.op === '>' || e.op === '>=') {
        return 1;
      }
      const lw: number = e.left === null ? -1 : this.widthOf(e.left, scope);
      const rw: number = e.right === null ? -1 : this.widthOf(e.right, scope);
      if (lw < 0 || rw < 0) {
        return -1;
      }
      return Math.max(lw, rw);
    }
    if (e.kind === ExprKind.CONDITIONAL) {
      const yw: number = e.right === null ? -1 : this.widthOf(e.right, scope);
      const nw: number = e.third === null ? -1 : this.widthOf(e.third, scope);
      if (yw < 0 || nw < 0) {
        return -1;
      }
      return Math.max(yw, nw);
    }
    return -1;
  }
}

/* -------------------------------------------------------------------------- */
/* Simulator                                                                  */
/* -------------------------------------------------------------------------- */

class SigMeta {
  name: string;
  range: Range;
  direction: Direction;

  constructor(name: string, range: Range, direction: Direction) {
    this.name = name;
    this.range = range;
    this.direction = direction;
  }

  width(): number {
    return this.range.width;
  }
}

class PendingUpdate {
  target: Target;
  value: Value;

  constructor(target: Target, value: Value) {
    this.target = target;
    this.value = value;
  }
}

/** Deterministic four-state evaluator for the supported Verilog subset. */
export class VerilogSimulator {
  private model: VerilogModel;
  private mod: VerilogModule;
  private meta: Map<string, SigMeta> = new Map<string, SigMeta>();
  private regState: Map<string, Value> = new Map<string, Value>();
  private registerTargets: Set<string> = new Set<string>();
  private prevClock: boolean = false;
  private lastError: string = '';

  constructor(model: VerilogModel, moduleName?: string | null) {
    if (model === null) {
      throw new IllegalArgumentException('model must not be null');
    }
    this.model = model;
    const wanted: string | null = moduleName === undefined ? null : moduleName;
    this.mod = this.resolveModule(model, wanted);
    const diagnostics: Diagnostic[] = VerilogValidator.validate(model);
    for (let i: number = 0; i < diagnostics.length; i++) {
      if (diagnostics[i].error) {
        throw new IllegalArgumentException('invalid Verilog model: '
          + diagnostics[i].format());
      }
    }
    for (let i: number = 0; i < this.mod.ports.length; i++) {
      const p: Port = this.mod.ports[i];
      this.meta.set(p.name, new SigMeta(p.name, p.range, p.direction));
    }
    for (let i: number = 0; i < this.mod.signals.length; i++) {
      const s: SignalDecl = this.mod.signals[i];
      this.meta.set(s.name, new SigMeta(s.name, s.range, Direction.OUT));
    }
    for (let i: number = 0; i < this.mod.alwaysBlocks.length; i++) {
      const block: AlwaysBlock = this.mod.alwaysBlocks[i];
      if (block.kind === AlwaysKind.CLOCKED) {
        VerilogSimulator.collectTargets(block.body, this.registerTargets);
      }
    }
    this.registerTargets.forEach((name: string) => {
      const m: SigMeta | undefined = this.meta.get(name);
      this.regState.set(name, Value.unknown(m === undefined ? 1 : m.width()));
    });
  }

  private resolveModule(model: VerilogModel, name: string | null): VerilogModule {
    let found: VerilogModule | null = null;
    if (name !== null) {
      found = model.module(name);
    } else if (model.modules.length > 0) {
      found = model.modules[0];
    }
    if (found === null) {
      throw new IllegalArgumentException('module not found: ' + (name === null ? '<none>' : name));
    }
    return found;
  }

  private static collectTargets(stmt: SeqStmt, out: Set<string>): void {
    if (stmt.kind === SeqKind.ASSIGN) {
      if (stmt.target !== null) {
        out.add(stmt.target.name);
      }
      return;
    }
    if (stmt.kind === SeqKind.BLOCK) {
      for (let i: number = 0; i < stmt.body.length; i++) {
        VerilogSimulator.collectTargets(stmt.body[i], out);
      }
      return;
    }
    if (stmt.kind === SeqKind.IF) {
      if (stmt.thenBody !== null) {
        VerilogSimulator.collectTargets(stmt.thenBody, out);
      }
      if (stmt.elseBody !== null) {
        VerilogSimulator.collectTargets(stmt.elseBody, out);
      }
    }
  }

  moduleName(): string {
    return this.mod.name;
  }

  lastErrorMessage(): string {
    return this.lastError;
  }

  isSequential(): boolean {
    return this.registerTargets.size > 0;
  }

  inputPortNames(): string[] {
    const out: string[] = [];
    for (let i: number = 0; i < this.mod.ports.length; i++) {
      const p: Port = this.mod.ports[i];
      if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
        out.push(p.name);
      }
    }
    return out;
  }

  outputPortNames(): string[] {
    const out: string[] = [];
    for (let i: number = 0; i < this.mod.ports.length; i++) {
      const p: Port = this.mod.ports[i];
      if (p.direction !== Direction.IN) {
        out.push(p.name);
      }
    }
    return out;
  }

  state(): Map<string, Value> {
    const copy: Map<string, Value> = new Map<string, Value>();
    this.regState.forEach((v: Value, k: string) => {
      copy.set(k, v);
    });
    return copy;
  }

  reset(): void {
    this.prevClock = false;
    this.lastError = '';
    this.registerTargets.forEach((name: string) => {
      const m: SigMeta | undefined = this.meta.get(name);
      this.regState.set(name, Value.unknown(m === undefined ? 1 : m.width()));
    });
  }

  evaluate(inputs: Map<string, Value>): Map<string, Value> {
    return this.evaluateInternal(inputs, null, false);
  }

  evaluateClock(inputs: Map<string, Value>, clock: boolean): Map<string, Value> {
    return this.evaluateInternal(inputs, null, clock);
  }

  step(inputs: Map<string, Value>, clock: boolean): Map<string, Value> {
    return this.evaluateInternal(inputs, null, clock);
  }

  evaluateState(inputs: Map<string, Value>, state: Map<string, Value>,
    clock: boolean): Map<string, Value> {
    const result: Map<string, Value> = this.evaluateInternal(inputs, state, clock);
    this.registerTargets.forEach((name: string) => {
      const v: Value | undefined = this.regState.get(name);
      if (v !== undefined) {
        state.set(name, v);
      }
    });
    return result;
  }

  private evaluateInternal(inputs: Map<string, Value> | null,
    state: Map<string, Value> | null, clock: boolean): Map<string, Value> {
    this.lastError = '';
    if (state !== null) {
      this.registerTargets.forEach((name: string) => {
        const v: Value | undefined = state.get(name);
        if (v !== undefined) {
          this.regState.set(name, v);
        }
      });
    }
    const env: Map<string, Value> = new Map<string, Value>();
    this.meta.forEach((m: SigMeta) => {
      const reg: Value | undefined = this.regState.get(m.name);
      env.set(m.name, reg !== undefined ? VerilogSimulator.fitWidth(reg, m.width())
        : Value.unknown(m.width()));
    });
    if (inputs !== null) {
      for (let i: number = 0; i < this.mod.ports.length; i++) {
        const p: Port = this.mod.ports[i];
        if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
          const raw: Value | undefined = inputs.get(p.name);
          if (raw !== undefined) {
            env.set(p.name, VerilogSimulator.fitWidth(raw, p.width()));
          }
        }
      }
    }
    this.settle(this.mod, env, this.meta, this.mod.paramValues, 0);
    const rising: boolean = clock && !this.prevClock;
    const falling: boolean = !clock && this.prevClock;
    let clockedFired: boolean = false;
    if (rising || falling) {
      for (let i: number = 0; i < this.mod.alwaysBlocks.length; i++) {
        const block: AlwaysBlock = this.mod.alwaysBlocks[i];
        if (block.kind !== AlwaysKind.CLOCKED) {
          continue;
        }
        const trigger: boolean = (block.edge === 'posedge' && rising)
          || (block.edge === 'negedge' && falling);
        if (!trigger) {
          continue;
        }
        clockedFired = true;
        const pending: PendingUpdate[] = [];
        this.collectPending(block.body, env, this.meta, this.mod.paramValues, pending);
        this.applyPending(pending, env, this.meta, this.mod.paramValues);
      }
      if (clockedFired) {
        this.settle(this.mod, env, this.meta, this.mod.paramValues, 0);
      }
    }
    this.prevClock = clock;
    const outputs: Map<string, Value> = new Map<string, Value>();
    for (let i: number = 0; i < this.mod.ports.length; i++) {
      const p: Port = this.mod.ports[i];
      if (p.direction === Direction.IN) {
        continue;
      }
      const v: Value | undefined = env.get(p.name);
      outputs.set(p.name, VerilogSimulator.fitWidth(
        v === undefined ? Value.unknown(p.width()) : v, p.width()));
    }
    return outputs;
  }

  private settle(mod: VerilogModule, env: Map<string, Value>, meta: Map<string, SigMeta>,
    params: Map<string, number>, depth: number): void {
    if (depth > 16) {
      this.lastError = 'component instantiation is nested too deeply (cycle?)';
      return;
    }
    const maxIter: number = Math.min(1024, Math.max(32,
      (mod.assigns.length + mod.alwaysBlocks.length + mod.instances.length) * 8
      + env.size * 2));
    for (let iteration: number = 0; iteration < maxIter; iteration++) {
      let changed: boolean = false;
      for (let i: number = 0; i < mod.assigns.length; i++) {
        const a: ContAssign = mod.assigns[i];
        try {
          const v: Value = this.evalExpr(a.value, env, meta, params);
          if (this.applyTarget(a.target, v, env, meta)) {
            changed = true;
          }
        } catch (err) {
          const failure: EvalFailure = err as EvalFailure;
          this.lastError = failure.message;
        }
      }
      for (let i: number = 0; i < mod.alwaysBlocks.length; i++) {
        const block: AlwaysBlock = mod.alwaysBlocks[i];
        if (block.kind !== AlwaysKind.COMB) {
          continue;
        }
        try {
          if (this.execCombBody(block.body, env, meta, params)) {
            changed = true;
          }
        } catch (err) {
          const failure: EvalFailure = err as EvalFailure;
          this.lastError = failure.message;
        }
      }
      for (let i: number = 0; i < mod.instances.length; i++) {
        try {
          if (this.evalInstance(mod.instances[i], env, meta, params, depth)) {
            changed = true;
          }
        } catch (err) {
          const failure: EvalFailure = err as EvalFailure;
          this.lastError = failure.message;
        }
      }
      if (!changed) {
        return;
      }
    }
    this.lastError = 'combinational logic did not settle (combinational loop?)';
  }

  private execCombBody(stmt: SeqStmt, env: Map<string, Value>, meta: Map<string, SigMeta>,
    params: Map<string, number>): boolean {
    if (stmt.kind === SeqKind.BLOCK) {
      let changed: boolean = false;
      for (let i: number = 0; i < stmt.body.length; i++) {
        if (this.execCombBody(stmt.body[i], env, meta, params)) {
          changed = true;
        }
      }
      return changed;
    }
    if (stmt.kind === SeqKind.IF) {
      const cond: Expr = stmt.condition === null ? new Expr() : stmt.condition;
      const take: boolean = this.truthyTri(this.evalExpr(cond, env, meta, params)) === 1;
      if (take) {
        return stmt.thenBody !== null
          && this.execCombBody(stmt.thenBody, env, meta, params);
      }
      return stmt.elseBody !== null
        && this.execCombBody(stmt.elseBody, env, meta, params);
    }
    if (stmt.kind === SeqKind.ASSIGN) {
      if (stmt.target === null) {
        throw new EvalFailure('missing assignment target');
      }
      const value: Expr = stmt.value === null ? new Expr() : stmt.value;
      const v: Value = this.evalExpr(value, env, meta, params);
      return this.applyTarget(stmt.target, v, env, meta);
    }
    return false;
  }

  private collectPending(stmt: SeqStmt, env: Map<string, Value>, meta: Map<string, SigMeta>,
    params: Map<string, number>, pending: PendingUpdate[]): void {
    if (stmt.kind === SeqKind.BLOCK) {
      for (let i: number = 0; i < stmt.body.length; i++) {
        this.collectPending(stmt.body[i], env, meta, params, pending);
      }
      return;
    }
    if (stmt.kind === SeqKind.IF) {
      const cond: Expr = stmt.condition === null ? new Expr() : stmt.condition;
      const take: boolean = this.truthyTri(this.evalExpr(cond, env, meta, params)) === 1;
      if (take) {
        if (stmt.thenBody !== null) {
          this.collectPending(stmt.thenBody, env, meta, params, pending);
        }
      } else if (stmt.elseBody !== null) {
        this.collectPending(stmt.elseBody, env, meta, params, pending);
      }
      return;
    }
    if (stmt.kind === SeqKind.ASSIGN) {
      if (stmt.target === null) {
        throw new EvalFailure('missing assignment target');
      }
      const value: Expr = stmt.value === null ? new Expr() : stmt.value;
      const v: Value = this.evalExpr(value, env, meta, params);
      pending.push(new PendingUpdate(stmt.target, v));
    }
  }

  private applyPending(pending: PendingUpdate[], env: Map<string, Value>,
    meta: Map<string, SigMeta>, params: Map<string, number>): void {
    for (let i: number = 0; i < pending.length; i++) {
      const p: PendingUpdate = pending[i];
      if (this.applyTarget(p.target, p.value, env, meta)) {
        if (this.registerTargets.has(p.target.name)) {
          const m: SigMeta | undefined = meta.get(p.target.name);
          const updated: Value | undefined = env.get(p.target.name);
          if (updated !== undefined && m !== undefined) {
            this.regState.set(p.target.name,
              VerilogSimulator.fitWidth(updated, m.width()));
          }
        }
      }
    }
  }

  private applyTarget(target: Target, value: Value, env: Map<string, Value>,
    meta: Map<string, SigMeta>): boolean {
    const m: SigMeta | undefined = meta.get(target.name);
    if (m === undefined) {
      throw new EvalFailure('assignment to undeclared signal: ' + target.name);
    }
    const old: Value | undefined = env.get(target.name);
    const base: Value = old === undefined ? Value.unknown(m.width()) : old;
    if (target.kind === TargetKind.WHOLE) {
      const fit: Value = VerilogSimulator.fitWidth(value, m.width());
      if (!fit.equals(base)) {
        env.set(target.name, fit);
        return true;
      }
      return false;
    }
    if (target.kind === TargetKind.BIT) {
      const pos: number = m.range.indexToBit(target.index);
      if (pos < 0 || pos >= base.width()) {
        throw new EvalFailure('bit index ' + target.index + ' out of range for '
          + target.name);
      }
      const fit: Value = VerilogSimulator.fitWidth(value, 1);
      if (!base.get(pos).equals(fit.get(0))) {
        env.set(target.name, base.set(pos, fit.get(0)));
        return true;
      }
      return false;
    }
    const w: number = target.sliceWidth();
    const posMsb: number = m.range.indexToBit(target.msb);
    const posLsb: number = m.range.indexToBit(target.lsb);
    if (posMsb < 0 || posLsb < 0 || w < 1) {
      throw new EvalFailure('slice out of range for ' + target.name);
    }
    const fit: Value = VerilogSimulator.fitWidth(value, w);
    let result: Value = base;
    let changed: boolean = false;
    for (let k: number = 0; k < w; k++) {
      const idx: number = target.msb >= target.lsb ? target.lsb + k : target.lsb - k;
      const pos: number = m.range.indexToBit(idx);
      if (pos < 0 || pos >= result.width()) {
        throw new EvalFailure('slice index out of range for ' + target.name);
      }
      const bit: Value = fit.get(k);
      if (!result.get(pos).equals(bit)) {
        result = result.set(pos, bit);
        changed = true;
      }
    }
    if (changed) {
      env.set(target.name, result);
    }
    return changed;
  }

  private evalInstance(inst: Instance, env: Map<string, Value>, meta: Map<string, SigMeta>,
    params: Map<string, number>, depth: number): boolean {
    const child: VerilogModule | null = this.model.module(inst.moduleName);
    if (child === null) {
      throw new EvalFailure('unknown module: ' + inst.moduleName);
    }
    if (child.hasClockedAlways()) {
      throw new EvalFailure('sequential module instantiation is not supported: '
        + inst.moduleName);
    }
    const actuals: Map<string, Expr> = new Map<string, Expr>();
    let positional: number = 0;
    for (let i: number = 0; i < inst.connections.length; i++) {
      const c: PortConnection = inst.connections[i];
      let formal: Port | null = null;
      if (c.formal !== null) {
        formal = child.port(c.formal);
        if (formal === null) {
          throw new EvalFailure('module ' + inst.moduleName + ' has no port \''
            + c.formal + '\'');
        }
      } else {
        if (positional >= child.ports.length) {
          throw new EvalFailure('too many positional connections for ' + inst.moduleName);
        }
        formal = child.ports[positional];
        positional++;
      }
      actuals.set(formal.name, c.actual);
    }
    const childMeta: Map<string, SigMeta> = new Map<string, SigMeta>();
    const childEnv: Map<string, Value> = new Map<string, Value>();
    for (let i: number = 0; i < child.ports.length; i++) {
      const p: Port = child.ports[i];
      childMeta.set(p.name, new SigMeta(p.name, p.range, p.direction));
      childEnv.set(p.name, Value.unknown(p.width()));
    }
    for (let i: number = 0; i < child.signals.length; i++) {
      const s: SignalDecl = child.signals[i];
      childMeta.set(s.name, new SigMeta(s.name, s.range, Direction.OUT));
      childEnv.set(s.name, Value.unknown(s.width()));
    }
    for (let i: number = 0; i < child.ports.length; i++) {
      const p: Port = child.ports[i];
      if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
        const actual: Expr | undefined = actuals.get(p.name);
        let v: Value = Value.unknown(p.width());
        if (actual !== undefined) {
          v = VerilogSimulator.fitWidth(this.evalExpr(actual, env, meta, params),
            p.width());
        }
        childEnv.set(p.name, v);
      }
    }
    this.settle(child, childEnv, childMeta, child.paramValues, depth + 1);
    let changed: boolean = false;
    for (let i: number = 0; i < child.ports.length; i++) {
      const p: Port = child.ports[i];
      if (p.direction === Direction.IN) {
        continue;
      }
      const actual: Expr | undefined = actuals.get(p.name);
      if (actual === undefined) {
        continue;
      }
      const target: Target | null = VerilogValidator.exprToTarget(actual);
      if (target === null) {
        throw new EvalFailure('output port \'' + p.name
          + '\' actual must be a signal name, bit or slice');
      }
      const v: Value | undefined = childEnv.get(p.name);
      if (v !== undefined) {
        const fit: Value = VerilogSimulator.fitWidth(v, p.width());
        if (this.applyTarget(target, fit, env, meta)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  private evalExpr(e: Expr, env: Map<string, Value>, meta: Map<string, SigMeta>,
    params: Map<string, number>): Value {
    if (e.kind === ExprKind.LITERAL) {
      return VerilogSimulator.literalValue(e.bits, e.width);
    }
    if (e.kind === ExprKind.IDENT) {
      const v: Value | undefined = env.get(e.name);
      if (v !== undefined) {
        return v;
      }
      const p: number | undefined = params.get(e.name);
      if (p !== undefined) {
        return VerilogSimulator.intToValue(p);
      }
      throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
    }
    if (e.kind === ExprKind.BIT_SELECT) {
      const m: SigMeta | undefined = meta.get(e.name);
      const v: Value | undefined = env.get(e.name);
      if (m === undefined || v === undefined) {
        throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
      }
      const pos: number = m.range.indexToBit(e.index);
      if (pos < 0 || pos >= v.width()) {
        return Value.UNKNOWN;
      }
      return VerilogSimulator.fitWidth(v.get(pos), 1);
    }
    if (e.kind === ExprKind.SLICE) {
      const m: SigMeta | undefined = meta.get(e.name);
      const v: Value | undefined = env.get(e.name);
      if (m === undefined || v === undefined) {
        throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
      }
      const w: number = Math.abs(e.sliceMsb - e.sliceLsb) + 1;
      if (w < 1 || w > MAX_WIDTH) {
        throw new EvalFailure('invalid slice width on ' + e.name);
      }
      let out: Value = Value.unknown(w);
      for (let k: number = 0; k < w; k++) {
        const idx: number = e.sliceMsb >= e.sliceLsb ? e.sliceLsb + k : e.sliceLsb - k;
        const pos: number = m.range.indexToBit(idx);
        let bit: Value = Value.UNKNOWN;
        if (pos >= 0 && pos < v.width()) {
          bit = VerilogSimulator.fitWidth(v.get(pos), 1);
        }
        out = out.set(k, bit.get(0));
      }
      return out;
    }
    if (e.kind === ExprKind.CONCAT) {
      let total: number = 0;
      const vals: Value[] = [];
      for (let i: number = 0; i < e.items.length; i++) {
        const v: Value = this.evalExpr(e.items[i], env, meta, params);
        vals.push(v);
        total += v.width();
      }
      if (total < 1 || total > MAX_WIDTH) {
        throw new EvalFailure('concatenation width ' + total + ' out of range');
      }
      let out: Value = Value.unknown(total);
      let bitPos: number = total - 1;
      for (let i: number = 0; i < vals.length; i++) {
        const v: Value = vals[i];
        for (let k: number = v.width() - 1; k >= 0; k--) {
          out = out.set(bitPos, v.get(k));
          bitPos--;
        }
      }
      return out;
    }
    if (e.kind === ExprKind.REPLICATE) {
      const inner: Expr = e.left === null ? new Expr() : e.left;
      const v: Value = this.evalExpr(inner, env, meta, params);
      const count: number = e.repCount;
      if (count < 1) {
        throw new EvalFailure('replication count must be >= 1');
      }
      const total: number = v.width() * count;
      if (total < 1 || total > MAX_WIDTH) {
        throw new EvalFailure('replication width ' + total + ' out of range');
      }
      let out: Value = Value.unknown(total);
      for (let rep: number = 0; rep < count; rep++) {
        const base: number = (count - 1 - rep) * v.width();
        for (let k: number = 0; k < v.width(); k++) {
          out = out.set(base + k, v.get(k));
        }
      }
      return out;
    }
    if (e.kind === ExprKind.UNARY) {
      const operand: Expr = e.left === null ? new Expr() : e.left;
      const v: Value = this.evalExpr(operand, env, meta, params);
      if (e.op === '~') {
        return v.not();
      }
      if (e.op === '!') {
        const tri: number = this.truthyTri(v);
        if (tri === 1) {
          return Value.FALSE;
        }
        if (tri === 0) {
          return Value.TRUE;
        }
        return Value.UNKNOWN;
      }
      throw new EvalFailure('unsupported unary operator: ' + e.op);
    }
    if (e.kind === ExprKind.BINARY) {
      const leftE: Expr = e.left === null ? new Expr() : e.left;
      const rightE: Expr = e.right === null ? new Expr() : e.right;
      const a: Value = this.evalExpr(leftE, env, meta, params);
      const b: Value = this.evalExpr(rightE, env, meta, params);
      if (e.op === '&') {
        return a.and(b);
      }
      if (e.op === '|') {
        return a.or(b);
      }
      if (e.op === '^') {
        return a.xor(b);
      }
      if (e.op === '~^') {
        return a.xor(b).not();
      }
      if (e.op === '&&') {
        const ta: number = this.truthyTri(a);
        const tb: number = this.truthyTri(b);
        if (ta === 0 || tb === 0) {
          return Value.FALSE;
        }
        if (ta === 1 && tb === 1) {
          return Value.TRUE;
        }
        return Value.UNKNOWN;
      }
      if (e.op === '||') {
        const ta: number = this.truthyTri(a);
        const tb: number = this.truthyTri(b);
        if (ta === 1 || tb === 1) {
          return Value.TRUE;
        }
        if (ta === 0 && tb === 0) {
          return Value.FALSE;
        }
        return Value.UNKNOWN;
      }
      if (e.op === '==' || e.op === '!=' || e.op === '<' || e.op === '<=' || e.op === '>'
        || e.op === '>=') {
        return this.compareValues(a, b, e.op);
      }
      throw new EvalFailure('unsupported binary operator: ' + e.op);
    }
    if (e.kind === ExprKind.CONDITIONAL) {
      const cond: Expr = e.left === null ? new Expr() : e.left;
      const yes: Expr = e.right === null ? new Expr() : e.right;
      const no: Expr = e.third === null ? new Expr() : e.third;
      const tri: number = this.truthyTri(this.evalExpr(cond, env, meta, params));
      const yv: Value = this.evalExpr(yes, env, meta, params);
      const nv: Value = this.evalExpr(no, env, meta, params);
      const w: number = Math.max(yv.width(), nv.width());
      if (tri === 1) {
        return VerilogSimulator.fitWidth(yv, w);
      }
      if (tri === 0) {
        return VerilogSimulator.fitWidth(nv, w);
      }
      return Value.unknown(w);
    }
    throw new EvalFailure('cannot evaluate expression kind');
  }

  private truthyTri(v: Value): number {
    let unknown: boolean = false;
    for (let i: number = 0; i < v.width(); i++) {
      const bit: Value = v.get(i);
      if (bit.equals(Value.TRUE)) {
        return 1;
      }
      if (!bit.equals(Value.FALSE)) {
        unknown = true;
      }
    }
    return unknown ? -1 : 0;
  }

  private compareValues(a: Value, b: Value, op: string): Value {
    const w: number = Math.max(a.width(), b.width());
    const av: Value = VerilogSimulator.fitWidth(a, w);
    const bv: Value = VerilogSimulator.fitWidth(b, w);
    let anyUnknown: boolean = false;
    let cmp: number = 0;
    for (let i: number = w - 1; i >= 0; i--) {
      const ab: Value = av.get(i);
      const bb: Value = bv.get(i);
      if (!ab.equals(Value.TRUE) && !ab.equals(Value.FALSE)) {
        anyUnknown = true;
      }
      if (!bb.equals(Value.TRUE) && !bb.equals(Value.FALSE)) {
        anyUnknown = true;
      }
      if (cmp === 0 && !anyUnknown) {
        const ai: number = ab.equals(Value.TRUE) ? 1 : 0;
        const bi: number = bb.equals(Value.TRUE) ? 1 : 0;
        if (ai !== bi) {
          cmp = ai > bi ? 1 : -1;
        }
      }
    }
    if (anyUnknown) {
      return Value.UNKNOWN;
    }
    let result: boolean;
    if (op === '==') {
      result = cmp === 0;
    } else if (op === '!=') {
      result = cmp !== 0;
    } else if (op === '<') {
      result = cmp < 0;
    } else if (op === '<=') {
      result = cmp <= 0;
    } else if (op === '>') {
      result = cmp > 0;
    } else {
      result = cmp >= 0;
    }
    return result ? Value.TRUE : Value.FALSE;
  }

  private static literalValue(bits: string, width: number): Value {
    let out: Value = Value.unknown(width);
    for (let k: number = 0; k < width; k++) {
      const ch: string = bits.charAt(width - 1 - k);
      if (ch === '1') {
        out = out.set(k, Value.TRUE);
      } else if (ch === '0') {
        out = out.set(k, Value.FALSE);
      } else {
        out = out.set(k, Value.UNKNOWN);
      }
    }
    return out;
  }

  private static intToValue(value: number): Value {
    const v: number = value >> 0;
    const bits: boolean[] = new Array<boolean>(32);
    for (let i: number = 0; i < 32; i++) {
      bits[i] = ((v >> i) & 1) !== 0;
    }
    return Value.known(32, bits);
  }

  private static fitWidth(v: Value, width: number): Value {
    if (v.width() === width) {
      return v;
    }
    if (v.width() < width) {
      return v.extendWidth(width, Value.FALSE);
    }
    let out: Value = Value.unknown(width);
    for (let i: number = 0; i < width; i++) {
      out = out.set(i, v.get(i));
    }
    return out;
  }
}
