/**
 * Logisim Mobile - Wiring components with non-trivial port or network rules.
 *
 * Splitter ends are bidirectional and each bit belongs to its own thread:
 * main bit i is joined to the end selected by bitEnd[i], at the bit position
 * assigned by increasing main-bit order. A splitter node therefore has an
 * input and an output port for every non-empty end; the mapper attaches both
 * endpoints of an end to that end's net.
 *
 * Tunnel and Pull Resistor are network-level components. Their nodes have no
 * simulation ports; the mapper merges tunnel bundles and applies pull values
 * through PulledNet (or through a SplitterEvaluator when the net touches a
 * splitter, so a pull never looks like a competing driver).
 *
 * Bit Extender uses the upstream port geometry: out at (0, 0), in at (-40, 0),
 * and for type "input" a one-bit extend input at (-20, -20).
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { Endpoint, Net } from './Net';
import type { Point } from './Net';
import { MAX_WIDTH, Sig, Value } from './Value';

function sigOfBit(bit: Value): Sig {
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

function combineSig(left: Sig, right: Sig): Sig {
  if (left === Sig.ERROR || right === Sig.ERROR) {
    return Sig.ERROR;
  }
  if (left === Sig.UNKNOWN && right === Sig.UNKNOWN) {
    return Sig.UNKNOWN;
  }
  if (left === Sig.UNKNOWN) {
    return right;
  }
  if (right === Sig.UNKNOWN) {
    return left;
  }
  return left === right ? left : Sig.ERROR;
}

export enum PullKind {
  ZERO = 0,
  ONE = 1,
  ERROR = 2
}

/** Combined pull values of one bundle or one splitter thread. */
export class PullConfig {
  readonly up: boolean;
  readonly down: boolean;
  readonly error: boolean;

  constructor(up: boolean = false, down: boolean = false, error: boolean = false) {
    if (up && down) {
      this.up = false;
      this.down = false;
      this.error = true;
    } else {
      this.up = up;
      this.down = down;
      this.error = error;
    }
  }

  hasAny(): boolean {
    return this.up || this.down || this.error;
  }

  /** Applies this pull to unknown (high-impedance) bits of a resolved value. */
  apply(value: Value): Value {
    if (!this.hasAny()) {
      return value;
    }
    const width: number = value.width();
    const bits: Sig[] = new Array<Sig>(width);
    for (let i: number = 0; i < width; i++) {
      let sig: Sig = sigOfBit(value.get(i));
      if (sig === Sig.UNKNOWN) {
        if (this.up) {
          sig = Sig.ONE;
        } else if (this.down) {
          sig = Sig.ZERO;
        } else if (this.error) {
          sig = Sig.ERROR;
        }
      }
      bits[i] = sig;
    }
    return Value.create(bits);
  }
}

export class PullAccumulator {
  up: boolean = false;
  down: boolean = false;
  error: boolean = false;

  add(kind: PullKind): void {
    if (kind === PullKind.ONE) {
      this.up = true;
    } else if (kind === PullKind.ZERO) {
      this.down = true;
    } else {
      this.error = true;
    }
  }

  merge(other: PullConfig): void {
    if (other.up) {
      this.up = true;
    }
    if (other.down) {
      this.down = true;
    }
    if (other.error) {
      this.error = true;
    }
  }

  toConfig(): PullConfig {
    return new PullConfig(this.up, this.down, this.error);
  }
}

/**
 * Net whose unknown (X / high-impedance) bits take the pull value; known bits
 * and conflicts produced by drivers are preserved.
 */
export class PulledNet extends Net {
  private readonly pull: PullConfig;

  constructor(id: number, width: number, points: Point[], drivers: Endpoint[],
    sinks: Endpoint[], pull: PullConfig) {
    super(id, width, points, drivers, sinks);
    this.pull = pull;
  }

  resolve(drivenValues: Map<string, Value>): Value {
    const base: Value = super.resolve(drivenValues);
    return this.pull.apply(base);
  }
}

export class DriverBit {
  readonly endpointKey: string;
  readonly componentId: string;
  readonly bitIndex: number;

  constructor(endpointKey: string, componentId: string, bitIndex: number) {
    this.endpointKey = endpointKey;
    this.componentId = componentId;
    this.bitIndex = bitIndex;
  }
}

/**
 * Resolves a net whose bits pass through one or more splitters. Each bit's
 * external drivers are collected across every net of its thread; splitter
 * output drivers only trigger propagation and are not treated as sources,
 * which keeps a transient splitter output from conflicting with a real driver.
 */
export class SplitterNet extends Net {
  private readonly bitSources: DriverBit[][];
  private readonly bitPulls: PullConfig[];

  constructor(id: number, width: number, points: Point[], drivers: Endpoint[],
    sinks: Endpoint[], bitSources: DriverBit[][], bitPulls: PullConfig[]) {
    super(id, width, points, drivers, sinks);
    if (bitSources.length !== width || bitPulls.length !== width) {
      throw new Error('SplitterNet bit descriptors must match net width ' + width);
    }
    this.bitSources = bitSources.slice();
    this.bitPulls = bitPulls.slice();
  }

  resolve(drivenValues: Map<string, Value>): Value {
    const bits: Sig[] = new Array<Sig>(this.width);
    for (let b: number = 0; b < this.width; b++) {
      let sig: Sig = Sig.UNKNOWN;
      const sources: DriverBit[] = this.bitSources[b];
      for (let i: number = 0; i < sources.length; i++) {
        const source: DriverBit = sources[i];
        let raw: Value | undefined = undefined;
        if (drivenValues !== null && drivenValues !== undefined) {
          raw = drivenValues.get(source.endpointKey);
          if (raw === undefined) {
            raw = drivenValues.get(source.componentId);
          }
        }
        if (raw === undefined) {
          continue;
        }
        let bit: Value;
        if (source.bitIndex >= 0 && source.bitIndex < raw.width()) {
          bit = raw.get(source.bitIndex);
        } else {
          bit = Value.ERROR;
        }
        sig = combineSig(sig, sigOfBit(bit));
      }
      const pull: PullConfig = this.bitPulls[b];
      if (sig === Sig.UNKNOWN) {
        if (pull.up) {
          sig = Sig.ONE;
        } else if (pull.down) {
          sig = Sig.ZERO;
        } else if (pull.error) {
          sig = Sig.ERROR;
        }
      }
      bits[b] = sig;
    }
    return Value.create(bits);
  }
}

export class EmptyEvaluator implements Evaluator {
  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return new Array<Value>(0);
  }
}

export function createEmptyNode(id: string): ComponentNode {
  return new ComponentNode(id, new Array<Port>(0), new Array<Port>(0),
    new EmptyEvaluator());
}

/** Default splitter bit distribution, matching computeDistribution(..., 1). */
export function defaultSplitterBitEnd(fanout: number, bits: number): number[] {
  const ret: number[] = new Array<number>(bits);
  if (fanout >= bits) {
    for (let i: number = 0; i < bits; i++) {
      ret[i] = i + 1;
    }
    return ret;
  }
  const threadsPerEnd: number = Math.floor(bits / fanout);
  let endsWithExtra: number = bits % fanout;
  let curEnd: number = 0;
  let leftInEnd: number = 0;
  for (let i: number = 0; i < bits; i++) {
    if (leftInEnd === 0) {
      leftInEnd = threadsPerEnd;
      if (endsWithExtra > 0) {
        leftInEnd += 1;
        endsWithExtra -= 1;
      }
      curEnd += 1;
    }
    ret[i] = curEnd;
    leftInEnd -= 1;
  }
  return ret;
}

export class SplitterEvaluator implements Evaluator {
  private readonly incoming: number;
  private readonly fanout: number;
  private readonly bitEnd: number[];
  private readonly bitThread: number[];
  private readonly endWidths: number[];
  private readonly inputIndexByEnd: number[];
  private readonly endPulls: Array<PullConfig | null>;

  constructor(incoming: number, fanout: number, bitEnd: number[],
    bitThread: number[], endWidths: number[], inputIndexByEnd: number[]) {
    this.incoming = incoming;
    this.fanout = fanout;
    this.bitEnd = bitEnd.slice();
    this.bitThread = bitThread.slice();
    this.endWidths = endWidths.slice();
    this.inputIndexByEnd = inputIndexByEnd.slice();
    this.endPulls = new Array<PullConfig | null>(fanout + 1);
    for (let i: number = 0; i <= fanout; i++) {
      this.endPulls[i] = null;
    }
  }

  setEndPull(end: number, config: PullConfig): void {
    if (end < 0 || end > this.fanout) {
      return;
    }
    this.endPulls[end] = config;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const mainBits: Sig[] = new Array<Sig>(this.incoming);
    const branchBits: Sig[][] = new Array<Sig[]>(this.fanout + 1);
    for (let e: number = 0; e <= this.fanout; e++) {
      branchBits[e] = new Array<Sig>(this.endWidths[e]);
    }

    for (let i: number = 0; i < this.incoming; i++) {
      const end: number = this.bitEnd[i];
      let sig: Sig = this.readBit(inputs, 0, i);
      if (end > 0) {
        sig = combineSig(sig, this.readBit(inputs, end, this.bitThread[i]));
      }
      sig = this.applyThreadPull(end, sig);
      mainBits[i] = sig;
      if (end > 0) {
        branchBits[end][this.bitThread[i]] = sig;
      }
    }

    const usedEnds: number[] = [];
    for (let e: number = 0; e <= this.fanout; e++) {
      if (this.inputIndexByEnd[e] >= 0) {
        usedEnds.push(e);
      }
    }
    const out: Value[] = new Array<Value>(usedEnds.length);
    for (let k: number = 0; k < usedEnds.length; k++) {
      const e: number = usedEnds[k];
      out[k] = e === 0 ? Value.create(mainBits) : Value.create(branchBits[e]);
    }
    return out;
  }

  private readBit(inputs: Value[], end: number, bitIndex: number): Sig {
    const inputIndex: number = this.inputIndexByEnd[end];
    if (inputIndex < 0 || inputIndex >= inputs.length || bitIndex < 0) {
      return Sig.UNKNOWN;
    }
    return sigOfBit(inputs[inputIndex].get(bitIndex));
  }

  private applyThreadPull(end: number, sig: Sig): Sig {
    if (sig !== Sig.UNKNOWN) {
      return sig;
    }
    const acc: PullAccumulator = new PullAccumulator();
    const mainPull: PullConfig | null = this.endPulls[0];
    if (mainPull !== null) {
      acc.merge(mainPull);
    }
    if (end > 0) {
      const branchPull: PullConfig | null = this.endPulls[end];
      if (branchPull !== null) {
        acc.merge(branchPull);
      }
    }
    const config: PullConfig = acc.toConfig();
    if (config.up) {
      return Sig.ONE;
    }
    if (config.down) {
      return Sig.ZERO;
    }
    if (config.error) {
      return Sig.ERROR;
    }
    return Sig.UNKNOWN;
  }
}

export class SplitterSpec {
  readonly node: ComponentNode;
  readonly evaluator: SplitterEvaluator;
  readonly incoming: number;
  readonly fanout: number;
  readonly bitEnd: number[];
  readonly bitThread: number[];
  readonly endWidths: number[];
  readonly endX: number[];
  readonly endY: number[];
  readonly inputIndexByEnd: number[];

  constructor(node: ComponentNode, evaluator: SplitterEvaluator, incoming: number,
    fanout: number, bitEnd: number[], bitThread: number[], endWidths: number[],
    endX: number[], endY: number[], inputIndexByEnd: number[]) {
    this.node = node;
    this.evaluator = evaluator;
    this.incoming = incoming;
    this.fanout = fanout;
    this.bitEnd = bitEnd.slice();
    this.bitThread = bitThread.slice();
    this.endWidths = endWidths.slice();
    this.endX = endX.slice();
    this.endY = endY.slice();
    this.inputIndexByEnd = inputIndexByEnd.slice();
  }
}

function splitterEndOffsets(fanout: number, appear: string, facing: string,
  spacing: number): number[][] {
  let justify: number;
  if (appear === 'center' || appear === 'legacy') {
    justify = 0;
  } else if (appear === 'right') {
    justify = 1;
  } else {
    justify = -1;
  }
  const width: number = 20;
  const gap: number = spacing * 10;
  let dxEnd0: number;
  let dyEnd0: number;
  let ddx: number;
  let ddy: number;
  if (facing === 'north' || facing === 'south') {
    const m: number = facing === 'north' ? 1 : -1;
    dxEnd0 = justify === 0 ?
      gap * (Math.floor((fanout + 1) / 2) - 1) :
      (m * justify < 0 ? -10 : (10 + gap * (fanout - 1)));
    dyEnd0 = -m * width;
    ddx = -gap;
    ddy = 0;
  } else {
    const m: number = facing === 'west' ? -1 : 1;
    dxEnd0 = m * width;
    dyEnd0 = justify === 0 ?
      -gap * Math.floor(fanout / 2) :
      (m * justify > 0 ? 10 : -(10 + gap * (fanout - 1)));
    ddx = 0;
    ddy = gap;
  }
  const xs: number[] = new Array<number>(fanout + 1);
  const ys: number[] = new Array<number>(fanout + 1);
  xs[0] = 0;
  ys[0] = 0;
  for (let i: number = 1; i <= fanout; i++) {
    xs[i] = dxEnd0 + (i - 1) * ddx;
    ys[i] = dyEnd0 + (i - 1) * ddy;
  }
  return [xs, ys];
}

export function createSplitter(id: string, incoming: number, fanout: number,
  bitEnd: number[], appear: string, facing: string, spacing: number): SplitterSpec {
  if (!Number.isInteger(incoming) || incoming < 1 || incoming > MAX_WIDTH) {
    throw new Error('Splitter incoming width must be in 1..' + MAX_WIDTH);
  }
  if (!Number.isInteger(fanout) || fanout < 1 || fanout > 64) {
    throw new Error('Splitter fanout must be an integer in 1..64');
  }
  if (!Array.isArray(bitEnd) || bitEnd.length !== incoming) {
    throw new Error('Splitter bitEnd must have ' + incoming + ' entries');
  }
  if (appear !== 'left' && appear !== 'right' && appear !== 'center' &&
    appear !== 'legacy') {
    throw new Error('Splitter appear must be left, right, center or legacy');
  }
  if (facing !== 'east' && facing !== 'west' && facing !== 'north' &&
    facing !== 'south') {
    throw new Error('Splitter facing must be east, west, north or south');
  }
  if (!Number.isInteger(spacing) || spacing < 1 || spacing > 9) {
    throw new Error('Splitter spacing must be an integer in 1..9');
  }

  const endWidths: number[] = new Array<number>(fanout + 1);
  for (let e: number = 0; e <= fanout; e++) {
    endWidths[e] = 0;
  }
  endWidths[0] = incoming;
  const bitThread: number[] = new Array<number>(incoming);
  for (let i: number = 0; i < incoming; i++) {
    const end: number = bitEnd[i];
    if (!Number.isInteger(end) || end < 0 || end > fanout) {
      throw new Error('Splitter bit ' + i + ' maps to invalid end ' + end);
    }
    if (end > 0) {
      bitThread[i] = endWidths[end];
      endWidths[end] += 1;
    } else {
      bitThread[i] = -1;
    }
  }

  const usedEnds: number[] = [];
  const inputIndexByEnd: number[] = new Array<number>(fanout + 1);
  for (let e: number = 0; e <= fanout; e++) {
    inputIndexByEnd[e] = -1;
  }
  usedEnds.push(0);
  inputIndexByEnd[0] = 0;
  for (let e: number = 1; e <= fanout; e++) {
    if (endWidths[e] > 0) {
      inputIndexByEnd[e] = usedEnds.length;
      usedEnds.push(e);
    }
  }

  const inputPorts: Port[] = new Array<Port>(usedEnds.length);
  const outputPorts: Port[] = new Array<Port>(usedEnds.length);
  for (let k: number = 0; k < usedEnds.length; k++) {
    const width: number = endWidths[usedEnds[k]];
    inputPorts[k] = new Port(width);
    outputPorts[k] = new Port(width, MIN_DELAY);
  }
  const evaluator: SplitterEvaluator = new SplitterEvaluator(incoming, fanout,
    bitEnd, bitThread, endWidths, inputIndexByEnd);
  const node: ComponentNode = new ComponentNode(id, inputPorts, outputPorts, evaluator);
  const offsets: number[][] = splitterEndOffsets(fanout, appear, facing, spacing);
  return new SplitterSpec(node, evaluator, incoming, fanout, bitEnd, bitThread,
    endWidths, offsets[0], offsets[1], inputIndexByEnd);
}

export class BitExtenderEvaluator implements Evaluator {
  private readonly inWidth: number;
  private readonly outWidth: number;
  private readonly type: string;

  constructor(inWidth: number, outWidth: number, type: string) {
    this.inWidth = inWidth;
    this.outWidth = outWidth;
    this.type = type;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.unknown(this.inWidth);
    let extend: Value;
    if (this.type === 'one') {
      extend = Value.TRUE;
    } else if (this.type === 'sign') {
      extend = this.inWidth > 0 ? input.get(this.inWidth - 1) : Value.ERROR;
    } else if (this.type === 'input') {
      extend = inputs.length > 1 ? inputs[1] : Value.ERROR;
      if (extend.width() !== 1) {
        extend = Value.ERROR;
      }
    } else {
      extend = Value.FALSE;
    }

    let result: Value;
    if (this.outWidth <= this.inWidth) {
      const bits: Sig[] = new Array<Sig>(this.outWidth);
      for (let i: number = 0; i < this.outWidth; i++) {
        bits[i] = sigOfBit(input.get(i));
      }
      result = Value.create(bits);
    } else {
      result = input.extendWidth(this.outWidth, extend);
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = result;
    return out;
  }
}

export function createBitExtender(id: string, inWidth: number, outWidth: number,
  type: string, delay: number = MIN_DELAY): ComponentNode {
  if (!Number.isInteger(inWidth) || inWidth < 1 || inWidth > MAX_WIDTH) {
    throw new Error('Bit Extender in_width must be in 1..' + MAX_WIDTH);
  }
  if (!Number.isInteger(outWidth) || outWidth < 1 || outWidth > MAX_WIDTH) {
    throw new Error('Bit Extender out_width must be in 1..' + MAX_WIDTH);
  }
  if (type !== 'zero' && type !== 'one' && type !== 'sign' && type !== 'input') {
    throw new Error('Bit Extender type must be zero, one, sign or input');
  }
  const hasExtend: boolean = type === 'input';
  const inputs: Port[] = new Array<Port>(hasExtend ? 2 : 1);
  inputs[0] = new Port(inWidth);
  if (hasExtend) {
    inputs[1] = new Port(1);
  }
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(outWidth, delay);
  return new ComponentNode(id, inputs, outputs,
    new BitExtenderEvaluator(inWidth, outWidth, type));
}
