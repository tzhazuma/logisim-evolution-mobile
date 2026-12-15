/**
 * Logisim Mobile - synthesize a combinational CircProject from boolean
 * expressions or a truth table (upstream BuildCircuitButton counterpart).
 *
 * Expressions use the same syntax produced by BooleanExpression: '¬' NOT,
 * '·' AND, '+' OR, parentheses, constants 0/1 and input variable names.
 * ASCII '!', '~', '&' and '|' are accepted as aliases as well.
 *
 * Each output expression becomes a gate tree of NOT/AND/OR gates (AND/OR
 * trees are flattened to one multi-input gate). Input Pins, output Pins,
 * gates and nets are wired with Logisim Tunnel components placed at the
 * exact port coordinates, so mapping through CircuitSimulationMapper /
 * ExpandedProjectMapper yields a logically equivalent circuit without
 * accidental wire junctions.
 *
 * Generation requires definite expressions; a table output containing X/E
 * has no derived expression and is reported through an Error instead of
 * silently choosing a value.
 */

import { CircProject } from './CircProject';
import type {
  CircCircuit,
  CircComponent,
  CircPoint
} from './CircProject';
import { writeCircProject } from './CircXmlWriter';
import {
  ColumnExpression,
  deriveBooleanExpressions
} from './BooleanExpression';
import { AnalysisTable } from './AnalysisTableIO';
import { MAX_TRUTH_TABLE_INPUTS, TruthTable } from './TruthTable';

export enum ExpressionNodeKind {
  CONSTANT = 0,
  VARIABLE = 1,
  NOT = 2,
  AND = 3,
  OR = 4
}

class ExprNode {
  readonly kind: ExpressionNodeKind;
  readonly value: boolean;
  readonly name: string;
  readonly children: ExprNode[];

  constructor(kind: ExpressionNodeKind, value: boolean, name: string,
    children: ExprNode[]) {
    this.kind = kind;
    this.value = value;
    this.name = name;
    this.children = children;
  }

  static constant(value: boolean): ExprNode {
    return new ExprNode(ExpressionNodeKind.CONSTANT, value, '', []);
  }

  static variable(name: string): ExprNode {
    return new ExprNode(ExpressionNodeKind.VARIABLE, false, name, []);
  }

  static not(child: ExprNode): ExprNode {
    return new ExprNode(ExpressionNodeKind.NOT, false, '', [child]);
  }

  static combine(kind: ExpressionNodeKind, children: ExprNode[]): ExprNode {
    const flat: ExprNode[] = [];
    for (let i: number = 0; i < children.length; i++) {
      const child: ExprNode = children[i];
      if (child.kind === kind) {
        for (let j: number = 0; j < child.children.length; j++) {
          flat.push(child.children[j]);
        }
      } else {
        flat.push(child);
      }
    }
    return new ExprNode(kind, false, '', flat);
  }
}

class ExpressionParser {
  private readonly text: string;
  private readonly inputNames: string[];
  private pos: number;

  constructor(text: string, inputNames: string[]) {
    this.text = text;
    this.inputNames = inputNames;
    this.pos = 0;
  }

  parse(): ExprNode {
    this.skipSpaces();
    if (this.pos >= this.text.length) {
      throw new Error('表达式为空');
    }
    const node: ExprNode = this.parseOr();
    this.skipSpaces();
    if (this.pos < this.text.length) {
      throw new Error('表达式在位置 ' + (this.pos + 1) + ' 处有多余字符 "' +
        this.text.substring(this.pos) + '"');
    }
    return node;
  }

  private parseOr(): ExprNode {
    const terms: ExprNode[] = [];
    terms.push(this.parseAnd());
    while (true) {
      this.skipSpaces();
      const ch: string = this.peek();
      if (ch === '+' || ch === '|') {
        this.pos++;
        terms.push(this.parseAnd());
      } else {
        break;
      }
    }
    return terms.length === 1 ? terms[0] : ExprNode.combine(ExpressionNodeKind.OR, terms);
  }

  private parseAnd(): ExprNode {
    const factors: ExprNode[] = [];
    factors.push(this.parseUnary());
    while (true) {
      this.skipSpaces();
      const ch: string = this.peek();
      if (ch === '·' || ch === '&') {
        this.pos++;
        factors.push(this.parseUnary());
      } else {
        break;
      }
    }
    return factors.length === 1 ? factors[0] :
      ExprNode.combine(ExpressionNodeKind.AND, factors);
  }

  private parseUnary(): ExprNode {
    this.skipSpaces();
    const ch: string = this.peek();
    if (ch === '¬' || ch === '~' || ch === '!') {
      this.pos++;
      return ExprNode.not(this.parseUnary());
    }
    return this.parsePrimary();
  }

  private parsePrimary(): ExprNode {
    this.skipSpaces();
    const ch: string = this.peek();
    if (ch.length === 0) {
      throw new Error('表达式意外结束');
    }
    if (ch === '(') {
      this.pos++;
      const node: ExprNode = this.parseOr();
      this.skipSpaces();
      if (this.peek() !== ')') {
        throw new Error('缺少右括号 ")"');
      }
      this.pos++;
      return node;
    }
    if (ch === ')' || ch === '+' || ch === '|' || ch === '·' || ch === '&') {
      throw new Error('表达式在位置 ' + (this.pos + 1) + ' 处缺少操作数');
    }
    const token: string = this.readIdentifier();
    if (token.length === 0) {
      throw new Error('表达式在位置 ' + (this.pos + 1) + ' 处无法识别 "' + ch + '"');
    }
    if (token === '0') {
      return ExprNode.constant(false);
    }
    if (token === '1') {
      return ExprNode.constant(true);
    }
    for (let i: number = 0; i < this.inputNames.length; i++) {
      if (this.inputNames[i] === token) {
        return ExprNode.variable(token);
      }
    }
    throw new Error('表达式引用了未知变量 "' + token + '"');
  }

  private readIdentifier(): string {
    let token: string = '';
    while (this.pos < this.text.length) {
      const ch: string = this.text.charAt(this.pos);
      if (/\s/.test(ch) || ch === '¬' || ch === '~' || ch === '!' ||
        ch === '·' || ch === '&' || ch === '+' || ch === '|' ||
        ch === '(' || ch === ')') {
        break;
      }
      token += ch;
      this.pos++;
    }
    return token;
  }

  private peek(): string {
    return this.pos < this.text.length ? this.text.charAt(this.pos) : '';
  }

  private skipSpaces(): void {
    while (this.pos < this.text.length && /\s/.test(this.text.charAt(this.pos))) {
      this.pos++;
    }
  }
}

/** One output label paired with its boolean expression string. */
export class OutputExpression {
  readonly label: string;
  readonly expression: string;

  constructor(label: string, expression: string) {
    this.label = label;
    this.expression = expression;
  }
}

/** Result of expression/table synthesis with a ready CircProject. */
export class GeneratedCircuitResult {
  readonly project: CircProject;
  readonly circuitName: string;
  readonly inputNames: string[];
  readonly outputNames: string[];
  readonly expressions: OutputExpression[];
  readonly gateCount: number;
  readonly componentCount: number;

  constructor(project: CircProject, circuitName: string, inputNames: string[],
    outputNames: string[], expressions: OutputExpression[], gateCount: number,
    componentCount: number) {
    this.project = project;
    this.circuitName = circuitName;
    this.inputNames = inputNames.slice();
    this.outputNames = outputNames.slice();
    this.expressions = expressions.slice();
    this.gateCount = gateCount;
    this.componentCount = componentCount;
  }

  /** Serializes the generated project as .circ XML text. */
  toCircXml(): string {
    return writeCircProject(this.project);
  }
}

function nodeHeight(node: ExprNode): number {
  if (node.kind === ExpressionNodeKind.CONSTANT ||
    node.kind === ExpressionNodeKind.VARIABLE) {
    return 0;
  }
  let best: number = 0;
  for (let i: number = 0; i < node.children.length; i++) {
    const h: number = nodeHeight(node.children[i]);
    if (h > best) {
      best = h;
    }
  }
  return best + 1;
}

/** Exact gate input offset copy for east-facing size-50 gates in the mapper. */
function gateInputOffset(inputs: number, index: number): CircPoint {
  const size: number = 50;
  let skipStart: number = -5;
  let skipDist: number = 10;
  let skipLowerEven: number = 10;
  if (inputs <= 3) {
    if (size < 40) {
      skipStart = -5;
      skipDist = 10;
      skipLowerEven = 10;
    } else if (size < 60 || inputs <= 2) {
      skipStart = -10;
      skipDist = 20;
      skipLowerEven = 20;
    } else {
      skipStart = -15;
      skipDist = 30;
      skipLowerEven = 30;
    }
  } else if (inputs === 4 && size >= 60) {
    skipStart = -5;
    skipDist = 20;
    skipLowerEven = 0;
  }
  let dy: number = 0;
  if ((inputs & 1) === 1) {
    dy = skipStart * (inputs - 1) + skipDist * index;
  } else {
    dy = skipStart * inputs + skipDist * index;
    if (index >= Math.floor(inputs / 2)) {
      dy += skipLowerEven;
    }
    if (inputs === 4 && size >= 60) {
      dy -= 10;
    }
  }
  return { x: -size, y: dy };
}

function emptyAttributes(): Record<string, string> {
  const attrs: Record<string, string> = {};
  return attrs;
}

class CircuitSynthesizer {
  private readonly components: CircComponent[];
  private readonly inputNetByName: Map<string, string>;
  private readonly usedLabels: Set<string>;
  private readonly rowByHeight: Map<number, number>;
  private netCounter: number;
  private maxX: number;

  constructor(inputNames: string[], inputTunnels: string[]) {
    this.components = [];
    this.inputNetByName = new Map<string, string>();
    this.usedLabels = new Set<string>();
    this.rowByHeight = new Map<number, number>();
    this.netCounter = 0;
    this.maxX = 0;
    for (let i: number = 0; i < inputNames.length; i++) {
      this.inputNetByName.set(inputNames[i], inputTunnels[i]);
      this.usedLabels.add(inputTunnels[i]);
    }
  }

  addInputPin(name: string, netLabel: string, index: number): void {
    const loc: CircPoint = { x: 80, y: 120 + index * 110 };
    const attrs: Record<string, string> = emptyAttributes();
    attrs['label'] = name;
    attrs['width'] = '1';
    attrs['facing'] = 'east';
    this.addComponent('0', 'Pin', loc, attrs);
    this.addTunnel(loc, netLabel);
  }

  addOutputPin(name: string, netLabel: string, index: number, x: number): void {
    const loc: CircPoint = { x: x, y: 120 + index * 110 };
    const attrs: Record<string, string> = emptyAttributes();
    attrs['label'] = name;
    attrs['width'] = '1';
    attrs['facing'] = 'west';
    attrs['output'] = 'true';
    this.addComponent('0', 'Pin', loc, attrs);
    this.addTunnel(loc, netLabel);
  }

  buildExpression(node: ExprNode): string {
    if (node.kind === ExpressionNodeKind.VARIABLE) {
      const found: string | undefined = this.inputNetByName.get(node.name);
      if (found === undefined) {
        throw new Error('表达式引用了未知变量 "' + node.name + '"');
      }
      return found;
    }
    if (node.kind === ExpressionNodeKind.CONSTANT) {
      const loc: CircPoint = this.allocConstantLoc();
      const attrs: Record<string, string> = emptyAttributes();
      attrs['width'] = '1';
      this.addComponent('0', node.value ? 'Power' : 'Ground', loc, attrs);
      const net: string = this.newNet();
      this.addTunnel(loc, net);
      return net;
    }
    const height: number = nodeHeight(node);
    if (node.kind === ExpressionNodeKind.NOT) {
      const childNet: string = this.buildExpression(node.children[0]);
      const loc: CircPoint = this.allocGateLoc(height);
      const attrs: Record<string, string> = emptyAttributes();
      attrs['facing'] = 'east';
      attrs['width'] = '1';
      attrs['size'] = '30';
      this.addComponent('1', 'NOT Gate', loc, attrs);
      this.addTunnel({ x: loc.x - 30, y: loc.y }, childNet);
      const outNet: string = this.newNet();
      this.addTunnel(loc, outNet);
      return outNet;
    }
    const kind: ExpressionNodeKind = node.kind;
    const childNets: string[] = new Array<string>(node.children.length);
    for (let i: number = 0; i < node.children.length; i++) {
      childNets[i] = this.buildExpression(node.children[i]);
    }
    if (childNets.length === 1) {
      return childNets[0];
    }
    const gateName: string = kind === ExpressionNodeKind.AND ? 'AND Gate' : 'OR Gate';
    const loc: CircPoint = this.allocGateLoc(height);
    const attrs: Record<string, string> = emptyAttributes();
    attrs['facing'] = 'east';
    attrs['width'] = '1';
    attrs['size'] = '50';
    attrs['inputs'] = String(childNets.length);
    this.addComponent('1', gateName, loc, attrs);
    for (let i: number = 0; i < childNets.length; i++) {
      const off: CircPoint = gateInputOffset(childNets.length, i);
      this.addTunnel({ x: loc.x + off.x, y: loc.y + off.y }, childNets[i]);
    }
    const outNet: string = this.newNet();
    this.addTunnel(loc, outNet);
    return outNet;
  }

  /** Places output pins to the right of the deepest gate column. */
  outputColumnX(): number {
    return this.maxX + 220;
  }

  circuitComponents(): CircComponent[] {
    return this.components.slice();
  }

  private newNet(): string {
    let label: string = '__n' + this.netCounter;
    this.netCounter++;
    while (this.usedLabels.has(label)) {
      label = '__n' + this.netCounter;
      this.netCounter++;
    }
    this.usedLabels.add(label);
    return label;
  }

  private allocConstantLoc(): CircPoint {
    const count: number = this.rowByHeight.get(0) === undefined ?
      0 : (this.rowByHeight.get(0) as number);
    this.rowByHeight.set(0, count + 1);
    return { x: 190, y: 120 + count * 90 };
  }

  private allocGateLoc(height: number): CircPoint {
    const count: number = this.rowByHeight.get(height) === undefined ?
      0 : (this.rowByHeight.get(height) as number);
    this.rowByHeight.set(height, count + 1);
    const x: number = 340 + (height - 1) * 220;
    const y: number = 120 + count * 130;
    if (x > this.maxX) {
      this.maxX = x;
    }
    return { x: x, y: y };
  }

  private addComponent(lib: string, name: string, loc: CircPoint,
    attributes: Record<string, string>): void {
    const component: CircComponent = {
      lib: lib,
      name: name,
      loc: { x: loc.x, y: loc.y },
      attributes: attributes
    };
    this.components.push(component);
  }

  private addTunnel(loc: CircPoint, label: string): void {
    const attrs: Record<string, string> = emptyAttributes();
    attrs['label'] = label;
    attrs['width'] = '1';
    attrs['facing'] = 'west';
    this.addComponent('0', 'Tunnel', loc, attrs);
  }
}

function validateInputs(inputNames: string[], outputNames: string[],
  expressions: string[]): void {
  if (!Array.isArray(inputNames) || inputNames.length < 1 ||
    inputNames.length > MAX_TRUTH_TABLE_INPUTS) {
    throw new Error('生成电路需要 1..' + MAX_TRUTH_TABLE_INPUTS + ' 位输入');
  }
  if (!Array.isArray(outputNames) || outputNames.length < 1) {
    throw new Error('生成电路至少需要 1 个输出');
  }
  if (!Array.isArray(expressions) || expressions.length !== outputNames.length) {
    throw new Error('表达式数量必须与输出数量一致');
  }
  const used: Set<string> = new Set<string>();
  for (let i: number = 0; i < inputNames.length; i++) {
    const name: string = inputNames[i];
    if (typeof name !== 'string' || name.trim().length === 0) {
      throw new Error('第 ' + (i + 1) + ' 个输入名称为空');
    }
    if (used.has(name)) {
      throw new Error('引脚名称 "' + name + '" 重复');
    }
    used.add(name);
  }
  for (let j: number = 0; j < outputNames.length; j++) {
    const name: string = outputNames[j];
    if (typeof name !== 'string' || name.trim().length === 0) {
      throw new Error('第 ' + (j + 1) + ' 个输出名称为空');
    }
    if (used.has(name)) {
      throw new Error('引脚名称 "' + name + '" 重复');
    }
    used.add(name);
  }
}

/** Entry point for expression/truth-table circuit synthesis. */
export class ExpressionCircuitBuilder {
  /**
   * Synthesizes a new CircProject whose circuit name is circuitName.
   * Expressions pair with outputNames in order.
   */
  static build(inputNames: string[], outputNames: string[], expressions: string[],
    circuitName: string = 'generated'): GeneratedCircuitResult {
    validateInputs(inputNames, outputNames, expressions);
    const cleanName: string = circuitName.trim().length > 0 ?
      circuitName.trim() : 'generated';
    const inputTunnels: string[] = new Array<string>(inputNames.length);
    for (let i: number = 0; i < inputNames.length; i++) {
      inputTunnels[i] = '__in' + i;
    }
    const synth: CircuitSynthesizer = new CircuitSynthesizer(inputNames, inputTunnels);
    for (let i: number = 0; i < inputNames.length; i++) {
      synth.addInputPin(inputNames[i], inputTunnels[i], i);
    }

    const outputNets: string[] = new Array<string>(outputNames.length);
    let gateCount: number = 0;
    for (let j: number = 0; j < outputNames.length; j++) {
      const text: string = expressions[j];
      if (typeof text !== 'string' || text.trim().length === 0) {
        throw new Error('输出 "' + outputNames[j] + '" 的表达式为空');
      }
      let ast: ExprNode;
      try {
        const parser: ExpressionParser = new ExpressionParser(text, inputNames);
        ast = parser.parse();
      } catch (err) {
        const message: string = ExpressionCircuitBuilder.describe(err);
        throw new Error('输出 "' + outputNames[j] + '" 表达式解析失败：' + message);
      }
      outputNets[j] = synth.buildExpression(ast);
    }
    const outX: number = synth.outputColumnX();
    for (let j: number = 0; j < outputNames.length; j++) {
      synth.addOutputPin(outputNames[j], outputNets[j], j, outX);
    }

    const components: CircComponent[] = synth.circuitComponents();
    for (let i: number = 0; i < components.length; i++) {
      const name: string = components[i].name;
      if (name === 'NOT Gate' || name === 'AND Gate' || name === 'OR Gate') {
        gateCount++;
      }
    }

    const circuit: CircCircuit = {
      name: cleanName,
      attributes: emptyAttributes(),
      components: components,
      wires: []
    };
    const project: CircProject = new CircProject();
    project.source = '3.8.0';
    project.version = '1.0';
    project.mainName = cleanName;
    project.libraries = [
      { name: '0', desc: '#Wiring' },
      { name: '1', desc: '#Gates' }
    ];
    project.circuits = [circuit];

    const outputs: OutputExpression[] = new Array<OutputExpression>(outputNames.length);
    for (let j: number = 0; j < outputNames.length; j++) {
      outputs[j] = new OutputExpression(outputNames[j], expressions[j]);
    }
    return new GeneratedCircuitResult(project, cleanName, inputNames, outputNames,
      outputs, gateCount, components.length);
  }

  /** Derives one expression per output and synthesizes the circuit. */
  static fromTruthTable(table: TruthTable,
    circuitName: string = 'generated'): GeneratedCircuitResult {
    if (table === null || table === undefined) {
      throw new Error('TruthTable is missing');
    }
    return ExpressionCircuitBuilder.fromColumnExpressions(table.inputNames,
      deriveBooleanExpressions(table), circuitName);
  }

  /** Same as fromTruthTable for an imported AnalysisTable. */
  static fromAnalysisTable(table: AnalysisTable,
    circuitName: string = 'generated'): GeneratedCircuitResult {
    if (table === null || table === undefined) {
      throw new Error('AnalysisTable is missing');
    }
    return ExpressionCircuitBuilder.fromTruthTable(table.toTruthTable(), circuitName);
  }

  /** Builds from already derived ColumnExpression list. */
  static fromColumnExpressions(inputNames: string[],
    columns: ColumnExpression[],
    circuitName: string = 'generated'): GeneratedCircuitResult {
    if (!Array.isArray(columns) || columns.length === 0) {
      throw new Error('没有可综合的输出表达式');
    }
    const outputNames: string[] = new Array<string>(columns.length);
    const expressions: string[] = new Array<string>(columns.length);
    for (let i: number = 0; i < columns.length; i++) {
      const column: ColumnExpression = columns[i];
      if (!column.available) {
        throw new Error('输出 "' + column.label + '" 无法生成表达式：' +
          column.message);
      }
      outputNames[i] = column.label;
      expressions[i] = column.expression;
    }
    return ExpressionCircuitBuilder.build(inputNames, outputNames, expressions,
      circuitName);
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }
}
