/**
 * Logisim Mobile - basic digital I/O component factories.
 *
 * Covers the upstream std/io components Button, Dip switch, Joystick,
 * Keyboard, LED, LED Bar, RGB LED, 7-Segment Display and Hex Digit Display,
 * plus the std/io/extra components Switch, Buzzer, Slider, Two-Way Switch and
 * 2-Pin LED.
 *
 * Each factory returns an IoDefinition holding the simulation ComponentNode
 * and the upstream port geometry (name, direction, width, dx, dy). Interactive
 * components expose readable/writable state on the definition; display
 * components expose their last evaluated display state. Buzzer audio and
 * other platform services stay outside the core; Buzzer only keeps the
 * sampled audio parameters for a platform adapter to read.
 *
 * Not covered here: RGB Video, Telnet, Port I/O, TTY, LED Matrix, Real-Time
 * Clock, Matrix Keypad, Reptar Local Bus and the remaining SoC/extra devices.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { MAX_WIDTH, Sig, Value } from './Value';

/** Port direction strings used in IoPortDefinition. */
export const IO_INPUT: string = 'input';
export const IO_OUTPUT: string = 'output';

export class IoPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly isOutput: boolean;
  readonly isInput: boolean;
  readonly index: number;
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
    this.nodeIndex = nodeIndex;
    this.delay = delay;
  }
}

export class BuzzerState {
  readonly on: boolean;
  readonly active: boolean;
  readonly frequencyHz: number;
  readonly hz: number;
  readonly volume: number;
  readonly dutyCycle: number;
  readonly waveform: string;
  readonly channel: number;
  readonly smoothLevel: number;
  readonly smoothWidth: number;

  constructor(on: boolean, frequencyHz: number, volume: number, dutyCycle: number,
    waveform: string, channel: number, smoothLevel: number, smoothWidth: number) {
    this.on = on;
    this.active = on;
    this.frequencyHz = frequencyHz;
    this.hz = frequencyHz;
    this.volume = volume;
    this.dutyCycle = dutyCycle;
    this.waveform = waveform;
    this.channel = channel;
    this.smoothLevel = smoothLevel;
    this.smoothWidth = smoothWidth;
  }

  isOn(): boolean {
    return this.on;
  }

  getFrequencyHz(): number {
    return this.frequencyHz;
  }
}

/** Base class for component-specific state and evaluation behaviour. */
export abstract class IoStateController implements Evaluator {
  protected readonly kind: string;

  constructor(kind: string) {
    this.kind = kind;
  }

  abstract evaluate(node: ComponentNode, inputs: Value[]): Value[];

  protected unsupported(operation: string): Error {
    return new Error(this.kind + ': ' + operation + ' is not supported for this component');
  }

  press(): void {
    throw this.unsupported('press');
  }

  release(): void {
    throw this.unsupported('release');
  }

  setPressed(pressed: boolean): void {
    throw this.unsupported('setPressed');
  }

  isPressed(): boolean {
    throw this.unsupported('isPressed');
  }

  setActive(active: boolean): void {
    throw this.unsupported('setActive');
  }

  isActive(): boolean {
    throw this.unsupported('isActive');
  }

  toggle(): void {
    throw this.unsupported('toggle');
  }

  setSelected(second: boolean): void {
    throw this.unsupported('setSelected');
  }

  isSelected(): boolean {
    throw this.unsupported('isSelected');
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

  setNumber(value: number): void {
    throw this.unsupported('setNumber');
  }

  getNumber(): number {
    throw this.unsupported('getNumber');
  }

  setPosition(x: number, y: number = 0): void {
    throw this.unsupported('setPosition');
  }

  getPosition(): number {
    throw this.unsupported('getPosition');
  }

  getX(): number {
    throw this.unsupported('getX');
  }

  getY(): number {
    throw this.unsupported('getY');
  }

  getValueX(): number {
    throw this.unsupported('getValueX');
  }

  getValueY(): number {
    throw this.unsupported('getValueY');
  }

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

  getValue(): number {
    throw this.unsupported('getValue');
  }

  setValue(value: number): void {
    throw this.unsupported('setValue');
  }

  getOutputValue(): Value {
    throw this.unsupported('getOutputValue');
  }

  isOn(): boolean {
    throw this.unsupported('isOn');
  }

  isLit(): boolean {
    throw this.unsupported('isLit');
  }

  getSegmentMask(): number {
    throw this.unsupported('getSegmentMask');
  }

  getSegments(): boolean[] {
    throw this.unsupported('getSegments');
  }

  isSegmentLit(index: number): boolean {
    throw this.unsupported('isSegmentLit');
  }

  getDigit(): number {
    throw this.unsupported('getDigit');
  }

  getSummary(): number {
    throw this.unsupported('getSummary');
  }

  getEffectiveSummary(): number {
    throw this.unsupported('getEffectiveSummary');
  }

  isRedOn(): boolean {
    throw this.unsupported('isRedOn');
  }

  isGreenOn(): boolean {
    throw this.unsupported('isGreenOn');
  }

  isBlueOn(): boolean {
    throw this.unsupported('isBlueOn');
  }

  getCell(row: number, col: number): Value {
    throw this.unsupported('getCell');
  }

  isCellLit(row: number, col: number): boolean {
    throw this.unsupported('isCellLit');
  }

  getGrid(): Value[][] {
    throw this.unsupported('getGrid');
  }

  getCells(): Value[] {
    throw this.unsupported('getCells');
  }

  getLitGrid(): boolean[][] {
    throw this.unsupported('getLitGrid');
  }

  getLedState(): number {
    throw this.unsupported('getLedState');
  }

  isForward(): boolean {
    throw this.unsupported('isForward');
  }

  isReverse(): boolean {
    throw this.unsupported('isReverse');
  }

  getWaveform(): string {
    throw this.unsupported('getWaveform');
  }

  getChannel(): number {
    throw this.unsupported('getChannel');
  }

  getSmoothLevel(): number {
    throw this.unsupported('getSmoothLevel');
  }

  getSmoothWidth(): number {
    throw this.unsupported('getSmoothWidth');
  }

  getBuzzerState(): BuzzerState {
    throw this.unsupported('getBuzzerState');
  }

  getFrequencyHz(): number {
    throw this.unsupported('getFrequencyHz');
  }

  getVolume(): number {
    throw this.unsupported('getVolume');
  }

  getDutyCycle(): number {
    throw this.unsupported('getDutyCycle');
  }
}

export class IoDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: IoPortDefinition[];
  readonly state: IoStateController;

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: IoPortDefinition[], state: IoStateController) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
    this.state = state;
  }

  inputPorts(): IoPortDefinition[] {
    const out: IoPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (!this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): IoPortDefinition[] {
    const out: IoPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): IoPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name || this.ports[i].name.toLowerCase() === lower) {
        return this.ports[i];
      }
    }
    return null;
  }

  press(): void {
    this.state.press();
  }

  release(): void {
    this.state.release();
  }

  setPressed(pressed: boolean): void {
    this.state.setPressed(pressed);
  }

  isPressed(): boolean {
    return this.state.isPressed();
  }

  buttonPressed(): boolean {
    return this.state.isPressed();
  }

  setButtonPressed(pressed: boolean): void {
    this.state.setPressed(pressed);
  }

  setActive(active: boolean): void {
    this.state.setActive(active);
  }

  isActive(): boolean {
    return this.state.isActive();
  }

  switchActive(): boolean {
    return this.state.isActive();
  }

  setSwitchActive(active: boolean): void {
    this.state.setActive(active);
  }

  toggle(): void {
    this.state.toggle();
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

  setNumber(value: number): void {
    this.state.setNumber(value);
  }

  getNumber(): number {
    return this.state.getNumber();
  }

  setPosition(x: number, y: number = 0): void {
    this.state.setPosition(x, y);
  }

  setJoystickPosition(x: number, y: number): void {
    this.state.setPosition(x, y);
  }

  setSliderPosition(position: number): void {
    this.state.setPosition(position, 0);
  }

  getPosition(): number {
    return this.state.getPosition();
  }

  getSliderPosition(): number {
    return this.state.getPosition();
  }

  getX(): number {
    return this.state.getX();
  }

  getY(): number {
    return this.state.getY();
  }

  getValueX(): number {
    return this.state.getValueX();
  }

  getValueY(): number {
    return this.state.getValueY();
  }

  insertChar(ch: string): boolean {
    return this.state.insertChar(ch);
  }

  pressKey(ch: string): boolean {
    return this.state.insertChar(ch);
  }

  insertText(text: string): void {
    this.state.insertText(text);
  }

  typeText(text: string): void {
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

  clearBuffer(): void {
    this.state.clear();
  }

  getBuffer(): string {
    return this.state.getBuffer();
  }

  getKeyboardBuffer(): string {
    return this.state.getBuffer();
  }

  getBufferLength(): number {
    return this.state.getBufferLength();
  }

  getValue(): number {
    return this.state.getValue();
  }

  setValue(value: number): void {
    this.state.setValue(value);
  }

  setSliderValue(value: number): void {
    this.state.setValue(value);
  }

  getSliderValue(): number {
    return this.state.getValue();
  }

  getOutputValue(): Value {
    return this.state.getOutputValue();
  }

  getDisplayValue(): Value {
    return this.state.getOutputValue();
  }

  isOn(): boolean {
    return this.state.isOn();
  }

  isLit(): boolean {
    return this.state.isLit();
  }

  getSegmentMask(): number {
    return this.state.getSegmentMask();
  }

  getSegments(): boolean[] {
    return this.state.getSegments();
  }

  isSegmentLit(index: number): boolean {
    return this.state.isSegmentLit(index);
  }

  getDigit(): number {
    return this.state.getDigit();
  }

  getSummary(): number {
    return this.state.getSummary();
  }

  getEffectiveSummary(): number {
    return this.state.getEffectiveSummary();
  }

  isRedOn(): boolean {
    return this.state.isRedOn();
  }

  isGreenOn(): boolean {
    return this.state.isGreenOn();
  }

  isBlueOn(): boolean {
    return this.state.isBlueOn();
  }

  getRed(): boolean {
    return this.state.isRedOn();
  }

  getGreen(): boolean {
    return this.state.isGreenOn();
  }

  getBlue(): boolean {
    return this.state.isBlueOn();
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

  getCells(): Value[] {
    return this.state.getCells();
  }

  getLitGrid(): boolean[][] {
    return this.state.getLitGrid();
  }

  getLedState(): number {
    return this.state.getLedState();
  }

  getState(): number {
    return this.state.getValue();
  }

  getOutputState(): Value {
    return this.state.getOutputValue();
  }

  getDisplayState(): number {
    return this.state.getValue();
  }

  isForward(): boolean {
    return this.state.isForward();
  }

  isReverse(): boolean {
    return this.state.isReverse();
  }

  setSelected(second: boolean): void {
    this.state.setSelected(second);
  }

  isSelected(): boolean {
    return this.state.isSelected();
  }

  getBuzzerState(): BuzzerState {
    return this.state.getBuzzerState();
  }

  isBuzzerOn(): boolean {
    return this.state.getBuzzerState().on;
  }

  getFrequencyHz(): number {
    return this.state.getFrequencyHz();
  }

  getVolume(): number {
    return this.state.getVolume();
  }

  getDutyCycle(): number {
    return this.state.getDutyCycle();
  }

  getWaveform(): string {
    return this.state.getWaveform();
  }

  getChannel(): number {
    return this.state.getChannel();
  }

  getSmoothLevel(): number {
    return this.state.getSmoothLevel();
  }

  getSmoothWidth(): number {
    return this.state.getSmoothWidth();
  }
}

/* -------------------------------------------------------------------------- */
/* Attribute helpers                                                           */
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

function readFacing(attributes: Record<string, string>, defaultValue: string,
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

function readBool(attributes: Record<string, string>, name: string,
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

function readInt(attributes: Record<string, string>, name: string, defaultValue: number,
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

function readBitWidth(attributes: Record<string, string>, name: string, fallbackName: string,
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

function parseHexInteger(raw: string, component: string, name: string): number {
  let text: string = raw.trim().toLowerCase();
  if (text.length === 0) {
    throw new Error(component + ': ' + name + ' is empty');
  }
  let negative: boolean = false;
  if (text.startsWith('-')) {
    negative = true;
    text = text.substring(1);
  } else if (text.startsWith('+')) {
    text = text.substring(1);
  }
  let radix: number = 10;
  let digits: string = text;
  if (text.startsWith('0x')) {
    radix = 16;
    digits = text.substring(2);
  } else if (text.startsWith('0b')) {
    radix = 2;
    digits = text.substring(2);
  } else if (text.startsWith('0') && text.length > 1) {
    radix = 8;
    digits = text.substring(1);
  }
  if (digits.length === 0) {
    throw new Error(component + ': invalid ' + name + ': "' + raw + '"');
  }
  let value: number = 0;
  for (let i: number = 0; i < digits.length; i++) {
    const code: number = digits.charCodeAt(i);
    let digit: number = -1;
    if (code >= 48 && code <= 57) {
      digit = code - 48;
    } else if (code >= 97 && code <= 102) {
      digit = code - 87;
    }
    if (digit < 0 || digit >= radix) {
      throw new Error(component + ': invalid ' + name + ': "' + raw + '"');
    }
    value = value * radix + digit;
    if (!Number.isSafeInteger(value)) {
      throw new Error(component + ': ' + name + ' is out of range: "' + raw + '"');
    }
  }
  return negative ? -value : value;
}

function readTrigger(attributes: Record<string, string>, component: string): string {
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

function readSelectLoc(attributes: Record<string, string>, component: string): string {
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

/* -------------------------------------------------------------------------- */
/* Value helpers                                                               */
/* -------------------------------------------------------------------------- */

function knownFromNumber(width: number, value: number): Value {
  const bits: boolean[] = new Array<boolean>(width);
  let remaining: number = Math.floor(value);
  for (let i: number = 0; i < width; i++) {
    const residue: number = remaining % 2;
    bits[i] = residue === 1 || residue === -1;
    remaining = Math.floor(remaining / 2);
  }
  return Value.known(width, bits);
}

/** Mirrors upstream Value.toLongValue(): -1 for any unknown/error bit. */
function valueToNumber(value: Value): number {
  if (value === null || value === undefined || !value.isFullyDefined()) {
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

function bitList(value: Value, width: number): Value[] {
  const bits: Value[] = new Array<Value>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = value.get(i);
  }
  return bits;
}

class IoOffset {
  readonly x: number;
  readonly y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

/** Rotates an offset from the unrotated east orientation, matching upstream Location.rotate. */
function rotateOffset(x: number, y: number, facing: string): IoOffset {
  if (facing === 'north') {
    return new IoOffset(y, -x);
  }
  if (facing === 'west') {
    return new IoOffset(-x, -y);
  }
  if (facing === 'south') {
    return new IoOffset(-y, x);
  }
  return new IoOffset(x, y);
}

function isExact(value: Value, desired: boolean): boolean {
  if (value === null || value === undefined || value.width() !== 1) {
    return false;
  }
  return value.equals(desired ? Value.TRUE : Value.FALSE);
}

/* -------------------------------------------------------------------------- */
/* Port construction                                                           */
/* -------------------------------------------------------------------------- */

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

function makeDefinition(componentName: string, id: string, seeds: PortSeed[],
  controller: IoStateController): IoDefinition {
  const inputs: Port[] = [];
  const outputs: Port[] = [];
  const ports: IoPortDefinition[] = [];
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
    ports.push(new IoPortDefinition(seed.name, seed.isOutput ? IO_OUTPUT : IO_INPUT,
      seed.width, seed.dx, seed.dy, seed.isOutput, i, nodeIndex,
      seed.isOutput ? seed.delay : MIN_DELAY));
  }
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, controller);
  return new IoDefinition(componentName, id, node, ports, controller);
}

/* -------------------------------------------------------------------------- */
/* Controllers                                                                 */
/* -------------------------------------------------------------------------- */

class ButtonController extends IoStateController {
  private readonly pressMode: string;
  private pressed: boolean = false;

  constructor(pressMode: string) {
    super('Button');
    this.pressMode = pressMode;
  }

  private outputValue(): Value {
    const on: boolean = this.pressMode === 'active' ? this.pressed : !this.pressed;
    return on ? Value.TRUE : Value.FALSE;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.outputValue();
    return out;
  }

  press(): void {
    this.pressed = true;
  }

  release(): void {
    this.pressed = false;
  }

  setPressed(pressed: boolean): void {
    this.pressed = pressed;
  }

  isPressed(): boolean {
    return this.pressed;
  }

  setActive(active: boolean): void {
    this.pressed = active;
  }

  isActive(): boolean {
    return this.pressed;
  }

  toggle(): void {
    this.pressed = !this.pressed;
  }

  getValue(): number {
    return this.outputValue().equals(Value.TRUE) ? 1 : 0;
  }
}

class DipSwitchController extends IoStateController {
  private readonly size: number;
  private readonly bits: boolean[];

  constructor(size: number, resetMode: string, positions: number) {
    super('Dip switch');
    this.size = size;
    this.bits = new Array<boolean>(size);
    let initial: number = 0;
    if (resetMode === 'closed') {
      initial = DipSwitchController.mask(size);
    } else if (resetMode === 'last') {
      initial = DipSwitchController.unsigned32(positions) % Math.pow(2, Math.min(size, 32));
    }
    for (let i: number = 0; i < size; i++) {
      const factor: number = Math.pow(2, i);
      const digit: number = Math.floor(initial / factor) % 2;
      this.bits[i] = digit === 1;
    }
  }

  private static mask(size: number): number {
    return size >= 32 ? 4294967295 : Math.pow(2, size) - 1;
  }

  private static unsigned32(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    let v: number = Math.trunc(value) % 4294967296;
    if (v < 0) {
      v += 4294967296;
    }
    return v;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.size);
    for (let i: number = 0; i < this.size; i++) {
      out[i] = this.bits[i] ? Value.TRUE : Value.FALSE;
    }
    return out;
  }

  setBit(index: number, bit: boolean): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return;
    }
    this.bits[index] = bit;
  }

  getBit(index: number): boolean {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return false;
    }
    return this.bits[index];
  }

  toggleBit(index: number): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.size) {
      return;
    }
    this.bits[index] = !this.bits[index];
  }

  setBits(bits: boolean[]): void {
    if (!Array.isArray(bits) || bits.length !== this.size) {
      throw new Error('Dip switch: setBits expects ' + this.size + ' boolean entries');
    }
    for (let i: number = 0; i < this.size; i++) {
      if (typeof bits[i] !== 'boolean') {
        throw new Error('Dip switch: bit ' + i + ' is not a boolean');
      }
      this.bits[i] = bits[i];
    }
  }

  getBits(): boolean[] {
    return this.bits.slice();
  }

  setNumber(value: number): void {
    if (!Number.isFinite(value)) {
      throw new Error('Dip switch: value must be finite');
    }
    const unsigned: number = DipSwitchController.unsigned32(value);
    for (let i: number = 0; i < this.size; i++) {
      const digit: number = Math.floor(unsigned / Math.pow(2, i)) % 2;
      this.bits[i] = digit === 1;
    }
  }

  getNumber(): number {
    let value: number = 0;
    let factor: number = 1;
    for (let i: number = 0; i < this.size; i++) {
      if (this.bits[i]) {
        value += factor;
      }
      factor = factor * 2;
    }
    return value;
  }

  getValue(): number {
    return this.getNumber();
  }

  setValue(value: number): void {
    this.setNumber(value);
  }
}

class JoystickController extends IoStateController {
  private readonly bits: number;
  private xPos: number = 0;
  private yPos: number = 0;

  constructor(bits: number) {
    super('Joystick');
    this.bits = bits;
  }

  private clamp(value: number): number {
    if (!Number.isFinite(value)) {
      throw new Error('Joystick: position must be finite');
    }
    const truncated: number = Math.trunc(value);
    if (truncated < -14) {
      return -14;
    }
    if (truncated > 14) {
      return 14;
    }
    return truncated;
  }

  private mapped(position: number): number {
    const steps: number = Math.pow(2, this.bits) - 1;
    let value: number = Math.floor((position + 14) * steps / 29) + 1;
    if (this.bits > 4) {
      if (value >= Math.floor(steps / 2)) {
        value += 1;
      }
    }
    return value;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(2);
    out[0] = knownFromNumber(this.bits, this.mapped(this.xPos));
    out[1] = knownFromNumber(this.bits, this.mapped(this.yPos));
    return out;
  }

  setPosition(x: number, y: number = 0): void {
    this.xPos = this.clamp(x);
    this.yPos = this.clamp(y);
  }

  release(): void {
    this.xPos = 0;
    this.yPos = 0;
  }

  getX(): number {
    return this.xPos;
  }

  getY(): number {
    return this.yPos;
  }

  getValueX(): number {
    return this.mapped(this.xPos);
  }

  getValueY(): number {
    return this.mapped(this.yPos);
  }
}

class KeyboardController extends IoStateController {
  private readonly capacity: number;
  private readonly trigger: string;
  private buffer: number[] = [];
  private cursor: number = 0;
  private lastClock: Value = Value.UNKNOWN;

  constructor(capacity: number, trigger: string) {
    super('Keyboard');
    this.capacity = capacity;
    this.trigger = trigger;
  }

  private insertCode(code: number): boolean {
    if (this.buffer.length >= this.capacity) {
      return false;
    }
    this.buffer.splice(this.cursor, 0, code);
    this.cursor += 1;
    return true;
  }

  private clearBuffer(): void {
    this.buffer = [];
    this.cursor = 0;
  }

  private dequeue(): number {
    if (this.buffer.length === 0) {
      return 0;
    }
    const result: number = this.buffer[0];
    this.buffer.splice(0, 1);
    if (this.cursor > 0) {
      this.cursor -= 1;
    }
    return result;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clr: Value = inputs[0];
    const clock: Value = inputs[1];
    const enable: Value = inputs[2];
    const last: Value = this.lastClock;
    this.lastClock = clock;
    if (clr.equals(Value.TRUE)) {
      this.clearBuffer();
    } else if (!enable.equals(Value.FALSE)) {
      let go: boolean = false;
      if (this.trigger === 'falling') {
        go = last.equals(Value.TRUE) && clock.equals(Value.FALSE);
      } else {
        go = last.equals(Value.FALSE) && clock.equals(Value.TRUE);
      }
      if (go) {
        this.dequeue();
      }
    }
    const front: number = this.buffer.length > 0 ? this.buffer[0] : 0;
    const out: Value[] = new Array<Value>(2);
    out[0] = front !== 0 ? Value.TRUE : Value.FALSE;
    out[1] = knownFromNumber(7, front & 0x7f);
    return out;
  }

  insertChar(ch: string): boolean {
    if (typeof ch !== 'string' || ch.length === 0) {
      return false;
    }
    return this.insertCode(ch.charCodeAt(0));
  }

  insertText(text: string): void {
    if (typeof text !== 'string') {
      return;
    }
    for (let i: number = 0; i < text.length; i++) {
      if (!this.insertCode(text.charCodeAt(i))) {
        break;
      }
    }
  }

  deleteChar(): boolean {
    if (this.cursor >= this.buffer.length) {
      return false;
    }
    this.buffer.splice(this.cursor, 1);
    return true;
  }

  backspace(): boolean {
    if (this.cursor <= 0) {
      return false;
    }
    this.cursor -= 1;
    this.buffer.splice(this.cursor, 1);
    return true;
  }

  clear(): void {
    this.clearBuffer();
  }

  getBuffer(): string {
    let text: string = '';
    for (let i: number = 0; i < this.buffer.length; i++) {
      text += String.fromCharCode(this.buffer[i]);
    }
    return text;
  }

  getBufferLength(): number {
    return this.buffer.length;
  }
}

class SliderController extends IoStateController {
  private readonly width: number;
  private readonly rightToLeft: boolean;
  private position: number;

  constructor(width: number, rightToLeft: boolean) {
    super('Slider');
    this.width = width;
    this.rightToLeft = rightToLeft;
    this.position = rightToLeft ? 255 : 0;
  }

  private currentValue(): number {
    const complete: number = this.rightToLeft ? 255 - this.position : this.position;
    return Math.floor(complete / Math.pow(2, 8 - this.width));
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = knownFromNumber(this.width, this.currentValue());
    return out;
  }

  setPosition(x: number, y: number = 0): void {
    if (!Number.isFinite(x)) {
      throw new Error('Slider: position must be finite');
    }
    let value: number = Math.trunc(x);
    if (value < 0) {
      value = 0;
    }
    if (value > 255) {
      value = 255;
    }
    this.position = value;
  }

  getPosition(): number {
    return this.position;
  }

  setValue(value: number): void {
    if (!Number.isFinite(value)) {
      throw new Error('Slider: value must be finite');
    }
    const maximum: number = Math.pow(2, this.width) - 1;
    let valueInt: number = Math.trunc(value);
    if (valueInt < 0) {
      valueInt = 0;
    }
    if (valueInt > maximum) {
      valueInt = maximum;
    }
    const complete: number = valueInt * Math.pow(2, 8 - this.width);
    this.position = this.rightToLeft ? 255 - complete : complete;
    if (this.position < 0) {
      this.position = 0;
    }
    if (this.position > 255) {
      this.position = 255;
    }
  }

  getValue(): number {
    return this.currentValue();
  }

  setNumber(value: number): void {
    this.setValue(value);
  }

  getNumber(): number {
    return this.currentValue();
  }
}

class SwitchController extends IoStateController {
  private readonly width: number;
  private active: boolean = false;

  constructor(width: number) {
    super('Switch');
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    out[0] = this.active ? inputs[0] : Value.unknown(this.width);
    return out;
  }

  setActive(active: boolean): void {
    this.active = active;
  }

  isActive(): boolean {
    return this.active;
  }

  toggle(): void {
    this.active = !this.active;
  }

  press(): void {
    this.active = true;
  }

  release(): void {
    this.active = false;
  }

  setPressed(pressed: boolean): void {
    this.active = pressed;
  }

  isPressed(): boolean {
    return this.active;
  }

  getValue(): number {
    return this.active ? 1 : 0;
  }
}

class TwoWaySwitchController extends IoStateController {
  private readonly mode: string;
  private readonly width: number;
  private active: boolean = false;

  constructor(mode: string, width: number) {
    super('Two-Way Switch');
    this.mode = mode;
    this.width = width;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const unknown: Value = Value.unknown(this.width);
    if (this.mode === '1in2out') {
      const input: Value = inputs[0];
      const out: Value[] = new Array<Value>(2);
      out[0] = this.active ? unknown : input;
      out[1] = this.active ? input : unknown;
      return out;
    }
    const selected: Value = this.active ? inputs[1] : inputs[0];
    const out: Value[] = new Array<Value>(1);
    out[0] = selected;
    return out;
  }

  setActive(active: boolean): void {
    this.active = active;
  }

  isActive(): boolean {
    return this.active;
  }

  toggle(): void {
    this.active = !this.active;
  }

  press(): void {
    this.active = true;
  }

  release(): void {
    this.active = false;
  }

  setPressed(pressed: boolean): void {
    this.active = pressed;
  }

  isPressed(): boolean {
    return this.active;
  }

  setSelected(second: boolean): void {
    this.active = second;
  }

  isSelected(): boolean {
    return this.active;
  }

  getValue(): number {
    return this.active ? 1 : 0;
  }
}

class LedController extends IoStateController {
  private readonly active: boolean;
  private value: Value = Value.UNKNOWN;

  constructor(active: boolean) {
    super('LED');
    this.active = active;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    this.value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    return new Array<Value>(0);
  }

  getOutputValue(): Value {
    return this.value;
  }

  isOn(): boolean {
    return this.value.equals(this.active ? Value.TRUE : Value.FALSE);
  }

  isLit(): boolean {
    return this.isOn();
  }

  getValue(): number {
    return valueToNumber(this.value);
  }
}

class LedBarController extends IoStateController {
  private readonly rows: number;
  private readonly cols: number;
  private readonly inputType: string;
  private readonly persistTicks: number;
  private grid: Value[];
  private persistTo: number[];
  private tick: number = 0;

  constructor(rows: number, cols: number, inputType: string, persistTicks: number) {
    super('LED Bar');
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
    const values: Value[] = bitList(vector, this.rows);
    for (let i: number = 0; i < values.length; i++) {
      const value: Value = values[i];
      if (LedBarController.isTrue(this.grid[location])) {
        this.persistTo[location] = persist - 1;
      }
      this.grid[location] = value;
      if (LedBarController.isTrue(value)) {
        this.persistTo[location] = persist;
      }
      location += stride;
    }
  }

  private setRow(index: number, vector: Value, persist: number): void {
    let location: number = (index + 1) * this.cols - 1;
    const stride: number = -1;
    const values: Value[] = bitList(vector, this.cols);
    for (let i: number = 0; i < values.length; i++) {
      const value: Value = values[i];
      if (LedBarController.isTrue(this.grid[location])) {
        this.persistTo[location] = persist - 1;
      }
      this.grid[location] = value;
      if (LedBarController.isTrue(value)) {
        this.persistTo[location] = persist;
      }
      location += stride;
    }
  }

  private setSelect(rowVector: Value, colVector: Value, persist: number): void {
    const rowValues: Value[] = bitList(rowVector, this.rows);
    const colValues: Value[] = bitList(colVector, this.cols);
    let location: number = 0;
    for (let i: number = rowValues.length - 1; i >= 0; i--) {
      let wholeRow: Value = rowValues[i];
      if (wholeRow.equals(Value.TRUE)) {
        for (let j: number = colValues.length - 1; j >= 0; j--) {
          const value: Value = colValues[colValues.length - 1 - j];
          if (LedBarController.isTrue(this.grid[location])) {
            this.persistTo[location] = persist - 1;
          }
          this.grid[location] = value;
          if (LedBarController.isTrue(value)) {
            this.persistTo[location] = persist;
          }
          location += 1;
        }
      } else {
        if (!wholeRow.equals(Value.FALSE)) {
          wholeRow = Value.ERROR;
        }
        for (let j: number = colValues.length - 1; j >= 0; j--) {
          if (LedBarController.isTrue(this.grid[location])) {
            this.persistTo[location] = persist - 1;
          }
          this.grid[location] = wholeRow;
          location += 1;
        }
      }
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const current: number = this.tick;
    const persist: number = current + this.persistTicks;
    if (this.inputType === 'row') {
      for (let i: number = 0; i < this.rows; i++) {
        this.setRow(i, inputs[i], persist);
      }
    } else if (this.inputType === 'column') {
      for (let i: number = 0; i < this.cols; i++) {
        this.setColumn(i, inputs[i], persist);
      }
    } else {
      this.setSelect(inputs[1], inputs[0], persist);
    }
    this.tick = current + 1;
    return new Array<Value>(0);
  }

  private checkCell(row: number, col: number): number {
    if (!Number.isSafeInteger(row) || row < 0 || row >= this.rows ||
      !Number.isSafeInteger(col) || col < 0 || col >= this.cols) {
      throw new Error('LED Bar: cell (' + row + ',' + col + ') is out of range');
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

class RgbLedController extends IoStateController {
  private readonly active: boolean;
  private summary: number = 0;

  constructor(active: boolean) {
    super('RGB LED');
    this.active = active;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    let summary: number = 0;
    for (let i: number = 0; i < 3; i++) {
      if (isExact(inputs[i], true)) {
        summary |= 1 << i;
      }
    }
    this.summary = summary;
    return new Array<Value>(0);
  }

  getSummary(): number {
    return this.summary;
  }

  getEffectiveSummary(): number {
    return this.active ? this.summary : this.summary ^ 7;
  }

  isRedOn(): boolean {
    return (this.getEffectiveSummary() & 1) !== 0;
  }

  isGreenOn(): boolean {
    return (this.getEffectiveSummary() & 2) !== 0;
  }

  isBlueOn(): boolean {
    return (this.getEffectiveSummary() & 4) !== 0;
  }

  getValue(): number {
    return this.summary;
  }

  getOutputValue(): Value {
    return knownFromNumber(3, this.summary);
  }
}

class SevenSegmentController extends IoStateController {
  private readonly active: boolean;
  private readonly hasDp: boolean;
  private readonly busMode: boolean;
  private mask: number = 0;

  constructor(active: boolean, hasDp: boolean, busMode: boolean) {
    super('7-Segment Display');
    this.active = active;
    this.hasDp = hasDp;
    this.busMode = busMode;
  }

  private segmentCount(): number {
    return this.hasDp ? 8 : 7;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const count: number = this.segmentCount();
    const bits: Value[] = new Array<Value>(count);
    if (this.busMode) {
      const bus: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
      for (let i: number = 0; i < count; i++) {
        bits[i] = bus.width() === count ? bus.get(i) : Value.ERROR;
      }
    } else {
      for (let i: number = 0; i < count; i++) {
        bits[i] = i < inputs.length ? inputs[i] : Value.ERROR;
      }
    }
    let summary: number = 0;
    for (let i: number = 0; i < count; i++) {
      if (isExact(bits[i], true)) {
        summary |= 1 << i;
      }
    }
    this.mask = summary;
    return new Array<Value>(0);
  }

  getSegmentMask(): number {
    return this.mask;
  }

  getSegments(): boolean[] {
    const count: number = this.segmentCount();
    const out: boolean[] = new Array<boolean>(count);
    for (let i: number = 0; i < count; i++) {
      out[i] = ((this.mask >> i) & 1) !== 0;
    }
    return out;
  }

  isSegmentLit(index: number): boolean {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.segmentCount()) {
      return false;
    }
    const raw: number = (this.mask >> index) & 1;
    const desired: number = this.active ? 1 : 0;
    return raw === desired;
  }

  getValue(): number {
    return this.mask;
  }

  getOutputValue(): Value {
    return knownFromNumber(8, this.mask);
  }
}

function hexSegmentPattern(value: number): number {
  switch (value) {
    case 0:
      return 0x1110111;
    case 1:
      return 0x0000011;
    case 2:
      return 0x0111110;
    case 3:
      return 0x0011111;
    case 4:
      return 0x1001011;
    case 5:
      return 0x1011101;
    case 6:
      return 0x1111101;
    case 7:
      return 0x0010011;
    case 8:
      return 0x1111111;
    case 9:
      return 0x1011011;
    case 10:
      return 0x1111011;
    case 11:
      return 0x1101101;
    case 12:
      return 0x1110100;
    case 13:
      return 0x0101111;
    case 14:
      return 0x1111100;
    case 15:
      return 0x1111000;
    case -1:
      return 0x0000000;
    default:
      return 0x0011100;
  }
}

class HexDigitController extends IoStateController {
  private readonly hasDp: boolean;
  private mask: number = 0;
  private digit: number = -1;

  constructor(hasDp: boolean) {
    super('Hex Digit Display');
    this.hasDp = hasDp;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const baseValue: Value = inputs.length > 0 ? inputs[0] : Value.unknown(4);
    const numeric: number = valueToNumber(baseValue);
    this.digit = numeric;
    const segments: number = hexSegmentPattern(numeric);
    let summary: number = 0;
    if ((segments & 0x0000001) !== 0) {
      summary |= 4;
    }
    if ((segments & 0x0000010) !== 0) {
      summary |= 2;
    }
    if ((segments & 0x0000100) !== 0) {
      summary |= 8;
    }
    if ((segments & 0x0001000) !== 0) {
      summary |= 64;
    }
    if ((segments & 0x0010000) !== 0) {
      summary |= 1;
    }
    if ((segments & 0x0100000) !== 0) {
      summary |= 16;
    }
    if ((segments & 0x1000000) !== 0) {
      summary |= 32;
    }
    if (this.hasDp && inputs.length > 1) {
      if (valueToNumber(inputs[1]) === 1) {
        summary |= 128;
      }
    }
    this.mask = summary;
    return new Array<Value>(0);
  }

  getSegmentMask(): number {
    return this.mask;
  }

  getSegments(): boolean[] {
    const out: boolean[] = new Array<boolean>(8);
    for (let i: number = 0; i < 8; i++) {
      out[i] = ((this.mask >> i) & 1) !== 0;
    }
    return out;
  }

  isSegmentLit(index: number): boolean {
    if (!Number.isSafeInteger(index) || index < 0 || index >= 8) {
      return false;
    }
    return ((this.mask >> index) & 1) !== 0;
  }

  getDigit(): number {
    return this.digit;
  }

  getValue(): number {
    return this.mask;
  }

  getOutputValue(): Value {
    return knownFromNumber(8, this.mask);
  }
}

class TwoPinLedController extends IoStateController {
  private readonly bipolar: boolean;
  private ledState: number = 0;

  constructor(bipolar: boolean) {
    super('2-Pin LED');
    this.bipolar = bipolar;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const anode: Value = inputs.length > 0 ? inputs[0] : Value.UNKNOWN;
    const cathode: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const forward: boolean = isExact(anode, true) && isExact(cathode, false);
    const reverse: boolean = isExact(anode, false) && isExact(cathode, true);
    if (this.bipolar && reverse) {
      this.ledState = 2;
    } else if (forward) {
      this.ledState = 1;
    } else {
      this.ledState = 0;
    }
    return new Array<Value>(0);
  }

  getLedState(): number {
    return this.ledState;
  }

  isForward(): boolean {
    return this.ledState === 1;
  }

  isReverse(): boolean {
    return this.ledState === 2;
  }

  isOn(): boolean {
    return this.ledState !== 0;
  }

  isLit(): boolean {
    return this.ledState !== 0;
  }

  getValue(): number {
    return this.ledState;
  }
}

class BuzzerController extends IoStateController {
  private readonly freqMeasure: string;
  private readonly volWidth: number;
  private readonly waveform: string;
  private readonly channel: number;
  private readonly smoothLevel: number;
  private readonly smoothWidth: number;
  private active: boolean = false;
  private hz: number = 0;
  private volume: number = 0.5;
  private dutyCycle: number = 128;

  constructor(freqMeasure: string, volWidth: number, waveform: string, channel: number,
    smoothLevel: number, smoothWidth: number) {
    super('Buzzer');
    this.freqMeasure = freqMeasure;
    this.volWidth = volWidth;
    this.waveform = waveform;
    this.channel = channel;
    this.smoothLevel = smoothLevel;
    this.smoothWidth = smoothWidth;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const freqValue: Value = inputs.length > 0 ? inputs[0] : Value.unknown(14);
    const enableValue: Value = inputs.length > 1 ? inputs[1] : Value.UNKNOWN;
    const volumeValue: Value = inputs.length > 2 ? inputs[2] : Value.unknown(this.volWidth);
    const pwValue: Value = inputs.length > 3 ? inputs[3] : Value.unknown(8);

    this.active = isExact(enableValue, true);
    let freq: number = valueToNumber(freqValue);
    if (freq >= 0) {
      if (this.freqMeasure === 'dhz') {
        freq = Math.trunc(freq / 10);
      }
      this.hz = freq;
    } else {
      this.hz = 440;
    }
    this.dutyCycle = pwValue.isFullyDefined() ? valueToNumber(pwValue) : 128;
    if (volumeValue.isFullyDefined()) {
      const rawVolume: number = valueToNumber(volumeValue);
      const maximum: number = Math.pow(2, this.volWidth) - 1;
      this.volume = maximum > 0 ? (rawVolume * 32767) / maximum : 0.5;
    } else {
      this.volume = 0.5;
    }
    return new Array<Value>(0);
  }

  getBuzzerState(): BuzzerState {
    return new BuzzerState(this.active, this.hz, this.volume, this.dutyCycle,
      this.waveform, this.channel, this.smoothLevel, this.smoothWidth);
  }

  getValue(): number {
    return this.active ? 1 : 0;
  }

  getWaveform(): string {
    return this.waveform;
  }

  getChannel(): number {
    return this.channel;
  }

  getSmoothLevel(): number {
    return this.smoothLevel;
  }

  getSmoothWidth(): number {
    return this.smoothWidth;
  }

  isOn(): boolean {
    return this.active;
  }

  getFrequencyHz(): number {
    return this.hz;
  }

  getVolume(): number {
    return this.volume;
  }

  getDutyCycle(): number {
    return this.dutyCycle;
  }
}

/* -------------------------------------------------------------------------- */
/* Factory                                                                     */
/* -------------------------------------------------------------------------- */

function makeButton(id: string, attributes: Record<string, string>): IoDefinition {
  let pressMode: string = 'active';
  const raw: string | undefined = attrString(attributes, 'press');
  if (raw !== undefined) {
    const value: string = raw.trim().toLowerCase();
    if (value !== 'active' && value !== 'passive') {
      throw new Error('Button: invalid press "' + raw + '"');
    }
    pressMode = value;
  }
  readFacing(attributes, 'east', 'Button');
  const seeds: PortSeed[] = [
    new PortSeed('out', true, 1, 0, 0)
  ];
  return makeDefinition('Button', id, seeds, new ButtonController(pressMode));
}

function makeDipSwitch(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Dip switch';
  const facing: string = readFacing(attributes, 'north', component);
  const number: number = readBitWidth(attributes, 'number', '', 8, 1, 32, component);
  let resetMode: string = 'open';
  const resetRaw: string | undefined = attrString(attributes, 'resetbehavior');
  if (resetRaw !== undefined) {
    const value: string = resetRaw.trim().toLowerCase();
    if (value !== 'open' && value !== 'closed' && value !== 'last') {
      throw new Error(component + ': invalid resetbehavior "' + resetRaw + '"');
    }
    resetMode = value;
  }
  let positions: number = 0;
  const positionsRaw: string | undefined = attrString(attributes, 'positions');
  if (positionsRaw !== undefined) {
    positions = parseHexInteger(positionsRaw, component, 'positions');
  }
  let dx: number = 0;
  let dy: number = 0;
  let cx: number = 0;
  let cy: number = 0;
  if (facing === 'west') {
    dy = -10;
  } else if (facing === 'east') {
    dy = 10;
  } else if (facing === 'south') {
    cx = -10 * (number + 1);
    dx = 10;
  } else {
    dx = 10;
  }
  const seeds: PortSeed[] = [];
  for (let i: number = 0; i < number; i++) {
    seeds.push(new PortSeed('sw_' + (i + 1), true, 1,
      cx + (i + 1) * dx, cy + (i + 1) * dy));
  }
  return makeDefinition(component, id, seeds,
    new DipSwitchController(number, resetMode, positions));
}

function makeJoystick(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Joystick';
  const facing: string = readFacing(attributes, 'east', component);
  const bits: number = readBitWidth(attributes, 'bits', 'width', 4, 2, 5, component);
  let x0: number;
  let y0: number;
  let x1: number;
  let y1: number;
  if (facing === 'north') {
    x0 = -20;
    y0 = -10;
    x1 = -10;
    y1 = -10;
  } else if (facing === 'south') {
    x0 = -20;
    y0 = 20;
    x1 = -10;
    y1 = 20;
  } else if (facing === 'west') {
    x0 = -30;
    y0 = 0;
    x1 = -30;
    y1 = 10;
  } else {
    x0 = 0;
    y0 = 0;
    x1 = 0;
    y1 = 10;
  }
  const seeds: PortSeed[] = [
    new PortSeed('x', true, bits, x0, y0),
    new PortSeed('y', true, bits, x1, y1)
  ];
  return makeDefinition(component, id, seeds, new JoystickController(bits));
}

function makeKeyboard(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Keyboard';
  const buflen: number = readInt(attributes, 'buflen', 32, 1, 256, component);
  const trigger: string = readTrigger(attributes, component);
  const seeds: PortSeed[] = [
    new PortSeed('clr', false, 1, 20, 10),
    new PortSeed('ck', false, 1, 0, 0),
    new PortSeed('re', false, 1, 10, 10),
    new PortSeed('avl', true, 1, 130, 10, 11),
    new PortSeed('out', true, 7, 140, 10, 9)
  ];
  return makeDefinition(component, id, seeds, new KeyboardController(buflen, trigger));
}

function makeLed(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'LED';
  readFacing(attributes, 'west', component);
  const active: boolean = readBool(attributes, 'active', true, component);
  const seeds: PortSeed[] = [
    new PortSeed('in', false, 1, 0, 0)
  ];
  return makeDefinition(component, id, seeds, new LedController(active));
}

function makeLedBar(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'LED Bar';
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
  const facing: string = readFacing(attributes, 'east', component);
  const height: number = readInt(attributes, 'height', 3, 1, 8, component);
  const cols: number = readBitWidth(attributes, 'matrixcols', '', 8, 1, MAX_WIDTH, component);
  const rows: number = readBitWidth(attributes, 'matrixrows', '', 1, 1, MAX_WIDTH, component);
  const selectLoc: string = readSelectLoc(attributes, component);
  const persist: number = readInt(attributes, 'persist', 0, 0, 2147483647, component);

  const seeds: PortSeed[] = [];
  if (inputType === 'column') {
    const y: number = selectLoc === 'bl' ? 0 : rows * -10 * height;
    for (let i: number = 0; i < cols; i++) {
      const offset: IoOffset = rotateOffset(10 * i, y, facing);
      seeds.push(new PortSeed('col' + i, false, rows, offset.x, offset.y));
    }
  } else if (inputType === 'row') {
    const x: number = selectLoc === 'bl' ? 0 : cols * 10;
    for (let i: number = 0; i < rows; i++) {
      const offset: IoOffset = rotateOffset(x, 10 * i, facing);
      seeds.push(new PortSeed('row' + i, false, cols, offset.x, offset.y));
    }
  } else {
    if (rows <= 1) {
      const p0: IoOffset = rotateOffset(0, 0, facing);
      const p1: IoOffset = rotateOffset(10 * cols, 0, facing);
      seeds.push(new PortSeed('columns', false, cols, p0.x, p0.y));
      seeds.push(new PortSeed('rows', false, rows, p1.x, p1.y));
    } else {
      const x: number = selectLoc === 'bl' ? 0 : cols * 10;
      const p0: IoOffset = rotateOffset(x, 0, facing);
      const p1: IoOffset = rotateOffset(x, 10, facing);
      seeds.push(new PortSeed('columns', false, cols, p0.x, p0.y));
      seeds.push(new PortSeed('rows', false, rows, p1.x, p1.y));
    }
  }
  return makeDefinition(component, id, seeds,
    new LedBarController(rows, cols, inputType, persist));
}

function makeRgbLed(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'RGB LED';
  const facing: string = readFacing(attributes, 'west', component);
  const active: boolean = readBool(attributes, 'active', true, component);
  let cx: number = 0;
  let cy: number = 0;
  let stepX: number = 0;
  let stepY: number = 0;
  if (facing === 'north') {
    cy = 10;
    stepX = 10;
  } else if (facing === 'east') {
    cx = -10;
    stepY = 10;
  } else if (facing === 'south') {
    cy = -10;
    stepX = -10;
  } else {
    cx = 10;
    stepY = -10;
  }
  const seeds: PortSeed[] = [
    new PortSeed('RED', false, 1, 0, 0),
    new PortSeed('GREEN', false, 1, cx + stepX, cy + stepY),
    new PortSeed('BLUE', false, 1, cx - stepX, cy - stepY)
  ];
  return makeDefinition(component, id, seeds, new RgbLedController(active));
}

function readBusSide(attributes: Record<string, string>, component: string): string {
  const raw: string | undefined = attrString(attributes, 'busside');
  if (raw === undefined) {
    return 'west';
  }
  const value: string = raw.trim().toLowerCase();
  if (value !== 'north' && value !== 'south' && value !== 'east' && value !== 'west') {
    throw new Error(component + ': invalid busside "' + raw + '"');
  }
  return value;
}

function sevenSegmentBusPosition(side: string): IoOffset {
  const x: number = 10;
  if (side === 'north') {
    return new IoOffset(x, 0);
  }
  if (side === 'south') {
    return new IoOffset(x, 60);
  }
  if (side === 'east') {
    return new IoOffset(40, 30);
  }
  return new IoOffset(-10, 30);
}

function makeSevenSegment(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = '7-Segment Display';
  const active: boolean = readBool(attributes, 'active', true, component);
  const hasDp: boolean = readBool(attributes, 'decimalPoint', true, component);
  let inputMode: string = 'separate';
  let inputRaw: string | undefined = attrString(attributes, 'input');
  if (inputRaw === undefined) {
    inputRaw = attrString(attributes, 'inputmode');
  }
  if (inputRaw !== undefined) {
    const value: string = inputRaw.trim().toLowerCase();
    if (value === 'separate' || value === 'bus') {
      inputMode = value;
    } else {
      throw new Error(component + ': invalid input "' + inputRaw + '"');
    }
  }
  const busSide: string = readBusSide(attributes, component);
  const seeds: PortSeed[] = [];
  if (inputMode === 'bus') {
    const position: IoOffset = sevenSegmentBusPosition(busSide);
    const width: number = hasDp ? 8 : 7;
    seeds.push(new PortSeed('bus', false, width, position.x, position.y));
  } else {
    seeds.push(new PortSeed('Segment_A', false, 1, 20, 0));
    seeds.push(new PortSeed('Segment_B', false, 1, 30, 0));
    seeds.push(new PortSeed('Segment_C', false, 1, 20, 60));
    seeds.push(new PortSeed('Segment_D', false, 1, 10, 60));
    seeds.push(new PortSeed('Segment_E', false, 1, 0, 60));
    seeds.push(new PortSeed('Segment_F', false, 1, 10, 0));
    seeds.push(new PortSeed('Segment_G', false, 1, 0, 0));
    if (hasDp) {
      seeds.push(new PortSeed('DecimalPoint', false, 1, 30, 60));
    }
  }
  return makeDefinition(component, id, seeds,
    new SevenSegmentController(active, hasDp, inputMode === 'bus'));
}

function makeHexDigit(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Hex Digit Display';
  const hasDp: boolean = readBool(attributes, 'decimalPoint', true, component);
  const seeds: PortSeed[] = [
    new PortSeed('hex', false, 4, 0, 0)
  ];
  if (hasDp) {
    seeds.push(new PortSeed('dp', false, 1, 20, 0));
  }
  return makeDefinition(component, id, seeds, new HexDigitController(hasDp));
}

function makeSwitch(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Switch';
  const facing: string = readFacing(attributes, 'east', component);
  const width: number = readBitWidth(attributes, 'width', '', 1, 1, MAX_WIDTH, component);
  let inX: number;
  let inY: number;
  if (facing === 'east') {
    inX = -20;
    inY = 0;
  } else if (facing === 'west') {
    inX = 20;
    inY = 0;
  } else if (facing === 'north') {
    inX = 0;
    inY = 20;
  } else {
    inX = 0;
    inY = -20;
  }
  const seeds: PortSeed[] = [
    new PortSeed('in', false, width, inX, inY),
    new PortSeed('out', true, width, 0, 0)
  ];
  return makeDefinition(component, id, seeds, new SwitchController(width));
}

function makeBuzzer(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Buzzer';
  const facing: string = readFacing(attributes, 'west', component);
  const selectLoc: string = readSelectLoc(attributes, component);
  let freqMeasure: string = 'hz';
  const freqRaw: string | undefined = attrString(attributes, 'freq_measure');
  if (freqRaw !== undefined) {
    const value: string = freqRaw.trim().toLowerCase();
    if (value === 'hz') {
      freqMeasure = 'hz';
    } else if (value === 'dhz') {
      freqMeasure = 'dhz';
    } else {
      throw new Error(component + ': invalid freq_measure "' + freqRaw + '"');
    }
  }
  const volWidth: number = readBitWidth(attributes, 'vol_width', '', 7, 1, MAX_WIDTH, component);
  let waveform: string = 'Sine';
  const waveRaw: string | undefined = attrString(attributes, 'waveform');
  if (waveRaw !== undefined) {
    const value: string = waveRaw.trim().toLowerCase();
    if (value === 'sine') {
      waveform = 'Sine';
    } else if (value === 'square') {
      waveform = 'Square';
    } else if (value === 'triangle') {
      waveform = 'Triangle';
    } else if (value === 'sawtooth') {
      waveform = 'Sawtooth';
    } else if (value === 'noise') {
      waveform = 'Noise';
    } else {
      throw new Error(component + ': invalid waveform "' + waveRaw + '"');
    }
  }
  let channel: number = 3;
  const channelRaw: string | undefined = attrString(attributes, 'channel');
  if (channelRaw !== undefined) {
    const value: string = channelRaw.trim().toLowerCase();
    if (value === 'both' || value === '3') {
      channel = 3;
    } else if (value === 'left' || value === '1') {
      channel = 1;
    } else if (value === 'right' || value === '2') {
      channel = 2;
    } else {
      throw new Error(component + ': invalid channel "' + channelRaw + '"');
    }
  }
  const smoothLevel: number = readInt(attributes, 'smooth_level', 2, 0, 10, component);
  const smoothWidth: number = readInt(attributes, 'smooth_width', 2, 1, 10, component);

  let freqX: number;
  let freqY: number;
  let volX: number;
  let volY: number;
  if (facing === 'east' || facing === 'west') {
    freqX = 0;
    freqY = -10;
    volX = 0;
    volY = 10;
  } else {
    freqX = -10;
    freqY = 0;
    volX = 10;
    volY = 0;
  }
  let pwX: number = 20;
  let pwY: number = 20;
  if (facing === 'north' || facing === 'south') {
    pwX = selectLoc === 'bl' ? -pwX : pwX;
    pwY = facing === 'south' ? -pwY : pwY;
  } else {
    pwX = facing === 'east' ? -pwX : pwX;
    pwY = selectLoc === 'tr' ? -pwY : pwY;
  }
  const seeds: PortSeed[] = [
    new PortSeed('freq', false, 14, freqX, freqY),
    new PortSeed('enable', false, 1, 0, 0),
    new PortSeed('vol', false, volWidth, volX, volY),
    new PortSeed('pw', false, 8, pwX, pwY)
  ];
  return makeDefinition(component, id, seeds,
    new BuzzerController(freqMeasure, volWidth, waveform, channel, smoothLevel, smoothWidth));
}

function makeSlider(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Slider';
  readFacing(attributes, 'east', component);
  const width: number = readBitWidth(attributes, 'width', '', 8, 1, 8, component);
  let rightToLeft: boolean = false;
  const dirRaw: string | undefined = attrString(attributes, 'Direction');
  if (dirRaw === undefined) {
    const lower: string | undefined = attrString(attributes, 'direction');
    if (lower !== undefined) {
      const value: string = lower.trim().toLowerCase();
      if (value === 'right_to_left' || value === 'rtl') {
        rightToLeft = true;
      } else if (value !== 'left_to_right' && value !== 'ltr') {
        throw new Error(component + ': invalid direction "' + lower + '"');
      }
    }
  } else {
    const value: string = dirRaw.trim().toLowerCase();
    if (value === 'right_to_left' || value === 'rtl') {
      rightToLeft = true;
    } else if (value !== 'left_to_right' && value !== 'ltr') {
      throw new Error(component + ': invalid direction "' + dirRaw + '"');
    }
  }
  const seeds: PortSeed[] = [
    new PortSeed('out', true, width, 0, 0)
  ];
  return makeDefinition(component, id, seeds, new SliderController(width, rightToLeft));
}

function makeTwoWaySwitch(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = 'Two-Way Switch';
  let mode: string = '1in2out';
  const modeRaw: string | undefined = attrString(attributes, 'mode');
  if (modeRaw !== undefined) {
    const value: string = modeRaw.trim().toLowerCase();
    if (value === '1in2out' || value === '2in1out') {
      mode = value;
    } else {
      throw new Error(component + ': invalid mode "' + modeRaw + '"');
    }
  }
  const facing: string = readFacing(attributes, 'east', component);
  const width: number = readBitWidth(attributes, 'width', '', 1, 1, MAX_WIDTH, component);
  const oneInTwoOut: boolean = mode === '1in2out';
  const commonX: number = oneInTwoOut ? -20 : 20;
  const pairX: number = oneInTwoOut ? 20 : -20;
  const commonOutput: boolean = !oneInTwoOut;
  const pairOutput: boolean = oneInTwoOut;
  let p0x: number;
  let p0y: number;
  let p1x: number;
  let p1y: number;
  let p2x: number;
  let p2y: number;
  if (facing === 'east') {
    p0x = commonX;
    p0y = 0;
    p1x = pairX;
    p1y = -10;
    p2x = pairX;
    p2y = 10;
  } else if (facing === 'west') {
    p0x = -commonX;
    p0y = 0;
    p1x = -pairX;
    p1y = -10;
    p2x = -pairX;
    p2y = 10;
  } else if (facing === 'south') {
    p0x = 0;
    p0y = -commonX;
    p1x = -10;
    p1y = -pairX;
    p2x = 10;
    p2y = -pairX;
  } else {
    p0x = 0;
    p0y = commonX;
    p1x = -10;
    p1y = pairX;
    p2x = 10;
    p2y = pairX;
  }
  const name0: string = oneInTwoOut ? 'in' : 'out';
  const name1: string = oneInTwoOut ? 'out0' : 'in0';
  const name2: string = oneInTwoOut ? 'out1' : 'in1';
  const seeds: PortSeed[] = [
    new PortSeed(name0, commonOutput, width, p0x, p0y),
    new PortSeed(name1, pairOutput, width, p1x, p1y),
    new PortSeed(name2, pairOutput, width, p2x, p2y)
  ];
  return makeDefinition(component, id, seeds,
    new TwoWaySwitchController(mode, width));
}

function makeTwoPinLed(id: string, attributes: Record<string, string>): IoDefinition {
  const component: string = '2-Pin LED';
  const facing: string = readFacing(attributes, 'west', component);
  const bipolar: boolean = readBool(attributes, 'bipolar', false, component);
  let anodeX: number;
  let anodeY: number;
  let cathodeX: number;
  let cathodeY: number;
  if (facing === 'west') {
    anodeX = -10;
    anodeY = 0;
    cathodeX = 10;
    cathodeY = 0;
  } else if (facing === 'east') {
    anodeX = 10;
    anodeY = 0;
    cathodeX = -10;
    cathodeY = 0;
  } else if (facing === 'north') {
    anodeX = 0;
    anodeY = 10;
    cathodeX = 0;
    cathodeY = -10;
  } else {
    anodeX = 0;
    anodeY = -10;
    cathodeX = 0;
    cathodeY = 10;
  }
  const seeds: PortSeed[] = [
    new PortSeed('anode', false, 1, anodeX, anodeY),
    new PortSeed('cathode', false, 1, cathodeX, cathodeY)
  ];
  return makeDefinition(component, id, seeds, new TwoPinLedController(bipolar));
}

export function createIoComponent(componentName: string, id: string,
  attributes: Record<string, string> = {}): IoDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('IO component name must be a string');
  }
  const attrs: Record<string, string> = attributes === null || attributes === undefined ?
    {} : attributes;
  switch (componentName) {
    case 'Button':
      return makeButton(id, attrs);
    case 'Dip switch':
    case 'DipSwitch':
      return makeDipSwitch(id, attrs);
    case 'Joystick':
      return makeJoystick(id, attrs);
    case 'Keyboard':
      return makeKeyboard(id, attrs);
    case 'LED':
    case 'Led':
      return makeLed(id, attrs);
    case 'LED Bar':
    case 'LedBar':
      return makeLedBar(id, attrs);
    case 'RGB LED':
    case 'RGBLED':
      return makeRgbLed(id, attrs);
    case '7-Segment Display':
    case 'SevenSegment':
      return makeSevenSegment(id, attrs);
    case 'Hex Digit Display':
    case 'HexDigit':
      return makeHexDigit(id, attrs);
    case 'Switch':
      return makeSwitch(id, attrs);
    case 'Buzzer':
      return makeBuzzer(id, attrs);
    case 'Slider':
      return makeSlider(id, attrs);
    case 'Two-Way Switch':
    case 'TwoWaySwitch':
      return makeTwoWaySwitch(id, attrs);
    case '2-Pin LED':
    case 'TWOPINLED':
    case 'TwoPinLed':
      return makeTwoPinLed(id, attrs);
    default:
      throw new Error('Unsupported IO component "' + componentName + '"');
  }
}
