/**
 * Logisim Mobile - TTL sequential and stateful component factories.
 *
 * Covers the TTL devices requested for the Harmony port:
 * 7474, 7476, 7493, 74107, 74123, 74125, 74161, 74163, 74164, 74165,
 * 74166, 74173, 74175, 74190, 74192, 74193, 74194, 74259, 74273, 74299,
 * 74374, 74377, 74381, 74393, 74390, 74594, 74595, 74670, 744017,
 * 744060 and 744094.
 *
 * Behaviour follows the upstream com.cburch.logisim.std.ttl classes:
 * clock edges, asynchronous clears/presets, counter modes, tri-state output
 * enables, register contents, three-state release to UNKNOWN, and physical
 * pinout (including non-standard VCC/GND positions). All state is owned by
 * the evaluator and survives evaluate() calls.
 *
 * Port definitions follow AbstractTtlGate.updatePorts for the default east
 * facing: physical pins 1..N/2 run along the first edge and N/2+1..N run back
 * along the opposite edge, with unused and power pins omitted. When the
 * VccGndPorts attribute is enabled, GND and VCC are appended as the last two
 * input ports. Output delays follow the upstream TTL delays.
 */

import { ComponentNode, Evaluator, Port } from './ComponentNode';
import { Sig, Value } from './Value';

const TRIG_RISING: number = 0;
const TRIG_FALLING: number = 1;
const TRIG_HIGH: number = 2;
const TRIG_LOW: number = 3;

/** One port description in a TtlSequentialDefinition, in upstream port order. */
export class TtlSequentialPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly inoutNodeIndex: number;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    upstreamIndex: number, nodeIndex: number, inoutNodeIndex: number = -1) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.upstreamIndex = upstreamIndex;
    this.nodeIndex = nodeIndex;
    this.inoutNodeIndex = inoutNodeIndex;
  }
}

/** A built TTL component: node, port descriptions and the live evaluator state. */
export class TtlSequentialDefinition {
  readonly componentName: string;
  readonly node: ComponentNode;
  readonly ports: TtlSequentialPortDefinition[];
  private readonly aliases: Record<string, string>;

  constructor(componentName: string, node: ComponentNode,
    ports: TtlSequentialPortDefinition[], aliases: Record<string, string>) {
    this.componentName = componentName;
    this.node = node;
    this.ports = ports.slice();
    this.aliases = aliases;
  }

  port(name: string): TtlSequentialPortDefinition | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name) {
        return this.ports[i];
      }
    }
    const alias: string | undefined = this.aliases[name];
    if (alias !== undefined) {
      for (let i: number = 0; i < this.ports.length; i++) {
        if (this.ports[i].name === alias) {
          return this.ports[i];
        }
      }
    }
    return null;
  }
}

/* ------------------------------------------------------------------ */
/* Attribute and value helpers                                         */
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

function boolText(raw: string, defaultValue: boolean): boolean {
  const value: string = raw.trim().toLowerCase();
  if (value === 'true' || value === '1' || value === 'yes' || value === 'on') {
    return true;
  }
  if (value === 'false' || value === '0' || value === 'no' || value === 'off') {
    return false;
  }
  return defaultValue;
}

function readBoolAttr(attributes: Record<string, string>, names: string[],
  defaultValue: boolean): boolean {
  for (let i: number = 0; i < names.length; i++) {
    const raw: string | undefined = getAttr(attributes, names[i]);
    if (raw !== undefined) {
      const parsed: boolean = boolText(raw, defaultValue);
      if (parsed !== defaultValue ||
        raw.trim().toLowerCase() === 'true' || raw.trim().toLowerCase() === '1' ||
        raw.trim().toLowerCase() === 'yes' || raw.trim().toLowerCase() === 'on' ||
        raw.trim().toLowerCase() === 'false' || raw.trim().toLowerCase() === '0' ||
        raw.trim().toLowerCase() === 'no' || raw.trim().toLowerCase() === 'off') {
        return parsed;
      }
    }
  }
  return defaultValue;
}

function showPowerAttr(attributes: Record<string, string>): boolean {
  return readBoolAttr(attributes, ['vccgndports', 'vccgnd', 'showvccgnd'], false);
}

function startupUnknown(attributes: Record<string, string>): boolean {
  return readBoolAttr(attributes,
    ['startupunknown', 'memstartunknown', 'startunknown'], false);
}

function initialBit(attributes: Record<string, string>): Value {
  return startupUnknown(attributes) ? Value.UNKNOWN : Value.FALSE;
}

function initialWord(attributes: Record<string, string>, width: number): Value {
  return startupUnknown(attributes) ? Value.unknown(width) : knownWord(width, 0);
}

function readIntAttr(attributes: Record<string, string>, names: string[],
  defaultValue: number): number {
  for (let i: number = 0; i < names.length; i++) {
    const raw: string | undefined = getAttr(attributes, names[i]);
    if (raw !== undefined) {
      const parsed: number = Number(raw.trim());
      if (Number.isFinite(parsed)) {
        return Math.trunc(parsed);
      }
    }
  }
  return defaultValue;
}

function knownWord(width: number, value: number): Value {
  const mask: number = Math.pow(2, width) - 1;
  let v: number = Math.floor(value) % (mask + 1);
  if (v < 0) {
    v += mask + 1;
  }
  const bits: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = Math.floor(v / Math.pow(2, i)) % 2 === 1;
  }
  return Value.known(width, bits);
}

function valueFromBits(bits: Value[]): Value {
  if (bits.length === 0) {
    return Value.NIL;
  }
  if (bits.length === 1) {
    return bits[0];
  }
  const sigs: Sig[] = new Array<Sig>(bits.length);
  for (let i: number = 0; i < bits.length; i++) {
    const b: Value = bits[i];
    if (b.equals(Value.TRUE)) {
      sigs[i] = Sig.ONE;
    } else if (b.equals(Value.FALSE)) {
      sigs[i] = Sig.ZERO;
    } else if (b.equals(Value.UNKNOWN)) {
      sigs[i] = Sig.UNKNOWN;
    } else {
      sigs[i] = Sig.ERROR;
    }
  }
  return Value.create(sigs);
}

function longValue(value: Value): number {
  if (!value.isFullyDefined()) {
    return -1;
  }
  let result: number = 0;
  let factor: number = 1;
  for (let i: number = 0; i < value.width(); i++) {
    if (value.get(i).equals(Value.TRUE)) {
      result += factor;
    }
    factor *= 2;
  }
  return result;
}

function containsBit(value: Value, bit: Value): boolean {
  for (let i: number = 0; i < value.width(); i++) {
    if (value.get(i).equals(bit)) {
      return true;
    }
  }
  return false;
}

function toggleBit(value: Value): Value {
  if (value.equals(Value.TRUE)) {
    return Value.FALSE;
  }
  if (value.equals(Value.FALSE)) {
    return Value.TRUE;
  }
  if (value.equals(Value.ERROR)) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function complementKeepUnknown(value: Value): Value {
  if (value.equals(Value.TRUE)) {
    return Value.FALSE;
  }
  if (value.equals(Value.FALSE)) {
    return Value.TRUE;
  }
  if (value.equals(Value.ERROR)) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function boolValue(high: boolean): Value {
  return high ? Value.TRUE : Value.FALSE;
}

function falseBits(count: number): Value[] {
  return filledBits(count, Value.FALSE);
}

function filledBits(count: number, initial: Value): Value[] {
  const out: Value[] = new Array<Value>(count);
  for (let i: number = 0; i < count; i++) {
    out[i] = initial;
  }
  return out;
}

function copyBits(bits: Value[]): Value[] {
  const out: Value[] = new Array<Value>(bits.length);
  for (let i: number = 0; i < bits.length; i++) {
    out[i] = bits[i];
  }
  return out;
}

function inputAt(inputs: Value[], index: number): Value {
  if (index < 0 || index >= inputs.length) {
    return Value.UNKNOWN;
  }
  return inputs[index];
}

function setOutput(values: Value[], index: number, value: Value): void {
  if (index >= 0 && index < values.length) {
    values[index] = value;
  }
}

/* ------------------------------------------------------------------ */
/* Clock edge/level tracking                                           */
/* ------------------------------------------------------------------ */

class ClockBank {
  private readonly last: Value[] = [];

  constructor(size: number) {
    for (let i: number = 0; i < size; i++) {
      this.last.push(Value.FALSE);
    }
  }

  update(newClock: Value, which: number, trigger: number): boolean {
    if (newClock === null || newClock === undefined || newClock.width() === 0) {
      return false;
    }
    while (this.last.length <= which) {
      this.last.push(Value.FALSE);
    }
    const oldClock: Value = this.last[which];
    this.last[which] = newClock;
    if (trigger === TRIG_FALLING) {
      return oldClock.equals(Value.TRUE) && newClock.equals(Value.FALSE);
    }
    if (trigger === TRIG_HIGH) {
      return newClock.equals(Value.TRUE);
    }
    if (trigger === TRIG_LOW) {
      return newClock.equals(Value.FALSE);
    }
    return oldClock.equals(Value.FALSE) && newClock.equals(Value.TRUE);
  }
}

/** Ring-backed shift register matching upstream ShiftRegisterData indexing. */
class ShiftRing {
  private readonly vs: Value[];
  private pos: number = 0;

  constructor(length: number, initial: Value = Value.FALSE) {
    this.vs = new Array<Value>(length);
    for (let i: number = 0; i < length; i++) {
      this.vs[i] = initial;
    }
  }

  clear(): void {
    for (let i: number = 0; i < this.vs.length; i++) {
      this.vs[i] = Value.FALSE;
    }
    this.pos = 0;
  }

  get(index: number): Value {
    return this.vs[(this.pos + index) % this.vs.length];
  }

  set(index: number, value: Value): void {
    this.vs[(this.pos + index) % this.vs.length] = value;
  }

  pushDown(value: Value): void {
    this.vs[this.pos] = value;
    this.pos = (this.pos + 1) % this.vs.length;
  }

  pushUp(value: Value): void {
    this.pos = (this.pos + this.vs.length - 1) % this.vs.length;
    this.vs[this.pos] = value;
  }
}

/* ------------------------------------------------------------------ */
/* Device configuration and physical pin layout                        */
/* ------------------------------------------------------------------ */

class TtlDeviceConfig {
  readonly name: string;
  readonly pins: number;
  readonly outputPins: number[];
  readonly inoutPins: number[];
  readonly unusedPins: number[];
  readonly vccPin: number;
  readonly gndPin: number;
  readonly height: number;
  readonly outputDelay: number;
  readonly portNames: string[];

  constructor(name: string, pins: number, outputPins: number[], unusedPins: number[],
    vccPin: number, gndPin: number, height: number, outputDelay: number,
    portNames: string[], inoutPins: number[] = []) {
    this.name = name;
    this.pins = pins;
    this.outputPins = outputPins;
    this.inoutPins = inoutPins;
    this.unusedPins = unusedPins;
    this.vccPin = vccPin;
    this.gndPin = gndPin;
    this.height = height;
    this.outputDelay = outputDelay;
    this.portNames = portNames;
  }

  dataPortCount(): number {
    return this.pins - this.unusedPins.length - 2;
  }

  isOutputOnly(physicalPin: number): boolean {
    return this.outputPins.indexOf(physicalPin) >= 0 &&
      this.inoutPins.indexOf(physicalPin) < 0;
  }

  isInout(physicalPin: number): boolean {
    return this.inoutPins.indexOf(physicalPin) >= 0;
  }
}

class PortOffset {
  readonly dx: number;
  readonly dy: number;

  constructor(dx: number, dy: number) {
    this.dx = dx;
    this.dy = dy;
  }
}

function portOffset(cfg: TtlDeviceConfig, physicalPin: number): PortOffset {
  const i: number = physicalPin - 1;
  const half: number = Math.floor(cfg.pins / 2);
  const width: number = cfg.pins * 10;
  if (i < half) {
    return new PortOffset(i * 20 + 10, cfg.height - 30);
  }
  return new PortOffset(width - (i - half) * 20 - 10, -30);
}

function pinToDataIndex(cfg: TtlDeviceConfig, physicalPin: number): number {
  let index: number = 0;
  for (let p: number = 1; p <= cfg.pins; p++) {
    if (cfg.unusedPins.indexOf(p) >= 0) {
      continue;
    }
    if (p === cfg.gndPin || p === cfg.vccPin) {
      continue;
    }
    if (p === physicalPin) {
      return index;
    }
    index++;
  }
  throw new Error('TTL ' + cfg.name + ': physical pin ' + physicalPin + ' is not a port');
}

function pinToInputIndex(cfg: TtlDeviceConfig, physicalPin: number): number {
  let index: number = 0;
  for (let p: number = 1; p <= cfg.pins; p++) {
    if (cfg.unusedPins.indexOf(p) >= 0) {
      continue;
    }
    if (p === cfg.gndPin || p === cfg.vccPin) {
      continue;
    }
    if (cfg.isOutputOnly(p)) {
      continue;
    }
    if (p === physicalPin) {
      return index;
    }
    index++;
  }
  throw new Error('TTL ' + cfg.name + ': physical pin ' + physicalPin + ' is not an input');
}

function configFor(name: string): TtlDeviceConfig {
  if (name === '7474') {
    return new TtlDeviceConfig('7474', 14, [5, 6, 8, 9], [], 14, 7, 60, 8, [
      'nCLR1', 'D1', 'CLK1', 'nPRE1', 'Q1', 'nQ1',
      'nQ2', 'Q2', 'nPRE2', 'CLK2', 'D2', 'nCLR2'
    ]);
  }
  if (name === '7476') {
    return new TtlDeviceConfig('7476', 16, [10, 11, 14, 15], [], 5, 13, 60, 8, [
      'CLK1', 'nPRE1', 'nCLR1', 'J1', 'CLK2', 'nPRE2', 'nCLR2',
      'J2', 'nQ2', 'Q2', 'K2', 'nQ1', 'Q1', 'K1'
    ]);
  }
  if (name === '7493') {
    return new TtlDeviceConfig('7493', 14, [8, 9, 11, 12], [4, 6, 7, 13], 5, 10, 60, 4, [
      'CKB', 'R0_1', 'R0_2', 'QC', 'QB', 'QD', 'QA', 'CKA'
    ]);
  }
  if (name === '74107') {
    return new TtlDeviceConfig('74107', 14, [2, 3, 5, 6], [], 14, 7, 60, 8, [
      '1J', 'n1Q', '1Q', '1K', '2Q', 'n2Q', '2J', '2CP', 'n2R', '2K', '1CP', 'n1R'
    ]);
  }
  if (name === '74123') {
    return new TtlDeviceConfig('74123', 16, [4, 5, 12, 13], [6, 7, 14, 15], 16, 8, 60, 4, [
      '1A', '1B', '1RD', '1Qbar', '2Q', '2A', '2B', '2RD', '2Qbar', '1Q'
    ]);
  }
  if (name === '74125') {
    return new TtlDeviceConfig('74125', 14, [3, 6, 8, 11], [], 14, 7, 60, 1, [
      '1OE', '1A', '1Y', '2OE', '2A', '2Y', '3Y', '3A', '3OE', '4Y', '4A', '4OE'
    ]);
  }
  if (name === '74161' || name === '74163') {
    return new TtlDeviceConfig(name, 16, [11, 12, 13, 14, 15], [], 16, 8, 60, 1, [
      'nCLR', 'CLK', 'A', 'B', 'C', 'D', 'EnP', 'nLOAD', 'EnT',
      'QD', 'QC', 'QB', 'QA', 'RC0'
    ]);
  }
  if (name === '74164') {
    return new TtlDeviceConfig('74164', 14, [3, 4, 5, 6, 10, 11, 12, 13], [], 14, 7, 60, 4, [
      'A', 'B', 'QA', 'QB', 'QC', 'QD', 'CLK', 'CLR', 'QE', 'QF', 'QG', 'QH'
    ]);
  }
  if (name === '74165') {
    return new TtlDeviceConfig('74165', 16, [7, 9], [], 16, 8, 60, 4, [
      'ShLd', 'CLK', 'P4', 'P5', 'P6', 'P7', 'Q7n', 'Q7', 'SER',
      'P0', 'P1', 'P2', 'P3', 'ClkInh'
    ]);
  }
  if (name === '74166') {
    return new TtlDeviceConfig('74166', 16, [13], [], 16, 8, 60, 4, [
      'SER', 'P0', 'P1', 'P2', 'P3', 'ClkInh', 'CLK', 'CLR',
      'P4', 'P5', 'P6', 'Q7', 'P7', 'ShLd'
    ]);
  }
  if (name === '74173') {
    return new TtlDeviceConfig('74173', 16, [3, 4, 5, 6], [], 16, 8, 60, 1, [
      'nM', 'nN', 'Q1', 'Q2', 'Q3', 'Q4', 'CLK', 'nG1', 'nG2',
      'D4', 'D3', 'D2', 'D1', 'CLR'
    ]);
  }
  if (name === '74175') {
    return new TtlDeviceConfig('74175', 16, [2, 3, 6, 7, 10, 11, 14, 15], [], 16, 8, 60, 8, [
      'nCLR', 'Q1', 'nQ1', 'D1', 'D2', 'nQ2', 'Q2', 'CLK',
      'Q3', 'nQ3', 'D3', 'D4', 'nQ4', 'Q4'
    ]);
  }
  if (name === '74190') {
    return new TtlDeviceConfig('74190', 16, [2, 3, 6, 7, 12, 13], [], 16, 8, 60, 1, [
      'D1', 'Q1', 'Q0', 'nCE', 'DU', 'Q2', 'Q3', 'D3', 'D2', 'nPL',
      'TC', 'nRC', 'CP', 'D0'
    ]);
  }
  if (name === '74192' || name === '74193') {
    return new TtlDeviceConfig(name, 16, [2, 3, 6, 7, 12, 13], [], 16, 8, 60, 4, [
      'B', 'QB', 'QA', 'DOWN', 'UP', 'QC', 'QD', 'D', 'C',
      'LOAD', 'CARRY', 'BORROW', 'CLEAR', 'A'
    ]);
  }
  if (name === '74194') {
    return new TtlDeviceConfig('74194', 16, [15, 14, 13, 12], [], 16, 8, 60, 1, [
      'MR', 'DSR', 'D0', 'D1', 'D2', 'D3', 'DSL', 'S0', 'S1', 'CP',
      'Q3', 'Q2', 'Q1', 'Q0'
    ]);
  }
  if (name === '74259') {
    return new TtlDeviceConfig('74259', 16, [4, 5, 6, 7, 9, 10, 11, 12], [], 16, 8, 60, 1, [
      'A0', 'A1', 'A2', 'Q0', 'Q1', 'Q2', 'Q3', 'Q4', 'Q5', 'Q6', 'Q7',
      'D', 'LE', 'MR'
    ]);
  }
  if (name === '74273') {
    return new TtlDeviceConfig('74273', 20, [2, 5, 6, 9, 12, 15, 16, 19], [],
      20, 10, 80, 8, [
        'nCLR', 'Q1', 'D1', 'D2', 'Q2', 'Q3', 'D3', 'D4', 'Q4', 'CLK',
        'Q5', 'D5', 'D6', 'Q6', 'Q7', 'D7', 'D8', 'Q8'
      ]);
  }
  if (name === '74299') {
    return new TtlDeviceConfig('74299', 20,
      [4, 5, 6, 7, 8, 13, 14, 15, 16, 17], [], 20, 10, 60, 1, [
        'S0', 'nOE1', 'nOE2', 'IOG', 'IOE', 'IOC', 'IOA', 'QA', 'nCLR',
        'SR', 'CLK', 'IOB', 'IOD', 'IOF', 'IOH', 'QH', 'SL', 'S1'
      ], [4, 5, 6, 7, 13, 14, 15, 16]);
  }
  if (name === '74374') {
    return new TtlDeviceConfig('74374', 20, [2, 5, 6, 9, 12, 15, 16, 19], [],
      20, 10, 60, 1, [
        'nOE', 'Q1', 'D1', 'D2', 'Q2', 'Q3', 'D3', 'D4',
        'Q4', 'CLK', 'Q5', 'D5', 'D6', 'Q6', 'Q7', 'D7', 'D8', 'Q8'
      ]);
  }
  if (name === '74377') {
    return new TtlDeviceConfig('74377', 20, [2, 5, 6, 9, 12, 15, 16, 19], [],
      20, 10, 80, 8, [
        'nCLKen', 'Q1', 'D1', 'D2', 'Q2', 'Q3', 'D3', 'D4', 'Q4', 'CLK',
        'Q5', 'D5', 'D6', 'Q6', 'Q7', 'D7', 'D8', 'Q8'
      ]);
  }
  if (name === '74381') {
    return new TtlDeviceConfig('74381', 20, [8, 9, 11, 12, 13, 14], [],
      20, 10, 60, 1, [
        'A1', 'B1', 'A0', 'B0', 'S0', 'S1', 'S2', 'F0', 'F1',
        'F2', 'F3', 'Gn', 'Pn', 'Ci', 'B3', 'A3', 'B2', 'A2'
      ]);
  }
  if (name === '74393') {
    return new TtlDeviceConfig('74393', 14, [3, 4, 5, 6, 8, 9, 10, 11], [],
      14, 7, 60, 4, [
        '1CP', '1MR', '1Q0', '1Q1', '1Q2', '1Q3',
        '2Q3', '2Q2', '2Q1', '2Q0', '2MR', '2CP'
      ]);
  }
  if (name === '74390') {
    return new TtlDeviceConfig('74390', 16, [3, 5, 6, 7, 9, 10, 11, 13], [],
      16, 8, 60, 4, [
        '1CP0', '1MR', '1Q0', '1CP1', '1Q1', '1Q2', '1Q3',
        '2Q3', '2Q2', '2Q1', '2CP1', '2Q0', '2MR', '2CP0'
      ]);
  }
  if (name === '74594') {
    return new TtlDeviceConfig('74594', 16, [1, 2, 3, 4, 5, 6, 7, 9, 15], [],
      16, 8, 60, 1, [
        'QB', 'QC', 'QD', 'QE', 'QF', 'QG', 'QH', 'QHP', 'nSRCLR',
        'SRCLK', 'RCLK', 'nRCLR', 'SER', 'QA'
      ]);
  }
  if (name === '74595') {
    return new TtlDeviceConfig('74595', 16, [1, 2, 3, 4, 5, 6, 7, 9, 15], [],
      16, 8, 60, 1, [
        'QB', 'QC', 'QD', 'QE', 'QF', 'QG', 'QH', 'QHP', 'nSRCLR',
        'SRCLK', 'RCLK', 'nOE', 'SER', 'QA'
      ]);
  }
  if (name === '74670') {
    return new TtlDeviceConfig('74670', 16, [10, 9, 7, 6], [], 16, 8, 60, 1, [
      'D2', 'D3', 'D4', 'RA1', 'RA0', 'Q4', 'Q3',
      'Q2', 'Q1', 'nOE', 'nWE', 'WA1', 'WA0', 'D1'
    ]);
  }
  if (name === '744017') {
    return new TtlDeviceConfig('744017', 16,
      [1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12], [], 16, 8, 60, 4, [
        'Q5', 'Q1', 'Q0', 'Q2', 'Q6', 'Q7', 'Q3', 'Q8', 'Q4', 'Q9',
        'Q5_9', 'CP1', 'CP0', 'MR'
      ]);
  }
  if (name === '744060') {
    return new TtlDeviceConfig('744060', 16,
      [1, 2, 3, 4, 5, 6, 7, 13, 14, 15], [9, 10], 16, 8, 60, 4, [
        'Q12', 'Q13', 'Q14', 'Q6', 'Q5', 'Q7', 'Q4', 'RS', 'MR',
        'Q9', 'Q8', 'Q10'
      ]);
  }
  if (name === '744094') {
    return new TtlDeviceConfig('744094', 16,
      [4, 5, 6, 7, 9, 10, 11, 12, 13, 14], [], 16, 8, 60, 1, [
        'STR', 'D', 'CP', 'QP0', 'QP1', 'QP2', 'QP3',
        'QS1', 'QS2', 'QP7', 'QP6', 'QP5', 'QP4', 'OE'
      ]);
  }
  throw new Error('Unsupported TTL sequential component "' + name + '"');
}

/* ------------------------------------------------------------------ */
/* Behaviour interface and implementations                             */
/* ------------------------------------------------------------------ */

interface TtlBehavior {
  compute(inputs: Value[]): Value[];
}

function logicalArray(cfg: TtlDeviceConfig): Value[] {
  return falseBits(cfg.dataPortCount());
}

class Ttl7474Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(2, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const trig1: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 3)),
      0, TRIG_RISING);
    const trig2: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 11)),
      1, TRIG_RISING);
    let q1: Value = this.bits[0];
    let q2: Value = this.bits[1];
    const clr1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 1));
    const pre1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 4));
    const clr2: Value = inputAt(inputs, pinToInputIndex(this.cfg, 13));
    const pre2: Value = inputAt(inputs, pinToInputIndex(this.cfg, 10));
    if (clr1.equals(Value.FALSE) && pre1.equals(Value.FALSE)) {
      q1 = Value.UNKNOWN;
    } else if (clr1.equals(Value.FALSE)) {
      q1 = Value.FALSE;
    } else if (pre1.equals(Value.FALSE)) {
      q1 = Value.TRUE;
    } else if (trig1) {
      q1 = inputAt(inputs, pinToInputIndex(this.cfg, 2));
    }
    if (clr2.equals(Value.FALSE) && pre2.equals(Value.FALSE)) {
      q2 = Value.UNKNOWN;
    } else if (clr2.equals(Value.FALSE)) {
      q2 = Value.FALSE;
    } else if (pre2.equals(Value.FALSE)) {
      q2 = Value.TRUE;
    } else if (trig2) {
      q2 = inputAt(inputs, pinToInputIndex(this.cfg, 12));
    }
    this.bits[0] = q1;
    this.bits[1] = q2;
    setOutput(out, pinToDataIndex(this.cfg, 5), q1);
    setOutput(out, pinToDataIndex(this.cfg, 6), q1.not());
    setOutput(out, pinToDataIndex(this.cfg, 8), q2.not());
    setOutput(out, pinToDataIndex(this.cfg, 9), q2);
    return out;
  }
}

class Ttl7476Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(2, initial);
  }

  private nextHalf(current: Value, pre: Value, clr: Value, trig: boolean,
    j: Value, k: Value): Value {
    if (pre.equals(Value.FALSE) && clr.equals(Value.FALSE)) {
      return Value.UNKNOWN;
    }
    if (pre.equals(Value.FALSE)) {
      return Value.TRUE;
    }
    if (clr.equals(Value.FALSE)) {
      return Value.FALSE;
    }
    if (trig) {
      if (j.equals(Value.TRUE) && k.equals(Value.TRUE)) {
        return current.not();
      }
      if (j.equals(Value.TRUE) && k.equals(Value.FALSE)) {
        return Value.TRUE;
      }
      if (j.equals(Value.FALSE) && k.equals(Value.TRUE)) {
        return Value.FALSE;
      }
    }
    return current;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const trig1: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 1)),
      0, TRIG_FALLING);
    const trig2: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 6)),
      1, TRIG_FALLING);
    const q1: Value = this.nextHalf(this.bits[0],
      inputAt(inputs, pinToInputIndex(this.cfg, 2)),
      inputAt(inputs, pinToInputIndex(this.cfg, 3)), trig1,
      inputAt(inputs, pinToInputIndex(this.cfg, 4)),
      inputAt(inputs, pinToInputIndex(this.cfg, 16)));
    const q2: Value = this.nextHalf(this.bits[1],
      inputAt(inputs, pinToInputIndex(this.cfg, 7)),
      inputAt(inputs, pinToInputIndex(this.cfg, 8)), trig2,
      inputAt(inputs, pinToInputIndex(this.cfg, 9)),
      inputAt(inputs, pinToInputIndex(this.cfg, 12)));
    this.bits[0] = q1;
    this.bits[1] = q2;
    setOutput(out, pinToDataIndex(this.cfg, 10), q2.not());
    setOutput(out, pinToDataIndex(this.cfg, 11), q2);
    setOutput(out, pinToDataIndex(this.cfg, 14), q1.not());
    setOutput(out, pinToDataIndex(this.cfg, 15), q1);
    return out;
  }
}

class Ttl7493Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(4, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clockA: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 14)),
      0, TRIG_FALLING);
    const clockB: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 1)),
      1, TRIG_FALLING);
    const r1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 2));
    const r2: Value = inputAt(inputs, pinToInputIndex(this.cfg, 3));
    if (r1.equals(Value.TRUE) && r2.equals(Value.TRUE)) {
      for (let i: number = 0; i < 4; i++) {
        this.bits[i] = Value.FALSE;
      }
    } else {
      if (clockA) {
        this.bits[0] = this.bits[0].not();
      }
      if (clockB) {
        let carry: Value = Value.TRUE;
        for (let i: number = 1; i < 4; i++) {
          const oldValue: Value = this.bits[i];
          this.bits[i] = oldValue.xor(carry);
          carry = oldValue.and(carry);
        }
      }
    }
    setOutput(out, pinToDataIndex(this.cfg, 12), this.bits[0]);
    setOutput(out, pinToDataIndex(this.cfg, 9), this.bits[1]);
    setOutput(out, pinToDataIndex(this.cfg, 8), this.bits[2]);
    setOutput(out, pinToDataIndex(this.cfg, 11), this.bits[3]);
    return out;
  }
}

class Ttl74107Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(2, initial);
  }

  private levels(bit: Value): boolean[] {
    if (bit.equals(Value.TRUE)) {
      return [true];
    }
    if (bit.equals(Value.FALSE)) {
      return [false];
    }
    return [false, true];
  }

  private definedNext(current: Value, jHigh: boolean, kHigh: boolean): Value {
    if (jHigh && kHigh) {
      return complementKeepUnknown(current);
    }
    if (jHigh) {
      return Value.TRUE;
    }
    if (kHigh) {
      return Value.FALSE;
    }
    return current;
  }

  private nextBit(current: Value, j: Value, k: Value): Value {
    const jLevels: boolean[] = this.levels(j);
    const kLevels: boolean[] = this.levels(k);
    const agreed: Value = this.definedNext(current, jLevels[0], kLevels[0]);
    for (let a: number = 0; a < jLevels.length; a++) {
      for (let b: number = 0; b < kLevels.length; b++) {
        const other: Value = this.definedNext(current, jLevels[a], kLevels[b]);
        if (!other.equals(agreed)) {
          return (j.equals(Value.ERROR) || k.equals(Value.ERROR)) ? Value.ERROR : Value.UNKNOWN;
        }
      }
    }
    return agreed;
  }

  private nextState(current: Value, reset: Value, edge: boolean, j: Value, k: Value): Value {
    if (reset.equals(Value.FALSE)) {
      return Value.FALSE;
    }
    if (reset.equals(Value.ERROR)) {
      return Value.ERROR;
    }
    if (!reset.equals(Value.TRUE)) {
      return Value.UNKNOWN;
    }
    if (!edge) {
      return current;
    }
    return this.nextBit(current, j, k);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const edge1: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 12)),
      0, TRIG_FALLING);
    const edge2: boolean = this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 9)),
      1, TRIG_FALLING);
    const q1: Value = this.nextState(this.bits[0],
      inputAt(inputs, pinToInputIndex(this.cfg, 13)), edge1,
      inputAt(inputs, pinToInputIndex(this.cfg, 1)),
      inputAt(inputs, pinToInputIndex(this.cfg, 4)));
    const q2: Value = this.nextState(this.bits[1],
      inputAt(inputs, pinToInputIndex(this.cfg, 10)), edge2,
      inputAt(inputs, pinToInputIndex(this.cfg, 8)),
      inputAt(inputs, pinToInputIndex(this.cfg, 11)));
    this.bits[0] = q1;
    this.bits[1] = q2;
    setOutput(out, pinToDataIndex(this.cfg, 3), q1);
    setOutput(out, pinToDataIndex(this.cfg, 2), complementKeepUnknown(q1));
    setOutput(out, pinToDataIndex(this.cfg, 5), q2);
    setOutput(out, pinToDataIndex(this.cfg, 6), complementKeepUnknown(q2));
    return out;
  }
}

class HalfState {
  inputA: Value = Value.UNKNOWN;
  inputB: Value = Value.UNKNOWN;
  reset: Value = Value.UNKNOWN;
  active: boolean = false;
  frozen: boolean = false;
  endsAt: number = 0;
  remaining: number = 1;
}

class Ttl74123Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly halves: HalfState[] = [new HalfState(), new HalfState()];
  private readonly widths: number[] = [1, 1];
  private now: number = 0;
  private readonly aPins: number[] = [1, 9];
  private readonly bPins: number[] = [2, 10];
  private readonly rdPins: number[] = [3, 11];
  private readonly qPins: number[] = [13, 5];
  private readonly qbarPins: number[] = [4, 12];

  constructor(cfg: TtlDeviceConfig, rext1: number, cext1: number,
    rext2: number, cext2: number) {
    this.cfg = cfg;
    this.widths[0] = Ttl74123Behavior.widthMs(rext1, cext1);
    this.widths[1] = Ttl74123Behavior.widthMs(rext2, cext2);
  }

  private static widthMs(rextKOhm: number, cextPf: number): number {
    let nanos: number = Math.round(0.45 * rextKOhm * cextPf);
    if (nanos < 1) {
      nanos = 1;
    }
    return nanos / 1000000;
  }

  private triggered(section: HalfState, inputA: Value, inputB: Value, reset: Value): boolean {
    const risingB: boolean = section.inputB.equals(Value.FALSE) && inputB.equals(Value.TRUE) &&
      inputA.equals(Value.FALSE);
    const fallingA: boolean = section.inputA.equals(Value.TRUE) && inputA.equals(Value.FALSE) &&
      inputB.equals(Value.TRUE);
    const risingReset: boolean = section.reset.equals(Value.FALSE) && reset.equals(Value.TRUE) &&
      inputA.equals(Value.FALSE) && inputB.equals(Value.TRUE);
    return risingB || fallingA || risingReset;
  }

  private start(section: HalfState, widthMsValue: number): void {
    section.active = true;
    section.remaining = widthMsValue;
    section.frozen = false;
    section.endsAt = this.now + widthMsValue;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    this.now = Date.now();
    for (let half: number = 0; half < 2; half++) {
      const section: HalfState = this.halves[half];
      if (section.active && !section.frozen && this.now >= section.endsAt) {
        section.active = false;
      }
    }
    for (let half: number = 0; half < 2; half++) {
      const section: HalfState = this.halves[half];
      const a: Value = inputAt(inputs, pinToInputIndex(this.cfg, this.aPins[half]));
      const b: Value = inputAt(inputs, pinToInputIndex(this.cfg, this.bPins[half]));
      const rd: Value = inputAt(inputs, pinToInputIndex(this.cfg, this.rdPins[half]));
      if (rd.equals(Value.FALSE)) {
        section.active = false;
        section.frozen = false;
      } else if (rd.equals(Value.TRUE) && this.triggered(section, a, b, rd)) {
        this.start(section, this.widths[half]);
      }
      section.inputA = a;
      section.inputB = b;
      section.reset = rd;
      setOutput(out, pinToDataIndex(this.cfg, this.qPins[half]),
        boolValue(section.active));
      setOutput(out, pinToDataIndex(this.cfg, this.qbarPins[half]),
        boolValue(!section.active));
    }
    return out;
  }
}

class Ttl74125Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;

  constructor(cfg: TtlDeviceConfig) {
    this.cfg = cfg;
  }

  private drive(out: Value[], inputs: Value[], enPin: number, dataPin: number,
    outPin: number): void {
    const enabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, enPin)).equals(Value.TRUE);
    setOutput(out, pinToDataIndex(this.cfg, outPin), enabled ? Value.UNKNOWN :
      inputAt(inputs, pinToInputIndex(this.cfg, dataPin)));
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    this.drive(out, inputs, 1, 2, 3);
    this.drive(out, inputs, 4, 5, 6);
    this.drive(out, inputs, 10, 9, 8);
    this.drive(out, inputs, 13, 12, 11);
    return out;
  }
}

class Ttl74161Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private readonly synchronousClear: boolean;
  private word: Value;

  constructor(cfg: TtlDeviceConfig, synchronousClear: boolean, initial: Value) {
    this.cfg = cfg;
    this.synchronousClear = synchronousClear;
    this.word = initial;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clk: Value = inputAt(inputs, pinToInputIndex(this.cfg, 2));
    const triggered: boolean = this.clocks.update(clk, 0, TRIG_RISING);
    let counter: number = longValue(this.word);
    const nClear: number = longValue(inputAt(inputs, pinToInputIndex(this.cfg, 1)));
    const nLoad: number = longValue(inputAt(inputs, pinToInputIndex(this.cfg, 9)));
    const enpAndEnt: Value = inputAt(inputs, pinToInputIndex(this.cfg, 7))
      .and(inputAt(inputs, pinToInputIndex(this.cfg, 10)));
    if (!this.synchronousClear) {
      if (nClear === 0) {
        counter = 0;
      } else if (triggered) {
        if (nLoad === 0) {
          counter = longValue(inputAt(inputs, pinToInputIndex(this.cfg, 3))) +
            (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 4))) * 2) +
            (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 5))) * 4) +
            (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 6))) * 8);
        } else if (longValue(enpAndEnt) === 1) {
          counter++;
          if (counter > 15) {
            counter = 0;
          }
        }
      }
    } else if (triggered) {
      if (nClear === 0) {
        counter = 0;
      } else if (nLoad === 0) {
        counter = longValue(inputAt(inputs, pinToInputIndex(this.cfg, 3))) +
          (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 4))) * 2) +
          (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 5))) * 4) +
          (longValue(inputAt(inputs, pinToInputIndex(this.cfg, 6))) * 8);
      } else if (longValue(enpAndEnt) === 1) {
        counter = (counter + 1) & 15;
      }
    }
    this.word = knownWord(4, counter);
    const qa: Value = this.word.get(0);
    const qb: Value = this.word.get(1);
    const qc: Value = this.word.get(2);
    const qd: Value = this.word.get(3);
    setOutput(out, pinToDataIndex(this.cfg, 14), qa);
    setOutput(out, pinToDataIndex(this.cfg, 13), qb);
    setOutput(out, pinToDataIndex(this.cfg, 12), qc);
    setOutput(out, pinToDataIndex(this.cfg, 11), qd);
    const rc: Value = inputAt(inputs, pinToInputIndex(this.cfg, 10))
      .and(qa).and(qb).and(qc).and(qd);
    setOutput(out, pinToDataIndex(this.cfg, 15), rc);
    return out;
  }
}

class Ttl74164Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clk: Value = inputAt(inputs, pinToInputIndex(this.cfg, 8));
    const triggered: boolean = this.clocks.update(clk, 0, TRIG_RISING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 9)).equals(Value.FALSE)) {
      this.bits = falseBits(8);
    } else if (triggered) {
      const old: Value[] = copyBits(this.bits);
      const next: Value[] = falseBits(8);
      const a: Value = inputAt(inputs, pinToInputIndex(this.cfg, 1));
      const b: Value = inputAt(inputs, pinToInputIndex(this.cfg, 2));
      next[0] = (a.equals(Value.TRUE) && b.equals(Value.TRUE)) ? Value.TRUE : Value.FALSE;
      for (let i: number = 1; i < 8; i++) {
        next[i] = old[i - 1];
      }
      this.bits = next;
    }
    const outPins: number[] = [3, 4, 5, 6, 10, 11, 12, 13];
    for (let i: number = 0; i < 8; i++) {
      setOutput(out, pinToDataIndex(this.cfg, outPins[i]), this.bits[i]);
    }
    return out;
  }
}

class Ttl74165Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private readonly ring: ShiftRing;

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.ring = new ShiftRing(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clk: Value = inputAt(inputs, pinToInputIndex(this.cfg, 2));
    const triggered: boolean = this.clocks.update(clk, 0, TRIG_RISING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.FALSE)) {
      this.ring.clear();
      const loadPins: number[] = [6, 5, 4, 3, 14, 13, 12, 11];
      for (let i: number = 0; i < loadPins.length; i++) {
        this.ring.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, loadPins[i])));
      }
    } else if (triggered &&
      inputAt(inputs, pinToInputIndex(this.cfg, 15)).equals(Value.FALSE)) {
      this.ring.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, 10)));
    }
    const q7: Value = this.ring.get(0);
    setOutput(out, pinToDataIndex(this.cfg, 7), q7.not());
    setOutput(out, pinToDataIndex(this.cfg, 9), q7);
    return out;
  }
}

class Ttl74166Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private readonly ring: ShiftRing;

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.ring = new ShiftRing(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clk: Value = inputAt(inputs, pinToInputIndex(this.cfg, 7));
    const triggered: boolean = this.clocks.update(clk, 0, TRIG_RISING);
    const clear: Value = inputAt(inputs, pinToInputIndex(this.cfg, 9));
    const inhibit: Value = inputAt(inputs, pinToInputIndex(this.cfg, 6));
    const shiftLoad: Value = inputAt(inputs, pinToInputIndex(this.cfg, 15));
    if (clear.equals(Value.FALSE)) {
      this.ring.clear();
    } else if (triggered && !inhibit.equals(Value.TRUE)) {
      if (shiftLoad.equals(Value.FALSE)) {
        this.ring.clear();
        const loadPins: number[] = [14, 12, 11, 10, 5, 4, 3, 2];
        for (let i: number = 0; i < loadPins.length; i++) {
          this.ring.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, loadPins[i])));
        }
      } else if (shiftLoad.equals(Value.TRUE)) {
        this.ring.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, 1)));
      }
    }
    setOutput(out, pinToDataIndex(this.cfg, 13), this.ring.get(0));
    return out;
  }
}

class Ttl74173Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(4, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const triggered: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 7)), 0, TRIG_RISING);
    const clear: Value = inputAt(inputs, pinToInputIndex(this.cfg, 15));
    const ng1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 9));
    const ng2: Value = inputAt(inputs, pinToInputIndex(this.cfg, 10));
    if (clear.equals(Value.TRUE)) {
      this.bits = falseBits(4);
    } else if (ng1.equals(Value.FALSE) && ng2.equals(Value.FALSE) && triggered) {
      const dataPins: number[] = [11, 12, 13, 14];
      for (let i: number = 0; i < 4; i++) {
        this.bits[i] = inputAt(inputs, pinToInputIndex(this.cfg, dataPins[i]));
      }
    }
    const enabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.FALSE) &&
      inputAt(inputs, pinToInputIndex(this.cfg, 2)).equals(Value.FALSE);
    const outPins: number[] = [6, 5, 4, 3];
    for (let i: number = 0; i < 4; i++) {
      setOutput(out, pinToDataIndex(this.cfg, outPins[i]),
        enabled ? this.bits[i] : Value.UNKNOWN);
    }
    return out;
  }
}

class Ttl74175Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(4, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const triggered: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 9)), 0, TRIG_RISING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.FALSE)) {
      this.bits = falseBits(4);
    } else if (triggered) {
      const dataPins: number[] = [4, 5, 12, 13];
      for (let i: number = 0; i < 4; i++) {
        this.bits[i] = inputAt(inputs, pinToInputIndex(this.cfg, dataPins[i]));
      }
    }
    setOutput(out, pinToDataIndex(this.cfg, 2), this.bits[0]);
    setOutput(out, pinToDataIndex(this.cfg, 3), this.bits[0].not());
    setOutput(out, pinToDataIndex(this.cfg, 7), this.bits[1]);
    setOutput(out, pinToDataIndex(this.cfg, 6), this.bits[1].not());
    setOutput(out, pinToDataIndex(this.cfg, 10), this.bits[2]);
    setOutput(out, pinToDataIndex(this.cfg, 11), this.bits[2].not());
    setOutput(out, pinToDataIndex(this.cfg, 15), this.bits[3]);
    setOutput(out, pinToDataIndex(this.cfg, 14), this.bits[3].not());
    return out;
  }
}

class ChoiceBits {
  private readonly bits: Value[] = [];
  private readonly conflict: boolean[] = [];
  private sawError: boolean = false;
  private hasValue: boolean = false;

  constructor(width: number) {
    for (let i: number = 0; i < width; i++) {
      this.bits.push(Value.FALSE);
      this.conflict.push(false);
    }
  }

  accept(mask: number, error: boolean): void {
    this.sawError = this.sawError || error;
    if (!this.hasValue) {
      this.hasValue = true;
      for (let i: number = 0; i < this.bits.length; i++) {
        this.bits[i] = ((Math.floor(mask / Math.pow(2, i)) % 2) === 1) ?
          Value.TRUE : Value.FALSE;
      }
      return;
    }
    for (let i: number = 0; i < this.bits.length; i++) {
      const bit: Value = ((Math.floor(mask / Math.pow(2, i)) % 2) === 1) ?
        Value.TRUE : Value.FALSE;
      if (!this.bits[i].equals(bit)) {
        this.conflict[i] = true;
      }
    }
  }

  value(): Value {
    if (!this.hasValue) {
      return Value.unknown(this.bits.length);
    }
    const result: Value[] = new Array<Value>(this.bits.length);
    for (let i: number = 0; i < this.bits.length; i++) {
      if (this.conflict[i]) {
        result[i] = this.sawError ? Value.ERROR : Value.UNKNOWN;
      } else {
        result[i] = this.bits[i];
      }
    }
    return valueFromBits(result);
  }
}

class Ttl74190Behavior implements TtlBehavior {
  private static readonly COUNT_UP: number[] =
    [1, 2, 3, 4, 5, 6, 7, 8, 9, 0, 9, 4, 9, 0, 9, 0];
  private static readonly COUNT_DOWN: number[] =
    [9, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 3, 4, 5, 6];

  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private word: Value;

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.word = initial;
  }

  private nextCount(code: number, down: boolean): number {
    const index: number = code & 15;
    return down ? Ttl74190Behavior.COUNT_DOWN[index] : Ttl74190Behavior.COUNT_UP[index];
  }

  private accepts(sources: Value[], mask: number): boolean {
    for (let index: number = 0; index < sources.length; index++) {
      const actual: Value = sources[index];
      const high: boolean = ((Math.floor(mask / Math.pow(2, index)) % 2) === 1);
      if (actual.equals(Value.TRUE) && !high) {
        return false;
      }
      if (actual.equals(Value.FALSE) && high) {
        return false;
      }
    }
    return true;
  }

  private errorIn(sources: Value[]): boolean {
    for (let i: number = 0; i < sources.length; i++) {
      if (sources[i].equals(Value.ERROR)) {
        return true;
      }
    }
    return false;
  }

  private resolveCount(stored: Value, triggered: boolean, loadPin: Value,
    enablePin: Value, direction: Value, data0: Value, data1: Value,
    data2: Value, data3: Value): Value {
    const sources: Value[] = [
      loadPin, enablePin, direction, data0, data1, data2, data3,
      stored.get(0), stored.get(1), stored.get(2), stored.get(3)
    ];
    const choice: ChoiceBits = new ChoiceBits(4);
    for (let mask: number = 0; mask < 2048; mask++) {
      if (!this.accepts(sources, mask)) {
        continue;
      }
      const loadHigh: boolean = (mask & 1) !== 0;
      const counting: boolean = triggered && (mask & 2) === 0;
      const down: boolean = (mask & 4) !== 0;
      const data: number = Math.floor(mask / 8) & 15;
      const current: number = Math.floor(mask / 128) & 15;
      let next: number;
      if (!loadHigh) {
        next = data;
      } else if (counting) {
        next = this.nextCount(current, down);
      } else {
        next = current;
      }
      choice.accept(next, this.errorIn(sources));
    }
    return choice.value();
  }

  private resolveFlags(count: Value, enablePin: Value, direction: Value,
    clock: Value): Value {
    const sources: Value[] = [
      enablePin, direction, clock,
      count.get(0), count.get(1), count.get(2), count.get(3)
    ];
    const choice: ChoiceBits = new ChoiceBits(2);
    for (let mask: number = 0; mask < 128; mask++) {
      if (!this.accepts(sources, mask)) {
        continue;
      }
      const enabled: boolean = (mask & 1) === 0;
      const down: boolean = (mask & 2) !== 0;
      const clockHigh: boolean = (mask & 4) !== 0;
      const code: number = Math.floor(mask / 8) & 15;
      const terminal: boolean = down ? code === 0 : (code & 9) === 9;
      const rippleHigh: boolean = !(terminal && enabled && !clockHigh);
      choice.accept((terminal ? 1 : 0) | (rippleHigh ? 2 : 0), this.errorIn(sources));
    }
    return choice.value();
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clock: Value = inputAt(inputs, pinToInputIndex(this.cfg, 14));
    const triggered: boolean = this.clocks.update(clock, 0, TRIG_RISING);
    const count: Value = this.resolveCount(
      this.word, triggered,
      inputAt(inputs, pinToInputIndex(this.cfg, 11)),
      inputAt(inputs, pinToInputIndex(this.cfg, 4)),
      inputAt(inputs, pinToInputIndex(this.cfg, 5)),
      inputAt(inputs, pinToInputIndex(this.cfg, 15)),
      inputAt(inputs, pinToInputIndex(this.cfg, 1)),
      inputAt(inputs, pinToInputIndex(this.cfg, 10)),
      inputAt(inputs, pinToInputIndex(this.cfg, 9)));
    this.word = count;
    const flags: Value = this.resolveFlags(count,
      inputAt(inputs, pinToInputIndex(this.cfg, 4)),
      inputAt(inputs, pinToInputIndex(this.cfg, 5)), clock);
    setOutput(out, pinToDataIndex(this.cfg, 3), count.get(0));
    setOutput(out, pinToDataIndex(this.cfg, 2), count.get(1));
    setOutput(out, pinToDataIndex(this.cfg, 6), count.get(2));
    setOutput(out, pinToDataIndex(this.cfg, 7), count.get(3));
    setOutput(out, pinToDataIndex(this.cfg, 12), flags.get(0));
    setOutput(out, pinToDataIndex(this.cfg, 13), flags.get(1));
    return out;
  }
}

class Ttl74192Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly maxVal: number;
  private word: Value;
  private downPrev: Value = Value.FALSE;
  private upPrev: Value = Value.FALSE;
  private carry: Value = Value.TRUE;
  private borrow: Value = Value.TRUE;

  constructor(cfg: TtlDeviceConfig, maxVal: number, initial: Value) {
    this.cfg = cfg;
    this.maxVal = maxVal;
    this.word = initial;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    let carry: Value = Value.TRUE;
    let borrow: Value = Value.TRUE;
    let counter: number = longValue(this.word);
    const downPrev: Value = this.downPrev;
    const upPrev: Value = this.upPrev;
    const downCur: Value = inputAt(inputs, pinToInputIndex(this.cfg, 4));
    const upCur: Value = inputAt(inputs, pinToInputIndex(this.cfg, 5));
    const downFalling: boolean = downPrev.equals(Value.TRUE) && downCur.equals(Value.FALSE);
    const downRising: boolean = downPrev.equals(Value.FALSE) && downCur.equals(Value.TRUE);
    const upFalling: boolean = upPrev.equals(Value.TRUE) && upCur.equals(Value.FALSE);
    const upRising: boolean = upPrev.equals(Value.FALSE) && upCur.equals(Value.TRUE);
    const downUnchangedHigh: boolean = downPrev.equals(Value.TRUE) && downCur.equals(Value.TRUE);
    const upUnchangedHigh: boolean = upPrev.equals(Value.TRUE) && upCur.equals(Value.TRUE);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 14)).equals(Value.TRUE)) {
      counter = 0;
    } else if (inputAt(inputs, pinToInputIndex(this.cfg, 11)).equals(Value.FALSE)) {
      let inputValue: number = longValue(inputAt(inputs, pinToInputIndex(this.cfg, 15)));
      inputValue += longValue(inputAt(inputs, pinToInputIndex(this.cfg, 1))) * 2;
      inputValue += longValue(inputAt(inputs, pinToInputIndex(this.cfg, 10))) * 4;
      inputValue += longValue(inputAt(inputs, pinToInputIndex(this.cfg, 9))) * 8;
      counter = inputValue > this.maxVal ? 0 : inputValue;
    } else if (downRising && upUnchangedHigh) {
      counter--;
      if (counter < 0) {
        counter = this.maxVal;
      }
    } else if (upRising && downUnchangedHigh) {
      counter++;
      if (counter > this.maxVal) {
        counter = 0;
      }
    } else if (upFalling && downUnchangedHigh) {
      if (counter === this.maxVal) {
        carry = Value.FALSE;
      }
    } else if (downFalling && upUnchangedHigh) {
      if (counter === 0) {
        borrow = Value.FALSE;
      }
    } else {
      carry = this.carry;
      borrow = this.borrow;
    }
    this.word = knownWord(4, counter);
    this.downPrev = downCur;
    this.upPrev = upCur;
    this.carry = carry;
    this.borrow = borrow;
    setOutput(out, pinToDataIndex(this.cfg, 3), this.word.get(0));
    setOutput(out, pinToDataIndex(this.cfg, 2), this.word.get(1));
    setOutput(out, pinToDataIndex(this.cfg, 6), this.word.get(2));
    setOutput(out, pinToDataIndex(this.cfg, 7), this.word.get(3));
    setOutput(out, pinToDataIndex(this.cfg, 12), carry);
    setOutput(out, pinToDataIndex(this.cfg, 13), borrow);
    return out;
  }
}

class Ttl74194Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private readonly data: ShiftRing;

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.data = new ShiftRing(4, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const triggered: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 11)), 0, TRIG_RISING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.FALSE)) {
      this.data.clear();
    } else if (triggered) {
      const s1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 10));
      const s0: Value = inputAt(inputs, pinToInputIndex(this.cfg, 9));
      const mode: number = (s1.equals(Value.TRUE) ? 2 : 0) +
        (s0.equals(Value.TRUE) ? 1 : 0);
      if (mode === 3) {
        const dataPins: number[] = [6, 5, 4, 3];
        for (let i: number = 0; i < 4; i++) {
          this.data.set(i, inputAt(inputs, pinToInputIndex(this.cfg, dataPins[i])));
        }
      } else if (mode === 2) {
        this.data.pushUp(inputAt(inputs, pinToInputIndex(this.cfg, 7)));
      } else if (mode === 1) {
        this.data.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, 2)));
      }
    }
    setOutput(out, pinToDataIndex(this.cfg, 15), this.data.get(3));
    setOutput(out, pinToDataIndex(this.cfg, 14), this.data.get(2));
    setOutput(out, pinToDataIndex(this.cfg, 13), this.data.get(1));
    setOutput(out, pinToDataIndex(this.cfg, 12), this.data.get(0));
    return out;
  }
}

class Ttl74259Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly bits: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(8, initial);
  }

  private addressBit(inputs: Value[], place: number): Value {
    return inputAt(inputs, pinToInputIndex(this.cfg, place + 1));
  }

  private addressExcludes(inputs: Value[], index: number): boolean {
    for (let place: number = 0; place < 3; place++) {
      const bit: Value = this.addressBit(inputs, place);
      const expectedHigh: boolean = (Math.floor(index / Math.pow(2, place)) % 2) === 1;
      if (expectedHigh && bit.equals(Value.FALSE)) {
        return true;
      }
      if (!expectedHigh && bit.equals(Value.TRUE)) {
        return true;
      }
    }
    return false;
  }

  private addressSelects(inputs: Value[], index: number): boolean {
    if (this.addressExcludes(inputs, index)) {
      return false;
    }
    for (let place: number = 0; place < 3; place++) {
      const bit: Value = this.addressBit(inputs, place);
      if (!bit.equals(Value.TRUE) && !bit.equals(Value.FALSE)) {
        return false;
      }
    }
    return true;
  }

  private combine(whenSelected: Value, whenIdle: Value): Value {
    if (whenSelected.equals(whenIdle)) {
      return whenSelected;
    }
    if (whenSelected.equals(Value.ERROR) || whenIdle.equals(Value.ERROR)) {
      return Value.ERROR;
    }
    if (whenSelected.isFullyDefined() && whenIdle.isFullyDefined()) {
      return Value.ERROR;
    }
    return Value.UNKNOWN;
  }

  private writeTransparent(inputs: Value[], clearUnselected: boolean): void {
    const dataIn: Value = inputAt(inputs, pinToInputIndex(this.cfg, 13));
    for (let index: number = 0; index < 8; index++) {
      const idle: Value = clearUnselected ? Value.FALSE : this.bits[index];
      if (this.addressExcludes(inputs, index)) {
        this.bits[index] = idle;
      } else if (this.addressSelects(inputs, index)) {
        this.bits[index] = dataIn;
      } else {
        this.bits[index] = this.combine(dataIn, idle);
      }
    }
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const mr: Value = inputAt(inputs, pinToInputIndex(this.cfg, 15));
    const le: Value = inputAt(inputs, pinToInputIndex(this.cfg, 14));
    if (mr.equals(Value.FALSE) && le.equals(Value.TRUE)) {
      for (let i: number = 0; i < 8; i++) {
        this.bits[i] = Value.FALSE;
      }
    } else if (mr.equals(Value.FALSE) && le.equals(Value.FALSE)) {
      this.writeTransparent(inputs, true);
    } else if (mr.equals(Value.TRUE) && le.equals(Value.FALSE)) {
      this.writeTransparent(inputs, false);
    }
    const outPins: number[] = [4, 5, 6, 7, 9, 10, 11, 12];
    for (let i: number = 0; i < 8; i++) {
      setOutput(out, pinToDataIndex(this.cfg, outPins[i]), this.bits[i]);
    }
    return out;
  }
}

class TtlOctalFlopsBehavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly hasWe: boolean;
  private readonly clocks: ClockBank = new ClockBank(1);
  private bits: Value[];

  constructor(cfg: TtlDeviceConfig, hasWe: boolean, initial: Value) {
    this.cfg = cfg;
    this.hasWe = hasWe;
    this.bits = filledBits(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const triggered: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 11)), 0, TRIG_RISING);
    const control: Value = inputAt(inputs, pinToInputIndex(this.cfg, 1));
    const dataPins: number[] = [3, 4, 7, 8, 13, 14, 17, 18];
    if (this.hasWe) {
      if (triggered && control.equals(Value.FALSE)) {
        for (let i: number = 0; i < 8; i++) {
          this.bits[i] = inputAt(inputs, pinToInputIndex(this.cfg, dataPins[i]));
        }
      }
    } else if (control.equals(Value.FALSE)) {
      this.bits = falseBits(8);
    } else if (triggered) {
      for (let i: number = 0; i < 8; i++) {
        this.bits[i] = inputAt(inputs, pinToInputIndex(this.cfg, dataPins[i]));
      }
    }
    const outPins: number[] = [2, 5, 6, 9, 12, 15, 16, 19];
    for (let i: number = 0; i < 8; i++) {
      setOutput(out, pinToDataIndex(this.cfg, outPins[i]), this.bits[i]);
    }
    return out;
  }
}

class Ttl74299Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private readonly data: ShiftRing;
  private readonly dataPins: number[] = [16, 4, 15, 5, 14, 6, 13, 7];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.data = new ShiftRing(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const triggered: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 12)), 0, TRIG_RISING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 9)).equals(Value.FALSE)) {
      this.data.clear();
    } else if (triggered) {
      const s1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 19));
      const s0: Value = inputAt(inputs, pinToInputIndex(this.cfg, 1));
      const mode: number = (s1.equals(Value.TRUE) ? 2 : 0) +
        (s0.equals(Value.TRUE) ? 1 : 0);
      if (mode === 3) {
        for (let i: number = 0; i < 8; i++) {
          this.data.set(i, inputAt(inputs, pinToInputIndex(this.cfg, this.dataPins[i])));
        }
      } else if (mode === 2) {
        this.data.pushUp(inputAt(inputs, pinToInputIndex(this.cfg, 18)));
      } else if (mode === 1) {
        this.data.pushDown(inputAt(inputs, pinToInputIndex(this.cfg, 11)));
      }
    }
    const s0Now: Value = inputAt(inputs, pinToInputIndex(this.cfg, 1));
    const s1Now: Value = inputAt(inputs, pinToInputIndex(this.cfg, 19));
    const enabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 2)).equals(Value.FALSE) &&
      inputAt(inputs, pinToInputIndex(this.cfg, 3)).equals(Value.FALSE) &&
      (s0Now.equals(Value.FALSE) || s1Now.equals(Value.FALSE));
    setOutput(out, pinToDataIndex(this.cfg, 8), this.data.get(7));
    setOutput(out, pinToDataIndex(this.cfg, 17), this.data.get(0));
    for (let i: number = 0; i < 8; i++) {
      setOutput(out, pinToDataIndex(this.cfg, this.dataPins[i]),
        enabled ? this.data.get(i) : Value.UNKNOWN);
    }
    return out;
  }
}

class Ttl74374Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private bits: Value[];
  private readonly dataPins: number[] = [3, 4, 7, 8, 13, 14, 17, 18];
  private readonly outPins: number[] = [2, 5, 6, 9, 12, 15, 16, 19];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.bits = filledBits(8, initial);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    if (this.clocks.update(inputAt(inputs, pinToInputIndex(this.cfg, 11)),
      0, TRIG_RISING)) {
      for (let i: number = 0; i < 8; i++) {
        this.bits[i] = inputAt(inputs, pinToInputIndex(this.cfg, this.dataPins[i]));
      }
    }
    const enabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.FALSE);
    for (let i: number = 0; i < 8; i++) {
      setOutput(out, pinToDataIndex(this.cfg, this.outPins[i]),
        enabled ? this.bits[i] : Value.UNKNOWN);
    }
    return out;
  }
}

class Ttl74381Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;

  constructor(cfg: TtlDeviceConfig) {
    this.cfg = cfg;
  }

  private level(inputs: Value[], physicalPin: number): boolean {
    return inputAt(inputs, pinToInputIndex(this.cfg, physicalPin)).equals(Value.TRUE);
  }

  private pal32L1(inp: boolean[], products: number[]): boolean {
    let orValue: boolean = false;
    for (let i: number = 0; i < products.length && !orValue; i++) {
      const product: number = products[i];
      let andValue: boolean = true;
      for (let j: number = 0; j < 32 && andValue; j++) {
        if ((Math.floor(product / Math.pow(2, j)) % 2) !== 0) {
          andValue = j < inp.length ? inp[j] : false;
        }
      }
      orValue = andValue;
    }
    return !orValue;
  }

  private notAll(values: boolean[]): boolean[] {
    const out: boolean[] = new Array<boolean>(values.length);
    for (let i: number = 0; i < values.length; i++) {
      out[i] = !values[i];
    }
    return out;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const a: boolean[] = [
      this.level(inputs, 3), this.level(inputs, 1),
      this.level(inputs, 19), this.level(inputs, 17)
    ];
    const an: boolean[] = this.notAll(a);
    const b: boolean[] = [
      this.level(inputs, 4), this.level(inputs, 2),
      this.level(inputs, 18), this.level(inputs, 16)
    ];
    const bn: boolean[] = this.notAll(b);
    const s0: boolean = this.level(inputs, 5);
    const s1: boolean = this.level(inputs, 6);
    const s2: boolean = this.level(inputs, 7);
    const ci: boolean = this.level(inputs, 15);
    const u: boolean = s0 || s1;
    const v: boolean = s1 || s2;
    const w: boolean = s0 || !s1;
    const x: boolean = !(s0 && s1) || s2;
    const y: boolean = (s0 && s1) || !s2;
    const z: boolean = !s2 && u;

    const level1: boolean[] = new Array<boolean>(25);
    for (let i: number = 0; i < 4; i++) {
      level1[i] = a[i];
      level1[4 + i] = an[i];
      level1[8 + i] = b[i];
      level1[12 + i] = bn[i];
    }
    level1[16] = y;
    level1[17] = x;
    level1[18] = w;
    level1[19] = v;
    level1[20] = u;

    const j: boolean[] = [
      this.pal32L1(level1, [0x000c1010, 0x00161001, 0x000a0110]),
      this.pal32L1(level1, [0x000c2020, 0x00162002, 0x000a0220]),
      this.pal32L1(level1, [0x000c4040, 0x00164004, 0x000a0440]),
      this.pal32L1(level1, [0x000c8080, 0x00168008, 0x000a0880])
    ];
    const k: boolean[] = [
      this.pal32L1(level1, [0x00131010, 0x000c1001, 0x000c0110, 0x00120101]),
      this.pal32L1(level1, [0x00132020, 0x000c2002, 0x000c0220, 0x00120202]),
      this.pal32L1(level1, [0x00134040, 0x000c4004, 0x000c0440, 0x00120404]),
      this.pal32L1(level1, [0x00138080, 0x000c8008, 0x000c0880, 0x00120808])
    ];
    const level2: boolean[] = new Array<boolean>(10);
    for (let i: number = 0; i < 4; i++) {
      level2[i] = j[i];
      level2[4 + i] = k[i];
    }
    level2[8] = z;
    level2[9] = ci;
    const l: boolean[] = [
      this.pal32L1(level2, [0x00000300]),
      this.pal32L1(level2, [0x00000301, 0x00000111]),
      this.pal32L1(level2, [0x00000303, 0x00000113, 0x00000122]),
      this.pal32L1(level2, [0x00000307, 0x00000117, 0x00000126, 0x00000144])
    ];
    const pValue: boolean = this.pal32L1(level2, [0x0000000f]);
    const gValue: boolean = this.pal32L1(level2,
      [0x00000088, 0x0000004c, 0x0000002e, 0x0000001f]);
    const f0: boolean = l[0] !== k[0];
    const f1: boolean = l[1] !== k[1];
    const f2: boolean = l[2] !== k[2];
    const f3: boolean = l[3] !== k[3];
    setOutput(out, pinToDataIndex(this.cfg, 14), boolValue(pValue));
    setOutput(out, pinToDataIndex(this.cfg, 13), boolValue(gValue));
    setOutput(out, pinToDataIndex(this.cfg, 12), boolValue(f3));
    setOutput(out, pinToDataIndex(this.cfg, 11), boolValue(f2));
    setOutput(out, pinToDataIndex(this.cfg, 9), boolValue(f1));
    setOutput(out, pinToDataIndex(this.cfg, 8), boolValue(f0));
    return out;
  }
}

class Ttl74393Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly words: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.words = [initial, initial];
  }

  private nextCount(current: Value): Value {
    if (containsBit(current, Value.ERROR)) {
      return Value.error(4);
    }
    if (!current.isFullyDefined()) {
      return Value.unknown(4);
    }
    return knownWord(4, (longValue(current) + 1) & 15);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clock1: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 1)), 0, TRIG_FALLING);
    const clock2: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 13)), 1, TRIG_FALLING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 2)).equals(Value.TRUE)) {
      this.words[0] = knownWord(4, 0);
    } else if (clock1) {
      this.words[0] = this.nextCount(this.words[0]);
    }
    if (inputAt(inputs, pinToInputIndex(this.cfg, 12)).equals(Value.TRUE)) {
      this.words[1] = knownWord(4, 0);
    } else if (clock2) {
      this.words[1] = this.nextCount(this.words[1]);
    }
    const w1: Value = this.words[0];
    const w2: Value = this.words[1];
    setOutput(out, pinToDataIndex(this.cfg, 3), w1.get(0));
    setOutput(out, pinToDataIndex(this.cfg, 4), w1.get(1));
    setOutput(out, pinToDataIndex(this.cfg, 5), w1.get(2));
    setOutput(out, pinToDataIndex(this.cfg, 6), w1.get(3));
    setOutput(out, pinToDataIndex(this.cfg, 8), w2.get(3));
    setOutput(out, pinToDataIndex(this.cfg, 9), w2.get(2));
    setOutput(out, pinToDataIndex(this.cfg, 10), w2.get(1));
    setOutput(out, pinToDataIndex(this.cfg, 11), w2.get(0));
    return out;
  }
}

class Ttl74390Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(4);
  private readonly words: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.words = [initial, initial];
  }

  private jk(q: Value, j: boolean, k: boolean): Value {
    if (j && k) {
      return toggleBit(q);
    }
    if (j) {
      return Value.TRUE;
    }
    if (k) {
      return Value.FALSE;
    }
    return q;
  }

  private advanceDivideByFive(bits: Value[]): void {
    const q1: Value = bits[1];
    const q2: Value = bits[2];
    const q3: Value = bits[3];
    if (q1.equals(Value.ERROR) || q2.equals(Value.ERROR) || q3.equals(Value.ERROR)) {
      bits[1] = Value.ERROR;
      bits[2] = Value.ERROR;
      bits[3] = Value.ERROR;
      return;
    }
    if (!q1.isFullyDefined() || !q2.isFullyDefined() || !q3.isFullyDefined()) {
      bits[1] = Value.UNKNOWN;
      bits[2] = Value.UNKNOWN;
      bits[3] = Value.UNKNOWN;
      return;
    }
    const nextQ1: Value = this.jk(q1, q3.equals(Value.FALSE), true);
    const nextQ3: Value = this.jk(q3,
      q1.equals(Value.TRUE) && q2.equals(Value.TRUE), true);
    const nextQ2: Value = q1.equals(Value.TRUE) ? toggleBit(q2) : q2;
    bits[1] = nextQ1;
    bits[2] = nextQ2;
    bits[3] = nextQ3;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const cp0Pins: number[] = [1, 15];
    const cp1Pins: number[] = [4, 12];
    const mrPins: number[] = [2, 14];
    const qPins: number[][] = [
      [3, 5, 6, 7],
      [13, 11, 10, 9]
    ];
    for (let half: number = 0; half < 2; half++) {
      const divideByTwo: boolean = this.clocks.update(
        inputAt(inputs, pinToInputIndex(this.cfg, cp0Pins[half])),
        half * 2, TRIG_FALLING);
      const divideByFive: boolean = this.clocks.update(
        inputAt(inputs, pinToInputIndex(this.cfg, cp1Pins[half])),
        half * 2 + 1, TRIG_FALLING);
      if (inputAt(inputs, pinToInputIndex(this.cfg, mrPins[half])).equals(Value.TRUE)) {
        this.words[half] = knownWord(4, 0);
      } else {
        const bits: Value[] = [
          this.words[half].get(0), this.words[half].get(1),
          this.words[half].get(2), this.words[half].get(3)
        ];
        if (divideByTwo) {
          bits[0] = toggleBit(bits[0]);
        }
        if (divideByFive) {
          this.advanceDivideByFive(bits);
        }
        this.words[half] = valueFromBits(bits);
      }
      const value: Value = this.words[half];
      for (let bit: number = 0; bit < 4; bit++) {
        setOutput(out, pinToDataIndex(this.cfg, qPins[half][bit]), value.get(bit));
      }
    }
    return out;
  }
}

class Ttl7459xBehavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly storageHasClear: boolean;
  private readonly clocks: ClockBank = new ClockBank(2);
  private readonly shift: Value[];
  private readonly storage: Value[];
  private readonly storagePins: number[] = [15, 1, 2, 3, 4, 5, 6, 7];

  constructor(cfg: TtlDeviceConfig, storageHasClear: boolean, initial: Value) {
    this.cfg = cfg;
    this.storageHasClear = storageHasClear;
    this.shift = filledBits(8, initial);
    this.storage = filledBits(8, initial);
  }

  private shiftIn(serial: Value): void {
    for (let stage: number = 7; stage > 0; stage--) {
      this.shift[stage] = this.shift[stage - 1];
    }
    this.shift[0] = serial;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const shiftEdge: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 11)), 0, TRIG_RISING);
    const storeEdge: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 12)), 1, TRIG_RISING);
    const shiftCleared: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 10)).equals(Value.FALSE);
    const beforeShift: Value[] = copyBits(this.shift);
    if (shiftCleared) {
      for (let i: number = 0; i < 8; i++) {
        this.shift[i] = Value.FALSE;
      }
    } else if (shiftEdge) {
      this.shiftIn(inputAt(inputs, pinToInputIndex(this.cfg, 14)));
    }
    if (this.storageHasClear) {
      if (inputAt(inputs, pinToInputIndex(this.cfg, 13)).equals(Value.FALSE)) {
        for (let i: number = 0; i < 8; i++) {
          this.storage[i] = Value.FALSE;
        }
      } else if (storeEdge) {
        const source: Value[] = (shiftEdge && !shiftCleared) ? beforeShift : this.shift;
        for (let i: number = 0; i < 8; i++) {
          this.storage[i] = source[i];
        }
      }
    } else if (storeEdge) {
      const source: Value[] = (shiftEdge && !shiftCleared) ? beforeShift : this.shift;
      for (let i: number = 0; i < 8; i++) {
        this.storage[i] = source[i];
      }
    }
    const released: boolean = !this.storageHasClear &&
      !inputAt(inputs, pinToInputIndex(this.cfg, 13)).equals(Value.FALSE);
    for (let stage: number = 0; stage < 8; stage++) {
      const value: Value = released ? Value.UNKNOWN : this.storage[stage];
      setOutput(out, pinToDataIndex(this.cfg, this.storagePins[stage]), value);
    }
    setOutput(out, pinToDataIndex(this.cfg, 9), this.shift[7]);
    return out;
  }
}

class Ttl74670Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(4);
  private readonly words: Value[];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.words = [initial, initial, initial, initial];
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const wa1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 13));
    const wa0: Value = inputAt(inputs, pinToInputIndex(this.cfg, 14));
    const ra1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 4));
    const ra0: Value = inputAt(inputs, pinToInputIndex(this.cfg, 5));
    const writeAddress: number = (wa1.equals(Value.TRUE) ? 2 : 0) +
      (wa0.equals(Value.TRUE) ? 1 : 0);
    const readAddress: number = (ra1.equals(Value.TRUE) ? 2 : 0) +
      (ra0.equals(Value.TRUE) ? 1 : 0);
    const nwe: Value = inputAt(inputs, pinToInputIndex(this.cfg, 12));
    const triggered: boolean = this.clocks.update(nwe, writeAddress, TRIG_LOW);
    if (triggered) {
      const bits: Value[] = [
        inputAt(inputs, pinToInputIndex(this.cfg, 15)),
        inputAt(inputs, pinToInputIndex(this.cfg, 1)),
        inputAt(inputs, pinToInputIndex(this.cfg, 2)),
        inputAt(inputs, pinToInputIndex(this.cfg, 3))
      ];
      this.words[writeAddress] = valueFromBits(bits);
    }
    const readEnabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 11)).equals(Value.FALSE);
    const readData: Value = this.words[readAddress];
    setOutput(out, pinToDataIndex(this.cfg, 10), readEnabled ?
      readData.get(0) : Value.UNKNOWN);
    setOutput(out, pinToDataIndex(this.cfg, 9), readEnabled ?
      readData.get(1) : Value.UNKNOWN);
    setOutput(out, pinToDataIndex(this.cfg, 7), readEnabled ?
      readData.get(2) : Value.UNKNOWN);
    setOutput(out, pinToDataIndex(this.cfg, 6), readEnabled ?
      readData.get(3) : Value.UNKNOWN);
    return out;
  }
}

class Ttl744017Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(2);
  private word: Value;
  private readonly decodedPins: number[] = [3, 2, 4, 7, 10, 1, 5, 6, 9, 11];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.word = initial;
  }

  private nextCount(current: Value): Value {
    if (containsBit(current, Value.ERROR)) {
      return Value.error(4);
    }
    if (!current.isFullyDefined()) {
      return Value.unknown(4);
    }
    const count: number = longValue(current);
    if (count > 9) {
      return Value.unknown(4);
    }
    return knownWord(4, (count + 1) % 10);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const cp0: Value = inputAt(inputs, pinToInputIndex(this.cfg, 14));
    const cp1: Value = inputAt(inputs, pinToInputIndex(this.cfg, 13));
    const cp0Rising: boolean = this.clocks.update(cp0, 0, TRIG_RISING);
    const cp1Falling: boolean = this.clocks.update(cp1, 1, TRIG_FALLING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 15)).equals(Value.TRUE)) {
      this.word = knownWord(4, 0);
    } else if (cp0Rising && cp1.equals(Value.FALSE)) {
      this.word = this.nextCount(this.word);
    } else if (cp1Falling && cp0.equals(Value.TRUE)) {
      this.word = this.nextCount(this.word);
    }
    const count: Value = this.word;
    if (containsBit(count, Value.ERROR) || !count.isFullyDefined() ||
      longValue(count) > 9) {
      const bit: Value = containsBit(count, Value.ERROR) ? Value.ERROR : Value.UNKNOWN;
      for (let i: number = 0; i < this.decodedPins.length; i++) {
        setOutput(out, pinToDataIndex(this.cfg, this.decodedPins[i]), bit);
      }
      setOutput(out, pinToDataIndex(this.cfg, 12), bit);
      return out;
    }
    const step: number = longValue(count);
    for (let output: number = 0; output < this.decodedPins.length; output++) {
      setOutput(out, pinToDataIndex(this.cfg, this.decodedPins[output]),
        boolValue(output === step));
    }
    setOutput(out, pinToDataIndex(this.cfg, 12), boolValue(step < 5));
    return out;
  }
}

class Ttl744060Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly clocks: ClockBank = new ClockBank(1);
  private word: Value;
  private readonly outPins: number[] = [1, 2, 3, 4, 5, 6, 7, 13, 14, 15];
  private readonly stageBits: number[] = [11, 12, 13, 5, 4, 6, 3, 8, 7, 9];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.word = initial;
  }

  private nextCount(current: Value): Value {
    if (containsBit(current, Value.ERROR)) {
      return Value.error(14);
    }
    if (!current.isFullyDefined()) {
      return Value.unknown(14);
    }
    return knownWord(14, (longValue(current) + 1) & 0x3FFF);
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clocked: boolean = this.clocks.update(
      inputAt(inputs, pinToInputIndex(this.cfg, 11)), 0, TRIG_FALLING);
    if (inputAt(inputs, pinToInputIndex(this.cfg, 12)).equals(Value.TRUE)) {
      this.word = knownWord(14, 0);
    } else if (clocked) {
      this.word = this.nextCount(this.word);
    }
    for (let i: number = 0; i < this.outPins.length; i++) {
      setOutput(out, pinToDataIndex(this.cfg, this.outPins[i]),
        this.word.get(this.stageBits[i]));
    }
    return out;
  }
}

class Ttl744094Behavior implements TtlBehavior {
  private readonly cfg: TtlDeviceConfig;
  private readonly shift: Value[];
  private readonly storage: Value[];
  private qs2: Value;
  private lastCp: Value = Value.FALSE;
  private readonly parallelPins: number[] = [4, 5, 6, 7, 14, 13, 12, 11];

  constructor(cfg: TtlDeviceConfig, initial: Value) {
    this.cfg = cfg;
    this.shift = filledBits(8, initial);
    this.storage = filledBits(8, initial);
    this.qs2 = initial;
  }

  compute(inputs: Value[]): Value[] {
    const out: Value[] = logicalArray(this.cfg);
    const clock: Value = inputAt(inputs, pinToInputIndex(this.cfg, 3));
    const rising: boolean = this.lastCp.equals(Value.FALSE) && clock.equals(Value.TRUE);
    const falling: boolean = this.lastCp.equals(Value.TRUE) && clock.equals(Value.FALSE);
    this.lastCp = clock;
    if (rising) {
      const serial: Value = inputAt(inputs, pinToInputIndex(this.cfg, 2));
      for (let stage: number = 7; stage > 0; stage--) {
        this.shift[stage] = this.shift[stage - 1];
      }
      this.shift[0] = serial;
    }
    if (falling) {
      this.qs2 = this.shift[7];
    }
    if (inputAt(inputs, pinToInputIndex(this.cfg, 1)).equals(Value.TRUE)) {
      for (let i: number = 0; i < 8; i++) {
        this.storage[i] = this.shift[i];
      }
    }
    const enabled: boolean =
      inputAt(inputs, pinToInputIndex(this.cfg, 15)).equals(Value.TRUE);
    for (let stage: number = 0; stage < 8; stage++) {
      setOutput(out, pinToDataIndex(this.cfg, this.parallelPins[stage]),
        enabled ? this.storage[stage] : Value.UNKNOWN);
    }
    setOutput(out, pinToDataIndex(this.cfg, 9), this.shift[7]);
    setOutput(out, pinToDataIndex(this.cfg, 10), this.qs2);
    return out;
  }
}

function createBehavior(name: string, cfg: TtlDeviceConfig,
  attributes: Record<string, string>): TtlBehavior {
  if (name === '7474') {
    return new Ttl7474Behavior(cfg, initialBit(attributes));
  }
  if (name === '7476') {
    return new Ttl7476Behavior(cfg, initialBit(attributes));
  }
  if (name === '7493') {
    return new Ttl7493Behavior(cfg, initialBit(attributes));
  }
  if (name === '74107') {
    return new Ttl74107Behavior(cfg, initialBit(attributes));
  }
  if (name === '74123') {
    const rext1: number = readIntAttr(attributes, ['1rext', 'rext1'], 10);
    const cext1: number = readIntAttr(attributes, ['1cext', 'cext1'], 100000);
    const rext2: number = readIntAttr(attributes, ['2rext', 'rext2'], 10);
    const cext2: number = readIntAttr(attributes, ['2cext', 'cext2'], 100000);
    return new Ttl74123Behavior(cfg, rext1, cext1, rext2, cext2);
  }
  if (name === '74125') {
    return new Ttl74125Behavior(cfg);
  }
  if (name === '74161') {
    return new Ttl74161Behavior(cfg, false, initialWord(attributes, 4));
  }
  if (name === '74163') {
    return new Ttl74161Behavior(cfg, true, initialWord(attributes, 4));
  }
  if (name === '74164') {
    return new Ttl74164Behavior(cfg, initialBit(attributes));
  }
  if (name === '74165') {
    return new Ttl74165Behavior(cfg, initialBit(attributes));
  }
  if (name === '74166') {
    return new Ttl74166Behavior(cfg, initialBit(attributes));
  }
  if (name === '74173') {
    return new Ttl74173Behavior(cfg, initialBit(attributes));
  }
  if (name === '74175') {
    return new Ttl74175Behavior(cfg, initialBit(attributes));
  }
  if (name === '74190') {
    return new Ttl74190Behavior(cfg, initialWord(attributes, 4));
  }
  if (name === '74192') {
    return new Ttl74192Behavior(cfg, 9, initialWord(attributes, 4));
  }
  if (name === '74193') {
    return new Ttl74192Behavior(cfg, 15, initialWord(attributes, 4));
  }
  if (name === '74194') {
    return new Ttl74194Behavior(cfg, initialBit(attributes));
  }
  if (name === '74259') {
    return new Ttl74259Behavior(cfg, initialBit(attributes));
  }
  if (name === '74273') {
    return new TtlOctalFlopsBehavior(cfg, false, initialBit(attributes));
  }
  if (name === '74299') {
    return new Ttl74299Behavior(cfg, initialBit(attributes));
  }
  if (name === '74374') {
    return new Ttl74374Behavior(cfg, initialBit(attributes));
  }
  if (name === '74377') {
    return new TtlOctalFlopsBehavior(cfg, true, initialBit(attributes));
  }
  if (name === '74381') {
    return new Ttl74381Behavior(cfg);
  }
  if (name === '74393') {
    return new Ttl74393Behavior(cfg, initialWord(attributes, 4));
  }
  if (name === '74390') {
    return new Ttl74390Behavior(cfg, initialWord(attributes, 4));
  }
  if (name === '74594') {
    return new Ttl7459xBehavior(cfg, true, initialBit(attributes));
  }
  if (name === '74595') {
    return new Ttl7459xBehavior(cfg, false, initialBit(attributes));
  }
  if (name === '74670') {
    return new Ttl74670Behavior(cfg, initialWord(attributes, 4));
  }
  if (name === '744017') {
    return new Ttl744017Behavior(cfg, initialWord(attributes, 4));
  }
  if (name === '744060') {
    return new Ttl744060Behavior(cfg, initialWord(attributes, 14));
  }
  if (name === '744094') {
    return new Ttl744094Behavior(cfg, initialBit(attributes));
  }
  throw new Error('Unsupported TTL sequential component "' + name + '"');
}

/* ------------------------------------------------------------------ */
/* Evaluator and public factory                                        */
/* ------------------------------------------------------------------ */

class TtlSequentialEvaluator implements Evaluator {
  private readonly behavior: TtlBehavior;
  private readonly outputLogical: number[];
  private readonly vccGnd: boolean;
  private readonly gndIndex: number;
  private readonly vccIndex: number;

  constructor(behavior: TtlBehavior, dataInputCount: number,
    outputLogical: number[], vccGnd: boolean) {
    this.behavior = behavior;
    this.outputLogical = outputLogical;
    this.vccGnd = vccGnd;
    this.gndIndex = dataInputCount;
    this.vccIndex = dataInputCount + 1;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.outputLogical.length);
    if (this.vccGnd) {
      const gnd: Value = inputAt(inputs, this.gndIndex);
      const vcc: Value = inputAt(inputs, this.vccIndex);
      if (!gnd.equals(Value.FALSE) || !vcc.equals(Value.TRUE)) {
        for (let i: number = 0; i < out.length; i++) {
          out[i] = Value.UNKNOWN;
        }
        return out;
      }
    }
    const logical: Value[] = this.behavior.compute(inputs);
    for (let i: number = 0; i < this.outputLogical.length; i++) {
      const logicalIndex: number = this.outputLogical[i];
      out[i] = logicalIndex >= 0 && logicalIndex < logical.length ?
        logical[logicalIndex] : Value.ERROR;
    }
    return out;
  }
}

function normalizeComponentName(raw: string): string {
  if (typeof raw !== 'string' || raw.trim().length === 0) {
    throw new Error('TTL component name must be a non-empty string');
  }
  let name: string = raw.trim();
  const colon: number = name.indexOf(':');
  if (colon >= 0) {
    name = name.substring(0, colon).trim();
  }
  const dot: number = name.lastIndexOf('.');
  if (dot >= 0) {
    name = name.substring(dot + 1).trim();
  }
  const space: number = name.indexOf(' ');
  if (space >= 0) {
    name = name.substring(0, space).trim();
  }
  const lower: string = name.toLowerCase();
  if (lower.startsWith('ttl')) {
    name = name.substring(3).trim();
  }
  const upper: string = name.toUpperCase();
  const prefixes: string[] = ['74ALS', '74HCT', '74HC', '74LS', '74F', '74S'];
  for (let i: number = 0; i < prefixes.length; i++) {
    const prefix: string = prefixes[i];
    if (upper.startsWith(prefix) && upper.length > prefix.length) {
      name = '74' + upper.substring(prefix.length);
      break;
    }
  }
  return name;
}

function aliasesFor(name: string): Record<string, string> {
  const aliases: Record<string, string> = {};
  if (name === '74165') {
    aliases['ShiftLoad'] = 'ShLd';
    aliases['Clock'] = 'CLK';
    aliases['SerialInput'] = 'SER';
    aliases['ClockInhibit'] = 'ClkInh';
  } else if (name === '74166') {
    aliases['ShiftLoad'] = 'ShLd';
    aliases['Clock'] = 'CLK';
    aliases['SerialInput'] = 'SER';
    aliases['ClockInhibit'] = 'ClkInh';
    aliases['Clear'] = 'CLR';
  } else if (name === '74190') {
    aliases['D/U'] = 'DU';
    aliases['Q5-9'] = 'Q5_9';
  } else if (name === '74192' || name === '74193') {
    aliases['CntD'] = 'DOWN';
    aliases['CntU'] = 'UP';
    aliases['CAR'] = 'CARRY';
    aliases['BOR'] = 'BORROW';
    aliases['CLR'] = 'CLEAR';
  } else if (name === '74594' || name === '74595') {
    aliases["QH'"] = 'QHP';
    aliases['QHp'] = 'QHP';
    aliases['SRCLR'] = 'nSRCLR';
    aliases['RCLR'] = 'nRCLR';
    aliases['OE'] = 'nOE';
  } else if (name === '744017') {
    aliases['Q5-9'] = 'Q5_9';
  }
  return aliases;
}

function validateConfig(cfg: TtlDeviceConfig): void {
  if (cfg.portNames.length !== cfg.dataPortCount()) {
    throw new Error('TTL ' + cfg.name + ': expected ' + cfg.dataPortCount() +
      ' port names, got ' + cfg.portNames.length);
  }
  for (let i: number = 0; i < cfg.outputPins.length; i++) {
    if (cfg.outputPins[i] < 1 || cfg.outputPins[i] > cfg.pins) {
      throw new Error('TTL ' + cfg.name + ': invalid output pin');
    }
  }
}

/**
 * Builds one TTL sequential component and returns its node plus full port
 * definitions. componentName may be "7474", "TTL7474", "Ttl7474" or the
 * catalog form "7474: ...". attributes are matched case-insensitively and
 * understand VccGndPorts plus 1Rext/1Cext/2Rext/2Cext for the 74123.
 */
export function createTtlSequential(componentName: string, id: string,
  attributes: Record<string, string> = {}): TtlSequentialDefinition {
  const name: string = normalizeComponentName(componentName);
  const cfg: TtlDeviceConfig = configFor(name);
  validateConfig(cfg);
  const vccGnd: boolean = showPowerAttr(attributes);
  const behavior: TtlBehavior = createBehavior(name, cfg, attributes);
  const inputs: Port[] = [];
  const outputs: Port[] = [];
  const defs: TtlSequentialPortDefinition[] = [];
  const outputLogical: number[] = [];
  let logicalIndex: number = 0;
  for (let physicalPin: number = 1; physicalPin <= cfg.pins; physicalPin++) {
    if (cfg.unusedPins.indexOf(physicalPin) >= 0) {
      continue;
    }
    if (physicalPin === cfg.gndPin || physicalPin === cfg.vccPin) {
      continue;
    }
    const offset: PortOffset = portOffset(cfg, physicalPin);
    const isOutputOnly: boolean = cfg.isOutputOnly(physicalPin);
    const isInout: boolean = cfg.isInout(physicalPin);
    const portName: string = cfg.portNames[logicalIndex];
    if (isInout) {
      const inputNodeIndex: number = inputs.length;
      inputs.push(new Port(1));
      const outputNodeIndex: number = outputs.length;
      outputs.push(new Port(1, cfg.outputDelay));
      defs.push(new TtlSequentialPortDefinition(portName, 'inout', 1,
        offset.dx, offset.dy, logicalIndex, inputNodeIndex, outputNodeIndex));
      outputLogical.push(logicalIndex);
    } else if (isOutputOnly) {
      const nodeIndex: number = outputs.length;
      outputs.push(new Port(1, cfg.outputDelay));
      defs.push(new TtlSequentialPortDefinition(portName, 'output', 1,
        offset.dx, offset.dy, logicalIndex, nodeIndex));
      outputLogical.push(logicalIndex);
    } else {
      const nodeIndex: number = inputs.length;
      inputs.push(new Port(1));
      defs.push(new TtlSequentialPortDefinition(portName, 'input', 1,
        offset.dx, offset.dy, logicalIndex, nodeIndex));
    }
    logicalIndex++;
  }
  const dataInputCount: number = inputs.length;
  if (vccGnd) {
    const gndOffset: PortOffset = portOffset(cfg, cfg.gndPin);
    const gndNodeIndex: number = inputs.length;
    inputs.push(new Port(1));
    defs.push(new TtlSequentialPortDefinition('GND', 'input', 1,
      gndOffset.dx, gndOffset.dy, logicalIndex, gndNodeIndex));
    logicalIndex++;
    const vccOffset: PortOffset = portOffset(cfg, cfg.vccPin);
    const vccNodeIndex: number = inputs.length;
    inputs.push(new Port(1));
    defs.push(new TtlSequentialPortDefinition('VCC', 'input', 1,
      vccOffset.dx, vccOffset.dy, logicalIndex, vccNodeIndex));
    logicalIndex++;
  }
  const evaluator: TtlSequentialEvaluator = new TtlSequentialEvaluator(
    behavior, dataInputCount, outputLogical, vccGnd);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, evaluator);
  return new TtlSequentialDefinition(name, node, defs, aliasesFor(name));
}
