/**
 * Logisim Mobile - stateful Wiring components: Clock, POR, Transistor,
 * Transmission Gate and Do not connect.
 *
 * Port indexes, widths, attributes and east-facing offsets follow upstream
 * com.cburch.logisim.std.wiring (Clock, PowerOnReset, Transistor,
 * TransmissionGate and DoNotConnect). Transistor and Transmission Gate are
 * electrically bidirectional; their source/drain terminals are marked
 * direction "inout" and bidirectional=true.
 *
 * Bidirectional graph connection requirement:
 *   The ComponentNode contract has separate input and output pins. For every
 *   bidirectional terminal the mapper must attach BOTH the sink endpoint
 *   Endpoint(id, nodeInputIndex) and the driver endpoint
 *   Endpoint(id, nodeOutputIndex) to the same Net (the same pattern used by
 *   splitter ends). Do not attach a bidirectional terminal to two different
 *   nets. The evaluator then reads the resolved terminal voltage on its input
 *   pin and drives the opposite terminal through its output pin, so a switch
 *   conducts in both directions and floating sides stay high-impedance (X).
 *
 * Clock and POR are time-based sources. Their evaluate() methods only return
 * the value for the current state and never flip the output. Simulator code
 * advances them through state.tick(absoluteTime) or state.advance(deltaTime):
 *   Clock: time unit is simulator ticks, matching upstream Clock.updateTick.
 *   POR:   time unit is milliseconds, matching upstream PorHighDuration*1000.
 * Stateful definitions also forward tick/advance/reset/getValue.
 *
 * Timeless components (Transistor, Transmission Gate, Do not connect) treat
 * tick/advance as no-ops.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';

export type WiringAttributes = Record<string, string | number>;

export const WIRING_DIRECTION_INPUT: string = 'input';
export const WIRING_DIRECTION_OUTPUT: string = 'output';
export const WIRING_DIRECTION_INOUT: string = 'inout';

export const CLOCK_MIN_DURATION: number = 1;
export const CLOCK_MAX_DURATION: number = 2147483647;
export const POR_MIN_HIGH_DURATION: number = 1;
export const POR_MAX_HIGH_DURATION: number = 10;

/** One port in upstream port-index order with exact location and pin mapping. */
export class WiringPortDefinition {
  readonly name: string;
  /** Electrical / graph direction: input, output or inout. */
  readonly direction: string;
  /** Direction declared by the upstream factory port (input, output, inout). */
  readonly upstreamDirection: string;
  readonly upstreamIndex: number;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly bidirectional: boolean;
  /** ComponentNode input pin index read by the evaluator, or -1. */
  readonly nodeInputIndex: number;
  /** ComponentNode output pin index driven by the evaluator, or -1. */
  readonly nodeOutputIndex: number;
  readonly delay: number;
  /** Graph wiring requirement; non-empty for bidirectional terminals. */
  readonly graphConnection: string;

  constructor(name: string, direction: string, upstreamDirection: string,
    upstreamIndex: number, width: number, dx: number, dy: number,
    bidirectional: boolean, nodeInputIndex: number, nodeOutputIndex: number,
    delay: number, graphConnection: string) {
    this.name = name;
    this.direction = direction;
    this.upstreamDirection = upstreamDirection;
    this.upstreamIndex = upstreamIndex;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.bidirectional = bidirectional;
    this.nodeInputIndex = nodeInputIndex;
    this.nodeOutputIndex = nodeOutputIndex;
    this.delay = delay;
    this.graphConnection = graphConnection;
  }

  isBidirectional(): boolean {
    return this.bidirectional;
  }

  hasInputEndpoint(): boolean {
    return this.nodeInputIndex >= 0;
  }

  hasOutputEndpoint(): boolean {
    return this.nodeOutputIndex >= 0;
  }
}

/** Common state and evaluator contract for the five wiring components. */
export abstract class WiringState implements Evaluator {
  readonly kind: string;

  constructor(kind: string) {
    this.kind = kind;
  }

  abstract evaluate(node: ComponentNode, inputs: Value[]): Value[];

  /**
   * Sets the absolute time of this state.
   * Returns true when the emitted value changed.
   * Clock uses simulator ticks; POR uses elapsed milliseconds.
   */
  tick(time: number): boolean {
    return false;
  }

  /**
   * Advances time by a non-negative delta.
   * Returns true when the emitted value changed.
   */
  advance(deltaTime: number): boolean {
    return false;
  }

  reset(): void {
    // Timeless by default.
  }

  getValue(): Value {
    return Value.UNKNOWN;
  }

  /** "tick", "millisecond" or "none". */
  timeUnit(): string {
    return 'none';
  }
}

/** Factory result: simulation node, upstream port descriptions and state. */
export class WiringDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: WiringPortDefinition[];
  readonly state: WiringState;

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: WiringPortDefinition[], state: WiringState) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
    this.state = state;
  }

  port(name: string): WiringPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: WiringPortDefinition = this.ports[i];
      if (port.name === name || port.name.toLowerCase() === lower) {
        return port;
      }
    }
    return null;
  }

  inputPorts(): WiringPortDefinition[] {
    const out: WiringPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: WiringPortDefinition = this.ports[i];
      if (port.hasInputEndpoint() && !port.bidirectional) {
        out.push(port);
      }
    }
    return out;
  }

  outputPorts(): WiringPortDefinition[] {
    const out: WiringPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      const port: WiringPortDefinition = this.ports[i];
      if (port.hasOutputEndpoint()) {
        out.push(port);
      }
    }
    return out;
  }

  bidirectionalPorts(): WiringPortDefinition[] {
    const out: WiringPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].bidirectional) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  tick(time: number): boolean {
    return this.state.tick(time);
  }

  advance(deltaTime: number): boolean {
    return this.state.advance(deltaTime);
  }

  reset(): void {
    this.state.reset();
  }

  getValue(): Value {
    return this.state.getValue();
  }

  evaluate(inputs: Value[]): Value[] {
    return this.node.evaluate(inputs);
  }
}

/* -------------------------------------------------------------------------- */
/* Attribute helpers                                                           */
/* -------------------------------------------------------------------------- */

function readAttr(attributes: WiringAttributes, key: string): string | undefined {
  const raw: string | number | undefined = attributes[key];
  if (raw === undefined || raw === null) {
    return undefined;
  }
  if (typeof raw === 'number') {
    if (!Number.isFinite(raw)) {
      throw new Error('Attribute "' + key + '" must be finite');
    }
    return String(raw);
  }
  return raw;
}

function readFirstAttr(attributes: WiringAttributes, keys: string[]): string | undefined {
  for (let i: number = 0; i < keys.length; i++) {
    const raw: string | undefined = readAttr(attributes, keys[i]);
    if (raw !== undefined) {
      return raw;
    }
  }
  return undefined;
}

function parseIntegerText(raw: string, label: string): number {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    throw new Error(label + ' must not be empty');
  }
  let start: number = 0;
  if (trimmed.charAt(0) === '+' || trimmed.charAt(0) === '-') {
    start = 1;
  }
  if (start >= trimmed.length) {
    throw new Error(label + ' must be an integer: "' + raw + '"');
  }
  for (let i: number = start; i < trimmed.length; i++) {
    const code: number = trimmed.charCodeAt(i);
    if (code < 48 || code > 57) {
      throw new Error(label + ' must be an integer: "' + raw + '"');
    }
  }
  const value: number = Number(trimmed);
  if (!Number.isSafeInteger(value)) {
    throw new Error(label + ' must be a safe integer: "' + raw + '"');
  }
  return value;
}

function readIntAttr(attributes: WiringAttributes, keys: string[], fallback: number,
  minimum: number, maximum: number, label: string): number {
  const raw: string | undefined = readFirstAttr(attributes, keys);
  if (raw === undefined) {
    return fallback;
  }
  const value: number = parseIntegerText(raw, label);
  if (value < minimum || value > maximum) {
    throw new Error(label + ' must be in ' + minimum + '..' + maximum + ': ' + value);
  }
  return value;
}

function parseWidth(attributes: WiringAttributes, fallback: number, label: string): number {
  const width: number = readIntAttr(attributes, ['width'], fallback, 1, MAX_WIDTH,
    label + ' width');
  return width;
}

function parseFacing(attributes: WiringAttributes): string {
  const raw: string | undefined = readAttr(attributes, 'facing');
  if (raw === undefined) {
    return 'east';
  }
  const facing: string = raw.trim().toLowerCase();
  if (facing !== 'east' && facing !== 'west' && facing !== 'north' &&
    facing !== 'south') {
    throw new Error('Invalid facing "' + raw + '"');
  }
  return facing;
}

function parseSelloc(attributes: WiringAttributes): string {
  const raw: string | undefined = readFirstAttr(attributes, ['selloc', 'select_loc']);
  if (raw === undefined) {
    return 'tr';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'tr' || value === 'topright' || value === 'top-right') {
    return 'tr';
  }
  if (value === 'bl' || value === 'bottomleft' || value === 'bottom-left') {
    return 'bl';
  }
  throw new Error('Invalid select location "' + raw + '"');
}

function parseTransistorType(attributes: WiringAttributes): string {
  const raw: string | undefined = readAttr(attributes, 'type');
  if (raw === undefined) {
    return 'p';
  }
  const type: string = raw.trim().toLowerCase();
  if (type === 'p' || type === 'pmos' || type === 'ptype') {
    return 'p';
  }
  if (type === 'n' || type === 'nmos' || type === 'ntype') {
    return 'n';
  }
  throw new Error('Transistor type must be "p" or "n": "' + raw + '"');
}

function parsePorTransition(attributes: WiringAttributes): string {
  const raw: string | undefined = readAttr(attributes, 'porTransition');
  if (raw === undefined) {
    return 'htol';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === '1' || value === 'htol' || value === 'hightolow' ||
    value === 'high-to-low') {
    return 'htol';
  }
  if (value === '2' || value === 'ltoh' || value === 'lowtohigh' ||
    value === 'low-to-high') {
    return 'ltoh';
  }
  throw new Error('Invalid POR transition "' + raw + '"');
}

function parsePorSize(attributes: WiringAttributes): string {
  const raw: string | undefined = readAttr(attributes, 'porsize');
  if (raw === undefined) {
    return 'wide';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === '3' || value === 'wide') {
    return 'wide';
  }
  if (value === '1' || value === 'medium') {
    return 'medium';
  }
  if (value === '2' || value === 'narrow') {
    return 'narrow';
  }
  throw new Error('Invalid POR size "' + raw + '"');
}

function checkTime(value: number, label: string): void {
  if (!Number.isFinite(value) || !Number.isSafeInteger(value) || value < 0) {
    throw new Error(label + ' must be a non-negative safe integer: ' + value);
  }
}

function sigOfValue(bit: Value): Sig {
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

function sigAt(value: Value, index: number): Sig {
  return sigOfValue(value.get(index));
}

/** Upstream error branch for unknown/invalid gate controls. */
function errorOrUnknownForInput(input: Value, width: number): Value {
  if (input.isFullyDefined()) {
    return Value.error(width);
  }
  const bits: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    const sig: Sig = sigAt(input, i);
    bits[i] = sig === Sig.UNKNOWN ? Sig.UNKNOWN : Sig.ERROR;
  }
  return Value.create(bits);
}

/* -------------------------------------------------------------------------- */
/* Clock                                                                       */
/* -------------------------------------------------------------------------- */

export class ClockState extends WiringState {
  private readonly highDuration: number;
  private readonly lowDuration: number;
  private readonly phaseOffset: number;
  private ticks: number = 0;
  private sending: Value;

  constructor(highDuration: number, lowDuration: number, phaseOffset: number) {
    super('Clock');
    if (!Number.isSafeInteger(highDuration) || highDuration < CLOCK_MIN_DURATION ||
      highDuration > CLOCK_MAX_DURATION) {
      throw new Error('Clock highDuration must be in ' + CLOCK_MIN_DURATION + '..' +
        CLOCK_MAX_DURATION);
    }
    if (!Number.isSafeInteger(lowDuration) || lowDuration < CLOCK_MIN_DURATION ||
      lowDuration > CLOCK_MAX_DURATION) {
      throw new Error('Clock lowDuration must be in ' + CLOCK_MIN_DURATION + '..' +
        CLOCK_MAX_DURATION);
    }
    if (!Number.isSafeInteger(phaseOffset) || phaseOffset < 0 ||
      phaseOffset > CLOCK_MAX_DURATION) {
      throw new Error('Clock phaseOffset must be in 0..' + CLOCK_MAX_DURATION);
    }
    if (!Number.isSafeInteger(highDuration + lowDuration)) {
      throw new Error('Clock period exceeds safe integer range');
    }
    this.highDuration = highDuration;
    this.lowDuration = lowDuration;
    this.phaseOffset = phaseOffset;
    this.sending = this.compute(0);
  }

  private compute(ticks: number): Value {
    const cycle: number = this.highDuration + this.lowDuration;
    const phase: number = ((this.phaseOffset % cycle) + cycle) % cycle;
    const isLow: boolean = ((ticks + phase) % cycle) < this.lowDuration;
    return isLow ? Value.FALSE : Value.TRUE;
  }

  private update(nextTicks: number): boolean {
    const desired: Value = this.compute(nextTicks);
    this.ticks = nextTicks;
    if (this.sending.equals(desired)) {
      return false;
    }
    this.sending = desired;
    return true;
  }

  tick(tickCount: number): boolean {
    checkTime(tickCount, 'Clock tick count');
    return this.update(tickCount);
  }

  advance(deltaTicks: number): boolean {
    checkTime(deltaTicks, 'Clock delta ticks');
    const next: number = this.ticks + deltaTicks;
    if (!Number.isSafeInteger(next)) {
      throw new Error('Clock tick count exceeds safe integer range');
    }
    return this.update(next);
  }

  reset(): void {
    this.ticks = 0;
    this.sending = this.compute(0);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.sending;
    return out;
  }

  getValue(): Value {
    return this.sending;
  }

  isHigh(): boolean {
    return this.sending.equals(Value.TRUE);
  }

  getTick(): number {
    return this.ticks;
  }

  getHighDuration(): number {
    return this.highDuration;
  }

  getLowDuration(): number {
    return this.lowDuration;
  }

  getPhaseOffset(): number {
    return this.phaseOffset;
  }

  getPeriodTicks(): number {
    return this.highDuration + this.lowDuration;
  }

  /** High time divided by full period (0..1). */
  getDutyCycle(): number {
    return this.highDuration / (this.highDuration + this.lowDuration);
  }

  /** High percentage (0..100). */
  getDutyPercent(): number {
    return 100 * this.highDuration / (this.highDuration + this.lowDuration);
  }

  /** Cycles per simulator tick. */
  getFrequency(): number {
    return 1 / (this.highDuration + this.lowDuration);
  }

  timeUnit(): string {
    return 'tick';
  }
}

function buildClock(id: string, attrs: WiringAttributes): WiringDefinition {
  const high: number = readIntAttr(attrs, ['highDuration'], 1,
    CLOCK_MIN_DURATION, CLOCK_MAX_DURATION, 'Clock highDuration');
  const low: number = readIntAttr(attrs, ['lowDuration'], 1,
    CLOCK_MIN_DURATION, CLOCK_MAX_DURATION, 'Clock lowDuration');
  const phase: number = readIntAttr(attrs, ['phaseOffset'], 0,
    0, CLOCK_MAX_DURATION, 'Clock phaseOffset');
  const state: ClockState = new ClockState(high, low, phase);
  const inputs: Port[] = new Array<Port>(0);
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(1, MIN_DELAY);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);
  const ports: WiringPortDefinition[] = new Array<WiringPortDefinition>(1);
  ports[0] = new WiringPortDefinition('output', WIRING_DIRECTION_OUTPUT,
    WIRING_DIRECTION_OUTPUT, 0, 1, 0, 0, false, -1, 0, MIN_DELAY, '');
  return new WiringDefinition('Clock', id, node, ports, state);
}

/* -------------------------------------------------------------------------- */
/* POR                                                                         */
/* -------------------------------------------------------------------------- */

export class PorState extends WiringState {
  private readonly highDurationSeconds: number;
  private readonly durationMillis: number;
  private readonly transition: string;
  private readonly initialValue: Value;
  private readonly finalValue: Value;
  private elapsedMillis: number = 0;
  private triggered: boolean = false;

  constructor(highDurationSeconds: number, transition: string) {
    super('POR');
    if (!Number.isSafeInteger(highDurationSeconds) ||
      highDurationSeconds < POR_MIN_HIGH_DURATION ||
      highDurationSeconds > POR_MAX_HIGH_DURATION) {
      throw new Error('POR PorHighDuration must be in ' + POR_MIN_HIGH_DURATION +
        '..' + POR_MAX_HIGH_DURATION);
    }
    if (transition !== 'htol' && transition !== 'ltoh') {
      throw new Error('Invalid POR transition "' + transition + '"');
    }
    this.highDurationSeconds = highDurationSeconds;
    this.durationMillis = highDurationSeconds * 1000;
    this.transition = transition;
    if (transition === 'ltoh') {
      this.initialValue = Value.FALSE;
      this.finalValue = Value.TRUE;
    } else {
      this.initialValue = Value.TRUE;
      this.finalValue = Value.FALSE;
    }
  }

  private update(nextElapsed: number): boolean {
    const nextTriggered: boolean = nextElapsed >= this.durationMillis;
    this.elapsedMillis = nextElapsed;
    if (nextTriggered === this.triggered) {
      return false;
    }
    this.triggered = nextTriggered;
    return true;
  }

  tick(elapsedMillis: number): boolean {
    checkTime(elapsedMillis, 'POR elapsed milliseconds');
    return this.update(elapsedMillis);
  }

  advance(deltaMillis: number): boolean {
    checkTime(deltaMillis, 'POR delta milliseconds');
    const next: number = this.elapsedMillis + deltaMillis;
    if (!Number.isSafeInteger(next)) {
      throw new Error('POR elapsed milliseconds exceeds safe integer range');
    }
    return this.update(next);
  }

  reset(): void {
    this.elapsedMillis = 0;
    this.triggered = false;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.getValue();
    return out;
  }

  getValue(): Value {
    return this.triggered ? this.finalValue : this.initialValue;
  }

  getValueAfterTrigger(): Value {
    return this.finalValue;
  }

  getInitialValue(): Value {
    return this.initialValue;
  }

  getFinalValue(): Value {
    return this.finalValue;
  }

  getHighDurationSeconds(): number {
    return this.highDurationSeconds;
  }

  /** Trigger time in milliseconds: upstream PorHighDuration * 1000. */
  getTriggerTimeMillis(): number {
    return this.durationMillis;
  }

  getElapsedMillis(): number {
    return this.elapsedMillis;
  }

  isTriggered(): boolean {
    return this.triggered;
  }

  getTransition(): string {
    return this.transition;
  }

  timeUnit(): string {
    return 'millisecond';
  }
}

function buildPor(id: string, attrs: WiringAttributes): WiringDefinition {
  parseFacing(attrs);
  parsePorSize(attrs);
  const transition: string = parsePorTransition(attrs);
  const high: number = readIntAttr(attrs, ['PorHighDuration'], 2,
    POR_MIN_HIGH_DURATION, POR_MAX_HIGH_DURATION, 'POR PorHighDuration');
  const state: PorState = new PorState(high, transition);
  const inputs: Port[] = new Array<Port>(0);
  const outputs: Port[] = new Array<Port>(1);
  outputs[0] = new Port(1, MIN_DELAY);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);
  const ports: WiringPortDefinition[] = new Array<WiringPortDefinition>(1);
  ports[0] = new WiringPortDefinition('output', WIRING_DIRECTION_OUTPUT,
    WIRING_DIRECTION_OUTPUT, 0, 1, 0, 0, false, -1, 0, MIN_DELAY, '');
  return new WiringDefinition('POR', id, node, ports, state);
}

/* -------------------------------------------------------------------------- */
/* Transistor / Transmission Gate                                              */
/* -------------------------------------------------------------------------- */

interface FacingDelta {
  readonly dx: number;
  readonly dy: number;
}

function facingDelta(facing: string): FacingDelta {
  if (facing === 'north') {
    return { dx: 0, dy: 1 };
  }
  if (facing === 'south') {
    return { dx: 0, dy: -1 };
  }
  if (facing === 'west') {
    return { dx: 1, dy: 0 };
  }
  return { dx: -1, dy: 0 };
}

function isFlipped(facing: string, selloc: string): boolean {
  return (facing === 'north' || facing === 'west') === (selloc === 'tr');
}

function bidirectionalConnectionNote(terminalName: string, inputIndex: number,
  outputIndex: number): string {
  return terminalName + ': attach both Endpoint(id,' + inputIndex +
    ') as a net sink and Endpoint(id,' + outputIndex +
    ') as a net driver to the same net, so the terminal can both conduct in and out.';
}

export class TransistorState extends WiringState {
  readonly width: number;
  readonly type: string;

  constructor(width: number, type: string) {
    super('Transistor');
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('Transistor width must be in 1..' + MAX_WIDTH);
    }
    if (type !== 'p' && type !== 'n') {
      throw new Error('Transistor type must be "p" or "n"');
    }
    this.width = width;
    this.type = type;
  }

  private directedOutput(input: Value, gate: Value): Value {
    const desired: Value = this.type === 'p' ? Value.FALSE : Value.TRUE;
    if (!gate.isFullyDefined()) {
      return errorOrUnknownForInput(input, this.width);
    }
    if (!gate.equals(desired)) {
      return Value.unknown(this.width);
    }
    const masked: Sig = this.type === 'p' ? Sig.ZERO : Sig.ONE;
    const bits: Sig[] = new Array<Sig>(this.width);
    for (let i: number = 0; i < this.width; i++) {
      const sig: Sig = sigAt(input, i);
      bits[i] = sig === masked ? Sig.UNKNOWN : sig;
    }
    return Value.create(bits);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const drain: Value = inputs.length > 0 ? inputs[0] : Value.unknown(this.width);
    const source: Value = inputs.length > 1 ? inputs[1] : Value.unknown(this.width);
    const gate: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const out: Value[] = new Array<Value>(2);
    out[0] = this.directedOutput(source, gate);
    out[1] = this.directedOutput(drain, gate);
    return out;
  }

  /** Conducting gate level: p-channel FALSE, n-channel TRUE. */
  getActiveGateLevel(): Value {
    return this.type === 'p' ? Value.FALSE : Value.TRUE;
  }

  /** Weak (masked) input level passed as high-impedance: p-channel 0, n-channel 1. */
  getMaskedLevel(): Value {
    return this.type === 'p' ? Value.FALSE : Value.TRUE;
  }
}

function buildTransistor(id: string, attrs: WiringAttributes): WiringDefinition {
  const type: string = parseTransistorType(attrs);
  const facing: string = parseFacing(attrs);
  const selloc: string = parseSelloc(attrs);
  const width: number = parseWidth(attrs, 1, 'Transistor');
  const delta: FacingDelta = facingDelta(facing);
  const flip: boolean = isFlipped(facing, selloc);
  const inputX: number = 40 * delta.dx;
  const inputY: number = 40 * delta.dy;
  let gateX: number;
  let gateY: number;
  if (flip) {
    gateX = 20 * (delta.dx + delta.dy);
    gateY = 20 * (-delta.dx + delta.dy);
  } else {
    gateX = 20 * (delta.dx - delta.dy);
    gateY = 20 * (delta.dx + delta.dy);
  }

  const state: TransistorState = new TransistorState(width, type);
  const inputs: Port[] = new Array<Port>(3);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  inputs[2] = new Port(1);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width, MIN_DELAY);
  outputs[1] = new Port(width, MIN_DELAY);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);

  const ports: WiringPortDefinition[] = new Array<WiringPortDefinition>(3);
  ports[0] = new WiringPortDefinition('output', WIRING_DIRECTION_INOUT,
    WIRING_DIRECTION_OUTPUT, 0, width, 0, 0, true, 0, 0, MIN_DELAY,
    bidirectionalConnectionNote('drain/output', 0, 0));
  ports[1] = new WiringPortDefinition('input', WIRING_DIRECTION_INOUT,
    WIRING_DIRECTION_INPUT, 1, width, inputX, inputY, true, 1, 1, MIN_DELAY,
    bidirectionalConnectionNote('source/input', 1, 1));
  ports[2] = new WiringPortDefinition('gate', WIRING_DIRECTION_INPUT,
    WIRING_DIRECTION_INPUT, 2, 1, gateX, gateY, false, 2, -1, MIN_DELAY, '');
  return new WiringDefinition('Transistor', id, node, ports, state);
}

export class TransmissionGateState extends WiringState {
  readonly width: number;

  constructor(width: number) {
    super('Transmission Gate');
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('Transmission Gate width must be in 1..' + MAX_WIDTH);
    }
    this.width = width;
  }

  private directedOutput(input: Value, gate0: Value, gate1: Value): Value {
    if (gate0.isFullyDefined() && gate1.isFullyDefined() && !gate0.equals(gate1)) {
      if (gate0.equals(Value.TRUE)) {
        return Value.unknown(this.width);
      }
      return input;
    }
    return errorOrUnknownForInput(input, this.width);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const drain: Value = inputs.length > 0 ? inputs[0] : Value.unknown(this.width);
    const source: Value = inputs.length > 1 ? inputs[1] : Value.unknown(this.width);
    const gate0: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const gate1: Value = inputs.length > 3 ? inputs[3] : Value.UNKNOWN;
    const out: Value[] = new Array<Value>(2);
    out[0] = this.directedOutput(source, gate0, gate1);
    out[1] = this.directedOutput(drain, gate0, gate1);
    return out;
  }
}

function buildTransmissionGate(id: string, attrs: WiringAttributes): WiringDefinition {
  const facing: string = parseFacing(attrs);
  const selloc: string = parseSelloc(attrs);
  const width: number = parseWidth(attrs, 1, 'Transmission Gate');
  const delta: FacingDelta = facingDelta(facing);
  const flip: boolean = isFlipped(facing, selloc);
  const inputX: number = 40 * delta.dx;
  const inputY: number = 40 * delta.dy;
  let gate0X: number;
  let gate0Y: number;
  let gate1X: number;
  let gate1Y: number;
  if (flip) {
    gate1X = 20 * (delta.dx - delta.dy);
    gate1Y = 20 * (delta.dx + delta.dy);
    gate0X = 20 * (delta.dx + delta.dy);
    gate0Y = 20 * (-delta.dx + delta.dy);
  } else {
    gate0X = 20 * (delta.dx - delta.dy);
    gate0Y = 20 * (delta.dx + delta.dy);
    gate1X = 20 * (delta.dx + delta.dy);
    gate1Y = 20 * (-delta.dx + delta.dy);
  }

  const state: TransmissionGateState = new TransmissionGateState(width);
  const inputs: Port[] = new Array<Port>(4);
  inputs[0] = new Port(width);
  inputs[1] = new Port(width);
  inputs[2] = new Port(1);
  inputs[3] = new Port(1);
  const outputs: Port[] = new Array<Port>(2);
  outputs[0] = new Port(width, MIN_DELAY);
  outputs[1] = new Port(width, MIN_DELAY);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);

  const ports: WiringPortDefinition[] = new Array<WiringPortDefinition>(4);
  ports[0] = new WiringPortDefinition('output', WIRING_DIRECTION_INOUT,
    WIRING_DIRECTION_OUTPUT, 0, width, 0, 0, true, 0, 0, MIN_DELAY,
    bidirectionalConnectionNote('drain/output', 0, 0));
  ports[1] = new WiringPortDefinition('input', WIRING_DIRECTION_INOUT,
    WIRING_DIRECTION_INPUT, 1, width, inputX, inputY, true, 1, 1, MIN_DELAY,
    bidirectionalConnectionNote('source/input', 1, 1));
  ports[2] = new WiringPortDefinition('gate0', WIRING_DIRECTION_INPUT,
    WIRING_DIRECTION_INPUT, 2, 1, gate0X, gate0Y, false, 2, -1, MIN_DELAY, '');
  ports[3] = new WiringPortDefinition('gate1', WIRING_DIRECTION_INPUT,
    WIRING_DIRECTION_INPUT, 3, 1, gate1X, gate1Y, false, 3, -1, MIN_DELAY, '');
  return new WiringDefinition('Transmission Gate', id, node, ports, state);
}

/* -------------------------------------------------------------------------- */
/* Do not connect                                                              */
/* -------------------------------------------------------------------------- */

export class DoNotConnectState extends WiringState {
  readonly width: number;

  constructor(width: number) {
    super('Do not connect');
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('Do not connect width must be in 1..' + MAX_WIDTH);
    }
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return new Array<Value>(0);
  }

  getValue(): Value {
    return Value.unknown(this.width);
  }

  isDangling(): boolean {
    return true;
  }

  driveCount(): number {
    return 0;
  }
}

function buildDoNotConnect(id: string, attrs: WiringAttributes): WiringDefinition {
  const width: number = parseWidth(attrs, 1, 'Do not connect');
  const state: DoNotConnectState = new DoNotConnectState(width);
  const inputs: Port[] = new Array<Port>(1);
  inputs[0] = new Port(width);
  const outputs: Port[] = new Array<Port>(0);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);
  const ports: WiringPortDefinition[] = new Array<WiringPortDefinition>(1);
  ports[0] = new WiringPortDefinition('inout', WIRING_DIRECTION_INOUT,
    WIRING_DIRECTION_INOUT, 0, width, 0, 0, true, 0, -1, MIN_DELAY,
    'Dangling terminal: attach Endpoint(id,0) as a net sink only, or leave it ' +
    'unconnected. Never attach it as a net driver (no output pin exists).');
  return new WiringDefinition('Do not connect', id, node, ports, state);
}

/* -------------------------------------------------------------------------- */
/* Factory                                                                     */
/* -------------------------------------------------------------------------- */

/**
 * Builds one of Clock, POR, Transistor, Transmission Gate or Do not connect.
 * attributes uses .circ attribute names and upstream defaults when omitted.
 */
export function createWiringStateComponent(componentName: string, id: string,
  attributes: WiringAttributes = {}): WiringDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('Wiring state component name must be a string');
  }
  const attrs: WiringAttributes = attributes === null || attributes === undefined ?
    {} : attributes;
  if (componentName === 'Clock') {
    return buildClock(id, attrs);
  }
  if (componentName === 'POR' || componentName === 'PowerOnReset' ||
    componentName === 'Power On Reset') {
    return buildPor(id, attrs);
  }
  if (componentName === 'Transistor') {
    return buildTransistor(id, attrs);
  }
  if (componentName === 'Transmission Gate' || componentName === 'TransmissionGate') {
    return buildTransmissionGate(id, attrs);
  }
  if (componentName === 'Do not connect' || componentName === 'DoNotConnect' ||
    componentName === 'NoConnect') {
    return buildDoNotConnect(id, attrs);
  }
  throw new Error('Unknown wiring state component "' + componentName + '"');
}
