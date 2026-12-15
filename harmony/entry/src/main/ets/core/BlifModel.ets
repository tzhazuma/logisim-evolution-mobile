/**
 * Logisim Mobile - combinational BLIF subset model.
 *
 * Supported commands:
 *   .model <name>
 *   .inputs <net>...
 *   .outputs <net>...
 *   .names [<input>...] <output>
 *     <input-pattern> <output-bit>
 *   .end
 *
 * Comments start with '#' and run to the end of a physical line. A trailing
 * backslash continues the statement on the next non-empty line. Truth-table
 * input patterns use '0', '1' and '-' (don't care). Output bits use '0', '1'
 * and 'X'; rows that do not match default to 0. Multiple outputs are expressed
 * with one .names node per output. Intermediate nets are driven by .names
 * nodes and may feed later nodes.
 *
 * Four-state evaluation follows Logisim signal semantics: missing inputs and
 * undriven intermediate nets are UNKNOWN, uncovered outputs default to FALSE,
 * explicit X rows output UNKNOWN, and ERROR propagates with definite mismatch
 * dominating error and a definite 1 dominating error at the cover output.
 *
 * This is deliberately a combinational subset: .latch and .subckt (and any
 * other BLIF command) are rejected with an explicit error rather than being
 * accepted as if the full BLIF language were implemented.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export const BLIF_PORT_INPUT: string = 'input';
export const BLIF_PORT_OUTPUT: string = 'output';

export const BLIF_STATE_ZERO: number = 0;
export const BLIF_STATE_ONE: number = 1;
export const BLIF_STATE_UNKNOWN: number = 2;
export const BLIF_STATE_ERROR: number = 3;

export class BlifPort {
  readonly name: string;
  readonly direction: string;
  readonly width: number;

  constructor(name: string, direction: string, width: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
  }
}

export class BlifTruthRow {
  readonly inputPattern: string;
  readonly output: string;

  constructor(inputPattern: string, output: string) {
    this.inputPattern = inputPattern;
    this.output = output;
  }

  text(): string {
    if (this.inputPattern.length === 0) {
      return this.output;
    }
    return this.inputPattern + ' ' + this.output;
  }
}

export class BlifNamesNode {
  readonly output: string;
  readonly inputs: string[];
  readonly rows: BlifTruthRow[];
  readonly line: number;

  constructor(output: string, inputs: string[], rows: BlifTruthRow[], line: number) {
    this.output = output;
    this.inputs = inputs.slice();
    this.rows = rows.slice();
    this.line = line;
  }
}

class BlifLogicalLine {
  readonly line: number;
  readonly text: string;

  constructor(line: number, text: string) {
    this.line = line;
    this.text = text;
  }
}

export class BlifModel {
  readonly name: string;
  readonly inputNets: string[];
  readonly outputNets: string[];
  readonly inputs: BlifPort[];
  readonly outputs: BlifPort[];
  readonly nodes: BlifNamesNode[];
  private readonly evaluationOrder: BlifNamesNode[];

  private constructor(name: string, inputNets: string[], outputNets: string[],
    nodes: BlifNamesNode[], evaluationOrder: BlifNamesNode[]) {
    this.name = name;
    this.inputNets = inputNets.slice();
    this.outputNets = outputNets.slice();
    this.nodes = nodes.slice();
    this.evaluationOrder = evaluationOrder.slice();
    this.inputs = BlifModel.buildPorts(this.inputNets, BLIF_PORT_INPUT);
    this.outputs = BlifModel.buildPorts(this.outputNets, BLIF_PORT_OUTPUT);
  }

  static parse(source: string): BlifModel {
    if (typeof source !== 'string') {
      throw new Error('BLIF source must be a string');
    }
    const lines: BlifLogicalLine[] = BlifModel.logicalLines(source);
    const declaredInputs: string[] = [];
    const declaredOutputs: string[] = [];
    const inputSet: Set<string> = new Set<string>();
    const outputSet: Set<string> = new Set<string>();
    const nodes: BlifNamesNode[] = [];
    const nodeOutputs: Set<string> = new Set<string>();

    let modelName: string = '';
    let modelSeen: boolean = false;
    let inputsSeen: boolean = false;
    let outputsSeen: boolean = false;
    let endSeen: boolean = false;
    let i: number = 0;

    while (i < lines.length) {
      const logical: BlifLogicalLine = lines[i];
      const lineNo: number = logical.line;
      const text: string = logical.text;
      if (endSeen) {
        throw new Error('BLIF line ' + String(lineNo) + ': content after .end');
      }
      if (!text.startsWith('.')) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': statement must start with ".": ' + text);
      }
      const words: string[] = BlifModel.tokenize(text);
      if (words.length === 0) {
        i++;
        continue;
      }
      const command: string = words[0];
      if (command === '.model') {
        if (words.length !== 2) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .model requires exactly one model name');
        }
        if (modelSeen) {
          throw new Error('BLIF line ' + String(lineNo) + ': duplicate .model statement');
        }
        BlifModel.validateName(words[1], lineNo, 'model name');
        modelName = words[1];
        modelSeen = true;
        i++;
      } else if (command === '.inputs') {
        if (inputsSeen) {
          throw new Error('BLIF line ' + String(lineNo) + ': duplicate .inputs statement');
        }
        if (words.length < 2) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .inputs requires at least one net name');
        }
        for (let w: number = 1; w < words.length; w++) {
          const net: string = words[w];
          BlifModel.validatePortName(net, lineNo);
          if (inputSet.has(net)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': duplicate input net "' + net + '"');
          }
          if (outputSet.has(net)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': net "' + net + '" is declared as both input and output');
          }
          inputSet.add(net);
          declaredInputs.push(net);
        }
        inputsSeen = true;
        i++;
      } else if (command === '.outputs') {
        if (outputsSeen) {
          throw new Error('BLIF line ' + String(lineNo) + ': duplicate .outputs statement');
        }
        if (words.length < 2) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .outputs requires at least one net name');
        }
        for (let w: number = 1; w < words.length; w++) {
          const net: string = words[w];
          BlifModel.validatePortName(net, lineNo);
          if (outputSet.has(net)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': duplicate output net "' + net + '"');
          }
          if (inputSet.has(net)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': net "' + net + '" is declared as both input and output');
          }
          outputSet.add(net);
          declaredOutputs.push(net);
        }
        outputsSeen = true;
        i++;
      } else if (command === '.names') {
        if (words.length < 2) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .names requires an output net');
        }
        const outputNet: string = words[words.length - 1];
        BlifModel.validateOutputNet(outputNet, lineNo);
        if (inputSet.has(outputNet)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .names cannot drive declared input net "' + outputNet + '"');
        }
        if (nodeOutputs.has(outputNet)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': duplicate .names driver for net "' + outputNet + '"');
        }
        const inputNames: string[] = [];
        const localInputs: Set<string> = new Set<string>();
        for (let w: number = 1; w < words.length - 1; w++) {
          const net: string = words[w];
          BlifModel.validateName(net, lineNo, 'net name');
          if (localInputs.has(net)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': duplicate .names input net "' + net + '"');
          }
          localInputs.add(net);
          inputNames.push(net);
        }
        const rows: BlifTruthRow[] = [];
        const rowPatterns: Set<string> = new Set<string>();
        i++;
        while (i < lines.length && !lines[i].text.startsWith('.')) {
          const rowLine: BlifLogicalLine = lines[i];
          const rowWords: string[] = BlifModel.tokenize(rowLine.text);
          let pattern: string = '';
          let outBit: string = '1';
          if (inputNames.length === 0) {
            if (rowWords.length !== 1) {
              throw new Error('BLIF line ' + String(rowLine.line) +
                ': constant truth-table row must be a single 0, 1 or X');
            }
            outBit = rowWords[0];
          } else if (rowWords.length === 2) {
            pattern = rowWords[0];
            outBit = rowWords[1];
          } else if (rowWords.length === 1) {
            pattern = rowWords[0];
          } else {
            throw new Error('BLIF line ' + String(rowLine.line) +
              ': invalid truth-table row "' + rowLine.text + '"');
          }
          if (outBit.length !== 1) {
            throw new Error('BLIF line ' + String(rowLine.line) +
              ': invalid truth-table output bit "' + outBit + '"');
          }
          if (pattern.length !== inputNames.length) {
            throw new Error('BLIF line ' + String(rowLine.line) +
              ': truth-table pattern "' + pattern + '" has width ' + String(pattern.length) +
              ', expected ' + String(inputNames.length));
          }
          if (outBit === 'x') {
            outBit = 'X';
          }
          if (outBit !== '0' && outBit !== '1' && outBit !== 'X') {
            throw new Error('BLIF line ' + String(rowLine.line) +
              ': invalid truth-table output bit "' + outBit + '"');
          }
          for (let c: number = 0; c < pattern.length; c++) {
            const ch: string = pattern.charAt(c);
            if (ch !== '-' && ch !== '0' && ch !== '1') {
              throw new Error('BLIF line ' + String(rowLine.line) +
                ': invalid truth-table input character "' + ch + '"');
            }
          }
          if (rowPatterns.has(pattern)) {
            throw new Error('BLIF line ' + String(rowLine.line) +
              ': duplicate truth-table pattern "' + pattern + '"');
          }
          rowPatterns.add(pattern);
          rows.push(new BlifTruthRow(pattern, outBit));
          i++;
        }
        nodeOutputs.add(outputNet);
        nodes.push(new BlifNamesNode(outputNet, inputNames, rows, lineNo));
      } else if (command === '.end') {
        if (words.length !== 1) {
          throw new Error('BLIF line ' + String(lineNo) + ': .end takes no arguments');
        }
        endSeen = true;
        i++;
      } else if (command === '.latch') {
        throw new Error('BLIF line ' + String(lineNo) +
          ': unsupported command .latch (only the combinational .names subset is implemented)');
      } else if (command === '.subckt') {
        throw new Error('BLIF line ' + String(lineNo) +
          ': unsupported command .subckt (hierarchical BLIF is not implemented)');
      } else {
        throw new Error('BLIF line ' + String(lineNo) +
          ': unknown or unsupported BLIF command "' + command + '"');
      }
    }

    if (!modelSeen) {
      throw new Error('BLIF: missing .model statement');
    }
    if (!endSeen) {
      throw new Error('BLIF: missing .end statement');
    }
    const inputNets: string[] = BlifModel.sortedStrings(declaredInputs);
    const outputNets: string[] = BlifModel.sortedStrings(declaredOutputs);
    const producerByNet: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let n: number = 0; n < nodes.length; n++) {
      producerByNet.set(nodes[n].output, nodes[n]);
    }
    const order: BlifNamesNode[] = BlifModel.buildEvaluationOrder(nodes, producerByNet, inputSet);
    return new BlifModel(modelName, inputNets, outputNets, nodes, order);
  }

  generate(): string {
    const lines: string[] = [];
    lines.push('.model ' + this.name);
    const inputs: string[] = BlifModel.sortedStrings(this.inputNets);
    lines.push(inputs.length === 0 ? '.inputs' : '.inputs ' + inputs.join(' '));
    const outputs: string[] = BlifModel.sortedStrings(this.outputNets);
    lines.push(outputs.length === 0 ? '.outputs' : '.outputs ' + outputs.join(' '));
    const nodes: BlifNamesNode[] = this.nodes.slice();
    nodes.sort((left: BlifNamesNode, right: BlifNamesNode): number =>
      BlifModel.compareStrings(left.output, right.output));
    for (let i: number = 0; i < nodes.length; i++) {
      const node: BlifNamesNode = nodes[i];
      let header: string = '.names';
      for (let j: number = 0; j < node.inputs.length; j++) {
        header += ' ' + node.inputs[j];
      }
      header += ' ' + node.output;
      lines.push(header);
      const rows: BlifTruthRow[] = node.rows.slice();
      rows.sort((left: BlifTruthRow, right: BlifTruthRow): number => {
        const patCmp: number = BlifModel.compareStrings(left.inputPattern, right.inputPattern);
        if (patCmp !== 0) {
          return patCmp;
        }
        return BlifModel.compareStrings(left.output, right.output);
      });
      for (let r: number = 0; r < rows.length; r++) {
        lines.push(rows[r].text());
      }
    }
    lines.push('.end');
    return lines.join('\n') + '\n';
  }

  equals(other: BlifModel): boolean {
    if (this.name !== other.name) {
      return false;
    }
    if (!BlifModel.stringArraysEqual(this.inputNets, other.inputNets)) {
      return false;
    }
    if (!BlifModel.stringArraysEqual(this.outputNets, other.outputNets)) {
      return false;
    }
    if (this.nodes.length !== other.nodes.length) {
      return false;
    }
    const rightByOutput: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let i: number = 0; i < this.nodes.length; i++) {
      rightByOutput.set(other.nodes[i].output, other.nodes[i]);
    }
    for (let i: number = 0; i < this.nodes.length; i++) {
      const node: BlifNamesNode = this.nodes[i];
      const peerValue: BlifNamesNode | undefined = rightByOutput.get(node.output);
      if (peerValue === undefined) {
        return false;
      }
      const peer: BlifNamesNode = peerValue;
      if (!BlifModel.stringArraysEqual(node.inputs, peer.inputs)) {
        return false;
      }
      const rowsLeft: string[] = BlifModel.canonicalRows(node);
      const rowsRight: string[] = BlifModel.canonicalRows(peer);
      if (!BlifModel.stringArraysEqual(rowsLeft, rowsRight)) {
        return false;
      }
    }
    return true;
  }

  evaluate(inputs: Value[]): Value[] {
    if (inputs.length !== this.inputs.length) {
      throw new Error('BLIF model "' + this.name + '" expects ' +
        String(this.inputs.length) + ' input values, got ' + String(inputs.length));
    }
    const levels: Map<string, number> = new Map<string, number>();
    levels.set('$false', BLIF_STATE_ZERO);
    levels.set('$true', BLIF_STATE_ONE);
    levels.set('$undef', BLIF_STATE_UNKNOWN);
    for (let i: number = 0; i < this.inputs.length; i++) {
      const port: BlifPort = this.inputs[i];
      const value: Value = inputs[i];
      for (let j: number = 0; j < port.width; j++) {
        const bit: Value = j < value.width() ? value.get(j) : Value.UNKNOWN;
        levels.set(BlifModel.pinSymbol(port, j), BlifModel.stateFromValueBit(bit));
      }
    }
    for (let k: number = 0; k < this.evaluationOrder.length; k++) {
      const node: BlifNamesNode = this.evaluationOrder[k];
      levels.set(node.output, BlifModel.evaluateNode(node, levels));
    }
    const out: Value[] = new Array<Value>(this.outputs.length);
    for (let i: number = 0; i < this.outputs.length; i++) {
      const port: BlifPort = this.outputs[i];
      const translated: Sig[] = new Array<Sig>(port.width);
      for (let j: number = 0; j < port.width; j++) {
        const symbol: string = BlifModel.pinSymbol(port, j);
        const level: number = levels.has(symbol) ?
          BlifModel.levelOf(levels, symbol) : BLIF_STATE_ZERO;
        translated[j] = BlifModel.sigFromState(level);
      }
      out[i] = Value.create(translated);
    }
    return out;
  }

  private static logicalLines(source: string): BlifLogicalLine[] {
    const physical: string[] = source.split(/\r\n|\r|\n/);
    const result: BlifLogicalLine[] = [];
    let buffer: string = '';
    let startLine: number = 0;
    let pending: boolean = false;
    for (let i: number = 0; i < physical.length; i++) {
      let raw: string = physical[i];
      const hash: number = raw.indexOf('#');
      if (hash >= 0) {
        raw = raw.substring(0, hash);
      }
      let end: number = raw.length;
      while (end > 0 && /\s/.test(raw.charAt(end - 1))) {
        end--;
      }
      let continues: boolean = false;
      if (end > 0 && raw.charAt(end - 1) === '\\') {
        continues = true;
        raw = raw.substring(0, end - 1);
      }
      if (!pending) {
        startLine = i + 1;
        buffer = raw;
        pending = true;
      } else {
        buffer += raw;
      }
      if (!continues) {
        const text: string = buffer.trim();
        if (text.length > 0) {
          result.push(new BlifLogicalLine(startLine, text));
        }
        buffer = '';
        pending = false;
      }
    }
    if (pending) {
      throw new Error('BLIF line ' + String(startLine) +
        ': unterminated line continuation');
    }
    return result;
  }

  private static tokenize(text: string): string[] {
    const parts: string[] = text.split(/\s+/);
    const out: string[] = [];
    for (let i: number = 0; i < parts.length; i++) {
      if (parts[i].length > 0) {
        out.push(parts[i]);
      }
    }
    return out;
  }

  private static validateName(token: string, lineNo: number, role: string): void {
    if (token.length === 0) {
      throw new Error('BLIF line ' + String(lineNo) + ': empty ' + role);
    }
    if (token.charAt(0) === '.') {
      throw new Error('BLIF line ' + String(lineNo) +
        ': invalid ' + role + ' "' + token + '"');
    }
  }

  private static validatePortName(token: string, lineNo: number): void {
    BlifModel.validateName(token, lineNo, 'net name');
    if (token === '$true' || token === '$false' || token === '$undef') {
      throw new Error('BLIF line ' + String(lineNo) +
        ': reserved net name "' + token + '" cannot be a port');
    }
  }

  private static validateOutputNet(token: string, lineNo: number): void {
    BlifModel.validateName(token, lineNo, 'output net name');
    if (token === '$true' || token === '$false' || token === '$undef') {
      throw new Error('BLIF line ' + String(lineNo) +
        ': reserved constant net "' + token + '" cannot be driven by .names');
    }
  }

  private static compareStrings(left: string, right: string): number {
    if (left < right) {
      return -1;
    }
    if (left > right) {
      return 1;
    }
    return 0;
  }

  private static sortedStrings(items: string[]): string[] {
    const arr: string[] = items.slice();
    arr.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return arr;
  }

  private static stringArraysEqual(left: string[], right: string[]): boolean {
    if (left.length !== right.length) {
      return false;
    }
    for (let i: number = 0; i < left.length; i++) {
      if (left[i] !== right[i]) {
        return false;
      }
    }
    return true;
  }

  private static canonicalRows(node: BlifNamesNode): string[] {
    const rows: string[] = new Array<string>(node.rows.length);
    for (let i: number = 0; i < node.rows.length; i++) {
      rows[i] = node.rows[i].text();
    }
    rows.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return rows;
  }

  private static buildPorts(netNames: string[], direction: string): BlifPort[] {
    const sortedNets: string[] = BlifModel.sortedStrings(netNames);
    const maxBitNumbers: Map<string, number> = new Map<string, number>();
    const ports: BlifPort[] = [];
    for (let i: number = 0; i < sortedNets.length; i++) {
      const token: string = sortedNets[i];
      if (token.endsWith(']')) {
        const leftIdx: number = token.lastIndexOf('[');
        if (leftIdx > 0) {
          const bitIndex: string = token.substring(leftIdx + 1, token.length - 1);
          if (/^\d+$/.test(bitIndex)) {
            let num: number = Number.parseInt(bitIndex, 10);
            if (Number.isSafeInteger(num)) {
              const prefix: string = token.substring(0, leftIdx);
              const existing: number | undefined = maxBitNumbers.get(prefix);
              if (existing !== undefined && existing > num) {
                num = existing;
              }
              maxBitNumbers.set(prefix, num);
              continue;
            }
          }
        }
      }
      ports.push(new BlifPort(token, direction, 1));
    }
    const prefixes: string[] = BlifModel.sortedStrings(Array.from(maxBitNumbers.keys()));
    for (let i: number = 0; i < prefixes.length; i++) {
      const prefix: string = prefixes[i];
      const maxNum: number | undefined = maxBitNumbers.get(prefix);
      const width: number = (maxNum === undefined ? 0 : maxNum) + 1;
      if (width > MAX_WIDTH) {
        throw new Error('BLIF port "' + prefix + '" width ' + String(width) +
          ' exceeds maximum ' + String(MAX_WIDTH));
      }
      if (width === 1) {
        ports.push(new BlifPort(prefix + '[0]', direction, 1));
      } else {
        ports.push(new BlifPort(prefix, direction, width));
      }
    }
    return ports;
  }

  private static pinSymbol(port: BlifPort, index: number): string {
    if (port.width === 1) {
      return port.name;
    }
    return port.name + '[' + String(index) + ']';
  }

  private static buildEvaluationOrder(nodes: BlifNamesNode[],
    producerByNet: Map<string, BlifNamesNode>,
    inputSet: Set<string>): BlifNamesNode[] {
    const order: BlifNamesNode[] = [];
    const states: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < nodes.length; i++) {
      BlifModel.visitNode(nodes[i], producerByNet, inputSet, states, order);
    }
    return order;
  }

  private static visitNode(node: BlifNamesNode,
    producerByNet: Map<string, BlifNamesNode>,
    inputSet: Set<string>,
    states: Map<string, number>,
    order: BlifNamesNode[]): void {
    const state: number | undefined = states.get(node.output);
    if (state === 2) {
      return;
    }
    if (state === 1) {
      throw new Error('BLIF line ' + String(node.line) +
        ': combinational cycle involving net "' + node.output + '"');
    }
    states.set(node.output, 1);
    for (let i: number = 0; i < node.inputs.length; i++) {
      const inputNet: string = node.inputs[i];
      if (inputSet.has(inputNet)) {
        continue;
      }
      const dependency: BlifNamesNode | undefined = producerByNet.get(inputNet);
      if (dependency !== undefined) {
        BlifModel.visitNode(dependency, producerByNet, inputSet, states, order);
      }
    }
    states.set(node.output, 2);
    order.push(node);
  }

  private static levelOf(levels: Map<string, number>, net: string): number {
    const level: number | undefined = levels.get(net);
    if (level === undefined) {
      return BLIF_STATE_UNKNOWN;
    }
    return level;
  }

  private static stateFromValueBit(bit: Value): number {
    if (bit.equals(Value.FALSE)) {
      return BLIF_STATE_ZERO;
    }
    if (bit.equals(Value.TRUE)) {
      return BLIF_STATE_ONE;
    }
    if (bit.equals(Value.ERROR)) {
      return BLIF_STATE_ERROR;
    }
    return BLIF_STATE_UNKNOWN;
  }

  private static sigFromState(level: number): Sig {
    if (level === BLIF_STATE_ZERO) {
      return Sig.ZERO;
    }
    if (level === BLIF_STATE_ONE) {
      return Sig.ONE;
    }
    if (level === BLIF_STATE_ERROR) {
      return Sig.ERROR;
    }
    return Sig.UNKNOWN;
  }

  /**
   * Evaluates the cover using four-state signals. Missing inputs are UNKNOWN;
   * rows not covered default to FALSE. A definite mismatch makes a cube FALSE,
   * otherwise ERROR dominates UNKNOWN; a definite 1 output dominates both at
   * the cover output.
   */
  private static evaluateNode(node: BlifNamesNode,
    levels: Map<string, number>): number {
    let hasUnknown: boolean = false;
    let hasError: boolean = false;
    for (let i: number = 0; i < node.rows.length; i++) {
      const row: BlifTruthRow = node.rows[i];
      if (row.output === '0') {
        continue;
      }
      const cube: number = BlifModel.evaluateCube(row.inputPattern, node.inputs, levels);
      if (cube === BLIF_STATE_ZERO) {
        continue;
      }
      let rowValue: number = cube;
      if (row.output === 'X' && cube !== BLIF_STATE_ERROR) {
        rowValue = BLIF_STATE_UNKNOWN;
      }
      if (rowValue === BLIF_STATE_ONE) {
        return BLIF_STATE_ONE;
      }
      if (rowValue === BLIF_STATE_ERROR) {
        hasError = true;
      } else if (rowValue === BLIF_STATE_UNKNOWN) {
        hasUnknown = true;
      }
    }
    if (hasError) {
      return BLIF_STATE_ERROR;
    }
    if (hasUnknown) {
      return BLIF_STATE_UNKNOWN;
    }
    return BLIF_STATE_ZERO;
  }

  private static evaluateCube(pattern: string, inputs: string[],
    levels: Map<string, number>): number {
    let sawUnknown: boolean = false;
    let sawError: boolean = false;
    for (let i: number = 0; i < inputs.length; i++) {
      const ch: string = pattern.charAt(i);
      if (ch === '-') {
        continue;
      }
      const level: number = BlifModel.levelOf(levels, inputs[i]);
      if (level === BLIF_STATE_ERROR) {
        sawError = true;
      } else if (level === BLIF_STATE_UNKNOWN) {
        sawUnknown = true;
      } else {
        const wanted: number = ch === '1' ? BLIF_STATE_ONE : BLIF_STATE_ZERO;
        if (level !== wanted) {
          return BLIF_STATE_ZERO;
        }
      }
    }
    if (sawError) {
      return BLIF_STATE_ERROR;
    }
    return sawUnknown ? BLIF_STATE_UNKNOWN : BLIF_STATE_ONE;
  }
}

export function parseBlif(source: string): BlifModel {
  return BlifModel.parse(source);
}

export function generateBlif(model: BlifModel): string {
  return model.generate();
}
