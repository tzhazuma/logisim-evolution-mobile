/**
 * Logisim Mobile - editable PLA product-term table model.
 *
 * The model follows the Gates PLA component (std/gates/Pla.java and the
 * mobile StandardComponents PLA evaluator):
 *   - one input bus of inWidth bits and one output bus of outWidth bits;
 *   - rows are evaluated in order, the first matching product term drives the
 *     output, and no match drives all zeroes (or the inverted zero pattern when
 *     output negation is enabled);
 *   - strings are written most-significant bit first.
 *
 * Table cells are stored in the editor convention:
 *   - input term: '0', '1' or '-' (don't care; 'x'/'X' are accepted as '-')
 *   - output term: '0', '1' or 'X' (unconnected/don't care; 'x'/'-' are accepted;
 *     when evaluated, only '1' sets an OR bit, matching upstream Row.getOutput())
 * The standard Logisim text format is still the compact/flexible PlaTable
 * syntax ("01x 10", "0 1 || 1 0").  Optional input/output negation flags
 * round-trip through "# input_negations <bits>" / "# output_negations <bits>"
 * metadata comment lines, matching the Android PlaTable implementation.
 *
 * LaTeX export produces a standalone tabular environment with an input/output
 * column divider matching the Android PlaTable layout.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

/** Largest supported input count, matching the PLA component width limit. */
export const MAX_PLA_INPUTS: number = MAX_WIDTH;

/** Largest supported output count, matching the PLA component width limit. */
export const MAX_PLA_OUTPUTS: number = MAX_WIDTH;

/** Largest supported number of product terms (table rows). */
export const MAX_PLA_TERMS: number = 1024;

/** Aliases matching the Android PlaTable constants. */
export const MAX_INPUTS: number = MAX_PLA_INPUTS;
export const MAX_OUTPUTS: number = MAX_PLA_OUTPUTS;
export const MAX_TERMS: number = MAX_PLA_TERMS;

/** Editor/input symbol for a don't-care input bit. */
export const PLA_INPUT_DONTCARE: string = '-';

/** Editor/output symbol for an unknown/don't-care output bit. */
export const PLA_OUTPUT_DONTCARE: string = 'X';

function checkWidthValue(width: number, maximum: number, name: string): void {
  if (!Number.isSafeInteger(width) || width < 1 || width > maximum) {
    throw new Error('PLA: ' + name + ' must be an integer in 1..' + maximum +
      ', got ' + width);
  }
}

/** Normalizes one input cell to '0', '1' or '-'. */
export function normalizePlaInputBit(ch: string): string {
  if (ch === '0' || ch === '1') {
    return ch;
  }
  if (ch === '-' || ch === 'x' || ch === 'X') {
    return PLA_INPUT_DONTCARE;
  }
  throw new Error('PLA: invalid input bit "' + ch + '" (expected 0, 1 or -)');
}

/** Normalizes one output cell to '0', '1' or 'X'. */
export function normalizePlaOutputBit(ch: string): string {
  if (ch === '0' || ch === '1') {
    return ch;
  }
  if (ch === 'X' || ch === 'x' || ch === '-') {
    return PLA_OUTPUT_DONTCARE;
  }
  throw new Error('PLA: invalid output bit "' + ch + '" (expected 0, 1 or X)');
}

function normalizeInputText(text: string): string {
  let out: string = '';
  for (let i: number = 0; i < text.length; i++) {
    try {
      out += normalizePlaInputBit(text.charAt(i));
    } catch (err) {
      throw new Error('PLA: invalid input bit "' + text.charAt(i) +
        '" in "' + text + '" (expected 0, 1, - or x)');
    }
  }
  return out;
}

function normalizeOutputText(text: string): string {
  let out: string = '';
  for (let i: number = 0; i < text.length; i++) {
    try {
      out += normalizePlaOutputBit(text.charAt(i));
    } catch (err) {
      throw new Error('PLA: invalid output bit "' + text.charAt(i) +
        '" in "' + text + '" (expected 0, 1, X or x)');
    }
  }
  return out;
}

function flipBit(ch: string): string {
  if (ch === '0') {
    return '1';
  }
  if (ch === '1') {
    return '0';
  }
  return ch;
}

function stripPlaSeparators(text: string): string {
  return text.replace(/[|\s]/g, '').trim();
}

function resizeBits(bits: string, newWidth: number, pad: string): string {
  if (bits.length === newWidth) {
    return bits;
  }
  if (bits.length > newWidth) {
    return bits.substring(bits.length - newWidth);
  }
  let out: string = '';
  const padding: number = newWidth - bits.length;
  for (let i: number = 0; i < padding; i++) {
    out += pad;
  }
  return out + bits;
}

function resizeFlags(flags: boolean[], newWidth: number): boolean[] {
  const out: boolean[] = new Array<boolean>(newWidth);
  for (let i: number = 0; i < newWidth; i++) {
    out[i] = false;
  }
  if (flags.length >= newWidth) {
    const offset: number = flags.length - newWidth;
    for (let i: number = 0; i < newWidth; i++) {
      out[i] = flags[offset + i];
    }
  } else {
    const offset: number = newWidth - flags.length;
    for (let i: number = 0; i < flags.length; i++) {
      out[offset + i] = flags[i];
    }
  }
  return out;
}

function checkNegationFlags(flags: boolean[], width: number, name: string): boolean[] {
  if (!Array.isArray(flags)) {
    throw new Error('PLA: ' + name + ' must be a boolean array');
  }
  if (flags.length !== width) {
    throw new Error('PLA: ' + name + ' has ' + flags.length +
      ' entries but width is ' + width);
  }
  const out: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    if (typeof flags[i] !== 'boolean') {
      throw new Error('PLA: ' + name + ' entry ' + i + ' is not boolean');
    }
    out[i] = flags[i];
  }
  return out;
}

function escapeLatex(text: string): string {
  let out: string = '';
  for (let i: number = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === '\\' || ch === '&' || ch === '%' || ch === '$' ||
      ch === '#' || ch === '_' || ch === '{' || ch === '}') {
      out += '\\' + ch;
    } else if (ch === '^') {
      out += '\\^{}';
    } else if (ch === '~') {
      out += '\\~{}';
    } else {
      out += ch;
    }
  }
  return out;
}

/** One PLA product-term row. Strings are most-significant bit first. */
export class PlaTerm {
  inputs: string;
  outputs: string;
  comment: string;

  constructor(inputs: string, outputs: string, comment: string = '') {
    if (typeof inputs !== 'string' || typeof outputs !== 'string') {
      throw new Error('PLA: term inputs/outputs must be strings');
    }
    this.inputs = normalizeInputText(inputs);
    this.outputs = normalizeOutputText(outputs);
    this.comment = typeof comment === 'string' ? comment : '';
  }

  validate(inWidth: number, outWidth: number): void {
    if (this.inputs.length !== inWidth) {
      throw new Error('PLA: row has ' + this.inputs.length +
        ' input bits but in_width is ' + inWidth);
    }
    if (this.outputs.length !== outWidth) {
      throw new Error('PLA: row has ' + this.outputs.length +
        ' output bits but out_width is ' + outWidth);
    }
  }

  clone(): PlaTerm {
    return new PlaTerm(this.inputs, this.outputs, this.comment);
  }

  /** Row text in the editor convention: 0/1/- inputs and 0/1/X outputs. */
  toDisplayString(): string {
    let line: string = this.inputs + ' ' + this.outputs;
    if (this.comment.trim().length > 0) {
      line += ' # ' + this.comment.trim();
    }
    return line;
  }

  toString(): string {
    return this.toDisplayString();
  }
}

class PlaNegationDirective {
  readonly kind: string;
  readonly bits: string;
  readonly line: number;

  constructor(kind: string, bits: string, line: number) {
    this.kind = kind;
    this.bits = bits;
    this.line = line;
  }
}

/** Editable PLA product-term table with optional input/output negation flags. */
export class PlaTable {
  private inWidthValue: number;
  private outWidthValue: number;
  private termList: PlaTerm[];
  private inputNegationFlags: boolean[];
  private outputNegationFlags: boolean[];

  constructor(inWidth: number = 2, outWidth: number = 2,
    terms: PlaTerm[] = [], inputNegations: boolean[] = [],
    outputNegations: boolean[] = []) {
    checkWidthValue(inWidth, MAX_PLA_INPUTS, 'inWidth');
    checkWidthValue(outWidth, MAX_PLA_OUTPUTS, 'outWidth');
    this.inWidthValue = inWidth;
    this.outWidthValue = outWidth;
    this.inputNegationFlags = PlaTable.makeFlags(inputNegations, inWidth,
      'inputNegations');
    this.outputNegationFlags = PlaTable.makeFlags(outputNegations, outWidth,
      'outputNegations');
    this.termList = [];
    if (!Array.isArray(terms)) {
      throw new Error('PLA: terms must be an array');
    }
    this.checkTermCount(terms.length);
    for (let i: number = 0; i < terms.length; i++) {
      const term: PlaTerm = terms[i];
      if (term === null || term === undefined) {
        throw new Error('PLA: term ' + i + ' is missing');
      }
      term.validate(inWidth, outWidth);
      this.termList.push(term.clone());
    }
  }

  private static makeFlags(flags: boolean[], width: number, name: string): boolean[] {
    if (!Array.isArray(flags) || flags.length === 0) {
      const empty: boolean[] = new Array<boolean>(width);
      for (let i: number = 0; i < width; i++) {
        empty[i] = false;
      }
      return empty;
    }
    return checkNegationFlags(flags, width, name);
  }

  private checkTermCount(count: number): void {
    if (!Number.isSafeInteger(count) || count < 0 || count > MAX_PLA_TERMS) {
      throw new Error('PLA: term count must be in 0..' + MAX_PLA_TERMS +
        ', got ' + count);
    }
  }

  /** Parses PLA standard text. Widths are inferred from the first row when 0. */
  static parse(text: string, inWidth: number = 0, outWidth: number = 0): PlaTable {
    if (typeof text !== 'string') {
      throw new Error('PLA: table text must be a string');
    }
    if (inWidth !== 0) {
      checkWidthValue(inWidth, MAX_PLA_INPUTS, 'inWidth');
    }
    if (outWidth !== 0) {
      checkWidthValue(outWidth, MAX_PLA_OUTPUTS, 'outWidth');
    }
    const lines: string[] = text.split(/\r?\n|\r/);
    const terms: PlaTerm[] = [];
    const directives: PlaNegationDirective[] = [];
    let widthIn: number = inWidth;
    let widthOut: number = outWidth;
    let seenRow: boolean = false;
    for (let lineIndex: number = 0; lineIndex < lines.length; lineIndex++) {
      const rawLine: string = lines[lineIndex];
      const directive: PlaNegationDirective | null =
        PlaTable.parseDirectiveLine(rawLine, lineIndex + 1);
      if (directive !== null) {
        directives.push(directive);
        continue;
      }
      const hash: number = rawLine.indexOf('#');
      const code: string = (hash >= 0 ? rawLine.substring(0, hash) : rawLine).trim();
      const comment: string = hash >= 0 ? rawLine.substring(hash + 1).trim() : '';
      if (code.length === 0) {
        continue;
      }
      let inputText: string = '';
      let outputText: string = '';
      if (code.indexOf('||') >= 0) {
        const sep: number = code.indexOf('||');
        inputText = stripPlaSeparators(code.substring(0, sep));
        outputText = stripPlaSeparators(code.substring(sep + 2));
      } else if (code.indexOf('|') >= 0) {
        const sep: number = code.indexOf('|');
        inputText = stripPlaSeparators(code.substring(0, sep));
        outputText = stripPlaSeparators(code.substring(sep + 1));
      } else {
        const tokens: string[] = code.split(/\s+/);
        if (tokens.length !== 2) {
          throw new Error('PLA: invalid table row ' + (lineIndex + 1) +
            ' "' + rawLine.trim() + '"');
        }
        inputText = tokens[0];
        outputText = tokens[1];
      }
      if (inputText.length === 0 && outputText.length === 0) {
        continue;
      }
      let normalizedInput: string = '';
      let normalizedOutput: string = '';
      try {
        normalizedInput = normalizeInputText(inputText);
      } catch (err) {
        throw new Error('PLA: invalid input bit in row ' + (lineIndex + 1) +
          ' "' + rawLine.trim() + '"');
      }
      try {
        normalizedOutput = normalizeOutputText(outputText);
      } catch (err) {
        throw new Error('PLA: invalid output bit in row ' + (lineIndex + 1) +
          ' "' + rawLine.trim() + '"');
      }
      if (!seenRow) {
        seenRow = true;
        if (widthIn === 0) {
          widthIn = normalizedInput.length;
          checkWidthValue(widthIn, MAX_PLA_INPUTS, 'inWidth');
        }
        if (widthOut === 0) {
          widthOut = normalizedOutput.length;
          checkWidthValue(widthOut, MAX_PLA_OUTPUTS, 'outWidth');
        }
      }
      if (normalizedInput.length !== widthIn) {
        throw new Error('PLA: row ' + (lineIndex + 1) + ' has ' +
          normalizedInput.length + ' input bits but in_width is ' + widthIn);
      }
      if (normalizedOutput.length !== widthOut) {
        throw new Error('PLA: row ' + (lineIndex + 1) + ' has ' +
          normalizedOutput.length + ' output bits but out_width is ' + widthOut);
      }
      if (terms.length >= MAX_PLA_TERMS) {
        throw new Error('PLA: too many product terms (max ' + MAX_PLA_TERMS + ')');
      }
      terms.push(new PlaTerm(normalizedInput, normalizedOutput, comment));
    }
    if (widthIn === 0) {
      widthIn = 2;
    }
    if (widthOut === 0) {
      widthOut = 2;
    }
    const table: PlaTable = new PlaTable(widthIn, widthOut, terms);
    for (let i: number = 0; i < directives.length; i++) {
      table.applyDirective(directives[i]);
    }
    return table;
  }

  private static parseDirectiveLine(rawLine: string,
    lineNumber: number): PlaNegationDirective | null {
    const trimmed: string = rawLine.trim();
    if (!trimmed.startsWith('#')) {
      return null;
    }
    const body: string = trimmed.substring(1).trim();
    const lower: string = body.toLowerCase();
    const inputPrefixes: string[] = ['input_negations', 'input-negations',
      'input negations', 'negate_inputs', 'negate-inputs', 'negate_input'];
    const outputPrefixes: string[] = ['output_negations', 'output-negations',
      'output negations', 'negate_outputs', 'negate-outputs', 'negate_output'];
    let kind: string = '';
    let rest: string = '';
    for (let i: number = 0; i < inputPrefixes.length; i++) {
      const prefix: string = inputPrefixes[i];
      if (lower.startsWith(prefix)) {
        kind = 'input';
        rest = body.substring(prefix.length).trim();
        break;
      }
    }
    if (kind.length === 0) {
      for (let i: number = 0; i < outputPrefixes.length; i++) {
        const prefix: string = outputPrefixes[i];
        if (lower.startsWith(prefix)) {
          kind = 'output';
          rest = body.substring(prefix.length).trim();
          break;
        }
      }
    }
    if (kind.length === 0) {
      return null;
    }
    if (rest.startsWith('=') || rest.startsWith(':')) {
      rest = rest.substring(1).trim();
    }
    if (rest.length === 0) {
      throw new Error('PLA: missing ' + kind + ' negation bits on line ' + lineNumber);
    }
    if (!/^[01]+$/.test(rest)) {
      throw new Error('PLA: invalid ' + kind + ' negation bits "' + rest +
        '" on line ' + lineNumber);
    }
    return new PlaNegationDirective(kind, rest, lineNumber);
  }

  private applyDirective(directive: PlaNegationDirective): void {
    if (directive.kind === 'input') {
      if (directive.bits.length !== this.inWidthValue) {
        throw new Error('PLA: input negation width ' + directive.bits.length +
          ' does not match ' + this.inWidthValue + ' on line ' + directive.line);
      }
      for (let i: number = 0; i < this.inWidthValue; i++) {
        this.inputNegationFlags[i] = directive.bits.charAt(i) === '1';
      }
    } else {
      if (directive.bits.length !== this.outWidthValue) {
        throw new Error('PLA: output negation width ' + directive.bits.length +
          ' does not match ' + this.outWidthValue + ' on line ' + directive.line);
      }
      for (let i: number = 0; i < this.outWidthValue; i++) {
        this.outputNegationFlags[i] = directive.bits.charAt(i) === '1';
      }
    }
  }

  /** Builds a table from standard PLA component attributes when present. */
  static fromAttributes(attrs: Record<string, string>): PlaTable {
    let inWidth: number = 2;
    let outWidth: number = 2;
    let tableText: string = '';
    const keys: string[] = Object.keys(attrs);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i].toLowerCase();
      if (key === 'in_width' || key === 'inwidth') {
        inWidth = PlaTable.parseDimension(attrs[keys[i]], 'in_width');
      } else if (key === 'out_width' || key === 'outwidth') {
        outWidth = PlaTable.parseDimension(attrs[keys[i]], 'out_width');
      } else if (key === 'table') {
        tableText = attrs[keys[i]];
      }
    }
    if (tableText.trim().length === 0) {
      return new PlaTable(inWidth, outWidth, []);
    }
    return PlaTable.parse(tableText, inWidth, outWidth);
  }

  private static parseDimension(raw: string, name: string): number {
    let text: string = raw.trim();
    if (text.startsWith('/')) {
      text = text.substring(1);
    }
    if (!/^\d+$/.test(text)) {
      throw new Error('PLA: ' + name + ' must be an integer, got "' + raw + '"');
    }
    const value: number = Number(text);
    const maximum: number = name === 'in_width' ? MAX_PLA_INPUTS : MAX_PLA_OUTPUTS;
    checkWidthValue(value, maximum, name);
    return value;
  }

  inSize(): number {
    return this.inWidthValue;
  }

  outSize(): number {
    return this.outWidthValue;
  }

  inputWidth(): number {
    return this.inWidthValue;
  }

  outputWidth(): number {
    return this.outWidthValue;
  }

  rowCount(): number {
    return this.termList.length;
  }

  rows(): PlaTerm[] {
    return this.termList.slice();
  }

  getTerm(index: number): PlaTerm {
    this.checkIndex(index);
    return this.termList[index];
  }

  insertTerm(index: number, inputs?: string, outputs?: string,
    comment: string = ''): PlaTerm {
    if (!Number.isSafeInteger(index) || index < 0 || index > this.termList.length) {
      throw new Error('PLA: insert index ' + index + ' is out of range 0..' +
        this.termList.length);
    }
    if (this.termList.length >= MAX_PLA_TERMS) {
      throw new Error('PLA: too many product terms (max ' + MAX_PLA_TERMS + ')');
    }
    const inText: string = inputs === undefined || inputs === null ?
      this.zeroInputs() : inputs;
    const outText: string = outputs === undefined || outputs === null ?
      this.zeroOutputs() : outputs;
    const term: PlaTerm = new PlaTerm(inText, outText, comment);
    term.validate(this.inWidthValue, this.outWidthValue);
    this.termList.splice(index, 0, term);
    return term;
  }

  addTerm(inputs?: string, outputs?: string, comment: string = ''): PlaTerm {
    return this.insertTerm(this.termList.length, inputs, outputs, comment);
  }

  addRow(inputs?: string, outputs?: string, comment: string = ''): PlaTerm {
    return this.addTerm(inputs, outputs, comment);
  }

  removeTerm(index: number): boolean {
    this.checkIndex(index);
    this.termList.splice(index, 1);
    return true;
  }

  removeRow(index: number): boolean {
    return this.removeTerm(index);
  }

  setTerm(index: number, inputs: string, outputs: string,
    comment: string = ''): PlaTerm {
    this.checkIndex(index);
    const term: PlaTerm = new PlaTerm(inputs, outputs, comment);
    term.validate(this.inWidthValue, this.outWidthValue);
    this.termList[index] = term;
    return term;
  }

  setComment(index: number, comment: string): void {
    this.checkIndex(index);
    this.termList[index].comment = typeof comment === 'string' ? comment : '';
  }

  setInputBit(row: number, column: number, ch: string): void {
    this.checkIndex(row);
    if (!Number.isSafeInteger(column) || column < 0 || column >= this.inWidthValue) {
      throw new Error('PLA: input column ' + column + ' is out of range 0..' +
        (this.inWidthValue - 1));
    }
    const bit: string = normalizePlaInputBit(ch);
    const term: PlaTerm = this.termList[row];
    term.inputs = term.inputs.substring(0, column) + bit +
      term.inputs.substring(column + 1);
  }

  setOutputBit(row: number, column: number, ch: string): void {
    this.checkIndex(row);
    if (!Number.isSafeInteger(column) || column < 0 || column >= this.outWidthValue) {
      throw new Error('PLA: output column ' + column + ' is out of range 0..' +
        (this.outWidthValue - 1));
    }
    const bit: string = normalizePlaOutputBit(ch);
    const term: PlaTerm = this.termList[row];
    term.outputs = term.outputs.substring(0, column) + bit +
      term.outputs.substring(column + 1);
  }

  cycleInputBit(row: number, column: number): string {
    this.checkIndex(row);
    if (column < 0 || column >= this.inWidthValue) {
      throw new Error('PLA: input column ' + column + ' is out of range');
    }
    const current: string = this.termList[row].inputs.charAt(column);
    const next: string = current === '0' ? '1' : (current === '1' ? '-' : '0');
    this.setInputBit(row, column, next);
    return next;
  }

  cycleOutputBit(row: number, column: number): string {
    this.checkIndex(row);
    if (column < 0 || column >= this.outWidthValue) {
      throw new Error('PLA: output column ' + column + ' is out of range');
    }
    const current: string = this.termList[row].outputs.charAt(column);
    const next: string = current === '0' ? '1' : (current === '1' ? 'X' : '0');
    this.setOutputBit(row, column, next);
    return next;
  }

  clear(): void {
    this.termList = [];
  }

  /** Resizes input/output counts, keeping the least-significant bits. */
  resize(inWidth: number, outWidth: number): void {
    checkWidthValue(inWidth, MAX_PLA_INPUTS, 'inWidth');
    checkWidthValue(outWidth, MAX_PLA_OUTPUTS, 'outWidth');
    const newTerms: PlaTerm[] = new Array<PlaTerm>(this.termList.length);
    for (let i: number = 0; i < this.termList.length; i++) {
      const old: PlaTerm = this.termList[i];
      const newInputs: string = resizeBits(old.inputs, inWidth, '0');
      const newOutputs: string = resizeBits(old.outputs, outWidth, '0');
      newTerms[i] = new PlaTerm(newInputs, newOutputs, old.comment);
    }
    this.inWidthValue = inWidth;
    this.outWidthValue = outWidth;
    this.termList = newTerms;
    this.inputNegationFlags = resizeFlags(this.inputNegationFlags, inWidth);
    this.outputNegationFlags = resizeFlags(this.outputNegationFlags, outWidth);
  }

  /** Replaces the rows from standard text, keeping the current widths/flags. */
  loadStandardText(text: string): number {
    const parsed: PlaTable = PlaTable.parse(text, this.inWidthValue,
      this.outWidthValue);
    this.termList = [];
    const rows: PlaTerm[] = parsed.rows();
    for (let i: number = 0; i < rows.length; i++) {
      this.termList.push(rows[i].clone());
    }
    return this.termList.length;
  }

  inputNegations(): boolean[] {
    return this.inputNegationFlags.slice();
  }

  outputNegations(): boolean[] {
    return this.outputNegationFlags.slice();
  }

  setInputNegations(values: boolean[]): void {
    this.inputNegationFlags = checkNegationFlags(values, this.inWidthValue,
      'inputNegations');
  }

  setOutputNegations(values: boolean[]): void {
    this.outputNegationFlags = checkNegationFlags(values, this.outWidthValue,
      'outputNegations');
  }

  inputNegated(index: number): boolean {
    return this.isInputNegated(index);
  }

  outputNegated(index: number): boolean {
    return this.isOutputNegated(index);
  }

  xorArray(): boolean[] {
    return this.outputNegations();
  }

  hasNegations(): boolean {
    for (let i: number = 0; i < this.inputNegationFlags.length; i++) {
      if (this.inputNegationFlags[i]) {
        return true;
      }
    }
    for (let j: number = 0; j < this.outputNegationFlags.length; j++) {
      if (this.outputNegationFlags[j]) {
        return true;
      }
    }
    return false;
  }

  isInputNegated(index: number): boolean {
    if (index < 0 || index >= this.inWidthValue) {
      throw new Error('PLA: input negation index ' + index + ' is out of range');
    }
    return this.inputNegationFlags[index];
  }

  isOutputNegated(index: number): boolean {
    if (index < 0 || index >= this.outWidthValue) {
      throw new Error('PLA: output negation index ' + index + ' is out of range');
    }
    return this.outputNegationFlags[index];
  }

  setInputNegated(index: number, value: boolean): void {
    if (index < 0 || index >= this.inWidthValue) {
      throw new Error('PLA: input negation index ' + index + ' is out of range');
    }
    this.inputNegationFlags[index] = value;
  }

  setOutputNegated(index: number, value: boolean): void {
    if (index < 0 || index >= this.outWidthValue) {
      throw new Error('PLA: output negation index ' + index + ' is out of range');
    }
    this.outputNegationFlags[index] = value;
  }

  toggleInputNegated(index: number): boolean {
    const next: boolean = !this.isInputNegated(index);
    this.setInputNegated(index, next);
    return next;
  }

  toggleOutputNegated(index: number): boolean {
    const next: boolean = !this.isOutputNegated(index);
    this.setOutputNegated(index, next);
    return next;
  }

  /**
   * Evaluates one input bit string (MSB first) with first-match semantics.
   * Passed input 'x'/'X' bits are treated as 1, matching upstream
   * Value.toLongValue() (-1) behaviour for unknown inputs. Output 'X' cells
   * (unconnected OR nodes) contribute zero, as upstream Row.getOutput() does.
   */
  evaluate(inputBits: string): string {
    if (typeof inputBits !== 'string' || inputBits.length !== this.inWidthValue) {
      throw new Error('PLA: input must contain ' + this.inWidthValue + ' bits');
    }
    for (let i: number = 0; i < inputBits.length; i++) {
      const ch: string = inputBits.charAt(i);
      if (ch !== '0' && ch !== '1' && ch !== 'x' && ch !== 'X') {
        throw new Error('PLA: invalid input value bit "' + ch + '"');
      }
    }
    for (let r: number = 0; r < this.termList.length; r++) {
      const term: PlaTerm = this.termList[r];
      let matches: boolean = true;
      for (let i: number = 0; i < this.inWidthValue; i++) {
        const raw: string = inputBits.charAt(i);
        const known: string = raw === 'x' || raw === 'X' ? '1' : raw;
        const effective: string = this.inputNegationFlags[i] ? flipBit(known) : known;
        const want: string = term.inputs.charAt(i);
        if (want !== '-' && want !== effective) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return this.applyOutputNegation(this.knownOutput(term.outputs));
      }
    }
    return this.applyOutputNegation(this.zeroOutputs());
  }

  /** Evaluates a Value on the input port and returns the output bus Value. */
  evaluateValue(input: Value): Value {
    const known: boolean = input !== null && input !== undefined &&
      input.width() === this.inWidthValue && input.isFullyDefined();
    let inputBits: string = '';
    for (let i: number = 0; i < this.inWidthValue; i++) {
      if (!known) {
        inputBits += '1';
      } else {
        const bitIndex: number = this.inWidthValue - 1 - i;
        inputBits += input.get(bitIndex).equals(Value.TRUE) ? '1' : '0';
      }
    }
    const outputBits: string = this.evaluate(inputBits);
    const sigs: Sig[] = new Array<Sig>(this.outWidthValue);
    for (let j: number = 0; j < this.outWidthValue; j++) {
      const ch: string = outputBits.charAt(this.outWidthValue - 1 - j);
      sigs[j] = ch === '1' ? Sig.ONE : Sig.ZERO;
    }
    return Value.create(sigs);
  }

  private knownOutput(bits: string): string {
    let out: string = '';
    for (let i: number = 0; i < bits.length; i++) {
      out += bits.charAt(i) === '1' ? '1' : '0';
    }
    return out;
  }

  private applyOutputNegation(bits: string): string {
    let out: string = '';
    for (let i: number = 0; i < bits.length; i++) {
      const ch: string = bits.charAt(i);
      if (this.outputNegationFlags[i]) {
        out += flipBit(ch);
      } else {
        out += ch;
      }
    }
    return out;
  }

  private zeroInputs(): string {
    let out: string = '';
    for (let i: number = 0; i < this.inWidthValue; i++) {
      out += '0';
    }
    return out;
  }

  private zeroOutputs(): string {
    let out: string = '';
    for (let i: number = 0; i < this.outWidthValue; i++) {
      out += '0';
    }
    return out;
  }

  private checkIndex(index: number): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.termList.length) {
      throw new Error('PLA: row index ' + index + ' is out of range 0..' +
        (this.termList.length - 1));
    }
  }

  clone(): PlaTable {
    return new PlaTable(this.inWidthValue, this.outWidthValue, this.termList,
      this.inputNegationFlags, this.outputNegationFlags);
  }

  copyFrom(other: PlaTable): void {
    if (other === null || other === undefined) {
      throw new Error('PLA: source table is missing');
    }
    this.inWidthValue = other.inWidthValue;
    this.outWidthValue = other.outWidthValue;
    this.termList = [];
    for (let i: number = 0; i < other.termList.length; i++) {
      this.termList.push(other.termList[i].clone());
    }
    this.inputNegationFlags = other.inputNegationFlags.slice();
    this.outputNegationFlags = other.outputNegationFlags.slice();
  }

  /**
   * Standard Logisim PLA text: one compact "inputs outputs" row per line with
   * 'x' for don't care, comments after '#'. Optional polarity flags round-trip
   * through "# input_negations <bits>" / "# output_negations <bits>" comment
   * lines, matching the Android PlaTable metadata format.
   */
  toStandardText(): string {
    let out: string = '';
    if (PlaTable.hasAnyFlag(this.inputNegationFlags)) {
      out += '# input_negations ' + PlaTable.flagString(this.inputNegationFlags) + '\n';
    }
    if (PlaTable.hasAnyFlag(this.outputNegationFlags)) {
      out += '# output_negations ' + PlaTable.flagString(this.outputNegationFlags) + '\n';
    }
    for (let r: number = 0; r < this.termList.length; r++) {
      const term: PlaTerm = this.termList[r];
      let inputs: string = '';
      let outputs: string = '';
      for (let i: number = 0; i < this.inWidthValue; i++) {
        const ch: string = term.inputs.charAt(i);
        inputs += ch === '-' ? 'x' : ch;
      }
      for (let j: number = 0; j < this.outWidthValue; j++) {
        const ch: string = term.outputs.charAt(j);
        outputs += ch === 'X' ? 'x' : ch;
      }
      out += inputs + ' ' + outputs;
      if (term.comment.trim().length > 0) {
        out += ' # ' + term.comment.trim();
      }
      out += '\n';
    }
    return out;
  }

  private static hasAnyFlag(flags: boolean[]): boolean {
    for (let i: number = 0; i < flags.length; i++) {
      if (flags[i]) {
        return true;
      }
    }
    return false;
  }

  private static flagString(flags: boolean[]): string {
    let out: string = '';
    for (let i: number = 0; i < flags.length; i++) {
      out += flags[i] ? '1' : '0';
    }
    return out;
  }

  toStandardString(): string {
    return this.toStandardText();
  }

  /** Text form written by upstream PlaTable.save: header comment plus table. */
  toFileString(): string {
    return '# Logisim PLA program table\n' + this.toStandardText();
  }

  /** Editor-facing text with the raw 0/1/- and 0/1/X cells. */
  toDisplayText(): string {
    let out: string = '';
    for (let r: number = 0; r < this.termList.length; r++) {
      out += this.termList[r].toDisplayString() + '\n';
    }
    return out;
  }

  /**
   * LaTeX tabular export matching the Android PlaTable layout:
   * $I_{n-1}$..$I_0$ | $O_{m-1}$..$O_0$, one row per product term.
   */
  toLatex(inputLabels: string[] = [], outputLabels: string[] = []): string {
    const inLabels: string[] = PlaTable.labelsFor(this.inWidthValue, inputLabels,
      'inputLabels');
    const outLabels: string[] = PlaTable.labelsFor(this.outWidthValue,
      outputLabels, 'outputLabels');
    let columns: string = '';
    for (let i: number = 0; i < this.inWidthValue; i++) {
      columns += 'c';
    }
    columns += '|';
    for (let j: number = 0; j < this.outWidthValue; j++) {
      columns += 'c';
    }
    let out: string = '\\begin{center}\n\\begin{tabular}{' + columns + '}\n';
    let header: string = '';
    for (let i: number = 0; i < this.inWidthValue; i++) {
      const label: string = inputLabels.length > 0 ? inLabels[i] :
        '$I_{' + (this.inWidthValue - 1 - i) + '}$';
      if (i > 0) {
        header += ' & ';
      }
      header += label;
    }
    for (let j: number = 0; j < this.outWidthValue; j++) {
      const label: string = outputLabels.length > 0 ? outLabels[j] :
        '$O_{' + (this.outWidthValue - 1 - j) + '}$';
      header += ' & ' + label;
    }
    out += header + ' \\\\\n\\hline\n';
    for (let r: number = 0; r < this.termList.length; r++) {
      const term: PlaTerm = this.termList[r];
      let line: string = '';
      for (let i: number = 0; i < this.inWidthValue; i++) {
        if (i > 0) {
          line += ' & ';
        }
        line += PlaTable.latexCell(term.inputs.charAt(i));
      }
      for (let j: number = 0; j < this.outWidthValue; j++) {
        line += ' & ' + PlaTable.latexCell(term.outputs.charAt(j));
      }
      out += line + ' \\\\\n';
    }
    out += '\\end{tabular}\n\\end{center}';
    return out;
  }

  private static latexCell(ch: string): string {
    if (ch === '-') {
      return '$-$';
    }
    if (ch === 'X' || ch === 'x') {
      return '$x$';
    }
    return ch;
  }

  private static labelsFor(width: number, labels: string[],
    name: string): string[] {
    if (labels === null || labels === undefined) {
      throw new Error('PLA: ' + name + ' must be an array');
    }
    if (labels.length === 0) {
      return [];
    }
    if (labels.length !== width) {
      throw new Error('PLA: ' + name + ' has ' + labels.length +
        ' entries but width is ' + width);
    }
    const out: string[] = new Array<string>(width);
    for (let i: number = 0; i < width; i++) {
      const label: string = labels[i];
      if (typeof label !== 'string' || label.length === 0) {
        throw new Error('PLA: ' + name + ' entry ' + i + ' must be non-empty');
      }
      out[i] = label.indexOf('$') >= 0 || label.indexOf('\\') >= 0 ?
        label : escapeLatex(label);
    }
    return out;
  }

  /** Validates dimensions, flags, row widths and cell characters. */
  validate(): void {
    checkWidthValue(this.inWidthValue, MAX_PLA_INPUTS, 'inWidth');
    checkWidthValue(this.outWidthValue, MAX_PLA_OUTPUTS, 'outWidth');
    if (this.inputNegationFlags.length !== this.inWidthValue ||
      this.outputNegationFlags.length !== this.outWidthValue) {
      throw new Error('PLA: negation flag width mismatch');
    }
    this.checkTermCount(this.termList.length);
    for (let i: number = 0; i < this.termList.length; i++) {
      this.termList[i].validate(this.inWidthValue, this.outWidthValue);
    }
  }

  /** Writes in_width, out_width and table attributes into a component record. */
  writeToAttributes(attributes: Record<string, string>): void {
    attributes['in_width'] = String(this.inWidthValue);
    attributes['out_width'] = String(this.outWidthValue);
    attributes['table'] = this.toStandardText();
  }

  toString(): string {
    return this.toStandardText();
  }
}
