/**
 * Logisim Mobile - advanced I/O, BFH and Input/Output-Extra components.
 *
 * Port order, widths, geometry and simulation rules follow upstream
 * logisim-evolution commit 0fbe8f35fdbc5f5eed3912439974052b9d721d69:
 *   BFH                  Binary to BCD, BCD to seven segment
 *   Input/Output         LED Matrix (DotMatrix), TTY, Port I/O,
 *                        Reptar Local Bus, Telnet, Real-Time Clock,
 *                        Matrix Keypad, RGB Video
 *   Input/Output-Extra   PLA (PlaRom), Digital oscilloscope, NE555
 *
 * Every factory returns an AdvancedIoDefinition holding the batched-net
 * ComponentNode plus the upstream port geometry.  Platform services are
 * isolated behind explicit interfaces:
 *   TimeSource / MonotonicClock   epoch clock for Real-Time Clock and NE555
 *   TtyOutputAdapter              optional stdout bridge for TTY
 *   TelnetServerAdapter           TCP socket bridge for Telnet
 *   ReptarBusAdapter              Spartan-6 board bus bridge
 *   VideoDisplayAdapter           optional framebuffer renderer for RGB Video
 *
 * Pure-logic behaviour is complete for BFH, PLA, LED Matrix, TTY, Port I/O,
 * Matrix Keypad, RGB Video pixel state, Digital oscilloscope, Real-Time Clock
 * (given a TimeSource) and NE555 (given a MonotonicClock / explicit advance).
 * Reptar Local Bus has no upstream simulation; its outputs are unknown until a
 * ReptarBusAdapter is supplied.  Telnet runs against an in-memory byte buffer
 * until a TelnetServerAdapter is attached.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';

/* -------------------------------------------------------------------------- */
/* Public interfaces and adapter contracts                                     */
/* -------------------------------------------------------------------------- */

export interface TimeSource {
  nowMillis(): number;
}

export interface MonotonicClock {
  nowNanos(): number;
}

export interface TtyOutputAdapter {
  write(text: string): void;
}

export interface TelnetServerAdapter {
  getPort(): number;
  hasData(): boolean;
  peek(): number;
  deleteOldest(): void;
  clear(): void;
  send(value: number): void;
  setBufferSize(size: number): void;
}

export interface ReptarBusInputs {
  wait3: Value;
  addrDataIn: Value;
  addrDataTris: Value;
  irq: Value;
}

export interface ReptarBusOutputs {
  nCS3: Value;
  nADV_ALE: Value;
  RE_nOE: Value;
  nWE: Value;
  addrDataOut: Value;
  addrLbOut: Value;
}

export interface ReptarBusAdapter {
  drive(inputs: ReptarBusInputs): ReptarBusOutputs;
}

export interface VideoDisplayAdapter {
  onPixel(x: number, y: number, rgb: number, width: number, height: number): void;
  onClear(width: number, height: number): void;
}

export class SystemTimeSource implements TimeSource {
  nowMillis(): number {
    return Date.now();
  }
}

export class SystemMonotonicClock implements MonotonicClock {
  nowNanos(): number {
    return Date.now() * 1000000;
  }
}

/** In-memory Telnet receive/send buffer matching upstream ByteBuffer semantics. */
export class LocalTelnetServer implements TelnetServerAdapter {
  private readonly port: number;
  private capacity: number;
  private data: number[] = [];
  private sent: number[] = [];

  constructor(port: number = 8000, bufferSize: number = 1024) {
    this.port = port;
    this.capacity = bufferSize < 1 ? 1 : bufferSize;
  }

  getPort(): number {
    return this.port;
  }

  getBufferSize(): number {
    return this.capacity;
  }

  setBufferSize(size: number): void {
    this.capacity = size < 1 ? 1 : size;
    this.data = [];
  }

  putByte(value: number): void {
    if (this.data.length < this.capacity) {
      this.data.push(value & 0xFF);
    }
  }

  receiveByte(value: number): void {
    this.putByte(value);
  }

  receiveBytes(values: number[]): void {
    for (let i: number = 0; i < values.length; i++) {
      this.putByte(values[i]);
    }
  }

  hasData(): boolean {
    return this.data.length > 0;
  }

  peek(): number {
    return this.data.length > 0 ? this.data[0] : -1;
  }

  deleteOldest(): void {
    if (this.data.length > 0) {
      this.data.shift();
    }
  }

  clear(): void {
    this.data = [];
  }

  send(value: number): void {
    this.sent.push(value & 0xFF);
  }

  getSentBytes(): number[] {
    return this.sent.slice();
  }

  clearSent(): void {
    this.sent = [];
  }
}

export class AdvancedIoPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly isOutput: boolean;
  readonly isInput: boolean;
  readonly index: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly delay: number;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    isOutput: boolean, index: number, nodeIndex: number, delay: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.isOutput = isOutput;
    this.isInput = !isOutput;
    this.index = index;
    this.upstreamIndex = index;
    this.nodeIndex = nodeIndex;
    this.delay = delay;
  }
}

/** Base class for component state with common convenience accessors. */
export abstract class AdvancedIoState implements Evaluator {
  protected readonly kind: string;

  constructor(kind: string) {
    this.kind = kind;
  }

  abstract evaluate(node: ComponentNode, inputs: Value[]): Value[];

  protected unsupported(operation: string): Error {
    return new Error(this.kind + ': ' + operation + ' is not supported for this component');
  }

  // TTY accessors.
  insertChar(ch: string): boolean {
    throw this.unsupported('insertChar');
  }

  insertText(text: string): void {
    throw this.unsupported('insertText');
  }

  deleteChar(): boolean {
    throw this.unsupported('deleteChar');
  }

  backspace(): boolean {
    throw this.unsupported('backspace');
  }

  clear(): void {
    throw this.unsupported('clear');
  }

  getBuffer(): string {
    throw this.unsupported('getBuffer');
  }

  getBufferLength(): number {
    throw this.unsupported('getBufferLength');
  }

  getRowString(index: number): string {
    throw this.unsupported('getRowString');
  }

  getDisplayRows(): string[] {
    throw this.unsupported('getDisplayRows');
  }

  getRows(): number {
    throw this.unsupported('getRows');
  }

  getCols(): number {
    throw this.unsupported('getCols');
  }

  getCursorRow(): number {
    throw this.unsupported('getCursorRow');
  }

  getCursorColumn(): number {
    throw this.unsupported('getCursorColumn');
  }

  setTtyOutput(adapter: TtyOutputAdapter | null): void {
    throw this.unsupported('setTtyOutput');
  }

  // Matrix accessors.
  getCell(row: number, col: number): Value {
    throw this.unsupported('getCell');
  }

  isCellLit(row: number, col: number): boolean {
    throw this.unsupported('isCellLit');
  }

  getGrid(): Value[][] {
    throw this.unsupported('getGrid');
  }

  getLitGrid(): boolean[][] {
    throw this.unsupported('getLitGrid');
  }

  getCells(): Value[] {
    throw this.unsupported('getCells');
  }

  // Keypad accessors.
  pressKey(row: number, col: number): void {
    throw this.unsupported('pressKey');
  }

  releaseKey(row: number, col: number): void {
    throw this.unsupported('releaseKey');
  }

  setKeyPressed(row: number, col: number, pressed: boolean): void {
    throw this.unsupported('setKeyPressed');
  }

  isKeyPressed(row: number, col: number): boolean {
    throw this.unsupported('isKeyPressed');
  }

  clearPressed(): void {
    throw this.unsupported('clearPressed');
  }

  getPressedMatrix(): boolean[][] {
    throw this.unsupported('getPressedMatrix');
  }

  // Port I/O accessors.
  togglePoke(index: number): void {
    throw this.unsupported('togglePoke');
  }

  setPokeValue(index: number, value: Value): void {
    throw this.unsupported('setPokeValue');
  }

  getPokeValue(index: number): Value {
    throw this.unsupported('getPokeValue');
  }

  getPinValue(index: number): Value {
    throw this.unsupported('getPinValue');
  }

  getPinValues(): Value[] {
    throw this.unsupported('getPinValues');
  }

  setBit(index: number, bit: boolean): void {
    throw this.unsupported('setBit');
  }

  getBit(index: number): boolean {
    throw this.unsupported('getBit');
  }

  toggleBit(index: number): void {
    throw this.unsupported('toggleBit');
  }

  setBits(bits: boolean[]): void {
    throw this.unsupported('setBits');
  }

  getBits(): boolean[] {
    throw this.unsupported('getBits');
  }

  // Video accessors.
  getPixel(x: number, y: number): number {
    throw this.unsupported('getPixel');
  }

  getPixelARGB(x: number, y: number): number {
    throw this.unsupported('getPixelARGB');
  }

  getFrameWidth(): number {
    throw this.unsupported('getFrameWidth');
  }

  getFrameHeight(): number {
    throw this.unsupported('getFrameHeight');
  }

  getLastX(): number {
    throw this.unsupported('getLastX');
  }

  getLastY(): number {
    throw this.unsupported('getLastY');
  }

  getLastColor(): number {
    throw this.unsupported('getLastColor');
  }

  clearVideo(): void {
    throw this.unsupported('clearVideo');
  }

  setVideoAdapter(adapter: VideoDisplayAdapter | null): void {
    throw this.unsupported('setVideoAdapter');
  }

  // Oscilloscope accessors.
  getDiagramState(row: number, cell: number): boolean | null {
    throw this.unsupported('getDiagramState');
  }

  getUsedCell(): number {
    throw this.unsupported('getUsedCell');
  }

  getClockNumber(): number {
    throw this.unsupported('getClockNumber');
  }

  isMoveBack(): boolean {
    throw this.unsupported('isMoveBack');
  }

  clearDiagram(): void {
    throw this.unsupported('clearDiagram');
  }

  // Telnet accessors.
  setTelnetBackend(backend: TelnetServerAdapter | null): void {
    throw this.unsupported('setTelnetBackend');
  }

  getTelnetBackend(): TelnetServerAdapter | null {
    throw this.unsupported('getTelnetBackend');
  }

  // Real-time clock accessors.
  setTimeSource(source: TimeSource | null): void {
    throw this.unsupported('setTimeSource');
  }

  getLastEpochMillis(): number {
    throw this.unsupported('getLastEpochMillis');
  }

  // NE555 accessors.
  setMonotonicClock(clock: MonotonicClock | null): void {
    throw this.unsupported('setMonotonicClock');
  }

  advanceBySeconds(seconds: number): boolean {
    throw this.unsupported('advanceBySeconds');
  }

  isOutputHigh(): boolean {
    throw this.unsupported('isOutputHigh');
  }

  isDischarging(): boolean {
    throw this.unsupported('isDischarging');
  }

  isTimerRunning(): boolean {
    throw this.unsupported('isTimerRunning');
  }

  isTimerWaiting(): boolean {
    throw this.unsupported('isTimerWaiting');
  }

  getCapVoltage(): number {
    throw this.unsupported('getCapVoltage');
  }

  getTimerPeriod(): number {
    throw this.unsupported('getTimerPeriod');
  }

  getTimerFrequency(): number {
    throw this.unsupported('getTimerFrequency');
  }

  // Reptar adapter.
  setReptarAdapter(adapter: ReptarBusAdapter | null): void {
    throw this.unsupported('setReptarAdapter');
  }

  // PLA accessors.
  getOutputValue(): Value {
    throw this.unsupported('getOutputValue');
  }

  getPlaOutputValues(): Value[] {
    throw this.unsupported('getPlaOutputValues');
  }

  getPlaInputValues(): Value[] {
    throw this.unsupported('getPlaInputValues');
  }

  getAndCount(): number {
    throw this.unsupported('getAndCount');
  }
}

export class AdvancedIoDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: AdvancedIoPortDefinition[];
  readonly state: AdvancedIoState;
  readonly attributes: Record<string, string>;

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: AdvancedIoPortDefinition[], state: AdvancedIoState,
    attributes: Record<string, string>) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
    this.state = state;
    this.attributes = attributes;
  }

  inputPorts(): AdvancedIoPortDefinition[] {
    const out: AdvancedIoPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (!this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): AdvancedIoPortDefinition[] {
    const out: AdvancedIoPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): AdvancedIoPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name || this.ports[i].name.toLowerCase() === lower) {
        return this.ports[i];
      }
    }
    return null;
  }

  evaluate(inputs: Value[]): Value[] {
    return this.node.evaluate(inputs);
  }

  // Common convenience delegates.
  pressKey(row: number, col: number): void {
    this.state.pressKey(row, col);
  }

  releaseKey(row: number, col: number): void {
    this.state.releaseKey(row, col);
  }

  setKeyPressed(row: number, col: number, pressed: boolean): void {
    this.state.setKeyPressed(row, col, pressed);
  }

  isKeyPressed(row: number, col: number): boolean {
    return this.state.isKeyPressed(row, col);
  }

  clearPressed(): void {
    this.state.clearPressed();
  }

  getPressedMatrix(): boolean[][] {
    return this.state.getPressedMatrix();
  }

  insertChar(ch: string): boolean {
    return this.state.insertChar(ch);
  }

  insertText(text: string): void {
    this.state.insertText(text);
  }

  deleteChar(): boolean {
    return this.state.deleteChar();
  }

  backspace(): boolean {
    return this.state.backspace();
  }

  clear(): void {
    this.state.clear();
  }

  getBuffer(): string {
    return this.state.getBuffer();
  }

  getBufferLength(): number {
    return this.state.getBufferLength();
  }

  getRowString(index: number): string {
    return this.state.getRowString(index);
  }

  getDisplayRows(): string[] {
    return this.state.getDisplayRows();
  }

  getRows(): number {
    return this.state.getRows();
  }

  getCols(): number {
    return this.state.getCols();
  }

  getCursorRow(): number {
    return this.state.getCursorRow();
  }

  getCursorColumn(): number {
    return this.state.getCursorColumn();
  }

  getCell(row: number, col: number): Value {
    return this.state.getCell(row, col);
  }

  isCellLit(row: number, col: number): boolean {
    return this.state.isCellLit(row, col);
  }

  getGrid(): Value[][] {
    return this.state.getGrid();
  }

  getLitGrid(): boolean[][] {
    return this.state.getLitGrid();
  }

  getCells(): Value[] {
    return this.state.getCells();
  }

  togglePoke(index: number): void {
    this.state.togglePoke(index);
  }

  setPokeValue(index: number, value: Value): void {
    this.state.setPokeValue(index, value);
  }

  getPokeValue(index: number): Value {
    return this.state.getPokeValue(index);
  }

  getPinValue(index: number): Value {
    return this.state.getPinValue(index);
  }

  getPinValues(): Value[] {
    return this.state.getPinValues();
  }

  setBit(index: number, bit: boolean): void {
    this.state.setBit(index, bit);
  }

  getBit(index: number): boolean {
    return this.state.getBit(index);
  }

  toggleBit(index: number): void {
    this.state.toggleBit(index);
  }

  setBits(bits: boolean[]): void {
    this.state.setBits(bits);
  }

  getBits(): boolean[] {
    return this.state.getBits();
  }

  getPixel(x: number, y: number): number {
    return this.state.getPixel(x, y);
  }

  getPixelARGB(x: number, y: number): number {
    return this.state.getPixelARGB(x, y);
  }

  getFrameWidth(): number {
    return this.state.getFrameWidth();
  }

  getFrameHeight(): number {
    return this.state.getFrameHeight();
  }

  getLastX(): number {
    return this.state.getLastX();
  }

  getLastY(): number {
    return this.state.getLastY();
  }

  getLastColor(): number {
    return this.state.getLastColor();
  }

  clearVideo(): void {
    this.state.clearVideo();
  }

  getDiagramState(row: number, cell: number): boolean | null {
    return this.state.getDiagramState(row, cell);
  }

  getUsedCell(): number {
    return this.state.getUsedCell();
  }

  getClockNumber(): number {
    return this.state.getClockNumber();
  }

  isMoveBack(): boolean {
    return this.state.isMoveBack();
  }

  clearDiagram(): void {
    this.state.clearDiagram();
  }

  setTimeSource(source: TimeSource | null): void {
    this.state.setTimeSource(source);
  }

  setMonotonicClock(clock: MonotonicClock | null): void {
    this.state.setMonotonicClock(clock);
  }

  advanceBySeconds(seconds: number): boolean {
    return this.state.advanceBySeconds(seconds);
  }

  isOutputHigh(): boolean {
    return this.state.isOutputHigh();
  }

  isDischarging(): boolean {
    return this.state.isDischarging();
  }

  isTimerRunning(): boolean {
    return this.state.isTimerRunning();
  }

  isTimerWaiting(): boolean {
    return this.state.isTimerWaiting();
  }

  getCapVoltage(): number {
    return this.state.getCapVoltage();
  }

  getTimerPeriod(): number {
    return this.state.getTimerPeriod();
  }

  getTimerFrequency(): number {
    return this.state.getTimerFrequency();
  }

  setTtyOutput(adapter: TtyOutputAdapter | null): void {
    this.state.setTtyOutput(adapter);
  }

  setTelnetBackend(backend: TelnetServerAdapter | null): void {
    this.state.setTelnetBackend(backend);
  }

  getTelnetBackend(): TelnetServerAdapter | null {
    return this.state.getTelnetBackend();
  }

  setReptarAdapter(adapter: ReptarBusAdapter | null): void {
    this.state.setReptarAdapter(adapter);
  }

  setVideoAdapter(adapter: VideoDisplayAdapter | null): void {
    this.state.setVideoAdapter(adapter);
  }

  getOutputValue(): Value {
    return this.state.getOutputValue();
  }

  getPlaOutputValues(): Value[] {
    return this.state.getPlaOutputValues();
  }

  getPlaInputValues(): Value[] {
    return this.state.getPlaInputValues();
  }

  getAndCount(): number {
    return this.state.getAndCount();
  }
}

/* -------------------------------------------------------------------------- */
/* Shared helpers                                                              */
/* -------------------------------------------------------------------------- */

function attrString(attributes: Record<string, string>, name: string): string | undefined {
  if (attributes === null || attributes === undefined) {
    return undefined;
  }
  const direct: string | undefined = attributes[name];
  if (direct !== undefined) {
    return direct;
  }
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    const key: string = keys[i];
    if (key.toLowerCase() === lower) {
      return attributes[key];
    }
  }
  return undefined;
}

function readBoolAttr(attributes: Record<string, string>, name: string,
  defaultValue: boolean, component: string): boolean {
  const raw: string | undefined = attrString(attributes, name);
  if (raw === undefined) {
    return defaultValue;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'true' || value === '1') {
    return true;
  }
  if (value === 'false' || value === '0') {
    return false;
  }
  throw new Error(component + ': ' + name + ' must be true or false, found "' + raw + '"');
}

function readIntAttr(attributes: Record<string, string>, name: string, defaultValue: number,
  minimum: number, maximum: number, component: string): number {
  const raw: string | undefined = attrString(attributes, name);
  if (raw === undefined) {
    return defaultValue;
  }
  const text: string = raw.trim();
  if (text.length === 0) {
    throw new Error(component + ': ' + name + ' is empty');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    throw new Error(component + ': invalid integer for ' + name + ': "' + raw + '"');
  }
  if (value < minimum || value > maximum) {
    throw new Error(component + ': ' + name + ' must be in ' + minimum + '..' + maximum);
  }
  return value;
}

function readWidthAttr(attributes: Record<string, string>, name: string, fallbackName: string,
  defaultValue: number, minimum: number, maximum: number, component: string): number {
  let raw: string | undefined = attrString(attributes, name);
  if (raw === undefined && fallbackName.length > 0) {
    raw = attrString(attributes, fallbackName);
  }
  if (raw === undefined) {
    return defaultValue;
  }
  let text: string = raw.trim();
  if (text.startsWith('/')) {
    text = text.substring(1);
  }
  if (text.length === 0) {
    throw new Error(component + ': ' + name + ' is empty');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value) || value < minimum || value > maximum) {
    throw new Error(component + ': ' + name + ' must be an integer in ' +
      minimum + '..' + maximum + ', found "' + raw + '"');
  }
  return value;
}

function readFacingAttr(attributes: Record<string, string>, defaultValue: string,
  component: string): string {
  const raw: string | undefined = attrString(attributes, 'facing');
  if (raw === undefined) {
    return defaultValue;
  }
  const value: string = raw.trim().toLowerCase();
  if (value !== 'east' && value !== 'west' && value !== 'north' && value !== 'south') {
    throw new Error(component + ': invalid facing "' + raw + '"');
  }
  return value;
}

function readTriggerAttr(attributes: Record<string, string>, component: string): string {
  let raw: string | undefined = attrString(attributes, 'trigger');
  if (raw === undefined) {
    raw = attrString(attributes, 'edgetrigger');
  }
  if (raw === undefined) {
    return 'rising';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'rising' || value === 'falling') {
    return value;
  }
  throw new Error(component + ': invalid trigger "' + raw + '"');
}

function readSelectLocAttr(attributes: Record<string, string>, component: string): string {
  let raw: string | undefined = attrString(attributes, 'selectloc');
  if (raw === undefined) {
    raw = attrString(attributes, 'selloc');
  }
  if (raw === undefined) {
    return 'bl';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'bl' || value === 'bottom_left' || value === 'bottom-left') {
    return 'bl';
  }
  if (value === 'tr' || value === 'top_right' || value === 'top-right') {
    return 'tr';
  }
  throw new Error(component + ': invalid selloc "' + raw + '"');
}

function sigOf(value: Value): Sig {
  if (value.equals(Value.TRUE)) {
    return Sig.ONE;
  }
  if (value.equals(Value.FALSE)) {
    return Sig.ZERO;
  }
  if (value.equals(Value.UNKNOWN)) {
    return Sig.UNKNOWN;
  }
  return Sig.ERROR;
}

function isFullyKnown(value: Value): boolean {
  return value !== null && value !== undefined && value.width() > 0 && value.isFullyDefined();
}

/** Mirrors upstream Value.toLongValue(): -1 when any bit is X or E. */
function valueToLong(value: Value): number {
  if (!isFullyKnown(value)) {
    return -1;
  }
  let result: number = 0;
  let factor: number = 1;
  const width: number = value.width();
  for (let i: number = 0; i < width; i++) {
    if (value.get(i).equals(Value.TRUE)) {
      result += factor;
    }
    factor = factor * 2;
  }
  return result;
}

/** Known Value from a JS number, truncated and masked to width bits (two's complement). */
function numberToValue(width: number, value: number): Value {
  if (width <= 0) {
    return Value.NIL;
  }
  const bits: boolean[] = new Array<boolean>(width);
  let remaining: number = Number.isFinite(value) ? Math.trunc(value) : 0;
  for (let i: number = 0; i < width; i++) {
    let bit: number = remaining % 2;
    if (bit < 0) {
      bit += 2;
    }
    bits[i] = bit === 1;
    remaining = (remaining - bit) / 2;
  }
  return Value.known(width, bits);
}

function valueBits(value: Value, width: number): Value[] {
  const out: Value[] = new Array<Value>(width);
  for (let i: number = 0; i < width; i++) {
    out[i] = i < value.width() ? value.get(i) : Value.ERROR;
  }
  return out;
}

function bitExact(value: Value, desired: boolean): boolean {
  return value !== null && value !== undefined && value.width() === 1 &&
    value.equals(desired ? Value.TRUE : Value.FALSE);
}

function copyAttrs(attributes: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  if (attributes === null || attributes === undefined) {
    return out;
  }
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    const key: string = keys[i];
    out[key] = attributes[key];
  }
  return out;
}

class PortSeed {
  readonly name: string;
  readonly isOutput: boolean;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly delay: number;

  constructor(name: string, isOutput: boolean, width: number, dx: number, dy: number,
    delay: number = MIN_DELAY) {
    this.name = name;
    this.isOutput = isOutput;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.delay = delay;
  }
}

function makeAdvancedDefinition(componentName: string, id: string, seeds: PortSeed[],
  state: AdvancedIoState, attributes: Record<string, string>): AdvancedIoDefinition {
  const inputs: Port[] = [];
  const outputs: Port[] = [];
  const ports: AdvancedIoPortDefinition[] = [];
  let inputIndex: number = 0;
  let outputIndex: number = 0;
  for (let i: number = 0; i < seeds.length; i++) {
    const seed: PortSeed = seeds[i];
    let nodeIndex: number;
    if (seed.isOutput) {
      outputs.push(new Port(seed.width, seed.delay));
      nodeIndex = outputIndex;
      outputIndex += 1;
    } else {
      inputs.push(new Port(seed.width));
      nodeIndex = inputIndex;
      inputIndex += 1;
    }
    ports.push(new AdvancedIoPortDefinition(seed.name, seed.isOutput ? 'output' : 'input',
      seed.width, seed.dx, seed.dy, seed.isOutput, i, nodeIndex,
      seed.isOutput ? seed.delay : MIN_DELAY));
  }
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, state);
  return new AdvancedIoDefinition(componentName, id, node, ports, state, copyAttrs(attributes));
}

/* -------------------------------------------------------------------------- */
/* BFH: Binary to BCD converter                                                */
/* -------------------------------------------------------------------------- */

export class BinaryToBcdState extends AdvancedIoState {
  readonly binBits: number;
  readonly digitCount: number;

  constructor(binBits: number) {
    super('Binary to BCD');
    this.binBits = binBits;
    this.digitCount = Math.floor(Math.log10(Math.pow(2, binBits))) + 1;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const input: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    let binValue: number = isFullyKnown(input) ? valueToLong(input) : -1;
    const out: Value[] = new Array<Value>(this.digitCount);
    for (let i: number = this.digitCount; i > 0; i--) {
      const value: number = Math.pow(10, i - 1);
      const number: number = Math.trunc(binValue / value);
      out[i - 1] = numberToValue(4, number);
      binValue -= number * value;
    }
    return out;
  }
}

function makeBinaryToBcd(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'Binary to BCD';
  const bits: number = readWidthAttr(attributes, 'binvalue', 'width', 9, 4, 13, component);
  const state: BinaryToBcdState = new BinaryToBcdState(bits);
  const n: number = state.digitCount;
  const seeds: PortSeed[] = [];
  seeds.push(new PortSeed('Bin', false, bits, -30, 0));
  for (let i: number = 1; i <= n; i++) {
    const x: number = (n - i) * 60;
    let name: string = '1';
    for (let k: number = 1; k < i; k++) {
      name += '0';
    }
    seeds.push(new PortSeed(name, true, 4, x, -20));
  }
  return makeAdvancedDefinition('Binary to BCD', id, seeds, state, attributes);
}

/* -------------------------------------------------------------------------- */
/* BFH: BCD to seven segment decoder                                           */
/* -------------------------------------------------------------------------- */

const BCD_SEVEN_MASKS: number[] = [
  0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F
];

export class BcdToSevenSegmentState extends AdvancedIoState {
  constructor() {
    super('BCD to seven segment');
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(7);
    const bcd: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    if (isFullyKnown(bcd) && !bcd.isErrorValue()) {
      const digit: number = valueToLong(bcd);
      if (digit >= 0 && digit <= 9) {
        const mask: number = BCD_SEVEN_MASKS[digit];
        for (let i: number = 0; i < 7; i++) {
          out[i] = ((mask >> i) & 1) !== 0 ? Value.TRUE : Value.FALSE;
        }
        return out;
      }
    }
    for (let i: number = 0; i < 7; i++) {
      out[i] = Value.UNKNOWN;
    }
    return out;
  }
}

function makeBcdToSevenSegment(id: string, attributes: Record<string, string>):
  AdvancedIoDefinition {
  const state: BcdToSevenSegmentState = new BcdToSevenSegmentState();
  const seeds: PortSeed[] = [
    new PortSeed('Segment_A', true, 1, 20, 0),
    new PortSeed('Segment_B', true, 1, 30, 0),
    new PortSeed('Segment_C', true, 1, 20, 60),
    new PortSeed('Segment_D', true, 1, 10, 60),
    new PortSeed('Segment_E', true, 1, 0, 60),
    new PortSeed('Segment_F', true, 1, 10, 0),
    new PortSeed('Segment_G', true, 1, 0, 0),
    new PortSeed('BCD', false, 4, 10, 80)
  ];
  return makeAdvancedDefinition('BCD to seven segment', id, seeds, state, attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output-Extra: PLA (PlaRom / Programmable Logic Array)                 */
/* -------------------------------------------------------------------------- */

export class PlaState extends AdvancedIoState {
  readonly inputs: number;
  readonly outputs: number;
  readonly andCount: number;
  selectionLow: boolean = true;
  private inputAnd: boolean[][];
  private andOutput: boolean[][];
  private inputValue: Value[];
  private andValue: Value[];
  private outputValue: Value[];

  constructor(inputs: number, andCount: number, outputs: number, contents: string) {
    super('PLA');
    this.inputs = inputs;
    this.outputs = outputs;
    this.andCount = andCount;
    this.inputAnd = new Array<boolean[]>(andCount);
    this.andOutput = new Array<boolean[]>(andCount);
    for (let r: number = 0; r < andCount; r++) {
      const inRow: boolean[] = new Array<boolean>(inputs * 2);
      const outRow: boolean[] = new Array<boolean>(outputs);
      for (let c: number = 0; c < inputs * 2; c++) {
        inRow[c] = false;
      }
      for (let c: number = 0; c < outputs; c++) {
        outRow[c] = false;
      }
      this.inputAnd[r] = inRow;
      this.andOutput[r] = outRow;
    }
    this.inputValue = new Array<Value>(inputs);
    this.andValue = new Array<Value>(andCount);
    this.outputValue = new Array<Value>(outputs);
    for (let i: number = 0; i < inputs; i++) {
      this.inputValue[i] = Value.UNKNOWN;
    }
    for (let i: number = 0; i < andCount; i++) {
      this.andValue[i] = Value.ERROR;
    }
    for (let i: number = 0; i < outputs; i++) {
      this.outputValue[i] = Value.ERROR;
    }
    this.decodeContents(contents);
  }

  private decodeContents(contents: string): void {
    if (contents === null || contents === undefined) {
      this.setAndValue();
      this.setOutputValue();
      return;
    }
    const trimmed: string = contents.trim();
    if (trimmed.length === 0) {
      this.setAndValue();
      this.setOutputValue();
      return;
    }
    const tokens: string[] = trimmed.split(/\s+/);
    let node: number = 0;
    for (let t: number = 0; t < tokens.length; t++) {
      const token: string = tokens[t];
      if (token.length === 0) {
        continue;
      }
      const star: number = token.indexOf('*');
      if (star >= 0) {
        const valueText: string = token.substring(0, star);
        const countText: string = token.substring(star + 1);
        const value: number = Number(valueText);
        const count: number = Number(countText);
        if (!Number.isSafeInteger(value) || !Number.isSafeInteger(count) || count < 0) {
          throw new Error('PLA: invalid contents token "' + token + '"');
        }
        for (let k: number = 0; k < count; k++) {
          this.writeData(value, node);
          node++;
        }
      } else {
        const value: number = Number(token);
        if (!Number.isSafeInteger(value)) {
          throw new Error('PLA: invalid contents token "' + token + '"');
        }
        this.writeData(value, node);
        node++;
      }
    }
    this.setAndValue();
    this.setOutputValue();
  }

  private writeData(value: number, node: number): void {
    const firstSize: number = this.inputs * this.andCount;
    if (node < firstSize) {
      const row: number = Math.floor(node / this.inputs);
      const column: number = node - row * this.inputs;
      if (value === 1) {
        this.inputAnd[row][column * 2] = true;
        this.inputAnd[row][column * 2 + 1] = false;
      } else if (value === 2) {
        this.inputAnd[row][column * 2] = false;
        this.inputAnd[row][column * 2 + 1] = true;
      } else if (value === 0) {
        this.inputAnd[row][column * 2] = false;
        this.inputAnd[row][column * 2 + 1] = false;
      }
    } else if (node < firstSize + this.outputs * this.andCount) {
      const n: number = node - firstSize;
      const row: number = Math.floor(n / this.outputs);
      const column: number = n - row * this.outputs;
      if (value === 1) {
        this.andOutput[row][column] = true;
      } else if (value === 0) {
        this.andOutput[row][column] = false;
      }
    }
  }

  private setAndValue(): void {
    for (let i: number = 0; i < this.andCount; i++) {
      this.andValue[i] = Value.TRUE;
      let hasDot: boolean = false;
      for (let j: number = 0; j < this.inputs * 2; j++) {
        if (this.inputAnd[i][j]) {
          hasDot = true;
          if (j % 2 === 0) {
            const input: Value = this.inputValue[Math.floor(j / 2)];
            if (!input.isFullyDefined()) {
              this.andValue[i] = Value.ERROR;
            } else if (input.equals(Value.TRUE)) {
              this.andValue[i] = Value.FALSE;
              break;
            }
          } else {
            const input: Value = this.inputValue[Math.floor((j - 1) / 2)];
            if (!input.isFullyDefined()) {
              this.andValue[i] = Value.ERROR;
            } else if (input.equals(Value.FALSE)) {
              this.andValue[i] = Value.FALSE;
              break;
            }
          }
        }
      }
      if (!hasDot) {
        this.andValue[i] = Value.ERROR;
      }
    }
  }

  private setOutputValue(): void {
    for (let i: number = 0; i < this.outputs; i++) {
      this.outputValue[i] = Value.FALSE;
      let hasDot: boolean = false;
      for (let j: number = 0; j < this.andCount; j++) {
        if (this.andOutput[j][i]) {
          this.outputValue[i] = this.outputValue[i].or(this.andValue[j]);
          hasDot = true;
        }
      }
      if (!hasDot) {
        this.outputValue[i] = Value.ERROR;
      }
    }
  }

  private setInputsFromPort(portValue: Value): void {
    for (let i: number = 0; i < this.inputs; i++) {
      const sourceBit: number = this.inputs - 1 - i;
      this.inputValue[i] = sourceBit < portValue.width() ?
        portValue.get(sourceBit) : Value.ERROR;
    }
    this.setAndValue();
    this.setOutputValue();
  }

  private getOutputBusValue(): Value {
    const bits: Sig[] = new Array<Sig>(this.outputs);
    for (let i: number = 0; i < this.outputs; i++) {
      bits[i] = sigOf(this.outputValue[this.outputs - 1 - i]);
    }
    return Value.create(bits);
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const inputBus: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const cs: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const out: Value[] = new Array<Value>(1);
    if (bitExact(cs, false) && !this.selectionLow ||
      bitExact(cs, true) && this.selectionLow) {
      out[0] = Value.unknown(this.outputs);
      return out;
    }
    this.setInputsFromPort(inputBus);
    out[0] = this.getOutputBusValue();
    return out;
  }

  getOutputValue(): Value {
    return this.getOutputBusValue();
  }

  getPlaOutputValues(): Value[] {
    const out: Value[] = new Array<Value>(this.outputs);
    for (let i: number = 0; i < this.outputs; i++) {
      out[i] = this.outputValue[i];
    }
    return out;
  }

  getPlaInputValues(): Value[] {
    const out: Value[] = new Array<Value>(this.inputs);
    for (let i: number = 0; i < this.inputs; i++) {
      out[i] = this.inputValue[i];
    }
    return out;
  }

  getAndValues(): Value[] {
    const out: Value[] = new Array<Value>(this.andCount);
    for (let i: number = 0; i < this.andCount; i++) {
      out[i] = this.andValue[i];
    }
    return out;
  }

  getAndCount(): number {
    return this.andCount;
  }
}

function makePlaRom(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'PLA';
  const inputs: number = readIntAttr(attributes, 'inputs', 4, 1, 32, component);
  const andCount: number = readIntAttr(attributes, 'and', 4, 1, 32, component);
  const outputs: number = readIntAttr(attributes, 'outputs', 4, 1, 32, component);
  let contents: string | undefined = attrString(attributes, 'Contents');
  if (contents === undefined) {
    contents = attrString(attributes, 'contents');
  }
  const state: PlaState = new PlaState(inputs, andCount, outputs,
    contents === undefined ? '' : contents);
  let selectRaw: string | undefined = attrString(attributes, 'Select');
  if (selectRaw === undefined) {
    selectRaw = attrString(attributes, 'selection');
  }
  if (selectRaw !== undefined) {
    const s: string = selectRaw.trim().toLowerCase();
    if (s === 'high' || s === '1' || s === 'active_high') {
      state.selectionLow = false;
    } else if (s === 'low' || s === '0' || s === 'active_low') {
      state.selectionLow = true;
    } else {
      throw new Error(component + ': invalid Select "' + selectRaw + '"');
    }
  }
  const seeds: PortSeed[] = [
    new PortSeed('in', false, inputs, 0, 0),
    new PortSeed('out', true, outputs, 60, 0, 10),
    new PortSeed('sel', false, 1, 30, 30)
  ];
  return makeAdvancedDefinition('PLA', id, seeds, state, attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: LED Matrix (DotMatrix)                                        */
/* -------------------------------------------------------------------------- */

export class LedMatrixState extends AdvancedIoState {
  readonly rows: number;
  readonly cols: number;
  readonly inputType: string;
  readonly persistTicks: number;
  private grid: Value[];
  private persistTo: number[];
  private tick: number = 0;

  constructor(rows: number, cols: number, inputType: string, persistTicks: number) {
    super('LED Matrix');
    this.rows = rows;
    this.cols = cols;
    this.inputType = inputType;
    this.persistTicks = persistTicks;
    this.grid = new Array<Value>(rows * cols);
    this.persistTo = new Array<number>(rows * cols);
    for (let i: number = 0; i < rows * cols; i++) {
      this.grid[i] = Value.UNKNOWN;
      this.persistTo[i] = -1;
    }
  }

  private static isTrue(value: Value): boolean {
    return value.equals(Value.TRUE);
  }

  private setColumn(index: number, vector: Value, persist: number): void {
    let location: number = (this.rows - 1) * this.cols + index;
    const stride: number = -this.cols;
    const values: Value[] = valueBits(vector, this.rows);
    for (let i: number = 0; i < values.length; i++) {
      const value: Value = values[i];
      if (LedMatrixState.isTrue(this.grid[location])) {
        this.persistTo[location] = persist - 1;
      }
      this.grid[location] = value;
      if (LedMatrixState.isTrue(value)) {
        this.persistTo[location] = persist;
      }
      location += stride;
    }
  }

  private setRow(index: number, vector: Value, persist: number): void {
    let location: number = (index + 1) * this.cols - 1;
    const stride: number = -1;
    const values: Value[] = valueBits(vector, this.cols);
    for (let i: number = 0; i < values.length; i++) {
      const value: Value = values[i];
      if (LedMatrixState.isTrue(this.grid[location])) {
        this.persistTo[location] = persist - 1;
      }
      this.grid[location] = value;
      if (LedMatrixState.isTrue(value)) {
        this.persistTo[location] = persist;
      }
      location += stride;
    }
  }

  private setSelect(rowVector: Value, colVector: Value, persist: number): void {
    const rowValues: Value[] = valueBits(rowVector, this.rows);
    const colValues: Value[] = valueBits(colVector, this.cols);
    let location: number = 0;
    for (let i: number = rowValues.length - 1; i >= 0; i--) {
      let wholeRow: Value = rowValues[i];
      if (wholeRow.equals(Value.TRUE)) {
        for (let j: number = colValues.length - 1; j >= 0; j--) {
          const value: Value = colValues[colValues.length - 1 - j];
          if (LedMatrixState.isTrue(this.grid[location])) {
            this.persistTo[location] = persist - 1;
          }
          this.grid[location] = value;
          if (LedMatrixState.isTrue(value)) {
            this.persistTo[location] = persist;
          }
          location++;
        }
      } else {
        if (!wholeRow.equals(Value.FALSE)) {
          wholeRow = Value.ERROR;
        }
        for (let j: number = colValues.length - 1; j >= 0; j--) {
          if (LedMatrixState.isTrue(this.grid[location])) {
            this.persistTo[location] = persist - 1;
          }
          this.grid[location] = wholeRow;
          location++;
        }
      }
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const current: number = this.tick;
    const persist: number = current + this.persistTicks;
    if (this.inputType === 'row') {
      for (let i: number = 0; i < this.rows; i++) {
        this.setRow(i, i < inputs.length ? inputs[i] : Value.ERROR, persist);
      }
    } else if (this.inputType === 'column') {
      for (let i: number = 0; i < this.cols; i++) {
        this.setColumn(i, i < inputs.length ? inputs[i] : Value.ERROR, persist);
      }
    } else {
      const colVector: Value = inputs.length > 0 ? inputs[0] : Value.ERROR;
      const rowVector: Value = inputs.length > 1 ? inputs[1] : Value.ERROR;
      this.setSelect(rowVector, colVector, persist);
    }
    this.tick = current + 1;
    return new Array<Value>(0);
  }

  private checkCell(row: number, col: number): number {
    if (!Number.isSafeInteger(row) || row < 0 || row >= this.rows ||
      !Number.isSafeInteger(col) || col < 0 || col >= this.cols) {
      throw new Error('LED Matrix: cell (' + row + ',' + col + ') is out of range');
    }
    return row * this.cols + col;
  }

  getCell(row: number, col: number): Value {
    const location: number = this.checkCell(row, col);
    let result: Value = this.grid[location];
    if (result.equals(Value.FALSE) && this.persistTo[location] - this.tick >= 0) {
      result = Value.TRUE;
    }
    return result;
  }

  isCellLit(row: number, col: number): boolean {
    return this.getCell(row, col).equals(Value.TRUE);
  }

  getCells(): Value[] {
    const out: Value[] = [];
    for (let r: number = 0; r < this.rows; r++) {
      for (let c: number = 0; c < this.cols; c++) {
        out.push(this.getCell(r, c));
      }
    }
    return out;
  }

  getGrid(): Value[][] {
    const out: Value[][] = [];
    for (let r: number = 0; r < this.rows; r++) {
      const row: Value[] = [];
      for (let c: number = 0; c < this.cols; c++) {
        row.push(this.getCell(r, c));
      }
      out.push(row);
    }
    return out;
  }

  getLitGrid(): boolean[][] {
    const out: boolean[][] = [];
    for (let r: number = 0; r < this.rows; r++) {
      const row: boolean[] = [];
      for (let c: number = 0; c < this.cols; c++) {
        row.push(this.isCellLit(r, c));
      }
      out.push(row);
    }
    return out;
  }
}

function makeLedMatrix(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'LED Matrix';
  const cols: number = readWidthAttr(attributes, 'matrixcols', '', 5, 1, MAX_WIDTH, component);
  const rows: number = readWidthAttr(attributes, 'matrixrows', '', 7, 1, MAX_WIDTH, component);
  let inputType: string = 'column';
  const inputRaw: string | undefined = attrString(attributes, 'inputtype');
  if (inputRaw !== undefined) {
    const value: string = inputRaw.trim().toLowerCase();
    if (value === 'column' || value === 'row' || value === 'select') {
      inputType = value;
    } else {
      throw new Error(component + ': invalid inputtype "' + inputRaw + '"');
    }
  }
  const selectLoc: string = readSelectLocAttr(attributes, component);
  const persist: number = readIntAttr(attributes, 'persist', 0, 0, 2147483647, component);
  const dotRaw: string | undefined = attrString(attributes, 'dotshape');
  if (dotRaw !== undefined) {
    const shape: string = dotRaw.trim().toLowerCase();
    if (shape !== 'circle' && shape !== 'square' && shape !== 'clustersegment') {
      throw new Error(component + ': invalid dotshape "' + dotRaw + '"');
    }
  }
  const seeds: PortSeed[] = [];
  if (inputType === 'column') {
    const y: number = selectLoc === 'bl' ? 0 : rows * -10;
    for (let i: number = 0; i < cols; i++) {
      seeds.push(new PortSeed('col' + i, false, rows, 10 * i, y));
    }
  } else if (inputType === 'row') {
    const x: number = selectLoc === 'bl' ? 0 : cols * 10;
    for (let i: number = 0; i < rows; i++) {
      seeds.push(new PortSeed('row' + i, false, cols, x, 10 * i));
    }
  } else {
    if (rows <= 1) {
      seeds.push(new PortSeed('columns', false, cols, 0, 0));
      seeds.push(new PortSeed('rows', false, rows, 10 * cols, 0));
    } else {
      const dx: number = selectLoc === 'bl' ? 0 : cols * 10;
      seeds.push(new PortSeed('columns', false, cols, dx, 0));
      seeds.push(new PortSeed('rows', false, rows, dx, 10));
    }
  }
  return makeAdvancedDefinition('LED Matrix', id, seeds,
    new LedMatrixState(rows, cols, inputType, persist), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: TTY                                                           */
/* -------------------------------------------------------------------------- */

export class TtyState extends AdvancedIoState {
  private rows: number;
  private cols: number;
  private readonly trigger: string;
  private rowData: string[];
  private lastRow: string = '';
  private row: number = 0;
  private lastClock: Value = Value.UNKNOWN;
  private output: TtyOutputAdapter | null = null;

  constructor(rows: number, cols: number, trigger: string) {
    super('TTY');
    this.rows = rows;
    this.cols = cols;
    this.trigger = trigger;
    this.rowData = new Array<string>(rows > 0 ? rows - 1 : 0);
    this.clearScreen();
  }

  private clearScreen(): void {
    for (let i: number = 0; i < this.rowData.length; i++) {
      this.rowData[i] = '';
    }
    this.lastRow = '';
    this.row = 0;
  }

  private commit(): void {
    if (this.row >= this.rowData.length) {
      const len: number = this.rowData.length;
      if (len > 0) {
        for (let i: number = 0; i < len - 1; i++) {
          this.rowData[i] = this.rowData[i + 1];
        }
        this.rowData[len - 1] = this.lastRow;
      }
    } else {
      this.rowData[this.row] = this.lastRow;
      this.row++;
    }
    this.lastRow = '';
  }

  private static isIsoControl(code: number): boolean {
    return (code >= 0 && code <= 0x1F) || (code >= 0x7F && code <= 0x9F);
  }

  private addCode(code: number): void {
    if (this.output !== null) {
      this.output.write(String.fromCharCode(code));
    }
    const lastLength: number = this.lastRow.length;
    if (code === 12) {
      this.row = 0;
      this.lastRow = '';
      for (let i: number = 0; i < this.rowData.length; i++) {
        this.rowData[i] = '';
      }
    } else if (code === 8) {
      if (lastLength > 0) {
        this.lastRow = this.lastRow.substring(0, lastLength - 1);
      }
    } else if (code === 10 || code === 13) {
      this.commit();
    } else if (!TtyState.isIsoControl(code)) {
      if (lastLength === this.cols) {
        this.commit();
      }
      this.lastRow += String.fromCharCode(code);
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clear: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const clock: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const enable: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const data: Value = inputs.length > 3 ? inputs[3] : Value.UNKNOWN;
    const lastClock: Value = this.lastClock;
    this.lastClock = clock;
    if (bitExact(clear, true)) {
      this.clearScreen();
    } else if (!bitExact(enable, false)) {
      const go: boolean = this.trigger === 'falling' ?
        bitExact(lastClock, true) && bitExact(clock, false) :
        bitExact(lastClock, false) && bitExact(clock, true);
      if (go) {
        this.addCode(isFullyKnown(data) ? valueToLong(data) : 63);
      }
    }
    return new Array<Value>(0);
  }

  setTtyOutput(adapter: TtyOutputAdapter | null): void {
    this.output = adapter;
  }

  insertChar(ch: string): boolean {
    if (typeof ch !== 'string' || ch.length === 0) {
      return false;
    }
    this.addCode(ch.charCodeAt(0));
    return true;
  }

  insertText(text: string): void {
    if (typeof text !== 'string') {
      return;
    }
    for (let i: number = 0; i < text.length; i++) {
      this.addCode(text.charCodeAt(i));
    }
  }

  deleteChar(): boolean {
    if (this.lastRow.length === 0) {
      return false;
    }
    this.lastRow = this.lastRow.substring(0, this.lastRow.length - 1);
    return true;
  }

  backspace(): boolean {
    return this.deleteChar();
  }

  clear(): void {
    this.clearScreen();
  }

  getBuffer(): string {
    return this.lastRow;
  }

  getBufferLength(): number {
    return this.lastRow.length;
  }

  getRows(): number {
    return this.rows;
  }

  getCols(): number {
    return this.cols;
  }

  getCursorRow(): number {
    return this.row;
  }

  getCursorColumn(): number {
    return this.lastRow.length;
  }

  getRowString(index: number): string {
    if (index < 0 || index >= this.rows) {
      return '';
    }
    if (index < this.row) {
      return index < this.rowData.length ? this.rowData[index] : '';
    }
    if (index === this.row) {
      return this.lastRow;
    }
    return '';
  }

  getDisplayRows(): string[] {
    const out: string[] = new Array<string>(this.rows);
    for (let i: number = 0; i < this.rows; i++) {
      out[i] = this.getRowString(i);
    }
    return out;
  }
}

function makeTty(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'TTY';
  const rows: number = readIntAttr(attributes, 'rows', 8, 1, 48, component);
  const cols: number = readIntAttr(attributes, 'cols', 32, 1, 120, component);
  const trigger: string = readTriggerAttr(attributes, component);
  const seeds: PortSeed[] = [
    new PortSeed('clr', false, 1, 20, 10),
    new PortSeed('ck', false, 1, 0, 0),
    new PortSeed('we', false, 1, 10, 10),
    new PortSeed('in', false, 7, 0, -10)
  ];
  return makeAdvancedDefinition('TTY', id, seeds,
    new TtyState(rows, cols, trigger), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: Port I/O                                                      */
/* -------------------------------------------------------------------------- */

export class PortIoState extends AdvancedIoState {
  readonly direction: string;
  readonly size: number;
  private inputState: Value[];
  private pokeState: Value[];
  private enableState: Value[];

  constructor(direction: string, size: number) {
    super('Port I/O');
    this.direction = direction;
    this.size = size;
    this.inputState = new Array<Value>(size);
    this.pokeState = new Array<Value>(size);
    this.enableState = new Array<Value>(size);
    for (let i: number = 0; i < size; i++) {
      this.inputState[i] = Value.UNKNOWN;
      this.pokeState[i] = Value.UNKNOWN;
      this.enableState[i] = Value.FALSE;
    }
  }

  togglePoke(index: number): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return;
    }
    const current: Value = this.pokeState[index];
    if (current.equals(Value.UNKNOWN)) {
      this.pokeState[index] = Value.FALSE;
    } else if (current.equals(Value.FALSE)) {
      this.pokeState[index] = Value.TRUE;
    } else {
      this.pokeState[index] = Value.UNKNOWN;
    }
  }

  setPokeValue(index: number, value: Value): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size ||
      value === null || value === undefined || value.width() !== 1) {
      return;
    }
    this.pokeState[index] = value;
  }

  getPokeValue(index: number): Value {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return Value.ERROR;
    }
    return this.pokeState[index];
  }

  getPinValue(index: number): Value {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return Value.ERROR;
    }
    if (this.direction === 'output') {
      return this.inputState[index];
    }
    if (this.direction === 'input') {
      return this.pokeState[index];
    }
    const inputValue: Value = this.inputState[index];
    const pokeValue: Value = this.pokeState[index];
    const enableValue: Value = this.enableState[index];
    const resultValue: Value =
      (pokeValue.equals(Value.UNKNOWN) || pokeValue.equals(inputValue)) ?
        inputValue : Value.ERROR;
    if (enableValue.equals(Value.UNKNOWN)) {
      return Value.ERROR;
    }
    return enableValue.equals(Value.TRUE) ? resultValue : pokeValue;
  }

  getPinValues(): Value[] {
    const out: Value[] = new Array<Value>(this.size);
    for (let i: number = 0; i < this.size; i++) {
      out[i] = this.getPinValue(i);
    }
    return out;
  }

  setBit(index: number, bit: boolean): void {
    this.setPokeValue(index, bit ? Value.TRUE : Value.FALSE);
  }

  getBit(index: number): boolean {
    return this.getPokeValue(index).equals(Value.TRUE);
  }

  toggleBit(index: number): void {
    this.setBit(index, !this.getBit(index));
  }

  setBits(bits: boolean[]): void {
    if (!Array.isArray(bits) || bits.length !== this.size) {
      throw new Error('Port I/O: setBits expects ' + this.size + ' boolean entries');
    }
    for (let i: number = 0; i < this.size; i++) {
      this.setPokeValue(i, bits[i] ? Value.TRUE : Value.FALSE);
    }
  }

  getBits(): boolean[] {
    const out: boolean[] = new Array<boolean>(this.size);
    for (let i: number = 0; i < this.size; i++) {
      out[i] = this.getBit(i);
    }
    return out;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    if (this.direction !== 'input') {
      let p: number = 0;
      let enableValue: Value = Value.UNKNOWN;
      if (this.direction === 'inoutse' || this.direction === 'inoutme') {
        enableValue = p < inputs.length ? inputs[p] : Value.ERROR;
        p++;
      }
      let inputValue: Value = p < inputs.length ? inputs[p] : Value.ERROR;
      let pinIndexCorrection: number = -MAX_WIDTH;
      for (let pin: number = 0; pin < this.size; pin++) {
        if (pin % MAX_WIDTH === 0) {
          if (this.direction === 'inoutme' && pin > 0) {
            enableValue = p < inputs.length ? inputs[p] : Value.ERROR;
            p++;
          }
          inputValue = p < inputs.length ? inputs[p] : Value.ERROR;
          p++;
          pinIndexCorrection += MAX_WIDTH;
        }
        if (this.direction !== 'output') {
          const enableIndex: number = this.direction === 'inoutse' ? 0 : pin - pinIndexCorrection;
          this.enableState[pin] = enableValue.get(enableIndex);
        }
        this.inputState[pin] = inputValue.get(pin - pinIndexCorrection);
      }
    }
    if (this.direction === 'output') {
      return new Array<Value>(0);
    }
    const outs: Value[] = [];
    let pin: number = 0;
    while (pin < this.size) {
      const count: number = Math.min(MAX_WIDTH, this.size - pin);
      const bits: Sig[] = new Array<Sig>(count);
      for (let k: number = 0; k < count; k++) {
        bits[k] = sigOf(this.getPinValue(pin + k));
      }
      outs.push(Value.create(bits));
      pin += count;
    }
    return outs;
  }
}

function makePortIo(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'Port I/O';
  const facing: string = readFacingAttr(attributes, 'east', component);
  const size: number = readWidthAttr(attributes, 'number', 'size', 8, 1, MAX_WIDTH, component);
  let direction: string = 'inoutse';
  const dirRaw: string | undefined = attrString(attributes, 'direction');
  if (dirRaw !== undefined) {
    const value: string = dirRaw.trim().toLowerCase();
    if (value === 'onlyinput' || value === 'input') {
      direction = 'input';
    } else if (value === 'onlyoutput' || value === 'output') {
      direction = 'output';
    } else if (value === 'iosingleenable' || value === 'single' || value === 'inoutse') {
      direction = 'inoutse';
    } else if (value === 'iomultienable' || value === 'multi' || value === 'inoutme') {
      direction = 'inoutme';
    } else {
      throw new Error(component + ': invalid direction "' + dirRaw + '"');
    }
  }
  let dx: number = 10;
  let dy: number = 0;
  if (facing === 'north') {
    dx = 0;
    dy = -10;
  } else if (facing === 'south') {
    dx = 0;
    dy = 10;
  } else if (facing === 'west') {
    dx = -10;
    dy = 0;
  }
  let x: number = 0;
  let y: number = 0;
  if (direction === 'input' || direction === 'output') {
    x += dx;
    y += dy;
  }
  const seeds: PortSeed[] = [];
  if (direction === 'inoutse') {
    seeds.push(new PortSeed('oe', false, 1, x - dy, y + dx));
    x += dx;
    y += dy;
  }
  let n: number = size;
  let i: number = 0;
  while (n > 0) {
    const e: number = Math.min(n, MAX_WIDTH);
    if (direction === 'inoutme') {
      seeds.push(new PortSeed(i === 0 ? 'oe' : 'oe' + i, false, e, x - dy, y + dx));
      x += dx;
      y += dy;
    }
    if (direction === 'output' || direction === 'inoutse' || direction === 'inoutme') {
      seeds.push(new PortSeed(i === 0 ? 'outputs' : 'outputs' + i, false, e, x, y));
      x += dx;
      y += dy;
    }
    i += MAX_WIDTH;
    n -= e;
  }
  n = size;
  i = 0;
  while (n > 0) {
    const e: number = Math.min(n, MAX_WIDTH);
    if (direction === 'input' || direction === 'inoutse' || direction === 'inoutme') {
      seeds.push(new PortSeed(i === 0 ? 'inputs' : 'inputs' + i, true, e, x, y));
      x += dx;
      y += dy;
    }
    i += MAX_WIDTH;
    n -= e;
  }
  return makeAdvancedDefinition('Port I/O', id, seeds,
    new PortIoState(direction, size), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: Matrix Keypad                                                 */
/* -------------------------------------------------------------------------- */

const KEYPAD_ROWS: number = 4;
const KEYPAD_COLS: number = 4;

export class MatrixKeypadState extends AdvancedIoState {
  readonly mode: string;
  private pressed: boolean[][];

  constructor(mode: string) {
    super('Matrix Keypad');
    this.mode = mode;
    this.pressed = new Array<boolean[]>(KEYPAD_ROWS);
    for (let r: number = 0; r < KEYPAD_ROWS; r++) {
      const row: boolean[] = new Array<boolean>(KEYPAD_COLS);
      for (let c: number = 0; c < KEYPAD_COLS; c++) {
        row[c] = false;
      }
      this.pressed[r] = row;
    }
  }

  private valid(row: number, col: number): boolean {
    return Number.isSafeInteger(row) && Number.isSafeInteger(col) &&
      row >= 0 && row < KEYPAD_ROWS && col >= 0 && col < KEYPAD_COLS;
  }

  pressKey(row: number, col: number): void {
    if (this.valid(row, col)) {
      this.pressed[row][col] = true;
    }
  }

  releaseKey(row: number, col: number): void {
    if (this.valid(row, col)) {
      this.pressed[row][col] = false;
    }
  }

  setKeyPressed(row: number, col: number, pressed: boolean): void {
    if (this.valid(row, col)) {
      this.pressed[row][col] = pressed;
    }
  }

  isKeyPressed(row: number, col: number): boolean {
    return this.valid(row, col) && this.pressed[row][col];
  }

  clearPressed(): void {
    for (let r: number = 0; r < KEYPAD_ROWS; r++) {
      for (let c: number = 0; c < KEYPAD_COLS; c++) {
        this.pressed[r][c] = false;
      }
    }
  }

  getPressedMatrix(): boolean[][] {
    const out: boolean[][] = [];
    for (let r: number = 0; r < KEYPAD_ROWS; r++) {
      const row: boolean[] = [];
      for (let c: number = 0; c < KEYPAD_COLS; c++) {
        row.push(this.pressed[r][c]);
      }
      out.push(row);
    }
    return out;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const isPmod: boolean = this.mode === 'pmod_kypd';
    const out: Value[] = new Array<Value>(KEYPAD_COLS);
    for (let col: number = 0; col < KEYPAD_COLS; col++) {
      let columnValue: Value = isPmod ? Value.TRUE : Value.UNKNOWN;
      for (let row: number = 0; row < KEYPAD_ROWS; row++) {
        if (this.pressed[row][col]) {
          const rowValue: Value = row < inputs.length ? inputs[row] : Value.UNKNOWN;
          if (!isPmod) {
            if (columnValue.equals(Value.UNKNOWN)) {
              columnValue = rowValue;
            } else if (!rowValue.equals(Value.UNKNOWN) && !columnValue.equals(rowValue)) {
              columnValue = Value.ERROR;
            }
          } else {
            if (rowValue.equals(Value.FALSE)) {
              if (columnValue.equals(Value.TRUE)) {
                columnValue = Value.FALSE;
              } else if (!columnValue.equals(Value.FALSE)) {
                columnValue = Value.ERROR;
              }
            } else if (rowValue.equals(Value.ERROR)) {
              columnValue = Value.ERROR;
            } else if (rowValue.equals(Value.TRUE) && columnValue.equals(Value.FALSE)) {
              columnValue = Value.ERROR;
            }
          }
        }
      }
      out[col] = columnValue;
    }
    return out;
  }
}

function makeMatrixKeypad(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'Matrix Keypad';
  let mode: string = 'raw';
  const modeRaw: string | undefined = attrString(attributes, 'mode');
  if (modeRaw !== undefined) {
    const value: string = modeRaw.trim().toLowerCase();
    if (value === 'raw' || value === 'pmod_kypd') {
      mode = value;
    } else {
      throw new Error(component + ': invalid mode "' + modeRaw + '"');
    }
  }
  const sizeRaw: string | undefined = attrString(attributes, 'size');
  let large: boolean = false;
  if (sizeRaw !== undefined) {
    const value: string = sizeRaw.trim().toLowerCase();
    if (value === 'large') {
      large = true;
    } else if (value !== 'normal') {
      throw new Error(component + ': invalid size "' + sizeRaw + '"');
    }
  }
  const topLeft: number = large ? -60 : -30;
  const edgePos: number = large ? 60 : 30;
  const seeds: PortSeed[] = [];
  for (let row: number = 0; row < KEYPAD_ROWS; row++) {
    seeds.push(new PortSeed('row' + (row + 1), false, 1,
      topLeft + (row + 1) * 10, edgePos));
  }
  for (let col: number = 0; col < KEYPAD_COLS; col++) {
    seeds.push(new PortSeed('col' + (col + 1), true, 1,
      edgePos, topLeft + (col + 1) * 10));
  }
  return makeAdvancedDefinition('Matrix Keypad', id, seeds,
    new MatrixKeypadState(mode), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: Reptar Local Bus                                              */
/* -------------------------------------------------------------------------- */

export class ReptarLocalBusState extends AdvancedIoState {
  private adapter: ReptarBusAdapter | null = null;

  constructor() {
    super('Reptar Local Bus');
  }

  setReptarAdapter(adapter: ReptarBusAdapter | null): void {
    this.adapter = adapter;
  }

  getReptarAdapter(): ReptarBusAdapter | null {
    return this.adapter;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const wait3: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const addrDataIn: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const tris: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const irq: Value = inputs.length > 3 ? inputs[3] : Value.UNKNOWN;
    const out: Value[] = new Array<Value>(6);
    if (this.adapter === null) {
      out[0] = Value.UNKNOWN;
      out[1] = Value.UNKNOWN;
      out[2] = Value.UNKNOWN;
      out[3] = Value.UNKNOWN;
      out[4] = Value.unknown(16);
      out[5] = Value.unknown(9);
      return out;
    }
    const busIn: ReptarBusInputs = {
      wait3: wait3,
      addrDataIn: addrDataIn,
      addrDataTris: tris,
      irq: irq
    };
    const driven: ReptarBusOutputs = this.adapter.drive(busIn);
    out[0] = driven.nCS3;
    out[1] = driven.nADV_ALE;
    out[2] = driven.RE_nOE;
    out[3] = driven.nWE;
    out[4] = driven.addrDataOut;
    out[5] = driven.addrLbOut;
    return out;
  }
}

function makeReptarLocalBus(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const seeds: PortSeed[] = [
    new PortSeed('SP6_LB_nCS3_o', true, 1, 0, 0),
    new PortSeed('SP6_LB_nADV_ALE_o', true, 1, 0, 10),
    new PortSeed('SP6_LB_RE_nOE_o', true, 1, 0, 20),
    new PortSeed('SP6_LB_nWE_o', true, 1, 0, 30),
    new PortSeed('SP6_LB_WAIT3_i', false, 1, 0, 40),
    new PortSeed('Addr_Data_LB_o', true, 16, 0, 50),
    new PortSeed('Addr_Data_LB_i', false, 16, 0, 60),
    new PortSeed('Addr_Data_LB_tris_i', false, 1, 0, 70),
    new PortSeed('Addr_LB_o', true, 9, 0, 80),
    new PortSeed('IRQ_i', false, 1, 0, 90)
  ];
  return makeAdvancedDefinition('Reptar Local Bus', id, seeds,
    new ReptarLocalBusState(), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: Telnet                                                        */
/* -------------------------------------------------------------------------- */

export class TelnetState extends AdvancedIoState {
  readonly port: number;
  readonly bufferLength: number;
  readonly telnetMode: boolean;
  readonly trigger: string;
  private backend: TelnetServerAdapter;
  private lastClock: Value = Value.UNKNOWN;

  constructor(port: number, bufferLength: number, telnetMode: boolean, trigger: string) {
    super('Telnet');
    this.port = port;
    this.bufferLength = bufferLength;
    this.telnetMode = telnetMode;
    this.trigger = trigger;
    this.backend = new LocalTelnetServer(port, bufferLength);
  }

  setTelnetBackend(backend: TelnetServerAdapter | null): void {
    this.backend = backend === null ?
      new LocalTelnetServer(this.port, this.bufferLength) : backend;
  }

  getTelnetBackend(): TelnetServerAdapter | null {
    return this.backend;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const inValue: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const clock: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const write: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const read: Value = inputs.length > 3 ? inputs[3] : Value.UNKNOWN;
    const lastClock: Value = this.lastClock;
    this.lastClock = clock;
    const go: boolean = this.trigger === 'falling' ?
      bitExact(lastClock, true) && bitExact(clock, false) :
      bitExact(lastClock, false) && bitExact(clock, true);
    const out: Value[] = new Array<Value>(2);
    out[0] = bitExact(read, true) ? numberToValue(8, this.backend.peek()) : Value.unknown(8);
    out[1] = this.backend.hasData() ? Value.TRUE : Value.FALSE;
    if (go) {
      if (bitExact(write, true)) {
        this.backend.send(valueToLong(inValue));
      }
      if (bitExact(read, true)) {
        this.backend.deleteOldest();
      }
    }
    return out;
  }
}

function makeTelnet(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'Telnet';
  const port: number = readIntAttr(attributes, 'port', 8000, 1, 65535, component);
  const bufferLength: number = readIntAttr(attributes, 'buflen', 1024, 1, 16777216, component);
  const telnetMode: boolean = readBoolAttr(attributes, 'telnetMode', false, component);
  const trigger: string = readTriggerAttr(attributes, component);
  const seeds: PortSeed[] = [
    new PortSeed('in', false, 8, -30, 10),
    new PortSeed('out', true, 8, 10, 10),
    new PortSeed('clk', false, 1, -30, 20),
    new PortSeed('wr', false, 1, -30, 30),
    new PortSeed('rd', false, 1, 10, 30),
    new PortSeed('av', true, 1, 10, 20)
  ];
  return makeAdvancedDefinition('Telnet', id, seeds,
    new TelnetState(port, bufferLength, telnetMode, trigger), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output: Real-Time Clock                                               */
/* -------------------------------------------------------------------------- */

export class RealTimeClockState extends AdvancedIoState {
  readonly timeType: string;
  readonly sizeOption: string;
  private source: TimeSource = new SystemTimeSource();
  private lastMillis: number = 0;
  private lastValue: Value = Value.unknown(64);

  constructor(timeType: string, sizeOption: string) {
    super('Real-Time Clock');
    this.timeType = timeType;
    this.sizeOption = sizeOption;
  }

  setTimeSource(source: TimeSource | null): void {
    this.source = source === null ? new SystemTimeSource() : source;
  }

  getLastEpochMillis(): number {
    return this.lastMillis;
  }

  private computeValue(): Value {
    const nowMillis: number = this.source.nowMillis();
    const value: number = this.timeType === 'milliseconds' ?
      Math.floor(nowMillis) : Math.floor(nowMillis / 1000);
    this.lastMillis = nowMillis;
    this.lastValue = numberToValue(64, value);
    return this.lastValue;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.computeValue();
    return out;
  }

  getOutputValue(): Value {
    return this.lastValue;
  }
}

function makeRealTimeClock(id: string, attributes: Record<string, string>):
  AdvancedIoDefinition {
  const component: string = 'Real-Time Clock';
  readFacingAttr(attributes, 'east', component);
  let timeType: string = 'milliseconds';
  const typeRaw: string | undefined = attrString(attributes, 'timeType');
  if (typeRaw !== undefined) {
    const value: string = typeRaw.trim().toLowerCase();
    if (value === '1' || value === 'milliseconds' || value === 'milli' ||
      value === 'ms' || value === 'epochmilliseconds') {
      timeType = 'milliseconds';
    } else if (value === '2' || value === 'seconds' || value === 'second' ||
      value === 'sec' || value === 'epochseconds') {
      timeType = 'seconds';
    } else {
      throw new Error(component + ': invalid timeType "' + typeRaw + '"');
    }
  }
  let sizeOption: string = 'medium';
  const sizeRaw: string | undefined = attrString(attributes, 'porsize');
  if (sizeRaw !== undefined) {
    const value: string = sizeRaw.trim().toLowerCase();
    if (value === '1' || value === 'medium') {
      sizeOption = 'medium';
    } else if (value === '2' || value === 'narrow') {
      sizeOption = 'narrow';
    } else {
      throw new Error(component + ': invalid porsize "' + sizeRaw + '"');
    }
  }
  const seeds: PortSeed[] = [
    new PortSeed('out', true, 64, 0, 0)
  ];
  return makeAdvancedDefinition('Real-Time Clock', id, seeds,
    new RealTimeClockState(timeType, sizeOption), attributes);
}
const ATARI_PALETTE: number[] = [0x000000,0x0A0A0A,0x373737,0x5F5F5F,0x7A7A7A,0xA1A1A1,0xC5C5C5,0xEDEDED,0x000000,0x352100,0x5A4500,0x816C00,0x9C8700,0xC3AF01,0xE8D326,0xFFFA4D,0x310000,0x590700,0x7D2B00,0xA45200,0xBF6D04,0xE7952B,0xFFB950,0xFFE077,0x470000,0x6E0000,0x931302,0xBA3B2A,0xD55545,0xFC7D6C,0xFFA190,0xFFC9B8,0x4B0002,0x720029,0x96034E,0xBE2A75,0xD94590,0xFF6CB7,0xFF91DC,0xFFB8FF,0x3C0049,0x640070,0x880094,0xAF24BC,0xCA3FD7,0xF266FE,0xFF8AFF,0xFFB2FF,0x1E007D,0x4500A5,0x6902C9,0x9129F1,0xAC44FF,0xD36BFF,0xF790FF,0xFFB7FF,0x000096,0x1D00BD,0x4111E1,0x6939FF,0x8453FF,0xAB7BFF,0xCF9FFF,0xF7C7FF,0x00008D,0x0004B4,0x1728D9,0x3F50FF,0x5A6BFF,0x8192FF,0xA5B6FF,0xCDDEFF,0x000065,0x001E8C,0x0042B0,0x1B6AD8,0x3685F3,0x5DACFF,0x82D0FF,0xA9F8FF,0x000F25,0x00364C,0x005A70,0x048298,0x1F9DB3,0x47C4DA,0x6BE8FE,0x92FFFF,0x002000,0x004701,0x006B25,0x00934D,0x1AAE68,0x42D58F,0x66F9B4,0x8DFFDB,0x002700,0x004E00,0x007200,0x0D9A06,0x28B520,0x4FDC48,0x74FF6C,0x9BFF94,0x002200,0x004A00,0x036E00,0x2B9500,0x45B000,0x6DD812,0x91FC36,0xB9FF5D,0x000A00,0x073A00,0x2B5F00,0x528600,0x6DA100,0x95C800,0xB9ED1C,0xE0FF43,0x000000,0x352100,0x5A4500,0x816C00,0x9C8700,0xC3AF01,0xE8D326,0xFFFA4D];
const VGA256_PALETTE: number[] = [0x000000,0x0000AA,0x00AA00,0x00AAAA,0xAA0000,0xAA00AA,0xAA5500,0xAAAAAA,0x555555,0x5555FF,0x55FF55,0x55FFFF,0xFF5555,0xFF55FF,0xFFFF55,0xFFFFFF,0x000000,0x141414,0x202020,0x2C2C2C,0x383838,0x454545,0x515151,0x616161,0x717171,0x828282,0x929292,0xA2A2A2,0xB6B6B6,0xCBCBCB,0xE3E3E3,0xFFFFFF,0x0000FF,0x4100FF,0x7D00FF,0xBE00FF,0xFF00FF,0xFF00BE,0xFF007D,0xFF0041,0xFF0000,0xFF4100,0xFF7D00,0xFFBE00,0xFFFF00,0xBEFF00,0x7DFF00,0x41FF00,0x00FF00,0x00FF41,0x00FF7D,0x00FFBE,0x00FFFF,0x00BEFF,0x007DFF,0x0041FF,0x7D7DFF,0x9E7DFF,0xBE7DFF,0xDF7DFF,0xFF7DFF,0xFF7DDF,0xFF7DBE,0xFF7D9E,0xFF7D7D,0xFF9E7D,0xFFBE7D,0xFFDF7D,0xFFFF7D,0xDFFF7D,0xBEFF7D,0x9EFF7D,0x7DFF7D,0x7DFF9E,0x7DFFBE,0x7DFFDF,0x7DFFFF,0x7DDFFF,0x7DBEFF,0x7D9EFF,0xB6B6FF,0xC7B6FF,0xDBB6FF,0xEBB6FF,0xFFB6FF,0xFFB6EB,0xFFB6DB,0xFFB6C7,0xFFB6B6,0xFFC7B6,0xFFDBB6,0xFFEBB6,0xFFFFB6,0xEBFFB6,0xDBFFB6,0xC7FFB6,0xB6FFB6,0xB6FFC7,0xB6FFDB,0xB6FFEB,0xB6FFFF,0xB6EBFF,0xB6DBFF,0xB6C7FF,0x000071,0x1C0071,0x380071,0x550071,0x710071,0x710055,0x710038,0x71001C,0x710000,0x711C00,0x713800,0x715500,0x717100,0x557100,0x387100,0x1C7100,0x007100,0x00711C,0x007138,0x007155,0x007171,0x005571,0x003871,0x001C71,0x383871,0x453871,0x553871,0x613871,0x713871,0x713861,0x713855,0x713845,0x713838,0x714538,0x715538,0x716138,0x717138,0x617138,0x557138,0x457138,0x387138,0x387145,0x387155,0x387161,0x387171,0x386171,0x385571,0x384571,0x515171,0x595171,0x615171,0x695171,0x715171,0x715169,0x715161,0x715159,0x715151,0x715951,0x716151,0x716951,0x717151,0x697151,0x617151,0x597151,0x517151,0x517159,0x517161,0x517169,0x517171,0x516971,0x516171,0x515971,0x000041,0x100041,0x200041,0x300041,0x410041,0x410030,0x410020,0x410010,0x410000,0x411000,0x412000,0x413000,0x414100,0x304100,0x204100,0x104100,0x004100,0x004110,0x004120,0x004130,0x004141,0x003041,0x002041,0x001041,0x202041,0x282041,0x302041,0x382041,0x412041,0x412038,0x412030,0x412028,0x412020,0x412820,0x413020,0x413820,0x414120,0x384120,0x304120,0x284120,0x204120,0x204128,0x204130,0x204138,0x204141,0x203841,0x203041,0x202841,0x2C2C41,0x302C41,0x342C41,0x3C2C41,0x412C41,0x412C3C,0x412C34,0x412C30,0x412C2C,0x41302C,0x41342C,0x413C2C,0x41412C,0x3C412C,0x34412C,0x30412C,0x2C412C,0x2C4130,0x2C4134,0x2C413C,0x2C4141,0x2C3C41,0x2C3441,0x2C3041,0x000000,0x000000,0x000000,0x000000,0x000000,0x000000,0x000000,0x000000];

/* -------------------------------------------------------------------------- */
/* Input/Output: RGB Video                                                     */
/* -------------------------------------------------------------------------- */

const XTERM16_PALETTE: number[] = [
  0x000000, 0x800000, 0x008000, 0x808000, 0x000080, 0x800080, 0x008080, 0xC0C0C0,
  0x808080, 0xFF0000, 0x00FF00, 0xFFFF00, 0x0000FF, 0xFF00FF, 0x00FFFF, 0xFFFFFF
];

const XTERM256_LEVELS: number[] = [0, 95, 135, 175, 215, 255];

class VideoColorSpec {
  readonly mode: string;
  readonly bits: number;

  constructor(mode: string, bits: number) {
    this.mode = mode;
    this.bits = bits;
  }
}

function parseVideoColor(raw: string | undefined): VideoColorSpec {
  if (raw === undefined) {
    return new VideoColorSpec('rgb888', 24);
  }
  const value: string = raw.trim().toLowerCase();
  if (value === '' || value.indexOf('888') >= 0 || value.indexOf('24 bit') >= 0 ||
    value === 'rgb888') {
    return new VideoColorSpec('rgb888', 24);
  }
  if (value.indexOf('555') >= 0 || value.indexOf('15 bit') >= 0) {
    return new VideoColorSpec('rgb555', 15);
  }
  if (value.indexOf('565') >= 0 || value.indexOf('16 bit') >= 0) {
    return new VideoColorSpec('rgb565', 16);
  }
  if (value.indexOf('444') >= 0 || value.indexOf('12 bit') >= 0) {
    return new VideoColorSpec('rgb444', 12);
  }
  if (value.indexOf('8-color') >= 0 || value.indexOf('8 color') >= 0 ||
    value.indexOf('3 bit') >= 0 || value === 'rgb111') {
    return new VideoColorSpec('rgb111', 3);
  }
  if (value.indexOf('atari') >= 0) {
    return new VideoColorSpec('atari', 7);
  }
  if (value.indexOf('xterm256') >= 0 || value.indexOf('xterm-256') >= 0) {
    return new VideoColorSpec('xterm256', 8);
  }
  if (value.indexOf('xterm16') >= 0 || value.indexOf('xterm-16') >= 0) {
    return new VideoColorSpec('xterm16', 4);
  }
  if (value.indexOf('gray') >= 0 || value.indexOf('grey') >= 0) {
    return new VideoColorSpec('gray4', 4);
  }
  if (value.indexOf('vga256') >= 0 || value.indexOf('vga-256') >= 0) {
    return new VideoColorSpec('vga256', 8);
  }
  if (value === 'rgb' || value === 'rgb888') {
    return new VideoColorSpec('rgb888', 24);
  }
  throw new Error('RGB Video: invalid color mode "' + raw + '"');
}

function scaleChannel(channel: number, bits: number): number {
  const max: number = Math.pow(2, bits) - 1;
  return Math.floor((channel * 255 + Math.floor(max / 2)) / max);
}

function videoColorToRgb(spec: VideoColorSpec, rawValue: number): number {
  const modulus: number = Math.pow(2, spec.bits);
  let u: number = Math.trunc(rawValue) % modulus;
  if (u < 0) {
    u += modulus;
  }
  if (spec.mode === 'gray4') {
    const idx: number = u & 0xF;
    return idx * 0x111111;
  }
  if (spec.mode === 'xterm16') {
    return XTERM16_PALETTE[u & 0xF];
  }
  if (spec.mode === 'xterm256') {
    const idx: number = u & 0xFF;
    if (idx < 16) {
      return XTERM16_PALETTE[idx];
    }
    if (idx < 232) {
      const n: number = idx - 16;
      const r: number = Math.floor(n / 36);
      const g: number = Math.floor((n % 36) / 6);
      const b: number = n % 6;
      return (XTERM256_LEVELS[r] << 16) | (XTERM256_LEVELS[g] << 8) | XTERM256_LEVELS[b];
    }
    const gray: number = 8 + 10 * (idx - 232);
    return (gray << 16) | (gray << 8) | gray;
  }
  if (spec.mode === 'atari') {
    return ATARI_PALETTE[u & 0x7F];
  }
  if (spec.mode === 'vga256') {
    return VGA256_PALETTE[u & 0xFF];
  }
  if (spec.mode === 'rgb111') {
    const r: number = ((u >> 2) & 1) === 1 ? 255 : 0;
    const g: number = ((u >> 1) & 1) === 1 ? 255 : 0;
    const b: number = (u & 1) === 1 ? 255 : 0;
    return (r << 16) | (g << 8) | b;
  }
  if (spec.mode === 'rgb444') {
    const r: number = scaleChannel((u >> 8) & 0xF, 4);
    const g: number = scaleChannel((u >> 4) & 0xF, 4);
    const b: number = scaleChannel(u & 0xF, 4);
    return (r << 16) | (g << 8) | b;
  }
  if (spec.mode === 'rgb555') {
    const r: number = scaleChannel((u >> 10) & 0x1F, 5);
    const g: number = scaleChannel((u >> 5) & 0x1F, 5);
    const b: number = scaleChannel(u & 0x1F, 5);
    return (r << 16) | (g << 8) | b;
  }
  if (spec.mode === 'rgb565') {
    const r: number = scaleChannel((u >> 11) & 0x1F, 5);
    const g: number = scaleChannel((u >> 5) & 0x3F, 6);
    const b: number = scaleChannel(u & 0x1F, 5);
    return (r << 16) | (g << 8) | b;
  }
  return u & 0xFFFFFF;
}

export class RgbVideoState extends AdvancedIoState {
  readonly width: number;
  readonly height: number;
  readonly colorSpec: VideoColorSpec;
  readonly resetSync: boolean;
  readonly blink: boolean;
  readonly scale: number;
  private pixels: Map<number, number> = new Map<number, number>();
  private lastX: number = -1;
  private lastY: number = -1;
  private lastColor: number = -1;
  private lastClock: Value = Value.FALSE;
  private hasLastClock: boolean = false;
  private adapter: VideoDisplayAdapter | null = null;

  constructor(width: number, height: number, colorSpec: VideoColorSpec,
    resetSync: boolean, blink: boolean, scale: number) {
    super('RGB Video');
    this.width = width;
    this.height = height;
    this.colorSpec = colorSpec;
    this.resetSync = resetSync;
    this.blink = blink;
    this.scale = scale;
  }

  setVideoAdapter(adapter: VideoDisplayAdapter | null): void {
    this.adapter = adapter;
  }

  clearVideo(): void {
    this.pixels.clear();
    if (this.adapter !== null) {
      this.adapter.onClear(this.width, this.height);
    }
  }

  private writePixel(x: number, y: number, rgb: number): void {
    if (x < 0 || x >= this.width || y < 0 || y >= this.height) {
      return;
    }
    this.pixels.set(y * this.width + x, rgb & 0xFFFFFF);
    if (this.adapter !== null) {
      this.adapter.onPixel(x, y, rgb & 0xFFFFFF, this.width, this.height);
    }
  }

  getPixel(x: number, y: number): number {
    if (x < 0 || x >= this.width || y < 0 || y >= this.height) {
      return 0;
    }
    const value: number | undefined = this.pixels.get(y * this.width + x);
    return value === undefined ? 0 : value;
  }

  getPixelARGB(x: number, y: number): number {
    return 0xFF000000 | this.getPixel(x, y);
  }

  getFrameWidth(): number {
    return this.width;
  }

  getFrameHeight(): number {
    return this.height;
  }

  getLastX(): number {
    return this.lastX;
  }

  getLastY(): number {
    return this.lastY;
  }

  getLastColor(): number {
    return this.lastColor;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const rst: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const clk: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const we: Value = inputs.length > 2 ? inputs[2] : Value.UNKNOWN;
    const xValue: Value = inputs.length > 3 ? inputs[3] : Value.UNKNOWN;
    const yValue: Value = inputs.length > 4 ? inputs[4] : Value.UNKNOWN;
    const dataValue: Value = inputs.length > 5 ? inputs[5] : Value.UNKNOWN;
    const x: number = valueToLong(xValue);
    const y: number = valueToLong(yValue);
    const color: number = valueToLong(dataValue);
    this.lastX = x;
    this.lastY = y;
    this.lastColor = color;
    const rising: boolean = !this.hasLastClock ||
      (this.lastClock.equals(Value.FALSE) && clk.equals(Value.TRUE));
    this.lastClock = clk;
    this.hasLastClock = true;
    if (rising && bitExact(we, true)) {
      const rgb: number = videoColorToRgb(this.colorSpec, color);
      this.writePixel(x, y, rgb);
      if (this.resetSync && bitExact(rst, true)) {
        this.clearVideo();
      }
    }
    if (!this.resetSync && bitExact(rst, true)) {
      this.clearVideo();
    }
    return new Array<Value>(0);
  }
}

function bitsForCoordinate(limit: number): number {
  let bits: number = 0;
  let capacity: number = 1;
  while (capacity < limit) {
    capacity = capacity * 2;
    bits += 1;
  }
  return bits < 1 ? 1 : bits;
}

function parseResolutionAttr(raw: string | undefined): number[] {
  if (raw === undefined) {
    return [128, 128];
  }
  const text: string = raw.trim();
  if (text.toLowerCase() === 'custom') {
    return [0, 0];
  }
  const lower: string = text.toLowerCase();
  const xPos: number = lower.indexOf('x');
  if (xPos <= 0 || xPos >= text.length - 1) {
    throw new Error('RGB Video: invalid resolution "' + raw + '"');
  }
  const w: number = Number(text.substring(0, xPos).trim());
  const h: number = Number(text.substring(xPos + 1).trim());
  if (!Number.isSafeInteger(w) || !Number.isSafeInteger(h)) {
    throw new Error('RGB Video: invalid resolution "' + raw + '"');
  }
  return [w, h];
}

function makeRgbVideo(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'RGB Video';
  const resolution: number[] = parseResolutionAttr(attrString(attributes, 'resolution'));
  let width: number = resolution[0] > 0 ? resolution[0] : 128;
  let height: number = resolution[1] > 0 ? resolution[1] : 128;
  const widthRaw: string | undefined = attrString(attributes, 'width');
  if (widthRaw !== undefined) {
    const parsed: number = Number(widthRaw.trim());
    if (!Number.isSafeInteger(parsed) || parsed < 2 || parsed > 4096) {
      throw new Error(component + ': width must be in 2..4096');
    }
    width = parsed;
  }
  const heightRaw: string | undefined = attrString(attributes, 'height');
  if (heightRaw !== undefined) {
    const parsed: number = Number(heightRaw.trim());
    if (!Number.isSafeInteger(parsed) || parsed < 2 || parsed > 4096) {
      throw new Error(component + ': height must be in 2..4096');
    }
    height = parsed;
  }
  if (width < 2 || width > 4096 || height < 2 || height > 4096) {
    throw new Error(component + ': width and height must be in 2..4096');
  }
  const colorSpec: VideoColorSpec = parseVideoColor(attrString(attributes, 'color'));
  const scale: number = readIntAttr(attributes, 'scale', 2, 1, 8, component);
  let resetSync: boolean = false;
  const resetRaw: string | undefined = attrString(attributes, 'reset');
  if (resetRaw !== undefined) {
    const value: string = resetRaw.trim().toLowerCase();
    if (value.indexOf('sync') >= 0 && value.indexOf('async') < 0) {
      resetSync = true;
    } else if (value.indexOf('async') >= 0) {
      resetSync = false;
    } else {
      throw new Error(component + ': invalid reset "' + resetRaw + '"');
    }
  }
  let blink: boolean = true;
  const cursorRaw: string | undefined = attrString(attributes, 'cursor');
  if (cursorRaw !== undefined) {
    const value: string = cursorRaw.trim().toLowerCase();
    if (value.indexOf('no') === 0 || value.indexOf('without') >= 0) {
      blink = false;
    } else if (value.indexOf('blink') >= 0) {
      blink = true;
    }
  }
  const xs: number = bitsForCoordinate(width);
  const ys: number = bitsForCoordinate(height);
  const seeds: PortSeed[] = [
    new PortSeed('rst', false, 1, 0, 0),
    new PortSeed('clk', false, 1, 10, 0),
    new PortSeed('we', false, 1, 20, 0),
    new PortSeed('x', false, xs, 40, 0),
    new PortSeed('y', false, ys, 50, 0),
    new PortSeed('data', false, colorSpec.bits, 60, 0)
  ];
  return makeAdvancedDefinition('RGB Video', id, seeds,
    new RgbVideoState(width, height, colorSpec, resetSync, blink, scale), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output-Extra: Digital oscilloscope                                    */
/* -------------------------------------------------------------------------- */

export class DigitalOscilloscopeState extends AdvancedIoState {
  readonly signalInputs: number;
  readonly channelCount: number;
  readonly nState: number;
  readonly length: number;
  readonly frontLines: string;
  readonly showClock: boolean;
  private diagram: number[][];
  private usedCell: number = -1;
  private lastClock: Value = Value.UNKNOWN;
  private moveback: boolean = false;
  private clockNumber: number = 0;

  constructor(inputs: number, nState: number, frontLines: string, showClock: boolean) {
    super('Digital oscilloscope');
    this.signalInputs = inputs;
    this.channelCount = inputs + 1;
    this.nState = nState;
    this.length = nState * 2;
    this.frontLines = frontLines;
    this.showClock = showClock;
    this.clockNumber = Math.floor(this.length / 2);
    this.diagram = new Array<number[]>(this.channelCount);
    for (let i: number = 0; i < this.channelCount; i++) {
      this.diagram[i] = new Array<number>(this.length);
      for (let j: number = 0; j < this.length; j++) {
        this.diagram[i][j] = -1;
      }
    }
  }

  private stateNumber(value: Value): number {
    if (bitExact(value, true)) {
      return 1;
    }
    if (bitExact(value, false)) {
      return 0;
    }
    return -1;
  }

  private clearDiagramInternal(): void {
    for (let i: number = 0; i < this.channelCount; i++) {
      for (let j: number = 0; j < this.length; j++) {
        this.diagram[i][j] = -1;
      }
    }
    this.moveback = false;
  }

  clearDiagram(): void {
    this.clearDiagramInternal();
    this.usedCell = -1;
    this.lastClock = Value.UNKNOWN;
    this.moveback = false;
    this.clockNumber = Math.floor(this.length / 2);
  }

  private setClockNumber(value: number): void {
    this.clockNumber = value < 100 ? value : 1;
  }

  private moveBack(): void {
    if (this.length >= 1) {
      for (let i: number = 0; i < this.channelCount; i++) {
        for (let j: number = 0; j < this.length - 1; j++) {
          this.diagram[i][j] = this.diagram[i][j + 1];
        }
        this.diagram[i][this.length - 1] = -1;
      }
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clock: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const enable: Value = inputs.length > this.channelCount ? inputs[this.channelCount] : Value.UNKNOWN;
    const clear: Value = inputs.length > this.channelCount + 1 ?
      inputs[this.channelCount + 1] : Value.UNKNOWN;
    if (!clock.equals(Value.UNKNOWN) && !bitExact(clear, true) && !bitExact(enable, false)) {
      const lastclock: Value = this.lastClock;
      this.lastClock = clock;
      if (!lastclock.equals(Value.UNKNOWN)) {
        if (!lastclock.equals(clock)) {
          if (this.usedCell < this.length - 1) {
            this.usedCell++;
          }
          if (this.moveback) {
            this.moveBack();
            if (clock.equals(Value.TRUE)) {
              this.setClockNumber(this.clockNumber + 1);
            }
          }
          if (this.usedCell === this.length - 1) {
            this.moveback = true;
          }
          for (let i: number = 0; i < this.channelCount; i++) {
            this.diagram[i][this.usedCell] = this.stateNumber(
              i < inputs.length ? inputs[i] : Value.UNKNOWN);
          }
        } else if (this.usedCell !== -1) {
          for (let i: number = 1; i < this.channelCount; i++) {
            this.diagram[i][this.usedCell] = this.stateNumber(
              i < inputs.length ? inputs[i] : Value.UNKNOWN);
          }
        }
      }
    } else if (bitExact(clear, true)) {
      this.clearDiagramInternal();
      this.usedCell = -1;
      this.lastClock = Value.UNKNOWN;
      this.moveback = false;
      this.clockNumber = Math.floor(this.length / 2);
    }
    return new Array<Value>(0);
  }

  getDiagramState(row: number, cell: number): boolean | null {
    if (row < 0 || row >= this.channelCount || cell < 0 || cell >= this.length) {
      return null;
    }
    const value: number = this.diagram[row][cell];
    if (value === 1) {
      return true;
    }
    if (value === 0) {
      return false;
    }
    return null;
  }

  getUsedCell(): number {
    return this.usedCell;
  }

  getClockNumber(): number {
    return this.clockNumber;
  }

  isMoveBack(): boolean {
    return this.moveback;
  }
}

function makeDigitalOscilloscope(id: string, attributes: Record<string, string>):
  AdvancedIoDefinition {
  const component: string = 'Digital oscilloscope';
  const signalInputs: number = readIntAttr(attributes, 'inputs', 3, 1, 32, component);
  const nState: number = readIntAttr(attributes, 'nState', 10, 4, 35, component);
  let frontLines: string = 'rising';
  const frontRaw: string | undefined = attrString(attributes, 'frontlines');
  if (frontRaw !== undefined) {
    const value: string = frontRaw.trim().toLowerCase();
    if (value === 'no' || value === 'rising' || value === 'falling' || value === 'both') {
      frontLines = value;
    } else {
      throw new Error(component + ': invalid frontlines "' + frontRaw + '"');
    }
  }
  const showClock: boolean = readBoolAttr(attributes, 'showclock', true, component);
  const seeds: PortSeed[] = [];
  for (let i: number = 0; i <= signalInputs; i++) {
    const name: string = i === 0 ? 'clock' : 'in' + (i - 1);
    seeds.push(new PortSeed(name, false, 1, 0, 30 * i));
  }
  seeds.push(new PortSeed('enable', false, 1, 20, 30 * signalInputs + 20));
  seeds.push(new PortSeed('clear', false, 1, 30, 30 * signalInputs + 20));
  return makeAdvancedDefinition('Digital oscilloscope', id, seeds,
    new DigitalOscilloscopeState(signalInputs, nState, frontLines, showClock), attributes);
}

/* -------------------------------------------------------------------------- */
/* Input/Output-Extra: NE555                                                   */
/* -------------------------------------------------------------------------- */

function parseEngineeringValue(raw: string | undefined, isCapacitor: boolean,
  defaultValue: number, minimum: number, maximum: number, component: string): number {
  if (raw === undefined) {
    return defaultValue;
  }
  let text: string = raw.trim();
  if (text.length === 0) {
    throw new Error(component + ': empty engineering value');
  }
  text = text.replace(/\s+/g, '');
  const lower: string = text.toLowerCase();
  let hadFaradUnit: boolean = false;
  if (isCapacitor) {
    if (lower.endsWith('farads')) {
      text = text.substring(0, text.length - 6);
      hadFaradUnit = true;
    } else if (lower.endsWith('farad')) {
      text = text.substring(0, text.length - 5);
      hadFaradUnit = true;
    } else if (text.endsWith('F')) {
      text = text.substring(0, text.length - 1);
      hadFaradUnit = true;
    }
  } else {
    if (lower.endsWith('ohms')) {
      text = text.substring(0, text.length - 4);
    } else if (lower.endsWith('ohm')) {
      text = text.substring(0, text.length - 3);
    } else if (text.endsWith('\u03A9')) {
      text = text.substring(0, text.length - 1);
    } else if (text.endsWith('\u2126')) {
      text = text.substring(0, text.length - 1);
    }
  }
  const match: RegExpExecArray | null =
    /^([+-]?(?:\d+(?:\.\d*)?|\.\d+))(.*)$/.exec(text);
  if (match === null) {
    throw new Error(component + ': invalid engineering value "' + raw + '"');
  }
  const numeric: number = Number(match[1]);
  const prefix: string = match[2];
  if (!Number.isFinite(numeric)) {
    throw new Error(component + ': invalid engineering value "' + raw + '"');
  }
  let multiplier: number;
  if (isCapacitor) {
    if (prefix === '') {
      multiplier = hadFaradUnit ? 1000000 : 1;
    } else if (prefix === 'u' || prefix === '\u00B5' || prefix === '\u03BC') {
      multiplier = 1;
    } else if (prefix === 'm') {
      multiplier = 1000;
    } else if (prefix === 'n') {
      multiplier = 0.001;
    } else if (prefix === 'p') {
      multiplier = 0.000001;
    } else if (prefix === 'k' || prefix === 'K') {
      multiplier = 1000000000;
    } else if (prefix === 'M') {
      multiplier = 1000000000000;
    } else {
      throw new Error(component + ': invalid capacitor prefix "' + prefix + '"');
    }
  } else {
    if (prefix === '') {
      multiplier = 1;
    } else if (prefix === 'k' || prefix === 'K') {
      multiplier = 1000;
    } else if (prefix === 'M') {
      multiplier = 1000000;
    } else if (prefix === 'G') {
      multiplier = 1000000000;
    } else if (prefix === 'm') {
      multiplier = 0.001;
    } else if (prefix === 'u' || prefix === '\u00B5' || prefix === '\u03BC') {
      multiplier = 0.000001;
    } else {
      throw new Error(component + ': invalid resistor prefix "' + prefix + '"');
    }
  }
  const stored: number = numeric * multiplier;
  const rounded: number = Math.round(stored);
  if (Math.abs(stored - rounded) > 0.000001) {
    throw new Error(component + ': engineering value must be a whole stored unit: "' + raw + '"');
  }
  if (rounded < minimum || rounded > maximum) {
    throw new Error(component + ': engineering value out of range: "' + raw + '"');
  }
  return rounded;
}

export class Ne555State extends AdvancedIoState {
  readonly mode: string;
  readonly resistanceOhm: number;
  readonly capMicroFarad: number;
  private clockSource: MonotonicClock = new SystemMonotonicClock();
  private lastUpdateNanos: number;
  private capVoltage: number = 0.0;
  private vccVoltage: number = 5.0;
  private outputHigh: boolean = true;
  private disch: boolean = true;
  private running: boolean = false;
  private waiting: boolean = false;
  private activeElapsedSec: number = 0.0;
  private lastTrigLow: boolean = false;

  constructor(mode: string, resistanceOhm: number, capMicroFarad: number) {
    super('NE555');
    this.mode = mode;
    this.resistanceOhm = resistanceOhm;
    this.capMicroFarad = capMicroFarad;
    this.lastUpdateNanos = this.clockSource.nowNanos();
  }

  setMonotonicClock(clock: MonotonicClock | null): void {
    this.clockSource = clock === null ? new SystemMonotonicClock() : clock;
    this.lastUpdateNanos = this.clockSource.nowNanos();
  }

  private getCapFarad(): number {
    return this.capMicroFarad * 1e-6;
  }

  getTimerPeriod(): number {
    const capacitance: number = this.getCapFarad();
    if (this.mode === 'astable') {
      const r2Fixed: number = 1000.0;
      return 0.693 * (r2Fixed + 2.0 * this.resistanceOhm) * capacitance;
    }
    return 1.1 * this.resistanceOhm * capacitance;
  }

  getTimerFrequency(): number {
    if (this.mode !== 'astable') {
      return 0.0;
    }
    const period: number = this.getTimerPeriod();
    return period > 0 ? 1.0 / period : 0.0;
  }

  private updateCap(dt: number, targetVoltage: number, rCharge: number): void {
    if (rCharge > 0) {
      const capacitance: number = this.getCapFarad();
      const timeConstant: number = rCharge * capacitance;
      if (timeConstant > 1e-18) {
        const chargeFraction: number = 1.0 - Math.exp(-dt / timeConstant);
        const clampedFraction: number = Math.min(chargeFraction, 1.0 - 1e-6);
        this.capVoltage += (targetVoltage - this.capVoltage) * clampedFraction;
      } else {
        this.capVoltage = targetVoltage;
      }
    }
  }

  private doAstable(lowerThreshold: number, upperThreshold: number, dt: number): void {
    const r2Fixed: number = 1000.0;
    const r1: number = this.resistanceOhm;
    const vcc: number = this.vccVoltage;
    if (!this.running && !this.waiting) {
      this.capVoltage = lowerThreshold;
      this.outputHigh = true;
      this.disch = false;
      this.running = true;
    }
    if (this.outputHigh && !this.disch) {
      this.updateCap(dt, vcc, r2Fixed + r1);
      if (this.capVoltage >= upperThreshold) {
        this.outputHigh = false;
        this.disch = true;
      }
    } else if (!this.outputHigh && this.disch) {
      this.updateCap(dt, 0.0, r1);
      if (this.capVoltage <= lowerThreshold) {
        this.outputHigh = true;
        this.disch = false;
      }
    }
  }

  private doMonostable(trigLow: boolean, upperThreshold: number, dt: number): void {
    const resistance: number = this.resistanceOhm;
    const capacitance: number = this.getCapFarad();
    if (!this.running && !this.waiting) {
      this.outputHigh = false;
      this.disch = true;
      this.capVoltage = 0.0;
      if (trigLow) {
        this.running = true;
        this.outputHigh = true;
        this.disch = false;
        this.activeElapsedSec = 0.0;
      }
    } else if (this.running) {
      this.outputHigh = true;
      this.disch = false;
      const pulseWidth: number = 1.1 * resistance * capacitance;
      this.activeElapsedSec += dt;
      const vcc: number = this.vccVoltage;
      const timeConstant: number = resistance * capacitance;
      if (timeConstant > 1e-18) {
        const chargeFraction: number = 1.0 - Math.exp(-dt / timeConstant);
        this.capVoltage += (vcc - this.capVoltage) * chargeFraction;
      } else {
        this.capVoltage = vcc;
      }
      if (this.capVoltage >= upperThreshold || this.activeElapsedSec >= pulseWidth) {
        this.outputHigh = false;
        this.disch = true;
        this.running = false;
        this.waiting = true;
      }
    } else if (this.waiting) {
      this.outputHigh = false;
      this.disch = true;
      this.updateCap(dt, 0.0, 1000.0);
      if (!trigLow && this.capVoltage < 0.1) {
        this.waiting = false;
      }
    }
  }

  private update(dt: number, trigLow: boolean): void {
    this.lastTrigLow = trigLow;
    const upperThreshold: number = this.vccVoltage * 2.0 / 3.0;
    if (this.mode === 'astable') {
      this.doAstable(this.vccVoltage / 3.0, upperThreshold, dt);
    } else {
      this.doMonostable(trigLow, upperThreshold, dt);
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const trig: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const trigLow: boolean = this.mode === 'monostable' && bitExact(trig, false);
    const now: number = this.clockSource.nowNanos();
    let dt: number = 0.0;
    if (now > this.lastUpdateNanos) {
      dt = Math.min((now - this.lastUpdateNanos) / 1e9, 0.1);
    }
    this.lastUpdateNanos = now;
    this.update(dt, trigLow);
    const out: Value[] = new Array<Value>(1);
    out[0] = this.outputHigh ? Value.TRUE : Value.FALSE;
    return out;
  }

  advanceBySeconds(seconds: number): boolean {
    let dt: number = Number.isFinite(seconds) ? seconds : 0.0;
    if (dt < 0.0) {
      dt = 0.0;
    }
    this.update(dt, this.lastTrigLow);
    this.lastUpdateNanos = this.clockSource.nowNanos();
    return this.outputHigh;
  }

  isOutputHigh(): boolean {
    return this.outputHigh;
  }

  isDischarging(): boolean {
    return this.disch;
  }

  isTimerRunning(): boolean {
    return this.running;
  }

  isTimerWaiting(): boolean {
    return this.waiting;
  }

  getCapVoltage(): number {
    return this.capVoltage;
  }
}

function makeNE555(id: string, attributes: Record<string, string>): AdvancedIoDefinition {
  const component: string = 'NE555';
  let mode: string = 'astable';
  const modeRaw: string | undefined = attrString(attributes, 'mode');
  if (modeRaw !== undefined) {
    const value: string = modeRaw.trim().toLowerCase();
    if (value === 'astable' || value === 'monostable') {
      mode = value;
    } else {
      throw new Error(component + ': invalid mode "' + modeRaw + '"');
    }
  }
  const r1Raw: string | undefined = attrString(attributes, 'r1');
  const c1Raw: string | undefined = attrString(attributes, 'c1');
  const r1: number = parseEngineeringValue(r1Raw, false, 71660, 1000, 10000000, component);
  const c1: number = parseEngineeringValue(c1Raw, true, 10, 10, 1000, component);
  const state: Ne555State = new Ne555State(mode, r1, c1);
  const seeds: PortSeed[] = [];
  if (mode === 'monostable') {
    seeds.push(new PortSeed('out', true, 1, 80, 0));
    seeds.push(new PortSeed('trig', false, 1, -80, 10));
  } else {
    seeds.push(new PortSeed('out', true, 1, 80, 0));
  }
  return makeAdvancedDefinition('NE555', id, seeds, state, attributes);
}

/* -------------------------------------------------------------------------- */
/* Factory                                                                     */
/* -------------------------------------------------------------------------- */

function normalizeComponentName(name: string): string {
  return name.trim().toLowerCase().replace(/\s+/g, ' ');
}

export function createAdvancedIoComponent(componentName: string, id: string,
  attributes: Record<string, string> = {}): AdvancedIoDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('Advanced IO component name must be a string');
  }
  if (typeof id !== 'string' || id.length === 0) {
    throw new Error('Advanced IO component id must be a non-empty string');
  }
  const attrs: Record<string, string> = attributes === null || attributes === undefined ?
    {} : attributes;
  const name: string = normalizeComponentName(componentName);
  switch (name) {
    case 'binary to bcd':
    case 'binary to bcd converter':
    case 'binary_to_bcd_converter':
    case 'binarytobcd':
    case 'bin to bcd':
      return makeBinaryToBcd(id, attrs);
    case 'bcd to seven segment':
    case 'bcd to seven segment display':
    case 'bcd to 7 segment':
    case 'bcd to 7-segment display':
    case 'bcd_to_7_segment_decoder':
    case 'bcdtosevensegmentdisplay':
      return makeBcdToSevenSegment(id, attrs);
    case 'led matrix':
    case 'ledmatrix':
    case 'dotmatrix':
    case 'led matrix (dotmatrix)':
      return makeLedMatrix(id, attrs);
    case 'tty':
    case 'tty component':
      return makeTty(id, attrs);
    case 'port i/o':
    case 'port i/o (portio)':
    case 'port io':
    case 'portio':
      return makePortIo(id, attrs);
    case 'reptar local bus':
    case 'reptar lb':
    case 'reptarlb':
      return makeReptarLocalBus(id, attrs);
    case 'telnet':
      return makeTelnet(id, attrs);
    case 'real-time clock':
    case 'real time clock':
    case 'realtimeclock':
      return makeRealTimeClock(id, attrs);
    case 'matrix keypad':
    case 'matrixkeypad':
      return makeMatrixKeypad(id, attrs);
    case 'rgb video':
    case 'rgbvideo':
    case 'video':
      return makeRgbVideo(id, attrs);
    case 'pla':
    case 'pla rom':
    case 'plarom':
    case 'programmable logic array':
      return makePlaRom(id, attrs);
    case 'digital oscilloscope':
    case 'digitaloscilloscope':
    case 'digital oscilloscope component':
      return makeDigitalOscilloscope(id, attrs);
    case 'ne555':
      return makeNE555(id, attrs);
    default:
      throw new Error('Unsupported advanced IO component "' + componentName + '"');
  }
}
