/**
 * Logisim Mobile - truth table CSV/TXT import and CSV/TXT/LaTeX export.
 *
 * The table model mirrors the upstream Analyze module:
 *   - input columns come first, output columns last;
 *   - every cell is one of 0, 1, X, E (case-insensitive on import);
 *   - a complete table has exactly 2^input columns rows covering every binary
 *     input assignment exactly once.
 *
 * CSV: header line followed by comma separated rows. Quoted fields follow
 * RFC 4180 double-quote escaping. A standalone '|' header cell may separate
 * input names from output names; without it the input count is inferred from
 * the row count (rowCount === 2^inputCount).
 *
 * TXT: whitespace separated header and rows, optionally with a '|' separator
 * between input and output columns. Double-quoted tokens may contain spaces.
 *
 * Errors are AnalysisTableError instances carrying the 1-based physical line
 * number (0 when the problem concerns the table as a whole).
 *
 * LaTeX export is a ready-to-include tabular environment with a vertical rule
 * between inputs and outputs. Header names are escaped through
 * AnalyzerTexWriter.escape so LaTeX special characters stay literal.
 */

import { ComponentNode, Evaluator } from './ComponentNode';
import { MAX_TRUTH_TABLE_INPUTS, Row as TruthTableRow, TruthTable } from './TruthTable';
import { Value } from './Value';

export enum AnalysisTableFormat {
  CSV = 'csv',
  TXT = 'txt'
}

/** Parsing/validation error with the physical 1-based source line. */
export class AnalysisTableError extends Error {
  readonly line: number;

  constructor(message: string, line: number = 0) {
    super(line > 0 ? '第 ' + line + ' 行：' + message : message);
    this.name = 'AnalysisTableError';
    this.line = line;
  }
}

/** One imported/exported table row; cells are normalized 0/1/X/E tokens. */
export class AnalysisRow {
  readonly inputs: string[];
  readonly outputs: string[];
  readonly line: number;

  constructor(inputs: string[], outputs: string[], line: number = -1) {
    this.inputs = inputs.slice();
    this.outputs = outputs.slice();
    this.line = line;
  }

  inputKey(): string {
    return this.inputs.join('');
  }
}

class AnalysisTableLookupEvaluator implements Evaluator {
  private readonly rows: Map<string, Value[]>;

  constructor(rows: AnalysisRow[], outputWidths: number[]) {
    this.rows = new Map<string, Value[]>();
    for (let i: number = 0; i < rows.length; i++) {
      const row: AnalysisRow = rows[i];
      const values: Value[] = new Array<Value>(row.outputs.length);
      for (let j: number = 0; j < row.outputs.length; j++) {
        values[j] = AnalysisTable.valueFromToken(row.outputs[j],
          j < outputWidths.length ? outputWidths[j] : 1);
      }
      this.rows.set(row.inputKey(), values);
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const keyParts: string[] = new Array<string>(inputs.length);
    for (let i: number = 0; i < inputs.length; i++) {
      keyParts[i] = inputs[i].toBinaryString();
    }
    const found: Value[] | undefined = this.rows.get(keyParts.join(''));
    if (found === undefined) {
      const missing: Value[] = new Array<Value>(1);
      missing[0] = Value.error(1);
      return missing;
    }
    return found.slice();
  }
}

/** Complete truth table with string 0/1/X/E cells and a canonical row order. */
export class AnalysisTable {
  readonly inputNames: string[];
  readonly outputNames: string[];
  readonly rows: AnalysisRow[];

  constructor(inputNames: string[], outputNames: string[], rows: AnalysisRow[]) {
    AnalysisTable.validateNames(inputNames, outputNames);
    const expectedRows: number = 1 << inputNames.length;
    if (!Array.isArray(rows) || rows.length !== expectedRows) {
      throw new AnalysisTableError('真值表需要 ' + expectedRows + ' 行（' +
        inputNames.length + ' 位输入），实际为 ' +
        (Array.isArray(rows) ? rows.length : 0) + ' 行', 0);
    }
    const seen: Set<string> = new Set<string>();
    const normalized: AnalysisRow[] = new Array<AnalysisRow>(rows.length);
    for (let r: number = 0; r < rows.length; r++) {
      const row: AnalysisRow = rows[r];
      if (row.inputs.length !== inputNames.length ||
        row.outputs.length !== outputNames.length) {
        throw new AnalysisTableError('第 ' + (row.line > 0 ? row.line : r + 1) +
          ' 行列数与表头不一致', row.line > 0 ? row.line : r + 1);
      }
      const inCells: string[] = new Array<string>(inputNames.length);
      for (let i: number = 0; i < inputNames.length; i++) {
        const token: string = AnalysisTable.normalizeToken(row.inputs[i],
          row.line > 0 ? row.line : r + 1);
        if (token !== '0' && token !== '1') {
          throw new AnalysisTableError('输入列只支持 0 或 1，遇到 "' +
            row.inputs[i] + '"', row.line > 0 ? row.line : r + 1);
        }
        inCells[i] = token;
      }
      const outCells: string[] = new Array<string>(outputNames.length);
      for (let j: number = 0; j < outputNames.length; j++) {
        outCells[j] = AnalysisTable.normalizeToken(row.outputs[j],
          row.line > 0 ? row.line : r + 1);
      }
      const key: string = inCells.join('');
      if (seen.has(key)) {
        throw new AnalysisTableError('输入组合 "' + key + '" 重复出现',
          row.line > 0 ? row.line : r + 1);
      }
      seen.add(key);
      normalized[r] = new AnalysisRow(inCells, outCells, row.line);
    }
    for (let m: number = 0; m < expectedRows; m++) {
      if (!seen.has(AnalysisTable.maskKey(m, inputNames.length))) {
        throw new AnalysisTableError('输入组合 "' +
          AnalysisTable.maskKey(m, inputNames.length) +
          '" 缺失，真值表不完整', 0);
      }
    }
    normalized.sort((a: AnalysisRow, b: AnalysisRow): number => {
      const ka: number = Number.parseInt(a.inputKey(), 2);
      const kb: number = Number.parseInt(b.inputKey(), 2);
      return ka - kb;
    });
    this.inputNames = inputNames.slice();
    this.outputNames = outputNames.slice();
    this.rows = normalized;
  }

  inputCount(): number {
    return this.inputNames.length;
  }

  outputCount(): number {
    return this.outputNames.length;
  }

  /** Converts the imported tokens into a TruthTable for analysis/simulation. */
  toTruthTable(): TruthTable {
    const widths: number[] = new Array<number>(this.outputNames.length);
    for (let i: number = 0; i < widths.length; i++) {
      widths[i] = 1;
    }
    const evaluator: AnalysisTableLookupEvaluator =
      new AnalysisTableLookupEvaluator(this.rows, widths);
    return new TruthTable(this.inputNames, evaluator, this.outputNames, widths);
  }

  /** Builds an AnalysisTable from an existing single-bit TruthTable. */
  static fromTruthTable(table: TruthTable): AnalysisTable {
    if (table === null || table === undefined) {
      throw new AnalysisTableError('TruthTable is missing', 0);
    }
    const inputCount: number = table.inputNames.length;
    const outputNames: string[] = new Array<string>(
      Math.max(0, table.columns.length - inputCount));
    for (let i: number = 0; i < outputNames.length; i++) {
      outputNames[i] = table.columns[inputCount + i];
    }
    if (outputNames.length === 0) {
      throw new AnalysisTableError('真值表没有输出列，无法导出', 0);
    }
    const rows: AnalysisRow[] = new Array<AnalysisRow>(table.rows.length);
    for (let r: number = 0; r < table.rows.length; r++) {
      const row: TruthTableRow = table.rows[r];
      if (row.outputs.length !== outputNames.length) {
        throw new AnalysisTableError('第 ' + (r + 1) + ' 行输出列数与表头不一致', r + 1);
      }
      const inCells: string[] = new Array<string>(inputCount);
      for (let i: number = 0; i < inputCount; i++) {
        inCells[i] = AnalysisTable.widthOneToken(row.inputs[i].toBinaryString(), r + 1);
      }
      const outCells: string[] = new Array<string>(outputNames.length);
      for (let j: number = 0; j < outputNames.length; j++) {
        outCells[j] = AnalysisTable.widthOneToken(row.outputs[j].toBinaryString(), r + 1);
      }
      rows[r] = new AnalysisRow(inCells, outCells, r + 1);
    }
    return new AnalysisTable(table.inputNames, outputNames, rows);
  }

  toCsv(): string {
    const lines: string[] = new Array<string>(this.rows.length + 1);
    lines[0] = this.csvLine(this.inputNames, this.outputNames);
    for (let r: number = 0; r < this.rows.length; r++) {
      const row: AnalysisRow = this.rows[r];
      lines[r + 1] = this.csvLine(row.inputs, row.outputs);
    }
    return lines.join('\n') + '\n';
  }

  toTxt(): string {
    const lines: string[] = new Array<string>(this.rows.length + 1);
    lines[0] = AnalysisTable.txtLine(this.inputNames.concat(this.outputNames));
    for (let r: number = 0; r < this.rows.length; r++) {
      const row: AnalysisRow = this.rows[r];
      lines[r + 1] = AnalysisTable.txtLine(row.inputs.concat(row.outputs));
    }
    return lines.join('\n') + '\n';
  }

  toLatex(): string {
    return AnalyzerTexWriter.write(this);
  }

  private csvLine(left: string[], right: string[]): string {
    const cells: string[] = new Array<string>(left.length + right.length);
    for (let i: number = 0; i < left.length; i++) {
      cells[i] = TruthTable.csvField(left[i]);
    }
    for (let j: number = 0; j < right.length; j++) {
      cells[left.length + j] = TruthTable.csvField(right[j]);
    }
    return cells.join(',');
  }

  private static txtLine(cells: string[]): string {
    const encoded: string[] = new Array<string>(cells.length);
    for (let i: number = 0; i < cells.length; i++) {
      encoded[i] = AnalysisTable.txtField(cells[i]);
    }
    return encoded.join(' ');
  }

  private static txtField(text: string): string {
    let quoted: boolean = text.length === 0;
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      if (/\s/.test(ch) || ch === '"' || ch === '|') {
        quoted = true;
        break;
      }
    }
    if (!quoted) {
      return text;
    }
    return '"' + text.split('"').join('""') + '"';
  }

  private static widthOneToken(text: string, line: number): string {
    if (text.length !== 1) {
      throw new AnalysisTableError('输出/输入单元格必须是单比特 0/1/X/E，遇到 "' +
        text + '"', line);
    }
    return AnalysisTable.normalizeToken(text, line);
  }

  private static normalizeToken(raw: string, line: number): string {
    const text: string = raw.trim().toUpperCase();
    if (text === '0' || text === '1' || text === 'X' || text === 'E') {
      return text;
    }
    throw new AnalysisTableError('无效的单元值 "' + raw + '"，仅支持 0/1/X/E', line);
  }

  private static validateNames(inputNames: string[], outputNames: string[]): void {
    if (!Array.isArray(inputNames) || inputNames.length < 1 ||
      inputNames.length > MAX_TRUTH_TABLE_INPUTS) {
      throw new AnalysisTableError('输入列数必须在 1..' + MAX_TRUTH_TABLE_INPUTS + ' 之间', 0);
    }
    if (!Array.isArray(outputNames) || outputNames.length < 1) {
      throw new AnalysisTableError('至少需要一个输出列', 0);
    }
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < inputNames.length; i++) {
      const name: string = inputNames[i];
      if (typeof name !== 'string' || name.trim().length === 0) {
        throw new AnalysisTableError('第 ' + (i + 1) + ' 列表头名称为空', 0);
      }
      if (seen.has(name)) {
        throw new AnalysisTableError('列名 "' + name + '" 重复', 0);
      }
      seen.add(name);
    }
    for (let j: number = 0; j < outputNames.length; j++) {
      const name: string = outputNames[j];
      if (typeof name !== 'string' || name.trim().length === 0) {
        throw new AnalysisTableError('输出列表头名称为空', 0);
      }
      if (seen.has(name)) {
        throw new AnalysisTableError('列名 "' + name + '" 重复', 0);
      }
      seen.add(name);
    }
  }

  static valueFromToken(token: string, width: number): Value {
    if (token === '0') {
      return Value.FALSE;
    }
    if (token === '1') {
      return Value.TRUE;
    }
    if (token === 'X') {
      return Value.unknown(width);
    }
    return Value.error(width);
  }

  static maskKey(mask: number, inputCount: number): string {
    let text: string = '';
    for (let i: number = 0; i < inputCount; i++) {
      const shift: number = inputCount - 1 - i;
      const bit: number = Math.floor(mask / (1 << shift)) % 2;
      text += bit === 1 ? '1' : '0';
    }
    return text;
  }
}

interface ParsedHeader {
  names: string[];
  explicitInputCount: number;
}

interface RawSourceLine {
  line: number;
  text: string;
}

function stripBom(text: string): string {
  if (text.length > 0 && text.charCodeAt(0) === 0xFEFF) {
    return text.substring(1);
  }
  return text;
}

function sourceLines(text: string): RawSourceLine[] {
  if (typeof text !== 'string') {
    throw new AnalysisTableError('真值表内容必须是字符串', 0);
  }
  const clean: string = stripBom(text);
  const physical: string[] = clean.split(/\r\n|\r|\n/);
  const out: RawSourceLine[] = [];
  for (let i: number = 0; i < physical.length; i++) {
    const trimmed: string = physical[i].trim();
    if (trimmed.length === 0 || trimmed.startsWith('#')) {
      continue;
    }
    out.push({ line: i + 1, text: physical[i] });
  }
  return out;
}

function parseCsvCells(line: string, lineNo: number): string[] {
  const cells: string[] = [];
  let current: string = '';
  let inQuotes: boolean = false;
  let fieldStart: boolean = true;
  for (let i: number = 0; i < line.length; i++) {
    const ch: string = line.charAt(i);
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < line.length && line.charAt(i + 1) === '"') {
          current += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        current += ch;
      }
    } else if (ch === '"' && fieldStart) {
      inQuotes = true;
      fieldStart = false;
    } else if (ch === ',') {
      cells.push(current.trim());
      current = '';
      fieldStart = true;
    } else if (ch === '"') {
      throw new AnalysisTableError('字段中出现未转义的双引号', lineNo);
    } else {
      current += ch;
      if (ch !== ' ' && ch !== '\t') {
        fieldStart = false;
      }
    }
  }
  if (inQuotes) {
    throw new AnalysisTableError('双引号未闭合', lineNo);
  }
  cells.push(current.trim());
  return cells;
}

function parseTxtCells(line: string, lineNo: number): string[] {
  const cells: string[] = [];
  let current: string = '';
  let inQuotes: boolean = false;
  let hasToken: boolean = false;
  for (let i: number = 0; i < line.length; i++) {
    const ch: string = line.charAt(i);
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < line.length && line.charAt(i + 1) === '"') {
          current += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        current += ch;
      }
      continue;
    }
    if (ch === '"') {
      if (hasToken) {
        throw new AnalysisTableError('字段中出现未转义的双引号', lineNo);
      }
      inQuotes = true;
      hasToken = true;
    } else if (/\s/.test(ch) || ch === '|') {
      if (hasToken || current.length > 0) {
        cells.push(current);
        current = '';
        hasToken = false;
      }
      if (ch === '|') {
        cells.push('|');
      }
    } else {
      current += ch;
      hasToken = true;
    }
  }
  if (inQuotes) {
    throw new AnalysisTableError('双引号未闭合', lineNo);
  }
  if (hasToken || current.length > 0) {
    cells.push(current);
  }
  return cells;
}

function stripBoundary(cells: string[], lineNo: number): string[] {
  let boundaryCount: number = 0;
  for (let i: number = 0; i < cells.length; i++) {
    if (cells[i].trim() === '|') {
      boundaryCount++;
    }
  }
  if (boundaryCount > 1) {
    throw new AnalysisTableError('分隔符 "|" 只能出现一次', lineNo);
  }
  if (boundaryCount === 0) {
    return cells.slice();
  }
  const out: string[] = [];
  for (let i: number = 0; i < cells.length; i++) {
    if (cells[i].trim() !== '|') {
      out.push(cells[i]);
    }
  }
  return out;
}

function parseHeader(cells: string[], lineNo: number): ParsedHeader {
  let boundaryIndex: number = -1;
  for (let i: number = 0; i < cells.length; i++) {
    if (cells[i].trim() === '|') {
      if (boundaryIndex >= 0) {
        throw new AnalysisTableError('分隔符 "|" 只能出现一次', lineNo);
      }
      boundaryIndex = i;
    }
  }
  const names: string[] = stripBoundary(cells, lineNo);
  if (names.length < 2) {
    throw new AnalysisTableError('表头至少需要 1 个输入列和 1 个输出列', lineNo);
  }
  const seenNames: Set<string> = new Set<string>();
  for (let i: number = 0; i < names.length; i++) {
    if (names[i].trim().length === 0) {
      throw new AnalysisTableError('表头第 ' + (i + 1) + ' 列为空', lineNo);
    }
    if (seenNames.has(names[i])) {
      throw new AnalysisTableError('列名 "' + names[i] + '" 重复', lineNo);
    }
    seenNames.add(names[i]);
  }
  let explicitInputCount: number = -1;
  if (boundaryIndex >= 0) {
    explicitInputCount = boundaryIndex;
    if (explicitInputCount < 1 || explicitInputCount >= names.length) {
      throw new AnalysisTableError('分隔符 "|" 两侧都必须有列名', lineNo);
    }
  }
  return { names: names, explicitInputCount: explicitInputCount };
}

function inferInputCount(rowCount: number): number {
  if (rowCount < 2) {
    throw new AnalysisTableError('真值表至少需要 2 行数据', 0);
  }
  let count: number = 0;
  let power: number = 1;
  while (power < rowCount) {
    power *= 2;
    count++;
  }
  if (power !== rowCount) {
    throw new AnalysisTableError('真值表行数必须为 2 的幂（1 位输入 2 行、2 位 4 行…），实际为 ' +
      rowCount + ' 行', 0);
  }
  if (count > MAX_TRUTH_TABLE_INPUTS) {
    throw new AnalysisTableError('输入列数超过上限 ' + MAX_TRUTH_TABLE_INPUTS +
      '（最多 ' + (1 << MAX_TRUTH_TABLE_INPUTS) + ' 行）', 0);
  }
  return count;
}

function parseTableText(text: string, format: AnalysisTableFormat): AnalysisTable {
  const lines: RawSourceLine[] = sourceLines(text);
  if (lines.length < 2) {
    throw new AnalysisTableError('文件内容不足：需要表头和至少 2 行数据',
      lines.length > 0 ? lines[0].line : 1);
  }
  const tokenize = format === AnalysisTableFormat.CSV ? parseCsvCells : parseTxtCells;
  const headerCells: string[] = tokenize(lines[0].text, lines[0].line);
  const header: ParsedHeader = parseHeader(headerCells, lines[0].line);
  const columnCount: number = header.names.length;

  const rowCells: string[][] = [];
  const rawLines: number[] = [];
  for (let i: number = 1; i < lines.length; i++) {
    const lineNo: number = lines[i].line;
    const cells: string[] = tokenize(lines[i].text, lineNo);
    let look: string[] = cells;
    if (format === AnalysisTableFormat.CSV) {
      look = stripBoundary(cells, lineNo);
    } else {
      const filtered: string[] = [];
      for (let c: number = 0; c < cells.length; c++) {
        if (cells[c] !== '|') {
          filtered.push(cells[c]);
        }
      }
      look = filtered;
    }
    if (look.length !== columnCount) {
      throw new AnalysisTableError('列数为 ' + look.length + '，与表头的 ' +
        columnCount + ' 列不一致', lineNo);
    }
    const fullCells: string[] = new Array<string>(look.length);
    for (let c: number = 0; c < look.length; c++) {
      fullCells[c] = look[c].trim();
    }
    rawLines.push(lineNo);
    rowCells.push(fullCells);
  }

  const rowCount: number = rowCells.length;
  const inputCount: number = header.explicitInputCount >= 0 ?
    header.explicitInputCount : inferInputCount(rowCount);
  if (inputCount < 1 || inputCount > MAX_TRUTH_TABLE_INPUTS) {
    throw new AnalysisTableError('输入列数必须在 1..' + MAX_TRUTH_TABLE_INPUTS +
      ' 之间，实际为 ' + inputCount, 0);
  }
  if (inputCount >= columnCount) {
    throw new AnalysisTableError('至少需要 1 个输出列', 0);
  }
  const expectedRows: number = 1 << inputCount;
  if (rowCount !== expectedRows) {
    throw new AnalysisTableError('真值表需要 ' + expectedRows + ' 行（' +
      inputCount + ' 位输入），实际为 ' + rowCount + ' 行', 0);
  }

  const inputNames: string[] = header.names.slice(0, inputCount);
  const outputNames: string[] = header.names.slice(inputCount);
  const rows: AnalysisRow[] = new Array<AnalysisRow>(rowCells.length);
  for (let r: number = 0; r < rowCells.length; r++) {
    const cells: string[] = rowCells[r];
    const inCells: string[] = new Array<string>(inputCount);
    const outCells: string[] = new Array<string>(outputNames.length);
    for (let i: number = 0; i < inputCount; i++) {
      const token: string = cells[i].trim().toUpperCase();
      if (token !== '0' && token !== '1') {
        const lineNo: number = rawLines[r];
        if (token.length !== 1 || (token !== 'X' && token !== 'E')) {
          throw new AnalysisTableError('无效的输入值 "' + cells[i] +
            '"，输入列只支持 0/1', lineNo);
        }
        throw new AnalysisTableError('输入列只支持 0/1，不支持 "' + token + '"', lineNo);
      }
      inCells[i] = token;
    }
    for (let j: number = 0; j < outputNames.length; j++) {
      const raw: string = cells[inputCount + j];
      const token: string = raw.trim().toUpperCase();
      if (token !== '0' && token !== '1' && token !== 'X' && token !== 'E') {
        throw new AnalysisTableError('无效的输出值 "' + raw +
          '"，仅支持 0/1/X/E', rawLines[r]);
      }
      outCells[j] = token;
    }
    rows[r] = new AnalysisRow(inCells, outCells, rawLines[r]);
  }
  return new AnalysisTable(inputNames, outputNames, rows);
}

/**
 * Parses a complete truth table from CSV or TXT text. Throws
 * AnalysisTableError with line number on malformed input.
 */
export function parseAnalysisTable(text: string,
  format: AnalysisTableFormat = AnalysisTableFormat.CSV): AnalysisTable {
  if (format !== AnalysisTableFormat.CSV && format !== AnalysisTableFormat.TXT) {
    throw new AnalysisTableError('不支持的表格式：' + String(format), 0);
  }
  return parseTableText(text, format);
}

/** Chooses CSV for .csv names, otherwise TXT. */
export function analysisFormatFromFileName(name: string): AnalysisTableFormat {
  const lower: string = name.toLowerCase();
  if (lower.endsWith('.csv')) {
    return AnalysisTableFormat.CSV;
  }
  return AnalysisTableFormat.TXT;
}

/** Detects CSV by a comma in the first non-empty non-comment line, else TXT. */
export function detectAnalysisTableFormat(text: string): AnalysisTableFormat {
  const lines: RawSourceLine[] = sourceLines(text);
  if (lines.length === 0) {
    return AnalysisTableFormat.CSV;
  }
  return lines[0].text.indexOf(',') >= 0 ?
    AnalysisTableFormat.CSV : AnalysisTableFormat.TXT;
}

export function exportTruthTableCsv(table: TruthTable): string {
  return AnalysisTable.fromTruthTable(table).toCsv();
}

export function exportTruthTableTxt(table: TruthTable): string {
  return AnalysisTable.fromTruthTable(table).toTxt();
}

export function exportTruthTableLatex(table: TruthTable): string {
  return AnalysisTable.fromTruthTable(table).toLatex();
}

/** LaTeX tabular writer matching the upstream AnalyzerTexWriter role. */
export class AnalyzerTexWriter {
  /** Escapes every LaTeX special character so names survive verbatim. */
  static escape(text: string): string {
    let out: string = '';
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      if (ch === '\\') {
        out += '\\textbackslash{}';
      } else if (ch === '&') {
        out += '\\&';
      } else if (ch === '%') {
        out += '\\%';
      } else if (ch === '$') {
        out += '\\$';
      } else if (ch === '#') {
        out += '\\#';
      } else if (ch === '_') {
        out += '\\_';
      } else if (ch === '{') {
        out += '\\{';
      } else if (ch === '}') {
        out += '\\}';
      } else if (ch === '~') {
        out += '\\textasciitilde{}';
      } else if (ch === '^') {
        out += '\\textasciicircum{}';
      } else {
        out += ch;
      }
    }
    return out;
  }

  static write(table: AnalysisTable): string {
    if (table === null || table === undefined) {
      throw new AnalysisTableError('AnalysisTable is missing', 0);
    }
    const inputCount: number = table.inputNames.length;
    const outputCount: number = table.outputNames.length;
    let spec: string = '';
    for (let i: number = 0; i < inputCount; i++) {
      spec += 'c';
    }
    spec += '|';
    for (let j: number = 0; j < outputCount; j++) {
      spec += 'c';
    }
    const lines: string[] = [];
    lines.push('\\begin{tabular}{' + spec + '}');
    lines.push('\\hline');
    const headerCells: string[] = new Array<string>(inputCount + outputCount);
    for (let i: number = 0; i < inputCount; i++) {
      headerCells[i] = AnalyzerTexWriter.escape(table.inputNames[i]);
    }
    for (let j: number = 0; j < outputCount; j++) {
      headerCells[inputCount + j] = AnalyzerTexWriter.escape(table.outputNames[j]);
    }
    lines.push(headerCells.join(' & ') + ' \\\\');
    lines.push('\\hline');
    for (let r: number = 0; r < table.rows.length; r++) {
      const row: AnalysisRow = table.rows[r];
      const cells: string[] = new Array<string>(inputCount + outputCount);
      for (let i: number = 0; i < inputCount; i++) {
        cells[i] = row.inputs[i];
      }
      for (let j: number = 0; j < outputCount; j++) {
        cells[inputCount + j] = row.outputs[j];
      }
      lines.push(cells.join(' & ') + ' \\\\');
    }
    lines.push('\\hline');
    lines.push('\\end{tabular}');
    return lines.join('\n') + '\n';
  }

  static writeTruthTable(table: TruthTable): string {
    return AnalyzerTexWriter.write(AnalysisTable.fromTruthTable(table));
  }
}
