/**
 * Line-oriented RV32IM assembler for the SoC RISC-V simulator (HarmonyOS core).
 *
 * Syntax mirrors android SocAssembler.java:
 *   - comments: #, ; or //
 *   - labels: name: at start of a line
 *   - literals: decimal, 0x hex, 0b binary, optional sign
 *   - expressions: + - * / % << >> & | ^ ~ ( )
 *   - registers: x0..x31 or ABI names (zero, ra, sp, ..., t6)
 *   - directives: .org .align .word .half .byte .ascii .asciz .space .equ .set
 *   - pseudo-instructions: li la mv nop j jr ret call tail not neg seqz snez sltz sgtz
 *     beqz bnez blez bgez bltz bgtz bgt ble bgtu bleu csrr csrw csrs csrc csrwi csrsi csrci
 *
 * Branch/jal/j targets are absolute addresses; displacements are PC-relative.
 * Loads/stores use offset(base). Instruction addresses must be 4-byte aligned.
 */

import {
  SocFormat,
  SocInstructionInfo,
  SocInstructionSet,
  SOC_OPCODE_AUIPC,
  SOC_OPCODE_BRANCH,
  SOC_OPCODE_JAL,
  SOC_OPCODE_JALR,
  SOC_OPCODE_LOAD,
  SOC_OPCODE_LUI,
  SOC_OPCODE_MISC_MEM,
  SOC_OPCODE_OP,
  SOC_OPCODE_OP_IMM,
  SOC_OPCODE_STORE,
  SOC_OPCODE_SYSTEM
} from './SocInstructionSet';

const MAX_SOURCE_LENGTH: number = 4 * 1024 * 1024;

export class SocDiagnostic {
  readonly line: number;
  readonly column: number;
  readonly message: string;

  constructor(line: number, column: number, message: string) {
    this.line = line;
    this.column = column;
    this.message = message;
  }

  toString(): string {
    return 'line ' + this.line + ':' + this.column + ': ' + this.message;
  }
}

export class SocLineMapEntry {
  readonly line: number;
  readonly address: number;
  readonly length: number;

  constructor(line: number, address: number, length: number) {
    this.line = line;
    this.address = address;
    this.length = length;
  }
}

export class SocAssemblyResult {
  private readonly baseOrigin: number;
  private readonly imageWords: number[];
  private readonly imageBytes: Map<number, number>;
  private readonly labelMap: Map<string, number>;
  private readonly diagnosticList: SocDiagnostic[];
  private readonly sourceMap: SocLineMapEntry[];
  private readonly sourceText: string[];

  constructor(origin: number, words: number[], memoryBytes: Map<number, number>,
    labels: Map<string, number>, errors: SocDiagnostic[], lineMap: SocLineMapEntry[],
    sourceLines: string[]) {
    this.baseOrigin = origin;
    this.imageWords = words;
    this.imageBytes = memoryBytes;
    this.labelMap = labels;
    this.diagnosticList = errors;
    this.sourceMap = lineMap;
    this.sourceText = sourceLines;
  }

  ok(): boolean {
    return this.diagnosticList.length === 0;
  }

  origin(): number {
    return this.baseOrigin;
  }

  words(): number[] {
    return this.imageWords.slice();
  }

  wordCount(): number {
    return this.imageWords.length;
  }

  wordAt(address: number): number {
    const delta: number = address - this.baseOrigin;
    if ((delta & 3) !== 0) {
      return 0;
    }
    const index: number = delta / 4;
    if (index < 0 || index >= this.imageWords.length) {
      return 0;
    }
    return this.imageWords[index];
  }

  memoryBytes(): Map<number, number> {
    return new Map<number, number>(this.imageBytes);
  }

  labels(): Map<string, number> {
    return new Map<string, number>(this.labelMap);
  }

  errors(): SocDiagnostic[] {
    return this.diagnosticList.slice();
  }

  lineMap(): SocLineMapEntry[] {
    return this.sourceMap.slice();
  }

  sourceLines(): string[] {
    return this.sourceText.slice();
  }

  errorSummary(): string {
    const parts: string[] = [];
    for (let i: number = 0; i < this.diagnosticList.length; i++) {
      parts.push(this.diagnosticList[i].toString());
    }
    return parts.join('; ');
  }

  /** CRC-32 (IEEE 802.3) over the emitted word image (little-endian bytes). */
  crc32(): number {
    let crc: number = 0xFFFFFFFF;
    for (let w: number = 0; w < this.imageWords.length; w++) {
      const word: number = this.imageWords[w];
      for (let shift: number = 0; shift < 32; shift += 8) {
        crc = (crc ^ ((word >>> shift) & 0xFF)) >>> 0;
        for (let bit: number = 0; bit < 8; bit++) {
          if ((crc & 1) !== 0) {
            crc = ((crc >>> 1) ^ 0xEDB88320) >>> 0;
          } else {
            crc = crc >>> 1;
          }
        }
      }
    }
    return (~crc) >>> 0;
  }
}

class AsmError extends Error {
  readonly column: number;

  constructor(column: number, message: string) {
    super(message);
    this.column = column;
  }
}

class UnresolvedSymbolError extends Error {
  readonly symbol: string;

  constructor(symbol: string) {
    super(symbol);
    this.symbol = symbol;
  }
}

class ParsedLine {
  labels: string[] = [];
  mnemonic: string = '';
  operands: string[] = [];
}

enum StatementKind {
  INSTRUCTION = 'instruction',
  DIRECTIVE = 'directive'
}

class Statement {
  readonly line: number;
  address: number;
  size: number;
  readonly kind: StatementKind;
  readonly mnemonic: string;
  readonly operands: string[];
  readonly rawLine: string;

  constructor(line: number, address: number, size: number, kind: StatementKind,
    mnemonic: string, operands: string[], rawLine: string) {
    this.line = line;
    this.address = address;
    this.size = size;
    this.kind = kind;
    this.mnemonic = mnemonic;
    this.operands = operands;
    this.rawLine = rawLine;
  }
}

class MemoryOperand {
  readonly offset: string;
  readonly base: string;

  constructor(offset: string, base: string) {
    this.offset = offset;
    this.base = base;
  }
}

function stripComment(line: string): string {
  let inString: boolean = false;
  let inChar: boolean = false;
  for (let i: number = 0; i < line.length; i++) {
    const c: string = line.charAt(i);
    if (inString) {
      if (c === '\\' && i + 1 < line.length) {
        i++;
      } else if (c === '"') {
        inString = false;
      }
      continue;
    }
    if (inChar) {
      if (c === '\\' && i + 1 < line.length) {
        i++;
      } else if (c === '\'') {
        inChar = false;
      }
      continue;
    }
    if (c === '"') {
      inString = true;
    } else if (c === '\'') {
      inChar = true;
    } else if (c === '#' || c === ';') {
      return line.substring(0, i);
    } else if (c === '/' && i + 1 < line.length && line.charAt(i + 1) === '/') {
      return line.substring(0, i);
    }
  }
  return line;
}

function isLabelStart(code: number): boolean {
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
    code === 95 || code === 46 || code === 36;
}

function isLabelChar(code: number): boolean {
  return isLabelStart(code) || (code >= 48 && code <= 57);
}

function labelColonIndex(text: string): number {
  if (text.length === 0 || !isLabelStart(text.charCodeAt(0))) {
    return -1;
  }
  for (let i: number = 1; i < text.length; i++) {
    const c: string = text.charAt(i);
    if (c === ':') {
      return i;
    }
    if (!isLabelChar(text.charCodeAt(i))) {
      return -1;
    }
  }
  return -1;
}

function firstWhitespace(text: string): number {
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code === 32 || code === 9 || code === 13 || code === 10) {
      return i;
    }
  }
  return -1;
}

function parseLine(line: string): ParsedLine {
  const result: ParsedLine = new ParsedLine();
  let rest: string = line.trim();
  while (rest.length > 0) {
    const colon: number = labelColonIndex(rest);
    if (colon <= 0) {
      break;
    }
    result.labels.push(rest.substring(0, colon).trim());
    rest = rest.substring(colon + 1).trim();
  }
  if (rest.length === 0) {
    return result;
  }
  const whitespace: number = firstWhitespace(rest);
  if (whitespace < 0) {
    result.mnemonic = rest;
  } else {
    result.mnemonic = rest.substring(0, whitespace);
    const operandsText: string = rest.substring(whitespace).trim();
    if (operandsText.length > 0) {
      const ops: string[] = splitOperands(operandsText);
      for (let i: number = 0; i < ops.length; i++) {
        result.operands.push(ops[i]);
      }
    }
  }
  return result;
}

function splitOperands(text: string): string[] {
  const result: string[] = [];
  let current: string = '';
  let depth: number = 0;
  let inString: boolean = false;
  let inChar: boolean = false;
  for (let i: number = 0; i < text.length; i++) {
    const c: string = text.charAt(i);
    if (inString) {
      current += c;
      if (c === '\\' && i + 1 < text.length) {
        i++;
        current += text.charAt(i);
      } else if (c === '"') {
        inString = false;
      }
      continue;
    }
    if (inChar) {
      current += c;
      if (c === '\\' && i + 1 < text.length) {
        i++;
        current += text.charAt(i);
      } else if (c === '\'') {
        inChar = false;
      }
      continue;
    }
    if (c === '"') {
      inString = true;
      current += c;
    } else if (c === '\'') {
      inChar = true;
      current += c;
    } else if (c === '(') {
      depth++;
      current += c;
    } else if (c === ')') {
      depth--;
      if (depth < 0) {
        throw new AsmError(i + 1, 'Unmatched \')\'');
      }
      current += c;
    } else if (c === ',' && depth === 0) {
      const operand: string = current.trim();
      if (operand.length === 0) {
        throw new AsmError(i + 1, 'Empty operand');
      }
      result.push(operand);
      current = '';
    } else {
      current += c;
    }
  }
  if (inString || inChar) {
    throw new AsmError(text.length, 'Unterminated string or character literal');
  }
  if (depth !== 0) {
    throw new AsmError(text.length, 'Unmatched \'(\'');
  }
  const operand: string = current.trim();
  if (operand.length > 0) {
    result.push(operand);
  }
  return result;
}

class ExprParser {
  private readonly text: string;
  private readonly labels: Map<string, number>;
  private readonly constants: Map<string, number>;
  private pos: number = 0;

  constructor(text: string, labels: Map<string, number>, constants: Map<string, number>) {
    this.text = text;
    this.labels = labels;
    this.constants = constants;
  }

  parse(): number {
    this.skipSpace();
    if (this.pos >= this.text.length) {
      throw new AsmError(this.pos + 1, 'Expected expression');
    }
    const value: number = this.parseBitOr();
    this.skipSpace();
    if (this.pos < this.text.length) {
      throw new AsmError(this.pos + 1,
        'Unexpected character \'' + this.text.charAt(this.pos) + '\' in expression');
    }
    return value;
  }

  private skipSpace(): void {
    while (this.pos < this.text.length) {
      const code: number = this.text.charCodeAt(this.pos);
      if (code === 32 || code === 9 || code === 13 || code === 10) {
        this.pos++;
      } else {
        break;
      }
    }
  }

  private parseBitOr(): number {
    let value: number = this.parseBitXor();
    while (true) {
      this.skipSpace();
      if (this.pos < this.text.length && this.text.charAt(this.pos) === '|') {
        this.pos++;
        value = (value | this.parseBitXor()) | 0;
      } else {
        return value;
      }
    }
  }

  private parseBitXor(): number {
    let value: number = this.parseBitAnd();
    while (true) {
      this.skipSpace();
      if (this.pos < this.text.length && this.text.charAt(this.pos) === '^') {
        this.pos++;
        value = (value ^ this.parseBitAnd()) | 0;
      } else {
        return value;
      }
    }
  }

  private parseBitAnd(): number {
    let value: number = this.parseShift();
    while (true) {
      this.skipSpace();
      if (this.pos < this.text.length && this.text.charAt(this.pos) === '&') {
        this.pos++;
        value = (value & this.parseShift()) | 0;
      } else {
        return value;
      }
    }
  }

  private parseShift(): number {
    let value: number = this.parseAdd();
    while (true) {
      this.skipSpace();
      if (this.text.startsWith('<<', this.pos)) {
        this.pos += 2;
        const amount: number = this.parseAdd() & 63;
        value = amount >= 32 ? 0 : ((value << amount) | 0);
      } else if (this.text.startsWith('>>', this.pos)) {
        this.pos += 2;
        const amount: number = this.parseAdd() & 63;
        if (amount >= 32) {
          value = value < 0 ? -1 : 0;
        } else {
          value = value >> amount;
        }
      } else {
        return value;
      }
    }
  }

  private parseAdd(): number {
    let value: number = this.parseMul();
    while (true) {
      this.skipSpace();
      if (this.pos < this.text.length && this.text.charAt(this.pos) === '+') {
        this.pos++;
        value = value + this.parseMul();
      } else if (this.pos < this.text.length && this.text.charAt(this.pos) === '-') {
        this.pos++;
        value = value - this.parseMul();
      } else {
        return value;
      }
    }
  }

  private parseMul(): number {
    let value: number = this.parseUnary();
    while (true) {
      this.skipSpace();
      if (this.pos < this.text.length && this.text.charAt(this.pos) === '*') {
        this.pos++;
        value = value * this.parseUnary();
      } else if (this.pos < this.text.length && this.text.charAt(this.pos) === '/') {
        this.pos++;
        const divisor: number = this.parseUnary();
        if (divisor === 0) {
          throw new AsmError(this.pos, 'Division by zero in expression');
        }
        value = Math.trunc(value / divisor);
      } else if (this.pos < this.text.length && this.text.charAt(this.pos) === '%') {
        this.pos++;
        const divisor: number = this.parseUnary();
        if (divisor === 0) {
          throw new AsmError(this.pos, 'Division by zero in expression');
        }
        value = value % divisor;
      } else {
        return value;
      }
    }
  }

  private parseUnary(): number {
    this.skipSpace();
    if (this.pos >= this.text.length) {
      throw new AsmError(this.pos + 1, 'Expected expression');
    }
    const c: string = this.text.charAt(this.pos);
    if (c === '+') {
      this.pos++;
      return this.parseUnary();
    }
    if (c === '-') {
      this.pos++;
      return -this.parseUnary();
    }
    if (c === '~') {
      this.pos++;
      return (~this.parseUnary()) | 0;
    }
    return this.parsePrimary();
  }

  private parsePrimary(): number {
    this.skipSpace();
    if (this.pos >= this.text.length) {
      throw new AsmError(this.pos + 1, 'Expected expression');
    }
    const c: string = this.text.charAt(this.pos);
    if (c === '(') {
      const start: number = this.pos;
      this.pos++;
      const value: number = this.parseBitOr();
      this.skipSpace();
      if (this.pos >= this.text.length || this.text.charAt(this.pos) !== ')') {
        throw new AsmError(start + 1, 'Unmatched \'(\'');
      }
      this.pos++;
      return value;
    }
    const code: number = this.text.charCodeAt(this.pos);
    if (c === '\'') {
      this.pos++;
      if (this.pos >= this.text.length) {
        throw new AsmError(this.pos + 1, 'Unterminated character literal');
      }
      let value: string = this.text.charAt(this.pos);
      this.pos++;
      if (value === '\\') {
        value = this.parseEscape();
      }
      if (this.pos >= this.text.length || this.text.charAt(this.pos) !== '\'') {
        throw new AsmError(this.pos + 1, 'Unterminated character literal');
      }
      this.pos++;
      return value.charCodeAt(0);
    }
    if (code >= 48 && code <= 57) {
      const start: number = this.pos;
      while (this.pos < this.text.length &&
        isLabelChar(this.text.charCodeAt(this.pos))) {
        this.pos++;
      }
      const token: string = this.text.substring(start, this.pos).split('_').join('');
      return this.parseNumber(token, start + 1);
    }
    if (isLabelStart(code) || c === '.') {
      const start: number = this.pos;
      while (this.pos < this.text.length &&
        (isLabelChar(this.text.charCodeAt(this.pos)) || this.text.charAt(this.pos) === '.')) {
        this.pos++;
      }
      const name: string = this.text.substring(start, this.pos);
      const constant: number | undefined = this.constants.get(name);
      if (constant !== undefined) {
        return constant;
      }
      const label: number | undefined = this.labels.get(name);
      if (label !== undefined) {
        return label >>> 0;
      }
      throw new UnresolvedSymbolError(name);
    }
    throw new AsmError(this.pos + 1,
      'Unexpected character \'' + c + '\' in expression');
  }

  private parseEscape(): string {
    if (this.pos >= this.text.length) {
      throw new AsmError(this.pos + 1, 'Bad escape sequence');
    }
    const c: string = this.text.charAt(this.pos);
    this.pos++;
    if (c === 'n') {
      return '\n';
    }
    if (c === 't') {
      return '\t';
    }
    if (c === 'r') {
      return '\r';
    }
    if (c === '0') {
      return '\0';
    }
    if (c === '\\' || c === '\'' || c === '"') {
      return c;
    }
    throw new AsmError(this.pos, 'Unknown escape sequence \'\\' + c + '\'');
  }

  private parseNumber(token: string, column: number): number {
    let radix: number = 10;
    let digits: string = token;
    if (token.startsWith('0x') || token.startsWith('0X')) {
      radix = 16;
      digits = token.substring(2);
    } else if (token.startsWith('0b') || token.startsWith('0B')) {
      radix = 2;
      digits = token.substring(2);
    }
    if (digits.length === 0) {
      throw new AsmError(column, 'Invalid number \'' + token + '\'');
    }
    for (let i: number = 0; i < digits.length; i++) {
      const ch: string = digits.charAt(i).toLowerCase();
      const isDigit: boolean = ch >= '0' && ch <= '9';
      const isValid: boolean = radix === 16 ? (isDigit || (ch >= 'a' && ch <= 'f')) :
        radix === 2 ? (ch === '0' || ch === '1') : isDigit;
      if (!isValid) {
        throw new AsmError(column, 'Invalid number \'' + token + '\'');
      }
    }
    const value: number = Number.parseInt(digits, radix);
    if (!Number.isSafeInteger(value)) {
      throw new AsmError(column, 'Invalid number \'' + token + '\'');
    }
    return value;
  }
}

function evalExpr(expr: string, labels: Map<string, number>,
  constants: Map<string, number>): number {
  try {
    return new ExprParser(expr.trim(), labels, constants).parse();
  } catch (err) {
    if (err instanceof UnresolvedSymbolError) {
      throw new AsmError(1, 'Unknown symbol \'' + err.symbol + '\'');
    }
    const error: AsmError = err as AsmError;
    throw error;
  }
}

function fitsSigned(value: number, bits: number): boolean {
  const min: number = -Math.pow(2, bits - 1);
  const max: number = Math.pow(2, bits - 1) - 1;
  return value >= min && value <= max;
}

function validateLabel(label: string): void {
  if (label.length === 0) {
    throw new AsmError(1, 'Empty label');
  }
  const first: number = label.charCodeAt(0);
  const validFirst: boolean = (first >= 65 && first <= 90) || (first >= 97 && first <= 122) ||
    first === 95 || first === 36;
  if (!validFirst) {
    throw new AsmError(1, 'Invalid label \'' + label + '\'');
  }
  for (let i: number = 1; i < label.length; i++) {
    const code: number = label.charCodeAt(i);
    const valid: boolean = (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) || code === 95 || code === 36;
    if (!valid) {
      throw new AsmError(1, 'Invalid label \'' + label + '\'');
    }
  }
  if (SocInstructionSet.tryParseRegister(label) >= 0 ||
    SocInstructionSet.lookup(label) !== undefined ||
    SocInstructionSet.csrTable().has(label.toLowerCase())) {
    throw new AsmError(1, 'Label \'' + label + '\' conflicts with a register, opcode or CSR name');
  }
}

function parseMemoryOperand(operand: string): MemoryOperand {
  const text: string = operand.trim();
  if (!text.endsWith(')')) {
    throw new AsmError(1, 'Expected memory operand of form offset(base), got \'' + operand + '\'');
  }
  let depth: number = 0;
  let open: number = -1;
  for (let i: number = text.length - 1; i >= 0; i--) {
    const c: string = text.charAt(i);
    if (c === ')') {
      depth++;
    } else if (c === '(') {
      depth--;
      if (depth === 0) {
        open = i;
        break;
      }
    }
  }
  if (open < 0) {
    throw new AsmError(1, 'Unmatched \')\' in memory operand \'' + operand + '\'');
  }
  const baseText: string = text.substring(open + 1, text.length - 1).trim();
  if (SocInstructionSet.tryParseRegister(baseText) < 0) {
    throw new AsmError(1, 'Invalid base register \'' + baseText + '\'');
  }
  const offsetText: string = text.substring(0, open).trim();
  return new MemoryOperand(offsetText.length === 0 ? '0' : offsetText, baseText);
}

function reg(token: string): number {
  const index: number = SocInstructionSet.tryParseRegister(token);
  if (index < 0) {
    throw new AsmError(1, 'Expected register, got \'' + token + '\'');
  }
  return index;
}

function requireOperands(statement: Statement, expected: number): void {
  if (statement.operands.length !== expected) {
    throw new AsmError(1, statement.mnemonic + ' expects ' + expected + ' operand' +
      (expected === 1 ? '' : 's') + ', got ' + statement.operands.length);
  }
}

function instructionSize(mnemonic: string, operands: string[],
  labels: Map<string, number>, constants: Map<string, number>): number {
  const base: SocInstructionInfo | undefined = SocInstructionSet.lookup(mnemonic);
  if (base !== undefined) {
    return 1;
  }
  switch (mnemonic) {
    case 'li': {
      if (operands.length !== 2) {
        throw new AsmError(1, 'li expects 2 operands: rd, imm');
      }
      try {
        const value: number = evalExpr(operands[1], labels, constants);
        return fitsSigned(value, 12) ? 1 : 2;
      } catch (err) {
        const error: AsmError = err as AsmError;
        if (error.message.startsWith('Unknown symbol')) {
          return 2;
        }
        throw error;
      }
    }
    case 'la':
    case 'call':
    case 'tail':
      return 2;
    case 'mv':
    case 'nop':
    case 'j':
    case 'jr':
    case 'ret':
    case 'not':
    case 'neg':
    case 'seqz':
    case 'snez':
    case 'sltz':
    case 'sgtz':
    case 'beqz':
    case 'bnez':
    case 'blez':
    case 'bgez':
    case 'bltz':
    case 'bgtz':
    case 'bgt':
    case 'ble':
    case 'bgtu':
    case 'bleu':
    case 'csrr':
    case 'csrw':
    case 'csrs':
    case 'csrc':
    case 'csrwi':
    case 'csrsi':
    case 'csrci':
      return 1;
    default:
      throw new AsmError(1, 'Unknown instruction or directive \'' + mnemonic + '\'');
  }
}

function decodeString(operand: string, zeroTerminate: boolean): number[] {
  const text: string = operand.trim();
  if (text.length < 2 || text.charAt(0) !== '"' ||
    text.charAt(text.length - 1) !== '"') {
    throw new AsmError(1, 'Expected quoted string, got \'' + operand + '\'');
  }
  const values: number[] = [];
  for (let i: number = 1; i < text.length - 1; i++) {
    let c: string = text.charAt(i);
    if (c === '\\') {
      i++;
      if (i >= text.length - 1) {
        throw new AsmError(1, 'Bad escape in string literal');
      }
      const esc: string = text.charAt(i);
      if (esc === 'n') {
        values.push(10);
      } else if (esc === 't') {
        values.push(9);
      } else if (esc === 'r') {
        values.push(13);
      } else if (esc === '0') {
        values.push(0);
      } else if (esc === '\\') {
        values.push(92);
      } else if (esc === '"') {
        values.push(34);
      } else if (esc === 'x') {
        if (i + 2 >= text.length) {
          throw new AsmError(1, 'Bad \\x escape in string literal');
        }
        const hex: string = text.substring(i + 1, i + 3);
        const parsed: number = Number.parseInt(hex, 16);
        if (!Number.isFinite(parsed) || !/^[0-9a-fA-F]{2}$/.test(hex)) {
          throw new AsmError(1, 'Bad \\x escape in string literal');
        }
        values.push(parsed);
        i += 2;
      } else {
        throw new AsmError(1, 'Unknown escape \'\\' + esc + '\' in string literal');
      }
    } else {
      const code: number = c.charCodeAt(0);
      if (code > 0xFF) {
        throw new AsmError(1, 'Non-byte character in string literal');
      }
      values.push(code);
    }
  }
  if (zeroTerminate) {
    values.push(0);
  }
  return values;
}

function applyDirectivePass1(statement: Statement, address: number,
  labels: Map<string, number>, constants: Map<string, number>): void {
  const operands: string[] = statement.operands;
  switch (statement.mnemonic) {
    case '.org': {
      if (operands.length !== 1) {
        throw new AsmError(1, '.org expects one address expression');
      }
      const value: number = evalExpr(operands[0], labels, constants);
      if (value < 0 || value > 0x7FFFFFFC) {
        throw new AsmError(1, '.org address out of supported range 0..0x7FFFFFFC: ' + value);
      }
      if (value < address) {
        throw new AsmError(1, '.org 0x' + value.toString(16) +
          ' moves backwards from 0x' + address.toString(16));
      }
      statement.address = value;
      statement.size = 0;
      return;
    }
    case '.equ':
    case '.set': {
      if (operands.length !== 2) {
        throw new AsmError(1, statement.mnemonic + ' expects name, value');
      }
      const name: string = operands[0].trim();
      validateLabel(name);
      if (labels.has(name) || constants.has(name)) {
        throw new AsmError(1, 'Duplicate symbol \'' + name + '\'');
      }
      constants.set(name, evalExpr(operands[1], labels, constants));
      statement.size = 0;
      statement.address = address;
      return;
    }
    case '.word':
    case '.half':
    case '.byte': {
      const width: number = statement.mnemonic === '.word' ? 4 :
        (statement.mnemonic === '.half' ? 2 : 1);
      if (operands.length === 0) {
        throw new AsmError(1, statement.mnemonic + ' requires at least one value');
      }
      statement.address = address;
      statement.size = operands.length * width;
      return;
    }
    case '.space': {
      if (operands.length !== 1) {
        throw new AsmError(1, '.space expects one byte count');
      }
      const count: number = evalExpr(operands[0], labels, constants);
      if (count < 0 || count > MAX_SOURCE_LENGTH) {
        throw new AsmError(1, '.space size out of range: ' + count);
      }
      statement.address = address;
      statement.size = count;
      return;
    }
    case '.align': {
      if (operands.length !== 1) {
        throw new AsmError(1, '.align expects a power-of-two exponent');
      }
      const exponent: number = evalExpr(operands[0], labels, constants);
      if (exponent < 0 || exponent > 16) {
        throw new AsmError(1, '.align exponent out of range 0..16: ' + exponent);
      }
      const alignment: number = 1 << exponent;
      const padding: number = (alignment - (address & (alignment - 1))) & (alignment - 1);
      statement.address = address;
      statement.size = padding;
      return;
    }
    case '.ascii':
    case '.asciz': {
      if (operands.length !== 1) {
        throw new AsmError(1, statement.mnemonic + ' expects one quoted string');
      }
      const data: number[] = decodeString(operands[0], statement.mnemonic === '.asciz');
      statement.address = address;
      statement.size = data.length;
      return;
    }
    default:
      throw new AsmError(1, 'Unknown directive \'' + statement.mnemonic + '\'');
  }
}

function emitDirectivePass2(statement: Statement, labels: Map<string, number>,
  constants: Map<string, number>, bytes: Map<number, number>): void {
  const operands: string[] = statement.operands;
  switch (statement.mnemonic) {
    case '.org':
    case '.equ':
    case '.set':
      return;
    case '.word':
    case '.half':
    case '.byte': {
      const width: number = statement.mnemonic === '.word' ? 4 :
        (statement.mnemonic === '.half' ? 2 : 1);
      let offset: number = 0;
      for (let i: number = 0; i < operands.length; i++) {
        const value: number = evalExpr(operands[i], labels, constants);
        const min: number = width === 4 ? -0x80000000 : (width === 2 ? -32768 : -128);
        const max: number = width === 4 ? 0xFFFFFFFF : (width === 2 ? 0xFFFF : 0xFF);
        if (value < min || value > max) {
          throw new AsmError(1, 'Value ' + value + ' does not fit in ' +
            (width * 8) + ' bits: ' + operands[i]);
        }
        for (let b: number = 0; b < width; b++) {
          const shift: number = b * 8;
          const byteValue: number = width === 4 ?
            ((value >>> shift) & 0xFF) : (Math.floor(value / Math.pow(256, b)) & 0xFF);
          bytes.set(statement.address + offset + b, byteValue);
        }
        offset += width;
      }
      return;
    }
    case '.space':
    case '.align': {
      for (let i: number = 0; i < statement.size; i++) {
        bytes.set(statement.address + i, 0);
      }
      return;
    }
    case '.ascii':
    case '.asciz': {
      const data: number[] = decodeString(operands[0], statement.mnemonic === '.asciz');
      for (let i: number = 0; i < data.length; i++) {
        bytes.set(statement.address + i, data[i] & 0xFF);
      }
      return;
    }
    default:
      throw new AsmError(1, 'Unknown directive \'' + statement.mnemonic + '\'');
  }
}

function encodeR(rd: number, rs1: number, rs2: number, funct3: number, funct7: number): number {
  return ((funct7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) |
    ((funct3 & 7) << 12) | ((rd & 0x1F) << 7) | SOC_OPCODE_OP;
}

function encodeRStatement(statement: Statement, funct3: number, funct7: number): number {
  requireOperands(statement, 3);
  const rd: number = reg(statement.operands[0]);
  const rs1: number = reg(statement.operands[1]);
  const rs2: number = reg(statement.operands[2]);
  return encodeR(rd, rs1, rs2, funct3, funct7);
}

function encodeI(rd: number, funct3: number, rs1: number, imm: number, opcode: number,
  what: string): number {
  if (!fitsSigned(imm, 12)) {
    throw new AsmError(1, what + ' ' + imm + ' out of signed 12-bit range');
  }
  return (((imm & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12) |
    ((rd & 0x1F) << 7) | opcode) | 0;
}

function encodeS(rs1: number, rs2: number, funct3: number, imm: number): number {
  if (!fitsSigned(imm, 12)) {
    throw new AsmError(1, 'Store offset ' + imm + ' out of signed 12-bit range');
  }
  const value: number = imm & 0xFFF;
  return (((value >>> 5) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) |
    ((funct3 & 7) << 12) | ((value & 0x1F) << 7) | SOC_OPCODE_STORE) | 0;
}

function encodeB(rs1: number, rs2: number, funct3: number, offset: number): number {
  if ((offset & 1) !== 0) {
    throw new AsmError(1, 'Branch target displacement must be even: ' + offset);
  }
  if (!fitsSigned(offset, 13)) {
    throw new AsmError(1, 'Branch target out of range (+/-4 KiB): ' + offset);
  }
  const value: number = offset & 0x1FFF;
  return ((((value >>> 12) & 1) << 31) |
    (((value >>> 5) & 0x3F) << 25) |
    ((rs2 & 0x1F) << 20) |
    ((rs1 & 0x1F) << 15) |
    ((funct3 & 7) << 12) |
    (((value >>> 1) & 0xF) << 8) |
    (((value >>> 11) & 1) << 7) |
    SOC_OPCODE_BRANCH) | 0;
}

function encodeU(rd: number, imm20: number, opcode: number): number {
  if (imm20 < -524288 || imm20 > 0xFFFFF) {
    throw new AsmError(1, 'U-type immediate ' + imm20 + ' out of 20-bit range');
  }
  return (((imm20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | opcode) | 0;
}

function encodeJ(rd: number, offset: number): number {
  if ((offset & 1) !== 0) {
    throw new AsmError(1, 'Jump target displacement must be even: ' + offset);
  }
  if (!fitsSigned(offset, 21)) {
    throw new AsmError(1, 'Jump target out of range (+/-1 MiB): ' + offset);
  }
  const value: number = offset & 0x1FFFFF;
  return ((((value >>> 20) & 1) << 31) |
    (((value >>> 1) & 0x3FF) << 21) |
    (((value >>> 11) & 1) << 20) |
    (((value >>> 12) & 0xFF) << 12) |
    ((rd & 0x1F) << 7) |
    SOC_OPCODE_JAL) | 0;
}

function encodeSystem(rd: number, funct3: number, rs1: number, csrAddress: number): number {
  return (((csrAddress & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((funct3 & 7) << 12) |
    ((rd & 0x1F) << 7) | SOC_OPCODE_SYSTEM) | 0;
}

function parseCsrOperand(token: string): number {
  try {
    return SocInstructionSet.parseCsr(token);
  } catch (err) {
    const error: Error = err as Error;
    throw new AsmError(1, error.message);
  }
}

function encodeBase(info: SocInstructionInfo, statement: Statement,
  labels: Map<string, number>, constants: Map<string, number>): number {
  const mnemonic: string = info.mnemonic;
  const operands: string[] = statement.operands;
  switch (info.format) {
    case SocFormat.R:
      return encodeRStatement(statement, info.funct3, info.funct7);
    case SocFormat.I: {
      if (info.opcode === SOC_OPCODE_LOAD) {
        requireOperands(statement, 2);
        const rd: number = reg(operands[0]);
        const memory: MemoryOperand = parseMemoryOperand(operands[1]);
        const rs1: number = reg(memory.base);
        const offset: number = evalExpr(memory.offset, labels, constants);
        return encodeI(rd, info.funct3, rs1, offset, info.opcode, 'load offset');
      }
      if (info.opcode === SOC_OPCODE_JALR) {
        let rd: number;
        let rs1: number;
        let offset: number;
        if (operands.length === 2 && operands[1].indexOf('(') >= 0) {
          rd = reg(operands[0]);
          const memory: MemoryOperand = parseMemoryOperand(operands[1]);
          rs1 = reg(memory.base);
          offset = evalExpr(memory.offset, labels, constants);
        } else if (operands.length === 3) {
          rd = reg(operands[0]);
          rs1 = reg(operands[1]);
          offset = evalExpr(operands[2], labels, constants);
        } else {
          throw new AsmError(1, 'jalr expects rd, offset(rs1) or rd, rs1, imm');
        }
        return encodeI(rd, info.funct3, rs1, offset, info.opcode, 'jalr offset');
      }
      requireOperands(statement, 3);
      const rd: number = reg(operands[0]);
      const rs1: number = reg(operands[1]);
      const imm: number = evalExpr(operands[2], labels, constants);
      return encodeI(rd, info.funct3, rs1, imm, info.opcode, 'immediate');
    }
    case SocFormat.SHIFT: {
      requireOperands(statement, 3);
      const rd: number = reg(operands[0]);
      const rs1: number = reg(operands[1]);
      const shamt: number = evalExpr(operands[2], labels, constants);
      if (shamt < 0 || shamt > 31) {
        throw new AsmError(1, 'Shift amount out of range 0..31: ' + shamt);
      }
      return (((info.funct7 & 0x7F) << 25) | ((shamt & 0x1F) << 20) | (rs1 << 15) |
        ((info.funct3 & 7) << 12) | (rd << 7) | info.opcode) | 0;
    }
    case SocFormat.S: {
      requireOperands(statement, 2);
      const rs2: number = reg(operands[0]);
      const memory: MemoryOperand = parseMemoryOperand(operands[1]);
      const rs1: number = reg(memory.base);
      const offset: number = evalExpr(memory.offset, labels, constants);
      return encodeS(rs1, rs2, info.funct3, offset);
    }
    case SocFormat.B: {
      requireOperands(statement, 3);
      const rs1: number = reg(operands[0]);
      const rs2: number = reg(operands[1]);
      const target: number = evalExpr(operands[2], labels, constants);
      return encodeB(rs1, rs2, info.funct3, target - (statement.address >>> 0));
    }
    case SocFormat.U: {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const imm: number = evalExpr(operands[1], labels, constants);
      return encodeU(rd, imm, info.opcode);
    }
    case SocFormat.J: {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const target: number = evalExpr(operands[1], labels, constants);
      return encodeJ(rd, target - (statement.address >>> 0));
    }
    case SocFormat.SYSTEM: {
      requireOperands(statement, 0);
      switch (mnemonic) {
        case 'ecall': return 0x00000073;
        case 'ebreak': return 0x00100073;
        case 'mret': return 0x30200073;
        case 'wfi': return 0x10500073;
        case 'fence': return 0x0FF0000F;
        case 'fence.i': return 0x0000100F;
        default: throw new AsmError(1, 'Unknown system instruction \'' + mnemonic + '\'');
      }
    }
    case SocFormat.CSR:
    case SocFormat.CSR_I: {
      requireOperands(statement, 3);
      const rd: number = reg(operands[0]);
      const csrAddress: number = parseCsrOperand(operands[1]);
      let rs1: number;
      if (info.format === SocFormat.CSR_I) {
        const source: number = evalExpr(operands[2], labels, constants);
        if (source < 0 || source > 31) {
          throw new AsmError(1, 'CSR immediate out of range 0..31: ' + source);
        }
        rs1 = source;
      } else {
        rs1 = reg(operands[2]);
      }
      return encodeSystem(rd, info.funct3, rs1, csrAddress);
    }
    default:
      throw new AsmError(1, 'Unsupported encoding format for \'' + mnemonic + '\'');
  }
}

function encodeInstruction(statement: Statement, labels: Map<string, number>,
  constants: Map<string, number>): number[] {
  const mnemonic: string = statement.mnemonic;
  const operands: string[] = statement.operands;
  const info: SocInstructionInfo | undefined = SocInstructionSet.lookup(mnemonic);
  if (info !== undefined) {
    return [encodeBase(info, statement, labels, constants)];
  }
  switch (mnemonic) {
    case 'nop':
      requireOperands(statement, 0);
      return [0x00000013];
    case 'ret':
      requireOperands(statement, 0);
      return [encodeI(0, 0, 1, 0, SOC_OPCODE_JALR, 'offset')];
    case 'mv': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeI(rd, 0, rs, 0, SOC_OPCODE_OP_IMM, 'imm')];
    }
    case 'li': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const value: number = evalExpr(operands[1], labels, constants);
      const word: number = value | 0;
      if (statement.size === 1) {
        if (!fitsSigned(value, 12)) {
          throw new AsmError(1, 'Immediate ' + value + ' does not fit in 12 bits');
        }
        return [encodeI(rd, 0, 0, value, SOC_OPCODE_OP_IMM, 'immediate')];
      }
      const hi: number = ((word + 0x800) >> 12) & 0xFFFFF;
      const lo: number = (word << 20) >> 20;
      return [encodeU(rd, hi, SOC_OPCODE_LUI),
        encodeI(rd, 0, rd, lo, SOC_OPCODE_OP_IMM, 'immediate')];
    }
    case 'la': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const target: number = evalExpr(operands[1], labels, constants);
      const delta: number = target - (statement.address >>> 0);
      const hi: number = Math.floor((delta + 0x800) / 4096);
      const lo: number = delta - hi * 4096;
      if (!fitsSigned(hi, 20) || !fitsSigned(lo, 12)) {
        throw new AsmError(1, 'Address out of PC-relative range for la');
      }
      return [encodeU(rd, hi, SOC_OPCODE_AUIPC),
        encodeI(rd, 0, rd, lo, SOC_OPCODE_OP_IMM, 'immediate')];
    }
    case 'call':
    case 'tail': {
      requireOperands(statement, 1);
      const target: number = evalExpr(operands[0], labels, constants);
      const delta: number = target - (statement.address >>> 0);
      const hi: number = Math.floor((delta + 0x800) / 4096);
      const lo: number = delta - hi * 4096;
      if (!fitsSigned(hi, 20) || !fitsSigned(lo, 12)) {
        throw new AsmError(1, 'Address out of PC-relative range for ' + mnemonic);
      }
      const temp: number = mnemonic === 'call' ? 1 : 6;
      const link: number = mnemonic === 'call' ? 1 : 0;
      return [encodeU(temp, hi, SOC_OPCODE_AUIPC),
        encodeI(link, 0, temp, lo, SOC_OPCODE_JALR, 'offset')];
    }
    case 'j': {
      requireOperands(statement, 1);
      const target: number = evalExpr(operands[0], labels, constants);
      return [encodeJ(0, target - (statement.address >>> 0))];
    }
    case 'jr': {
      requireOperands(statement, 1);
      const rs: number = reg(operands[0]);
      return [encodeI(0, 0, rs, 0, SOC_OPCODE_JALR, 'offset')];
    }
    case 'not': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeI(rd, 4, rs, -1, SOC_OPCODE_OP_IMM, 'imm')];
    }
    case 'neg': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeR(rd, 0, rs, 0, 0x20)];
    }
    case 'seqz': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeI(rd, 3, rs, 1, SOC_OPCODE_OP_IMM, 'imm')];
    }
    case 'snez': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeR(rd, 0, rs, 3, 0)];
    }
    case 'sltz': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeR(rd, rs, 0, 2, 0)];
    }
    case 'sgtz': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const rs: number = reg(operands[1]);
      return [encodeR(rd, 0, rs, 2, 0)];
    }
    case 'beqz':
    case 'bnez':
    case 'blez':
    case 'bgez':
    case 'bltz':
    case 'bgtz': {
      requireOperands(statement, 2);
      const rs: number = reg(operands[0]);
      const target: number = evalExpr(operands[1], labels, constants);
      const offset: number = target - (statement.address >>> 0);
      if (mnemonic === 'beqz') {
        return [encodeB(rs, 0, 0, offset)];
      }
      if (mnemonic === 'bnez') {
        return [encodeB(rs, 0, 1, offset)];
      }
      if (mnemonic === 'blez') {
        return [encodeB(0, rs, 5, offset)];
      }
      if (mnemonic === 'bgez') {
        return [encodeB(rs, 0, 5, offset)];
      }
      if (mnemonic === 'bltz') {
        return [encodeB(rs, 0, 4, offset)];
      }
      return [encodeB(0, rs, 4, offset)];
    }
    case 'bgt':
    case 'ble':
    case 'bgtu':
    case 'bleu': {
      requireOperands(statement, 3);
      const rs1: number = reg(operands[0]);
      const rs2: number = reg(operands[1]);
      const target: number = evalExpr(operands[2], labels, constants);
      const offset: number = target - (statement.address >>> 0);
      const funct3: number = mnemonic === 'bgt' ? 4 : (mnemonic === 'ble' ? 5 :
        (mnemonic === 'bgtu' ? 6 : 7));
      return [encodeB(rs2, rs1, funct3, offset)];
    }
    case 'csrr': {
      requireOperands(statement, 2);
      const rd: number = reg(operands[0]);
      const csrAddress: number = parseCsrOperand(operands[1]);
      return [encodeSystem(rd, 2, 0, csrAddress)];
    }
    case 'csrw':
    case 'csrs':
    case 'csrc': {
      requireOperands(statement, 2);
      const csrAddress: number = parseCsrOperand(operands[0]);
      const rs: number = reg(operands[1]);
      const funct3: number = mnemonic === 'csrw' ? 1 : (mnemonic === 'csrs' ? 2 : 3);
      return [encodeSystem(0, funct3, rs, csrAddress)];
    }
    case 'csrwi':
    case 'csrsi':
    case 'csrci': {
      requireOperands(statement, 2);
      const csrAddress: number = parseCsrOperand(operands[0]);
      const uimm: number = evalExpr(operands[1], labels, constants);
      if (uimm < 0 || uimm > 31) {
        throw new AsmError(1, 'CSR immediate out of range 0..31: ' + uimm);
      }
      const funct3: number = mnemonic === 'csrwi' ? 5 : (mnemonic === 'csrsi' ? 6 : 7);
      return [encodeSystem(0, funct3, uimm, csrAddress)];
    }
    default:
      throw new AsmError(1, 'Unknown instruction \'' + mnemonic + '\'');
  }
}

export class SocAssembler {
  static assemble(source: string, defaultOrigin: number = 0): SocAssemblyResult {
    return SocAssembler.assembleAt(source, defaultOrigin);
  }

  static assembleAt(source: string, defaultOrigin: number): SocAssemblyResult {
    const text: string = source === null || source === undefined ? '' : source;
    const errors: SocDiagnostic[] = [];
    const sourceLines: string[] = [];
    if (text.length > MAX_SOURCE_LENGTH) {
      errors.push(new SocDiagnostic(1, 1, 'Source exceeds maximum length'));
      return new SocAssemblyResult(defaultOrigin & ~3, [], new Map<number, number>(),
        new Map<string, number>(), errors, [], sourceLines);
    }
    if (text.length > 0) {
      const rawLines: string[] = text.split('\n');
      for (let i: number = 0; i < rawLines.length; i++) {
        let line: string = rawLines[i];
        if (line.endsWith('\r')) {
          line = line.substring(0, line.length - 1);
        }
        sourceLines.push(line);
      }
    }

    const labels: Map<string, number> = new Map<string, number>();
    const constants: Map<string, number> = new Map<string, number>();
    const statements: Statement[] = [];
    const startOrigin: number = defaultOrigin & ~3;
    let address: number = startOrigin;

    for (let lineIndex: number = 0; lineIndex < sourceLines.length; lineIndex++) {
      const lineNumber: number = lineIndex + 1;
      const rawLine: string = sourceLines[lineIndex];
      try {
        const line: string = stripComment(rawLine);
        const parsed: ParsedLine = parseLine(line);
        for (let l: number = 0; l < parsed.labels.length; l++) {
          const label: string = parsed.labels[l];
          validateLabel(label);
          if (labels.has(label) || constants.has(label)) {
            errors.push(new SocDiagnostic(lineNumber, 1, 'Duplicate symbol \'' + label + '\''));
          } else {
            labels.set(label, address);
          }
        }
        if (parsed.mnemonic.length === 0) {
          continue;
        }
        const mnemonic: string = parsed.mnemonic.toLowerCase();
        if (mnemonic.startsWith('.')) {
          const statement: Statement = new Statement(lineNumber, address, 0,
            StatementKind.DIRECTIVE, mnemonic, parsed.operands, rawLine);
          applyDirectivePass1(statement, address, labels, constants);
          statements.push(statement);
          address = statement.address + statement.size;
        } else {
          const size: number = instructionSize(mnemonic, parsed.operands, labels, constants);
          if ((address & 3) !== 0) {
            errors.push(new SocDiagnostic(lineNumber, 1,
              'Instruction address 0x' + address.toString(16) + ' is not 4-byte aligned'));
          }
          const statement: Statement = new Statement(lineNumber, address, size,
            StatementKind.INSTRUCTION, mnemonic, parsed.operands, rawLine);
          statements.push(statement);
          address += size * 4;
        }
      } catch (err) {
        const error: AsmError = err as AsmError;
        errors.push(new SocDiagnostic(lineNumber, error.column === undefined ? 1 : error.column,
          error.message));
      }
    }

    const bytes: Map<number, number> = new Map<number, number>();
    const lineMap: SocLineMapEntry[] = [];
    for (let s: number = 0; s < statements.length; s++) {
      const statement: Statement = statements[s];
      try {
        if (statement.kind === StatementKind.DIRECTIVE) {
          emitDirectivePass2(statement, labels, constants, bytes);
          if (statement.size > 0) {
            lineMap.push(new SocLineMapEntry(statement.line, statement.address, statement.size));
          }
        } else {
          const encoded: number[] = encodeInstruction(statement, labels, constants);
          if (encoded.length !== statement.size) {
            throw new AsmError(1, 'Internal size mismatch for \'' + statement.mnemonic + '\'');
          }
          for (let i: number = 0; i < encoded.length; i++) {
            const instructionAddress: number = statement.address + i * 4;
            const word: number = encoded[i];
            for (let b: number = 0; b < 4; b++) {
              bytes.set(instructionAddress + b, (word >>> (b * 8)) & 0xFF);
            }
          }
          if (encoded.length > 0) {
            lineMap.push(new SocLineMapEntry(statement.line, statement.address,
              encoded.length * 4));
          }
        }
      } catch (err) {
        const error: AsmError = err as AsmError;
        errors.push(new SocDiagnostic(statement.line, error.column === undefined ? 1 : error.column,
          error.message));
      }
    }

    let origin: number = startOrigin;
    let words: number[] = [];
    if (bytes.size > 0) {
      const keys: number[] = Array.from(bytes.keys());
      keys.sort((a: number, b: number): number => a - b);
      const min: number = keys[0];
      const max: number = keys[keys.length - 1];
      origin = min & ~3;
      const end: number = (max + 4) & ~3;
      const count: number = (end - origin) / 4;
      words = new Array<number>(count);
      for (let i: number = 0; i < count; i++) {
        let word: number = 0;
        for (let b: number = 0; b < 4; b++) {
          const value: number | undefined = bytes.get(origin + i * 4 + b);
          if (value !== undefined) {
            word = (word | ((value & 0xFF) << (b * 8))) | 0;
          }
        }
        words[i] = word;
      }
    }
    const sortedLabels: Map<string, number> = new Map<string, number>();
    const labelNames: string[] = Array.from(labels.keys());
    labelNames.sort();
    for (let i: number = 0; i < labelNames.length; i++) {
      sortedLabels.set(labelNames[i], labels.get(labelNames[i]) as number);
    }
    return new SocAssemblyResult(origin, words, bytes, sortedLabels, errors, lineMap, sourceLines);
  }

  static assembleOrThrow(source: string): SocAssemblyResult {
    const result: SocAssemblyResult = SocAssembler.assemble(source);
    if (!result.ok()) {
      throw new Error(result.errorSummary());
    }
    return result;
  }
}
