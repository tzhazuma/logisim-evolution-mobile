/**
 * Logisim Mobile - factory for the small, fixed-shape logic components.
 *
 * Every factory returns a ComponentNode whose input ports are in0..inN-1 and
 * whose output ports are out (one output) or out0..outN-1 (several outputs).
 * Input ports have no propagation delay; output ports use the delay passed to
 * the factory and default to MIN_DELAY.
 *
 * Fixed-pin components (constant, inputPin, probe) keep a caller-owned
 * boolean[] state array. The array is read on every evaluation for sources, so
 * changing its entries changes the driven value; probe writes the known bits
 * it observes back into the array and leaves unknown/error bits untouched.
 *
 * All signal processing stays on Value, one bit at a time:
 *   gates        Value.and / or / xor / not, so X and E follow Value's rules
 *   plexers      selector bits are decoded to an index without Number coercion
 *   add/subtract Arithmetic.add / subtract, lower width bits plus carry/borrow
 *   dFlipFlop    one DFlipFlop per data bit, state kept by the evaluator
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { DFlipFlop } from './DFlipFlop';
import { AddResult, Arithmetic, SubResult } from './Arithmetic';
import { Plexers } from './Plexers';
import { MAX_WIDTH, Sig, Value } from './Value';
import { createBitExtender } from './WiringComponents';

enum GateOp {
  AND = 0,
  OR = 1,
  XOR = 2,
  NAND = 3,
  NOR = 4
}

export enum PullMode {
  NORMAL = 0,
  ZERO_Z = 1,
  Z_ONE = 2
}

enum ParityOp {
  XNOR_ONE = 0,
  XNOR_ODD = 1,
  ODD = 2,
  EVEN = 3
}

/** Smallest selector width used by a multiplexer or demultiplexer. */
const MIN_SELECT_WIDTH: number = 1;

function checkCount(count: number, minimum: number, maximum: number, name: string): void {
  if (!Number.isSafeInteger(count) || count < minimum || count > maximum) {
    throw new Error(name + ' must be an integer in ' + minimum + '..' + maximum);
  }
}

/** Width needed to number count entries; always at least one bit. */
function bitsForCount(count: number): number {
  let bits: number = 0;
  let capacity: number = 1;
  while (capacity < count) {
    capacity = capacity * 2;
    bits += 1;
  }
  return Math.max(MIN_SELECT_WIDTH, bits);
}

function checkState(state: boolean[], width: number, name: string): void {
  if (!Array.isArray(state)) {
    throw new Error(name + ' state must be a boolean array');
  }
  if (state.length !== width) {
    throw new Error(name + ' state must have ' + width + ' entries');
  }
  for (let i: number = 0; i < state.length; i++) {
    if (typeof state[i] !== 'boolean') {
      throw new Error(name + ' state entry ' + i + ' is not a boolean');
    }
  }
}

/** Reads a caller-owned state array, degrading a resized array to all E. */
function stateValue(state: boolean[], width: number): Value {
  if (!Array.isArray(state) || state.length !== width) {
    return Value.error(width);
  }
  for (let i: number = 0; i < width; i++) {
    if (typeof state[i] !== 'boolean') {
      return Value.error(width);
    }
  }
  return Value.known(width, state);
}

/** Copies the known bits of value into state; X and E keep the old bit. */
function storeProbe(state: boolean[], width: number, value: Value): void {
  if (!Array.isArray(state) || state.length !== width || value.width() !== width) {
    return;
  }
  for (let i: number = 0; i < width; i++) {
    const bit: Value = value.get(i);
    if (bit.equals(Value.TRUE)) {
      state[i] = true;
    } else if (bit.equals(Value.FALSE)) {
      state[i] = false;
    }
  }
}

function sigOf(bit: Value): Sig {
  if (bit.equals(Value.TRUE)) {
    return Sig.ONE;
  }
  if (bit.equals(Value.FALSE)) {
    return Sig.ZERO;
  }
  if (bit.equals(Value.UNKNOWN)) {
    return Sig.UNKNOWN;
  }
  return Sig.ERROR;
}

/** Lower width bits of value, preserving X/E. */
function lowBits(value: Value, width: number): Value {
  if (width === 0) {
    return Value.NIL;
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = sigOf(value.get(i));
  }
  return Value.create(bits);
}

/** Selector value as an index; any X/E bit, or overflow, yields -1. */
function selectorIndex(selector: Value): number {
  let index: number = 0;
  for (let i: number = selector.width() - 1; i >= 0; i--) {
    const bit: Value = selector.get(i);
    if (bit.equals(Value.TRUE)) {
      index = index * 2 + 1;
    } else if (bit.equals(Value.FALSE)) {
      index = index * 2;
    } else {
      return -1;
    }
    if (!Number.isSafeInteger(index)) {
      return -1;
    }
  }
  return index;
}

class FixedSourceEvaluator implements Evaluator {
  private readonly width: number;
  private readonly state: boolean[];

  constructor(width: number, state: boolean[]) {
    this.width = width;
    this.state = state;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = stateValue(this.state, this.width);
    return out;
  }
}

class ProbeEvaluator implements Evaluator {
  private readonly width: number;
  private readonly state: boolean[];

  constructor(width: number, state: boolean[]) {
    this.width = width;
    this.state = state;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    if (inputs.length > 0) {
      storeProbe(this.state, this.width, inputs[0]);
    }
    return new Array<Value>(0);
  }
}

function pullOutput(value: Value, mode: PullMode): Value {
  if (mode === PullMode.NORMAL) {
    return value;
  }
  const width: number = value.width();
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    const bit: Sig = sigOf(value.get(i));
    if (mode === PullMode.ZERO_Z && bit === Sig.ONE) {
      bits[i] = Sig.UNKNOWN;
    } else if (mode === PullMode.Z_ONE && bit === Sig.ZERO) {
      bits[i] = Sig.UNKNOWN;
    } else {
      bits[i] = bit;
    }
  }
  return Value.create(bits);
}

function exactlyOne(inputs: Value[], width: number): Value {
  const bits: Sig[] = new Array<Sig>(width);
  for (let bit: number = 0; bit < width; bit++) {
    let count: number = 0;
    for (let i: number = 0; i < inputs.length; i++) {
      const value: Value = inputs[i].get(bit);
      if (value.equals(Value.TRUE)) {
        count++;
      } else if (!value.equals(Value.FALSE)) {
        count = -1;
        break;
      }
    }
    bits[bit] = count < 0 ? Sig.ERROR : count === 1 ? Sig.ONE : Sig.ZERO;
  }
  return Value.create(bits);
}

function oddParityValue(inputs: Value[]): Value {
  let result: Value = inputs[0];
  for (let i: number = 1; i < inputs.length; i++) {
    result = result.xor(inputs[i]);
  }
  return result;
}

function negateInputs(inputs: Value[], negated: boolean[]): Value[] {
  let any: boolean = false;
  for (let i: number = 0; i < negated.length && i < inputs.length; i++) {
    if (negated[i]) {
      any = true;
      break;
    }
  }
  if (!any) {
    return inputs;
  }
  const out: Value[] = new Array<Value>(inputs.length);
  for (let i: number = 0; i < inputs.length; i++) {
    const value: Value = inputs[i];
    out[i] = i < negated.length && negated[i] ? value.not() : value;
  }
  return out;
}

class ParityEvaluator implements Evaluator {
  private readonly op: ParityOp;
  private readonly pull: PullMode;
  private readonly negated: boolean[];

  constructor(op: ParityOp, pull: PullMode, negated: boolean[] = []) {
    this.op = op;
    this.pull = pull;
    this.negated = negated.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    const out: Value[] = new Array<Value>(1);
    if (inputs.length === 0) {
      out[0] = Value.error(width);
      return out;
    }
    const values: Value[] = negateInputs(inputs, this.negated);
    let result: Value;
    if (this.op === ParityOp.XNOR_ONE) {
      result = exactlyOne(values, width).not();
    } else if (this.op === ParityOp.XNOR_ODD) {
      result = oddParityValue(values).not();
    } else if (this.op === ParityOp.ODD) {
      result = oddParityValue(values);
    } else {
      result = oddParityValue(values).not();
    }
    out[0] = pullOutput(result, this.pull);
    return out;
  }
}

class BufferEvaluator implements Evaluator {
  private readonly pull: PullMode;

  constructor(pull: PullMode) {
    this.pull = pull;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    const out: Value[] = new Array<Value>(1);
    const value: Value = inputs.length > 0 ? inputs[0] : Value.unknown(width);
    out[0] = pullOutput(value, this.pull);
    return out;
  }
}

class ControlledBufferEvaluator implements Evaluator {
  private readonly inverter: boolean;

  constructor(inverter: boolean) {
    this.inverter = inverter;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    const out: Value[] = new Array<Value>(1);
    const control: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    if (control.equals(Value.TRUE)) {
      const data: Value = inputs.length > 0 ? inputs[0] : Value.unknown(width);
      out[0] = this.inverter ? data.not() : data;
    } else if (control.equals(Value.ERROR)) {
      out[0] = Value.error(width);
    } else {
      out[0] = Value.unknown(width);
    }
    return out;
  }
}

class GateEvaluator implements Evaluator {
  private readonly op: GateOp;
  private readonly negated: boolean[];

  constructor(op: GateOp, negated: boolean[] = []) {
    this.op = op;
    this.negated = negated.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    if (inputs.length === 0) {
      const empty: Value[] = new Array<Value>(1);
      empty[0] = Value.error(width);
      return empty;
    }
    const values: Value[] = negateInputs(inputs, this.negated);
    let result: Value = values[0];
    for (let i: number = 1; i < values.length; i++) {
      result = this.combine(result, values[i]);
    }
    if (this.op === GateOp.NAND || this.op === GateOp.NOR) {
      result = result.not();
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = result;
    return out;
  }

  private combine(left: Value, right: Value): Value {
    if (this.op === GateOp.AND || this.op === GateOp.NAND) {
      return left.and(right);
    }
    if (this.op === GateOp.OR || this.op === GateOp.NOR) {
      return left.or(right);
    }
    return left.xor(right);
  }
}

class NotEvaluator implements Evaluator {
  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    const out: Value[] = new Array<Value>(1);
    out[0] = inputs.length > 0 ? inputs[0].not() : Value.error(width);
    return out;
  }
}

class MuxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly inputCount: number;

  constructor(width: number, inputCount: number) {
    this.width = width;
    this.inputCount = inputCount;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    if (inputs.length <= this.inputCount) {
      out[0] = Value.error(this.width);
      return out;
    }
    const index: number = selectorIndex(inputs[this.inputCount]);
    out[0] = index >= 0 && index < this.inputCount ?
      inputs[index] : Value.error(this.width);
    return out;
  }
}

class DemuxEvaluator implements Evaluator {
  private readonly outputCount: number;

  constructor(outputCount: number) {
    this.outputCount = outputCount;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    if (inputs.length < 2) {
      const width: number = node.outputWidth(0);
      const error: Value = Value.error(width);
      const out: Value[] = new Array<Value>(this.outputCount);
      for (let i: number = 0; i < out.length; i++) {
        out[i] = error;
      }
      return out;
    }
    return Plexers.demultiplex(inputs[0], selectorIndex(inputs[1]), this.outputCount);
  }
}

class DecoderEvaluator implements Evaluator {
  private readonly outputCount: number;

  constructor(outputCount: number) {
    this.outputCount = outputCount;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const selector: Value = inputs.length > 0 ? inputs[0] : Value.ERROR;
    return Plexers.decode(selectorIndex(selector), this.outputCount);
  }
}

class AdderEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: Value = inputs.length > 0 ? inputs[0] : Value.error(this.width);
    const b: Value = inputs.length > 1 ? inputs[1] : Value.error(this.width);
    const carryIn: Value = inputs.length > 2 ? inputs[2] : Value.ERROR;
    const result: AddResult = Arithmetic.add(a, b, carryIn);
    const out: Value[] = new Array<Value>(2);
    out[0] = lowBits(result.value, this.width);
    out[1] = result.carry;
    return out;
  }
}

class SubtractorEvaluator implements Evaluator {
  private readonly width: number;

  constructor(width: number) {
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const a: Value = inputs.length > 0 ? inputs[0] : Value.error(this.width);
    const b: Value = inputs.length > 1 ? inputs[1] : Value.error(this.width);
    const borrowIn: Value = inputs.length > 2 ? inputs[2] : Value.ERROR;
    const result: SubResult = Arithmetic.subtract(a, b, borrowIn);
    const out: Value[] = new Array<Value>(2);
    out[0] = lowBits(result.value, this.width);
    out[1] = result.borrow;
    return out;
  }
}

class DFlipFlopEvaluator implements Evaluator {
  private readonly width: number;
  private readonly flops: DFlipFlop[];

  constructor(width: number) {
    this.width = width;
    this.flops = new Array<DFlipFlop>(width);
    for (let i: number = 0; i < width; i++) {
      this.flops[i] = DFlipFlop.initial();
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clock: Value = inputs.length > 0 ? inputs[0] : Value.ERROR;
    const data: Value = inputs.length > 1 ? inputs[1] : Value.error(this.width);
    const enable: Value = inputs.length > 2 ? inputs[2] : Value.ERROR;
    const set: Value = inputs.length > 3 ? inputs[3] : Value.ERROR;
    const reset: Value = inputs.length > 4 ? inputs[4] : Value.ERROR;

    const qBits: Sig[] = new Array<Sig>(this.width);
    const qBarBits: Sig[] = new Array<Sig>(this.width);
    for (let i: number = 0; i < this.width; i++) {
      const next: DFlipFlop = this.flops[i].update(clock, data.get(i), enable, set, reset);
      this.flops[i] = next;
      qBits[i] = sigOf(next.getQ());
      qBarBits[i] = sigOf(next.getQBar());
    }

    const out: Value[] = new Array<Value>(2);
    out[0] = Value.create(qBits);
    out[1] = Value.create(qBarBits);
    return out;
  }
}

/** One PLA table row; strings are written most-significant bit first. */
export class PlaRow {
  readonly inputs: string;
  readonly outputs: string;

  constructor(inputs: string, outputs: string) {
    checkPlaBits(inputs, 'PLA row inputs');
    checkPlaBits(outputs, 'PLA row outputs');
    this.inputs = inputs;
    this.outputs = outputs;
  }
}

function checkPlaBits(bits: string, name: string): void {
  if (typeof bits !== 'string' || bits.length === 0) {
    throw new Error(name + ' must be a non-empty string');
  }
  for (let i: number = 0; i < bits.length; i++) {
    const ch: string = bits.charAt(i);
    if (ch !== '0' && ch !== '1' && ch !== 'x') {
      throw new Error(name + ' has invalid bit "' + ch + '"');
    }
  }
}

class PlaEvaluator implements Evaluator {
  private readonly inWidth: number;
  private readonly outWidth: number;
  private readonly rows: PlaRow[];

  constructor(inWidth: number, outWidth: number, rows: PlaRow[]) {
    this.inWidth = inWidth;
    this.outWidth = outWidth;
    this.rows = rows.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.unknown(this.inWidth);
    const special: boolean = !input.isFullyDefined();
    const out: Value[] = new Array<Value>(1);
    for (let r: number = 0; r < this.rows.length; r++) {
      const row: PlaRow = this.rows[r];
      let matches: boolean = true;
      for (let i: number = 0; i < this.inWidth; i++) {
        const want: string = row.inputs.charAt(this.inWidth - 1 - i);
        if (want === 'x') {
          continue;
        }
        const bit: boolean = special ? true : input.get(i).equals(Value.TRUE);
        if (want === '1' && !bit) {
          matches = false;
          break;
        }
        if (want === '0' && bit) {
          matches = false;
          break;
        }
      }
      if (matches) {
        const bits: Sig[] = new Array<Sig>(this.outWidth);
        for (let j: number = 0; j < this.outWidth; j++) {
          const ch: string = row.outputs.charAt(this.outWidth - 1 - j);
          bits[j] = ch === '1' ? Sig.ONE : Sig.ZERO;
        }
        out[0] = Value.create(bits);
        return out;
      }
    }
    const zero: Sig[] = new Array<Sig>(this.outWidth);
    for (let j: number = 0; j < this.outWidth; j++) {
      zero[j] = Sig.ZERO;
    }
    out[0] = Value.create(zero);
    return out;
  }
}

export class StandardComponents {
  /** A source driven directly by a caller-owned boolean[] state array. */
  static constant(id: string, width: number, state: boolean[], delay: number = MIN_DELAY): ComponentNode {
    checkState(state, width, 'constant');
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, new Array<Port>(0), outputs,
      new FixedSourceEvaluator(width, state));
  }

  /** A user-controlled input pin driven by a caller-owned boolean[] state. */
  static inputPin(id: string, width: number, state: boolean[], delay: number = MIN_DELAY): ComponentNode {
    checkState(state, width, 'inputPin');
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, new Array<Port>(0), outputs,
      new FixedSourceEvaluator(width, state));
  }

  /** An output pin that copies the known bits of its input into state. */
  static probe(id: string, width: number, state: boolean[]): ComponentNode {
    checkState(state, width, 'probe');
    const inputs: Port[] = new Array<Port>(1);
    inputs[0] = new Port(width);
    return new ComponentNode(id, inputs, new Array<Port>(0),
      new ProbeEvaluator(width, state));
  }

  static and(id: string, width: number, inputCount: number = 2, delay: number = MIN_DELAY,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.gate(id, width, inputCount, delay, GateOp.AND, negated);
  }

  static or(id: string, width: number, inputCount: number = 2, delay: number = MIN_DELAY,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.gate(id, width, inputCount, delay, GateOp.OR, negated);
  }

  static xor(id: string, width: number, inputCount: number = 2, delay: number = MIN_DELAY,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.gate(id, width, inputCount, delay, GateOp.XOR, negated);
  }

  static nand(id: string, width: number, inputCount: number = 2, delay: number = MIN_DELAY,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.gate(id, width, inputCount, delay, GateOp.NAND, negated);
  }

  static nor(id: string, width: number, inputCount: number = 2, delay: number = MIN_DELAY,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.gate(id, width, inputCount, delay, GateOp.NOR, negated);
  }

  static xnor(id: string, width: number, inputCount: number = 2,
    oddParity: boolean = false, delay: number = MIN_DELAY,
    pull: PullMode = PullMode.NORMAL, negated: boolean[] = []): ComponentNode {
    return StandardComponents.parityGate(id, width, inputCount, delay,
      oddParity ? ParityOp.XNOR_ODD : ParityOp.XNOR_ONE, pull, negated);
  }

  static oddParity(id: string, width: number, inputCount: number = 2,
    delay: number = MIN_DELAY, pull: PullMode = PullMode.NORMAL,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.parityGate(id, width, inputCount, delay,
      ParityOp.ODD, pull, negated);
  }

  static evenParity(id: string, width: number, inputCount: number = 2,
    delay: number = MIN_DELAY, pull: PullMode = PullMode.NORMAL,
    negated: boolean[] = []): ComponentNode {
    return StandardComponents.parityGate(id, width, inputCount, delay,
      ParityOp.EVEN, pull, negated);
  }

  /**
   * Programmable logic array: in0 is inWidth bits and out is outWidth bits.
   * Rows are checked in order; the first match drives out and no match drives
   * all zeroes. Each row string lists bits most-significant first, matching
   * the upstream PLA table syntax.
   */
  static pla(id: string, inWidth: number, outWidth: number, rows: PlaRow[],
    delay: number = MIN_DELAY): ComponentNode {
    checkCount(inWidth, 1, MAX_WIDTH, 'PLA inWidth');
    checkCount(outWidth, 1, MAX_WIDTH, 'PLA outWidth');
    if (!Array.isArray(rows)) {
      throw new Error('PLA rows must be an array');
    }
    const checked: PlaRow[] = new Array<PlaRow>(rows.length);
    for (let i: number = 0; i < rows.length; i++) {
      const row: PlaRow = rows[i];
      if (row === null || row === undefined) {
        throw new Error('PLA row ' + i + ' is missing');
      }
      if (row.inputs.length !== inWidth) {
        throw new Error('PLA row ' + i + ' has ' + row.inputs.length +
          ' input bits but expected ' + inWidth);
      }
      if (row.outputs.length !== outWidth) {
        throw new Error('PLA row ' + i + ' has ' + row.outputs.length +
          ' output bits but expected ' + outWidth);
      }
      checked[i] = row;
    }
    const inputs: Port[] = new Array<Port>(1);
    inputs[0] = new Port(inWidth);
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(outWidth, delay);
    return new ComponentNode(id, inputs, outputs,
      new PlaEvaluator(inWidth, outWidth, checked));
  }

  /**
   * Bit Extender: in0 is inWidth bits and out is outWidth bits. type is
   * "zero", "one", "sign" or "input"; for "input" a one-bit in1 selects the
   * extension bit, matching the upstream extra port at (-20, -20).
   */
  static bitExtender(id: string, inWidth: number, outWidth: number, type: string,
    delay: number = MIN_DELAY): ComponentNode {
    return createBitExtender(id, inWidth, outWidth, type, delay);
  }

  /** A buffer with in0 and out; out is subject to the upstream out attribute. */
  static buffer(id: string, width: number, delay: number = MIN_DELAY,
    pull: PullMode = PullMode.NORMAL): ComponentNode {
    const inputs: Port[] = new Array<Port>(1);
    inputs[0] = new Port(width);
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs, new BufferEvaluator(pull));
  }

  /**
   * Controlled buffer/inverter: in0 data, in1 one-bit control, out. A true
   * control passes (and optionally inverts) data; a false or unknown control
   * drives UNKNOWN (high impedance), and an error control drives ERROR.
   */
  static controlledBuffer(id: string, width: number, inverter: boolean = false,
    delay: number = MIN_DELAY): ComponentNode {
    const inputs: Port[] = new Array<Port>(2);
    inputs[0] = new Port(width);
    inputs[1] = new Port(1);
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs,
      new ControlledBufferEvaluator(inverter));
  }

  static controlledInverter(id: string, width: number,
    delay: number = MIN_DELAY): ComponentNode {
    return StandardComponents.controlledBuffer(id, width, true, delay);
  }

  static not(id: string, width: number, delay: number = MIN_DELAY): ComponentNode {
    const inputs: Port[] = new Array<Port>(1);
    inputs[0] = new Port(width);
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs, new NotEvaluator());
  }

  /**
   * Data inputs in0..in(count-1) plus the selector at in(count); output out.
   * selectWidth defaults to the smallest width that can number inputCount.
   */
  static mux(id: string, width: number, inputCount: number = 2,
    selectWidth: number = 0, delay: number = MIN_DELAY): ComponentNode {
    checkCount(inputCount, 1, MAX_WIDTH, 'mux inputCount');
    const bits: number = selectWidth === 0 ? bitsForCount(inputCount) : selectWidth;
    checkCount(bits, MIN_SELECT_WIDTH, MAX_WIDTH, 'mux selectWidth');
    const inputs: Port[] = new Array<Port>(inputCount + 1);
    for (let i: number = 0; i < inputCount; i++) {
      inputs[i] = new Port(width);
    }
    inputs[inputCount] = new Port(bits);
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs, new MuxEvaluator(width, inputCount));
  }

  /**
   * Data input in0, selector in1, and out0..out(count-1). selectWidth defaults
   * to the smallest width that can number outputCount.
   */
  static demux(id: string, width: number, outputCount: number = 2,
    selectWidth: number = 0, delay: number = MIN_DELAY): ComponentNode {
    checkCount(outputCount, 1, MAX_WIDTH, 'demux outputCount');
    const bits: number = selectWidth === 0 ? bitsForCount(outputCount) : selectWidth;
    checkCount(bits, MIN_SELECT_WIDTH, MAX_WIDTH, 'demux selectWidth');
    const inputs: Port[] = new Array<Port>(2);
    inputs[0] = new Port(width);
    inputs[1] = new Port(bits);
    const outputs: Port[] = new Array<Port>(outputCount);
    for (let i: number = 0; i < outputCount; i++) {
      outputs[i] = new Port(width, delay);
    }
    return new ComponentNode(id, inputs, outputs, new DemuxEvaluator(outputCount));
  }

  /**
   * Selector input in0 and one-bit outputs out0..out(count-1). outputCount
   * defaults to one output per selector pattern.
   */
  static decoder(id: string, selectWidth: number, outputCount: number = 0,
    delay: number = MIN_DELAY): ComponentNode {
    checkCount(selectWidth, MIN_SELECT_WIDTH, MAX_WIDTH, 'decoder selectWidth');
    const count: number = outputCount === 0 ? 2 ** selectWidth : outputCount;
    checkCount(count, 1, MAX_WIDTH, 'decoder outputCount');
    const inputs: Port[] = new Array<Port>(1);
    inputs[0] = new Port(selectWidth);
    const outputs: Port[] = new Array<Port>(count);
    for (let i: number = 0; i < count; i++) {
      outputs[i] = new Port(1, delay);
    }
    return new ComponentNode(id, inputs, outputs, new DecoderEvaluator(count));
  }

  /**
   * Full adder: in0 + in1 + in2 (carry in). out0 is the low width bits of the
   * sum and out1 is the carry out.
   */
  static add(id: string, width: number, delay: number = MIN_DELAY): ComponentNode {
    const inputs: Port[] = new Array<Port>(3);
    inputs[0] = new Port(width);
    inputs[1] = new Port(width);
    inputs[2] = new Port(1);
    const outputs: Port[] = new Array<Port>(2);
    outputs[0] = new Port(width, delay);
    outputs[1] = new Port(1, delay);
    return new ComponentNode(id, inputs, outputs, new AdderEvaluator(width));
  }

  /**
   * Full subtractor: in0 - in1 - in2 (borrow in). out0 is the low width bits
   * of the difference and out1 is the borrow out.
   */
  static subtract(id: string, width: number, delay: number = MIN_DELAY): ComponentNode {
    const inputs: Port[] = new Array<Port>(3);
    inputs[0] = new Port(width);
    inputs[1] = new Port(width);
    inputs[2] = new Port(1);
    const outputs: Port[] = new Array<Port>(2);
    outputs[0] = new Port(width, delay);
    outputs[1] = new Port(1, delay);
    return new ComponentNode(id, inputs, outputs, new SubtractorEvaluator(width));
  }

  /**
   * Width-bit rising-edge D flip-flop. Inputs are in0 clock, in1 D, in2
   * enable, in3 set and in4 reset; outputs are out0 Q and out1 Q-bar.
   */
  static dFlipFlop(id: string, width: number = 1, delay: number = MIN_DELAY): ComponentNode {
    const inputs: Port[] = new Array<Port>(5);
    inputs[0] = new Port(1);
    inputs[1] = new Port(width);
    inputs[2] = new Port(1);
    inputs[3] = new Port(1);
    inputs[4] = new Port(1);
    const outputs: Port[] = new Array<Port>(2);
    outputs[0] = new Port(width, delay);
    outputs[1] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs, new DFlipFlopEvaluator(width));
  }

  private static parityGate(id: string, width: number, inputCount: number,
    delay: number, op: ParityOp, pull: PullMode,
    negated: boolean[] = []): ComponentNode {
    checkCount(inputCount, 1, MAX_WIDTH, 'parity gate inputCount');
    const bits: boolean[] = StandardComponents.checkNegated(negated, inputCount);
    const inputs: Port[] = new Array<Port>(inputCount);
    for (let i: number = 0; i < inputCount; i++) {
      inputs[i] = new Port(width);
    }
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs,
      new ParityEvaluator(op, pull, bits));
  }

  private static gate(id: string, width: number, inputCount: number,
    delay: number, op: GateOp, negated: boolean[] = []): ComponentNode {
    checkCount(inputCount, 1, MAX_WIDTH, 'gate inputCount');
    const bits: boolean[] = StandardComponents.checkNegated(negated, inputCount);
    const inputs: Port[] = new Array<Port>(inputCount);
    for (let i: number = 0; i < inputCount; i++) {
      inputs[i] = new Port(width);
    }
    const outputs: Port[] = new Array<Port>(1);
    outputs[0] = new Port(width, delay);
    return new ComponentNode(id, inputs, outputs,
      new GateEvaluator(op, bits));
  }

  private static checkNegated(negated: boolean[], inputCount: number): boolean[] {
    const out: boolean[] = new Array<boolean>(inputCount);
    for (let i: number = 0; i < inputCount; i++) {
      const flag: boolean = i < negated.length ? negated[i] : false;
      if (typeof flag !== 'boolean') {
        throw new Error('Gate negation flag at index ' + i + ' is not a boolean');
      }
      out[i] = flag;
    }
    return out;
  }
}
