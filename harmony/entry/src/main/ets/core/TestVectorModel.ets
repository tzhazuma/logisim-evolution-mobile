/**
 * Logisim Mobile - test vector text model and parser.
 *
 * Mirrors upstream data/TestVector.java:
 *   - '#' starts a line comment; blank lines are ignored
 *   - the first non-empty line is the header
 *   - columns are named pins with optional [width] (1..64), plus <set> and
 *     <seq> special columns (case-insensitive)
 *   - data cells accept Logisim value strings (binary, 0x hex, 0o octal,
 *     decimal, underscore separators), <DC>, <FLOAT>, and X/Z unknown digits
 *   - <set>/<seq> numbering must be non-negative, ordered and paired
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export class TestVectorError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'TestVectorError';
  }
}

export enum TestVectorCellKind {
  Value = 'value',
  DontCare = 'dont-care',
  Floating = 'floating'
}

export class TestVectorCell {
  readonly token: string;
  readonly kind: TestVectorCellKind;
  readonly value: Value;

  constructor(token: string, kind: TestVectorCellKind, value: Value) {
    this.token = token;
    this.kind = kind;
    this.value = value;
  }

  isDontCare(): boolean {
    return this.kind === TestVectorCellKind.DontCare;
  }

  isFloating(): boolean {
    return this.kind === TestVectorCellKind.Floating;
  }
}

export class TestVectorColumn {
  /** Index among pin columns (special columns are not counted). */
  readonly index: number;
  /** Token position in the header line. */
  readonly headerIndex: number;
  readonly name: string;
  readonly width: number;
  readonly headerToken: string;

  constructor(index: number, headerIndex: number, name: string, width: number,
    headerToken: string) {
    this.index = index;
    this.headerIndex = headerIndex;
    this.name = name;
    this.width = width;
    this.headerToken = headerToken;
  }
}

export class TestVectorRow {
  readonly index: number;
  readonly lineNumber: number;
  readonly set: number;
  readonly seq: number;
  readonly cells: TestVectorCell[];

  constructor(index: number, lineNumber: number, set: number, seq: number,
    cells: TestVectorCell[]) {
    this.index = index;
    this.lineNumber = lineNumber;
    this.set = set;
    this.seq = seq;
    this.cells = cells.slice();
  }
}

export class TestVector {
  readonly columns: TestVectorColumn[];
  readonly rows: TestVectorRow[];
  readonly headerLineNumber: number;
  readonly headerTokenCount: number;
  readonly setColumnIndex: number;
  readonly seqColumnIndex: number;

  constructor(columns: TestVectorColumn[], rows: TestVectorRow[],
    headerLineNumber: number, headerTokenCount: number,
    setColumnIndex: number, seqColumnIndex: number) {
    this.columns = columns.slice();
    this.rows = rows.slice();
    this.headerLineNumber = headerLineNumber;
    this.headerTokenCount = headerTokenCount;
    this.setColumnIndex = setColumnIndex;
    this.seqColumnIndex = seqColumnIndex;
  }

  hasSetColumn(): boolean {
    return this.setColumnIndex >= 0;
  }

  hasSeqColumn(): boolean {
    return this.seqColumnIndex >= 0;
  }
}

function stripComment(line: string): string {
  const hash: number = line.indexOf('#');
  return hash >= 0 ? line.substring(0, hash) : line;
}

function tokenize(line: string): string[] {
  const trimmed: string = line.trim();
  if (trimmed.length === 0) {
    return [];
  }
  return trimmed.split(/\s+/);
}

function parseIntToken(text: string): number | null {
  if (text.length === 0) {
    return null;
  }
  let start: number = 0;
  let negative: boolean = false;
  const first: string = text.charAt(0);
  if (first === '+' || first === '-') {
    negative = first === '-';
    start = 1;
    if (start >= text.length) {
      return null;
    }
  }
  let value: number = 0;
  for (let i: number = start; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 48 || code > 57) {
      return null;
    }
    value = value * 10 + (code - 48);
    if (!Number.isSafeInteger(value)) {
      return null;
    }
  }
  return negative ? -value : value;
}

function digitValue(ch: string, radix: number): number {
  const code: number = ch.charCodeAt(0);
  let value: number = -1;
  if (code >= 48 && code <= 57) {
    value = code - 48;
  } else if (code >= 97 && code <= 102) {
    value = 10 + code - 97;
  } else if (code >= 65 && code <= 70) {
    value = 10 + code - 65;
  }
  if (value < 0 || value >= radix) {
    return -1;
  }
  return value;
}

function isUnknownChar(ch: string): boolean {
  return ch === 'x' || ch === 'X' || ch === 'z' || ch === 'Z';
}

function tooManyBits(token: string, width: number): TestVectorError {
  return new TestVectorError('数值 "' + token + '" 超出列宽 ' + width + ' 位');
}

function parseNonDecimalDigits(digits: string, radix: number, width: number,
  token: string): Value {
  const bitsPerDigit: number = radix === 16 ? 4 : (radix === 8 ? 3 : 1);
  const signals: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    signals[i] = Sig.ZERO;
  }
  let position: number = 0;
  for (let i: number = digits.length - 1; i >= 0; i--) {
    const ch: string = digits.charAt(i);
    const unknown: boolean = isUnknownChar(ch);
    let digit: number = -1;
    if (!unknown) {
      digit = digitValue(ch, radix);
      if (digit < 0) {
        throw new TestVectorError('数值 "' + token + '" 含非法字符 "' + ch +
          '"（基数 ' + radix + '）');
      }
    }
    for (let b: number = 0; b < bitsPerDigit; b++) {
      const sig: Sig = unknown ? Sig.UNKNOWN :
        (((digit >> b) & 1) === 1 ? Sig.ONE : Sig.ZERO);
      if (position < width) {
        signals[position] = sig;
      } else if (sig === Sig.ONE) {
        throw tooManyBits(token, width);
      }
      position += 1;
    }
  }
  return Value.create(signals);
}

function parseDecimalDigits(digits: string, negative: boolean, width: number,
  token: string): Value {
  if (digits.length === 0) {
    throw new TestVectorError('数值 "' + token + '" 缺少数字');
  }
  for (let i: number = 0; i < digits.length; i++) {
    const ch: string = digits.charAt(i);
    const code: number = ch.charCodeAt(0);
    if (code < 48 || code > 57) {
      throw new TestVectorError('数值 "' + token + '" 含非法字符 "' + ch + '"');
    }
  }
  const magnitude: number[] = new Array<number>(width + 1);
  for (let i: number = 0; i <= width; i++) {
    magnitude[i] = 0;
  }
  for (let i: number = 0; i < digits.length; i++) {
    const ch: string = digits.charAt(i);
    const code: number = ch.charCodeAt(0);
    let carry: number = code - 48;
    for (let bit: number = 0; bit <= width; bit++) {
      const total: number = magnitude[bit] * 10 + carry;
      magnitude[bit] = total % 2;
      carry = Math.floor(total / 2);
    }
    if (carry > 0) {
      throw tooManyBits(token, width);
    }
  }
  if (!negative) {
    for (let bit: number = width - 1; bit <= width; bit++) {
      if (magnitude[bit] !== 0) {
        throw tooManyBits(token, width);
      }
    }
  } else {
    if (magnitude[width] !== 0) {
      throw tooManyBits(token, width);
    }
    if (magnitude[width - 1] !== 0) {
      for (let bit: number = 0; bit < width - 1; bit++) {
        if (magnitude[bit] !== 0) {
          throw tooManyBits(token, width);
        }
      }
    }
  }
  const signals: Sig[] = new Array<Sig>(width);
  for (let bit: number = 0; bit < width; bit++) {
    signals[bit] = magnitude[bit] !== 0 ? Sig.ONE : Sig.ZERO;
  }
  if (negative) {
    let carry: number = 1;
    for (let bit: number = 0; bit < width; bit++) {
      const inverted: number = (signals[bit] === Sig.ONE ? 0 : 1) + carry;
      signals[bit] = (inverted % 2) === 1 ? Sig.ONE : Sig.ZERO;
      carry = Math.floor(inverted / 2);
    }
  }
  return Value.create(signals);
}

export function radixOfLogString(width: number, cleaned: string): number {
  if (cleaned.startsWith('0x') || cleaned.startsWith('0X')) {
    return 16;
  }
  if (cleaned.startsWith('0o') || cleaned.startsWith('0O')) {
    return 8;
  }
  if (cleaned.startsWith('0b') || cleaned.startsWith('0B')) {
    return 2;
  }
  if (cleaned.length === width) {
    return 2;
  }
  return 10;
}

/**
 * Parses one Logisim value token. X marks unknown bits and is compatible with
 * any non-error computed bit; a token made only of Z marks a floating
 * expectation (all bits must be unknown). Underscores are ignored.
 */
export function parseLogValue(width: number, token: string): TestVectorCell {
  if (token.length === 0) {
    throw new TestVectorError('数值不能为空');
  }
  const upper: string = token.toUpperCase();
  if (upper === '<DC>') {
    return new TestVectorCell(token, TestVectorCellKind.DontCare, Value.unknown(width));
  }
  if (upper === '<FLOAT>') {
    return new TestVectorCell(token, TestVectorCellKind.Floating, Value.unknown(width));
  }
  if (token.charAt(0) === '<') {
    throw new TestVectorError('未知特殊值 "' + token + '"');
  }
  let cleaned: string = '';
  for (let i: number = 0; i < token.length; i++) {
    const ch: string = token.charAt(i);
    if (ch !== '_') {
      cleaned += ch;
    }
  }
  if (cleaned.length === 0) {
    throw new TestVectorError('数值不能为空');
  }

  let allUnknownChar: boolean = true;
  let allZ: boolean = true;
  for (let i: number = 0; i < cleaned.length; i++) {
    const ch: string = cleaned.charAt(i);
    if (!isUnknownChar(ch)) {
      allUnknownChar = false;
      allZ = false;
      break;
    }
    if (ch !== 'z' && ch !== 'Z') {
      allZ = false;
    }
  }
  if (allUnknownChar) {
    return new TestVectorCell(token,
      allZ ? TestVectorCellKind.Floating : TestVectorCellKind.Value,
      Value.unknown(width));
  }

  const radix: number = radixOfLogString(width, cleaned);
  let offset: number = 0;
  if (radix === 16 && (cleaned.startsWith('0x') || cleaned.startsWith('0X'))) {
    offset = 2;
  } else if (radix === 8 && (cleaned.startsWith('0o') || cleaned.startsWith('0O'))) {
    offset = 2;
  } else if (radix === 2 && (cleaned.startsWith('0b') || cleaned.startsWith('0B'))) {
    offset = 2;
  } else if (radix === 10 && cleaned.charAt(0) === '-') {
    offset = 1;
  }
  if (cleaned.length <= offset) {
    throw new TestVectorError('数值 "' + token + '" 缺少数字');
  }
  const digits: string = cleaned.substring(offset);
  let hasZ: boolean = false;
  let onlyZ: boolean = true;
  for (let i: number = 0; i < digits.length; i++) {
    const ch: string = digits.charAt(i);
    if (ch === 'z' || ch === 'Z') {
      hasZ = true;
    } else {
      onlyZ = false;
    }
  }
  let value: Value;
  if (radix === 10) {
    value = parseDecimalDigits(digits, offset === 1, width, token);
  } else {
    value = parseNonDecimalDigits(digits, radix, width, token);
  }
  const floating: boolean = hasZ && onlyZ;
  return new TestVectorCell(token,
    floating ? TestVectorCellKind.Floating : TestVectorCellKind.Value, value);
}

function parseHeaderColumn(index: number, headerIndex: number, token: string,
  pinColumns: TestVectorColumn[]): void {
  const open: number = token.indexOf('[');
  if (open < 0) {
    pinColumns.push(new TestVectorColumn(index, headerIndex, token, 1, token));
    return;
  }
  const close: number = token.indexOf(']');
  if (close !== token.length - 1 || open === 0 || close === open + 1) {
    throw new TestVectorError('表头格式错误：列定义 "' + token + '" 无效');
  }
  const width: number | null = parseIntToken(token.substring(open + 1, close));
  if (width === null || width < 1 || width > MAX_WIDTH) {
    throw new TestVectorError('表头格式错误：列 "' + token + '" 的位宽必须在 1..' +
      MAX_WIDTH + ' 之间');
  }
  const name: string = token.substring(0, open);
  pinColumns.push(new TestVectorColumn(index, headerIndex, name, width, token));
}

/** Parses test-vector text into columns and rows or throws TestVectorError. */
export function parseTestVector(text: string): TestVector {
  if (typeof text !== 'string') {
    throw new TestVectorError('TestVector 格式错误：文本缺失');
  }
  const lines: string[] = text.split(/\r\n|\r|\n/);
  let headerTokens: string[] = [];
  let headerLineNumber: number = -1;
  let headerLineIndex: number = -1;
  for (let i: number = 0; i < lines.length; i++) {
    const tokens: string[] = tokenize(stripComment(lines[i]));
    if (tokens.length > 0) {
      headerTokens = tokens;
      headerLineNumber = i + 1;
      headerLineIndex = i;
      break;
    }
  }
  if (headerLineIndex < 0) {
    throw new TestVectorError('TestVector 格式错误：文件为空或只有注释');
  }

  let setColumnIndex: number = -1;
  let seqColumnIndex: number = -1;
  const pinColumns: TestVectorColumn[] = [];
  for (let i: number = 0; i < headerTokens.length; i++) {
    const token: string = headerTokens[i];
    const upper: string = token.toUpperCase();
    if (upper === '<SET>') {
      if (setColumnIndex >= 0) {
        throw new TestVectorError('表头格式错误：存在多个 <set> 列');
      }
      setColumnIndex = i;
      continue;
    }
    if (upper === '<SEQ>') {
      if (seqColumnIndex >= 0) {
        throw new TestVectorError('表头格式错误：存在多个 <seq> 列');
      }
      seqColumnIndex = i;
      continue;
    }
    try {
      parseHeaderColumn(pinColumns.length, i, token, pinColumns);
    } catch (err) {
      const message: string = err instanceof Error ? err.message : String(err);
      throw new TestVectorError('第 ' + headerLineNumber + ' 行：' + message);
    }
  }
  if (pinColumns.length === 0) {
    throw new TestVectorError('表头格式错误：没有引脚列');
  }

  const rows: TestVectorRow[] = [];
  for (let lineIndex: number = headerLineIndex + 1;
    lineIndex < lines.length; lineIndex++) {
    const lineNumber: number = lineIndex + 1;
    const tokens: string[] = tokenize(stripComment(lines[lineIndex]));
    if (tokens.length === 0) {
      continue;
    }
    if (tokens.length !== headerTokens.length) {
      throw new TestVectorError('第 ' + lineNumber + ' 行数据列数不匹配：表头 ' +
        headerTokens.length + ' 列，实际 ' + tokens.length + ' 列');
    }
    const cells: TestVectorCell[] = new Array<TestVectorCell>(pinColumns.length);
    let setValue: number = 0;
    let seqValue: number = 0;
    let pinIndex: number = 0;
    for (let tokenIndex: number = 0; tokenIndex < tokens.length; tokenIndex++) {
      const token: string = tokens[tokenIndex];
      if (tokenIndex === setColumnIndex) {
        const parsed: number | null = parseIntToken(token);
        if (parsed === null) {
          throw new TestVectorError('第 ' + lineNumber + ' 行：<set> 列的值 "' +
            token + '" 不是有效整数');
        }
        setValue = parsed;
        continue;
      }
      if (tokenIndex === seqColumnIndex) {
        const parsed: number | null = parseIntToken(token);
        if (parsed === null) {
          throw new TestVectorError('第 ' + lineNumber + ' 行：<seq> 列的值 "' +
            token + '" 不是有效整数');
        }
        seqValue = parsed;
        continue;
      }
      if (pinIndex >= pinColumns.length) {
        throw new TestVectorError('第 ' + lineNumber + ' 行：数据列过多');
      }
      const column: TestVectorColumn = pinColumns[pinIndex];
      try {
        cells[pinIndex] = parseLogValue(column.width, token);
      } catch (err) {
        const message: string = err instanceof Error ? err.message : String(err);
        throw new TestVectorError('第 ' + lineNumber + ' 行，列 "' + column.name +
          '": ' + message);
      }
      pinIndex += 1;
    }
    if (pinIndex < pinColumns.length) {
      throw new TestVectorError('第 ' + lineNumber + ' 行：数据列不足');
    }
    rows.push(new TestVectorRow(rows.length, lineNumber, setValue, seqValue, cells));
  }

  let lastSet: number = 0;
  let lastSeq: number = 0;
  for (let i: number = 0; i < rows.length; i++) {
    const row: TestVectorRow = rows[i];
    if (row.set < lastSet) {
      throw new TestVectorError('第 ' + row.lineNumber +
        ' 行：<Set> numbers out of order: ' + lastSet + ' 出现在 ' +
        row.set + ' 之前');
    }
    if (row.set === lastSet && row.set > 0 && row.seq <= lastSeq) {
      throw new TestVectorError('第 ' + row.lineNumber +
        ' 行：<Seq> numbers out of order: 集合 ' + row.set + ' 中 ' +
        lastSeq + ' 出现在 ' + row.seq + ' 之前');
    }
    if (row.set === 0 && row.seq !== 0) {
      throw new TestVectorError('第 ' + row.lineNumber +
        ' 行：<Set> 为 0 但 <Seq> 为 ' + row.seq + '，应为 0');
    }
    if (row.set !== 0 && row.seq === 0) {
      throw new TestVectorError('第 ' + row.lineNumber +
        ' 行：<Set> 为 ' + row.set + ' 但 <Seq> 为 0，应大于 0');
    }
    lastSet = row.set;
    lastSeq = row.seq;
  }

  return new TestVector(pinColumns, rows, headerLineNumber, headerTokens.length,
    setColumnIndex, seqColumnIndex);
}

/** Upstream compatible(): an X bit accepts any non-error bit; E must match E. */
export function valuesCompatible(expected: Value, actual: Value): boolean {
  if (expected.width() !== actual.width()) {
    return false;
  }
  for (let i: number = 0; i < expected.width(); i++) {
    const want: Value = expected.get(i);
    const got: Value = actual.get(i);
    if (want.equals(Value.ERROR)) {
      if (!got.equals(Value.ERROR)) {
        return false;
      }
    } else if (want.equals(Value.UNKNOWN)) {
      if (got.equals(Value.ERROR)) {
        return false;
      }
    } else if (!want.equals(got)) {
      return false;
    }
  }
  return true;
}

/** True when every bit is unknown (X), matching <FLOAT>/Z expectations. */
export function isAllUnknown(value: Value): boolean {
  if (value.width() <= 0) {
    return false;
  }
  for (let i: number = 0; i < value.width(); i++) {
    if (!value.get(i).equals(Value.UNKNOWN)) {
      return false;
    }
  }
  return true;
}
