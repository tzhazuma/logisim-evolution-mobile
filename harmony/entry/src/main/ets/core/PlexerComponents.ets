/**
 * Logisim Mobile - Priority Encoder and Bit Selector factories.
 *
 * Port definitions follow the upstream std/plexers sources at the repository
 * baseline (PriorityEncoder.java and BitSelector.java). Offsets are the
 * canonical east-facing (facing=east) offsets from the factory origin; the
 * mapper owns facing rotation and attaching ports to nets. The flat ports
 * array is in upstream port-index order, and each entry also carries the
 * ComponentNode input/output index it binds to.
 *
 * Priority Encoder (select bits 1..8, default 3):
 *   upstream order: in0..in(n-1), out, enIn, enOut, gs
 *   node inputs:    in0..in(n-1) at 0..n-1, enIn at n
 *   node outputs:   out at 0 (width select), enOut at 1, gs at 2
 *   n = 1 << select. enIn is active high except exact FALSE: TRUE, X and E
 *   all evaluate as enabled. The highest-numbered data input equal to TRUE
 *   wins; X/E on data inputs never match. Enabled with no TRUE data input
 *   drives out=all X, enOut=1, gs=0. Disabled drives out to all 0
 *   (disabled="0") or all X (disabled="Z"), enOut=0 and gs=0.
 *
 * Bit Selector (data width 1..64 default 8, group width 1..64 default 1):
 *   upstream order: out, data, select
 *   node inputs:    data at 0, select at 1
 *   node outputs:   out at 0
 *   select width = smallest width whose 2^width covers
 *   ceil(width/group)-1 groups, minimum 1. A select with any X/E bit drives
 *   out to all X. Otherwise shift = select * group; shift past data width
 *   drives all 0. A group crossing the data width is zero-extended in its
 *   high bits, and selected data bits keep their four-state values.
 *
 * Output ports use the upstream PlexersLibrary.DELAY of 3 batches by default.
 * Both components' output defaults are UNKNOWN (X); ERROR (E) only appears on
 * outputs driven by the caller or as an input to these components.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';

/** Upstream PlexersLibrary.DELAY, in simulator batches. */
export const PLEXER_DELAY: number = 3;

/** Port direction spelling used in Definition.ports. */
export const PORT_DIRECTION_INPUT: string = 'input';
export const PORT_DIRECTION_OUTPUT: string = 'output';

/** One upstream port, with canonical east-facing offsets from the origin. */
export interface PlexerPort {
  readonly name: string;
  readonly direction: string;
  readonly isOutput: boolean;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
}

/** Factory result consumed by the mapper. */
export interface Definition {
  readonly kind: string;
  readonly facing: string;
  readonly node: ComponentNode;
  readonly ports: PlexerPort[];
  readonly selectWidth: number;
  readonly delay: number;
  readonly dataWidth?: number;
  readonly groupWidth?: number;
  readonly disabled?: string;
  readonly selectLoc?: string;
}

/** Configuration for createPlexerComponent. */
export interface PlexerConfig {
  readonly id: string;
  readonly kind: string;
  /** Priority Encoder select bits (upstream attr "select", default 3). */
  readonly select?: number;
  /** Alias for select. */
  readonly selectWidth?: number;
  /** Priority Encoder disabled option: "0" (default) or "Z". */
  readonly disabled?: string;
  /** Bit Selector data width (upstream attr "width", default 8). */
  readonly width?: number;
  /** Bit Selector group width (upstream attr "group", default 1). */
  readonly group?: number;
  /** Alias for group. */
  readonly groupWidth?: number;
  /** Bit Selector select location: "bl" (default) or "tr". */
  readonly selectLoc?: string;
  /** Only "east" is accepted; facing rotation belongs to the mapper. */
  readonly facing?: string;
  readonly delay?: number;
}

function isPresent(value: number | undefined | null): boolean {
  return value !== undefined && value !== null;
}

function checkInteger(value: number, minimum: number, maximum: number, name: string): void {
  if (!Number.isSafeInteger(value) || value < minimum || value > maximum) {
    throw new Error(name + ' must be an integer in ' + minimum + '..' + maximum);
  }
}

function checkDelay(value: number | undefined | null): number {
  if (!isPresent(value)) {
    return PLEXER_DELAY;
  }
  const delay: number = value as number;
  if (!Number.isSafeInteger(delay) || delay < MIN_DELAY) {
    throw new Error('Plexer delay must be a safe integer of at least ' + MIN_DELAY);
  }
  return delay;
}

function checkFacing(facing: string | undefined | null): void {
  if (facing === undefined || facing === null) {
    return;
  }
  if (typeof facing !== 'string') {
    throw new Error('Plexer facing must be a string');
  }
  const value: string = facing.trim().toLowerCase();
  if (value !== 'east' && value !== 'west' && value !== 'north' && value !== 'south') {
    throw new Error('Invalid plexer facing "' + facing + '"');
  }
  if (value !== 'east') {
    throw new Error('Plexer port geometry is canonical east; ' +
      'facing "' + value + '" must be rotated by the mapper');
  }
}

function checkUnused(value: number | undefined | null, name: string, kind: string): void {
  if (isPresent(value)) {
    throw new Error(kind + ' does not accept configuration field "' + name + '"');
  }
}

function checkUnusedString(value: string | undefined | null, name: string, kind: string): void {
  if (value !== undefined && value !== null) {
    throw new Error(kind + ' does not accept configuration field "' + name + '"');
  }
}

function chooseNumber(primary: number | undefined | null,
  alias: number | undefined | null, defaultValue: number, primaryName: string,
  aliasName: string, kind: string): number {
  if (isPresent(primary) && isPresent(alias)) {
    if ((primary as number) !== (alias as number)) {
      throw new Error(kind + ' received conflicting "' + primaryName + '" and "' +
        aliasName + '" values');
    }
  }
  if (isPresent(primary)) {
    return primary as number;
  }
  if (isPresent(alias)) {
    return alias as number;
  }
  return defaultValue;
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

function allZero(width: number): Value {
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = Sig.ZERO;
  }
  return Value.create(bits);
}

function encodeIndex(index: number, width: number): Value {
  const bits: Sig[] = new Array<Sig>(width);
  let rest: number = index;
  for (let i: number = 0; i < width; i++) {
    bits[i] = rest % 2 === 1 ? Sig.ONE : Sig.ZERO;
    rest = Math.floor(rest / 2);
  }
  return Value.create(bits);
}

class PriorityEncoderEvaluator implements Evaluator {
  private readonly inputCount: number;
  private readonly selectWidth: number;
  private readonly disabledZero: boolean;

  constructor(inputCount: number, selectWidth: number, disabledZero: boolean) {
    this.inputCount = inputCount;
    this.selectWidth = selectWidth;
    this.disabledZero = disabledZero;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const n: number = this.inputCount;
    const enabled: boolean = !inputs[n].equals(Value.FALSE);
    let out: Value;
    let enOut: Value;
    let gs: Value;
    if (enabled) {
      let found: number = -1;
      for (let i: number = n - 1; i >= 0; i--) {
        if (inputs[i].equals(Value.TRUE)) {
          found = i;
          break;
        }
      }
      if (found < 0) {
        out = Value.unknown(this.selectWidth);
        enOut = Value.TRUE;
        gs = Value.FALSE;
      } else {
        out = encodeIndex(found, this.selectWidth);
        enOut = Value.FALSE;
        gs = Value.TRUE;
      }
    } else {
      out = this.disabledZero ? allZero(this.selectWidth) :
        Value.unknown(this.selectWidth);
      enOut = Value.FALSE;
      gs = Value.FALSE;
    }
    const result: Value[] = new Array<Value>(3);
    result[0] = out;
    result[1] = enOut;
    result[2] = gs;
    return result;
  }
}

class BitSelectorEvaluator implements Evaluator {
  private readonly dataWidth: number;
  private readonly groupWidth: number;

  constructor(dataWidth: number, groupWidth: number) {
    this.dataWidth = dataWidth;
    this.groupWidth = groupWidth;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const data: Value = inputs[0];
    const select: Value = inputs[1];
    let group: Value;
    if (!select.isFullyDefined()) {
      group = Value.unknown(this.groupWidth);
    } else {
      let index: number = 0;
      for (let i: number = select.width() - 1; i >= 0; i--) {
        index = index * 2 + (select.get(i).equals(Value.TRUE) ? 1 : 0);
      }
      const shift: number = index * this.groupWidth;
      if (shift >= this.dataWidth) {
        group = allZero(this.groupWidth);
      } else if (this.groupWidth === 1) {
        group = data.get(shift);
      } else {
        const bits: Sig[] = new Array<Sig>(this.groupWidth);
        for (let i: number = 0; i < this.groupWidth; i++) {
          if (shift + i >= this.dataWidth) {
            bits[i] = Sig.ZERO;
          } else {
            bits[i] = sigOf(data.get(shift + i));
          }
        }
        group = Value.create(bits);
      }
    }
    const result: Value[] = new Array<Value>(1);
    result[0] = group;
    return result;
  }
}

function createPriorityEncoder(config: PlexerConfig, delay: number): Definition {
  const kind: string = 'Priority Encoder';
  const selectWidth: number = chooseNumber(config.select, config.selectWidth, 3,
    'select', 'selectWidth', kind);
  checkInteger(selectWidth, 1, 8, 'Priority Encoder select');
  let disabled: string = '0';
  if (config.disabled !== undefined && config.disabled !== null) {
    const raw: string = config.disabled.trim();
    if (raw !== '0' && raw !== 'Z') {
      throw new Error('Priority Encoder disabled must be "0" or "Z", found "' +
        config.disabled + '"');
    }
    disabled = raw;
  }
  checkUnused(config.width, 'width', kind);
  checkUnused(config.group, 'group', kind);
  checkUnused(config.groupWidth, 'groupWidth', kind);
  checkUnusedString(config.selectLoc, 'selectLoc', kind);

  const n: number = 1 << selectWidth;
  const inputs: Port[] = new Array<Port>(n + 1);
  for (let i: number = 0; i < n; i++) {
    inputs[i] = new Port(1);
  }
  inputs[n] = new Port(1);
  const outputs: Port[] = new Array<Port>(3);
  outputs[0] = new Port(selectWidth, delay);
  outputs[1] = new Port(1, delay);
  outputs[2] = new Port(1, delay);
  const node: ComponentNode = new ComponentNode(config.id, inputs, outputs,
    new PriorityEncoderEvaluator(n, selectWidth, disabled === '0'));

  const ports: PlexerPort[] = new Array<PlexerPort>(n + 4);
  const firstY: number = -5 * n + 10;
  for (let i: number = 0; i < n; i++) {
    ports[i] = {
      name: 'in' + i,
      direction: PORT_DIRECTION_INPUT,
      isOutput: false,
      upstreamIndex: i,
      nodeIndex: i,
      width: 1,
      dx: -40,
      dy: firstY + 10 * i
    };
  }
  ports[n] = {
    name: 'out',
    direction: PORT_DIRECTION_OUTPUT,
    isOutput: true,
    upstreamIndex: n,
    nodeIndex: 0,
    width: selectWidth,
    dx: 0,
    dy: 0
  };
  ports[n + 1] = {
    name: 'enIn',
    direction: PORT_DIRECTION_INPUT,
    isOutput: false,
    upstreamIndex: n + 1,
    nodeIndex: n,
    width: 1,
    dx: -20,
    dy: 5 * n + 10
  };
  ports[n + 2] = {
    name: 'enOut',
    direction: PORT_DIRECTION_OUTPUT,
    isOutput: true,
    upstreamIndex: n + 2,
    nodeIndex: 1,
    width: 1,
    dx: -20,
    dy: -5 * n
  };
  ports[n + 3] = {
    name: 'gs',
    direction: PORT_DIRECTION_OUTPUT,
    isOutput: true,
    upstreamIndex: n + 3,
    nodeIndex: 2,
    width: 1,
    dx: 0,
    dy: 10
  };

  return {
    kind: kind,
    facing: 'east',
    node: node,
    ports: ports,
    selectWidth: selectWidth,
    delay: delay,
    disabled: disabled
  };
}

function bitSelectorWidth(dataWidth: number, groupWidth: number): number {
  const groups: number = Math.ceil(dataWidth / groupWidth) - 1;
  let selectBits: number = 1;
  if (groups > 0) {
    let value: number = groups;
    while (value !== 1) {
      value >>= 1;
      selectBits += 1;
    }
  }
  return selectBits;
}

function createBitSelector(config: PlexerConfig, delay: number): Definition {
  const kind: string = 'BitSelector';
  checkUnused(config.select, 'select', kind);
  checkUnused(config.selectWidth, 'selectWidth', kind);
  checkUnusedString(config.disabled, 'disabled', kind);

  const dataWidth: number = chooseNumber(config.width, undefined, 8,
    'width', 'width', kind);
  checkInteger(dataWidth, 1, MAX_WIDTH, 'BitSelector width');
  const groupWidth: number = chooseNumber(config.group, config.groupWidth, 1,
    'group', 'groupWidth', kind);
  checkInteger(groupWidth, 1, MAX_WIDTH, 'BitSelector group');

  let selectLoc: string = 'bl';
  if (config.selectLoc !== undefined && config.selectLoc !== null) {
    const raw: string = config.selectLoc.trim().toLowerCase();
    if (raw !== 'bl' && raw !== 'tr') {
      throw new Error('BitSelector selectLoc must be "bl" or "tr", found "' +
        config.selectLoc + '"');
    }
    selectLoc = raw;
  }
  const selectWidth: number = bitSelectorWidth(dataWidth, groupWidth);

  const inputs: Port[] = new Array<Port>(2);
  inputs[0] = new Port(dataWidth);
  inputs[1] = new Port(selectWidth);
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(groupWidth, delay);
  const node: ComponentNode = new ComponentNode(config.id, inputs, outputs,
    new BitSelectorEvaluator(dataWidth, groupWidth));

  const ports: PlexerPort[] = new Array<PlexerPort>(3);
  ports[0] = {
    name: 'out',
    direction: PORT_DIRECTION_OUTPUT,
    isOutput: true,
    upstreamIndex: 0,
    nodeIndex: 0,
    width: groupWidth,
    dx: 0,
    dy: 0
  };
  ports[1] = {
    name: 'data',
    direction: PORT_DIRECTION_INPUT,
    isOutput: false,
    upstreamIndex: 1,
    nodeIndex: 0,
    width: dataWidth,
    dx: -30,
    dy: 0
  };
  ports[2] = {
    name: 'select',
    direction: PORT_DIRECTION_INPUT,
    isOutput: false,
    upstreamIndex: 2,
    nodeIndex: 1,
    width: selectWidth,
    dx: -10,
    dy: selectLoc === 'bl' ? 10 : -10
  };

  return {
    kind: kind,
    facing: 'east',
    node: node,
    ports: ports,
    selectWidth: selectWidth,
    delay: delay,
    dataWidth: dataWidth,
    groupWidth: groupWidth,
    selectLoc: selectLoc
  };
}

/**
 * Builds a Priority Encoder ("Priority Encoder") or Bit Selector ("BitSelector")
 * ComponentNode together with its checked canonical-east port definitions.
 * Unknown kinds, fields, ranges or option values throw Error.
 */
export function createPlexerComponent(config: PlexerConfig): Definition {
  if (config === null || config === undefined) {
    throw new Error('Plexer configuration is missing');
  }
  if (typeof config.id !== 'string' || config.id.length === 0) {
    throw new Error('Plexer id must be a non-empty string');
  }
  if (typeof config.kind !== 'string') {
    throw new Error('Plexer kind must be a string');
  }
  checkFacing(config.facing);
  const delay: number = checkDelay(config.delay);
  if (config.kind === 'Priority Encoder') {
    return createPriorityEncoder(config, delay);
  }
  if (config.kind === 'BitSelector') {
    return createBitSelector(config, delay);
  }
  throw new Error('Unsupported plexer kind "' + config.kind + '"');
}
