/**
 * Logisim Mobile - Karnaugh map layout derived from a truth table.
 *
 * A Karnaugh map is built one output column at a time from an existing
 * TruthTable, so every cell is read directly from the table row with the same
 * input assignment. Input order is preserved: the leading inputs drive the
 * row axis, the remaining inputs drive the column axis, and each axis walks
 * standard reflected Gray code. Cell values keep their exact 0/1/X/E text.
 *
 * Supported variable counts are 1..MAX_KARNAUGH_VARIABLES (4). Larger inputs
 * are rejected with an explicit error so callers can fall back to the table.
 */

import { Row as TruthTableRow, TruthTable } from './TruthTable';
import { Value } from './Value';

/** Largest number of inputs laid out as a Karnaugh map. */
export const MAX_KARNAUGH_VARIABLES: number = 4;

/** Semantic class of one map cell, used only for display coloring. */
export enum KarnaughValueKind {
  ZERO = 0,
  ONE = 1,
  UNKNOWN = 2,
  ERROR = 3,
  MIXED = 4
}

/** One axis of the map: variable names and their Gray-code labels. */
export class KarnaughAxis {
  readonly variables: string[];
  readonly codes: string[];

  constructor(variables: string[], codes: string[]) {
    this.variables = variables.slice();
    this.codes = codes.slice();
  }

  varCount(): number {
    return this.variables.length;
  }

  label(): string {
    return this.variables.join('');
  }
}

/** One map cell tied back to its table row and assignment. */
export class KarnaughCell {
  readonly row: number;
  readonly col: number;
  readonly rowCode: string;
  readonly colCode: string;
  readonly assignment: string;
  readonly tableRowIndex: number;
  readonly valueText: string;
  readonly kind: KarnaughValueKind;

  constructor(row: number, col: number, rowCode: string, colCode: string,
              assignment: string, tableRowIndex: number, valueText: string,
              kind: KarnaughValueKind) {
    this.row = row;
    this.col = col;
    this.rowCode = rowCode;
    this.colCode = colCode;
    this.assignment = assignment;
    this.tableRowIndex = tableRowIndex;
    this.valueText = valueText;
    this.kind = kind;
  }
}

/** Complete Karnaugh map for one output column of a truth table. */
export class KarnaughMap {
  readonly variableCount: number;
  readonly inputNames: string[];
  readonly outputIndex: number;
  readonly outputName: string;
  readonly rowAxis: KarnaughAxis;
  readonly colAxis: KarnaughAxis;
  readonly rows: KarnaughCell[][];

  constructor(table: TruthTable, outputIndex: number) {
    if (table === null || table === undefined) {
      throw new Error('Karnaugh map requires a truth table');
    }
    const count: number = table.inputNames.length;
    if (count < 1 || count > MAX_KARNAUGH_VARIABLES) {
      throw new Error('Karnaugh 图仅支持 1–' + MAX_KARNAUGH_VARIABLES +
        ' 个变量，当前有 ' + count + ' 个输入位；请返回真值表查看全部组合。');
    }
    if (!Number.isInteger(outputIndex) || outputIndex < 0) {
      throw new Error('Karnaugh map output index is invalid');
    }
    const firstRow: TruthTableRow | undefined = table.rows.length > 0 ? table.rows[0] : undefined;
    const outputCount: number = firstRow !== undefined ? firstRow.outputs.length : 0;
    if (outputIndex >= outputCount) {
      throw new Error('Karnaugh map output index ' + outputIndex +
        ' is out of range (0..' + (outputCount - 1) + ')');
    }

    const rowVarCount: number = KarnaughMap.rowVarCount(count);
    const colVarCount: number = count - rowVarCount;
    const rowVariables: string[] = table.inputNames.slice(0, rowVarCount);
    const colVariables: string[] = table.inputNames.slice(rowVarCount, count);
    const rowCodes: string[] = KarnaughMap.grayCodes(rowVarCount);
    const colCodes: string[] = KarnaughMap.grayCodes(colVarCount);

    const colShift: number = 1 << colVarCount;
    const grid: KarnaughCell[][] = new Array<KarnaughCell[]>(rowCodes.length);
    for (let r: number = 0; r < rowCodes.length; r++) {
      const rowCells: KarnaughCell[] = new Array<KarnaughCell>(colCodes.length);
      const rowValue: number = KarnaughMap.binaryValue(rowCodes[r]);
      for (let c: number = 0; c < colCodes.length; c++) {
        const colValue: number = KarnaughMap.binaryValue(colCodes[c]);
        const tableRowIndex: number = rowValue * colShift + colValue;
        const assignment: string = rowCodes[r] + colCodes[c];
        const row: TruthTableRow = table.rows[tableRowIndex];
        const value: Value | undefined = outputIndex < row.outputs.length ?
          row.outputs[outputIndex] : undefined;
        const text: string = value !== undefined && value !== null ?
          value.toBinaryString() : 'E';
        rowCells[c] = new KarnaughCell(r, c, rowCodes[r], colCodes[c],
          assignment, tableRowIndex, text, KarnaughMap.classify(text));
      }
      grid[r] = rowCells;
    }

    let label: string = 'out' + outputIndex;
    const columnAt: number = count + outputIndex;
    if (columnAt < table.columns.length && table.columns[columnAt].length > 0) {
      label = table.columns[columnAt];
    }

    this.variableCount = count;
    this.inputNames = table.inputNames.slice();
    this.outputIndex = outputIndex;
    this.outputName = label;
    this.rowAxis = new KarnaughAxis(rowVariables, rowCodes);
    this.colAxis = new KarnaughAxis(colVariables, colCodes);
    this.rows = grid;
  }

  /** Standard layout: 1/2/3 vars split rows|cols as 0|1, 1|1, 1|2; 4 vars as 2|2. */
  static rowVarCount(variableCount: number): number {
    if (variableCount <= 2) {
      return variableCount - 1;
    }
    return Math.floor(variableCount / 2);
  }

  /** Reflected binary Gray codes as bit strings of the given width. */
  static grayCodes(bits: number): string[] {
    if (!Number.isInteger(bits) || bits < 0 || bits > MAX_KARNAUGH_VARIABLES) {
      throw new Error('Gray code width must be an integer in 0..' + MAX_KARNAUGH_VARIABLES);
    }
    // bits === 0 yields one empty code for a single row/column.
    const total: number = 1 << bits;
    const codes: string[] = new Array<string>(total);
    for (let i: number = 0; i < total; i++) {
      const gray: number = i ^ (i >> 1);
      let text: string = '';
      for (let b: number = bits - 1; b >= 0; b--) {
        text += ((gray >> b) & 1) === 1 ? '1' : '0';
      }
      codes[i] = text;
    }
    return codes;
  }

  static binaryValue(bits: string): number {
    let value: number = 0;
    for (let i: number = 0; i < bits.length; i++) {
      value = (value << 1) | (bits.charAt(i) === '1' ? 1 : 0);
    }
    return value;
  }

  private static classify(text: string): KarnaughValueKind {
    if (text.length === 0) {
      return KarnaughValueKind.ERROR;
    }
    let allZero: boolean = true;
    let allOne: boolean = true;
    let hasError: boolean = false;
    let hasUnknown: boolean = false;
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      if (ch !== '0') {
        allZero = false;
      }
      if (ch !== '1') {
        allOne = false;
      }
      if (ch === 'E') {
        hasError = true;
      }
      if (ch === 'X') {
        hasUnknown = true;
      }
    }
    if (allZero) {
      return KarnaughValueKind.ZERO;
    }
    if (allOne) {
      return KarnaughValueKind.ONE;
    }
    if (hasError) {
      return KarnaughValueKind.ERROR;
    }
    if (hasUnknown) {
      return KarnaughValueKind.UNKNOWN;
    }
    return KarnaughValueKind.MIXED;
  }
}
