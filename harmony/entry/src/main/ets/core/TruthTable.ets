/**
 * Logisim Mobile - exhaustive truth table for a combinational evaluator.
 *
 * The table enumerates every boolean assignment of the named inputs (at most
 * MAX_TRUTH_TABLE_INPUTS), in binary counting order: the first name is the
 * most significant bit, so the last name toggles fastest. Input order is
 * fixed by the constructor and every row keeps that order.
 *
 * Evaluator results are kept verbatim, including UNKNOWN (X) and ERROR (E)
 * values; nothing is collapsed to a boolean. If the evaluator throws, the row
 * keeps a single error value so the assignment still appears in the table.
 *
 * The evaluator is called with a synthetic ComponentNode whose inputs are
 * one-bit ports in name order. Its outputs are one-bit ports by default;
 * pass outputWidths when the evaluator reads node.outputWidth() for wider
 * outputs. Output labels default to out0, out1, ...
 */

import { ComponentNode, Evaluator, Port } from './ComponentNode';
import { MAX_WIDTH, Value } from './Value';

/** Largest supported number of table inputs. */
export const MAX_TRUTH_TABLE_INPUTS: number = 10;

const DEFAULT_OUTPUT_WIDTH: number = 1;

/** One assignment: input bits in constructor order and evaluator outputs. */
export class Row {
  readonly inputs: Value[];
  readonly outputs: Value[];

  constructor(inputs: Value[], outputs: Value[]) {
    if (inputs === null || inputs === undefined) {
      throw new Error('Row inputs are missing');
    }
    if (outputs === null || outputs === undefined) {
      throw new Error('Row outputs are missing');
    }
    this.inputs = inputs.slice();
    this.outputs = outputs.slice();
  }

  /** CSV line without a trailing newline; X and E stay in the output cells. */
  toCsv(): string {
    const cells: string[] = new Array<string>(this.inputs.length + this.outputs.length);
    let at: number = 0;
    for (let i: number = 0; i < this.inputs.length; i++) {
      cells[at] = TruthTable.csvField(this.inputs[i].toBinaryString());
      at++;
    }
    for (let j: number = 0; j < this.outputs.length; j++) {
      cells[at] = TruthTable.csvField(this.outputs[j].toBinaryString());
      at++;
    }
    return cells.join(',');
  }
}

export class TruthTable {
  readonly inputNames: string[];
  readonly columns: string[];
  readonly header: string;
  readonly rows: Row[];

  /**
   * Evaluates all 2^inputNames.length assignments immediately.
   *
   * outputNames labels the output columns; when omitted they are named
   * out0, out1, ... according to the widest evaluator result. outputWidths
   * configures the synthetic node's output ports for the evaluator; missing
   * entries default to one bit.
   */
  constructor(inputNames: string[], evaluator: Evaluator,
              outputNames: string[] = [], outputWidths: number[] = []) {
    TruthTable.checkInputNames(inputNames);
    if (evaluator === null || evaluator === undefined) {
      throw new Error('TruthTable evaluator is missing');
    }
    const widths: number[] = TruthTable.checkOutputWidths(outputWidths, outputNames.length);
    this.inputNames = inputNames.slice();

    const node: ComponentNode = TruthTable.buildNode(this.inputNames, widths, evaluator);
    const count: number = 1 << this.inputNames.length;
    const table: Row[] = new Array<Row>(count);
    let outputCount: number = 0;
    for (let mask: number = 0; mask < count; mask++) {
      const inputs: Value[] = TruthTable.assignment(mask, this.inputNames.length);
      const outputs: Value[] = TruthTable.evaluate(node, evaluator, inputs);
      if (outputs.length > outputCount) {
        outputCount = outputs.length;
      }
      table[mask] = new Row(inputs, outputs);
    }

    const totalOutputs: number = Math.max(outputCount, outputNames.length);
    const labels: string[] = new Array<string>(this.inputNames.length + totalOutputs);
    let at: number = 0;
    for (let i: number = 0; i < this.inputNames.length; i++) {
      labels[at] = this.inputNames[i];
      at++;
    }
    for (let j: number = 0; j < totalOutputs; j++) {
      labels[at] = j < outputNames.length ? outputNames[j] : 'out' + j;
      at++;
    }

    this.rows = table;
    this.columns = labels;
    this.header = labels.map((name: string): string => TruthTable.csvField(name)).join(',');
  }

  /** Header plus one CSV line per assignment, with a trailing newline. */
  toCsv(): string {
    const lines: string[] = new Array<string>(this.rows.length + 1);
    lines[0] = this.header;
    for (let i: number = 0; i < this.rows.length; i++) {
      lines[i + 1] = this.rows[i].toCsv();
    }
    return lines.join('\n') + '\n';
  }

  private static checkInputNames(inputNames: string[]): void {
    if (!Array.isArray(inputNames)) {
      throw new Error('TruthTable input names must be an array');
    }
    if (inputNames.length < 1 || inputNames.length > MAX_TRUTH_TABLE_INPUTS) {
      throw new Error('TruthTable supports 1..' + MAX_TRUTH_TABLE_INPUTS +
        ' inputs, got ' + inputNames.length);
    }
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < inputNames.length; i++) {
      const name: string = inputNames[i];
      if (typeof name !== 'string' || name.length === 0 || seen.has(name)) {
        throw new Error('TruthTable input name at index ' + i +
          ' must be a unique non-empty string');
      }
      seen.add(name);
    }
  }

  private static checkOutputWidths(outputWidths: number[], outputCount: number): number[] {
    if (!Array.isArray(outputWidths)) {
      throw new Error('TruthTable output widths must be an array');
    }
    const needed: number = Math.max(outputCount, 1);
    const widths: number[] = new Array<number>(needed);
    for (let i: number = 0; i < needed; i++) {
      const width: number = i < outputWidths.length ? outputWidths[i] : DEFAULT_OUTPUT_WIDTH;
      if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
        throw new Error('TruthTable output width at index ' + i +
          ' must be an integer in 1..' + MAX_WIDTH);
      }
      widths[i] = width;
    }
    return widths;
  }

  private static buildNode(inputNames: string[], outputWidths: number[],
                           evaluator: Evaluator): ComponentNode {
    const inputs: Port[] = new Array<Port>(inputNames.length);
    for (let i: number = 0; i < inputNames.length; i++) {
      inputs[i] = new Port(1);
    }
    const outputs: Port[] = new Array<Port>(outputWidths.length);
    for (let j: number = 0; j < outputWidths.length; j++) {
      outputs[j] = new Port(outputWidths[j]);
    }
    return new ComponentNode('truth-table', inputs, outputs, evaluator);
  }

  /** Inputs for one mask; index 0 is the most significant bit. */
  private static assignment(mask: number, inputCount: number): Value[] {
    const inputs: Value[] = new Array<Value>(inputCount);
    for (let i: number = 0; i < inputCount; i++) {
      const shift: number = inputCount - 1 - i;
      const bit: number = Math.floor(mask / (1 << shift)) % 2;
      inputs[i] = bit === 1 ? Value.TRUE : Value.FALSE;
    }
    return inputs;
  }

  private static evaluate(node: ComponentNode, evaluator: Evaluator,
                          inputs: Value[]): Value[] {
    let produced: Value[];
    try {
      produced = evaluator.evaluate(node, inputs);
    } catch (err) {
      const failed: Value[] = new Array<Value>(1);
      failed[0] = Value.error(DEFAULT_OUTPUT_WIDTH);
      return failed;
    }
    if (produced === null || produced === undefined || !Array.isArray(produced)) {
      const missing: Value[] = new Array<Value>(1);
      missing[0] = Value.error(DEFAULT_OUTPUT_WIDTH);
      return missing;
    }
    const outputs: Value[] = new Array<Value>(produced.length);
    for (let i: number = 0; i < produced.length; i++) {
      const value: Value = produced[i];
      outputs[i] = value === null || value === undefined ?
        Value.error(DEFAULT_OUTPUT_WIDTH) : value;
    }
    return outputs;
  }

  static csvField(text: string): string {
    let needsQuotes: boolean = false;
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      if (ch === ',' || ch === '"' || ch === '\n' || ch === '\r') {
        needsQuotes = true;
        break;
      }
    }
    if (!needsQuotes) {
      return text;
    }
    let escaped: string = '';
    for (let i: number = 0; i < text.length; i++) {
      const ch: string = text.charAt(i);
      escaped += ch === '"' ? '""' : ch;
    }
    return '"' + escaped + '"';
  }
}
