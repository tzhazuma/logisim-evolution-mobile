/**
 * Logisim Mobile - BLIF model.
 *
 * Supported commands:
 *   .model <name>
 *   .inputs <net>...
 *   .outputs <net>...
 *   .names [<input>...] <output>
 *     <input-pattern> <output-bit>
 *   .latch <input> <output> <type> <control> [<init>]
 *   .mlatch <input> <output> <type> <control> [<init>]   (alias of .latch)
 *   .subckt <model> <formal>=<actual>...
 *   .clock <name> <period>                              (clock metadata)
 *   .gate <name> <inputs...> <output>                   (synthesized for known primitives)
 *   .start_kiss ... .end_kiss                           (structured FSM block + preserved raw)
 *   .exdc / .encode / .code / .default_input_arrangement / .i/.o/.p/.s/.r
 *   .end
 *
 * Known .gate primitives (AND/OR/XOR/NAND/NOR/XNOR/NOT/BUF, case-insensitive,
 * plus inv/buffer aliases) are synthesized into .names nodes that participate in
 * evaluation, stepping, flattening and round-trip output. Unknown gate names or
 * wrong arities produce diagnostics instead of silently doing nothing.
 *
 * .exdc starts a don't-care context that owns subsequent .names networks until
 * the next non-.names directive. The blocks are exposed through exdcBlocks and
 * exdcOutputs(); minimizeWithExdc()/synthesize() re-synthesize matching primary
 * outputs with Quine-McCluskey over the exdc on-set (bounded to 12 inputs).
 * extractFsm() parses a .start_kiss block into BlifFsmSpec; synthesizeFsm()
 * emits a binary-state-encoded sequential model.
 *
 * Comments start with '#' and run to the end of a physical line and are
 * preserved by generate(). A trailing backslash continues the statement on
 * the next non-empty line. Unknown dot directives are preserved in order and
 * emitted by generate(). Truth-table input patterns use '0', '1' and '-'
 * (don't care). Output bits use '0', '1' and 'X'; rows that do not match
 * default to 0. Multiple outputs are expressed with one .names node per
 * output. Intermediate nets are driven by .names nodes and may feed later
 * nodes.
 *
 * Four-state evaluation follows Logisim signal semantics: missing inputs and
 * undriven intermediate nets are UNKNOWN, uncovered outputs default to FALSE,
 * explicit X rows output UNKNOWN, and ERROR propagates with definite mismatch
 * dominating error and a definite 1 dominating error at the cover output.
 *
 * Sequential .latch types are re (rising edge), fe (falling edge), ah (active
 * high level), al (active low level), as (asynchronous/transparent), high and
 * low (constant devices). Hierarchical .subckt instances are flattened with
 * flattenWithMap()/flattenWithResolver() before evaluation.
 */

import { MAX_WIDTH, Sig, Value } from './Value';

export const BLIF_PORT_INPUT: string = 'input';
export const BLIF_PORT_OUTPUT: string = 'output';

export const BLIF_STATE_ZERO: number = 0;
export const BLIF_STATE_ONE: number = 1;
export const BLIF_STATE_UNKNOWN: number = 2;
export const BLIF_STATE_ERROR: number = 3;

export const BLIF_LATCH_TYPES: string[] = [
  're', 'fe', 'ah', 'al', 'as', 'high', 'low'
];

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

export class BlifLatch {
  readonly input: string;
  readonly output: string;
  readonly type: string;
  readonly control: string;
  readonly init: string;
  readonly hasControl: boolean;
  readonly hasInit: boolean;
  readonly mlatch: boolean;
  readonly line: number;

  constructor(input: string, output: string, type: string, control: string,
    init: string, hasControl: boolean, hasInit: boolean, mlatch: boolean, line: number) {
    this.input = input;
    this.output = output;
    this.type = type;
    this.control = control;
    this.init = init;
    this.hasControl = hasControl;
    this.hasInit = hasInit;
    this.mlatch = mlatch;
    this.line = line;
  }

  isConstant(): boolean {
    return this.type === 'high' || this.type === 'low';
  }

  initialLevel(): number {
    if (this.init === '0') {
      return BLIF_STATE_ZERO;
    }
    if (this.init === '1') {
      return BLIF_STATE_ONE;
    }
    return BLIF_STATE_UNKNOWN;
  }

  text(): string {
    let line: string = (this.mlatch ? '.mlatch ' : '.latch ') +
      this.input + ' ' + this.output + ' ' + this.type;
    if (this.hasControl) {
      line += ' ' + this.control;
    } else if (this.hasInit) {
      line += ' NIL';
    }
    if (this.hasInit) {
      line += ' ' + this.init;
    }
    return line;
  }
}

export class BlifSubckt {
  readonly modelName: string;
  readonly formals: string[];
  readonly actuals: string[];
  readonly line: number;

  constructor(modelName: string, formals: string[], actuals: string[], line: number) {
    this.modelName = modelName;
    this.formals = formals.slice();
    this.actuals = actuals.slice();
    this.line = line;
  }

  bindingFor(formal: string): string | undefined {
    for (let i: number = 0; i < this.formals.length; i++) {
      if (this.formals[i] === formal) {
        return this.actuals[i];
      }
    }
    return undefined;
  }

  sortKey(): string {
    const pairs: string[] = [];
    for (let i: number = 0; i < this.formals.length; i++) {
      pairs.push(this.formals[i] + '=' + this.actuals[i]);
    }
    pairs.sort((left: string, right: string): number =>
      left < right ? -1 : (left > right ? 1 : 0));
    return this.modelName + ' ' + pairs.join(' ');
  }

  text(): string {
    const pairs: string[] = [];
    for (let i: number = 0; i < this.formals.length; i++) {
      pairs.push(this.formals[i] + '=' + this.actuals[i]);
    }
    pairs.sort((left: string, right: string): number =>
      left < right ? -1 : (left > right ? 1 : 0));
    let line: string = '.subckt ' + this.modelName;
    for (let i: number = 0; i < pairs.length; i++) {
      line += ' ' + pairs[i];
    }
    return line;
  }
}

export class BlifClock {
  readonly name: string;
  readonly period: number;
  readonly line: number;

  constructor(name: string, period: number, line: number) {
    this.name = name;
    this.period = period;
    this.line = line;
  }

  text(): string {
    return '.clock ' + this.name + ' ' + String(this.period);
  }
}

export class BlifGate {
  readonly name: string;
  readonly inputs: string[];
  readonly output: string;
  readonly line: number;

  constructor(name: string, inputs: string[], output: string, line: number) {
    this.name = name;
    this.inputs = inputs.slice();
    this.output = output;
    this.line = line;
  }

  text(): string {
    let line: string = '.gate ' + this.name;
    for (let i: number = 0; i < this.inputs.length; i++) {
      line += ' ' + this.inputs[i];
    }
    line += ' ' + this.output;
    return line;
  }
}

export class BlifFsmItem {
  readonly command: string;
  readonly args: string[];
  readonly bodyLines: string[];
  readonly block: boolean;
  readonly line: number;

  constructor(command: string, args: string[], bodyLines: string[], block: boolean,
    line: number) {
    this.command = command;
    this.args = args.slice();
    this.bodyLines = bodyLines.slice();
    this.block = block;
    this.line = line;
  }

  text(): string {
    let out: string = this.command;
    for (let i: number = 0; i < this.args.length; i++) {
      out += ' ' + this.args[i];
    }
    if (!this.block) {
      return out;
    }
    out += '\n';
    for (let i: number = 0; i < this.bodyLines.length; i++) {
      out += this.bodyLines[i] + '\n';
    }
    out += '.end_kiss';
    return out;
  }
}

export class BlifDirective {
  readonly text: string;
  readonly line: number;

  constructor(text: string, line: number) {
    this.text = text;
    this.line = line;
  }
}

export class BlifExdcBlock {
  readonly args: string[];
  readonly nodes: BlifNamesNode[];
  readonly line: number;

  constructor(args: string[], nodes: BlifNamesNode[], line: number) {
    this.args = args.slice();
    this.nodes = nodes.slice();
    this.line = line;
  }

  outputs(): string[] {
    const result: string[] = [];
    for (let i: number = 0; i < this.nodes.length; i++) {
      const output: string = this.nodes[i].output;
      if (result.indexOf(output) < 0) {
        result.push(output);
      }
    }
    return result;
  }

  text(): string {
    let out: string = '.exdc';
    for (let i: number = 0; i < this.args.length; i++) {
      out += ' ' + this.args[i];
    }
    for (let n: number = 0; n < this.nodes.length; n++) {
      const node: BlifNamesNode = this.nodes[n];
      out += '\n.names';
      for (let k: number = 0; k < node.inputs.length; k++) {
        out += ' ' + node.inputs[k];
      }
      out += ' ' + node.output + '\n';
      const rows: BlifTruthRow[] = node.rows.slice();
      rows.sort((left: BlifTruthRow, right: BlifTruthRow): number => {
        let cmp: number = BlifModel.compareStrings(left.inputPattern, right.inputPattern);
        if (cmp !== 0) {
          return cmp;
        }
        return BlifModel.compareStrings(left.output, right.output);
      });
      for (let r: number = 0; r < rows.length; r++) {
        out += rows[r].text() + '\n';
      }
    }
    if (out.endsWith('\n')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }
}

export class BlifFsmTransition {
  readonly inputPattern: string;
  readonly currentState: string;
  readonly nextState: string;
  readonly outputPattern: string;
  readonly line: number;

  constructor(inputPattern: string, currentState: string, nextState: string,
    outputPattern: string, line: number) {
    this.inputPattern = inputPattern;
    this.currentState = currentState;
    this.nextState = nextState;
    this.outputPattern = outputPattern;
    this.line = line;
  }
}

export class BlifFsmSpec {
  readonly inputCount: number;
  readonly outputCount: number;
  readonly declaredProductCount: number;
  readonly declaredStateCount: number;
  readonly hasProductCount: boolean;
  readonly hasStateCount: boolean;
  readonly resetStates: string[];
  readonly inputSignals: string[];
  readonly outputSignals: string[];
  readonly stateNames: string[];
  readonly transitions: BlifFsmTransition[];
  readonly line: number;
  readonly errorText: string;

  constructor(inputCount: number, outputCount: number, declaredProductCount: number,
    declaredStateCount: number, hasProductCount: boolean, hasStateCount: boolean,
    resetStates: string[], inputSignals: string[], outputSignals: string[],
    stateNames: string[], transitions: BlifFsmTransition[], line: number,
    errorText: string) {
    this.inputCount = inputCount;
    this.outputCount = outputCount;
    this.declaredProductCount = declaredProductCount;
    this.declaredStateCount = declaredStateCount;
    this.hasProductCount = hasProductCount;
    this.hasStateCount = hasStateCount;
    this.resetStates = resetStates.slice();
    this.inputSignals = inputSignals.slice();
    this.outputSignals = outputSignals.slice();
    this.stateNames = stateNames.slice();
    this.transitions = transitions.slice();
    this.line = line;
    this.errorText = errorText;
  }

  error(): string {
    return this.errorText;
  }

  valid(): boolean {
    return this.errorText.length === 0;
  }
}

class BlifQmImplicant {
  readonly value: number;
  readonly mask: number;

  constructor(value: number, mask: number) {
    this.value = value;
    this.mask = mask;
  }

  key(): string {
    return String(this.mask) + ':' + String(this.value);
  }

  covers(minterm: number): boolean {
    return (minterm & this.mask) === this.value;
  }
}

export interface BlifModelResolver {
  resolveModel(modelName: string): BlifModel | null;
}

export class BlifMapResolver implements BlifModelResolver {
  private readonly models: Map<string, BlifModel>;

  constructor(models: Map<string, BlifModel>) {
    this.models = models;
  }

  resolveModel(modelName: string): BlifModel | null {
    const found: BlifModel | undefined = this.models.get(modelName);
    return found === undefined ? null : found;
  }
}

export class BlifFunctionResolver implements BlifModelResolver {
  private readonly lookup: (modelName: string) => BlifModel | null;

  constructor(lookup: (modelName: string) => BlifModel | null) {
    this.lookup = lookup;
  }

  resolveModel(modelName: string): BlifModel | null {
    return this.lookup(modelName);
  }
}

export class BlifSequentialState {
  private latchLevels: Map<string, number>;
  private controlLevels: Map<string, number>;

  constructor() {
    this.latchLevels = new Map<string, number>();
    this.controlLevels = new Map<string, number>();
  }

  latchLevel(output: string): number | undefined {
    return this.latchLevels.get(output);
  }

  controlLevel(output: string): number {
    const level: number | undefined = this.controlLevels.get(output);
    return level === undefined ? BLIF_STATE_UNKNOWN : level;
  }

  setLatchState(output: string, value: number, control: number): void {
    this.latchLevels.set(output, value);
    this.controlLevels.set(output, control);
  }

  latchSignals(): Map<string, Sig> {
    const result: Map<string, Sig> = new Map<string, Sig>();
    this.latchLevels.forEach((level: number, output: string): void => {
      let sig: Sig = Sig.UNKNOWN;
      if (level === BLIF_STATE_ZERO) {
        sig = Sig.ZERO;
      } else if (level === BLIF_STATE_ONE) {
        sig = Sig.ONE;
      } else if (level === BLIF_STATE_ERROR) {
        sig = Sig.ERROR;
      }
      result.set(output, sig);
    });
    return result;
  }

  copy(): BlifSequentialState {
    const copy: BlifSequentialState = new BlifSequentialState();
    this.latchLevels.forEach((level: number, output: string): void => {
      const control: number | undefined = this.controlLevels.get(output);
      copy.latchLevels.set(output, level);
      copy.controlLevels.set(output, control === undefined ? BLIF_STATE_UNKNOWN : control);
    });
    return copy;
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

class BlifFlattenContext {
  readonly resolver: BlifModelResolver;
  readonly nodes: BlifNamesNode[];
  readonly latches: BlifLatch[];
  readonly driven: Set<string>;
  readonly stack: Set<string>;

  constructor(resolver: BlifModelResolver) {
    this.resolver = resolver;
    this.nodes = [];
    this.latches = [];
    this.driven = new Set<string>();
    this.stack = new Set<string>();
  }
}

export class BlifModel {
  readonly name: string;
  readonly inputNets: string[];
  readonly outputNets: string[];
  readonly inputs: BlifPort[];
  readonly outputs: BlifPort[];
  readonly nodes: BlifNamesNode[];
  readonly latches: BlifLatch[];
  readonly subckts: BlifSubckt[];
  readonly clocks: BlifClock[];
  readonly gates: BlifGate[];
  readonly fsmItems: BlifFsmItem[];
  readonly exdcBlocks: BlifExdcBlock[];
  readonly unknownDirectives: BlifDirective[];
  readonly comments: string[];
  private readonly diagnosticsList: string[];
  private readonly evaluationOrder: BlifNamesNode[];

  private constructor(name: string, inputNets: string[], outputNets: string[],
    nodes: BlifNamesNode[], evaluationOrder: BlifNamesNode[],
    latches: BlifLatch[], subckts: BlifSubckt[],
    clocks: BlifClock[], gates: BlifGate[], fsmItems: BlifFsmItem[],
    exdcBlocks: BlifExdcBlock[], unknownDirectives: BlifDirective[],
    comments: string[], diagnosticsList: string[]) {
    this.name = name;
    this.inputNets = inputNets.slice();
    this.outputNets = outputNets.slice();
    this.nodes = nodes.slice();
    this.latches = latches.slice();
    this.subckts = subckts.slice();
    this.clocks = clocks.slice();
    this.gates = gates.slice();
    this.fsmItems = fsmItems.slice();
    this.exdcBlocks = exdcBlocks.slice();
    this.unknownDirectives = unknownDirectives.slice();
    this.comments = comments.slice();
    this.diagnosticsList = diagnosticsList.slice();
    this.evaluationOrder = evaluationOrder.slice();
    this.inputs = BlifModel.buildPorts(this.inputNets, BLIF_PORT_INPUT);
    this.outputs = BlifModel.buildPorts(this.outputNets, BLIF_PORT_OUTPUT);
  }

  static parse(source: string): BlifModel {
    if (typeof source !== 'string') {
      throw new Error('BLIF source must be a string');
    }
    const comments: string[] = [];
    const lines: BlifLogicalLine[] = BlifModel.logicalLines(source, comments);
    const declaredInputs: string[] = [];
    const declaredOutputs: string[] = [];
    const inputSet: Set<string> = new Set<string>();
    const outputSet: Set<string> = new Set<string>();
    const nodes: BlifNamesNode[] = [];
    const nodeOutputs: Set<string> = new Set<string>();
    const latches: BlifLatch[] = [];
    const latchOutputs: Set<string> = new Set<string>();
    const subckts: BlifSubckt[] = [];
    const clocks: BlifClock[] = [];
    const gates: BlifGate[] = [];
    const fsmItems: BlifFsmItem[] = [];
    const exdcBlocks: BlifExdcBlock[] = [];
    const diagnostics: string[] = [];
    const clockNames: Set<string> = new Set<string>();
    const unknownDirectives: BlifDirective[] = [];
    let inExdc: boolean = false;
    let exdcLine: number = 0;
    let exdcArgs: string[] = [];
    let exdcNodes: BlifNamesNode[] = [];
    const exdcDriven: Set<string> = new Set<string>();
    let inKiss: boolean = false;
    let kissCommand: string = '';
    let kissLine: number = 0;
    let kissArgs: string[] = [];
    let kissBody: string[] = [];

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
      if (inKiss) {
        const kissWords: string[] = BlifModel.tokenize(text);
        const kissHead: string = kissWords.length > 0 ? kissWords[0].toLowerCase() : '';
        if (kissHead === '.end_kiss') {
          if (kissWords.length !== 1) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': .end_kiss takes no arguments');
          }
          fsmItems.push(new BlifFsmItem(kissCommand, kissArgs, kissBody, true, kissLine));
          inKiss = false;
          kissArgs = [];
          kissBody = [];
          i++;
          continue;
        }
        if (kissHead === '.start_kiss') {
          throw new Error('BLIF line ' + String(lineNo) +
            ': nested .start_kiss inside .start_kiss block');
        }
        kissBody.push(text);
        i++;
        continue;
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
      if (inExdc && command !== '.names') {
        exdcBlocks.push(new BlifExdcBlock(exdcArgs, exdcNodes, exdcLine));
        inExdc = false;
        exdcArgs = [];
        exdcNodes = [];
        exdcDriven.clear();
      }
      if (command === '.model') {
        if (words.length !== 2) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .model requires one model name');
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
        if (inExdc) {
          if (exdcDriven.has(outputNet)) {
            throw new Error('BLIF line ' + String(lineNo) +
              ': duplicate .exdc .names driver for net "' + outputNet + '"');
          }
        } else if (nodeOutputs.has(outputNet) || latchOutputs.has(outputNet)) {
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
        if (inExdc) {
          exdcDriven.add(outputNet);
          exdcNodes.push(new BlifNamesNode(outputNet, inputNames, rows, lineNo));
        } else {
          nodeOutputs.add(outputNet);
          nodes.push(new BlifNamesNode(outputNet, inputNames, rows, lineNo));
        }
      } else if (command === '.latch') {
        const latch: BlifLatch = BlifModel.parseLatch(words, lineNo, false);
        if (inputSet.has(latch.output)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .latch cannot drive declared input net "' + latch.output + '"');
        }
        if (nodeOutputs.has(latch.output) || latchOutputs.has(latch.output)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': duplicate driver for net "' + latch.output + '"');
        }
        latchOutputs.add(latch.output);
        latches.push(latch);
        i++;
      } else if (command === '.subckt') {
        subckts.push(BlifModel.parseSubckt(words, lineNo));
        i++;
      } else if (command === '.mlatch') {
        const latch: BlifLatch = BlifModel.parseLatch(words, lineNo, true);
        if (inputSet.has(latch.output)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': .mlatch cannot drive declared input net "' + latch.output + '"');
        }
        if (nodeOutputs.has(latch.output) || latchOutputs.has(latch.output)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': duplicate driver for net "' + latch.output + '"');
        }
        latchOutputs.add(latch.output);
        latches.push(latch);
        i++;
      } else if (command === '.clock') {
        const clock: BlifClock = BlifModel.parseClock(words, lineNo);
        if (clockNames.has(clock.name)) {
          throw new Error('BLIF line ' + String(lineNo) +
            ': duplicate .clock declaration for "' + clock.name + '"');
        }
        clockNames.add(clock.name);
        clocks.push(clock);
        i++;
      } else if (command === '.gate') {
        const gate: BlifGate = BlifModel.parseGate(words, lineNo);
        gates.push(gate);
        if (nodeOutputs.has(gate.output) || latchOutputs.has(gate.output)) {
          // A round-tripped model already carries the synthesized .names node.
        } else {
          const used: Set<string> = new Set<string>();
          nodeOutputs.forEach((net: string): void => {
            used.add(net);
          });
          latchOutputs.forEach((net: string): void => {
            used.add(net);
          });
          inputSet.forEach((net: string): void => {
            used.add(net);
          });
          outputSet.forEach((net: string): void => {
            used.add(net);
          });
          const synthesized: BlifNamesNode[] =
            BlifModel.synthesizeGate(gate, used, diagnostics);
          for (let n: number = 0; n < synthesized.length; n++) {
            nodeOutputs.add(synthesized[n].output);
            nodes.push(synthesized[n]);
          }
        }
        i++;
      } else if (command === '.start_kiss') {
        inKiss = true;
        kissCommand = command.toLowerCase();
        kissLine = lineNo;
        kissArgs = [];
        for (let w: number = 1; w < words.length; w++) {
          kissArgs.push(words[w]);
        }
        kissBody = [];
        i++;
      } else if (command === '.end_kiss') {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .end_kiss without matching .start_kiss');
      } else if (command === '.exdc') {
        const args: string[] = [];
        for (let w: number = 1; w < words.length; w++) {
          args.push(words[w]);
        }
        BlifModel.validateFsmDirective('.exdc', args, lineNo);
        fsmItems.push(new BlifFsmItem('.exdc', args, [], false, lineNo));
        inExdc = true;
        exdcLine = lineNo;
        exdcArgs = args.slice();
        exdcNodes = [];
        exdcDriven.clear();
        i++;
      } else if (command === '.encode' || command === '.code' ||
        command === '.default_input_arrangement' || command === '.i' || command === '.o' ||
        command === '.p' || command === '.s' || command === '.r') {
        const args: string[] = [];
        for (let w: number = 1; w < words.length; w++) {
          args.push(words[w]);
        }
        BlifModel.validateFsmDirective(command.toLowerCase(), args, lineNo);
        fsmItems.push(new BlifFsmItem(command.toLowerCase(), args, [], false, lineNo));
        i++;
      } else if (command === '.end') {
        if (words.length !== 1) {
          throw new Error('BLIF line ' + String(lineNo) + ': .end takes no arguments');
        }
        endSeen = true;
        i++;
      } else {
        unknownDirectives.push(new BlifDirective(text, lineNo));
        i++;
      }
    }

    if (inExdc) {
      exdcBlocks.push(new BlifExdcBlock(exdcArgs, exdcNodes, exdcLine));
      inExdc = false;
    }
    if (inKiss) {
      throw new Error('BLIF line ' + String(kissLine) +
        ': unterminated .start_kiss block (missing .end_kiss)');
    }
    if (!modelSeen) {
      throw new Error('BLIF: missing .model statement');
    }
    if (!endSeen) {
      throw new Error('BLIF: missing .end statement');
    }
    for (let l: number = 0; l < latches.length; l++) {
      if (inputSet.has(latches[l].output)) {
        throw new Error('BLIF line ' + String(latches[l].line) +
          ': .latch cannot drive declared input net "' + latches[l].output + '"');
      }
    }
    for (let g: number = 0; g < gates.length; g++) {
      if (inputSet.has(gates[g].output)) {
        throw new Error('BLIF line ' + String(gates[g].line) +
          ': .gate cannot drive declared input net "' + gates[g].output + '"');
      }
    }
    const inputNets: string[] = BlifModel.sortedStrings(declaredInputs);
    const outputNets: string[] = BlifModel.sortedStrings(declaredOutputs);
    const producerByNet: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let n: number = 0; n < nodes.length; n++) {
      producerByNet.set(nodes[n].output, nodes[n]);
    }
    const order: BlifNamesNode[] = BlifModel.buildEvaluationOrder(nodes, producerByNet, inputSet);
    return new BlifModel(modelName, inputNets, outputNets, nodes, order, latches, subckts,
      clocks, gates, fsmItems, exdcBlocks, unknownDirectives, comments, diagnostics);
  }

  private static parseLatch(words: string[], lineNo: number,
    mlatch: boolean): BlifLatch {
    if (words.length < 4) {
      throw new Error('BLIF line ' + String(lineNo) +
        ': .latch requires <input> <output> <type> <control> [<init>]');
    }
    const input: string = words[1];
    const output: string = words[2];
    BlifModel.validateName(input, lineNo, 'latch input');
    BlifModel.validateOutputNet(output, lineNo);
    const type: string = words[3].toLowerCase();
    if (BLIF_LATCH_TYPES.indexOf(type) < 0) {
      throw new Error('BLIF line ' + String(lineNo) +
        ': unknown .latch type "' + words[3] +
        '" (supported: re, fe, ah, al, as, high, low)');
    }
    const constant: boolean = type === 'high' || type === 'low';
    const rest: number = words.length - 4;
    let control: string = '';
    let hasControl: boolean = false;
    let init: string = '3';
    let hasInit: boolean = false;
    if (constant) {
      if (rest > 2) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .latch ' + type + ' takes [<control>] [<init>]');
      }
      if (rest >= 1) {
        control = words[4];
        if (control.toUpperCase() !== 'NIL') {
          BlifModel.validateName(control, lineNo, 'latch control');
        }
        hasControl = true;
      }
      if (rest === 2) {
        init = BlifModel.parseInit(words[5], lineNo);
        hasInit = true;
      }
    } else {
      if (rest < 1) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .latch ' + type + ' requires a control signal');
      }
      if (rest > 2) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .latch takes <input> <output> <type> <control> [<init>]');
      }
      control = words[4];
      if (control.toUpperCase() !== 'NIL') {
        BlifModel.validateName(control, lineNo, 'latch control');
      }
      hasControl = true;
      if (rest === 2) {
        init = BlifModel.parseInit(words[5], lineNo);
        hasInit = true;
      }
    }
    return new BlifLatch(input, output, type, control, init, hasControl, hasInit,
      mlatch, lineNo);
  }

  private static parseClock(words: string[], lineNo: number): BlifClock {
    if (words.length !== 3) {
      throw new Error('BLIF line ' + String(lineNo) +
        ': .clock requires <name> <period>');
    }
    BlifModel.validateName(words[1], lineNo, 'clock name');
    const period: number = Number(words[2]);
    if (!Number.isFinite(period) || period <= 0) {
      throw new Error('BLIF line ' + String(lineNo) +
        ': invalid .clock period "' + words[2] + '" (expected a positive number)');
    }
    return new BlifClock(words[1], period, lineNo);
  }

  private static parseGate(words: string[], lineNo: number): BlifGate {
    if (words.length < 4) {
      throw new Error('BLIF line ' + String(lineNo) +
        ': .gate requires <name> <inputs...> <output>');
    }
    const name: string = words[1];
    BlifModel.validateName(name, lineNo, 'gate name');
    const output: string = words[words.length - 1];
    BlifModel.validateOutputNet(output, lineNo);
    const inputs: string[] = [];
    for (let w: number = 2; w < words.length - 1; w++) {
      BlifModel.validateName(words[w], lineNo, 'gate input');
      inputs.push(words[w]);
    }
    return new BlifGate(name, inputs, output, lineNo);
  }

  private static gateRows(patterns: string[]): BlifTruthRow[] {
    const rows: BlifTruthRow[] = [];
    for (let i: number = 0; i < patterns.length; i++) {
      rows.push(new BlifTruthRow(patterns[i], '1'));
    }
    return rows;
  }

  private static andPatterns(arity: number): string[] {
    let pattern: string = '';
    for (let i: number = 0; i < arity; i++) {
      pattern += '1';
    }
    const patterns: string[] = [pattern];
    return patterns;
  }

  private static orPatterns(arity: number): string[] {
    const patterns: string[] = [];
    for (let i: number = 0; i < arity; i++) {
      let pattern: string = '';
      for (let j: number = 0; j < arity; j++) {
        pattern += i === j ? '1' : '-';
      }
      patterns.push(pattern);
    }
    return patterns;
  }

  private static synthesizeGate(gate: BlifGate, used: Set<string>,
    diagnostics: string[]): BlifNamesNode[] {
    const primitive: string = gate.name.toLowerCase();
    let op: string = '';
    if (primitive === 'and') {
      op = 'AND';
    } else if (primitive === 'or') {
      op = 'OR';
    } else if (primitive === 'xor') {
      op = 'XOR';
    } else if (primitive === 'nand') {
      op = 'NAND';
    } else if (primitive === 'nor') {
      op = 'NOR';
    } else if (primitive === 'xnor') {
      op = 'XNOR';
    } else if (primitive === 'not' || primitive === 'inv' || primitive === 'invert') {
      op = 'NOT';
    } else if (primitive === 'buf' || primitive === 'buffer') {
      op = 'BUF';
    } else {
      diagnostics.push('line ' + String(gate.line) + ': unsupported .gate primitive "' +
        gate.name + '" (supported: AND, OR, XOR, NAND, NOR, XNOR, NOT, BUF, INV); ' +
        'gate not synthesized');
      return [];
    }
    const arity: number = gate.inputs.length;
    if ((op === 'NOT' || op === 'BUF') && arity !== 1) {
      diagnostics.push('line ' + String(gate.line) + ': .gate ' + gate.name +
        ' requires exactly 1 input, found ' + String(arity) + '; gate not synthesized');
      return [];
    }
    const result: BlifNamesNode[] = [];
    let tempCounter: number = 0;
    if (op === 'BUF') {
      result.push(new BlifNamesNode(gate.output, gate.inputs,
        BlifModel.gateRows(['1']), gate.line));
    } else if (op === 'NOT') {
      result.push(new BlifNamesNode(gate.output, gate.inputs,
        BlifModel.gateRows(['0']), gate.line));
    } else if (op === 'AND') {
      result.push(new BlifNamesNode(gate.output, gate.inputs,
        BlifModel.gateRows(BlifModel.andPatterns(arity)), gate.line));
    } else if (op === 'OR') {
      result.push(new BlifNamesNode(gate.output, gate.inputs,
        BlifModel.gateRows(BlifModel.orPatterns(arity)), gate.line));
    } else if (op === 'XOR' || op === 'XNOR') {
      const invert: boolean = op === 'XNOR';
      if (arity === 1) {
        result.push(new BlifNamesNode(gate.output, gate.inputs,
          BlifModel.gateRows([invert ? '0' : '1']), gate.line));
      } else {
        let prev: string = gate.inputs[0];
        for (let i: number = 1; i < arity; i++) {
          const isLast: boolean = i === arity - 1;
          let nextOut: string = '';
          if (isLast && !invert) {
            nextOut = gate.output;
          } else {
            let candidate: string = '';
            do {
              tempCounter++;
              candidate = '$gate$' + gate.name + '$' + gate.output + '$' +
                String(tempCounter);
            } while (used.has(candidate));
            used.add(candidate);
            nextOut = candidate;
          }
          const pairInputs: string[] = [prev, gate.inputs[i]];
          result.push(new BlifNamesNode(nextOut, pairInputs,
            BlifModel.gateRows(['10', '01']), gate.line));
          prev = nextOut;
        }
        if (invert) {
          result.push(new BlifNamesNode(gate.output, [prev],
            BlifModel.gateRows(['0']), gate.line));
        }
      }
    } else if (op === 'NAND' || op === 'NOR') {
      if (arity === 1) {
        result.push(new BlifNamesNode(gate.output, gate.inputs,
          BlifModel.gateRows(['0']), gate.line));
      } else {
        tempCounter++;
        const innerOut: string = '$gate$' + gate.name + '$' + gate.output + '$' +
          String(tempCounter);
        used.add(innerOut);
        const innerPatterns: string[] = op === 'NAND' ? BlifModel.andPatterns(arity) :
          BlifModel.orPatterns(arity);
        result.push(new BlifNamesNode(innerOut, gate.inputs,
          BlifModel.gateRows(innerPatterns), gate.line));
        result.push(new BlifNamesNode(gate.output, [innerOut],
          BlifModel.gateRows(['0']), gate.line));
      }
    }
    return result;
  }

  private static validateFsmDirective(command: string, args: string[],
    lineNo: number): void {
    if (command === '.i' || command === '.o' || command === '.p' || command === '.s') {
      if (args.length !== 1 || !/^[0-9]+$/.test(args[0])) {
        throw new Error('BLIF line ' + String(lineNo) + ': ' + command +
          ' requires exactly one non-negative integer');
      }
    } else if (command === '.r') {
      if (args.length === 0) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .r requires at least one state name');
      }
      for (let a: number = 0; a < args.length; a++) {
        BlifModel.validateName(args[a], lineNo, 'state name');
      }
    } else if (command === '.encode') {
      if (args.length < 2) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .encode requires at least two arguments');
      }
    } else if (command === '.code') {
      if (args.length === 0) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .code requires at least one argument');
      }
    } else if (command === '.default_input_arrangement') {
      if (args.length !== 1) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .default_input_arrangement requires exactly one argument');
      }
    } else if (command === '.exdc') {
      for (let a: number = 0; a < args.length; a++) {
        BlifModel.validateName(args[a], lineNo, 'exdc name');
      }
    }
  }

  private static parseInit(token: string, lineNo: number): string {
    if (token === '0' || token === '1' || token === '2' || token === '3') {
      return token;
    }
    throw new Error('BLIF line ' + String(lineNo) +
      ': invalid .latch init value "' + token + '" (expected 0, 1, 2 or 3)');
  }

  private static parseSubckt(words: string[], lineNo: number): BlifSubckt {
    if (words.length < 2) {
      throw new Error('BLIF line ' + String(lineNo) + ': .subckt requires a model name');
    }
    BlifModel.validateName(words[1], lineNo, 'model name');
    const formals: string[] = [];
    const actuals: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let w: number = 2; w < words.length; w++) {
      const pair: string = words[w];
      const eq: number = pair.indexOf('=');
      if (eq <= 0 || eq === pair.length - 1) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': .subckt binding "' + pair + '" must have the form <formal>=<actual>');
      }
      const formal: string = pair.substring(0, eq);
      const actual: string = pair.substring(eq + 1);
      BlifModel.validateName(formal, lineNo, 'formal name');
      BlifModel.validateName(actual, lineNo, 'actual name');
      if (seen.has(formal)) {
        throw new Error('BLIF line ' + String(lineNo) +
          ': duplicate .subckt formal binding "' + formal + '"');
      }
      seen.add(formal);
      formals.push(formal);
      actuals.push(actual);
    }
    return new BlifSubckt(words[1], formals, actuals, lineNo);
  }

  generate(): string {
    const lines: string[] = [];
    for (let c: number = 0; c < this.comments.length; c++) {
      lines.push(this.comments[c]);
    }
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
    const latches: BlifLatch[] = this.latches.slice();
    latches.sort((left: BlifLatch, right: BlifLatch): number => {
      let cmp: number = BlifModel.compareStrings(left.output, right.output);
      if (cmp !== 0) {
        return cmp;
      }
      cmp = BlifModel.compareStrings(left.type, right.type);
      if (cmp !== 0) {
        return cmp;
      }
      cmp = BlifModel.compareStrings(left.input, right.input);
      if (cmp !== 0) {
        return cmp;
      }
      return BlifModel.compareStrings(left.control, right.control);
    });
    for (let i: number = 0; i < latches.length; i++) {
      lines.push(latches[i].text());
    }
    const clocks: BlifClock[] = this.clocks.slice();
    clocks.sort((left: BlifClock, right: BlifClock): number =>
      BlifModel.compareStrings(left.name, right.name));
    for (let i: number = 0; i < clocks.length; i++) {
      lines.push(clocks[i].text());
    }
    const gates: BlifGate[] = this.gates.slice();
    gates.sort((left: BlifGate, right: BlifGate): number => {
      let cmp: number = BlifModel.compareStrings(left.name, right.name);
      if (cmp !== 0) {
        return cmp;
      }
      cmp = BlifModel.compareStrings(left.output, right.output);
      if (cmp !== 0) {
        return cmp;
      }
      return BlifModel.compareStrings(left.inputs.join(' '), right.inputs.join(' '));
    });
    for (let i: number = 0; i < gates.length; i++) {
      lines.push(gates[i].text());
    }
    let exdcIndex: number = 0;
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      const item: BlifFsmItem = this.fsmItems[i];
      if (!item.block && item.command === '.exdc' && exdcIndex < this.exdcBlocks.length) {
        lines.push(this.exdcBlocks[exdcIndex].text());
        exdcIndex++;
      } else {
        lines.push(item.text());
      }
    }
    const subckts: BlifSubckt[] = this.subckts.slice();
    subckts.sort((left: BlifSubckt, right: BlifSubckt): number =>
      BlifModel.compareStrings(left.sortKey(), right.sortKey()));
    for (let i: number = 0; i < subckts.length; i++) {
      lines.push(subckts[i].text());
    }
    for (let i: number = 0; i < this.unknownDirectives.length; i++) {
      lines.push(this.unknownDirectives[i].text);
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
    for (let i: number = 0; i < other.nodes.length; i++) {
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
    const latchesLeft: string[] = BlifModel.canonicalLatches(this.latches);
    const latchesRight: string[] = BlifModel.canonicalLatches(other.latches);
    if (!BlifModel.stringArraysEqual(latchesLeft, latchesRight)) {
      return false;
    }
    const subLeft: string[] = BlifModel.canonicalSubckts(this.subckts);
    const subRight: string[] = BlifModel.canonicalSubckts(other.subckts);
    if (!BlifModel.stringArraysEqual(subLeft, subRight)) {
      return false;
    }
    if (!BlifModel.stringArraysEqual(BlifModel.canonicalClocks(this.clocks),
      BlifModel.canonicalClocks(other.clocks))) {
      return false;
    }
    if (!BlifModel.stringArraysEqual(BlifModel.canonicalGates(this.gates),
      BlifModel.canonicalGates(other.gates))) {
      return false;
    }
    if (!BlifModel.stringArraysEqual(BlifModel.canonicalFsmItems(this.fsmItems),
      BlifModel.canonicalFsmItems(other.fsmItems))) {
      return false;
    }
    const dirLeft: string[] = BlifModel.canonicalDirectives(this.unknownDirectives);
    const dirRight: string[] = BlifModel.canonicalDirectives(other.unknownDirectives);
    if (!BlifModel.stringArraysEqual(dirLeft, dirRight)) {
      return false;
    }
    return BlifModel.stringArraysEqual(this.comments, other.comments);
  }

  fsmBlocks(): BlifFsmItem[] {
    const result: BlifFsmItem[] = [];
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      if (this.fsmItems[i].block) {
        result.push(this.fsmItems[i]);
      }
    }
    return result;
  }

  fsmDirectives(): BlifFsmItem[] {
    const result: BlifFsmItem[] = [];
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      if (!this.fsmItems[i].block) {
        result.push(this.fsmItems[i]);
      }
    }
    return result;
  }

  exdcDirectives(): BlifFsmItem[] {
    const result: BlifFsmItem[] = [];
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      if (!this.fsmItems[i].block && this.fsmItems[i].command === '.exdc') {
        result.push(this.fsmItems[i]);
      }
    }
    return result;
  }

  exdcOutputs(): string[] {
    const result: string[] = [];
    for (let b: number = 0; b < this.exdcBlocks.length; b++) {
      const outputs: string[] = this.exdcBlocks[b].outputs();
      for (let o: number = 0; o < outputs.length; o++) {
        if (result.indexOf(outputs[o]) < 0) {
          result.push(outputs[o]);
        }
      }
    }
    return result;
  }

  diagnostics(): string[] {
    return this.diagnosticsList.slice();
  }

  warnings(): string[] {
    return this.diagnosticsList.slice();
  }

  clock(clockName: string): BlifClock | null {
    for (let i: number = 0; i < this.clocks.length; i++) {
      if (this.clocks[i].name === clockName) {
        return this.clocks[i];
      }
    }
    return null;
  }

  hasClock(): boolean {
    return this.clocks.length > 0;
  }

  hasGates(): boolean {
    return this.gates.length > 0;
  }

  hasFsm(): boolean {
    return this.fsmItems.length > 0;
  }

  signalNames(): string[] {
    const names: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.inputNets.length; i++) {
      names.add(this.inputNets[i]);
    }
    for (let i: number = 0; i < this.outputNets.length; i++) {
      names.add(this.outputNets[i]);
    }
    for (let n: number = 0; n < this.nodes.length; n++) {
      names.add(this.nodes[n].output);
      for (let k: number = 0; k < this.nodes[n].inputs.length; k++) {
        names.add(this.nodes[n].inputs[k]);
      }
    }
    for (let l: number = 0; l < this.latches.length; l++) {
      names.add(this.latches[l].input);
      names.add(this.latches[l].output);
      if (this.latches[l].hasControl &&
        this.latches[l].control.toUpperCase() !== 'NIL') {
        names.add(this.latches[l].control);
      }
    }
    for (let c: number = 0; c < this.clocks.length; c++) {
      names.add(this.clocks[c].name);
    }
    for (let g: number = 0; g < this.gates.length; g++) {
      names.add(this.gates[g].output);
      for (let k: number = 0; k < this.gates[g].inputs.length; k++) {
        names.add(this.gates[g].inputs[k]);
      }
    }
    return Array.from(names.values());
  }

  evaluate(inputs: Value[]): Value[] {
    return this.evaluateWithState(inputs, this.initialState());
  }

  evaluateWithState(inputs: Value[], state: BlifSequentialState): Value[] {
    this.ensureFlat();
    if (inputs.length !== this.inputs.length) {
      throw new Error('BLIF model "' + this.name + '" expects ' +
        String(this.inputs.length) + ' input values, got ' + String(inputs.length));
    }
    const levels: Map<string, number> = this.evaluateLevels(inputs, state);
    return this.translateOutputs(levels);
  }

  evaluateSignals(inputs: Map<string, number>,
    state: BlifSequentialState | null): Map<string, number> {
    this.ensureFlat();
    const levels: Map<string, number> = new Map<string, number>();
    levels.set('$false', BLIF_STATE_ZERO);
    levels.set('$true', BLIF_STATE_ONE);
    levels.set('$undef', BLIF_STATE_UNKNOWN);
    for (let i: number = 0; i < this.inputNets.length; i++) {
      const net: string = this.inputNets[i];
      const supplied: number | undefined = inputs.get(net);
      levels.set(net, supplied === undefined ? BLIF_STATE_UNKNOWN : supplied);
    }
    if (state !== null) {
      for (let i: number = 0; i < this.latches.length; i++) {
        const latch: BlifLatch = this.latches[i];
        const level: number = latch.isConstant() ? this.constantLevel(latch) :
          (state.latchLevel(latch.output) === undefined ?
            this.effectiveInitialLevel(latch) : (state.latchLevel(latch.output) as number));
        levels.set(latch.output, level);
      }
    } else {
      for (let i: number = 0; i < this.latches.length; i++) {
        const latch: BlifLatch = this.latches[i];
        const supplied: number | undefined = inputs.get(latch.output);
        const level: number = latch.isConstant() ? this.constantLevel(latch) :
          (supplied === undefined ? this.effectiveInitialLevel(latch) : supplied);
        levels.set(latch.output, level);
      }
    }
    for (let k: number = 0; k < this.evaluationOrder.length; k++) {
      const node: BlifNamesNode = this.evaluationOrder[k];
      levels.set(node.output, BlifModel.evaluateNode(node, levels));
    }
    for (let i: number = 0; i < this.outputNets.length; i++) {
      const net: string = this.outputNets[i];
      if (!levels.has(net)) {
        levels.set(net, BLIF_STATE_ZERO);
      }
    }
    return levels;
  }

  initialState(): BlifSequentialState {
    const state: BlifSequentialState = new BlifSequentialState();
    for (let i: number = 0; i < this.latches.length; i++) {
      const latch: BlifLatch = this.latches[i];
      state.setLatchState(latch.output, this.effectiveInitialLevel(latch),
        BLIF_STATE_UNKNOWN);
    }
    return state;
  }

  step(inputs: Value[], state: BlifSequentialState, clock: Sig): Value[] {
    return this.stepInternal(inputs, state, clock, '', BLIF_STATE_UNKNOWN);
  }

  /**
   * Advances one deterministic full cycle of the single `.clock` declared clock:
   * one step with the clock low, then one step with the clock high (rising edge).
   * The declared clock net is injected into level evaluation at each half-step.
   */
  stepClock(state: BlifSequentialState, inputs?: Value[]): Value[] {
    if (this.clocks.length !== 1) {
      throw new Error('BLIF stepClock requires exactly one .clock declaration, found ' +
        String(this.clocks.length));
    }
    const clockName: string = this.clocks[0].name;
    let values: Value[] = [];
    if (inputs !== undefined) {
      values = inputs;
    } else {
      for (let i: number = 0; i < this.inputs.length; i++) {
        values.push(Value.UNKNOWN);
      }
    }
    this.stepInternal(values, state, Sig.ZERO, clockName, BLIF_STATE_ZERO);
    return this.stepInternal(values, state, Sig.ONE, clockName, BLIF_STATE_ONE);
  }

  private stepInternal(inputs: Value[], state: BlifSequentialState, clock: Sig,
    clockNet: string, clockLevel: number): Value[] {
    this.ensureFlat();
    if (inputs.length !== this.inputs.length) {
      throw new Error('BLIF model "' + this.name + '" expects ' +
        String(this.inputs.length) + ' input values, got ' + String(inputs.length));
    }
    const levels: Map<string, number> =
      this.evaluateLevels(inputs, state, clockNet, clockLevel);
    const nextValues: Map<string, number> = new Map<string, number>();
    const nextControls: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < this.latches.length; i++) {
      const latch: BlifLatch = this.latches[i];
      const data: number = BlifModel.levelOf(levels, latch.input);
      const control: number = this.resolveControl(latch, levels, clock);
      let oldQ: number | undefined = state.latchLevel(latch.output);
      if (oldQ === undefined) {
        oldQ = this.effectiveInitialLevel(latch);
      }
      if (latch.isConstant()) {
        oldQ = this.constantLevel(latch);
      }
      const previous: number = state.controlLevel(latch.output);
      const next: number = BlifModel.nextLatchLevel(latch, data, control, previous,
        oldQ as number);
      nextValues.set(latch.output, next);
      nextControls.set(latch.output, control);
    }
    nextValues.forEach((level: number, output: string): void => {
      const control: number | undefined = nextControls.get(output);
      state.setLatchState(output, level,
        control === undefined ? BLIF_STATE_UNKNOWN : control);
    });
    const nextLevels: Map<string, number> =
      this.evaluateLevels(inputs, state, clockNet, clockLevel);
    return this.translateOutputs(nextLevels);
  }

  /**
   * Returns a model whose primary .names nodes with a matching exdc output
   * network are re-synthesized by Quine-McCluskey using the exdc on-set as
   * don't-cares. Nodes with more than 12 union inputs or explicit X rows are
   * kept unchanged with a diagnostic. The original model is not mutated.
   */
  minimizeWithExdc(): BlifModel {
    if (this.exdcBlocks.length === 0) {
      return this;
    }
    const extraDiagnostics: string[] = this.diagnosticsList.slice();
    const exdcByOutput: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let b: number = 0; b < this.exdcBlocks.length; b++) {
      const block: BlifExdcBlock = this.exdcBlocks[b];
      for (let n: number = 0; n < block.nodes.length; n++) {
        const exdcNode: BlifNamesNode = block.nodes[n];
        if (!exdcByOutput.has(exdcNode.output)) {
          exdcByOutput.set(exdcNode.output, exdcNode);
        } else {
          extraDiagnostics.push('exdc: duplicate don\'t-care network for output "' +
            exdcNode.output + '"; first network used');
        }
      }
    }
    const newNodes: BlifNamesNode[] = [];
    let changed: boolean = false;
    for (let n: number = 0; n < this.nodes.length; n++) {
      const node: BlifNamesNode = this.nodes[n];
      const exdcNode: BlifNamesNode | undefined = exdcByOutput.get(node.output);
      if (exdcNode === undefined) {
        newNodes.push(node);
        continue;
      }
      const simplified: BlifNamesNode | null =
        BlifModel.minimizeNodeWithExdc(node, exdcNode, extraDiagnostics);
      if (simplified === null) {
        newNodes.push(node);
      } else {
        newNodes.push(simplified);
        changed = true;
      }
    }
    if (!changed) {
      if (extraDiagnostics.length === this.diagnosticsList.length) {
        return this;
      }
      return new BlifModel(this.name, this.inputNets, this.outputNets, this.nodes,
        this.evaluationOrder, this.latches, this.subckts, this.clocks, this.gates,
        this.fsmItems, this.exdcBlocks, this.unknownDirectives, this.comments,
        extraDiagnostics);
    }
    const producerByNet: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let n: number = 0; n < newNodes.length; n++) {
      producerByNet.set(newNodes[n].output, newNodes[n]);
    }
    const inputSet: Set<string> = new Set<string>(this.inputNets);
    const order: BlifNamesNode[] = BlifModel.buildEvaluationOrder(newNodes,
      producerByNet, inputSet);
    return new BlifModel(this.name, this.inputNets, this.outputNets, newNodes, order,
      this.latches, this.subckts, this.clocks, this.gates, this.fsmItems,
      this.exdcBlocks, this.unknownDirectives, this.comments, extraDiagnostics);
  }

  synthesize(): BlifModel {
    return this.minimizeWithExdc();
  }

  private static cubeMatches(row: BlifTruthRow, positions: number[],
    minterm: number): boolean {
    for (let i: number = 0; i < positions.length; i++) {
      const want: string = row.inputPattern.charAt(i);
      if (want === '-') {
        continue;
      }
      const bit: boolean = ((minterm >> positions[i]) & 1) !== 0;
      if ((want === '1') !== bit) {
        return false;
      }
    }
    return true;
  }

  private static minimizeNodeWithExdc(node: BlifNamesNode, exdcNode: BlifNamesNode,
    diagnostics: string[]): BlifNamesNode | null {
    for (let r: number = 0; r < node.rows.length; r++) {
      if (node.rows[r].output === 'X') {
        diagnostics.push('exdc: node "' + node.output +
          '" contains explicit X rows; kept unchanged');
        return null;
      }
    }
    const seenVars: Set<string> = new Set<string>();
    const varList: string[] = [];
    for (let i: number = 0; i < node.inputs.length; i++) {
      if (!seenVars.has(node.inputs[i])) {
        seenVars.add(node.inputs[i]);
        varList.push(node.inputs[i]);
      }
    }
    for (let i: number = 0; i < exdcNode.inputs.length; i++) {
      if (!seenVars.has(exdcNode.inputs[i])) {
        seenVars.add(exdcNode.inputs[i]);
        varList.push(exdcNode.inputs[i]);
      }
    }
    if (varList.length > 12) {
      diagnostics.push('exdc: node "' + node.output + '" has ' +
        String(varList.length) +
        ' union inputs, exceeding the 12-input minimization bound; kept unchanged');
      return null;
    }
    const indexByVar: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < varList.length; i++) {
      indexByVar.set(varList[i], i);
    }
    const nodePos: number[] = [];
    for (let i: number = 0; i < node.inputs.length; i++) {
      const pos: number | undefined = indexByVar.get(node.inputs[i]);
      nodePos.push(pos === undefined ? 0 : pos);
    }
    const exdcPos: number[] = [];
    for (let i: number = 0; i < exdcNode.inputs.length; i++) {
      const pos: number | undefined = indexByVar.get(exdcNode.inputs[i]);
      exdcPos.push(pos === undefined ? 0 : pos);
    }
    const n: number = varList.length;
    const size: number = 1 << n;
    const on: boolean[] = [];
    const dc: boolean[] = [];
    for (let m: number = 0; m < size; m++) {
      on.push(false);
      dc.push(false);
    }
    for (let m: number = 0; m < size; m++) {
      let isOn: boolean = false;
      for (let r: number = 0; r < node.rows.length; r++) {
        if (node.rows[r].output === '1' &&
          BlifModel.cubeMatches(node.rows[r], nodePos, m)) {
          isOn = true;
          break;
        }
      }
      on[m] = isOn;
      if (!isOn) {
        let isDc: boolean = false;
        for (let r: number = 0; r < exdcNode.rows.length; r++) {
          if (exdcNode.rows[r].output === '1' &&
            BlifModel.cubeMatches(exdcNode.rows[r], exdcPos, m)) {
            isDc = true;
            break;
          }
        }
        dc[m] = isDc;
      }
    }
    const primes: BlifQmImplicant[] = BlifModel.quineMcCluskey(on, dc, n);
    const required: number[] = [];
    for (let m: number = 0; m < size; m++) {
      if (on[m]) {
        required.push(m);
      }
    }
    const selected: boolean[] = [];
    for (let p: number = 0; p < primes.length; p++) {
      selected.push(false);
    }
    if (required.length > 0) {
      for (let r: number = 0; r < required.length; r++) {
        const minterm: number = required[r];
        let coverCount: number = 0;
        let coverIndex: number = -1;
        for (let p: number = 0; p < primes.length; p++) {
          if (primes[p].covers(minterm)) {
            coverCount++;
            coverIndex = p;
          }
        }
        if (coverCount === 1) {
          selected[coverIndex] = true;
        }
      }
      while (true) {
        let allCovered: boolean = true;
        for (let r: number = 0; r < required.length; r++) {
          const minterm: number = required[r];
          let covered: boolean = false;
          for (let p: number = 0; p < primes.length; p++) {
            if (selected[p] && primes[p].covers(minterm)) {
              covered = true;
              break;
            }
          }
          if (!covered) {
            allCovered = false;
            break;
          }
        }
        if (allCovered) {
          break;
        }
        let best: number = -1;
        let bestUncovered: number = -1;
        let bestLiterals: number = -1;
        for (let p: number = 0; p < primes.length; p++) {
          if (selected[p]) {
            continue;
          }
          let uncovered: number = 0;
          for (let r: number = 0; r < required.length; r++) {
            const minterm: number = required[r];
            if (!primes[p].covers(minterm)) {
              continue;
            }
            let already: boolean = false;
            for (let q: number = 0; q < primes.length; q++) {
              if (selected[q] && primes[q].covers(minterm)) {
                already = true;
                break;
              }
            }
            if (!already) {
              uncovered++;
            }
          }
          const literals: number = BlifModel.popcount(primes[p].mask);
          if (uncovered > bestUncovered ||
            (uncovered === bestUncovered && literals > bestLiterals)) {
            best = p;
            bestUncovered = uncovered;
            bestLiterals = literals;
          }
        }
        if (best < 0 || bestUncovered <= 0) {
          break;
        }
        selected[best] = true;
      }
    }
    const rows: BlifTruthRow[] = [];
    const seenRows: Set<string> = new Set<string>();
    for (let p: number = 0; p < primes.length; p++) {
      if (!selected[p]) {
        continue;
      }
      const imp: BlifQmImplicant = primes[p];
      let pattern: string = '';
      for (let i: number = 0; i < n; i++) {
        if ((imp.mask & (1 << i)) === 0) {
          pattern += '-';
        } else {
          pattern += (imp.value & (1 << i)) !== 0 ? '1' : '0';
        }
      }
      if (!seenRows.has(pattern)) {
        seenRows.add(pattern);
        rows.push(new BlifTruthRow(pattern, '1'));
      }
    }
    return new BlifNamesNode(node.output, varList, rows, node.line);
  }

  private static popcount(value: number): number {
    let count: number = 0;
    let v: number = value;
    while (v !== 0) {
      count += v & 1;
      v = v >> 1;
    }
    return count;
  }

  private static quineMcCluskey(on: boolean[], dc: boolean[], n: number): BlifQmImplicant[] {
    const fullMask: number = (1 << n) - 1;
    let current: BlifQmImplicant[] = [];
    for (let m: number = 0; m < on.length; m++) {
      if (on[m] || dc[m]) {
        current.push(new BlifQmImplicant(m, fullMask));
      }
    }
    const primes: BlifQmImplicant[] = [];
    const primeKeys: Set<string> = new Set<string>();
    while (current.length > 0) {
      const groups: Map<number, BlifQmImplicant[]> =
        new Map<number, BlifQmImplicant[]>();
      for (let i: number = 0; i < current.length; i++) {
        const imp: BlifQmImplicant = current[i];
        const existing: BlifQmImplicant[] | undefined = groups.get(imp.mask);
        if (existing === undefined) {
          groups.set(imp.mask, [imp]);
        } else {
          existing.push(imp);
        }
      }
      const nextMap: Map<string, BlifQmImplicant> = new Map<string, BlifQmImplicant>();
      const combined: boolean[] = [];
      for (let i: number = 0; i < current.length; i++) {
        combined.push(false);
      }
      groups.forEach((group: BlifQmImplicant[]): void => {
        for (let i: number = 0; i < group.length; i++) {
          for (let j: number = i + 1; j < group.length; j++) {
            const a: BlifQmImplicant = group[i];
            const b: BlifQmImplicant = group[j];
            const diff: number = a.value ^ b.value;
            if (diff === 0 || (diff & (diff - 1)) !== 0) {
              continue;
            }
            if ((diff & a.mask) === 0) {
              continue;
            }
            const newMask: number = a.mask & ~diff;
            const newValue: number = a.value & newMask;
            const candidate: BlifQmImplicant = new BlifQmImplicant(newValue, newMask);
            if (!nextMap.has(candidate.key())) {
              nextMap.set(candidate.key(), candidate);
            }
            for (let c: number = 0; c < current.length; c++) {
              if (current[c] === a || current[c] === b) {
                combined[c] = true;
              }
            }
          }
        }
      });
      for (let i: number = 0; i < current.length; i++) {
        if (!combined[i]) {
          const imp: BlifQmImplicant = current[i];
          if (!primeKeys.has(imp.key())) {
            primeKeys.add(imp.key());
            primes.push(imp);
          }
        }
      }
      current = [];
      nextMap.forEach((imp: BlifQmImplicant): void => {
        current.push(imp);
      });
    }
    return primes;
  }

  /** Extracts the first .start_kiss block as a structured BlifFsmSpec, or null. */
  extractFsm(): BlifFsmSpec | null {
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      if (this.fsmItems[i].block) {
        return BlifModel.parseFsmSpec(this.fsmItems[i]);
      }
    }
    return null;
  }

  extractFsms(): BlifFsmSpec[] {
    const result: BlifFsmSpec[] = [];
    for (let i: number = 0; i < this.fsmItems.length; i++) {
      if (this.fsmItems[i].block) {
        result.push(BlifModel.parseFsmSpec(this.fsmItems[i]));
      }
    }
    return result;
  }

  private static parseFsmSpec(item: BlifFsmItem): BlifFsmSpec {
    let inputCount: number = 0;
    let outputCount: number = 0;
    let productCount: number = 0;
    let stateCount: number = 0;
    let hasProductCount: boolean = false;
    let hasStateCount: boolean = false;
    let sawInputs: boolean = false;
    let sawOutputs: boolean = false;
    const resetStates: string[] = [];
    let inputSignals: string[] = [];
    let outputSignals: string[] = [];
    const transitions: BlifFsmTransition[] = [];
    const stateNames: string[] = [];
    const stateSet: Set<string> = new Set<string>();
    const seenRows: Set<string> = new Set<string>();
    let error: string = '';
    for (let l: number = 0; l < item.bodyLines.length; l++) {
      const bodyLine: string = item.bodyLines[l];
      const tokens: string[] = BlifModel.tokenize(bodyLine);
      if (tokens.length === 0) {
        continue;
      }
      if (tokens[0].charAt(0) === '.') {
        const cmd: string = tokens[0].toLowerCase();
        if (cmd === '.i') {
          if (tokens.length !== 2 || !/^[0-9]+$/.test(tokens[1])) {
            if (error.length === 0) {
              error = '.i requires one non-negative integer';
            }
          } else {
            inputCount = Number.parseInt(tokens[1], 10);
            sawInputs = true;
          }
        } else if (cmd === '.o') {
          if (tokens.length !== 2 || !/^[0-9]+$/.test(tokens[1])) {
            if (error.length === 0) {
              error = '.o requires one non-negative integer';
            }
          } else {
            outputCount = Number.parseInt(tokens[1], 10);
            sawOutputs = true;
          }
        } else if (cmd === '.p') {
          if (tokens.length !== 2 || !/^[0-9]+$/.test(tokens[1])) {
            if (error.length === 0) {
              error = '.p requires one non-negative integer';
            }
          } else {
            productCount = Number.parseInt(tokens[1], 10);
            hasProductCount = true;
          }
        } else if (cmd === '.s') {
          if (tokens.length !== 2 || !/^[0-9]+$/.test(tokens[1])) {
            if (error.length === 0) {
              error = '.s requires one non-negative integer';
            }
          } else {
            stateCount = Number.parseInt(tokens[1], 10);
            hasStateCount = true;
          }
        } else if (cmd === '.r') {
          if (tokens.length < 2) {
            if (error.length === 0) {
              error = '.r requires at least one state name';
            }
          } else {
            for (let t: number = 1; t < tokens.length; t++) {
              resetStates.push(tokens[t]);
            }
          }
        } else if (cmd === '.ilb') {
          inputSignals = [];
          for (let t: number = 1; t < tokens.length; t++) {
            inputSignals.push(tokens[t]);
          }
        } else if (cmd === '.ob') {
          outputSignals = [];
          for (let t: number = 1; t < tokens.length; t++) {
            outputSignals.push(tokens[t]);
          }
        } else if (cmd !== '.end_kiss') {
          if (error.length === 0) {
            error = 'unsupported KISS directive "' + tokens[0] + '"';
          }
        }
        continue;
      }
      if (tokens.length !== 4) {
        if (error.length === 0) {
          error = 'KISS transition row must have 4 fields ' +
            '(<input> <present-state> <next-state> <output>): ' + bodyLine;
        }
        continue;
      }
      const inputPattern: string = tokens[0];
      const currentState: string = tokens[1];
      const nextState: string = tokens[2];
      const outputPattern: string = tokens[3];
      if (sawInputs && inputPattern.length !== inputCount) {
        if (error.length === 0) {
          error = 'KISS input pattern "' + inputPattern + '" has width ' +
            String(inputPattern.length) + ', expected ' + String(inputCount);
        }
      }
      for (let c: number = 0; c < inputPattern.length; c++) {
        const ch: string = inputPattern.charAt(c);
        if (ch !== '0' && ch !== '1' && ch !== '-') {
          if (error.length === 0) {
            error = 'KISS input pattern "' + inputPattern +
              '" contains invalid character "' + ch + '"';
          }
        }
      }
      if (sawOutputs && outputPattern.length !== outputCount) {
        if (error.length === 0) {
          error = 'KISS output pattern "' + outputPattern + '" has width ' +
            String(outputPattern.length) + ', expected ' + String(outputCount);
        }
      }
      for (let c: number = 0; c < outputPattern.length; c++) {
        const ch: string = outputPattern.charAt(c);
        if (ch !== '0' && ch !== '1' && ch !== '-') {
          if (error.length === 0) {
            error = 'KISS output pattern "' + outputPattern +
              '" contains invalid character "' + ch + '"';
          }
        }
      }
      const rowKey: string = inputPattern + '|' + currentState;
      if (seenRows.has(rowKey) && error.length === 0) {
        error = 'duplicate KISS transition for input "' + inputPattern +
          '" in state "' + currentState + '"';
      }
      seenRows.add(rowKey);
      if (!stateSet.has(currentState)) {
        stateSet.add(currentState);
        stateNames.push(currentState);
      }
      if (!stateSet.has(nextState)) {
        stateSet.add(nextState);
        stateNames.push(nextState);
      }
      transitions.push(new BlifFsmTransition(inputPattern, currentState, nextState,
        outputPattern, item.line));
    }
    if (!sawInputs && error.length === 0) {
      error = 'KISS block is missing .i <inputs>';
    }
    if (!sawOutputs && error.length === 0) {
      error = 'KISS block is missing .o <outputs>';
    }
    if (hasProductCount && transitions.length !== productCount && error.length === 0) {
      error = '.p declares ' + String(productCount) + ' transitions but ' +
        String(transitions.length) + ' rows were found';
    }
    for (let r: number = 0; r < resetStates.length; r++) {
      if (!stateSet.has(resetStates[r])) {
        stateSet.add(resetStates[r]);
        stateNames.push(resetStates[r]);
      }
    }
    if (hasStateCount && stateNames.length !== stateCount && error.length === 0) {
      error = '.s declares ' + String(stateCount) + ' states but ' +
        String(stateNames.length) + ' states were found';
    }
    if (stateNames.length === 0 && error.length === 0) {
      error = 'KISS block has no states or transitions';
    }
    if (inputSignals.length > 0 && sawInputs && inputSignals.length !== inputCount &&
      error.length === 0) {
      error = '.ilb lists ' + String(inputSignals.length) + ' inputs, expected ' +
        String(inputCount);
    }
    if (outputSignals.length > 0 && sawOutputs && outputSignals.length !== outputCount &&
      error.length === 0) {
      error = '.ob lists ' + String(outputSignals.length) + ' outputs, expected ' +
        String(outputCount);
    }
    return new BlifFsmSpec(inputCount, outputCount, productCount, stateCount,
      hasProductCount, hasStateCount, resetStates, inputSignals, outputSignals,
      stateNames, transitions, item.line, error);
  }

  private static uniqueSignal(base: string, used: Set<string>): string {
    let candidate: string = base;
    let suffix: number = 0;
    while (used.has(candidate)) {
      suffix++;
      candidate = base + String(suffix);
    }
    used.add(candidate);
    return candidate;
  }

  private static stateCode(index: number, width: number): string {
    let bits: string = '';
    for (let b: number = width - 1; b >= 0; b--) {
      bits += ((index >> b) & 1) !== 0 ? '1' : '0';
    }
    return bits;
  }

  /**
   * Synthesizes the first .start_kiss block into a binary-state-encoded
   * sequential model: one re latch per state bit (control NIL, reset state as
   * initial value), and .names covers for each next-state bit and output bit.
   */
  synthesizeFsm(): BlifModel {
    const spec: BlifFsmSpec | null = this.extractFsm();
    if (spec === null) {
      throw new Error('BLIF model "' + this.name +
        '" has no .start_kiss block to synthesize');
    }
    if (!spec.valid()) {
      throw new Error('invalid .start_kiss block: ' + spec.error());
    }
    const newDiagnostics: string[] = this.diagnosticsList.slice();
    const states: string[] = spec.stateNames;
    const stateCount: number = states.length;
    let width: number = 1;
    while ((1 << width) < stateCount && width < 17) {
      width++;
    }
    if (stateCount > (1 << 16)) {
      throw new Error('FSM has ' + String(stateCount) +
        ' states, exceeding the supported 65536-state synthesis bound');
    }
    const stateIndex: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < stateCount; i++) {
      stateIndex.set(states[i], i);
    }
    const usedNets: Set<string> = new Set<string>();
    const fsmInputs: string[] = [];
    for (let i: number = 0; i < spec.inputCount; i++) {
      const base: string = i < spec.inputSignals.length ? spec.inputSignals[i] :
        'in' + String(i);
      fsmInputs.push(BlifModel.uniqueSignal(base, usedNets));
    }
    const fsmOutputs: string[] = [];
    for (let i: number = 0; i < spec.outputCount; i++) {
      const base: string = i < spec.outputSignals.length ? spec.outputSignals[i] :
        'out' + String(i);
      fsmOutputs.push(BlifModel.uniqueSignal(base, usedNets));
    }
    const stateNets: string[] = [];
    const nextStateNets: string[] = [];
    for (let b: number = 0; b < width; b++) {
      stateNets.push(BlifModel.uniqueSignal('$state' + String(b), usedNets));
    }
    for (let b: number = 0; b < width; b++) {
      nextStateNets.push(BlifModel.uniqueSignal('$next_state' + String(b), usedNets));
    }
    const coverInputs: string[] = fsmInputs.slice();
    for (let b: number = 0; b < width; b++) {
      coverInputs.push(stateNets[b]);
    }
    const nextPatterns: string[][] = [];
    for (let b: number = 0; b < width; b++) {
      nextPatterns.push([]);
    }
    const outputPatterns: string[][] = [];
    for (let o: number = 0; o < spec.outputCount; o++) {
      outputPatterns.push([]);
    }
    for (let t: number = 0; t < spec.transitions.length; t++) {
      const transition: BlifFsmTransition = spec.transitions[t];
      const currentIndex: number | undefined = stateIndex.get(transition.currentState);
      const nextIndex: number | undefined = stateIndex.get(transition.nextState);
      if (currentIndex === undefined || nextIndex === undefined) {
        continue;
      }
      const stateBits: string = BlifModel.stateCode(currentIndex, width);
      const nextBits: string = BlifModel.stateCode(nextIndex, width);
      const pattern: string = transition.inputPattern + stateBits;
      for (let b: number = 0; b < width; b++) {
        if (nextBits.charAt(b) === '1' && nextPatterns[b].indexOf(pattern) < 0) {
          nextPatterns[b].push(pattern);
        }
      }
      for (let o: number = 0; o < spec.outputCount; o++) {
        if (transition.outputPattern.charAt(o) === '1' &&
          outputPatterns[o].indexOf(pattern) < 0) {
          outputPatterns[o].push(pattern);
        }
      }
    }
    const newNodes: BlifNamesNode[] = [];
    for (let b: number = 0; b < width; b++) {
      const rows: BlifTruthRow[] = [];
      for (let p: number = 0; p < nextPatterns[b].length; p++) {
        rows.push(new BlifTruthRow(nextPatterns[b][p], '1'));
      }
      newNodes.push(new BlifNamesNode(nextStateNets[b], coverInputs, rows, spec.line));
    }
    for (let o: number = 0; o < spec.outputCount; o++) {
      const rows: BlifTruthRow[] = [];
      for (let p: number = 0; p < outputPatterns[o].length; p++) {
        rows.push(new BlifTruthRow(outputPatterns[o][p], '1'));
      }
      newNodes.push(new BlifNamesNode(fsmOutputs[o], coverInputs, rows, spec.line));
    }
    const resetName: string = spec.resetStates.length === 0 ? states[0] :
      spec.resetStates[0];
    let resetIndex: number = 0;
    const resolvedReset: number | undefined = stateIndex.get(resetName);
    if (resolvedReset !== undefined) {
      resetIndex = resolvedReset;
    }
    const resetBits: string = BlifModel.stateCode(resetIndex, width);
    const newLatches: BlifLatch[] = [];
    for (let b: number = 0; b < width; b++) {
      newLatches.push(new BlifLatch(nextStateNets[b], stateNets[b], 're', 'NIL',
        resetBits.charAt(b), true, true, false, spec.line));
    }
    const clockUsed: Set<string> = new Set<string>();
    usedNets.forEach((net: string): void => {
      clockUsed.add(net);
    });
    const clockName: string = BlifModel.uniqueSignal('clk', clockUsed);
    const newClocks: BlifClock[] = [new BlifClock(clockName, 1, spec.line)];
    newDiagnostics.push('fsm: synthesized ' + String(stateCount) + ' state(s) using ' +
      String(width) + ' binary state bit(s), reset state "' + resetName +
      '" (no one-hot encoding; incomplete/overlapping rows use default-0 semantics)');
    const synthName: string = this.name.length === 0 ? 'fsm' : this.name;
    const producerByNet: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let n: number = 0; n < newNodes.length; n++) {
      producerByNet.set(newNodes[n].output, newNodes[n]);
    }
    const inputSet: Set<string> = new Set<string>(fsmInputs);
    const order: BlifNamesNode[] = BlifModel.buildEvaluationOrder(newNodes,
      producerByNet, inputSet);
    return new BlifModel(synthName, fsmInputs, fsmOutputs, newNodes, order, newLatches,
      [], newClocks, [], this.fsmItems, this.exdcBlocks, this.unknownDirectives,
      this.comments, newDiagnostics);
  }

  flatten(): BlifModel {
    if (this.subckts.length === 0) {
      return this;
    }
    throw new Error('BLIF model "' + this.name +
      '" contains .subckt references; use flattenWithMap() or flattenWithResolver()');
  }

  flattenWithMap(models: Map<string, BlifModel>): BlifModel {
    return this.flattenWithResolver(new BlifMapResolver(models));
  }

  flattenWithResolver(resolver: BlifModelResolver): BlifModel {
    if (this.subckts.length === 0) {
      return this;
    }
    const ctx: BlifFlattenContext = new BlifFlattenContext(resolver);
    ctx.stack.add(this.name);
    this.expandInto(ctx, this, new Map<string, string>(), '');
    const producerByNet: Map<string, BlifNamesNode> = new Map<string, BlifNamesNode>();
    for (let n: number = 0; n < ctx.nodes.length; n++) {
      producerByNet.set(ctx.nodes[n].output, ctx.nodes[n]);
    }
    const inputSet: Set<string> = new Set<string>(this.inputNets);
    const order: BlifNamesNode[] = BlifModel.buildEvaluationOrder(ctx.nodes,
      producerByNet, inputSet);
    return new BlifModel(this.name, this.inputNets, this.outputNets, ctx.nodes, order,
      ctx.latches, [], this.clocks, this.gates, this.fsmItems, this.exdcBlocks,
      this.unknownDirectives, this.comments, this.diagnosticsList);
  }

  private expandInto(ctx: BlifFlattenContext, source: BlifModel,
    rename: Map<string, string>, prefix: string): void {
    for (let n: number = 0; n < source.nodes.length; n++) {
      const node: BlifNamesNode = source.nodes[n];
      const out: string = BlifModel.renameNet(node.output, rename, prefix);
      if (ctx.driven.has(out)) {
        throw new Error('BLIF flatten: duplicate driver for signal "' + out + '"');
      }
      ctx.driven.add(out);
      const inputs: string[] = [];
      for (let i: number = 0; i < node.inputs.length; i++) {
        inputs.push(BlifModel.renameNet(node.inputs[i], rename, prefix));
      }
      ctx.nodes.push(new BlifNamesNode(out, inputs, node.rows, node.line));
    }
    for (let l: number = 0; l < source.latches.length; l++) {
      const latch: BlifLatch = source.latches[l];
      const out: string = BlifModel.renameNet(latch.output, rename, prefix);
      if (ctx.driven.has(out)) {
        throw new Error('BLIF flatten: duplicate driver for signal "' + out + '"');
      }
      ctx.driven.add(out);
      const input: string = BlifModel.renameNet(latch.input, rename, prefix);
      let control: string = latch.control;
      if (latch.hasControl && control.toUpperCase() !== 'NIL') {
        control = BlifModel.renameNet(control, rename, prefix);
      }
      ctx.latches.push(new BlifLatch(input, out, latch.type, control, latch.init,
        latch.hasControl, latch.hasInit, latch.mlatch, latch.line));
    }
    for (let s: number = 0; s < source.subckts.length; s++) {
      const sub: BlifSubckt = source.subckts[s];
      const child: BlifModel | null = ctx.resolver.resolveModel(sub.modelName);
      if (child === null) {
        throw new Error('BLIF: unresolved .subckt model "' + sub.modelName + '"');
      }
      if (ctx.stack.has(child.name)) {
        throw new Error('BLIF: cyclic .subckt reference involving model "' +
          child.name + '"');
      }
      ctx.stack.add(child.name);
      const childPorts: Set<string> = new Set<string>();
      for (let p: number = 0; p < child.inputNets.length; p++) {
        childPorts.add(child.inputNets[p]);
      }
      for (let p: number = 0; p < child.outputNets.length; p++) {
        childPorts.add(child.outputNets[p]);
      }
      const childRename: Map<string, string> = new Map<string, string>();
      for (let b: number = 0; b < sub.formals.length; b++) {
        const formal: string = sub.formals[b];
        if (!childPorts.has(formal)) {
          throw new Error('BLIF: unknown formal "' + formal +
            '" in .subckt instance of model "' + sub.modelName + '"');
        }
        childRename.set(formal,
          BlifModel.renameNet(sub.actuals[b], rename, prefix));
      }
      const childPrefix: string = prefix + sub.modelName + '$' + String(s) + '/';
      this.expandInto(ctx, child, childRename, childPrefix);
      ctx.stack.delete(child.name);
    }
  }

  private ensureFlat(): void {
    if (this.subckts.length > 0) {
      throw new Error('BLIF model "' + this.name +
        '" has unresolved .subckt references; flatten it before evaluation');
    }
  }

  private evaluateLevels(inputs: Value[], state: BlifSequentialState,
    clockNet: string = '', clockLevel: number = BLIF_STATE_UNKNOWN): Map<string, number> {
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
    for (let i: number = 0; i < this.latches.length; i++) {
      const latch: BlifLatch = this.latches[i];
      let level: number | undefined = state.latchLevel(latch.output);
      if (latch.isConstant()) {
        level = this.constantLevel(latch);
      } else if (level === undefined) {
        level = this.effectiveInitialLevel(latch);
      }
      levels.set(latch.output, level as number);
    }
    if (clockNet.length > 0) {
      levels.set(clockNet, clockLevel);
    }
    for (let k: number = 0; k < this.evaluationOrder.length; k++) {
      const node: BlifNamesNode = this.evaluationOrder[k];
      levels.set(node.output, BlifModel.evaluateNode(node, levels));
    }
    return levels;
  }

  private translateOutputs(levels: Map<string, number>): Value[] {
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

  private resolveControl(latch: BlifLatch, levels: Map<string, number>,
    clock: Sig): number {
    if (latch.hasControl && latch.control.toUpperCase() !== 'NIL') {
      return BlifModel.levelOf(levels, latch.control);
    }
    return clock as number;
  }

  private constantLevel(latch: BlifLatch): number {
    return latch.type === 'high' ? BLIF_STATE_ONE : BLIF_STATE_ZERO;
  }

  private effectiveInitialLevel(latch: BlifLatch): number {
    if (latch.isConstant()) {
      return this.constantLevel(latch);
    }
    return latch.initialLevel();
  }

  private static renameNet(net: string, rename: Map<string, string>,
    prefix: string): string {
    const bound: string | undefined = rename.get(net);
    if (bound !== undefined) {
      return bound;
    }
    return prefix + net;
  }

  private static nextLatchLevel(latch: BlifLatch, data: number, control: number,
    previous: number, oldQ: number): number {
    if (latch.type === 'high') {
      return BLIF_STATE_ONE;
    }
    if (latch.type === 'low') {
      return BLIF_STATE_ZERO;
    }
    if (latch.type === 'as') {
      return data;
    }
    if (latch.type === 'ah') {
      return control === BLIF_STATE_ONE ? data : oldQ;
    }
    if (latch.type === 'al') {
      return control === BLIF_STATE_ZERO ? data : oldQ;
    }
    if (latch.type === 're') {
      return previous === BLIF_STATE_ZERO && control === BLIF_STATE_ONE ? data : oldQ;
    }
    if (latch.type === 'fe') {
      return previous === BLIF_STATE_ONE && control === BLIF_STATE_ZERO ? data : oldQ;
    }
    return oldQ;
  }

  private static logicalLines(source: string,
    comments: string[]): BlifLogicalLine[] {
    const physical: string[] = source.split(/\r\n|\r|\n/);
    const result: BlifLogicalLine[] = [];
    let buffer: string = '';
    let startLine: number = 0;
    let pending: boolean = false;
    for (let i: number = 0; i < physical.length; i++) {
      let raw: string = physical[i];
      const hash: number = raw.indexOf('#');
      if (hash >= 0) {
        comments.push(raw.substring(hash).replace(/\s+$/, ''));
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

  static compareStrings(left: string, right: string): number {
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

  private static canonicalLatches(latches: BlifLatch[]): string[] {
    const out: string[] = new Array<string>(latches.length);
    for (let i: number = 0; i < latches.length; i++) {
      out[i] = latches[i].text();
    }
    out.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return out;
  }

  private static canonicalSubckts(subckts: BlifSubckt[]): string[] {
    const out: string[] = new Array<string>(subckts.length);
    for (let i: number = 0; i < subckts.length; i++) {
      out[i] = subckts[i].sortKey();
    }
    out.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return out;
  }

  private static canonicalClocks(clocks: BlifClock[]): string[] {
    const out: string[] = new Array<string>(clocks.length);
    for (let i: number = 0; i < clocks.length; i++) {
      out[i] = clocks[i].text();
    }
    out.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return out;
  }

  private static canonicalGates(gates: BlifGate[]): string[] {
    const out: string[] = new Array<string>(gates.length);
    for (let i: number = 0; i < gates.length; i++) {
      out[i] = gates[i].text();
    }
    out.sort((left: string, right: string): number =>
      BlifModel.compareStrings(left, right));
    return out;
  }

  private static canonicalFsmItems(items: BlifFsmItem[]): string[] {
    const out: string[] = new Array<string>(items.length);
    for (let i: number = 0; i < items.length; i++) {
      out[i] = items[i].text();
    }
    return out;
  }

  private static canonicalDirectives(directives: BlifDirective[]): string[] {
    const out: string[] = new Array<string>(directives.length);
    for (let i: number = 0; i < directives.length; i++) {
      out[i] = directives[i].text;
    }
    return out;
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
