/**
 * Logisim Mobile - Memory library component factories.
 *
 * Covers the eleven upstream std/memory components:
 * D/T/J-K/S-R Flip-Flop, Register, Counter, Shift Register,
 * Random Generator, RAM, ROM and Dual Port RAM.
 *
 * Semantics follow the upstream Logisim Evolution sources for trigger
 * edges/levels, asynchronous clear and preset precedence, enable rules,
 * counter max/on-goal behavior, multi-stage shift register ordering,
 * xoshiro256++ random state, and RAM/ROM/Dual Port RAM control ports.
 * State lives in each evaluator instance and survives evaluate() calls.
 * RAM/ROM/Dual Port RAM expose loadHex/clear/read/write through
 * MemoryDefinition.
 *
 * Port coordinates are the upstream factory offsets for evolution appearance
 * (the default); appearance="classic" selects classic offsets.
 * Unsupported configurations throw an explicit Error (bidir data buses on
 * RAM/Dual Port RAM, binary/ascii/v3 byte HEX files).
 */

import { ComponentNode, Evaluator, Port } from './ComponentNode';
import { DFlipFlop } from './DFlipFlop';
import { JKFlipFlop, SRFlipFlop, TFlipFlop } from './Sequential';
import { MAX_WIDTH, Sig, Value } from './Value';

/** One port description in a MemoryDefinition, in upstream port order. */
export class MemoryPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    upstreamIndex: number, nodeIndex: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.upstreamIndex = upstreamIndex;
    this.nodeIndex = nodeIndex;
  }
}

interface MemoryAccess {
  getAddrWidth(): number;
  getDataWidth(): number;
  loadHex(text: string): void;
  clear(): void;
  read(address: number): Value;
  write(address: number, value: Value): void;
}

/** A built memory component: node, port descriptions and memory helpers. */
export class MemoryDefinition {
  readonly componentName: string;
  readonly node: ComponentNode;
  readonly ports: MemoryPortDefinition[];
  readonly addrWidth: number;
  readonly dataWidth: number;
  private readonly memory: MemoryAccess | null;

  constructor(componentName: string, node: ComponentNode, ports: MemoryPortDefinition[],
    memory: MemoryAccess | null = null) {
    this.componentName = componentName;
    this.node = node;
    this.ports = ports.slice();
    this.memory = memory;
    this.addrWidth = memory !== null ? memory.getAddrWidth() : 0;
    this.dataWidth = memory !== null ? memory.getDataWidth() : 0;
  }

  supportsContents(): boolean {
    return this.memory !== null;
  }

  port(name: string): MemoryPortDefinition | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name) {
        return this.ports[i];
      }
    }
    return null;
  }

  loadHex(text: string): void {
    this.requireMemory('loadHex').loadHex(text);
  }

  clear(): void {
    this.requireMemory('clear').clear();
  }

  read(address: number): Value {
    return this.requireMemory('read').read(address);
  }

  write(address: number, value: Value): void {
    this.requireMemory('write').write(address, value);
  }

  private requireMemory(what: string): MemoryAccess {
    if (this.memory === null) {
      throw new Error('Component "' + this.componentName + '" does not support ' + what);
    }
    return this.memory;
  }
}

class PortCollector {
  readonly inputs: Port[] = [];
  readonly outputs: Port[] = [];
  readonly defs: MemoryPortDefinition[] = [];

  addInput(name: string, width: number, dx: number, dy: number,
    upstreamIndex: number): number {
    const nodeIndex: number = this.inputs.length;
    this.inputs.push(new Port(width));
    this.defs.push(new MemoryPortDefinition(name, 'input', width, dx, dy,
      upstreamIndex, nodeIndex));
    return nodeIndex;
  }

  addOutput(name: string, width: number, dx: number, dy: number,
    upstreamIndex: number): number {
    const nodeIndex: number = this.outputs.length;
    this.outputs.push(new Port(width));
    this.defs.push(new MemoryPortDefinition(name, 'output', width, dx, dy,
      upstreamIndex, nodeIndex));
    return nodeIndex;
  }

  build(componentName: string, id: string, evaluator: Evaluator,
    memory: MemoryAccess | null = null): MemoryDefinition {
    const sorted: MemoryPortDefinition[] = this.defs.slice();
    for (let i: number = 1; i < sorted.length; i++) {
      const item: MemoryPortDefinition = sorted[i];
      let j: number = i - 1;
      while (j >= 0 && sorted[j].upstreamIndex > item.upstreamIndex) {
        sorted[j + 1] = sorted[j];
        j -= 1;
      }
      sorted[j + 1] = item;
    }
    const node: ComponentNode = new ComponentNode(id, this.inputs, this.outputs, evaluator);
    return new MemoryDefinition(componentName, node, sorted, memory);
  }
}

/* ------------------------------------------------------------------ */
/* Attribute and bit helpers                                           */
/* ------------------------------------------------------------------ */

function getAttr(attributes: Record<string, string>, name: string): string | undefined {
  const direct: string | undefined = attributes[name];
  if (direct !== undefined) {
    return direct;
  }
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      const other: string | undefined = attributes[keys[i]];
      if (other !== undefined) {
        return other;
      }
    }
  }
  return undefined;
}

function parseBoolText(raw: string, name: string): boolean {
  const value: string = raw.trim().toLowerCase();
  if (value === 'true' || value === '1') {
    return true;
  }
  if (value === 'false' || value === '0') {
    return false;
  }
  throw new Error('Invalid boolean for ' + name + ': "' + raw + '"');
}

function readBoolAttr(attributes: Record<string, string>, name: string,
  defaultValue: boolean): boolean {
  const raw: string | undefined = getAttr(attributes, name);
  return raw === undefined ? defaultValue : parseBoolText(raw, name);
}

function parseIntText(raw: string, name: string): number {
  const text: string = raw.trim();
  if (!/^[+-]?\d+$/.test(text)) {
    throw new Error('Invalid integer for ' + name + ': "' + raw + '"');
  }
  const parsed: number = Number(text);
  if (!Number.isSafeInteger(parsed)) {
    throw new Error('Integer out of range for ' + name + ': "' + raw + '"');
  }
  return parsed;
}

function readIntAttr(attributes: Record<string, string>, name: string,
  defaultValue: number): number {
  const raw: string | undefined = getAttr(attributes, name);
  return raw === undefined ? defaultValue : parseIntText(raw, name);
}

function checkRange(value: number, minimum: number, maximum: number, name: string): number {
  if (!Number.isInteger(value) || value < minimum || value > maximum) {
    throw new Error(name + ' must be an integer in ' + minimum + '..' + maximum);
  }
  return value;
}

function readWidthAttr(attributes: Record<string, string>, name: string,
  defaultValue: number): number {
  const raw: string | undefined = getAttr(attributes, name);
  if (raw === undefined) {
    return defaultValue;
  }
  let text: string = raw.trim();
  if (text.startsWith('/')) {
    text = text.substring(1);
  }
  return checkRange(parseIntText(text, name), 1, MAX_WIDTH, name);
}

function normalizeTrigger(raw: string | undefined, allowLevel: boolean): string {
  if (raw === undefined) {
    return 'rising';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === '' || value === 'rising' || value === '0') {
    return 'rising';
  }
  if (value === 'falling' || value === '1') {
    return 'falling';
  }
  if (allowLevel && (value === 'high' || value === '2')) {
    return 'high';
  }
  if (allowLevel && (value === 'low' || value === '3')) {
    return 'low';
  }
  throw new Error('Unsupported trigger "' + raw + '"' +
    (allowLevel ? '' : ' (edge triggers only)'));
}

function isEvolutionAppearance(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'appearance');
  if (raw === undefined) {
    return true;
  }
  return raw.trim().toLowerCase() !== 'classic';
}

function startupUnknown(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'startupUnknown');
  if (raw !== undefined) {
    return parseBoolText(raw, 'startupUnknown');
  }
  const startRaw: string | undefined = getAttr(attributes, 'startUnknown');
  if (startRaw !== undefined) {
    return parseBoolText(startRaw, 'startUnknown');
  }
  const prefRaw: string | undefined = getAttr(attributes, 'MemStartUnknown');
  if (prefRaw !== undefined) {
    return parseBoolText(prefRaw, 'MemStartUnknown');
  }
  return false;
}

function memoryStartUnknown(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'memoryInitialUnknown');
  if (raw !== undefined) {
    return parseBoolText(raw, 'memoryInitialUnknown');
  }
  const memRaw: string | undefined = getAttr(attributes, 'memStartUnknown');
  if (memRaw !== undefined) {
    return parseBoolText(memRaw, 'memStartUnknown');
  }
  return false;
}

function zeroBits(width: number): number[] {
  const bits: number[] = new Array<number>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = 0;
  }
  return bits;
}

function oneBits(width: number): number[] {
  const bits: number[] = new Array<number>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = 1;
  }
  return bits;
}

function bitsToValue(bits: number[]): Value {
  const width: number = bits.length;
  if (width === 0) {
    return Value.NIL;
  }
  const sigs: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    sigs[i] = bits[i] === 1 ? Sig.ONE : Sig.ZERO;
  }
  return Value.create(sigs);
}

function zeroValue(width: number): Value {
  return bitsToValue(zeroBits(width));
}

function fullValueBits(value: Value, width: number): number[] {
  const bits: number[] = new Array<number>(width);
  for (let i: number = 0; i < width; i++) {
    const bit: Value = i < value.width() ? value.get(i) : Value.FALSE;
    bits[i] = bit.equals(Value.TRUE) ? 1 : 0;
  }
  return bits;
}

/** Mirrors upstream Value.toLongValue(): unknown/error reads as -1 (all ones). */
function numericBits(value: Value, width: number): number[] {
  if (!value.isFullyDefined()) {
    return oneBits(width);
  }
  return fullValueBits(value, width);
}

function compareBits(a: number[], b: number[]): number {
  const width: number = Math.max(a.length, b.length);
  for (let i: number = width - 1; i >= 0; i--) {
    const av: number = i < a.length ? a[i] : 0;
    const bv: number = i < b.length ? b[i] : 0;
    if (av !== bv) {
      return av < bv ? -1 : 1;
    }
  }
  return 0;
}

function bitsEqual(a: number[], b: number[]): boolean {
  return compareBits(a, b) === 0;
}

function bitAndBits(a: number[], b: number[], width: number): number[] {
  const out: number[] = new Array<number>(width);
  for (let i: number = 0; i < width; i++) {
    const av: number = i < a.length ? a[i] : 0;
    const bv: number = i < b.length ? b[i] : 0;
    out[i] = av === 1 && bv === 1 ? 1 : 0;
  }
  return out;
}

function incrementBits(bits: number[], up: boolean): number[] {
  const width: number = bits.length;
  const out: number[] = bits.slice();
  if (up) {
    let carry: number = 1;
    for (let i: number = 0; i < width; i++) {
      const sum: number = out[i] + carry;
      out[i] = sum === 2 ? 0 : sum;
      carry = sum >= 2 ? 1 : 0;
    }
  } else {
    let borrow: number = 1;
    for (let i: number = 0; i < width; i++) {
      const diff: number = out[i] - borrow;
      if (diff < 0) {
        out[i] = 1;
        borrow = 1;
      } else {
        out[i] = diff;
        borrow = 0;
      }
    }
  }
  return out;
}

/** Multiplies a bit vector by base and adds digit modulo 2^width. */
function bitMulAdd(bits: number[], base: number, digit: number): void {
  let carry: number = digit;
  for (let i: number = 0; i < bits.length; i++) {
    const cur: number = bits[i] * base + carry;
    bits[i] = cur & 1;
    carry = Math.floor(cur / 2);
  }
}

function digitValue(ch: string): number {
  const code: number = ch.charCodeAt(0);
  if (code >= 48 && code <= 57) {
    return code - 48;
  }
  if (code >= 97 && code <= 102) {
    return code - 97 + 10;
  }
  if (code >= 65 && code <= 70) {
    return code - 65 + 10;
  }
  return -1;
}

/** Parses an unsigned integer (0x/0b/octal/decimal) into width bits. */
function parseUnsignedBits(raw: string, width: number, name: string): number[] {
  let text: string = raw.trim().toLowerCase();
  if (text.startsWith('+')) {
    text = text.substring(1);
  }
  if (text.length === 0) {
    throw new Error('Missing integer for ' + name);
  }
  let base: number = 10;
  if (text.startsWith('0x')) {
    base = 16;
    text = text.substring(2);
  } else if (text.startsWith('0b')) {
    base = 2;
    text = text.substring(2);
  } else if (text.startsWith('0') && text.length > 1) {
    base = 8;
    text = text.substring(1);
  }
  if (text.length === 0) {
    return zeroBits(width);
  }
  const bits: number[] = zeroBits(width);
  for (let i: number = 0; i < text.length; i++) {
    const d: number = digitValue(text.charAt(i));
    if (d < 0 || d >= base) {
      throw new Error('Invalid digit in ' + name + ': "' + raw + '"');
    }
    bitMulAdd(bits, base, d);
  }
  return bits;
}

function parseHexBits(token: string, width: number, name: string): number[] {
  let text: string = token.trim();
  if (text.toLowerCase().startsWith('0x')) {
    text = text.substring(2);
  }
  if (text.length === 0) {
    throw new Error('Empty hex token for ' + name);
  }
  const bits: number[] = zeroBits(width);
  for (let i: number = 0; i < text.length; i++) {
    const d: number = digitValue(text.charAt(i));
    if (d < 0 || d > 15) {
      throw new Error('Invalid hex token for ' + name + ': "' + token + '"');
    }
    bitMulAdd(bits, 16, d);
  }
  return bits;
}

function isKnownBit(value: Value): boolean {
  return value.equals(Value.TRUE) || value.equals(Value.FALSE);
}

/** Upstream ClockState.updateClock() with rising/falling/high/low triggers. */
function clockTriggered(oldClock: Value, newClock: Value, trigger: string): boolean {
  if (trigger === 'falling') {
    return oldClock.equals(Value.TRUE) && newClock.equals(Value.FALSE);
  }
  if (trigger === 'high') {
    return newClock.equals(Value.TRUE);
  }
  if (trigger === 'low') {
    return newClock.equals(Value.FALSE);
  }
  return oldClock.equals(Value.FALSE) && newClock.equals(Value.TRUE);
}


/* ------------------------------------------------------------------ */
/* Flip-flops                                                          */
/* ------------------------------------------------------------------ */

class DFlipFlopEvaluator implements Evaluator {
  private readonly trigger: string;
  private state: DFlipFlop;

  constructor(trigger: string, start: Value) {
    this.trigger = trigger;
    this.state = new DFlipFlop(start, Value.FALSE);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const data: Value = inputs[0];
    const clk: Value = inputs[1];
    const reset: Value = inputs[2];
    const preset: Value = inputs[3];
    const prev: Value = this.state.getPreviousClock();
    const triggered: boolean = clockTriggered(prev, clk, this.trigger);
    let q: Value = this.state.getQ();
    if (reset.equals(Value.TRUE) || preset.equals(Value.TRUE)) {
      const base: DFlipFlop = new DFlipFlop(q, Value.FALSE);
      if (reset.equals(Value.TRUE)) {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.TRUE).getQ();
      } else {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.TRUE,
          Value.FALSE).getQ();
      }
    } else if (triggered) {
      const dataKnown: boolean = isKnownBit(data);
      const base: DFlipFlop = new DFlipFlop(q, Value.FALSE);
      q = base.update(Value.TRUE, dataKnown ? data : Value.FALSE,
        dataKnown ? Value.TRUE : Value.FALSE, Value.FALSE, Value.FALSE).getQ();
    }
    this.state = new DFlipFlop(q, clk);
    const out: Value[] = new Array<Value>(2);
    out[0] = q;
    out[1] = q.not();
    return out;
  }
}

class TFlipFlopEvaluator implements Evaluator {
  private readonly trigger: string;
  private state: TFlipFlop;

  constructor(trigger: string, start: Value) {
    this.trigger = trigger;
    this.state = new TFlipFlop(start, Value.FALSE);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const t: Value = inputs[0];
    const clk: Value = inputs[1];
    const reset: Value = inputs[2];
    const preset: Value = inputs[3];
    const prev: Value = this.state.getPreviousClock();
    const triggered: boolean = clockTriggered(prev, clk, this.trigger);
    let q: Value = this.state.getQ();
    if (reset.equals(Value.TRUE) || preset.equals(Value.TRUE)) {
      const base: TFlipFlop = new TFlipFlop(q, Value.FALSE);
      if (reset.equals(Value.TRUE)) {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.TRUE).getQ();
      } else {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.TRUE,
          Value.FALSE).getQ();
      }
    } else if (triggered) {
      const normalized: Value = q.equals(Value.UNKNOWN) ? Value.FALSE : q;
      const toggle: Value = t.equals(Value.TRUE) ? Value.TRUE : Value.FALSE;
      const base: TFlipFlop = new TFlipFlop(normalized, Value.FALSE);
      q = base.update(Value.TRUE, toggle, Value.TRUE, Value.FALSE,
        Value.FALSE).getQ();
    }
    this.state = new TFlipFlop(q, clk);
    const out: Value[] = new Array<Value>(2);
    out[0] = q;
    out[1] = q.not();
    return out;
  }
}

class JKFlipFlopEvaluator implements Evaluator {
  private readonly trigger: string;
  private state: JKFlipFlop;

  constructor(trigger: string, start: Value) {
    this.trigger = trigger;
    this.state = new JKFlipFlop(start, Value.FALSE);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const j: Value = inputs[0];
    const k: Value = inputs[1];
    const clk: Value = inputs[2];
    const reset: Value = inputs[3];
    const preset: Value = inputs[4];
    const prev: Value = this.state.getPreviousClock();
    const triggered: boolean = clockTriggered(prev, clk, this.trigger);
    let q: Value = this.state.getQ();
    if (reset.equals(Value.TRUE) || preset.equals(Value.TRUE)) {
      const base: JKFlipFlop = new JKFlipFlop(q, Value.FALSE);
      if (reset.equals(Value.TRUE)) {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.FALSE, Value.TRUE).getQ();
      } else {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.TRUE, Value.FALSE).getQ();
      }
    } else if (triggered && isKnownBit(j) && isKnownBit(k)) {
      const base: JKFlipFlop = new JKFlipFlop(q, Value.FALSE);
      const candidate: Value = base.update(Value.TRUE, j, k, Value.TRUE,
        Value.FALSE, Value.FALSE).getQ();
      if (isKnownBit(candidate)) {
        q = candidate;
      }
    }
    this.state = new JKFlipFlop(q, clk);
    const out: Value[] = new Array<Value>(2);
    out[0] = q;
    out[1] = q.not();
    return out;
  }
}

class SRFlipFlopEvaluator implements Evaluator {
  private readonly trigger: string;
  private state: SRFlipFlop;

  constructor(trigger: string, start: Value) {
    this.trigger = trigger;
    this.state = new SRFlipFlop(start, Value.FALSE);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const s: Value = inputs[0];
    const r: Value = inputs[1];
    const clk: Value = inputs[2];
    const reset: Value = inputs[3];
    const preset: Value = inputs[4];
    const prev: Value = this.state.getPreviousClock();
    const triggered: boolean = clockTriggered(prev, clk, this.trigger);
    let q: Value = this.state.getQ();
    if (reset.equals(Value.TRUE) || preset.equals(Value.TRUE)) {
      const base: SRFlipFlop = new SRFlipFlop(q, Value.FALSE);
      if (reset.equals(Value.TRUE)) {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.FALSE, Value.TRUE).getQ();
      } else {
        q = base.update(Value.FALSE, Value.FALSE, Value.FALSE, Value.FALSE,
          Value.TRUE, Value.FALSE).getQ();
      }
    } else if (triggered && isKnownBit(s) && isKnownBit(r)) {
      const base: SRFlipFlop = new SRFlipFlop(q, Value.FALSE);
      const candidate: Value = base.update(Value.TRUE, s, r, Value.TRUE,
        Value.FALSE, Value.FALSE).getQ();
      if (isKnownBit(candidate)) {
        q = candidate;
      }
    }
    this.state = new SRFlipFlop(q, clk);
    const out: Value[] = new Array<Value>(2);
    out[0] = q;
    out[1] = q.not();
    return out;
  }
}

function addFlipFlopPorts(ports: PortCollector, controls: string[],
  evolution: boolean): void {
  const numInputs: number = controls.length;
  if (!evolution) {
    if (numInputs === 1) {
      ports.addInput(controls[0], 1, -40, 20, 0);
      ports.addInput('CLK', 1, -40, 0, 1);
    } else {
      ports.addInput(controls[0], 1, -40, 0, 0);
      ports.addInput(controls[1], 1, -40, 20, 1);
      ports.addInput('CLK', 1, -40, 10, 2);
    }
    const baseOut: number = numInputs + 1;
    ports.addOutput('Q', 1, 0, 0, baseOut);
    ports.addOutput('Q_BAR', 1, 0, 20, baseOut + 1);
    ports.addInput('RESET', 1, -10, 30, baseOut + 2);
    ports.addInput('PRESET', 1, -30, 30, baseOut + 3);
  } else {
    if (numInputs === 1) {
      ports.addInput(controls[0], 1, -10, 10, 0);
      ports.addInput('CLK', 1, -10, 50, 1);
    } else {
      ports.addInput(controls[0], 1, -10, 10, 0);
      ports.addInput(controls[1], 1, -10, 30, 1);
      ports.addInput('CLK', 1, -10, 50, 2);
    }
    const baseOut: number = numInputs + 1;
    ports.addOutput('Q', 1, 50, 10, baseOut);
    ports.addOutput('Q_BAR', 1, 50, 50, baseOut + 1);
    ports.addInput('RESET', 1, 20, 60, baseOut + 2);
    ports.addInput('PRESET', 1, 20, 0, baseOut + 3);
  }
}

function createFlipFlop(componentName: string, id: string,
  attributes: Record<string, string>): MemoryDefinition {
  const evolution: boolean = isEvolutionAppearance(attributes);
  const trigger: string = normalizeTrigger(getAttr(attributes, 'trigger'),
    componentName === 'D Flip-Flop' || componentName === 'S-R Flip-Flop');
  const start: Value = startupUnknown(attributes) ? Value.UNKNOWN : Value.FALSE;
  const ports: PortCollector = new PortCollector();
  let evaluator: Evaluator;
  if (componentName === 'D Flip-Flop') {
    addFlipFlopPorts(ports, ['D'], evolution);
    evaluator = new DFlipFlopEvaluator(trigger, start);
  } else if (componentName === 'T Flip-Flop') {
    addFlipFlopPorts(ports, ['T'], evolution);
    evaluator = new TFlipFlopEvaluator(trigger, start);
  } else if (componentName === 'J-K Flip-Flop') {
    addFlipFlopPorts(ports, ['J', 'K'], evolution);
    evaluator = new JKFlipFlopEvaluator(trigger, start);
  } else {
    addFlipFlopPorts(ports, ['S', 'R'], evolution);
    evaluator = new SRFlipFlopEvaluator(trigger, start);
  }
  return ports.build(componentName, id, evaluator);
}

/* ------------------------------------------------------------------ */
/* Register                                                            */
/* ------------------------------------------------------------------ */

class RegisterEvaluator implements Evaluator {
  private readonly width: number;
  private readonly trigger: string;
  private value: Value;
  private previousClock: Value = Value.FALSE;

  constructor(width: number, trigger: string, startUnknown: boolean) {
    this.width = width;
    this.trigger = trigger;
    this.value = startUnknown ? Value.unknown(width) : zeroValue(width);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const data: Value = inputs[0];
    const clk: Value = inputs[1];
    const clr: Value = inputs[2];
    const en: Value = inputs[3];
    const triggered: boolean = clockTriggered(this.previousClock, clk, this.trigger);
    this.previousClock = clk;
    if (clr.equals(Value.TRUE)) {
      this.value = zeroValue(this.width);
    } else if (triggered && !en.equals(Value.FALSE)) {
      this.value = data;
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = this.value;
    return out;
  }
}

function addRegisterPorts(ports: PortCollector, width: number, evolution: boolean): void {
  if (!evolution) {
    ports.addOutput('OUT', width, 0, 0, 0);
    ports.addInput('IN', width, -30, 0, 1);
    ports.addInput('CLK', 1, -20, 20, 2);
    ports.addInput('CLR', 1, -10, 20, 3);
    ports.addInput('EN', 1, -30, 10, 4);
  } else {
    ports.addOutput('OUT', width, 60, 30, 0);
    ports.addInput('IN', width, 0, 30, 1);
    ports.addInput('CLK', 1, 0, 70, 2);
    ports.addInput('CLR', 1, 30, 90, 3);
    ports.addInput('EN', 1, 0, 50, 4);
  }
}

function createRegister(id: string, attributes: Record<string, string>): MemoryDefinition {
  const evolution: boolean = isEvolutionAppearance(attributes);
  const width: number = readWidthAttr(attributes, 'width', 8);
  const trigger: string = normalizeTrigger(getAttr(attributes, 'trigger'), true);
  const ports: PortCollector = new PortCollector();
  addRegisterPorts(ports, width, evolution);
  return ports.build('Register', id,
    new RegisterEvaluator(width, trigger, startupUnknown(attributes)));
}

/* ------------------------------------------------------------------ */
/* Counter                                                             */
/* ------------------------------------------------------------------ */

class CounterEvaluator implements Evaluator {
  private readonly width: number;
  private readonly maxBits: number[];
  private readonly onGoal: string;
  private readonly trigger: string;
  private value: Value;
  private previousClock: Value = Value.FALSE;

  constructor(width: number, maxBits: number[], onGoal: string, trigger: string,
    startUnknown: boolean) {
    this.width = width;
    this.maxBits = maxBits.slice();
    this.onGoal = onGoal;
    this.trigger = trigger;
    this.value = startUnknown ? Value.unknown(width) : zeroValue(width);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const data: Value = inputs[0];
    const clk: Value = inputs[1];
    const clr: Value = inputs[2];
    const ld: Value = inputs[3];
    const ud: Value = inputs[4];
    const en: Value = inputs[5];
    const triggered: boolean = clockTriggered(this.previousClock, clk, this.trigger);
    this.previousClock = clk;

    let newValue: Value;
    let carry: boolean;
    if (clr.equals(Value.TRUE)) {
      newValue = zeroValue(this.width);
      carry = false;
    } else {
      const ldFlag: boolean = ld.equals(Value.TRUE);
      const enFlag: boolean = !en.equals(Value.FALSE);
      const up: boolean = !ud.equals(Value.FALSE);
      const loadBits: number[] = numericBits(data, this.width);
      const oldValue: Value = this.value;
      const zero: number[] = zeroBits(this.width);
      const goal: number[] = up ? this.maxBits : zero;
      let newBits: number[] = zeroBits(this.width);
      let known: boolean = true;
      const untriggeredUnknown: boolean = !triggered && !oldValue.isFullyDefined();
      if (!triggered) {
        newBits = numericBits(oldValue, this.width);
      } else if (ldFlag) {
        newBits = loadBits.slice();
        if (compareBits(newBits, this.maxBits) > 0) {
          newBits = bitAndBits(newBits, this.maxBits, this.width);
        }
      } else if (!oldValue.isFullyDefined()) {
        known = false;
      } else if (enFlag) {
        const oldBits: number[] = fullValueBits(oldValue, this.width);
        if (bitsEqual(oldBits, goal)) {
          if (this.onGoal === 'stay') {
            newBits = oldBits.slice();
          } else if (this.onGoal === 'continue') {
            newBits = incrementBits(oldBits, up);
          } else if (this.onGoal === 'load') {
            newBits = loadBits.slice();
            if (compareBits(newBits, this.maxBits) > 0) {
              newBits = bitAndBits(newBits, this.maxBits, this.width);
            }
          } else {
            newBits = up ? zeroBits(this.width) : this.maxBits.slice();
          }
        } else {
          newBits = incrementBits(oldBits, up);
        }
      } else {
        newBits = fullValueBits(oldValue, this.width);
      }
      if (known) {
        newValue = bitsToValue(newBits);
        carry = bitsEqual(newBits, up ? this.maxBits : zero);
        if (untriggeredUnknown) {
          carry = this.width === 64 && up && bitsEqual(this.maxBits, oneBits(64));
        }
      } else {
        newValue = Value.error(this.width);
        carry = false;
      }
    }
    this.value = newValue;
    const out: Value[] = new Array<Value>(2);
    out[0] = newValue;
    out[1] = carry ? Value.TRUE : Value.FALSE;
    return out;
  }
}

function counterSymbolWidth(width: number): number {
  const diff: number = width - 8;
  const q: number = diff >= 0 ? Math.floor(diff / 5) : Math.ceil(diff / 5);
  return 150 + q * 10;
}

function addCounterPorts(ports: PortCollector, width: number, evolution: boolean): void {
  if (!evolution) {
    ports.addOutput('OUT', width, 0, 0, 0);
    ports.addInput('IN', width, -30, 0, 1);
    ports.addInput('CLK', 1, -20, 20, 2);
    ports.addInput('CLR', 1, -10, 20, 3);
    ports.addInput('LD', 1, -30, -10, 4);
    ports.addInput('UD', 1, -20, -20, 5);
    ports.addInput('EN', 1, -30, 10, 6);
    ports.addOutput('CARRY', 1, 0, 10, 7);
  } else {
    const sym: number = counterSymbolWidth(width);
    const y: number = width === 1 ? 120 : 110;
    ports.addOutput('OUT', width, sym + 40, y, 0);
    ports.addInput('IN', width, 0, y, 1);
    ports.addInput('CLK', 1, 0, 80, 2);
    ports.addInput('CLR', 1, 0, 20, 3);
    ports.addInput('LD', 1, 0, 30, 4);
    ports.addInput('UD', 1, 0, 50, 5);
    ports.addInput('EN', 1, 0, 70, 6);
    ports.addOutput('CARRY', 1, sym + 40, 50, 7);
  }
}

function createCounter(id: string, attributes: Record<string, string>): MemoryDefinition {
  const evolution: boolean = isEvolutionAppearance(attributes);
  const width: number = readWidthAttr(attributes, 'width', 8);
  const trigger: string = normalizeTrigger(getAttr(attributes, 'trigger'), false);
  const maxRaw: string | undefined = getAttr(attributes, 'max');
  let maxBits: number[] = maxRaw === undefined ?
    oneBits(width) : parseUnsignedBits(maxRaw, width, 'max');
  const widthMask: number[] = oneBits(width);
  maxBits = bitAndBits(maxBits, widthMask, width);
  const goalRaw: string | undefined = getAttr(attributes, 'ongoal');
  let onGoal: string = 'wrap';
  if (goalRaw !== undefined) {
    onGoal = goalRaw.trim().toLowerCase();
    if (onGoal !== 'wrap' && onGoal !== 'stay' && onGoal !== 'continue' &&
      onGoal !== 'load') {
      throw new Error('Invalid counter ongoal "' + goalRaw + '"');
    }
  }
  const ports: PortCollector = new PortCollector();
  addCounterPorts(ports, width, evolution);
  return ports.build('Counter', id,
    new CounterEvaluator(width, maxBits, onGoal, trigger, startupUnknown(attributes)));
}

/* ------------------------------------------------------------------ */
/* Shift Register                                                      */
/* ------------------------------------------------------------------ */

class ShiftRegisterEvaluator implements Evaluator {
  private readonly width: number;
  private readonly length: number;
  private readonly parallel: boolean;
  private readonly evolution: boolean;
  private readonly trigger: string;
  private stages: Value[];
  private pos: number = 0;
  private previousClock: Value = Value.FALSE;

  constructor(width: number, length: number, parallel: boolean, evolution: boolean,
    trigger: string, startUnknown: boolean) {
    this.width = width;
    this.length = length;
    this.parallel = parallel;
    this.evolution = evolution;
    this.trigger = trigger;
    const initial: Value = startUnknown ? Value.unknown(width) : zeroValue(width);
    this.stages = new Array<Value>(length);
    for (let i: number = 0; i < length; i++) {
      this.stages[i] = initial;
    }
  }

  private get(index: number): Value {
    let i: number = this.pos + index;
    if (i >= this.length) {
      i -= this.length;
    }
    return this.stages[i];
  }

  private push(value: Value): void {
    this.stages[this.pos] = value;
    this.pos = this.pos >= this.length - 1 ? 0 : this.pos + 1;
  }

  private clearStages(): void {
    const zero: Value = zeroValue(this.width);
    for (let i: number = 0; i < this.length; i++) {
      this.stages[i] = zero;
    }
    this.pos = 0;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const dataIn: Value = inputs[0];
    const shift: Value = inputs[1];
    const clk: Value = inputs[2];
    const clr: Value = inputs[3];
    const triggered: boolean = clockTriggered(this.previousClock, clk, this.trigger);
    this.previousClock = clk;
    if (clr.equals(Value.TRUE)) {
      this.clearStages();
    } else if (triggered) {
      const loadIndex: number = 4;
      const load: Value = this.parallel ? inputs[loadIndex] : Value.FALSE;
      if (this.parallel && load.equals(Value.TRUE)) {
        this.clearStages();
        const baseInput: number = 5;
        for (let i: number = this.length - 1; i >= 0; i--) {
          this.push(inputs[baseInput + i]);
        }
      } else if (!shift.equals(Value.FALSE)) {
        this.push(dataIn);
      }
    }
    const stageCount: number = this.parallel ?
      (this.evolution ? this.length - 1 : this.length) : 0;
    const out: Value[] = new Array<Value>(1 + stageCount);
    out[0] = this.get(0);
    for (let i: number = 0; i < stageCount; i++) {
      out[i + 1] = this.get(this.length - 1 - i);
    }
    return out;
  }
}

function addShiftRegisterPorts(ports: PortCollector, width: number, length: number,
  parallel: boolean, evolution: boolean): void {
  if (!evolution) {
    const boundsWidth: number = parallel ? 20 + 10 * length : 30;
    ports.addInput('IN', width, 0, 0, 0);
    ports.addInput('SH', 1, 0, -10, 1);
    ports.addInput('CLK', 1, 0, 10, 2);
    ports.addInput('CLR', 1, 10, 20, 3);
    ports.addOutput('OUT', width, boundsWidth, 0, 4);
    if (parallel) {
      ports.addInput('LD', 1, 10, -20, 5);
      for (let i: number = 0; i < length; i++) {
        ports.addInput('STAGE_IN_' + i, width, 20 + 10 * i, -20, 6 + 2 * i);
        ports.addOutput('STAGE_OUT_' + i, width, 20 + 10 * i, 20, 7 + 2 * i);
      }
    }
  } else {
    const symbolWidth: number = 100;
    ports.addInput('IN', width, 0, 80, 0);
    ports.addInput('SH', 1, 0, 40, 1);
    ports.addInput('CLK', 1, 0, 50, 2);
    ports.addInput('CLR', 1, 0, 20, 3);
    ports.addOutput('OUT', width, symbolWidth + 20, 70 + length * 20, 4);
    if (parallel) {
      ports.addInput('LD', 1, 0, 30, 5);
      for (let i: number = 0; i < length; i++) {
        ports.addInput('STAGE_IN_' + i, width, 0, 90 + i * 20, 6 + 2 * i);
        if (i < length - 1) {
          ports.addOutput('STAGE_OUT_' + i, width, symbolWidth + 20, 90 + i * 20,
            7 + 2 * i);
        }
      }
    }
  }
}

function createShiftRegister(id: string, attributes: Record<string, string>): MemoryDefinition {
  const evolution: boolean = isEvolutionAppearance(attributes);
  const width: number = readWidthAttr(attributes, 'width', 1);
  const length: number = checkRange(readIntAttr(attributes, 'length', 8), 1, 64, 'length');
  const parallel: boolean = readBoolAttr(attributes, 'parallel', true);
  const trigger: string = normalizeTrigger(getAttr(attributes, 'trigger'), false);
  const ports: PortCollector = new PortCollector();
  addShiftRegisterPorts(ports, width, length, parallel, evolution);
  return ports.build('Shift Register', id,
    new ShiftRegisterEvaluator(width, length, parallel, evolution, trigger,
      startupUnknown(attributes)));
}

/* ------------------------------------------------------------------ */
/* Random Generator                                                    */
/* ------------------------------------------------------------------ */

class U64 {
  readonly hi: number;
  readonly lo: number;

  constructor(hi: number, lo: number) {
    this.hi = hi >>> 0;
    this.lo = lo >>> 0;
  }
}

const U64_ZERO: U64 = new U64(0, 0);
const U64_GAMMA: U64 = new U64(0x9E3779B9, 0x7F4A7C15);
const U64_MUL1: U64 = new U64(0xBF58476D, 0x1CE4E5B9);
const U64_MUL2: U64 = new U64(0x94D049BB, 0x133111EB);

function u64Add(a: U64, b: U64): U64 {
  const loSum: number = a.lo + b.lo;
  const lo: number = (loSum % 4294967296) >>> 0;
  const carry: number = loSum >= 4294967296 ? 1 : 0;
  const hiSum: number = a.hi + b.hi + carry;
  const hi: number = (hiSum % 4294967296) >>> 0;
  return new U64(hi, lo);
}

function u64Xor(a: U64, b: U64): U64 {
  return new U64((a.hi ^ b.hi) >>> 0, (a.lo ^ b.lo) >>> 0);
}

function u64Shr(a: U64, amount: number): U64 {
  if (amount <= 0) {
    return new U64(a.hi, a.lo);
  }
  if (amount >= 64) {
    return U64_ZERO;
  }
  if (amount < 32) {
    const hi: number = (a.hi >>> amount) >>> 0;
    const lo: number = ((a.lo >>> amount) | (a.hi << (32 - amount))) >>> 0;
    return new U64(hi, lo);
  }
  return new U64(0, (a.hi >>> (amount - 32)) >>> 0);
}

function u64Shl(a: U64, amount: number): U64 {
  if (amount <= 0) {
    return new U64(a.hi, a.lo);
  }
  if (amount >= 64) {
    return U64_ZERO;
  }
  if (amount < 32) {
    const hi: number = ((a.hi << amount) | (a.lo >>> (32 - amount))) >>> 0;
    const lo: number = (a.lo << amount) >>> 0;
    return new U64(hi, lo);
  }
  return new U64((a.lo << (amount - 32)) >>> 0, 0);
}

function u64Rotl(a: U64, amount: number): U64 {
  let n: number = amount % 64;
  if (n < 0) {
    n += 64;
  }
  if (n === 0) {
    return new U64(a.hi, a.lo);
  }
  return u64Xor(u64Shl(a, n), u64Shr(a, 64 - n));
}

function u64Mul(a: U64, b: U64): U64 {
  const a0: number = a.lo & 0xFFFF;
  const a1: number = (a.lo >>> 16) & 0xFFFF;
  const a2: number = a.hi & 0xFFFF;
  const a3: number = (a.hi >>> 16) & 0xFFFF;
  const b0: number = b.lo & 0xFFFF;
  const b1: number = (b.lo >>> 16) & 0xFFFF;
  const b2: number = b.hi & 0xFFFF;
  const b3: number = (b.hi >>> 16) & 0xFFFF;

  let t: number = a0 * b0;
  const w0: number = t % 65536;
  let carry: number = Math.floor(t / 65536);

  t = a0 * b1 + a1 * b0 + carry;
  const w1: number = t % 65536;
  carry = Math.floor(t / 65536);

  t = a0 * b2 + a1 * b1 + a2 * b0 + carry;
  const w2: number = t % 65536;
  carry = Math.floor(t / 65536);

  t = a0 * b3 + a1 * b2 + a2 * b1 + a3 * b0 + carry;
  const w3: number = t % 65536;

  const lo: number = ((w1 << 16) | w0) >>> 0;
  const hi: number = ((w3 << 16) | w2) >>> 0;
  return new U64(hi, lo);
}

class Xoshiro256PlusPlus {
  private readonly state: U64[];

  constructor(seed: U64) {
    const result: U64[] = new Array<U64>(4);
    let splitMixState: U64 = new U64(seed.hi, seed.lo);
    for (let i: number = 0; i < 4; i++) {
      splitMixState = u64Add(splitMixState, U64_GAMMA);
      let value: U64 = new U64(splitMixState.hi, splitMixState.lo);
      value = u64Mul(u64Xor(value, u64Shr(value, 30)), U64_MUL1);
      value = u64Mul(u64Xor(value, u64Shr(value, 27)), U64_MUL2);
      result[i] = u64Xor(value, u64Shr(value, 31));
    }
    this.state = result;
  }

  currentValue(): U64 {
    const sum: U64 = u64Add(this.state[0], this.state[3]);
    return u64Add(u64Rotl(sum, 23), this.state[0]);
  }

  step(): void {
    const shiftedState1: U64 = u64Shl(this.state[1], 17);
    this.state[2] = u64Xor(this.state[2], this.state[0]);
    this.state[3] = u64Xor(this.state[3], this.state[1]);
    this.state[1] = u64Xor(this.state[1], this.state[2]);
    this.state[0] = u64Xor(this.state[0], this.state[3]);
    this.state[2] = u64Xor(this.state[2], shiftedState1);
    this.state[3] = u64Rotl(this.state[3], 45);
  }
}

class RandomEvaluator implements Evaluator {
  private readonly width: number;
  private readonly trigger: string;
  private readonly seedValue: number;
  private resetSeed: U64 = U64_ZERO;
  private generator: Xoshiro256PlusPlus;
  private value: U64 = U64_ZERO;
  private previousClock: Value = Value.FALSE;
  private oldReset: Value = Value.UNKNOWN;

  constructor(width: number, trigger: string, seedValue: number) {
    this.width = width;
    this.trigger = trigger;
    this.seedValue = seedValue;
    this.resetSeed = this.getRandomSeed();
    this.generator = new Xoshiro256PlusPlus(this.resetSeed);
    this.value = this.generator.currentValue();
  }

  private getRandomSeed(): U64 {
    const unsignedSeed: number = this.seedValue >>> 0;
    let ret: U64 = new U64(0, unsignedSeed);
    if (unsignedSeed === 0) {
      const now: number = Date.now();
      const hi: number = Math.floor(now / 4294967296) >>> 0;
      const lo: number = (now - hi * 4294967296) >>> 0;
      ret = new U64(hi, lo);
      if (ret.hi === this.resetSeed.hi && ret.lo === this.resetSeed.lo) {
        ret = u64Add(ret, U64_GAMMA);
      }
    }
    return ret;
  }

  private reset(): void {
    this.generator = new Xoshiro256PlusPlus(this.resetSeed);
    this.value = this.generator.currentValue();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clk: Value = inputs[0];
    const next: Value = inputs[1];
    const rst: Value = inputs[2];
    const triggered: boolean = clockTriggered(this.previousClock, clk, this.trigger);
    this.previousClock = clk;
    if (this.oldReset.equals(Value.FALSE) && rst.equals(Value.TRUE)) {
      this.resetSeed = this.getRandomSeed();
    }
    this.oldReset = rst;
    if (rst.equals(Value.TRUE)) {
      this.reset();
    } else if (triggered && !next.equals(Value.FALSE)) {
      this.generator.step();
      this.value = this.generator.currentValue();
    }
    const bits: number[] = new Array<number>(this.width);
    for (let i: number = 0; i < this.width; i++) {
      if (i < 32) {
        bits[i] = (this.value.lo >>> i) & 1;
      } else {
        bits[i] = (this.value.hi >>> (i - 32)) & 1;
      }
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = bitsToValue(bits);
    return out;
  }
}

function createRandom(id: string, attributes: Record<string, string>): MemoryDefinition {
  const evolution: boolean = isEvolutionAppearance(attributes);
  const width: number = readWidthAttr(attributes, 'width', 8);
  const trigger: string = normalizeTrigger(getAttr(attributes, 'trigger'), false);
  const seed: number = readIntAttr(attributes, 'seed', 0);
  const ports: PortCollector = new PortCollector();
  if (!evolution) {
    ports.addOutput('OUT', width, 40, 20, 0);
    ports.addInput('CLK', 1, 10, 40, 1);
    ports.addInput('NEXT', 1, 0, 30, 2);
    ports.addInput('RST', 1, 30, 40, 3);
  } else {
    ports.addOutput('OUT', width, 80, 80, 0);
    ports.addInput('CLK', 1, 0, 50, 1);
    ports.addInput('NEXT', 1, 0, 40, 2);
    ports.addInput('RST', 1, 0, 30, 3);
  }
  return ports.build('Random Generator', id,
    new RandomEvaluator(width, trigger, seed));
}

/* ------------------------------------------------------------------ */
/* Memory storage and HEX loading                                      */
/* ------------------------------------------------------------------ */

class MemoryStore {
  readonly addrWidth: number;
  readonly dataWidth: number;
  readonly depth: number;
  private readonly cells: Map<number, Value> = new Map<number, Value>();
  private readonly zero: Value;
  private readonly unknownValue: Value;
  private unknownDefault: boolean;

  constructor(addrWidth: number, dataWidth: number,
    initialUnknown: boolean = false) {
    this.addrWidth = addrWidth;
    this.dataWidth = dataWidth;
    this.depth = 2 ** addrWidth;
    this.zero = zeroValue(dataWidth);
    this.unknownValue = Value.unknown(dataWidth);
    this.unknownDefault = initialUnknown;
  }

  get(addr: number): Value {
    if (!Number.isInteger(addr) || addr < 0 || addr >= this.depth) {
      return this.zero;
    }
    const stored: Value | undefined = this.cells.get(addr);
    if (stored !== undefined) {
      return stored;
    }
    return this.unknownDefault ? this.unknownValue : this.zero;
  }

  setBits(addr: number, bits: number[]): void {
    if (!Number.isInteger(addr) || addr < 0 || addr >= this.depth) {
      return;
    }
    this.cells.set(addr, bitsToValue(bits));
  }

  setValue(addr: number, value: Value): void {
    if (!Number.isInteger(addr) || addr < 0 || addr >= this.depth) {
      return;
    }
    this.cells.set(addr, value);
  }

  replaceAll(cells: Map<number, Value>): void {
    this.cells.clear();
    cells.forEach((value: Value, addr: number) => {
      this.cells.set(addr, value);
    });
  }

  clear(): void {
    this.cells.clear();
    this.unknownDefault = false;
  }

  read(address: number): Value {
    if (!Number.isInteger(address) || address < 0 || address >= this.depth) {
      return this.zero;
    }
    return this.get(address);
  }

  write(address: number, value: Value): void {
    if (!Number.isInteger(address) || address < 0 || address >= this.depth) {
      return;
    }
    const bits: number[] = numericBits(value, this.dataWidth);
    this.cells.set(address, bitsToValue(bits));
  }

  loadHex(text: string): void {
    const loaded: Map<number, Value> = parseHexCells(text, this.dataWidth, this.depth);
    this.replaceAll(loaded);
    this.unknownDefault = false;
  }
}

function stripComment(line: string): string {
  const hash: number = line.indexOf('#');
  return hash >= 0 ? line.substring(0, hash) : line;
}

function parseHexAddress(token: string, name: string): number {
  let text: string = token.trim();
  if (text.startsWith('0x') || text.startsWith('0X')) {
    text = text.substring(2);
  }
  text = text.replace(/:$/, '');
  if (text.length === 0) {
    throw new Error('Empty address in ' + name);
  }
  let value: number = 0;
  for (let i: number = 0; i < text.length; i++) {
    const d: number = digitValue(text.charAt(i));
    if (d < 0 || d > 15) {
      throw new Error('Invalid address "' + token + '" in ' + name);
    }
    value = value * 16 + d;
    if (!Number.isSafeInteger(value)) {
      throw new Error('Address out of range in ' + name);
    }
  }
  return value;
}

function storeHexWord(cells: Map<number, Value>, addr: number, bits: number[],
  depth: number, name: string): void {
  if (addr < 0 || addr >= depth) {
    throw new Error('HEX address ' + addr + ' out of range in ' + name);
  }
  cells.set(addr, bitsToValue(bits));
}

function parseRawHexLines(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let addr: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const lower: string = text.toLowerCase();
    if (lower.startsWith('v2.0 raw') || lower.startsWith('v3.0 ')) {
      continue;
    }
    const tokens: string[] = text.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      const token: string = tokens[t];
      if (token.length === 0) {
        continue;
      }
      const star: number = token.indexOf('*');
      if (star > 0) {
        const countText: string = token.substring(0, star);
        const valueText: string = token.substring(star + 1);
        const count: number = parseIntText(countText, 'hex repeat count');
        if (count < 0) {
          throw new Error('Negative repeat count in HEX');
        }
        const bits: number[] = parseHexBits(valueText, dataWidth, 'hex word');
        for (let n: number = 0; n < count; n++) {
          storeHexWord(cells, addr, bits, depth, 'HEX');
          addr += 1;
        }
      } else {
        const bits: number[] = parseHexBits(token, dataWidth, 'hex word');
        storeHexWord(cells, addr, bits, depth, 'HEX');
        addr += 1;
      }
    }
  }
}

function parsePlainHexWords(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let addr: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const tokens: string[] = text.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      if (tokens[t].length === 0) {
        continue;
      }
      const bits: number[] = parseHexBits(tokens[t], dataWidth, 'hex word');
      storeHexWord(cells, addr, bits, depth, 'HEX');
      addr += 1;
    }
  }
}

function parseAddressedHexWords(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let current: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const colon: number = text.indexOf(':');
    let dataText: string = text;
    if (colon >= 0) {
      current = parseHexAddress(text.substring(0, colon), 'HEX');
      dataText = text.substring(colon + 1).trim();
    }
    if (dataText.length === 0) {
      continue;
    }
    const tokens: string[] = dataText.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      if (tokens[t].length === 0) {
        continue;
      }
      const bits: number[] = parseHexBits(tokens[t], dataWidth, 'hex word');
      storeHexWord(cells, current, bits, depth, 'HEX');
      current += 1;
    }
  }
}

function parseHexCells(text: string, dataWidth: number, depth: number): Map<number, Value> {
  if (typeof text !== 'string') {
    throw new Error('HEX contents must be a string');
  }
  const lines: string[] = text.split(/\r?\n/);
  const cells: Map<number, Value> = new Map<number, Value>();
  let header: number = -1;
  let headerText: string = '';
  for (let i: number = 0; i < lines.length; i++) {
    const trimmed: string = stripComment(lines[i]).trim();
    if (trimmed.length > 0) {
      header = i;
      headerText = trimmed.toLowerCase();
      break;
    }
  }
  if (header < 0) {
    return cells;
  }
  if (headerText.startsWith('addr/data:')) {
    parseRawHexLines(lines, header + 1, dataWidth, depth, cells);
    return cells;
  }
  if (headerText.startsWith('v2.0')) {
    const headerLine: string = stripComment(lines[header]);
    const lowerLine: string = headerLine.toLowerCase();
    const marker: number = lowerLine.indexOf('v2.0 raw');
    const rest: string = marker >= 0 ? headerLine.substring(marker + 8).trim() : '';
    if (rest.length > 0) {
      const adjusted: string[] = lines.slice();
      adjusted.splice(header + 1, 0, rest);
      parseRawHexLines(adjusted, header + 1, dataWidth, depth, cells);
    } else {
      parseRawHexLines(lines, header + 1, dataWidth, depth, cells);
    }
    return cells;
  }
  if (headerText.startsWith('v3.0')) {
    if (headerText.indexOf('hex words') >= 0) {
      let addressed: boolean = headerText.indexOf('addressed') >= 0;
      if (!addressed && headerText.indexOf('plain') < 0) {
        addressed = false;
        for (let i: number = header + 1; i < lines.length; i++) {
          const line: string = stripComment(lines[i]);
          if (line.indexOf(':') >= 0) {
            addressed = true;
            break;
          }
        }
      }
      if (addressed) {
        parseAddressedHexWords(lines, header + 1, dataWidth, depth, cells);
      } else {
        parsePlainHexWords(lines, header + 1, dataWidth, depth, cells);
      }
      return cells;
    }
    throw new Error('Unsupported HEX format: ' + headerText +
      ' (v3.0 hex words and v2.0 raw are supported)');
  }
  parseRawHexLines(lines, header, dataWidth, depth, cells);
  return cells;
}

/* ------------------------------------------------------------------ */
/* Shared memory configuration and port geometry                       */
/* ------------------------------------------------------------------ */

class MemoryLayout {
  addrWidth: number = 8;
  dataWidth: number = 8;
  classic: boolean = true;
  enablesByte: boolean = true;
  line: string = 'single';
  lineCount: number = 1;
  separated: boolean = true;
  controlled: boolean = false;
  trigger: string = 'rising';
  synchronous: boolean = true;
  asyncRead: boolean = false;
  readAfterWrite: boolean = true;
  clearPin: boolean = false;
  useBE: boolean = false;
  nrAddr: number = 1;
  nrDataOut: number = 1;
  nrDataIn: number = 1;
  nrOE: number = 1;
  nrWE: number = 1;
  nrClk: number = 1;
  nrLE: number = 0;
  nrBE: number = 0;
  nrClr: number = 0;
  controlHeight: number = 90;
  boundsWidth: number = 240;
  boundsHeight: number = 154;
  classicBOffset: number = 0;
}

function parseLineSize(attributes: Record<string, string>): string {
  const raw: string | undefined = getAttr(attributes, 'line');
  if (raw === undefined) {
    return 'single';
  }
  const value: string = raw.trim().toLowerCase();
  if (value !== 'single' && value !== 'dual' && value !== 'quad' && value !== 'octo') {
    throw new Error('Invalid memory line size "' + raw + '"');
  }
  return value;
}

function lineCountOf(line: string): number {
  if (line === 'dual') {
    return 2;
  }
  if (line === 'quad') {
    return 4;
  }
  if (line === 'octo') {
    return 8;
  }
  return 1;
}

function parseDataBus(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'databus');
  if (raw === undefined) {
    return false;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'bibus') {
    return false;
  }
  if (value === 'bibuscontrolled' || value === 'bibus_controlled') {
    return true;
  }
  if (value === 'bidir') {
    throw new Error('RAM data bus "bidir" is not supported; use "bibus" or "bibusControlled"');
  }
  throw new Error('Invalid RAM data bus "' + raw + '"');
}

function parseEnables(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'enables');
  if (raw === undefined) {
    return true;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'byte') {
    return true;
  }
  if (value === 'line') {
    return false;
  }
  throw new Error('Invalid memory enables mode "' + raw + '"');
}

function parseByteEnablesOption(attributes: Record<string, string>, dataWidth: number): boolean {
  const raw: string | undefined = getAttr(attributes, 'byteenables');
  if (raw === undefined) {
    return false;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'byteenables') {
    return dataWidth > 8;
  }
  if (value === 'nobyteenables') {
    return false;
  }
  throw new Error('Invalid byteenables option "' + raw + '"');
}

function parseReadBehavior(attributes: Record<string, string>): boolean {
  const raw: string | undefined = getAttr(attributes, 'readbehav');
  if (raw === undefined) {
    return true;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'raw') {
    return true;
  }
  if (value === 'war') {
    return false;
  }
  throw new Error('Invalid readbehav option "' + raw + '"');
}

function readAddrWidth(attributes: Record<string, string>): number {
  return checkRange(readWidthAttr(attributes, 'addrWidth', 8), 2, 24, 'addrWidth');
}

function buildRamLayout(attributes: Record<string, string>): MemoryLayout {
  const layout: MemoryLayout = new MemoryLayout();
  layout.addrWidth = readAddrWidth(attributes);
  layout.dataWidth = readWidthAttr(attributes, 'dataWidth', 8);
  layout.classic = !isEvolutionAppearance(attributes);
  layout.line = parseLineSize(attributes);
  layout.lineCount = lineCountOf(layout.line);
  layout.enablesByte = parseEnables(attributes);
  layout.controlled = parseDataBus(attributes);
  layout.separated = true;
  layout.trigger = normalizeTrigger(getAttr(attributes, 'trigger'), true);
  layout.synchronous = layout.trigger === 'rising' || layout.trigger === 'falling';
  layout.asyncRead = readBoolAttr(attributes, 'asyncread', false);
  layout.readAfterWrite = parseReadBehavior(attributes);
  layout.clearPin = readBoolAttr(attributes, 'clearpin', false);
  layout.useBE = layout.enablesByte &&
    parseByteEnablesOption(attributes, layout.dataWidth);
  const async: boolean = !layout.synchronous;
  layout.nrAddr = 1;
  layout.nrDataOut = layout.enablesByte ? 1 : layout.lineCount;
  layout.nrDataIn = layout.nrDataOut;
  layout.nrOE = layout.enablesByte ? 1 : 0;
  layout.nrWE = 1;
  layout.nrClk = (async && layout.enablesByte) ? 0 : 1;
  layout.nrLE = (!layout.enablesByte && layout.lineCount > 1) ? layout.lineCount : 0;
  layout.nrBE = (layout.useBE && !async) ? Math.ceil(layout.dataWidth / 8) : 0;
  layout.nrClr = layout.clearPin ? 1 : 0;
  if (!layout.enablesByte) {
    let height: number = 60;
    if (!layout.classic) {
      height += 30;
    }
    height += layout.nrLE * 10;
    layout.controlHeight = height;
  } else {
    let height: number = 60 + 20;
    if (!async) {
      height += 10;
    }
    height += layout.nrBE * 10;
    layout.controlHeight = height;
  }
  if (layout.classic) {
    layout.boundsWidth = 240;
    layout.boundsHeight = layout.controlHeight +
      Math.max(64, (layout.nrLE + 1) * 10);
  } else {
    layout.boundsWidth = 240;
    const dataHeight: number = layout.dataWidth * 20;
    layout.boundsHeight = layout.controlHeight +
      Math.max(dataHeight > 160 ? 160 : dataHeight, (layout.nrLE + 1) * 10);
  }
  return layout;
}

class RamPortIndices {
  readonly addr: number[] = [];
  readonly dataOut: number[] = [];
  readonly dataIn: number[] = [];
  readonly oe: number[] = [];
  readonly we: number[] = [];
  readonly clk: number[] = [];
  readonly le: number[] = [];
  readonly be: number[] = [];
  clr: number = -1;
}

function addRamPorts(ports: PortCollector, layout: MemoryLayout): RamPortIndices {
  const indices: RamPortIndices = new RamPortIndices();
  const total: number = layout.nrAddr + layout.nrDataOut + layout.nrDataIn +
    layout.nrOE + layout.nrWE + layout.nrClk + layout.nrLE + layout.nrBE + layout.nrClr;
  for (let upstream: number = 0; upstream < total; upstream++) {
    if (upstream < layout.nrAddr) {
      const idx: number = ports.addInput(layout.nrAddr === 1 ? 'A' : 'A' + upstream,
        layout.addrWidth, 0, 10, upstream);
      indices.addr.push(idx);
      continue;
    }
    let local: number = upstream - layout.nrAddr;
    if (local < layout.nrDataOut) {
      const name: string = layout.nrDataOut === 1 ? 'D_OUT' : 'D_OUT' + local;
      const y: number = layout.controlHeight +
        (!layout.classic && layout.dataWidth === 1 ? 10 : 0) + local * 10;
      const idx: number = ports.addOutput(name, layout.dataWidth, layout.boundsWidth,
        y, upstream);
      indices.dataOut.push(idx);
      continue;
    }
    local -= layout.nrDataOut;
    if (local < layout.nrDataIn) {
      const name: string = layout.nrDataIn === 1 ? 'D_IN' : 'D_IN' + local;
      const y: number = layout.controlHeight +
        (!layout.classic && layout.dataWidth === 1 ? 10 : 0) + local * 10;
      const idx: number = ports.addInput(name, layout.dataWidth, 0, y, upstream);
      indices.dataIn.push(idx);
      continue;
    }
    local -= layout.nrDataIn;
    if (local < layout.nrOE) {
      let y: number = 60;
      if (!layout.enablesByte && layout.classic) {
        y = 20;
      }
      const idx: number = ports.addInput('OE', 1, 0, y, upstream);
      indices.oe.push(idx);
      continue;
    }
    local -= layout.nrOE;
    if (local < layout.nrWE) {
      let y: number = 50;
      if (!layout.enablesByte && layout.classic) {
        y = 30;
      }
      const idx: number = ports.addInput('WE', 1, 0, y, upstream);
      indices.we.push(idx);
      continue;
    }
    local -= layout.nrWE;
    if (local < layout.nrClk) {
      let y: number = 70;
      if (!layout.enablesByte && layout.classic) {
        y = 40;
      }
      y += layout.nrLE * 10;
      y += layout.nrBE * 10;
      const idx: number = ports.addInput('CLK', 1, 0, y, upstream);
      indices.clk.push(idx);
      continue;
    }
    local -= layout.nrClk;
    if (local < layout.nrLE) {
      let y: number = 70;
      if (!layout.enablesByte && layout.classic) {
        y = 40;
      }
      y += local * 10;
      const idx: number = ports.addInput('LE' + local, 1, 0, y, upstream);
      indices.le.push(idx);
      continue;
    }
    local -= layout.nrLE;
    if (local < layout.nrBE) {
      const y: number = 70 + (layout.nrBE - local - 1) * 10;
      const idx: number = ports.addInput('BE' + local, 1, 0, y, upstream);
      indices.be.push(idx);
      continue;
    }
    if (layout.nrClr > 0) {
      indices.clr = ports.addInput('CLR', 1, 40, 0, upstream);
    }
  }
  return indices;
}

function buildRomLayout(attributes: Record<string, string>): MemoryLayout {
  const layout: MemoryLayout = new MemoryLayout();
  layout.addrWidth = readAddrWidth(attributes);
  layout.dataWidth = readWidthAttr(attributes, 'dataWidth', 8);
  layout.classic = !isEvolutionAppearance(attributes);
  layout.line = parseLineSize(attributes);
  layout.lineCount = lineCountOf(layout.line);
  layout.enablesByte = false;
  layout.nrAddr = 1;
  layout.nrDataOut = layout.lineCount;
  layout.nrDataIn = 0;
  layout.nrOE = 0;
  layout.nrWE = 0;
  layout.nrClk = 0;
  layout.nrLE = 0;
  layout.nrBE = 0;
  layout.nrClr = 0;
  layout.controlHeight = 60;
  layout.boundsWidth = 240;
  if (layout.classic) {
    layout.boundsHeight = 140;
  } else {
    layout.boundsHeight = 60 + 20 * Math.min(8, layout.dataWidth);
  }
  return layout;
}

function addRomPorts(ports: PortCollector, layout: MemoryLayout): RamPortIndices {
  const indices: RamPortIndices = new RamPortIndices();
  indices.addr.push(ports.addInput('A', layout.addrWidth, 0, 10, 0));
  for (let i: number = 0; i < layout.nrDataOut; i++) {
    const name: string = layout.nrDataOut === 1 ? 'D_OUT' : 'D_OUT' + i;
    const y: number = layout.controlHeight +
      (!layout.classic && layout.dataWidth === 1 ? 10 : 0) + i * 10;
    indices.dataOut.push(ports.addOutput(name, layout.dataWidth, layout.boundsWidth,
      y, 1 + i));
  }
  return indices;
}

function buildDualLayout(attributes: Record<string, string>): MemoryLayout {
  const layout: MemoryLayout = new MemoryLayout();
  layout.addrWidth = readAddrWidth(attributes);
  layout.dataWidth = readWidthAttr(attributes, 'dataWidth', 8);
  layout.classic = !isEvolutionAppearance(attributes);
  layout.line = parseLineSize(attributes);
  layout.lineCount = lineCountOf(layout.line);
  layout.enablesByte = parseEnables(attributes);
  layout.controlled = parseDataBus(attributes);
  layout.separated = true;
  layout.trigger = normalizeTrigger(getAttr(attributes, 'trigger'), true);
  layout.synchronous = layout.trigger === 'rising' || layout.trigger === 'falling';
  layout.asyncRead = readBoolAttr(attributes, 'asyncread', false);
  layout.readAfterWrite = parseReadBehavior(attributes);
  layout.clearPin = readBoolAttr(attributes, 'clearpin', false);
  layout.useBE = layout.enablesByte &&
    parseByteEnablesOption(attributes, layout.dataWidth);
  const async: boolean = !layout.synchronous;
  layout.nrAddr = 2;
  layout.nrDataOut = layout.enablesByte ? 2 : layout.lineCount * 2;
  layout.nrDataIn = layout.nrDataOut;
  layout.nrOE = layout.enablesByte ? 2 : 0;
  layout.nrWE = 2;
  layout.nrClk = (async && layout.enablesByte) ? 0 : 2;
  layout.nrLE = (!layout.enablesByte && layout.lineCount > 1) ? layout.lineCount * 2 : 0;
  layout.nrBE = (layout.useBE && !async) ? Math.ceil(layout.dataWidth / 8) * 2 : 0;
  layout.nrClr = layout.clearPin ? 1 : 0;
  let half: number = 60;
  if (!layout.enablesByte) {
    if (!layout.classic) {
      half += 30;
    }
    half += Math.floor(layout.nrLE / 2) * 10;
  } else {
    half += 20;
    if (!async) {
      half += 10;
    }
    half += Math.floor(layout.nrLE / 2) * 10;
    half += Math.floor(layout.nrBE / 2) * 10;
  }
  layout.controlHeight = half * 2;
  let extra: number = 0;
  if (layout.classic) {
    extra = Math.max(70, (layout.nrLE + 1) * 10);
  } else {
    extra = Math.max(Math.min(8, layout.dataWidth) * 40, (layout.nrLE + 1) * 10);
  }
  layout.boundsWidth = 240;
  layout.boundsHeight = layout.controlHeight + extra;
  const rawOffset: number = Math.floor(layout.boundsHeight / 2);
  layout.classicBOffset = Math.floor((rawOffset + 5) / 10) * 10;
  return layout;
}

function dualDataY(layout: MemoryLayout, index: number, count: number): number {
  const split: number = Math.floor(count / 2);
  let y: number = layout.classic ?
    Math.floor(layout.controlHeight / 2) : layout.controlHeight;
  if (!layout.classic && layout.dataWidth === 1) {
    y += 10;
  }
  if (split > 0) {
    y += (index % split) * 10;
    if (index >= split) {
      y += layout.classic ? layout.classicBOffset :
        Math.min(8, layout.dataWidth) * 20;
    }
  }
  return y;
}

function addDualPorts(ports: PortCollector, layout: MemoryLayout): RamPortIndices {
  const indices: RamPortIndices = new RamPortIndices();
  const total: number = layout.nrAddr + layout.nrDataOut + layout.nrDataIn +
    layout.nrOE + layout.nrWE + layout.nrClk + layout.nrLE + layout.nrBE + layout.nrClr;
  const offsetB: number = Math.floor(layout.controlHeight / 2) - 10;
  for (let upstream: number = 0; upstream < total; upstream++) {
    if (upstream < layout.nrAddr) {
      let y: number = 10;
      if (layout.classic) {
        if (upstream >= 1) {
          y += layout.classicBOffset;
        }
      } else {
        y = upstream === 0 ? 20 : 20 + offsetB;
      }
      indices.addr.push(ports.addInput('A' + upstream, layout.addrWidth, 0, y, upstream));
      continue;
    }
    let local: number = upstream - layout.nrAddr;
    if (local < layout.nrDataOut) {
      const y: number = dualDataY(layout, local, layout.nrDataOut);
      indices.dataOut.push(ports.addOutput('D_OUT' + local, layout.dataWidth,
        layout.boundsWidth, y, upstream));
      continue;
    }
    local -= layout.nrDataOut;
    if (local < layout.nrDataIn) {
      const y: number = dualDataY(layout, local, layout.nrDataIn);
      indices.dataIn.push(ports.addInput('D_IN' + local, layout.dataWidth, 0, y,
        upstream));
      continue;
    }
    local -= layout.nrDataIn;
    if (local < layout.nrOE) {
      const split: number = Math.floor(layout.nrOE / 2);
      let y: number = layout.classic ? 60 : 70;
      if (layout.classic && !layout.enablesByte) {
        y = 20;
      }
      if (!layout.classic) {
        if (local >= split) {
          y += offsetB;
        }
      } else if (local >= split) {
        y = layout.classicBOffset + 60;
      }
      indices.oe.push(ports.addInput('OE' + local, 1, 0, y, upstream));
      continue;
    }
    local -= layout.nrOE;
    if (local < layout.nrWE) {
      const split: number = Math.floor(layout.nrWE / 2);
      let y: number = layout.classic ? 50 : 60;
      if (layout.classic && !layout.enablesByte) {
        y = 30;
      }
      if (!layout.classic) {
        if (local >= split) {
          y += offsetB;
        }
      } else if (local >= split) {
        y += layout.classicBOffset;
      }
      indices.we.push(ports.addInput('WE' + local, 1, 0, y, upstream));
      continue;
    }
    local -= layout.nrWE;
    if (local < layout.nrClk) {
      const split: number = Math.floor(layout.nrClk / 2);
      let y: number = 0;
      if (!layout.classic) {
        y = 80 + Math.floor(layout.nrLE / 2) * 10 +
          Math.floor(layout.nrBE / 2) * 10;
        if (local >= split) {
          y += offsetB;
        }
      } else {
        y = !layout.enablesByte ?
          40 + layout.nrLE * 5 + layout.nrBE * 5 : 70;
        if (local >= split) {
          y += layout.classicBOffset;
        }
      }
      indices.clk.push(ports.addInput('CLK' + local, 1, 0, y, upstream));
      continue;
    }
    local -= layout.nrClk;
    if (local < layout.nrLE) {
      const split: number = Math.floor(layout.nrLE / 2);
      let y: number = 80;
      if (layout.classic && !layout.enablesByte) {
        y = 40;
      }
      if (split > 0) {
        y += (local % split) * 10;
      }
      if (!layout.classic) {
        if (local >= split) {
          y += offsetB;
        }
      } else if (local >= split && !layout.enablesByte) {
        y += layout.classicBOffset;
      }
      indices.le.push(ports.addInput('LE' + local, 1, 0, y, upstream));
      continue;
    }
    local -= layout.nrLE;
    if (local < layout.nrBE) {
      const split: number = Math.floor(layout.nrBE / 2);
      const leOffset: number = Math.floor(layout.nrLE / 2) * 10;
      const relative: number = local % split;
      let y: number = 80 + leOffset + (split - relative - 1) * 10;
      if (!layout.classic) {
        if (local >= split) {
          y += offsetOf(layout);
        }
      } else if (local >= split) {
        y += layout.classicBOffset;
      }
      indices.be.push(ports.addInput('BE' + local, 1, 0, y, upstream));
      continue;
    }
    if (layout.nrClr > 0) {
      indices.clr = ports.addInput('CLR', 1, 40, 0, upstream);
    }
  }
  return indices;
}

function offsetOf(layout: MemoryLayout): number {
  return Math.floor(layout.controlHeight / 2) - 10;
}

/* ------------------------------------------------------------------ */
/* RAM evaluator                                                       */
/* ------------------------------------------------------------------ */

class AddressInfo {
  hasError: boolean = false;
  good: boolean = false;
  address: number = 0;
}

function readAddress(value: Value): AddressInfo {
  const info: AddressInfo = new AddressInfo();
  info.hasError = value.isErrorValue();
  info.good = value.isFullyDefined();
  if (info.good) {
    let address: number = 0;
    for (let i: number = value.width() - 1; i >= 0; i--) {
      address = address * 2 + (value.get(i).equals(Value.TRUE) ? 1 : 0);
    }
    info.address = address;
  }
  return info;
}

function mergeByteEnables(oldValue: Value, dataBits: number[], byteCount: number,
  dataWidth: number, beInputs: Value[], beBase: number): Value {
  let out: Value = oldValue;
  for (let b: number = 0; b < byteCount; b++) {
    if (!beInputs[beBase + b].equals(Value.TRUE)) {
      continue;
    }
    const start: number = b * 8;
    const end: number = Math.min(dataWidth, start + 8);
    for (let bit: number = start; bit < end; bit++) {
      out = out.set(bit, dataBits[bit] === 1 ? Value.TRUE : Value.FALSE);
    }
  }
  return out;
}

class RamEvaluator implements Evaluator, MemoryAccess {
  private readonly layout: MemoryLayout;
  private readonly store: MemoryStore;
  private readonly indices: RamPortIndices;
  private readonly allowMisaligned: boolean;
  private previousClock: Value = Value.FALSE;
  private outputs: Value[];

  constructor(layout: MemoryLayout, indices: RamPortIndices,
    allowMisaligned: boolean, memoryStartUnknown: boolean = false) {
    this.layout = layout;
    this.indices = indices;
    this.allowMisaligned = allowMisaligned;
    this.store = new MemoryStore(layout.addrWidth, layout.dataWidth,
      memoryStartUnknown);
    this.outputs = new Array<Value>(layout.nrDataOut);
    for (let i: number = 0; i < layout.nrDataOut; i++) {
      this.outputs[i] = Value.unknown(layout.dataWidth);
    }
  }

  getAddrWidth(): number {
    return this.layout.addrWidth;
  }

  getDataWidth(): number {
    return this.layout.dataWidth;
  }

  loadHex(text: string): void {
    this.store.loadHex(text);
  }

  clear(): void {
    this.store.clear();
  }

  read(address: number): Value {
    return this.store.read(address);
  }

  write(address: number, value: Value): void {
    this.store.write(address, value);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    if (this.layout.clearPin && inputs[this.indices.clr].equals(Value.TRUE)) {
      this.store.clear();
      for (let i: number = 0; i < this.layout.nrDataOut; i++) {
        this.outputs[i] = this.layout.separated ?
          zeroValue(this.layout.dataWidth) : Value.unknown(this.layout.dataWidth);
      }
      return this.outputs.slice();
    }
    const addrValue: Value = inputs[this.indices.addr[0]];
    const info: AddressInfo = readAddress(addrValue);
    if (this.layout.enablesByte) {
      return this.evaluateByteEnables(inputs, info);
    }
    return this.evaluateLineEnables(inputs, info);
  }

  private evaluateByteEnables(inputs: Value[], info: AddressInfo): Value[] {
    const async: boolean = !this.layout.synchronous;
    const clkIndex: number = this.layout.nrClk > 0 ? this.indices.clk[0] : -1;
    let edge: boolean = false;
    if (!async && clkIndex >= 0) {
      const clkVal: Value = inputs[clkIndex];
      edge = clockTriggered(this.previousClock, clkVal, this.layout.trigger);
      this.previousClock = clkVal;
    }
    const weValue: Value = inputs[this.indices.we[0]];
    const weAsync: boolean =
      (this.layout.trigger === 'high' && weValue.equals(Value.TRUE)) ||
        (this.layout.trigger === 'low' && weValue.equals(Value.FALSE));
    const writeTriggered: boolean = async ? weAsync :
      (edge && weValue.equals(Value.TRUE));
    const oldMemValue: Value = info.good ?
      this.store.get(info.address) : zeroValue(this.layout.dataWidth);
    let newMemValue: Value = oldMemValue;
    if (info.good && writeTriggered) {
      const dataBits: number[] = numericBits(inputs[this.indices.dataIn[0]],
        this.layout.dataWidth);
      if (this.layout.nrBE > 0) {
        const dataInputs: Value[] = new Array<Value>(this.layout.nrBE);
        for (let i: number = 0; i < this.layout.nrBE; i++) {
          dataInputs[i] = inputs[this.indices.be[i]];
        }
        const merged: Value = mergeByteEnables(oldMemValue, dataBits, this.layout.nrBE,
          this.layout.dataWidth, dataInputs, 0);
        this.store.setValue(info.address, merged);
      } else {
        this.store.setBits(info.address, dataBits);
      }
      newMemValue = this.store.get(info.address);
    }
    const outputNotEnabled: boolean =
      inputs[this.indices.oe[0]].equals(Value.FALSE);
    if (outputNotEnabled) {
      if (!this.layout.separated || this.layout.controlled) {
        this.outputs[0] = Value.unknown(this.layout.dataWidth);
      }
      return this.outputs.slice();
    }
    if (info.hasError) {
      this.outputs[0] = Value.error(this.layout.dataWidth);
    } else if (!info.good) {
      this.outputs[0] = Value.unknown(this.layout.dataWidth);
    } else if (async || this.layout.asyncRead) {
      this.outputs[0] = newMemValue;
    } else if (edge) {
      this.outputs[0] = this.layout.readAfterWrite ? newMemValue : oldMemValue;
    }
    return this.outputs.slice();
  }

  private evaluateLineEnables(inputs: Value[], info: AddressInfo): Value[] {
    const clkVal: Value = inputs[this.indices.clk[0]];
    const triggered: boolean = clockTriggered(this.previousClock, clkVal,
      this.layout.trigger);
    this.previousClock = clkVal;
    const writeEnabled: boolean = triggered &&
      inputs[this.indices.we[0]].equals(Value.TRUE);
    const dataLines: number = Math.max(1, this.layout.nrLE);
    const misaligned: boolean = info.good && (info.address % dataLines) !== 0;
    const misalignError: boolean = misaligned && !this.allowMisaligned;
    if (writeEnabled && info.good && !misalignError) {
      for (let i: number = 0; i < dataLines; i++) {
        if (dataLines > 1 && !inputs[this.indices.le[i]].equals(Value.TRUE)) {
          continue;
        }
        const dataBits: number[] = numericBits(inputs[this.indices.dataIn[i]],
          this.layout.dataWidth);
        this.store.setBits(info.address + i, dataBits);
      }
    }
    const outputEnabled: boolean = this.layout.separated ||
      !inputs[this.indices.oe[0]].equals(Value.FALSE);
    for (let i: number = 0; i < dataLines; i++) {
      if (outputEnabled && info.good && !misalignError) {
        this.outputs[i] = this.store.get(info.address + i);
      } else if (outputEnabled &&
        (info.hasError || (info.good && misalignError))) {
        this.outputs[i] = Value.error(this.layout.dataWidth);
      } else {
        this.outputs[i] = Value.unknown(this.layout.dataWidth);
      }
    }
    return this.outputs.slice();
  }
}

function initialHexText(attributes: Record<string, string>): string | undefined {
  const contents: string | undefined = getAttr(attributes, 'contents');
  if (contents !== undefined) {
    return contents;
  }
  const hex: string | undefined = getAttr(attributes, 'hex');
  if (hex !== undefined) {
    return hex;
  }
  return getAttr(attributes, 'init');
}

function createRam(id: string, attributes: Record<string, string>): MemoryDefinition {
  const layout: MemoryLayout = buildRamLayout(attributes);
  const allowMisaligned: boolean = readBoolAttr(attributes, 'misaligned', false);
  const ports: PortCollector = new PortCollector();
  const indices: RamPortIndices = addRamPorts(ports, layout);
  const evaluator: RamEvaluator = new RamEvaluator(layout, indices, allowMisaligned,
    memoryStartUnknown(attributes));
  const contents: string | undefined = initialHexText(attributes);
  if (contents !== undefined && contents.length > 0) {
    evaluator.loadHex(contents);
  }
  return ports.build('RAM', id, evaluator, evaluator);
}

/* ------------------------------------------------------------------ */
/* ROM evaluator                                                       */
/* ------------------------------------------------------------------ */

class RomEvaluator implements Evaluator, MemoryAccess {
  private readonly layout: MemoryLayout;
  private readonly store: MemoryStore;
  private readonly indices: RamPortIndices;
  private readonly allowMisaligned: boolean;

  constructor(layout: MemoryLayout, indices: RamPortIndices,
    allowMisaligned: boolean, memoryStartUnknown: boolean = false) {
    this.layout = layout;
    this.indices = indices;
    this.allowMisaligned = allowMisaligned;
    this.store = new MemoryStore(layout.addrWidth, layout.dataWidth,
      memoryStartUnknown);
  }

  getAddrWidth(): number {
    return this.layout.addrWidth;
  }

  getDataWidth(): number {
    return this.layout.dataWidth;
  }

  loadHex(text: string): void {
    this.store.loadHex(text);
  }

  clear(): void {
    this.store.clear();
  }

  read(address: number): Value {
    return this.store.read(address);
  }

  write(address: number, value: Value): void {
    this.store.write(address, value);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const info: AddressInfo = readAddress(inputs[this.indices.addr[0]]);
    const lines: number = this.layout.nrDataOut;
    const misaligned: boolean = info.good && (info.address % lines) !== 0;
    const misalignError: boolean = misaligned && !this.allowMisaligned;
    const out: Value[] = new Array<Value>(lines);
    for (let i: number = 0; i < lines; i++) {
      if (info.hasError) {
        out[i] = Value.error(this.layout.dataWidth);
      } else if (!info.good) {
        out[i] = Value.unknown(this.layout.dataWidth);
      } else if (misalignError) {
        out[i] = Value.error(this.layout.dataWidth);
      } else {
        out[i] = this.store.get(info.address + i);
      }
    }
    return out;
  }
}

function createRom(id: string, attributes: Record<string, string>): MemoryDefinition {
  const layout: MemoryLayout = buildRomLayout(attributes);
  const allowMisaligned: boolean = readBoolAttr(attributes, 'misaligned', false);
  const ports: PortCollector = new PortCollector();
  const indices: RamPortIndices = addRomPorts(ports, layout);
  const evaluator: RomEvaluator = new RomEvaluator(layout, indices, allowMisaligned,
    memoryStartUnknown(attributes));
  const contents: string | undefined = initialHexText(attributes);
  if (contents !== undefined && contents.length > 0) {
    evaluator.loadHex(contents);
  }
  return ports.build('ROM', id, evaluator, evaluator);
}

/* ------------------------------------------------------------------ */
/* Dual Port RAM evaluator                                             */
/* ------------------------------------------------------------------ */

class DualRamEvaluator implements Evaluator, MemoryAccess {
  private readonly layout: MemoryLayout;
  private readonly store: MemoryStore;
  private readonly indices: RamPortIndices;
  private readonly allowMisaligned: boolean;
  private previousClock: Value[] = [Value.FALSE, Value.FALSE];
  private outputs: Value[];

  constructor(layout: MemoryLayout, indices: RamPortIndices,
    allowMisaligned: boolean, memoryStartUnknown: boolean = false) {
    this.layout = layout;
    this.indices = indices;
    this.allowMisaligned = allowMisaligned;
    this.store = new MemoryStore(layout.addrWidth, layout.dataWidth,
      memoryStartUnknown);
    this.outputs = new Array<Value>(layout.nrDataOut);
    for (let i: number = 0; i < layout.nrDataOut; i++) {
      this.outputs[i] = Value.unknown(layout.dataWidth);
    }
  }

  getAddrWidth(): number {
    return this.layout.addrWidth;
  }

  getDataWidth(): number {
    return this.layout.dataWidth;
  }

  loadHex(text: string): void {
    this.store.loadHex(text);
  }

  clear(): void {
    this.store.clear();
  }

  read(address: number): Value {
    return this.store.read(address);
  }

  write(address: number, value: Value): void {
    this.store.write(address, value);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const layout: MemoryLayout = this.layout;
    if (layout.clearPin && inputs[this.indices.clr].equals(Value.TRUE)) {
      this.store.clear();
      for (let i: number = 0; i < layout.nrDataOut; i++) {
        this.outputs[i] = layout.separated ?
          zeroValue(layout.dataWidth) : Value.unknown(layout.dataWidth);
      }
      return this.outputs.slice();
    }
    const infoB: AddressInfo = readAddress(inputs[this.indices.addr[1]]);
    const infoA: AddressInfo = readAddress(inputs[this.indices.addr[0]]);
    const weA: boolean = inputs[this.indices.we[0]].equals(Value.TRUE);
    const weB: boolean = inputs[this.indices.we[1]].equals(Value.TRUE);
    const async: boolean = layout.trigger === 'high' || layout.trigger === 'low';
    const edge: boolean[] = [false, false];
    for (let port: number = 0; port < 2; port++) {
      let clkValue: Value;
      if (layout.enablesByte && async) {
        clkValue = inputs[this.indices.we[port]];
      } else {
        clkValue = inputs[this.indices.clk[port]];
      }
      edge[port] = clockTriggered(this.previousClock[port], clkValue,
        layout.trigger);
      this.previousClock[port] = clkValue;
    }
    const writeEnabledA: boolean = weA && edge[0];
    const writeEnabledB: boolean = weB && edge[1];
    if (!layout.enablesByte) {
      this.propagateLineEnables(inputs, 0, infoA, writeEnabledA);
      this.propagateLineEnables(inputs, 1, infoB, writeEnabledB);
    } else {
      this.propagateByteEnables(inputs, 0, infoA, writeEnabledA, edge[0]);
      this.propagateByteEnables(inputs, 1, infoB, writeEnabledB, edge[1]);
    }
    return this.outputs.slice();
  }

  private propagateLineEnables(inputs: Value[], portIndex: number,
    info: AddressInfo, writeEnabled: boolean): void {
    const layout: MemoryLayout = this.layout;
    const totalLEs: number = layout.nrLE;
    const dataLines: number = totalLEs === 0 ? 1 : Math.floor(totalLEs / 2);
    const misaligned: boolean = info.good && (info.address % dataLines) !== 0;
    const misalignError: boolean = misaligned && !this.allowMisaligned;
    if (writeEnabled && info.good && !misalignError) {
      for (let i: number = 0; i < dataLines; i++) {
        const absIndex: number = portIndex * dataLines + i;
        if (dataLines > 1 &&
          !inputs[this.indices.le[absIndex]].equals(Value.TRUE)) {
          continue;
        }
        const dataBits: number[] = numericBits(
          inputs[this.indices.dataIn[absIndex]], layout.dataWidth);
        this.store.setBits(info.address + i, dataBits);
      }
    }
    const outputEnabled: boolean = layout.separated ||
      !inputs[this.indices.oe[portIndex]].equals(Value.FALSE);
    for (let i: number = 0; i < dataLines; i++) {
      const absIndex: number = portIndex * dataLines + i;
      if (outputEnabled && info.good && !misalignError) {
        this.outputs[absIndex] = this.store.get(info.address + i);
      } else if (outputEnabled &&
        (info.hasError || (info.good && misalignError))) {
        this.outputs[absIndex] = Value.error(layout.dataWidth);
      } else {
        this.outputs[absIndex] = Value.unknown(layout.dataWidth);
      }
    }
  }

  private propagateByteEnables(inputs: Value[], portIndex: number,
    info: AddressInfo, writeEnabled: boolean, edge: boolean): void {
    const layout: MemoryLayout = this.layout;
    const oldMemValue: Value = info.good ?
      this.store.get(info.address) : zeroValue(layout.dataWidth);
    let newMemValue: Value = oldMemValue;
    if (info.good && writeEnabled) {
      const dataBits: number[] = numericBits(
        inputs[this.indices.dataIn[portIndex]], layout.dataWidth);
      if (layout.nrBE > 0) {
        const bytesPerWord: number = Math.floor(layout.nrBE / 2);
        const beInputs: Value[] = new Array<Value>(bytesPerWord);
        for (let i: number = 0; i < bytesPerWord; i++) {
          beInputs[i] = inputs[this.indices.be[portIndex * bytesPerWord + i]];
        }
        const merged: Value = mergeByteEnables(oldMemValue, dataBits, bytesPerWord,
          layout.dataWidth, beInputs, 0);
        this.store.setValue(info.address, merged);
      } else {
        this.store.setBits(info.address, dataBits);
      }
      newMemValue = this.store.get(info.address);
    }
    const outputNotEnabled: boolean =
      inputs[this.indices.oe[portIndex]].equals(Value.FALSE);
    if (outputNotEnabled) {
      if (!layout.separated || layout.controlled) {
        this.outputs[portIndex] = Value.unknown(layout.dataWidth);
      }
      return;
    }
    if (info.hasError) {
      this.outputs[portIndex] = Value.error(layout.dataWidth);
    } else if (!info.good) {
      this.outputs[portIndex] = Value.unknown(layout.dataWidth);
    } else if (layout.asyncRead ||
      layout.trigger === 'high' || layout.trigger === 'low') {
      this.outputs[portIndex] = newMemValue;
    } else if (edge) {
      this.outputs[portIndex] = layout.readAfterWrite ?
        newMemValue : oldMemValue;
    }
  }
}

function createDualRam(id: string, attributes: Record<string, string>): MemoryDefinition {
  const layout: MemoryLayout = buildDualLayout(attributes);
  const allowMisaligned: boolean = readBoolAttr(attributes, 'misaligned', false);
  const ports: PortCollector = new PortCollector();
  const indices: RamPortIndices = addDualPorts(ports, layout);
  const evaluator: DualRamEvaluator = new DualRamEvaluator(layout, indices,
    allowMisaligned, memoryStartUnknown(attributes));
  const contents: string | undefined = initialHexText(attributes);
  if (contents !== undefined && contents.length > 0) {
    evaluator.loadHex(contents);
  }
  return ports.build('Dual Port RAM', id, evaluator, evaluator);
}

/* ------------------------------------------------------------------ */
/* Public factory                                                      */
/* ------------------------------------------------------------------ */

export function createMemoryComponent(componentName: string, id: string,
  attributes: Record<string, string> = {}): MemoryDefinition {
  const name: string = componentName;
  if (name === 'D Flip-Flop' || name === 'T Flip-Flop' ||
    name === 'J-K Flip-Flop' || name === 'S-R Flip-Flop') {
    return createFlipFlop(name, id, attributes);
  }
  if (name === 'Register') {
    return createRegister(id, attributes);
  }
  if (name === 'Counter') {
    return createCounter(id, attributes);
  }
  if (name === 'Shift Register') {
    return createShiftRegister(id, attributes);
  }
  if (name === 'Random Generator') {
    return createRandom(id, attributes);
  }
  if (name === 'RAM') {
    return createRam(id, attributes);
  }
  if (name === 'ROM') {
    return createRom(id, attributes);
  }
  if (name === 'Dual Port RAM') {
    return createDualRam(id, attributes);
  }
  throw new Error('Unsupported memory component "' + componentName + '"');
}
