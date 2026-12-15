/**
 * Logisim Mobile - VHDL subset model, parser, validator, serializer and simulator.
 *
 * Supported subset: entity declarations (optional generics, ports with in/out/inout,
 * std_logic/std_ulogic/std_logic_vector/std_ulogic_vector and literal downto/to ranges),
 * architectures with signal and constant declarations, component declarations and
 * instantiations (port maps), concurrent conditional/selected signal assignments
 * (=, /=, and, or, xor, nand, nor, xnor, not, &, bit-select and slices) and clocked
 * processes (rising_edge(clk) or clk'event; optional asynchronous reset). Comments and
 * library/use clauses are ignored. Everything else is reported with line-numbered
 * diagnostics.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export enum Direction {
  IN = 'in',
  OUT = 'out',
  INOUT = 'inout'
}

export enum PortType {
  STD_LOGIC = 'std_logic',
  STD_ULOGIC = 'std_ulogic',
  STD_LOGIC_VECTOR = 'std_logic_vector',
  STD_ULOGIC_VECTOR = 'std_ulogic_vector'
}

export enum TargetKind {
  WHOLE = 0,
  BIT = 1,
  SLICE = 2
}

export enum ExprKind {
  BIT = 0,
  STRING = 1,
  HEX = 2,
  INT = 3,
  IDENT = 4,
  INDEX = 5,
  SLICE = 6,
  UNARY = 7,
  BINARY = 8
}

export enum StmtKind {
  CONDITIONAL_ASSIGN = 0,
  SELECTED_ASSIGN = 1,
  PROCESS = 2,
  INSTANCE = 3
}

export enum SeqKind {
  ASSIGN = 0,
  IF = 1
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
  left: number;
  right: number;
  downto: boolean;

  constructor(left: number, right: number, downto: boolean) {
    this.left = left;
    this.right = right;
    this.downto = downto;
  }

  width(): number {
    return this.downto ? this.left - this.right + 1 : this.right - this.left + 1;
  }

  isVector(): boolean {
    return this.width() > 1;
  }

  indexToBit(index: number): number {
    const pos: number = this.downto ? index - this.right : this.right - index;
    return pos < 0 || pos >= this.width() ? -1 : pos;
  }

  bitToIndex(bit: number): number {
    return this.downto ? this.right + bit : this.right - bit;
  }

  text(): string {
    return this.left + (this.downto ? ' downto ' : ' to ') + this.right;
  }

  toString(): string {
    return this.text();
  }
}

export class Port {
  name: string;
  direction: Direction;
  type: PortType;
  range: Range;
  line: number;

  constructor(name: string, direction: Direction, type: PortType, range: Range, line: number) {
    this.name = name;
    this.direction = direction;
    this.type = type;
    this.range = range;
    this.line = line;
  }

  width(): number {
    return this.range.width();
  }

  isVector(): boolean {
    return this.range.isVector();
  }
}

export class GenericDecl {
  name: string;
  typeName: string;
  defaultValue: Expr | null;
  line: number;

  constructor(name: string, typeName: string, defaultValue: Expr | null, line: number) {
    this.name = name;
    this.typeName = typeName;
    this.defaultValue = defaultValue;
    this.line = line;
  }
}

export class SignalDecl {
  name: string;
  type: PortType;
  range: Range;
  initExpr: Expr | null;
  line: number;

  constructor(name: string, type: PortType, range: Range, initExpr: Expr | null, line: number) {
    this.name = name;
    this.type = type;
    this.range = range;
    this.initExpr = initExpr;
    this.line = line;
  }

  width(): number {
    return this.range.width();
  }
}

export class ConstantDecl {
  name: string;
  type: PortType;
  range: Range;
  value: Expr;
  line: number;

  constructor(name: string, type: PortType, range: Range, value: Expr, line: number) {
    this.name = name;
    this.type = type;
    this.range = range;
    this.value = value;
    this.line = line;
  }

  width(): number {
    return this.range.width();
  }
}

export class ComponentDecl {
  name: string;
  generics: GenericDecl[];
  ports: Port[];
  line: number;

  constructor(name: string, generics: GenericDecl[], ports: Port[], line: number) {
    this.name = name;
    this.generics = generics.slice();
    this.ports = ports.slice();
    this.line = line;
  }
}

export class Target {
  name: string = '';
  kind: TargetKind = TargetKind.WHOLE;
  index: number = 0;
  left: number = 0;
  right: number = 0;
  downto: boolean = true;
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

  sliceWidth(): number {
    return this.downto ? this.left - this.right + 1 : this.right - this.left + 1;
  }
}

export class Expr {
  kind: ExprKind = ExprKind.IDENT;
  name: string = '';
  text: string = '';
  intValue: number = 0;
  left: Expr | null = null;
  right: Expr | null = null;
  index: number = 0;
  sliceLeft: number = 0;
  sliceRight: number = 0;
  downto: boolean = true;
  line: number = 0;

  static bit(bit: string, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.BIT;
    e.text = bit.toLowerCase();
    e.line = line;
    return e;
  }

  static string(bits: string, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.STRING;
    e.text = bits;
    e.line = line;
    return e;
  }

  static hex(digits: string, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.HEX;
    e.text = digits.toLowerCase();
    e.line = line;
    return e;
  }

  static integer(value: number, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.INT;
    e.intValue = value;
    e.text = String(value);
    e.line = line;
    return e;
  }

  static ident(name: string, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.IDENT;
    e.name = name;
    e.line = line;
    return e;
  }

  static indexOf(name: string, index: number, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.INDEX;
    e.name = name;
    e.index = index;
    e.line = line;
    return e;
  }

  static sliceOf(name: string, left: number, right: number, downto: boolean, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.SLICE;
    e.name = name;
    e.sliceLeft = left;
    e.sliceRight = right;
    e.downto = downto;
    e.line = line;
    return e;
  }

  static unary(op: string, operand: Expr, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.UNARY;
    e.name = op;
    e.left = operand;
    e.line = line;
    return e;
  }

  static binary(op: string, left: Expr, right: Expr, line: number): Expr {
    const e: Expr = new Expr();
    e.kind = ExprKind.BINARY;
    e.name = op;
    e.left = left;
    e.right = right;
    e.line = line;
    return e;
  }
}

export class AssignArm {
  value: Expr = new Expr();
  condition: Expr | null = null;
  choices: Expr[] = [];
  others: boolean = false;
  line: number = 0;
}

export class PortMap {
  formal: string | null;
  actual: Expr;
  line: number;

  constructor(formal: string | null, actual: Expr, line: number) {
    this.formal = formal;
    this.actual = actual;
    this.line = line;
  }
}

export class SeqStmt {
  kind: SeqKind = SeqKind.ASSIGN;
  line: number = 0;
  target: Target = new Target();
  value: Expr = new Expr();
  condition: Expr | null = null;
  thenBody: SeqStmt[] = [];
  elseBody: SeqStmt[] = [];
}

export class Stmt {
  kind: StmtKind = StmtKind.CONDITIONAL_ASSIGN;
  line: number = 0;
  target: Target = new Target();
  arms: AssignArm[] = [];
  selector: Expr | null = null;
  label: string | null = null;
  sensitivity: string[] = [];
  clock: string = '';
  asyncResetCondition: Expr | null = null;
  resetBody: SeqStmt[] = [];
  clockBody: SeqStmt[] = [];
  componentName: string = '';
  portMaps: PortMap[] = [];
}

export class Entity {
  name: string;
  generics: GenericDecl[];
  ports: Port[];
  line: number;

  constructor(name: string, generics: GenericDecl[], ports: Port[], line: number) {
    this.name = name;
    this.generics = generics.slice();
    this.ports = ports.slice();
    this.line = line;
  }
}

export class Architecture {
  name: string;
  entityName: string;
  line: number;
  signals: SignalDecl[] = [];
  constants: ConstantDecl[] = [];
  components: ComponentDecl[] = [];
  statements: Stmt[] = [];

  constructor(name: string, entityName: string, line: number) {
    this.name = name;
    this.entityName = entityName;
    this.line = line;
  }
}

export class VhdlModel {
  entities: Entity[];
  architectures: Architecture[];

  constructor(entities: Entity[], architectures: Architecture[]) {
    this.entities = entities.slice();
    this.architectures = architectures.slice();
  }

  entity(name: string | null): Entity | null {
    if (name === null) {
      return null;
    }
    for (let i = 0; i < this.entities.length; i++) {
      if (this.entities[i].name.toLowerCase() === name.toLowerCase()) {
        return this.entities[i];
      }
    }
    return null;
  }

  architectureFor(entityName: string | null): Architecture | null {
    if (entityName === null) {
      return null;
    }
    for (let i = 0; i < this.architectures.length; i++) {
      const a: Architecture = this.architectures[i];
      if (a.entityName.toLowerCase() === entityName.toLowerCase()) {
        return a;
      }
    }
    return null;
  }

  toVhdl(): string {
    return Generator.prettyPrint(this);
  }

  validate(): Diagnostic[] {
    return Validator.validate(this);
  }
}

export class VhdlParseResult {
  model: VhdlModel;
  diagnostics: Diagnostic[];

  constructor(model: VhdlModel, diagnostics: Diagnostic[]) {
    this.model = model;
    this.diagnostics = diagnostics.slice();
  }

  ok(): boolean {
    for (let i = 0; i < this.diagnostics.length; i++) {
      if (this.diagnostics[i].error) {
        return false;
      }
    }
    return true;
  }

  errors(): Diagnostic[] {
    const out: Diagnostic[] = [];
    for (let i = 0; i < this.diagnostics.length; i++) {
      if (this.diagnostics[i].error) {
        out.push(this.diagnostics[i]);
      }
    }
    return out;
  }

  errorText(): string {
    const parts: string[] = [];
    for (let i = 0; i < this.diagnostics.length; i++) {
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
  STRING = 2,
  CHAR = 3,
  SYMBOL = 4,
  EOF = 5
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

function requireExpr(e: Expr | null): Expr {
  if (e === null) {
    throw new EvalFailure('missing expression operand');
  }
  return e;
}

class TypeInfo {
  type: PortType;
  range: Range;

  constructor(type: PortType, range: Range) {
    this.type = type;
    this.range = range;
  }
}

function isLetterCode(c: number): boolean {
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95;
}

function isDigitCode(c: number): boolean {
  return c >= 48 && c <= 57;
}

function isLetterOrDigitCode(c: number): boolean {
  return isLetterCode(c) || isDigitCode(c);
}

function hexDigit(ch: string): number {
  const c: number = ch.toLowerCase().charCodeAt(0);
  if (c >= 48 && c <= 57) {
    return c - 48;
  }
  if (c >= 97 && c <= 102) {
    return c - 97 + 10;
  }
  return -1;
}

class Parser {
  private tokens: Token[] = [];
  private diagnostics: Diagnostic[] = [];
  private entities: Entity[] = [];
  private architectures: Architecture[] = [];
  private pos: number = 0;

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
      if (c === '-' && i + 1 < n && src.charAt(i + 1) === '-') {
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
      if (isLetterCode(code)) {
        const start: number = i;
        const startCol: number = col;
        while (i < n && isLetterOrDigitCode(src.charCodeAt(i))) {
          i++;
          col++;
        }
        this.tokens.push(new Token(TokKind.IDENT, src.substring(start, i).toLowerCase(),
          line, startCol));
        continue;
      }
      if (isDigitCode(code)) {
        const start: number = i;
        const startCol: number = col;
        while (i < n && isDigitCode(src.charCodeAt(i))) {
          i++;
          col++;
        }
        this.tokens.push(new Token(TokKind.NUMBER, src.substring(start, i), line, startCol));
        continue;
      }
      if (c === '"') {
        const startCol: number = col;
        i++;
        col++;
        let text: string = '';
        let closed: boolean = false;
        while (i < n) {
          const d: string = src.charAt(i);
          if (d === '\n') {
            break;
          }
          if (d === '"') {
            if (i + 1 < n && src.charAt(i + 1) === '"') {
              text += '"';
              i += 2;
              col += 2;
              continue;
            }
            i++;
            col++;
            closed = true;
            break;
          }
          text += d;
          i++;
          col++;
        }
        if (!closed) {
          this.diagnostics.push(new Diagnostic(line, startCol, true,
            'unterminated string literal'));
        }
        this.tokens.push(new Token(TokKind.STRING, text, line, startCol));
        continue;
      }
      if (c === '\'') {
        if (i + 2 < n && src.charAt(i + 2) === '\'' && src.charAt(i + 1) !== '\n') {
          this.tokens.push(new Token(TokKind.CHAR,
            src.charAt(i + 1).toLowerCase(), line, col));
          i += 3;
          col += 3;
          continue;
        }
        this.tokens.push(new Token(TokKind.SYMBOL, '\'', line, col));
        i++;
        col++;
        continue;
      }
      const two: string = i + 1 < n ? src.substring(i, i + 2) : '';
      if (two === '<=' || two === '=>' || two === '/=' || two === '>='
        || two === ':=' || two === '**') {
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

  private expectInt(): number {
    if (this.peek().kind !== TokKind.NUMBER) {
      this.fail('expected integer literal but found \'' + Parser.describe(this.peek()) + '\'');
    }
    const t: Token = this.next();
    return this.parseIntToken(t);
  }

  private parseIntToken(t: Token): number {
    const v: number = Number(t.text);
    if (!Number.isFinite(v)) {
      throw new ParseError(t.line, t.column, 'invalid integer literal: ' + t.text);
    }
    return v;
  }

  private static describe(t: Token): string {
    return t.kind === TokKind.EOF ? '<end of file>' : t.text;
  }

  private fail(message: string): void {
    const t: Token = this.peek();
    throw new ParseError(t.line, t.column, message);
  }

  parseDesign(): VhdlParseResult {
    while (this.peek().kind !== TokKind.EOF) {
      try {
        if (this.isWord('library') || this.isWord('use')) {
          this.skipToSemicolon();
        } else if (this.isWord('entity')) {
          this.entities.push(this.parseEntity());
        } else if (this.isWord('architecture')) {
          this.architectures.push(this.parseArchitecture());
        } else {
          const t: Token = this.peek();
          this.diagnostics.push(new Diagnostic(t.line, t.column, true,
            'unsupported design unit or stray token: \'' + Parser.describe(t) + '\''));
          this.skipToNextUnit();
        }
      } catch (err) {
        const pe: ParseError = err as ParseError;
        this.diagnostics.push(new Diagnostic(pe.line, pe.column, true, pe.message));
        this.skipToNextUnit();
      }
    }
    return new VhdlParseResult(new VhdlModel(this.entities, this.architectures),
      this.diagnostics);
  }

  private skipToSemicolon(): void {
    while (this.peek().kind !== TokKind.EOF && !this.peek().isSym(';')) {
      this.next();
    }
    if (this.peek().isSym(';')) {
      this.next();
    }
  }

  private skipToNextUnit(): void {
    while (this.peek().kind !== TokKind.EOF) {
      if (this.isWord('entity') || this.isWord('architecture')) {
        return;
      }
      this.next();
    }
  }

  private parseEntity(): Entity {
    const start: Token = this.peek();
    this.expectWord('entity');
    const name: string = this.expectIdent();
    this.expectWord('is');
    const generics: GenericDecl[] = [];
    const ports: Port[] = [];
    while (!this.isWord('end')) {
      if (this.peek().kind === TokKind.EOF) {
        this.fail('unterminated entity ' + name);
      }
      if (this.isWord('generic')) {
        const g: GenericDecl[] = this.parseGenericClause();
        for (let i = 0; i < g.length; i++) {
          generics.push(g[i]);
        }
      } else if (this.isWord('port')) {
        const p: Port[] = this.parsePortClause();
        for (let i = 0; i < p.length; i++) {
          ports.push(p[i]);
        }
      } else {
        this.fail('unsupported entity declaration item: \'' + Parser.describe(this.peek()) + '\'');
      }
    }
    this.expectWord('end');
    this.matchWord('entity');
    if (this.peek().kind === TokKind.IDENT) {
      this.next();
    }
    this.expectSym(';');
    return new Entity(name, generics, ports, start.line);
  }

  private parseGenericClause(): GenericDecl[] {
    this.expectWord('generic');
    this.expectSym('(');
    const out: GenericDecl[] = [];
    if (!this.peek().isSym(')')) {
      while (true) {
        const names: string[] = [];
        const first: Token = this.peek();
        names.push(this.expectIdent());
        while (this.matchSym(',')) {
          names.push(this.expectIdent());
        }
        this.expectSym(':');
        let typeName: string = this.expectIdent();
        if (typeName === 'std_logic_vector' || typeName === 'std_ulogic_vector') {
          this.expectSym('(');
          const l: number = this.expectInt();
          const dn: boolean = this.isWord('downto');
          if (dn || this.isWord('to')) {
            this.next();
          } else {
            this.fail('expected downto or to in generic range');
          }
          const r: number = this.expectInt();
          this.expectSym(')');
          typeName = typeName + '(' + l + (dn ? ' downto ' : ' to ') + r + ')';
        }
        let def: Expr | null = null;
        if (this.matchSym(':=')) {
          def = this.parseExpr();
        }
        for (let i = 0; i < names.length; i++) {
          out.push(new GenericDecl(names[i], typeName, def, first.line));
        }
        if (this.matchSym(';')) {
          continue;
        }
        break;
      }
    }
    this.expectSym(')');
    this.expectSym(';');
    return out;
  }

  private parsePortClause(): Port[] {
    this.expectWord('port');
    this.expectSym('(');
    const out: Port[] = [];
    if (!this.peek().isSym(')')) {
      while (true) {
        const first: Token = this.peek();
        const names: string[] = [];
        names.push(this.expectIdent());
        while (this.matchSym(',')) {
          names.push(this.expectIdent());
        }
        this.expectSym(':');
        const mode: string = this.expectIdent();
        let dir: Direction;
        if (mode === 'in') {
          dir = Direction.IN;
        } else if (mode === 'out') {
          dir = Direction.OUT;
        } else if (mode === 'inout') {
          dir = Direction.INOUT;
        } else {
          throw new ParseError(first.line, first.column, 'unsupported port mode: ' + mode);
        }
        const type: TypeInfo = this.parseType();
        if (this.matchSym(':=')) {
          this.parseExpr();
        }
        for (let i = 0; i < names.length; i++) {
          out.push(new Port(names[i], dir, type.type, type.range, first.line));
        }
        if (this.matchSym(';')) {
          continue;
        }
        break;
      }
    }
    this.expectSym(')');
    this.expectSym(';');
    return out;
  }

  private parseType(): TypeInfo {
    const tok: Token = this.peek();
    const name: string = this.expectIdent();
    if (name === 'std_logic') {
      return new TypeInfo(PortType.STD_LOGIC, new Range(0, 0, true));
    }
    if (name === 'std_ulogic') {
      return new TypeInfo(PortType.STD_ULOGIC, new Range(0, 0, true));
    }
    if (name === 'std_logic_vector' || name === 'std_ulogic_vector') {
      this.expectSym('(');
      const left: number = this.expectInt();
      let downto: boolean;
      if (this.isWord('downto')) {
        this.next();
        downto = true;
      } else if (this.isWord('to')) {
        this.next();
        downto = false;
      } else {
        this.fail('expected downto or to in vector range');
        downto = true;
      }
      const right: number = this.expectInt();
      this.expectSym(')');
      const range: Range = new Range(left, right, downto);
      const width: number = range.width();
      if (width < 1 || width > MAX_WIDTH) {
        throw new ParseError(tok.line, tok.column, 'unsupported vector range ' + range.text()
          + ' (width must be 1..' + MAX_WIDTH + ')');
      }
      return new TypeInfo(name === 'std_logic_vector' ? PortType.STD_LOGIC_VECTOR
        : PortType.STD_ULOGIC_VECTOR, range);
    }
    throw new ParseError(tok.line, tok.column, 'unsupported type: ' + name);
  }

  private parseArchitecture(): Architecture {
    const start: Token = this.peek();
    this.expectWord('architecture');
    const name: string = this.expectIdent();
    this.expectWord('of');
    const entityName: string = this.expectIdent();
    this.expectWord('is');
    const arch: Architecture = new Architecture(name, entityName, start.line);
    while (!this.isWord('begin')) {
      if (this.peek().kind === TokKind.EOF) {
        this.fail('unterminated architecture ' + name);
      }
      if (this.isWord('signal')) {
        this.parseSignalDecls(arch);
      } else if (this.isWord('constant')) {
        this.parseConstantDecls(arch);
      } else if (this.isWord('component')) {
        arch.components.push(this.parseComponentDecl());
      } else {
        this.fail('unsupported architecture declaration: \''
          + Parser.describe(this.peek()) + '\'');
      }
    }
    this.expectWord('begin');
    while (!this.isWord('end')) {
      if (this.peek().kind === TokKind.EOF) {
        this.fail('unterminated architecture ' + name);
      }
      arch.statements.push(this.parseConcurrentStmt());
    }
    this.expectWord('end');
    this.matchWord('architecture');
    if (this.peek().kind === TokKind.IDENT) {
      this.next();
    }
    this.expectSym(';');
    return arch;
  }

  private parseSignalDecls(arch: Architecture): void {
    const start: Token = this.peek();
    this.expectWord('signal');
    const names: string[] = [];
    names.push(this.expectIdent());
    while (this.matchSym(',')) {
      names.push(this.expectIdent());
    }
    this.expectSym(':');
    const type: TypeInfo = this.parseType();
    let init: Expr | null = null;
    if (this.matchSym(':=')) {
      init = this.parseExpr();
    }
    this.expectSym(';');
    for (let i = 0; i < names.length; i++) {
      arch.signals.push(new SignalDecl(names[i], type.type, type.range, init, start.line));
    }
  }

  private parseConstantDecls(arch: Architecture): void {
    const start: Token = this.peek();
    this.expectWord('constant');
    const names: string[] = [];
    names.push(this.expectIdent());
    while (this.matchSym(',')) {
      names.push(this.expectIdent());
    }
    this.expectSym(':');
    const type: TypeInfo = this.parseType();
    if (!this.matchSym(':=')) {
      this.fail('constant declaration requires \':=\' value');
    }
    const value: Expr = this.parseExpr();
    this.expectSym(';');
    for (let i = 0; i < names.length; i++) {
      arch.constants.push(new ConstantDecl(names[i], type.type, type.range, value, start.line));
    }
  }

  private parseComponentDecl(): ComponentDecl {
    const start: Token = this.peek();
    this.expectWord('component');
    const name: string = this.expectIdent();
    this.matchWord('is');
    const generics: GenericDecl[] = [];
    const ports: Port[] = [];
    while (!this.isWord('end')) {
      if (this.peek().kind === TokKind.EOF) {
        this.fail('unterminated component declaration ' + name);
      }
      if (this.isWord('generic')) {
        const g: GenericDecl[] = this.parseGenericClause();
        for (let i = 0; i < g.length; i++) {
          generics.push(g[i]);
        }
      } else if (this.isWord('port')) {
        const p: Port[] = this.parsePortClause();
        for (let i = 0; i < p.length; i++) {
          ports.push(p[i]);
        }
      } else {
        this.fail('unsupported component declaration item: \''
          + Parser.describe(this.peek()) + '\'');
      }
    }
    this.expectWord('end');
    this.matchWord('component');
    if (this.peek().kind === TokKind.IDENT) {
      this.next();
    }
    this.expectSym(';');
    return new ComponentDecl(name, generics, ports, start.line);
  }

  private parseConcurrentStmt(): Stmt {
    if (this.isWord('with')) {
      return this.parseSelectedAssignment();
    }
    if (this.isWord('process')) {
      return this.parseProcess(null);
    }
    if (this.peek().kind === TokKind.IDENT && this.peekAhead(1).isSym(':')) {
      const labelTok: Token = this.next();
      this.next();
      if (this.isWord('process')) {
        return this.parseProcess(labelTok.text);
      }
      return this.parseInstance(labelTok);
    }
    if (this.isWord('assert') || this.isWord('if') || this.isWord('for')
      || this.isWord('case') || this.isWord('block')) {
      this.fail('unsupported concurrent statement: \'' + Parser.describe(this.peek()) + '\'');
    }
    const start: Token = this.peek();
    const target: Target = this.parseTarget();
    this.expectSym('<=');
    const stmt: Stmt = new Stmt();
    stmt.kind = StmtKind.CONDITIONAL_ASSIGN;
    stmt.line = start.line;
    stmt.target = target;
    stmt.arms = [];
    let value: Expr = this.parseExpr();
    let condition: Expr | null = null;
    if (this.isWord('when')) {
      this.next();
      condition = this.parseExpr();
    }
    stmt.arms.push(Parser.makeCondArm(value, condition, start.line));
    while (condition !== null && this.isWord('else')) {
      this.next();
      value = this.parseExpr();
      condition = null;
      if (this.isWord('when')) {
        this.next();
        condition = this.parseExpr();
      }
      stmt.arms.push(Parser.makeCondArm(value, condition, start.line));
    }
    this.expectSym(';');
    return stmt;
  }

  private static makeCondArm(value: Expr, condition: Expr | null, line: number): AssignArm {
    const arm: AssignArm = new AssignArm();
    arm.value = value;
    arm.condition = condition;
    arm.line = line;
    return arm;
  }

  private parseSelectedAssignment(): Stmt {
    const start: Token = this.peek();
    this.expectWord('with');
    const selector: Expr = this.parseExpr();
    this.expectWord('select');
    const target: Target = this.parseTarget();
    this.expectSym('<=');
    const stmt: Stmt = new Stmt();
    stmt.kind = StmtKind.SELECTED_ASSIGN;
    stmt.line = start.line;
    stmt.target = target;
    stmt.selector = selector;
    stmt.arms = [];
    while (true) {
      const arm: AssignArm = new AssignArm();
      arm.line = this.peek().line;
      arm.value = this.parseExpr();
      this.expectWord('when');
      if (this.isWord('others')) {
        this.next();
        arm.others = true;
      } else {
        arm.choices = [];
        while (true) {
          arm.choices.push(this.parseChoiceLiteral());
          if (this.matchSym('|')) {
            continue;
          }
          break;
        }
      }
      stmt.arms.push(arm);
      if (this.matchSym(',')) {
        continue;
      }
      break;
    }
    this.expectSym(';');
    return stmt;
  }

  private parseChoiceLiteral(): Expr {
    const t: Token = this.peek();
    const e: Expr = this.parsePrimary();
    if (e.kind !== ExprKind.BIT && e.kind !== ExprKind.STRING && e.kind !== ExprKind.HEX
      && e.kind !== ExprKind.INT) {
      throw new ParseError(t.line, t.column, 'selected assignment choice must be a literal');
    }
    return e;
  }

  private parseTarget(): Target {
    const t: Token = this.peek();
    const name: string = this.expectIdent();
    const target: Target = new Target();
    target.name = name;
    target.line = t.line;
    if (this.matchSym('(')) {
      const first: number = this.expectInt();
      if (this.isWord('downto') || this.isWord('to')) {
        target.kind = TargetKind.SLICE;
        target.downto = this.next().text === 'downto';
        target.left = first;
        target.right = this.expectInt();
        if (target.left < 0 || target.right < 0) {
          throw new ParseError(t.line, t.column, 'negative slice bound');
        }
        this.expectSym(')');
      } else {
        target.kind = TargetKind.BIT;
        target.index = first;
        this.expectSym(')');
      }
    } else {
      target.kind = TargetKind.WHOLE;
    }
    return target;
  }

  private parseProcess(label: string | null): Stmt {
    const start: Token = this.peek();
    this.expectWord('process');
    const stmt: Stmt = new Stmt();
    stmt.kind = StmtKind.PROCESS;
    stmt.line = start.line;
    stmt.label = label;
    stmt.sensitivity = [];
    if (this.matchSym('(')) {
      if (!this.peek().isSym(')')) {
        while (true) {
          stmt.sensitivity.push(this.expectIdent());
          if (!this.matchSym(',')) {
            break;
          }
        }
      }
      this.expectSym(')');
    }
    this.matchWord('is');
    if (!this.isWord('begin')) {
      this.fail('unsupported process declaration (variables/constants in process): \''
        + Parser.describe(this.peek()) + '\'');
    }
    this.expectWord('begin');
    if (!this.isWord('if')) {
      this.fail('unsupported process: only clocked if rising_edge(clk) is supported');
    }
    this.next();
    const edge: string | null = this.tryParseRisingEdge();
    if (edge !== null) {
      this.expectWord('then');
      stmt.clock = edge;
      stmt.clockBody = this.parseSeqBody();
      this.expectWord('end');
      this.expectWord('if');
      this.expectSym(';');
    } else {
      stmt.asyncResetCondition = this.parseExpr();
      this.expectWord('then');
      stmt.resetBody = this.parseSeqBody();
      this.expectWord('elsif');
      const edge2: string | null = this.tryParseRisingEdge();
      if (edge2 === null) {
        this.fail('unsupported process: elsif must be rising_edge(clk) or clk\'event');
      }
      stmt.clock = edge2 === null ? '' : edge2;
      this.expectWord('then');
      stmt.clockBody = this.parseSeqBody();
      this.expectWord('end');
      this.expectWord('if');
      this.expectSym(';');
    }
    this.expectWord('end');
    this.matchWord('process');
    if (this.peek().kind === TokKind.IDENT) {
      this.next();
    }
    this.expectSym(';');
    return stmt;
  }

  private tryParseRisingEdge(): string | null {
    const save: number = this.pos;
    if (this.isWord('rising_edge')) {
      this.next();
      if (!this.matchSym('(') || this.peek().kind !== TokKind.IDENT) {
        this.pos = save;
        return null;
      }
      const clk: string = this.next().text;
      if (!this.matchSym(')')) {
        this.pos = save;
        return null;
      }
      return clk;
    }
    if (this.peek().kind === TokKind.IDENT && this.peekAhead(1).isSym('\'')
      && this.peekAhead(2).isWord('event')) {
      const clk: string = this.next().text;
      this.next();
      this.next();
      if (this.isWord('and')) {
        if (this.peekAhead(1).kind === TokKind.IDENT && this.peekAhead(2).isSym('=')
          && this.peekAhead(3).kind === TokKind.CHAR) {
          const c2: string = this.peekAhead(1).text;
          const bit: string = this.peekAhead(3).text;
          if (c2 !== clk || bit !== '1') {
            this.pos = save;
            return null;
          }
          this.next();
          this.next();
          this.next();
          this.next();
        } else {
          this.pos = save;
          return null;
        }
      }
      return clk;
    }
    if (this.peek().kind === TokKind.IDENT && this.peekAhead(1).isSym('=')
      && this.peekAhead(2).kind === TokKind.CHAR && this.peekAhead(3).isWord('and')
      && this.peekAhead(4).kind === TokKind.IDENT && this.peekAhead(5).isSym('\'')
      && this.peekAhead(6).isWord('event')) {
      const clk: string = this.peek().text;
      const bit: string = this.peekAhead(2).text;
      const clk2: string = this.peekAhead(4).text;
      if (bit === '1' && clk2 === clk) {
        for (let i = 0; i < 7; i++) {
          this.next();
        }
        return clk;
      }
    }
    this.pos = save;
    return null;
  }

  private parseSeqBody(): SeqStmt[] {
    const out: SeqStmt[] = [];
    while (this.peek().kind !== TokKind.EOF && !this.isWord('end')
      && !this.isWord('elsif') && !this.isWord('else')) {
      if (this.isWord('null')) {
        this.next();
        this.expectSym(';');
        continue;
      }
      if (this.isWord('if')) {
        const t: Token = this.next();
        const s: SeqStmt = new SeqStmt();
        s.kind = SeqKind.IF;
        s.line = t.line;
        s.condition = this.parseExpr();
        this.expectWord('then');
        s.thenBody = this.parseSeqBody();
        if (this.isWord('elsif')) {
          this.fail('unsupported elsif in sequential if');
        }
        if (this.isWord('else')) {
          this.next();
          s.elseBody = this.parseSeqBody();
        }
        this.expectWord('end');
        this.expectWord('if');
        this.expectSym(';');
        out.push(s);
        continue;
      }
      if (this.isWord('for') || this.isWord('while') || this.isWord('case')
        || this.isWord('loop')) {
        this.fail('unsupported sequential statement: \'' + Parser.describe(this.peek()) + '\'');
      }
      if (this.peek().kind !== TokKind.IDENT) {
        this.fail('expected sequential statement but found \''
          + Parser.describe(this.peek()) + '\'');
      }
      const t: Token = this.peek();
      const target: Target = this.parseTarget();
      if (this.peek().isSym(':=')) {
        this.fail('unsupported variable assignment \':=\' in process');
      }
      this.expectSym('<=');
      const value: Expr = this.parseExpr();
      this.expectSym(';');
      const s: SeqStmt = new SeqStmt();
      s.kind = SeqKind.ASSIGN;
      s.line = t.line;
      s.target = target;
      s.value = value;
      out.push(s);
    }
    return out;
  }

  private parseInstance(labelTok: Token): Stmt {
    const stmt: Stmt = new Stmt();
    stmt.kind = StmtKind.INSTANCE;
    stmt.line = labelTok.line;
    stmt.label = labelTok.text;
    stmt.componentName = this.expectIdent();
    if (this.isWord('generic')) {
      this.fail('generic map is not supported in component instantiation');
    }
    this.expectWord('port');
    this.expectWord('map');
    this.expectSym('(');
    stmt.portMaps = [];
    if (!this.peek().isSym(')')) {
      while (true) {
        const t: Token = this.peek();
        if (this.peek().kind === TokKind.IDENT && this.peekAhead(1).isSym('=>')) {
          const formal: string = this.next().text;
          this.next();
          const actual: Expr = this.parseExpr();
          stmt.portMaps.push(new PortMap(formal, actual, t.line));
        } else {
          const actual: Expr = this.parseExpr();
          stmt.portMaps.push(new PortMap(null, actual, t.line));
        }
        if (!this.matchSym(',')) {
          break;
        }
      }
    }
    this.expectSym(')');
    this.expectSym(';');
    return stmt;
  }

  private parseExpr(): Expr {
    return this.parseLogical();
  }

  private parseLogical(): Expr {
    let left: Expr = this.parseRelational();
    while (this.peek().kind === TokKind.IDENT) {
      const op: string = this.peek().text;
      if (op !== 'and' && op !== 'or' && op !== 'xor' && op !== 'nand' && op !== 'nor'
        && op !== 'xnor') {
        break;
      }
      const t: Token = this.next();
      const right: Expr = this.parseRelational();
      left = Expr.binary(op, left, right, t.line);
    }
    return left;
  }

  private parseRelational(): Expr {
    let left: Expr = this.parseConcat();
    if (this.peek().isSym('=') || this.peek().isSym('/=')) {
      const t: Token = this.next();
      const right: Expr = this.parseConcat();
      left = Expr.binary(t.text, left, right, t.line);
    } else if (this.peek().isSym('<') || this.peek().isSym('>') || this.peek().isSym('<=')
      || this.peek().isSym('>=')) {
      this.fail('unsupported relational operator: \'' + this.peek().text + '\'');
    }
    return left;
  }

  private parseConcat(): Expr {
    let left: Expr = this.parseUnary();
    while (this.peek().isSym('&')) {
      const t: Token = this.next();
      const right: Expr = this.parseUnary();
      left = Expr.binary('&', left, right, t.line);
    }
    return left;
  }

  private parseUnary(): Expr {
    if (this.isWord('not')) {
      const t: Token = this.next();
      const operand: Expr = this.parseUnary();
      return Expr.unary('not', operand, t.line);
    }
    if (this.peek().isSym('-')) {
      this.fail('unsupported unary operator \'-\'');
    }
    if (this.peek().isSym('+')) {
      this.fail('unsupported unary operator \'+\'');
    }
    return this.parsePrimary();
  }

  private parsePrimary(): Expr {
    const t: Token = this.peek();
    if (this.matchSym('(')) {
      const inner: Expr = this.parseExpr();
      this.expectSym(')');
      return inner;
    }
    if (t.kind === TokKind.CHAR) {
      this.next();
      return Expr.bit(t.text, t.line);
    }
    if (t.kind === TokKind.STRING) {
      this.next();
      if (t.text.length > MAX_WIDTH) {
        throw new ParseError(t.line, t.column,
          'string literal wider than ' + MAX_WIDTH + ' bits');
      }
      for (let i = 0; i < t.text.length; i++) {
        const c: string = t.text.charAt(i).toLowerCase();
        if (c !== '0' && c !== '1' && c !== 'x' && c !== 'z' && c !== 'u' && c !== '-'
          && c !== 'w' && c !== 'l' && c !== 'h') {
          throw new ParseError(t.line, t.column,
            'invalid character in bit string literal: \'' + c + '\'');
        }
      }
      return Expr.string(t.text, t.line);
    }
    if (t.kind === TokKind.NUMBER) {
      this.next();
      return Expr.integer(this.parseIntToken(t), t.line);
    }
    if (t.kind === TokKind.IDENT) {
      if ((t.text === 'x' || t.text === 'b' || t.text === 'o')
        && this.peekAhead(1).kind === TokKind.STRING) {
        this.next();
        const s: Token = this.next();
        if (t.text === 'o') {
          throw new ParseError(t.line, t.column, 'unsupported octal bit string literal');
        }
        if (t.text === 'b') {
          return Expr.string(s.text, t.line);
        }
        if (s.text.length === 0 || s.text.length * 4 > MAX_WIDTH) {
          throw new ParseError(s.line, s.column, 'invalid hex literal width');
        }
        for (let i = 0; i < s.text.length; i++) {
          if (hexDigit(s.text.charAt(i)) < 0) {
            throw new ParseError(s.line, s.column,
              'invalid hex literal digit: \'' + s.text.charAt(i) + '\'');
          }
        }
        return Expr.hex(s.text, t.line);
      }
      this.next();
      if (this.matchSym('(')) {
        const first: number = this.expectInt();
        if (this.isWord('downto') || this.isWord('to')) {
          const downto: boolean = this.next().text === 'downto';
          const second: number = this.expectInt();
          this.expectSym(')');
          return Expr.sliceOf(t.text, first, second, downto, t.line);
        }
        if (this.peek().kind === TokKind.SYMBOL && this.peek().isSym(')')) {
          this.expectSym(')');
          return Expr.indexOf(t.text, first, t.line);
        }
        throw new ParseError(t.line, t.column,
          'unsupported dynamic index or range expression on \'' + t.text + '\'');
      }
      return Expr.ident(t.text, t.line);
    }
    throw new ParseError(t.line, t.column,
      'unexpected token in expression: \'' + Parser.describe(t) + '\'');
  }
}

/* -------------------------------------------------------------------------- */
/* Serializer / generator                                                     */
/* -------------------------------------------------------------------------- */

class Generator {
  static prettyPrint(model: VhdlModel): string {
    let sb: string = 'library ieee;\nuse ieee.std_logic_1164.all;\n';
    for (let i = 0; i < model.entities.length; i++) {
      sb += '\n';
      sb += Generator.entityText(model.entities[i]);
    }
    for (let i = 0; i < model.architectures.length; i++) {
      sb += '\n';
      sb += Generator.architectureText(model.architectures[i]);
    }
    return sb;
  }

  private static entityText(e: Entity): string {
    let sb: string = 'entity ' + e.name + ' is\n';
    if (e.generics.length > 0) {
      sb += '  generic (\n';
      for (let i = 0; i < e.generics.length; i++) {
        const g: GenericDecl = e.generics[i];
        sb += '    ' + g.name + ' : ' + g.typeName;
        if (g.defaultValue !== null) {
          sb += ' := ' + Generator.exprText(g.defaultValue);
        }
        sb += i + 1 < e.generics.length ? ';\n' : '\n';
      }
      sb += '  );\n';
    }
    if (e.ports.length > 0) {
      sb += '  port (\n';
      for (let i = 0; i < e.ports.length; i++) {
        sb += '    ' + Generator.portText(e.ports[i]);
        sb += i + 1 < e.ports.length ? ';\n' : '\n';
      }
      sb += '  );\n';
    }
    sb += 'end entity ' + e.name + ';\n';
    return sb;
  }

  private static architectureText(a: Architecture): string {
    let sb: string = 'architecture ' + a.name + ' of ' + a.entityName + ' is\n';
    for (let i = 0; i < a.signals.length; i++) {
      const s: SignalDecl = a.signals[i];
      sb += '  signal ' + s.name + ' : ' + Generator.typeText(s.type, s.range);
      if (s.initExpr !== null) {
        sb += ' := ' + Generator.exprText(s.initExpr);
      }
      sb += ';\n';
    }
    for (let i = 0; i < a.constants.length; i++) {
      const c: ConstantDecl = a.constants[i];
      sb += '  constant ' + c.name + ' : ' + Generator.typeText(c.type, c.range)
        + ' := ' + Generator.exprText(c.value) + ';\n';
    }
    for (let ci = 0; ci < a.components.length; ci++) {
      const comp: ComponentDecl = a.components[ci];
      sb += '  component ' + comp.name + '\n';
      if (comp.generics.length > 0) {
        sb += '    generic (\n';
        for (let i = 0; i < comp.generics.length; i++) {
          const g: GenericDecl = comp.generics[i];
          sb += '      ' + g.name + ' : ' + g.typeName;
          if (g.defaultValue !== null) {
            sb += ' := ' + Generator.exprText(g.defaultValue);
          }
          sb += i + 1 < comp.generics.length ? ';\n' : '\n';
        }
        sb += '    );\n';
      }
      if (comp.ports.length > 0) {
        sb += '    port (\n';
        for (let i = 0; i < comp.ports.length; i++) {
          sb += '      ' + Generator.portText(comp.ports[i]);
          sb += i + 1 < comp.ports.length ? ';\n' : '\n';
        }
        sb += '    );\n';
      }
      sb += '  end component;\n';
    }
    sb += 'begin\n';
    for (let i = 0; i < a.statements.length; i++) {
      sb += Generator.stmtText(a.statements[i], '  ');
    }
    sb += 'end architecture ' + a.name + ';\n';
    return sb;
  }

  private static stmtText(stmt: Stmt, indent: string): string {
    let sb: string = '';
    if (stmt.kind === StmtKind.CONDITIONAL_ASSIGN) {
      sb += indent + Generator.targetText(stmt.target) + ' <= ';
      for (let i = 0; i < stmt.arms.length; i++) {
        const arm: AssignArm = stmt.arms[i];
        if (i > 0) {
          sb += ' else ';
        }
        sb += Generator.exprText(arm.value);
        if (arm.condition !== null) {
          sb += ' when ' + Generator.exprText(arm.condition);
        }
      }
      sb += ';\n';
    } else if (stmt.kind === StmtKind.SELECTED_ASSIGN) {
      const sel: Expr = stmt.selector === null ? new Expr() : stmt.selector;
      sb += indent + 'with ' + Generator.exprText(sel) + ' select '
        + Generator.targetText(stmt.target) + ' <= ';
      for (let i = 0; i < stmt.arms.length; i++) {
        const arm: AssignArm = stmt.arms[i];
        if (i > 0) {
          sb += ', ';
        }
        sb += Generator.exprText(arm.value) + ' when ';
        if (arm.others) {
          sb += 'others';
        } else {
          for (let j = 0; j < arm.choices.length; j++) {
            if (j > 0) {
              sb += ' | ';
            }
            sb += Generator.exprText(arm.choices[j]);
          }
        }
      }
      sb += ';\n';
    } else if (stmt.kind === StmtKind.INSTANCE) {
      sb += indent;
      if (stmt.label !== null) {
        sb += stmt.label + ' : ';
      }
      sb += stmt.componentName + ' port map (';
      for (let i = 0; i < stmt.portMaps.length; i++) {
        const pm: PortMap = stmt.portMaps[i];
        if (i > 0) {
          sb += ', ';
        }
        if (pm.formal !== null) {
          sb += pm.formal + ' => ';
        }
        sb += Generator.exprText(pm.actual);
      }
      sb += ');\n';
    } else if (stmt.kind === StmtKind.PROCESS) {
      sb += indent;
      if (stmt.label !== null) {
        sb += stmt.label + ' : ';
      }
      sb += 'process(';
      if (stmt.sensitivity.length > 0) {
        for (let i = 0; i < stmt.sensitivity.length; i++) {
          if (i > 0) {
            sb += ', ';
          }
          sb += stmt.sensitivity[i];
        }
      } else if (stmt.clock.length > 0) {
        sb += stmt.clock;
      }
      sb += ')\n' + indent + 'begin\n';
      const inner: string = indent + '  ';
      if (stmt.asyncResetCondition !== null) {
        sb += inner + 'if ' + Generator.exprText(stmt.asyncResetCondition) + ' then\n';
        sb += Generator.seqBodyText(stmt.resetBody, inner + '  ');
        sb += inner + 'elsif rising_edge(' + stmt.clock + ') then\n';
        sb += Generator.seqBodyText(stmt.clockBody, inner + '  ');
      } else {
        sb += inner + 'if rising_edge(' + stmt.clock + ') then\n';
        sb += Generator.seqBodyText(stmt.clockBody, inner + '  ');
      }
      sb += inner + 'end if;\n';
      sb += indent + 'end process;\n';
    }
    return sb;
  }

  private static seqBodyText(body: SeqStmt[], indent: string): string {
    let sb: string = '';
    for (let i = 0; i < body.length; i++) {
      const s: SeqStmt = body[i];
      if (s.kind === SeqKind.ASSIGN) {
        sb += indent + Generator.targetText(s.target) + ' <= '
          + Generator.exprText(s.value) + ';\n';
      } else {
        const cond: Expr = s.condition === null ? new Expr() : s.condition;
        sb += indent + 'if ' + Generator.exprText(cond) + ' then\n';
        sb += Generator.seqBodyText(s.thenBody, indent + '  ');
        if (s.elseBody.length > 0) {
          sb += indent + 'else\n';
          sb += Generator.seqBodyText(s.elseBody, indent + '  ');
        }
        sb += indent + 'end if;\n';
      }
    }
    return sb;
  }

  static typeText(type: PortType, range: Range): string {
    if (type === PortType.STD_LOGIC) {
      return 'std_logic';
    }
    if (type === PortType.STD_ULOGIC) {
      return 'std_ulogic';
    }
    const base: string = type === PortType.STD_LOGIC_VECTOR ? 'std_logic_vector'
      : 'std_ulogic_vector';
    return base + '(' + range.text() + ')';
  }

  static portText(p: Port): string {
    return p.name + ' : ' + Generator.directionText(p.direction) + ' '
      + Generator.typeText(p.type, p.range);
  }

  static directionText(d: Direction): string {
    if (d === Direction.IN) {
      return 'in';
    }
    if (d === Direction.OUT) {
      return 'out';
    }
    return 'inout';
  }

  static targetText(t: Target): string {
    if (t.kind === TargetKind.WHOLE) {
      return t.name;
    }
    if (t.kind === TargetKind.BIT) {
      return t.name + '(' + t.index + ')';
    }
    return t.name + '(' + t.left + (t.downto ? ' downto ' : ' to ') + t.right + ')';
  }

  static exprText(e: Expr): string {
    if (e.kind === ExprKind.BIT) {
      return '\'' + e.text + '\'';
    }
    if (e.kind === ExprKind.STRING) {
      return '"' + e.text + '"';
    }
    if (e.kind === ExprKind.HEX) {
      return 'x"' + e.text + '"';
    }
    if (e.kind === ExprKind.INT) {
      return String(e.intValue);
    }
    if (e.kind === ExprKind.IDENT) {
      return e.name;
    }
    if (e.kind === ExprKind.INDEX) {
      return e.name + '(' + e.index + ')';
    }
    if (e.kind === ExprKind.SLICE) {
      return e.name + '(' + e.sliceLeft + (e.downto ? ' downto ' : ' to ')
        + e.sliceRight + ')';
    }
    if (e.kind === ExprKind.UNARY) {
      const operand: Expr = requireExpr(e.left);
      const inner: string = Generator.exprText(operand);
      if (operand.kind === ExprKind.BINARY || operand.kind === ExprKind.UNARY) {
        return 'not (' + inner + ')';
      }
      return 'not ' + inner;
    }
    if (e.kind === ExprKind.BINARY) {
      const left: Expr = requireExpr(e.left);
      const right: Expr = requireExpr(e.right);
      let l: string = Generator.exprText(left);
      let r: string = Generator.exprText(right);
      if (left.kind === ExprKind.BINARY) {
        l = '(' + l + ')';
      }
      if (right.kind === ExprKind.BINARY) {
        r = '(' + r + ')';
      }
      return l + ' ' + e.name + ' ' + r;
    }
    return '';
  }
}

/* -------------------------------------------------------------------------- */
/* Validator                                                                  */
/* -------------------------------------------------------------------------- */

class Validator {
  private out: Diagnostic[] = [];

  static validate(model: VhdlModel | null): Diagnostic[] {
    const v: Validator = new Validator();
    if (model === null) {
      v.add(0, true, 'model is null');
      return v.out;
    }
    const entityNames: Set<string> = new Set<string>();
    for (let i = 0; i < model.entities.length; i++) {
      const e: Entity = model.entities[i];
      if (entityNames.has(e.name)) {
        v.add(e.line, true, 'duplicate entity declaration: ' + e.name);
      }
      entityNames.add(e.name);
      v.checkPorts(e.ports, 'entity ' + e.name);
    }
    const keys: Set<string> = new Set<string>();
    for (let i = 0; i < model.architectures.length; i++) {
      const a: Architecture = model.architectures[i];
      const key: string = a.entityName + '.' + a.name;
      if (keys.has(key)) {
        v.add(a.line, true, 'duplicate architecture ' + a.name + ' of ' + a.entityName);
      }
      keys.add(key);
      v.validateArchitecture(model, a);
    }
    return v.out;
  }

  private checkPorts(ports: Port[], where: string): void {
    const names: Set<string> = new Set<string>();
    for (let i = 0; i < ports.length; i++) {
      const p: Port = ports[i];
      if (names.has(p.name)) {
        this.add(p.line, true, 'duplicate port \'' + p.name + '\' in ' + where);
      }
      names.add(p.name);
    }
  }

  private validateArchitecture(model: VhdlModel, a: Architecture): void {
    const ent: Entity | null = model.entity(a.entityName);
    if (ent === null) {
      this.add(a.line, true, 'architecture ' + a.name + ' references unknown entity: '
        + a.entityName);
    }
    const portMap: Map<string, Port> = new Map<string, Port>();
    if (ent !== null) {
      for (let i = 0; i < ent.ports.length; i++) {
        portMap.set(ent.ports[i].name, ent.ports[i]);
      }
    }
    const ranges: Map<string, Range> = new Map<string, Range>();
    const declared: Set<string> = new Set<string>();
    portMap.forEach((p: Port) => {
      declared.add(p.name);
      ranges.set(p.name, p.range);
    });
    for (let i = 0; i < a.signals.length; i++) {
      const s: SignalDecl = a.signals[i];
      if (declared.has(s.name)) {
        this.add(s.line, true, 'duplicate declaration: ' + s.name);
      }
      declared.add(s.name);
      ranges.set(s.name, s.range);
    }
    for (let i = 0; i < a.constants.length; i++) {
      const c: ConstantDecl = a.constants[i];
      if (declared.has(c.name)) {
        this.add(c.line, true, 'duplicate declaration: ' + c.name);
      }
      declared.add(c.name);
      ranges.set(c.name, c.range);
      this.checkExpr(c.value, declared, ranges);
    }
    const comps: Map<string, ComponentDecl> = new Map<string, ComponentDecl>();
    for (let i = 0; i < a.components.length; i++) {
      const comp: ComponentDecl = a.components[i];
      comps.set(comp.name, comp);
      this.checkPorts(comp.ports, 'component ' + comp.name);
    }
    for (let i = 0; i < a.statements.length; i++) {
      const stmt: Stmt = a.statements[i];
      if (stmt.kind === StmtKind.CONDITIONAL_ASSIGN || stmt.kind === StmtKind.SELECTED_ASSIGN) {
        this.checkTarget(stmt.target, declared, ranges, portMap, stmt.line);
        for (let j = 0; j < stmt.arms.length; j++) {
          const arm: AssignArm = stmt.arms[j];
          this.checkExpr(arm.value, declared, ranges);
          if (arm.condition !== null) {
            this.checkExpr(arm.condition, declared, ranges);
          }
          for (let k = 0; k < arm.choices.length; k++) {
            this.checkExpr(arm.choices[k], declared, ranges);
          }
        }
        if (stmt.selector !== null) {
          this.checkExpr(stmt.selector, declared, ranges);
        }
      } else if (stmt.kind === StmtKind.PROCESS) {
        if (stmt.clock.length === 0) {
          this.add(stmt.line, true, 'process has no rising-edge clock');
        } else if (!declared.has(stmt.clock)) {
          this.add(stmt.line, true, 'clock signal \'' + stmt.clock + '\' is not declared');
        }
        if (stmt.asyncResetCondition !== null) {
          this.checkExpr(stmt.asyncResetCondition, declared, ranges);
        }
        this.checkSeqBody(stmt.resetBody, declared, ranges, portMap);
        this.checkSeqBody(stmt.clockBody, declared, ranges, portMap);
      } else if (stmt.kind === StmtKind.INSTANCE) {
        this.validateInstance(model, stmt, comps, declared, ranges, portMap);
      }
    }
  }

  private validateInstance(model: VhdlModel, stmt: Stmt, comps: Map<string, ComponentDecl>,
    declared: Set<string>, ranges: Map<string, Range>, portMap: Map<string, Port>): void {
    const comp: ComponentDecl | undefined = comps.get(stmt.componentName);
    let ports: Port[];
    if (comp !== undefined) {
      ports = comp.ports;
    } else {
      const e: Entity | null = model.entity(stmt.componentName);
      if (e === null) {
        this.add(stmt.line, true, 'unknown component or entity: ' + stmt.componentName);
        return;
      }
      ports = e.ports;
    }
    const formalMap: Map<string, Port> = new Map<string, Port>();
    for (let i = 0; i < ports.length; i++) {
      formalMap.set(ports[i].name, ports[i]);
    }
    const mapped: Set<string> = new Set<string>();
    let positional: number = 0;
    for (let i = 0; i < stmt.portMaps.length; i++) {
      const pm: PortMap = stmt.portMaps[i];
      let formal: Port | undefined;
      if (pm.formal !== null) {
        formal = formalMap.get(pm.formal);
        if (formal === undefined) {
          this.add(pm.line, true, 'component ' + stmt.componentName + ' has no port \''
            + pm.formal + '\'');
          continue;
        }
      } else {
        if (positional >= ports.length) {
          this.add(pm.line, true, 'too many positional port map associations for '
            + stmt.componentName);
          continue;
        }
        formal = ports[positional];
        positional++;
      }
      if (mapped.has(formal.name)) {
        this.add(pm.line, true, 'port \'' + formal.name + '\' mapped more than once');
      }
      mapped.add(formal.name);
      this.checkExpr(pm.actual, declared, ranges);
      if (formal.direction !== Direction.IN) {
        const t: Target | null = Validator.exprToTarget(pm.actual);
        if (t === null) {
          this.add(pm.line, true, 'actual for output port \'' + formal.name
            + '\' must be a signal name, bit or slice');
        } else {
          this.checkTarget(t, declared, ranges, portMap, pm.line);
        }
      }
    }
    for (let i = 0; i < ports.length; i++) {
      if (!mapped.has(ports[i].name)) {
        this.add(stmt.line, false, 'port \'' + ports[i].name + '\' of ' + stmt.componentName
          + ' is not mapped');
      }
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
    if (e.kind === ExprKind.INDEX) {
      t.name = e.name;
      t.kind = TargetKind.BIT;
      t.index = e.index;
      return t;
    }
    if (e.kind === ExprKind.SLICE) {
      t.name = e.name;
      t.kind = TargetKind.SLICE;
      t.left = e.sliceLeft;
      t.right = e.sliceRight;
      t.downto = e.downto;
      return t;
    }
    return null;
  }

  private checkSeqBody(body: SeqStmt[], declared: Set<string>, ranges: Map<string, Range>,
    portMap: Map<string, Port>): void {
    for (let i = 0; i < body.length; i++) {
      const s: SeqStmt = body[i];
      if (s.kind === SeqKind.ASSIGN) {
        this.checkTarget(s.target, declared, ranges, portMap, s.line);
        this.checkExpr(s.value, declared, ranges);
      } else {
        if (s.condition !== null) {
          this.checkExpr(s.condition, declared, ranges);
        }
        this.checkSeqBody(s.thenBody, declared, ranges, portMap);
        this.checkSeqBody(s.elseBody, declared, ranges, portMap);
      }
    }
  }

  private checkTarget(t: Target, declared: Set<string>, ranges: Map<string, Range>,
    portMap: Map<string, Port>, line: number): void {
    if (!declared.has(t.name)) {
      this.add(t.line > 0 ? t.line : line, true, 'undeclared target: ' + t.name);
      return;
    }
    const p: Port | undefined = portMap.get(t.name);
    if (p !== undefined && p.direction === Direction.IN) {
      this.add(t.line > 0 ? t.line : line, true, 'cannot assign to input port: ' + t.name);
    }
    const range: Range | undefined = ranges.get(t.name);
    if (range !== undefined) {
      if (t.kind === TargetKind.BIT && range.indexToBit(t.index) < 0) {
        this.add(t.line > 0 ? t.line : line, true,
          'bit index ' + t.index + ' out of range for ' + t.name);
      }
      if (t.kind === TargetKind.SLICE) {
        const w: number = t.sliceWidth();
        if (w < 1 || range.indexToBit(t.left) < 0 || range.indexToBit(t.right) < 0) {
          this.add(t.line > 0 ? t.line : line, true, 'slice out of range for ' + t.name);
        }
      }
    }
  }

  private checkExpr(e: Expr, declared: Set<string>, ranges: Map<string, Range>): void {
    if (e.kind === ExprKind.IDENT || e.kind === ExprKind.INDEX || e.kind === ExprKind.SLICE) {
      if (!declared.has(e.name)) {
        this.add(e.line, true, 'undeclared identifier: ' + e.name);
        return;
      }
      const range: Range | undefined = ranges.get(e.name);
      if (e.kind === ExprKind.INDEX && range !== undefined && range.indexToBit(e.index) < 0) {
        this.add(e.line, true, 'bit index ' + e.index + ' out of range for ' + e.name);
      }
      if (e.kind === ExprKind.SLICE && range !== undefined) {
        const w: number = (e.downto ? e.sliceLeft - e.sliceRight : e.sliceRight - e.sliceLeft) + 1;
        if (w < 1 || range.indexToBit(e.sliceLeft) < 0
          || range.indexToBit(e.sliceRight) < 0) {
          this.add(e.line, true, 'slice out of range for ' + e.name);
        }
      }
      return;
    }
    if (e.kind === ExprKind.UNARY) {
      this.checkExpr(requireExpr(e.left), declared, ranges);
      return;
    }
    if (e.kind === ExprKind.BINARY) {
      this.checkExpr(requireExpr(e.left), declared, ranges);
      this.checkExpr(requireExpr(e.right), declared, ranges);
    }
  }

  private add(line: number, error: boolean, message: string): void {
    this.out.push(new Diagnostic(line, 1, error, message));
  }
}

/* -------------------------------------------------------------------------- */
/* Simulator                                                                  */
/* -------------------------------------------------------------------------- */

class SignalMeta {
  name: string;
  range: Range;
  direction: Direction;
  width: number;

  constructor(name: string, range: Range, direction: Direction) {
    this.name = name;
    this.range = range;
    this.direction = direction;
    this.width = range.width();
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

/** Deterministic four-state evaluator for the supported VHDL subset. */
export class VhdlSimulator {
  private model: VhdlModel;
  private entity: Entity;
  private arch: Architecture;
  private meta: Map<string, SignalMeta> = new Map<string, SignalMeta>();
  private regState: Map<string, Value> = new Map<string, Value>();
  private registerTargets: Set<string> = new Set<string>();
  private prevClock: boolean = false;
  private lastError: string = '';

  constructor(model: VhdlModel, entityName: string | null = null) {
    if (model === null) {
      throw new Error('model must not be null');
    }
    this.model = model;
    const diagnostics: Diagnostic[] = Validator.validate(model);
    for (let i = 0; i < diagnostics.length; i++) {
      if (diagnostics[i].error) {
        throw new IllegalArgumentException('invalid VHDL model: ' + diagnostics[i].format());
      }
    }
    let found: Entity | null = entityName === null ? null : model.entity(entityName);
    if (found === null && entityName === null && model.entities.length > 0) {
      found = model.entities[0];
    }
    if (found === null) {
      throw new IllegalArgumentException('entity not found: ' + entityName);
    }
    this.entity = found;
    const arch: Architecture | null = model.architectureFor(found.name);
    if (arch === null) {
      throw new IllegalArgumentException('no architecture found for entity: ' + found.name);
    }
    this.arch = arch;
    for (let i = 0; i < found.ports.length; i++) {
      const p: Port = found.ports[i];
      this.meta.set(p.name, new SignalMeta(p.name, p.range, p.direction));
    }
    for (let i = 0; i < arch.signals.length; i++) {
      const s: SignalDecl = arch.signals[i];
      this.meta.set(s.name, new SignalMeta(s.name, s.range, Direction.OUT));
    }
    for (let i = 0; i < arch.statements.length; i++) {
      const stmt: Stmt = arch.statements[i];
      if (stmt.kind === StmtKind.PROCESS) {
        VhdlSimulator.collectTargets(stmt.resetBody, this.registerTargets);
        VhdlSimulator.collectTargets(stmt.clockBody, this.registerTargets);
      }
    }
    this.registerTargets.forEach((name: string) => {
      const m: SignalMeta | undefined = this.meta.get(name);
      this.regState.set(name, Value.unknown(m === undefined ? 1 : m.width));
    });
  }

  private static collectTargets(body: SeqStmt[], out: Set<string>): void {
    for (let i = 0; i < body.length; i++) {
      const s: SeqStmt = body[i];
      if (s.kind === SeqKind.ASSIGN) {
        out.add(s.target.name);
      } else {
        VhdlSimulator.collectTargets(s.thenBody, out);
        VhdlSimulator.collectTargets(s.elseBody, out);
      }
    }
  }

  vhdlModel(): VhdlModel {
    return this.model;
  }

  entityName(): string {
    return this.entity.name;
  }

  lastErrorMessage(): string {
    return this.lastError;
  }

  isSequential(): boolean {
    return this.registerTargets.size > 0;
  }

  outputPortNames(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.entity.ports.length; i++) {
      const p: Port = this.entity.ports[i];
      if (p.direction !== Direction.IN) {
        out.push(p.name);
      }
    }
    return out;
  }

  inputPortNames(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.entity.ports.length; i++) {
      const p: Port = this.entity.ports[i];
      if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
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
      const m: SignalMeta | undefined = this.meta.get(name);
      this.regState.set(name, Value.unknown(m === undefined ? 1 : m.width));
    });
  }

  evaluate(inputs: Map<string, Value>): Map<string, Value> {
    return this.evaluateInternal(inputs, null, false);
  }

  evaluateClock(inputs: Map<string, Value>, clock: boolean): Map<string, Value> {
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

  private evaluateInternal(inputs: Map<string, Value> | null, state: Map<string, Value> | null,
    clock: boolean): Map<string, Value> {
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
    this.meta.forEach((m: SignalMeta) => {
      const reg: Value | undefined = this.regState.get(m.name);
      env.set(m.name, reg !== undefined ? fit(reg, m.width) : Value.unknown(m.width));
    });
    if (inputs !== null) {
      const lower: Map<string, Value> = new Map<string, Value>();
      inputs.forEach((v: Value, k: string) => {
        lower.set(k.toLowerCase(), v);
      });
      for (let i = 0; i < this.entity.ports.length; i++) {
        const p: Port = this.entity.ports[i];
        if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
          let raw: Value | undefined = inputs.get(p.name);
          if (raw === undefined) {
            raw = lower.get(p.name);
          }
          if (raw !== undefined) {
            env.set(p.name, fit(raw, p.width()));
          }
        }
      }
    }
    for (let i = 0; i < this.arch.constants.length; i++) {
      const c: ConstantDecl = this.arch.constants[i];
      try {
        env.set(c.name, fit(this.evalExpr(c.value, env, this.meta), c.width()));
      } catch (err) {
        const failure: EvalFailure = err as EvalFailure;
        this.lastError = failure.message;
      }
    }
    this.settle(this.arch, env, this.meta, 0);

    const risingEdge: boolean = clock && !this.prevClock;
    let asyncActive: boolean = false;
    for (let i = 0; i < this.arch.statements.length; i++) {
      const stmt: Stmt = this.arch.statements[i];
      if (stmt.kind !== StmtKind.PROCESS || stmt.asyncResetCondition === null) {
        continue;
      }
      let resetNow: boolean = false;
      try {
        resetNow = truthy(this.evalExpr(stmt.asyncResetCondition, env, this.meta));
      } catch (err) {
        const failure: EvalFailure = err as EvalFailure;
        this.lastError = failure.message;
      }
      if (resetNow) {
        asyncActive = true;
        const pending: PendingUpdate[] = [];
        this.collectSeq(stmt.resetBody, env, this.meta, pending);
        this.applyPending(pending, env, this.meta);
      }
    }
    if (asyncActive) {
      this.settle(this.arch, env, this.meta, 0);
    }
    if (risingEdge) {
      for (let i = 0; i < this.arch.statements.length; i++) {
        const stmt: Stmt = this.arch.statements[i];
        if (stmt.kind !== StmtKind.PROCESS) {
          continue;
        }
        if (stmt.asyncResetCondition !== null) {
          let resetNow: boolean = false;
          try {
            resetNow = truthy(this.evalExpr(stmt.asyncResetCondition, env, this.meta));
          } catch (err) {
            const failure: EvalFailure = err as EvalFailure;
            this.lastError = failure.message;
          }
          if (resetNow) {
            continue;
          }
        }
        const pending: PendingUpdate[] = [];
        this.collectSeq(stmt.clockBody, env, this.meta, pending);
        this.applyPending(pending, env, this.meta);
      }
      this.settle(this.arch, env, this.meta, 0);
    }
    this.prevClock = clock;

    const outputs: Map<string, Value> = new Map<string, Value>();
    for (let i = 0; i < this.entity.ports.length; i++) {
      const p: Port = this.entity.ports[i];
      if (p.direction === Direction.IN) {
        continue;
      }
      const v: Value | undefined = env.get(p.name);
      outputs.set(p.name, fit(v === undefined ? Value.unknown(p.width()) : v, p.width()));
    }
    return outputs;
  }

  private collectSeq(body: SeqStmt[], env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>, pending: PendingUpdate[]): void {
    for (let i = 0; i < body.length; i++) {
      const s: SeqStmt = body[i];
      if (s.kind === SeqKind.ASSIGN) {
        try {
          const v: Value = this.evalExpr(s.value, env, metaMap);
          pending.push(new PendingUpdate(s.target, v));
        } catch (err) {
          const failure: EvalFailure = err as EvalFailure;
          this.lastError = failure.message;
        }
      } else {
        let take: boolean = false;
        try {
          const cond: Expr = s.condition === null ? new Expr() : s.condition;
          take = truthy(this.evalExpr(cond, env, metaMap));
        } catch (err) {
          const failure: EvalFailure = err as EvalFailure;
          this.lastError = failure.message;
        }
        if (take) {
          this.collectSeq(s.thenBody, env, metaMap, pending);
        } else {
          this.collectSeq(s.elseBody, env, metaMap, pending);
        }
      }
    }
  }

  private applyPending(pending: PendingUpdate[], env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>): void {
    for (let i = 0; i < pending.length; i++) {
      const p: PendingUpdate = pending[i];
      if (this.applyTarget(p.target, p.value, env, metaMap)) {
        if (this.registerTargets.has(p.target.name)) {
          const updated: Value | undefined = env.get(p.target.name);
          if (updated !== undefined) {
            this.regState.set(p.target.name, updated);
          }
        }
      }
    }
  }

  private settle(a: Architecture, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>, depth: number): void {
    if (depth > 16) {
      this.lastError = 'component instantiation is nested too deeply (cycle?)';
      return;
    }
    const maxIter: number = Math.min(1024, Math.max(32,
      a.statements.length * 8 + env.size * 2));
    for (let iteration = 0; iteration < maxIter; iteration++) {
      let changed: boolean = false;
      for (let i = 0; i < a.statements.length; i++) {
        const stmt: Stmt = a.statements[i];
        if (stmt.kind === StmtKind.PROCESS) {
          continue;
        }
        try {
          if (stmt.kind === StmtKind.CONDITIONAL_ASSIGN) {
            const v: Value | null = this.evalConditional(stmt, env, metaMap);
            if (v !== null && this.applyTarget(stmt.target, v, env, metaMap)) {
              changed = true;
            }
          } else if (stmt.kind === StmtKind.SELECTED_ASSIGN) {
            const v: Value | null = this.evalSelected(stmt, env, metaMap);
            if (v !== null && this.applyTarget(stmt.target, v, env, metaMap)) {
              changed = true;
            }
          } else if (stmt.kind === StmtKind.INSTANCE) {
            if (this.evalInstance(stmt, env, metaMap, depth)) {
              changed = true;
            }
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

  private evalConditional(stmt: Stmt, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>): Value | null {
    for (let i = 0; i < stmt.arms.length; i++) {
      const arm: AssignArm = stmt.arms[i];
      if (arm.condition === null) {
        return this.evalExpr(arm.value, env, metaMap);
      }
      let cond: Value;
      try {
        cond = this.evalExpr(arm.condition, env, metaMap);
      } catch (err) {
        const failure: EvalFailure = err as EvalFailure;
        this.lastError = failure.message;
        continue;
      }
      if (truthy(cond)) {
        return this.evalExpr(arm.value, env, metaMap);
      }
      if (cond.width() === 1 && sigAt(cond, 0) === Sig.UNKNOWN) {
        const targetRange: Range | undefined = this.rangeOfHelper(stmt.target.name, metaMap);
        if (targetRange !== undefined) {
          return Value.unknown(targetRange.width());
        }
      }
    }
    return null;
  }

  private evalSelected(stmt: Stmt, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>): Value | null {
    const selExpr: Expr = stmt.selector === null ? new Expr() : stmt.selector;
    const sel: Value = this.evalExpr(selExpr, env, metaMap);
    for (let i = 0; i < stmt.arms.length; i++) {
      const arm: AssignArm = stmt.arms[i];
      if (arm.others) {
        return this.evalExpr(arm.value, env, metaMap);
      }
      for (let j = 0; j < arm.choices.length; j++) {
        const cv: Value = this.evalExpr(arm.choices[j], env, metaMap);
        const eq: Value = compareEq(sel, cv);
        if (truthy(eq)) {
          return this.evalExpr(arm.value, env, metaMap);
        }
      }
    }
    return null;
  }

  private evalInstance(stmt: Stmt, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>, depth: number): boolean {
    const comp: ComponentDecl | null = this.componentDecl(stmt.componentName);
    const childEntity: Entity | null = this.model.entity(stmt.componentName);
    let ports: Port[];
    if (comp !== null) {
      ports = comp.ports;
    } else if (childEntity !== null) {
      ports = childEntity.ports;
    } else {
      throw new EvalFailure('unknown component or entity: ' + stmt.componentName);
    }
    if (childEntity === null) {
      throw new EvalFailure('component \'' + stmt.componentName
        + '\' has no matching entity declaration to simulate');
    }
    const childArch: Architecture | null = this.model.architectureFor(childEntity.name);
    if (childArch === null) {
      throw new EvalFailure('no architecture for component entity: ' + childEntity.name);
    }
    for (let i = 0; i < childArch.statements.length; i++) {
      if (childArch.statements[i].kind === StmtKind.PROCESS) {
        throw new EvalFailure('sequential component instantiation is not supported: '
          + stmt.componentName);
      }
    }
    const formal: Map<string, Port> = new Map<string, Port>();
    for (let i = 0; i < ports.length; i++) {
      formal.set(ports[i].name, ports[i]);
    }
    const actuals: Map<string, Expr> = new Map<string, Expr>();
    let positional: number = 0;
    for (let i = 0; i < stmt.portMaps.length; i++) {
      const pm: PortMap = stmt.portMaps[i];
      let port: Port | undefined;
      if (pm.formal !== null) {
        port = formal.get(pm.formal);
        if (port === undefined) {
          throw new EvalFailure('component ' + stmt.componentName + ' has no port \''
            + pm.formal + '\'');
        }
      } else {
        if (positional >= ports.length) {
          throw new EvalFailure('too many port map associations for ' + stmt.componentName);
        }
        port = ports[positional];
        positional++;
      }
      actuals.set(port.name, pm.actual);
    }
    const childInputs: Map<string, Value> = new Map<string, Value>();
    for (let i = 0; i < ports.length; i++) {
      const p: Port = ports[i];
      if (p.direction === Direction.IN || p.direction === Direction.INOUT) {
        const actual: Expr | undefined = actuals.get(p.name);
        let v: Value = Value.unknown(p.width());
        if (actual !== undefined) {
          v = fit(this.evalExpr(actual, env, metaMap), p.width());
        }
        childInputs.set(p.name, v);
      }
    }
    const childEnv: Map<string, Value> = new Map<string, Value>();
    const childMeta: Map<string, SignalMeta> = new Map<string, SignalMeta>();
    for (let i = 0; i < childEntity.ports.length; i++) {
      const p: Port = childEntity.ports[i];
      childMeta.set(p.name, new SignalMeta(p.name, p.range, p.direction));
      childEnv.set(p.name, Value.unknown(p.width()));
    }
    for (let i = 0; i < childArch.signals.length; i++) {
      const s: SignalDecl = childArch.signals[i];
      childMeta.set(s.name, new SignalMeta(s.name, s.range, Direction.OUT));
      childEnv.set(s.name, Value.unknown(s.width()));
    }
    childInputs.forEach((v: Value, k: string) => {
      const m: SignalMeta | undefined = childMeta.get(k);
      childEnv.set(k, m === undefined ? v : fit(v, m.width));
    });
    const childOut: Map<string, Value> = this.evalChild(childEntity, childArch, childEnv,
      childMeta, depth + 1);
    let changed: boolean = false;
    for (let i = 0; i < ports.length; i++) {
      const p: Port = ports[i];
      if (p.direction === Direction.IN) {
        continue;
      }
      const actual: Expr | undefined = actuals.get(p.name);
      if (actual === undefined) {
        continue;
      }
      const t: Target | null = Validator.exprToTarget(actual);
      if (t === null) {
        throw new EvalFailure('output port \'' + p.name
          + '\' actual must be a signal name, bit or slice');
      }
      const v: Value | undefined = childOut.get(p.name);
      if (v !== undefined && this.applyTarget(t, v, env, metaMap)) {
        changed = true;
      }
    }
    return changed;
  }

  private evalChild(ce: Entity, ca: Architecture, env: Map<string, Value>,
    childMeta: Map<string, SignalMeta>, depth: number): Map<string, Value> {
    for (let i = 0; i < ca.constants.length; i++) {
      const c: ConstantDecl = ca.constants[i];
      try {
        env.set(c.name, fit(this.evalExpr(c.value, env, childMeta), c.width()));
      } catch (err) {
        const failure: EvalFailure = err as EvalFailure;
        this.lastError = failure.message;
      }
    }
    this.settle(ca, env, childMeta, depth);
    const out: Map<string, Value> = new Map<string, Value>();
    for (let i = 0; i < ce.ports.length; i++) {
      const p: Port = ce.ports[i];
      if (p.direction === Direction.IN) {
        continue;
      }
      const v: Value | undefined = env.get(p.name);
      out.set(p.name, fit(v === undefined ? Value.unknown(p.width()) : v, p.width()));
    }
    return out;
  }

  private componentDecl(name: string): ComponentDecl | null {
    for (let i = 0; i < this.arch.components.length; i++) {
      const c: ComponentDecl = this.arch.components[i];
      if (c.name.toLowerCase() === name.toLowerCase()) {
        return c;
      }
    }
    return null;
  }

  private rangeOfHelper(name: string, metaMap: Map<string, SignalMeta>): Range | undefined {
    const m: SignalMeta | undefined = metaMap.get(name);
    return m === undefined ? undefined : m.range;
  }

  private evalExpr(e: Expr, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>): Value {
    if (e.kind === ExprKind.BIT) {
      return bitValue(e.text);
    }
    if (e.kind === ExprKind.STRING) {
      const s: string = e.text;
      if (s.length === 0) {
        return Value.NIL;
      }
      const bits: Sig[] = new Array<Sig>(s.length);
      for (let i = 0; i < s.length; i++) {
        bits[i] = charSignal(s.charAt(s.length - 1 - i));
      }
      return valueFromBits(bits);
    }
    if (e.kind === ExprKind.HEX) {
      const s: string = e.text;
      const bits: Sig[] = new Array<Sig>(s.length * 4);
      for (let i = 0; i < s.length; i++) {
        const ch: string = s.charAt(s.length - 1 - i);
        const digit: number = hexDigit(ch);
        for (let b = 0; b < 4; b++) {
          bits[i * 4 + b] = ((digit >> b) & 1) !== 0 ? Sig.ONE : Sig.ZERO;
        }
      }
      return valueFromBits(bits);
    }
    if (e.kind === ExprKind.INT) {
      if (e.intValue < 0) {
        throw new EvalFailure('negative integer literal is not supported');
      }
      let width: number = 1;
      while (width < 32 && (Math.floor(e.intValue / Math.pow(2, width))) !== 0) {
        width++;
      }
      const bits: Sig[] = new Array<Sig>(width);
      for (let i = 0; i < width; i++) {
        bits[i] = (Math.floor(e.intValue / Math.pow(2, i)) % 2) !== 0 ? Sig.ONE : Sig.ZERO;
      }
      return valueFromBits(bits);
    }
    if (e.kind === ExprKind.IDENT) {
      const v: Value | undefined = env.get(e.name);
      if (v === undefined) {
        throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
      }
      return v;
    }
    if (e.kind === ExprKind.INDEX) {
      const v: Value | undefined = env.get(e.name);
      if (v === undefined) {
        throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
      }
      const range: Range | undefined = this.rangeOfHelper(e.name, metaMap);
      if (range === undefined) {
        throw new EvalFailure('no range for signal: ' + e.name);
      }
      const bit: number = range.indexToBit(e.index);
      if (bit < 0 || bit >= v.width()) {
        throw new EvalFailure('bit index ' + e.index + ' out of range for ' + e.name);
      }
      return singleBit(sigAt(v, bit));
    }
    if (e.kind === ExprKind.SLICE) {
      const v: Value | undefined = env.get(e.name);
      if (v === undefined) {
        throw new EvalFailure('evaluation referenced unknown signal: ' + e.name);
      }
      const range: Range | undefined = this.rangeOfHelper(e.name, metaMap);
      if (range === undefined) {
        throw new EvalFailure('no range for signal: ' + e.name);
      }
      const w: number = (e.downto ? e.sliceLeft - e.sliceRight
        : e.sliceRight - e.sliceLeft) + 1;
      if (w < 1 || w > MAX_WIDTH) {
        throw new EvalFailure('invalid slice width on ' + e.name);
      }
      const bits: Sig[] = new Array<Sig>(w);
      for (let i = 0; i < w; i++) {
        const idx: number = e.downto ? e.sliceLeft - i : e.sliceLeft + i;
        const bit: number = range.indexToBit(idx);
        if (bit < 0 || bit >= v.width()) {
          throw new EvalFailure('slice index ' + idx + ' out of range for ' + e.name);
        }
        bits[w - 1 - i] = sigAt(v, bit);
      }
      return valueFromBits(bits);
    }
    if (e.kind === ExprKind.UNARY) {
      if (e.name !== 'not') {
        throw new EvalFailure('unsupported unary operator: ' + e.name);
      }
      return notValue(this.evalExpr(requireExpr(e.left), env, metaMap));
    }
    if (e.kind === ExprKind.BINARY) {
      const l: Value = this.evalExpr(requireExpr(e.left), env, metaMap);
      const r: Value = this.evalExpr(requireExpr(e.right), env, metaMap);
      if (e.name === 'and') {
        return bitwise(l, r, 'and');
      }
      if (e.name === 'or') {
        return bitwise(l, r, 'or');
      }
      if (e.name === 'xor') {
        return bitwise(l, r, 'xor');
      }
      if (e.name === 'nand') {
        return notValue(bitwise(l, r, 'and'));
      }
      if (e.name === 'nor') {
        return notValue(bitwise(l, r, 'or'));
      }
      if (e.name === 'xnor') {
        return notValue(bitwise(l, r, 'xor'));
      }
      if (e.name === '&') {
        return concat(l, r);
      }
      if (e.name === '=') {
        return compareEq(l, r);
      }
      if (e.name === '/=') {
        return notValue(compareEq(l, r));
      }
      throw new EvalFailure('unsupported binary operator: ' + e.name);
    }
    throw new EvalFailure('unsupported expression');
  }

  private applyTarget(t: Target, value: Value, env: Map<string, Value>,
    metaMap: Map<string, SignalMeta>): boolean {
    const m: SignalMeta | undefined = metaMap.get(t.name);
    if (m === undefined) {
      throw new EvalFailure('undeclared target: ' + t.name);
    }
    const cur: Value | undefined = env.get(t.name);
    const current: Value = cur === undefined ? Value.unknown(m.width) : cur;
    let updated: Value;
    if (t.kind === TargetKind.WHOLE) {
      updated = fit(value, m.width);
    } else if (t.kind === TargetKind.BIT) {
      const bit: number = m.range.indexToBit(t.index);
      if (bit < 0) {
        throw new EvalFailure('bit index ' + t.index + ' out of range for ' + t.name);
      }
      const one: Value = fit(value, 1);
      updated = current.set(bit, singleBit(sigAt(one, 0)));
    } else {
      const w: number = t.sliceWidth();
      if (w < 1) {
        throw new EvalFailure('invalid slice width for ' + t.name);
      }
      const fitted: Value = fit(value, w);
      updated = current;
      for (let k = 0; k < w; k++) {
        const idx: number = t.downto ? t.right + k : t.right - k;
        const bit: number = m.range.indexToBit(idx);
        if (bit < 0) {
          throw new EvalFailure('slice index ' + idx + ' out of range for ' + t.name);
        }
        updated = updated.set(bit, singleBit(sigAt(fitted, k)));
      }
    }
    if (!updated.equals(current)) {
      env.set(t.name, updated);
      return true;
    }
    return false;
  }
}

/* -------------------------------------------------------------------------- */
/* Value helpers                                                              */
/* -------------------------------------------------------------------------- */

function sigAt(v: Value, index: number): Sig {
  const b: Value = v.get(index);
  if (b.equals(Value.TRUE)) {
    return Sig.ONE;
  }
  if (b.equals(Value.FALSE)) {
    return Sig.ZERO;
  }
  if (b.equals(Value.ERROR)) {
    return Sig.ERROR;
  }
  return Sig.UNKNOWN;
}

function sigKnown(s: Sig): boolean {
  return s === Sig.ZERO || s === Sig.ONE;
}

function charSignal(c: string): Sig {
  const low: string = c.toLowerCase();
  if (low === '0' || low === 'l') {
    return Sig.ZERO;
  }
  if (low === '1' || low === 'h') {
    return Sig.ONE;
  }
  if (low === 'e') {
    return Sig.ERROR;
  }
  return Sig.UNKNOWN;
}

function bitValue(text: string): Value {
  if (text.length === 0) {
    return Value.UNKNOWN;
  }
  return singleBit(charSignal(text.charAt(0)));
}

function singleBit(s: Sig): Value {
  if (s === Sig.ZERO) {
    return Value.FALSE;
  }
  if (s === Sig.ONE) {
    return Value.TRUE;
  }
  if (s === Sig.ERROR) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function valueFromBits(bits: Sig[]): Value {
  if (bits.length === 0) {
    return Value.NIL;
  }
  return Value.create(bits);
}

function fit(v: Value | null, width: number): Value {
  if (width < 1 || width > MAX_WIDTH) {
    return Value.UNKNOWN;
  }
  const src: Value = v === null ? Value.unknown(width) : v;
  if (src.width() === width) {
    return src;
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i = 0; i < width; i++) {
    bits[i] = i < src.width() ? sigAt(src, i) : Sig.ZERO;
  }
  return valueFromBits(bits);
}

function notValue(v: Value): Value {
  const bits: Sig[] = new Array<Sig>(v.width());
  for (let i = 0; i < v.width(); i++) {
    const s: Sig = sigAt(v, i);
    if (s === Sig.ZERO) {
      bits[i] = Sig.ONE;
    } else if (s === Sig.ONE) {
      bits[i] = Sig.ZERO;
    } else {
      bits[i] = s;
    }
  }
  return valueFromBits(bits);
}

function bitwise(a: Value, b: Value, op: string): Value {
  const width: number = Math.max(a.width(), b.width());
  if (width < 1) {
    return Value.NIL;
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i = 0; i < width; i++) {
    const x: Sig = i < a.width() ? sigAt(a, i) : Sig.ZERO;
    const y: Sig = i < b.width() ? sigAt(b, i) : Sig.ZERO;
    if (op === 'and') {
      if (x === Sig.ZERO || y === Sig.ZERO) {
        bits[i] = Sig.ZERO;
      } else if (x === Sig.ONE && y === Sig.ONE) {
        bits[i] = Sig.ONE;
      } else if (x === Sig.ERROR || y === Sig.ERROR) {
        bits[i] = Sig.ERROR;
      } else {
        bits[i] = Sig.UNKNOWN;
      }
    } else if (op === 'or') {
      if (x === Sig.ONE || y === Sig.ONE) {
        bits[i] = Sig.ONE;
      } else if (x === Sig.ZERO && y === Sig.ZERO) {
        bits[i] = Sig.ZERO;
      } else if (x === Sig.ERROR || y === Sig.ERROR) {
        bits[i] = Sig.ERROR;
      } else {
        bits[i] = Sig.UNKNOWN;
      }
    } else {
      if (x === Sig.ERROR || y === Sig.ERROR) {
        bits[i] = Sig.ERROR;
      } else if (!sigKnown(x) || !sigKnown(y)) {
        bits[i] = Sig.UNKNOWN;
      } else {
        bits[i] = x !== y ? Sig.ONE : Sig.ZERO;
      }
    }
  }
  return valueFromBits(bits);
}

function concat(left: Value, right: Value): Value {
  const width: number = left.width() + right.width();
  if (width > MAX_WIDTH) {
    throw new EvalFailure('concatenation wider than ' + MAX_WIDTH + ' bits');
  }
  if (width === 0) {
    return Value.NIL;
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i = 0; i < right.width(); i++) {
    bits[i] = sigAt(right, i);
  }
  for (let i = 0; i < left.width(); i++) {
    bits[right.width() + i] = sigAt(left, i);
  }
  return valueFromBits(bits);
}

function compareEq(a: Value, b: Value): Value {
  const width: number = Math.max(a.width(), b.width());
  let unknown: boolean = false;
  for (let i = 0; i < width; i++) {
    const x: Sig = i < a.width() ? sigAt(a, i) : Sig.ZERO;
    const y: Sig = i < b.width() ? sigAt(b, i) : Sig.ZERO;
    if (!sigKnown(x) || !sigKnown(y)) {
      unknown = true;
    } else if (x !== y) {
      return Value.FALSE;
    }
  }
  return unknown ? Value.UNKNOWN : Value.TRUE;
}

function truthy(v: Value | null): boolean {
  return v !== null && v.width() === 1 && sigAt(v, 0) === Sig.ONE;
}

/* -------------------------------------------------------------------------- */
/* Public API                                                                 */
/* -------------------------------------------------------------------------- */

export class IllegalArgumentException extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'IllegalArgumentException';
  }
}

export class VhdlCore {
  static parse(text: string | null): VhdlParseResult {
    return new Parser(text === null ? '' : text).parseDesign();
  }

  static validate(model: VhdlModel): Diagnostic[] {
    return Validator.validate(model);
  }

  static toVhdl(model: VhdlModel): string {
    return Generator.prettyPrint(model);
  }

  static template(entityName: string, ports: Port[]): string {
    return Generator.prettyPrint(VhdlCore.templateModel(entityName, ports));
  }

  static templateModel(entityName: string, ports: Port[] | null): VhdlModel {
    const name: string = entityName === null || entityName.trim().length === 0
      ? 'circuit' : entityName.trim().toLowerCase();
    const portList: Port[] = ports === null ? [] : ports;
    const entities: Entity[] = [new Entity(name, [], portList, 1)];
    const arches: Architecture[] = [new Architecture('rtl', name, 1)];
    return new VhdlModel(entities, arches);
  }

  static port(name: string, direction: Direction, width: number): Port {
    const w: number = Math.max(1, Math.min(MAX_WIDTH, width));
    const range: Range = new Range(w - 1, 0, true);
    return new Port(name.toLowerCase(), direction,
      w > 1 ? PortType.STD_LOGIC_VECTOR : PortType.STD_LOGIC, range, 1);
  }

  static simulator(model: VhdlModel): VhdlSimulator {
    return new VhdlSimulator(model);
  }
}
