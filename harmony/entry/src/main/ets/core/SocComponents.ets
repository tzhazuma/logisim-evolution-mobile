/**
 * Logisim Mobile - System On a Chip (std/soc) component factories.
 *
 * Covers the eight upstream Soc components from logisim-evolution
 * commit 0fbe8f35fdbc5f5eed3912439974052b9d721d69:
 *   Risc V IM simulator (Rv32imRiscV)          RV32IM + Zicsr/PLIC CPU
 *   Nios2s simulator (Nios2)                   Nios II CPU + custom ports
 *   SoC bus simulator (SocBus)                 transaction hub + trace
 *   Memory simulator (SocMemory)               sparse word memory slave
 *   Parallel input/output expander (SocPio)    MMIO GPIO + capture + IRQ
 *   VGA screen (SocVga)                        framebuffer slave/sniffer/master
 *   DMA engine (SocDma)                        MMIO control + linear copy DMA
 *   JTAG UART (SocJtagUart)                    FIFO + IRQ + keyboard/TTY pins
 *
 * The SoC bus is not a set of wires: upstream components register as bus
 * slaves/sniffers/masters on a named SocSimulationManager bus and exchange
 * 32-bit address/data SocBusTransaction objects (byte/half/word access,
 * read/write/atomic flags, hidden transactions).  Here the same protocol is
 * carried by SocBusState, which accepts slaves/sniffers attached with
 * SocState.connectBus(bus) and routes transactions synchronously.
 *
 * Platform-dependent video and serial I/O stay behind explicit adapter
 * contracts with observable attachment state:
 *   SocVgaPlatformAdapter      framebuffer presentation (onFrame)
 *   SocJtagUartPlatformAdapter host serial byte bridge (read/write/clear)
 * Without an adapter both components still run their complete local state
 * machine (local framebuffer / pin-level FIFOs) and report status strings.
 *
 * CPU notes:
 *   - RV32IM implements the base 32-bit integer ISA, M extension, Zicsr
 *     CSRs listed by upstream, MRET/ECALL/EBREAK/FENCE and the minimal
 *     single-context PLIC slave mapped at plicBaseAddress (default
 *     0x0C000000, 4 MB window).
 *   - Nios2 implements the upstream integer arithmetic/logical/shift/
 *     compare/load/store/branch/call/return/control/custom instruction set
 *     and the 14-pin custom-instruction interface.
 *   - Both CPUs mirror upstream simulation state semantics: state starts
 *     STOPPED after reset (simButtonPressed/startCpu switches to RUNNING),
 *     bus/instruction errors enter HALTED_BY_ERROR, and only a clock
 *     FALSE->TRUE edge while running executes one instruction.
 *   - Register accessors return unsigned 32-bit bit patterns.
 *
 * Not covered: ELF loading and symbol/breakpoint UI, assembler/syntax
 * highlighting, bus trace rendering/Chrome dialog, input/breakpoint UI
 * dialogs, and arbitrary custom Nios2 instruction modules beyond the
 * exported pin interface.  DMA/Memory/VGA/JTAG/PLIC MMIO all enforce
 * upstream word-access-only rules and error codes.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { Value } from './Value';

/* -------------------------------------------------------------------------- */
/* Shared constants and small helpers                                         */
/* -------------------------------------------------------------------------- */

export const SOC_ACCESS_BYTE: number = 1;
export const SOC_ACCESS_HALF_WORD: number = 2;
export const SOC_ACCESS_WORD: number = 3;

export const SOC_READ_TRANSACTION: number = 1;
export const SOC_WRITE_TRANSACTION: number = 2;
export const SOC_ATOMIC_TRANSACTION: number = 4;

export const SOC_ERROR_NONE: number = 0;
export const SOC_ERROR_NO_RESPONSE: number = 1;
export const SOC_ERROR_NO_SLAVES: number = 2;
export const SOC_ERROR_MULTIPLE_SLAVES: number = 3;
export const SOC_ERROR_NON_ATOMIC_RW: number = 4;
export const SOC_ERROR_NO_BUS_CONNECTED: number = 5;
export const SOC_ERROR_MISALIGNED_ADDRESS: number = 6;
export const SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED: number = 7;
export const SOC_ERROR_READ_ONLY: number = 8;
export const SOC_ERROR_WRITE_ONLY: number = 9;
export const SOC_ERROR_REGISTER_NOT_EXIST: number = 10;

export const SOC_SIM_RUNNING: number = 0;
export const SOC_SIM_HALTED_BY_ERROR: number = 1;
export const SOC_SIM_HALTED_BY_BREAKPOINT: number = 2;
export const SOC_SIM_HALTED_BY_STOP: number = 3;

export const SOC_PORT_INPUT: string = 'input';
export const SOC_PORT_OUTPUT: string = 'output';
export const SOC_PORT_INOUT: string = 'inout';

const SOC_UINT32_MASK: number = 0xFFFFFFFF;

function socUint(value: number): number {
  return value >>> 0;
}

function socSigned(value: number): number {
  return value | 0;
}

function socMaskWidth(value: number, width: number): number {
  if (width >= 32) {
    return value >>> 0;
  }
  if (width <= 0) {
    return 0;
  }
  return (value & ((1 << width) - 1)) >>> 0;
}

function socAttrString(attributes: Record<string, string>, name: string): string | undefined {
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

function socAttrAliases(attributes: Record<string, string>, names: string[]): string | undefined {
  for (let i: number = 0; i < names.length; i++) {
    const raw: string | undefined = socAttrString(attributes, names[i]);
    if (raw !== undefined) {
      return raw;
    }
  }
  return undefined;
}

function socReadBool(attributes: Record<string, string>, names: string[],
  defaultValue: boolean, component: string): boolean {
  const raw: string | undefined = socAttrAliases(attributes, names);
  if (raw === undefined) {
    return defaultValue;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'true' || value === '1' || value === 'yes') {
    return true;
  }
  if (value === 'false' || value === '0' || value === 'no') {
    return false;
  }
  throw new Error(component + ': invalid boolean "' + raw + '" for ' + names[0]);
}

function socParseInteger(raw: string, component: string, name: string): number {
  const text: string = raw.trim();
  if (text.length === 0) {
    throw new Error(component + ': ' + name + ' is empty');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value)) {
    throw new Error(component + ': invalid integer "' + raw + '" for ' + name);
  }
  return value;
}

function socReadInt(attributes: Record<string, string>, names: string[],
  defaultValue: number, component: string): number {
  const raw: string | undefined = socAttrAliases(attributes, names);
  if (raw === undefined) {
    return defaultValue;
  }
  return socParseInteger(raw, component, names[0]);
}

function socReadIntRange(attributes: Record<string, string>, names: string[],
  defaultValue: number, minimum: number, maximum: number, component: string): number {
  const value: number = socReadInt(attributes, names, defaultValue, component);
  if (value < minimum || value > maximum) {
    throw new Error(component + ': ' + names[0] + ' must be in ' +
      minimum + '..' + maximum + ', found ' + value);
  }
  return value;
}

function socReadWidth(attributes: Record<string, string>, names: string[],
  defaultValue: number, minimum: number, maximum: number, component: string): number {
  const raw: string | undefined = socAttrAliases(attributes, names);
  if (raw === undefined) {
    return defaultValue;
  }
  let text: string = raw.trim();
  if (text.startsWith('/')) {
    text = text.substring(1);
  }
  if (text.length === 0) {
    throw new Error(component + ': ' + names[0] + ' is empty');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value) || value < minimum || value > maximum) {
    throw new Error(component + ': ' + names[0] + ' must be an integer in ' +
      minimum + '..' + maximum + ', found "' + raw + '"');
  }
  return value;
}

function socCopyAttrs(attributes: Record<string, string>): Record<string, string> {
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

/** Mirrors upstream Value.toLongValue(): unknown/error reads as -1. */
function socValueToNumber(value: Value): number {
  if (value === null || value === undefined || value.width() <= 0 || !value.isFullyDefined()) {
    return -1;
  }
  let result: number = 0;
  let factor: number = 1;
  for (let i: number = 0; i < value.width(); i++) {
    if (value.get(i).equals(Value.TRUE)) {
      result += factor;
    }
    factor = factor * 2;
  }
  return result >>> 0;
}

function socNumberToValue(width: number, value: number): Value {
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

function socBitTrue(value: Value): boolean {
  return value !== null && value !== undefined && value.equals(Value.TRUE);
}

function socBitFalse(value: Value): boolean {
  return value !== null && value !== undefined && value.equals(Value.FALSE);
}

function socBitUnknown(value: Value): boolean {
  return value !== null && value !== undefined && value.equals(Value.UNKNOWN);
}

function socMulHighUnsigned(a: number, b: number): number {
  const ua: number = a >>> 0;
  const ub: number = b >>> 0;
  const aLo: number = ua & 0xFFFF;
  const aHi: number = (ua >>> 16) & 0xFFFF;
  const bLo: number = ub & 0xFFFF;
  const bHi: number = (ub >>> 16) & 0xFFFF;
  const p0: number = aLo * bLo;
  const mid: number = aLo * bHi + aHi * bLo;
  const carry: number = Math.floor((p0 + (mid & 0xFFFF) * 0x10000) / 0x100000000);
  const high: number = aHi * bHi + Math.floor(mid / 0x10000) + carry;
  return high >>> 0;
}

function socMulHighSignedSigned(a: number, b: number): number {
  const ua: number = a >>> 0;
  const ub: number = b >>> 0;
  let high: number = socMulHighUnsigned(ua, ub);
  if (socSigned(ua) < 0) {
    high = high - ub;
  }
  if (socSigned(ub) < 0) {
    high = high - ua;
  }
  return high >>> 0;
}

function socMulHighSignedUnsigned(a: number, b: number): number {
  const ua: number = a >>> 0;
  const ub: number = b >>> 0;
  let high: number = socMulHighUnsigned(ua, ub);
  if (socSigned(ua) < 0) {
    high = high - ub;
  }
  return high >>> 0;
}

/* -------------------------------------------------------------------------- */
/* Bus transaction and port/definition structures                             */
/* -------------------------------------------------------------------------- */

/** One SoC bus transaction, mirroring upstream SocBusTransaction. */
export class SocBusTransaction {
  type: number;
  address: number;
  writeData: number;
  readData: number;
  accessType: number;
  errorCode: number;
  hidden: boolean;
  masterId: string;
  responderId: string;

  constructor(type: number, address: number, value: number = 0,
    access: number = SOC_ACCESS_WORD, master: string = '') {
    this.type = type;
    this.address = address >>> 0;
    this.writeData = value >>> 0;
    this.readData = 0;
    this.accessType = access;
    this.errorCode = SOC_ERROR_NONE;
    this.hidden = false;
    this.masterId = master;
    this.responderId = '';
  }

  setAsHiddenTransaction(): void {
    this.hidden = true;
  }

  isHidden(): boolean {
    return this.hidden;
  }

  getAccessType(): number {
    return this.accessType;
  }

  getType(): number {
    return this.type;
  }

  isReadTransaction(): boolean {
    return (this.type & SOC_READ_TRANSACTION) !== 0;
  }

  isWriteTransaction(): boolean {
    return (this.type & SOC_WRITE_TRANSACTION) !== 0;
  }

  isAtomicTransaction(): boolean {
    return (this.type & SOC_ATOMIC_TRANSACTION) !== 0;
  }

  getAddress(): number {
    return this.address >>> 0;
  }

  getReadData(): number {
    return this.readData >>> 0;
  }

  getWriteData(): number {
    return this.writeData >>> 0;
  }

  setReadData(value: number): void {
    this.readData = value >>> 0;
  }

  setTransactionResponder(responder: string): void {
    this.responderId = responder;
  }

  getTransactionResponder(): string {
    return this.responderId;
  }

  setError(code: number): void {
    this.errorCode = code;
  }

  hasError(): boolean {
    return this.errorCode !== SOC_ERROR_NONE;
  }

  getErrorMessage(): string {
    switch (this.errorCode) {
      case SOC_ERROR_NONE:
        return 'Transaction successful';
      case SOC_ERROR_NO_RESPONSE:
        return 'No response from slave';
      case SOC_ERROR_NO_SLAVES:
        return 'No slaves attached';
      case SOC_ERROR_MULTIPLE_SLAVES:
        return 'Multiple slaves answer';
      case SOC_ERROR_NON_ATOMIC_RW:
        return 'Read/write transaction is not atomic';
      case SOC_ERROR_NO_BUS_CONNECTED:
        return 'No SoC bus connected';
      case SOC_ERROR_MISALIGNED_ADDRESS:
        return 'Misaligned address';
      case SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED:
        if (this.accessType === SOC_ACCESS_BYTE) {
          return 'Byte access not supported';
        }
        if (this.accessType === SOC_ACCESS_HALF_WORD) {
          return 'Half-word access not supported';
        }
        return 'Word access not supported';
      case SOC_ERROR_READ_ONLY:
        return 'Read only access';
      case SOC_ERROR_WRITE_ONLY:
        return 'Write only access';
      case SOC_ERROR_REGISTER_NOT_EXIST:
        return 'Register does not exist';
      default:
        return 'Unknown error';
    }
  }

  getShortErrorMessage(): string {
    return this.getErrorMessage();
  }
}

/** One port description with upstream geometry and node port indices. */
export class SocPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly delay: number;
  readonly index: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly inoutNodeIndex: number;
  readonly isInput: boolean;
  readonly isOutput: boolean;
  readonly isBidirectional: boolean;

  constructor(name: string, direction: string, width: number, dx: number, dy: number,
    delay: number, index: number, upstreamIndex: number, nodeIndex: number,
    inoutNodeIndex: number) {
    this.name = name;
    this.direction = direction;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.delay = delay;
    this.index = index;
    this.upstreamIndex = upstreamIndex;
    this.nodeIndex = nodeIndex;
    this.inoutNodeIndex = inoutNodeIndex;
    this.isInput = direction !== SOC_PORT_OUTPUT;
    this.isOutput = direction !== SOC_PORT_INPUT;
    this.isBidirectional = direction === SOC_PORT_INOUT;
  }

  outputNodeIndex(): number {
    if (this.isBidirectional) {
      return this.inoutNodeIndex;
    }
    return this.direction === SOC_PORT_OUTPUT ? this.nodeIndex : -1;
  }

  inputNodeIndex(): number {
    return this.direction !== SOC_PORT_OUTPUT ? this.nodeIndex : -1;
  }
}

/** CPU trace entry, mirroring the fields used by upstream TraceInfo. */
export class SocCpuTrace {
  readonly pc: number;
  readonly instruction: number;
  readonly error: boolean;
  readonly text: string;

  constructor(pc: number, instruction: number, error: boolean, text: string) {
    this.pc = pc >>> 0;
    this.instruction = instruction >>> 0;
    this.error = error;
    this.text = text;
  }
}

/** Optional framebuffer sink for VGA screen presentation. */
export interface SocVgaPlatformAdapter {
  onFrame(width: number, height: number, pixels: number[]): void;
}

/** Optional host byte bridge for the JTAG UART serial side. */
export interface SocJtagUartPlatformAdapter {
  writeByte(value: number): void;
  readByte(): number;
  clear(): void;
}

/** Simple in-memory VGA adapter storing the last presented frame. */
export class RecordingVgaAdapter implements SocVgaPlatformAdapter {
  width: number = 0;
  height: number = 0;
  pixels: number[] = [];
  frameCount: number = 0;

  onFrame(width: number, height: number, pixels: number[]): void {
    this.width = width;
    this.height = height;
    this.pixels = pixels.slice();
    this.frameCount += 1;
  }

  getPixel(x: number, y: number): number {
    if (x < 0 || y < 0 || x >= this.width || y >= this.height) {
      return 0;
    }
    return this.pixels[y * this.width + x];
  }
}

/** Simple in-memory JTAG UART platform bridge. */
export class RecordingJtagUartAdapter implements SocJtagUartPlatformAdapter {
  outputBytes: number[] = [];
  inputBytes: number[] = [];
  clearCount: number = 0;

  writeByte(value: number): void {
    this.outputBytes.push(value & 0xFF);
  }

  readByte(): number {
    if (this.inputBytes.length === 0) {
      return -1;
    }
    return this.inputBytes.shift() as number;
  }

  clear(): void {
    this.outputBytes = [];
    this.inputBytes = [];
    this.clearCount += 1;
  }

  pushInputByte(value: number): void {
    this.inputBytes.push(value & 0xFF);
  }

  drainOutput(): number[] {
    const out: number[] = this.outputBytes.slice();
    this.outputBytes = [];
    return out;
  }
}

/* -------------------------------------------------------------------------- */
/* Port layout builder and base state/definition                              */
/* -------------------------------------------------------------------------- */

class SocPortBuilder {
  readonly inputs: Port[] = [];
  readonly outputs: Port[] = [];
  readonly ports: SocPortDefinition[] = [];

  addInput(name: string, width: number, dx: number, dy: number): number {
    const inputIndex: number = this.inputs.length;
    this.inputs.push(new Port(width));
    const portIndex: number = this.ports.length;
    this.ports.push(new SocPortDefinition(name, SOC_PORT_INPUT, width, dx, dy,
      MIN_DELAY, portIndex, portIndex, inputIndex, -1));
    return inputIndex;
  }

  addOutput(name: string, width: number, dx: number, dy: number,
    delay: number = MIN_DELAY): number {
    const outputIndex: number = this.outputs.length;
    this.outputs.push(new Port(width, delay));
    const portIndex: number = this.ports.length;
    this.ports.push(new SocPortDefinition(name, SOC_PORT_OUTPUT, width, dx, dy,
      delay, portIndex, portIndex, outputIndex, -1));
    return outputIndex;
  }

  addInout(name: string, width: number, dx: number, dy: number,
    delay: number = MIN_DELAY): SocInoutIndices {
    const inputIndex: number = this.inputs.length;
    this.inputs.push(new Port(width));
    const outputIndex: number = this.outputs.length;
    this.outputs.push(new Port(width, delay));
    const portIndex: number = this.ports.length;
    this.ports.push(new SocPortDefinition(name, SOC_PORT_INOUT, width, dx, dy,
      delay, portIndex, portIndex, inputIndex, outputIndex));
    return new SocInoutIndices(inputIndex, outputIndex);
  }
}

class SocInoutIndices {
  readonly inputIndex: number;
  readonly outputIndex: number;

  constructor(inputIndex: number, outputIndex: number) {
    this.inputIndex = inputIndex;
    this.outputIndex = outputIndex;
  }
}

/** Base class for all SoC component states (evaluator + optional bus endpoint). */
export abstract class SocState implements Evaluator {
  readonly componentName: string;
  readonly id: string;
  protected bus: SocBusState | null = null;

  constructor(componentName: string, id: string) {
    this.componentName = componentName;
    this.id = id;
  }

  abstract evaluate(node: ComponentNode, inputs: Value[]): Value[];

  protected unsupported(operation: string): Error {
    return new Error(this.componentName + ': ' + operation +
      ' is not supported for this component');
  }

  connectBus(bus: SocBusState | null): void {
    if (this.bus !== null && this.bus !== bus) {
      this.bus.detach(this);
    }
    this.bus = bus;
    if (bus !== null) {
      bus.attach(this);
    }
  }

  connectSourceBus(bus: SocBusState | null): void {
    this.connectBus(bus);
  }

  connectDestBus(bus: SocBusState | null): void {
    this.connectBus(bus);
  }

  detachBus(): void {
    this.connectBus(null);
  }

  attachedBus(): SocBusState | null {
    return this.bus;
  }

  isBusSlave(): boolean {
    return false;
  }

  isBusSniffer(): boolean {
    return false;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    return false;
  }

  handleTransaction(trans: SocBusTransaction): void {
    // default: not a slave
  }

  sniffTransaction(trans: SocBusTransaction): void {
    // default: not a sniffer
  }

  getStartAddress(): number {
    return 0;
  }

  getMemorySize(): number {
    return 0;
  }

  getName(): string {
    return this.componentName + ':' + this.id;
  }

  protected performTransaction(bus: SocBusState | null, type: number, address: number,
    value: number, access: number, hidden: boolean): SocBusTransaction {
    const trans: SocBusTransaction = new SocBusTransaction(type, address, value, access,
      this.id);
    if (hidden) {
      trans.setAsHiddenTransaction();
    }
    if (bus === null) {
      trans.setError(SOC_ERROR_NO_BUS_CONNECTED);
    } else {
      bus.initializeTransaction(trans);
    }
    return trans;
  }

  // CPU/processor accessors.
  getProgramCounter(): number {
    throw this.unsupported('getProgramCounter');
  }

  setProgramCounter(value: number): void {
    throw this.unsupported('setProgramCounter');
  }

  getRegister(index: number): number {
    throw this.unsupported('getRegister');
  }

  setRegister(index: number, value: number): void {
    throw this.unsupported('setRegister');
  }

  isRegisterValid(index: number): boolean {
    throw this.unsupported('isRegisterValid');
  }

  getLastRegisterWritten(): number {
    throw this.unsupported('getLastRegisterWritten');
  }

  executeOne(): boolean {
    throw this.unsupported('executeOne');
  }

  isRunning(): boolean {
    throw this.unsupported('isRunning');
  }

  isHalted(): boolean {
    throw this.unsupported('isHalted');
  }

  simButtonPressed(): void {
    throw this.unsupported('simButtonPressed');
  }

  startCpu(): void {
    this.simButtonPressed();
  }

  stopCpu(): void {
    throw this.unsupported('stopCpu');
  }

  getSimulationState(): number {
    throw this.unsupported('getSimulationState');
  }

  getLastError(): string {
    throw this.unsupported('getLastError');
  }

  getTrace(): SocCpuTrace[] {
    throw this.unsupported('getTrace');
  }

  readCsr(address: number): number {
    throw this.unsupported('readCsr');
  }

  writeCsr(address: number, value: number): void {
    throw this.unsupported('writeCsr');
  }

  // Nios2 processor accessors.
  getStatus(): number {
    throw this.unsupported('getStatus');
  }

  getEstatus(): number {
    throw this.unsupported('getEstatus');
  }

  getBstatus(): number {
    throw this.unsupported('getBstatus');
  }

  getIenable(): number {
    throw this.unsupported('getIenable');
  }

  getIpending(): number {
    throw this.unsupported('getIpending');
  }

  setIpending(value: number): void {
    throw this.unsupported('setIpending');
  }

  getControlRegister(index: number): number {
    throw this.unsupported('getControlRegister');
  }

  setControlRegister(index: number, value: number): void {
    throw this.unsupported('setControlRegister');
  }

  // Memory accessors.
  readWord(address: number): number {
    throw this.unsupported('readWord');
  }

  readHalfWord(address: number): number {
    throw this.unsupported('readHalfWord');
  }

  readByte(address: number): number {
    throw this.unsupported('readByte');
  }

  writeWord(address: number, value: number): void {
    throw this.unsupported('writeWord');
  }

  writeHalfWord(address: number, value: number): void {
    throw this.unsupported('writeHalfWord');
  }

  writeByte(address: number, value: number): void {
    throw this.unsupported('writeByte');
  }

  clearMemory(): void {
    throw this.unsupported('clearMemory');
  }

  loadWords(baseAddress: number, words: number[]): void {
    throw this.unsupported('loadWords');
  }

  // PIO accessors.
  getOutputRegister(): number {
    throw this.unsupported('getOutputRegister');
  }

  getDirectionRegister(): number {
    throw this.unsupported('getDirectionRegister');
  }

  getCaptureRegister(): number {
    throw this.unsupported('getCaptureRegister');
  }

  getInterruptMask(): number {
    throw this.unsupported('getInterruptMask');
  }

  isIrqAsserted(): boolean {
    throw this.unsupported('isIrqAsserted');
  }

  resetPio(): void {
    throw this.unsupported('resetPio');
  }

  // VGA accessors.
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

  getCurrentModeName(): string {
    throw this.unsupported('getCurrentModeName');
  }

  getBufferAddress(): number {
    throw this.unsupported('getBufferAddress');
  }

  refreshFrame(): void {
    throw this.unsupported('refreshFrame');
  }

  clearFrame(): void {
    throw this.unsupported('clearFrame');
  }

  attachVgaAdapter(adapter: SocVgaPlatformAdapter | null): void {
    throw this.unsupported('attachVgaAdapter');
  }

  isPlatformAdapterAttached(): boolean {
    throw this.unsupported('isPlatformAdapterAttached');
  }

  getPlatformStatus(): string {
    throw this.unsupported('getPlatformStatus');
  }

  // DMA accessors.
  getSrcAddress(): number {
    throw this.unsupported('getSrcAddress');
  }

  getDstAddress(): number {
    throw this.unsupported('getDstAddress');
  }

  getLength(): number {
    throw this.unsupported('getLength');
  }

  getDmaControl(): number {
    throw this.unsupported('getDmaControl');
  }

  getDmaStatus(): number {
    throw this.unsupported('getDmaStatus');
  }

  isDmaBusy(): boolean {
    throw this.unsupported('isDmaBusy');
  }

  isDmaDone(): boolean {
    throw this.unsupported('isDmaDone');
  }

  getBytesDone(): number {
    throw this.unsupported('getBytesDone');
  }

  resetDma(): void {
    throw this.unsupported('resetDma');
  }

  dmaReadRegister(offset: number): number {
    throw this.unsupported('dmaReadRegister');
  }

  dmaWriteRegister(offset: number, value: number): void {
    throw this.unsupported('dmaWriteRegister');
  }

  // JTAG UART accessors.
  attachJtagAdapter(adapter: SocJtagUartPlatformAdapter | null): void {
    throw this.unsupported('attachJtagAdapter');
  }

  getWriteFifoLength(): number {
    throw this.unsupported('getWriteFifoLength');
  }

  getReadFifoLength(): number {
    throw this.unsupported('getReadFifoLength');
  }

  readDataRegister(): number {
    throw this.unsupported('readDataRegister');
  }

  writeDataRegister(value: number): void {
    throw this.unsupported('writeDataRegister');
  }

  readControlRegister(): number {
    throw this.unsupported('readControlRegister');
  }

  writeControlRegister(value: number): void {
    throw this.unsupported('writeControlRegister');
  }

  isJtagIrqPending(): boolean {
    throw this.unsupported('isJtagIrqPending');
  }

  getWriteFifoBytes(): number[] {
    throw this.unsupported('getWriteFifoBytes');
  }

  getReadFifoBytes(): number[] {
    throw this.unsupported('getReadFifoBytes');
  }
}

/** Result of createSocComponent: node, port descriptions and live state. */
export class SocComponentDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: SocPortDefinition[];
  readonly state: SocState;
  readonly attributes: Record<string, string>;

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: SocPortDefinition[], state: SocState, attributes: Record<string, string>) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
    this.state = state;
    this.attributes = attributes;
  }

  port(name: string): SocPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name || this.ports[i].name.toLowerCase() === lower) {
        return this.ports[i];
      }
    }
    return null;
  }

  inputPorts(): SocPortDefinition[] {
    const out: SocPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isInput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): SocPortDefinition[] {
    const out: SocPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  connectBus(bus: SocBusState | null): void {
    this.state.connectBus(bus);
  }
}

function finishSocComponent(componentName: string, id: string, builder: SocPortBuilder,
  state: SocState, attributes: Record<string, string>): SocComponentDefinition {
  const node: ComponentNode = new ComponentNode(id, builder.inputs, builder.outputs, state);
  return new SocComponentDefinition(componentName, id, node, builder.ports, state,
    socCopyAttrs(attributes));
}

/* -------------------------------------------------------------------------- */
/* SoC bus simulator                                                          */
/* -------------------------------------------------------------------------- */

/** Named SoC bus: slave/sniffer registry, transaction routing and trace. */
export class SocBusState extends SocState {
  readonly busId: string;
  readonly traceVisible: boolean;
  readonly traceSize: number;
  private readonly slaves: SocState[] = [];
  private readonly sniffers: SocState[] = [];
  private readonly trace: SocBusTransaction[] = [];
  private readonly resetInputIndex: number;
  private readonly maxTraceEntries: number = 10000;

  constructor(id: string, busId: string, traceSize: number, traceVisible: boolean,
    resetInputIndex: number) {
    super('SoC bus simulator', id);
    this.busId = busId;
    this.traceSize = traceSize;
    this.traceVisible = traceVisible;
    this.resetInputIndex = resetInputIndex;
  }

  attach(state: SocState): void {
    if (state.isBusSlave() && this.slaves.indexOf(state) < 0) {
      this.slaves.push(state);
    }
    if (state.isBusSniffer() && this.sniffers.indexOf(state) < 0) {
      this.sniffers.push(state);
    }
  }

  detach(state: SocState): void {
    let index: number = this.slaves.indexOf(state);
    if (index >= 0) {
      this.slaves.splice(index, 1);
    }
    index = this.sniffers.indexOf(state);
    if (index >= 0) {
      this.sniffers.splice(index, 1);
    }
  }

  getSlaves(): SocState[] {
    return this.slaves.slice();
  }

  getSniffers(): SocState[] {
    return this.sniffers.slice();
  }

  initializeTransaction(trans: SocBusTransaction): SocBusTransaction {
    let responders: number = 0;
    let responderIndex: number = -1;
    if (this.slaves.length === 0) {
      trans.setError(SOC_ERROR_NO_SLAVES);
    } else if (trans.isReadTransaction() && trans.isWriteTransaction() &&
      !trans.isAtomicTransaction()) {
      trans.setError(SOC_ERROR_NON_ATOMIC_RW);
    } else {
      for (let i: number = 0; i < this.slaves.length; i++) {
        if (this.slaves[i].canHandleTransaction(trans)) {
          responders += 1;
          responderIndex = i;
        }
      }
      if (responders === 0) {
        trans.setError(SOC_ERROR_NO_RESPONSE);
      } else if (responders !== 1) {
        trans.setError(SOC_ERROR_MULTIPLE_SLAVES);
      } else {
        this.slaves[responderIndex].handleTransaction(trans);
      }
    }
    if (!trans.hasError() && !trans.isHidden()) {
      for (let i: number = 0; i < this.sniffers.length; i++) {
        this.sniffers[i].sniffTransaction(trans);
      }
    }
    if (!trans.isHidden()) {
      while (this.trace.length >= this.maxTraceEntries) {
        this.trace.shift();
      }
      this.trace.push(trans);
    }
    return trans;
  }

  clearTrace(): void {
    this.trace.length = 0;
  }

  traceCount(): number {
    return this.trace.length;
  }

  getBusTrace(): SocBusTransaction[] {
    return this.trace.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const reset: Value = this.resetInputIndex < inputs.length ?
      inputs[this.resetInputIndex] : Value.UNKNOWN;
    if (socBitTrue(reset)) {
      this.clearTrace();
    }
    return new Array<Value>(0);
  }
}

/* -------------------------------------------------------------------------- */
/* Memory simulator                                                           */
/* -------------------------------------------------------------------------- */

/** Sparse SoC memory slave with byte/half/word transaction semantics. */
export class SocMemoryState extends SocState {
  private readonly startAddress: number;
  private readonly sizeInBytes: number;
  private readonly words: Map<number, number> = new Map<number, number>();
  private randomState: number = 0x6D2B79F5;

  constructor(id: string, startAddress: number, sizeInBytes: number) {
    super('Memory simulator', id);
    this.startAddress = ((startAddress >>> 0) & 0xFFFFFFFC) >>> 0;
    this.sizeInBytes = sizeInBytes;
  }

  isBusSlave(): boolean {
    return true;
  }

  getStartAddress(): number {
    return this.startAddress;
  }

  getMemorySize(): number {
    return this.sizeInBytes;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.startAddress >>> 0;
    const end: number = start + this.sizeInBytes;
    return addr >= start && addr < end;
  }

  private alignedWord(address: number): number {
    return ((address >>> 2) << 2) >>> 0;
  }

  private nextRandom(): number {
    let x: number = this.randomState >>> 0;
    x = (x ^ (x << 13)) >>> 0;
    x = (x ^ (x >>> 17)) >>> 0;
    x = (x ^ (x << 5)) >>> 0;
    this.randomState = x === 0 ? 0x6D2B79F5 : x;
    return x >>> 0;
  }

  private getStoredWord(aligned: number): number {
    const stored: number | undefined = this.words.get(aligned);
    if (stored === undefined) {
      return this.nextRandom();
    }
    return stored >>> 0;
  }

  private setStoredWord(aligned: number, value: number): void {
    this.words.set(aligned, value >>> 0);
  }

  private performRead(address: number, access: number): number {
    const aligned: number = this.alignedWord(address);
    const word: number = this.getStoredWord(aligned);
    if (access === SOC_ACCESS_WORD) {
      return word;
    }
    if (access === SOC_ACCESS_HALF_WORD) {
      if (((address >>> 1) & 1) === 1) {
        return (word >>> 16) & 0xFFFF;
      }
      return word & 0xFFFF;
    }
    const shift: number = (address & 3) * 8;
    return (word >>> shift) & 0xFF;
  }

  private performWrite(address: number, data: number, access: number): void {
    const value: number = data >>> 0;
    const aligned: number = this.alignedWord(address);
    if (access === SOC_ACCESS_WORD) {
      this.setStoredWord(aligned, value);
      return;
    }
    const oldWord: number = this.getStoredWord(aligned);
    if (access === SOC_ACCESS_HALF_WORD) {
      const low: number = data & 0xFFFF;
      let merged: number;
      if (((address >>> 1) & 1) === 1) {
        merged = ((oldWord & 0xFFFF) | (low << 16)) >>> 0;
      } else {
        merged = ((oldWord & 0xFFFF0000) | low) >>> 0;
      }
      this.setStoredWord(aligned, merged);
      return;
    }
    const shift: number = (address & 3) * 8;
    const mask: number = (0xFF << shift) >>> 0;
    const merged: number = (((oldWord & (~mask >>> 0)) >>> 0) |
      ((data & 0xFF) << shift)) >>> 0;
    this.setStoredWord(aligned, merged);
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.performRead(trans.getAddress(), trans.getAccessType()));
    }
    if (trans.isWriteTransaction()) {
      this.performWrite(trans.getAddress(), trans.getWriteData(), trans.getAccessType());
    }
    trans.setTransactionResponder(this.getName());
  }

  readWord(address: number): number {
    return this.performRead(address, SOC_ACCESS_WORD);
  }

  readHalfWord(address: number): number {
    return this.performRead(address, SOC_ACCESS_HALF_WORD);
  }

  readByte(address: number): number {
    return this.performRead(address, SOC_ACCESS_BYTE);
  }

  writeWord(address: number, value: number): void {
    this.performWrite(address, value, SOC_ACCESS_WORD);
  }

  writeHalfWord(address: number, value: number): void {
    this.performWrite(address, value, SOC_ACCESS_HALF_WORD);
  }

  writeByte(address: number, value: number): void {
    this.performWrite(address, value, SOC_ACCESS_BYTE);
  }

  clearMemory(): void {
    this.words.clear();
  }

  loadWords(baseAddress: number, words: number[]): void {
    for (let i: number = 0; i < words.length; i++) {
      this.writeWord((baseAddress + i * 4) >>> 0, words[i]);
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return new Array<Value>(0);
  }
}

/* -------------------------------------------------------------------------- */
/* RV32IM CPU + PLIC                                                          */
/* -------------------------------------------------------------------------- */

class PlicState {
  private readonly nrOfSources: number;
  private readonly pendingBits: boolean[] = new Array<boolean>(33);
  private readonly enableBits: boolean[] = new Array<boolean>(33);
  private readonly claimedBits: boolean[] = new Array<boolean>(33);
  private threshold: number = 0;

  constructor(nrOfSources: number) {
    this.nrOfSources = nrOfSources < 0 ? 0 : (nrOfSources > 32 ? 32 : nrOfSources);
    for (let i: number = 0; i <= 32; i++) {
      this.pendingBits[i] = false;
      this.enableBits[i] = false;
      this.claimedBits[i] = false;
    }
  }

  private bitsToWord(bits: boolean[], upper: boolean): number {
    if (upper) {
      return this.nrOfSources >= 32 && bits[32] ? 1 : 0;
    }
    let word: number = 0;
    for (let i: number = 1; i <= 31 && i <= this.nrOfSources; i++) {
      if (bits[i]) {
        word = (word | (1 << i)) >>> 0;
      }
    }
    return word >>> 0;
  }

  private writeWord(bits: boolean[], value: number, upper: boolean): void {
    if (upper) {
      if (this.nrOfSources >= 32) {
        bits[32] = (value & 1) !== 0;
      }
      return;
    }
    for (let i: number = 1; i <= 31 && i <= this.nrOfSources; i++) {
      bits[i] = ((value >>> i) & 1) !== 0;
    }
  }

  updateFromIrqPorts(levels: boolean[]): void {
    for (let src: number = 1; src <= 32; src++) {
      if (src > this.nrOfSources) {
        this.pendingBits[src] = false;
        continue;
      }
      const level: boolean = levels.length >= src ? levels[src - 1] : false;
      const claimed: boolean = this.claimedBits[src];
      this.pendingBits[src] = level && !claimed;
    }
  }

  isMachineExternalInterruptPending(): boolean {
    if (this.threshold !== 0) {
      return false;
    }
    for (let src: number = 1; src <= this.nrOfSources; src++) {
      if (this.pendingBits[src] && this.enableBits[src]) {
        return true;
      }
    }
    return false;
  }

  selectClaimId(): number {
    if (this.threshold !== 0) {
      return 0;
    }
    for (let src: number = 1; src <= this.nrOfSources; src++) {
      if (this.pendingBits[src] && this.enableBits[src]) {
        return src;
      }
    }
    return 0;
  }

  readOffset(trans: SocBusTransaction, offset: number): void {
    if (trans.isReadTransaction()) {
      switch (offset) {
        case 0x1000:
          trans.setReadData(this.bitsToWord(this.pendingBits, false));
          return;
        case 0x1004:
          trans.setReadData(this.bitsToWord(this.pendingBits, true));
          return;
        case 0x2000:
          trans.setReadData(this.bitsToWord(this.enableBits, false));
          return;
        case 0x2004:
          trans.setReadData(this.bitsToWord(this.enableBits, true));
          return;
        case 0x200000:
          trans.setReadData(this.threshold >>> 0);
          return;
        case 0x200004: {
          const id: number = this.selectClaimId();
          if (id !== 0) {
            this.pendingBits[id] = false;
            this.claimedBits[id] = true;
          }
          trans.setReadData(id);
          return;
        }
        default:
          trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
          return;
      }
    }
    if (!trans.isWriteTransaction()) {
      trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
      return;
    }
    switch (offset) {
      case 0x1000:
      case 0x1004:
        trans.setError(SOC_ERROR_READ_ONLY);
        return;
      case 0x2000:
        this.writeWord(this.enableBits, trans.getWriteData(), false);
        return;
      case 0x2004:
        this.writeWord(this.enableBits, trans.getWriteData(), true);
        return;
      case 0x200000:
        this.threshold = trans.getWriteData() >>> 0;
        return;
      case 0x200004: {
        const id: number = trans.getWriteData() >>> 0;
        if (id >= 1 && id <= this.nrOfSources) {
          this.claimedBits[id] = false;
        }
        return;
      }
      default:
        trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
        return;
    }
  }
}

export class Rv32imState extends SocState {
  private readonly resetVector: number;
  private readonly nrOfIrqs: number;
  private readonly plicBaseAddress: number;
  private readonly resetInputIndex: number;
  private readonly clockInputIndex: number;
  private readonly irqInputIndices: number[];
  private readonly registers: number[] = new Array<number>(32);
  private readonly registersValid: boolean[] = new Array<boolean>(32);
  private readonly csrAddresses: number[] = [
    0xF11, 0xF12, 0xF13, 0xF14, 0x300, 0x301, 0x304, 0x305,
    0x340, 0x341, 0x342, 0x343, 0x344, 0x7B0, 0x7B1, 0x7A0, 0x7A1, 0x7A2, 0x7A4
  ];
  private readonly csrValues: number[] = new Array<number>(19);
  private readonly plic: PlicState;
  private readonly trace: SocCpuTrace[] = [];
  private readonly maxTraceEntries: number = 256;
  private pc: number = 0;
  private lastClock: Value = Value.UNKNOWN;
  private lastRegisterWritten: number = -1;
  private simulationState: number = SOC_SIM_HALTED_BY_STOP;
  private errorMessage: string = '';

  constructor(id: string, resetVector: number, nrOfIrqs: number, plicBaseAddress: number,
    resetInputIndex: number, clockInputIndex: number, irqInputIndices: number[]) {
    super('Risc V IM simulator', id);
    this.resetVector = resetVector >>> 0;
    this.nrOfIrqs = nrOfIrqs;
    this.plicBaseAddress = ((plicBaseAddress >>> 0) & 0xFFFFFFFC) >>> 0;
    this.resetInputIndex = resetInputIndex;
    this.clockInputIndex = clockInputIndex;
    this.irqInputIndices = irqInputIndices.slice();
    this.plic = new PlicState(nrOfIrqs);
    for (let i: number = 0; i < 32; i++) {
      this.registers[i] = 0;
      this.registersValid[i] = false;
    }
    this.registersValid[0] = true;
    for (let i: number = 0; i < this.csrValues.length; i++) {
      this.csrValues[i] = 0;
    }
    this.resetCpu();
  }

  isBusSlave(): boolean {
    return true;
  }

  getStartAddress(): number {
    return this.plicBaseAddress;
  }

  getMemorySize(): number {
    return 0x00400000;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.plicBaseAddress >>> 0;
    const end: number = start + 0x00400000;
    return addr >= start && addr < end;
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    trans.setTransactionResponder(this.getName());
    if (trans.getAccessType() !== SOC_ACCESS_WORD) {
      trans.setError(SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED);
      return;
    }
    const offset: number = (trans.getAddress() >>> 0) - (this.plicBaseAddress >>> 0);
    this.plic.readOffset(trans, offset);
  }

  resetCpu(): void {
    this.pc = this.resetVector >>> 0;
    for (let i: number = 0; i < 32; i++) {
      this.registersValid[i] = false;
    }
    this.registersValid[0] = true;
    for (let i: number = 0; i < this.csrValues.length; i++) {
      this.csrValues[i] = 0;
    }
    this.lastRegisterWritten = -1;
    this.trace.length = 0;
    this.simulationState = SOC_SIM_HALTED_BY_STOP;
    this.errorMessage = '';
  }

  getProgramCounter(): number {
    return this.pc >>> 0;
  }

  setProgramCounter(value: number): void {
    this.pc = value >>> 0;
  }

  getRegister(index: number): number {
    if (index <= 0 || index > 31) {
      return 0;
    }
    return this.registers[index] >>> 0;
  }

  setRegister(index: number, value: number): void {
    this.writeRegister(index, value);
  }

  writeRegister(index: number, value: number): void {
    this.lastRegisterWritten = -1;
    if (index <= 0 || index > 31) {
      return;
    }
    this.registersValid[index] = true;
    this.registers[index] = value >>> 0;
    this.lastRegisterWritten = index;
  }

  isRegisterValid(index: number): boolean {
    if (index === 0) {
      return true;
    }
    if (index < 0 || index > 31) {
      return false;
    }
    return this.registersValid[index];
  }

  getLastRegisterWritten(): number {
    return this.lastRegisterWritten;
  }

  isRunning(): boolean {
    return this.simulationState === SOC_SIM_RUNNING;
  }

  isHalted(): boolean {
    return this.simulationState !== SOC_SIM_RUNNING;
  }

  getSimulationState(): number {
    return this.simulationState;
  }

  simButtonPressed(): void {
    if (this.simulationState === SOC_SIM_RUNNING) {
      this.simulationState = SOC_SIM_HALTED_BY_STOP;
    } else {
      this.simulationState = SOC_SIM_RUNNING;
    }
  }

  stopCpu(): void {
    this.simulationState = SOC_SIM_HALTED_BY_STOP;
  }

  getLastError(): string {
    return this.errorMessage;
  }

  getTrace(): SocCpuTrace[] {
    return this.trace.slice();
  }

  private csrIndex(address: number): number {
    for (let i: number = 0; i < this.csrAddresses.length; i++) {
      if (this.csrAddresses[i] === address) {
        return i;
      }
    }
    return -1;
  }

  readCsr(address: number): number {
    const index: number = this.csrIndex(address);
    if (index < 0) {
      return 0;
    }
    return this.csrValues[index] >>> 0;
  }

  writeCsr(address: number, value: number): void {
    const index: number = this.csrIndex(address);
    if (index < 0 || index < 4 || index === 17) {
      return;
    }
    this.csrValues[index] = value >>> 0;
  }

  private static readonly CSR_MSTATUS: number = 0x300;
  private static readonly CSR_MIE: number = 0x304;
  private static readonly CSR_MTVEC: number = 0x305;
  private static readonly CSR_MEPC: number = 0x341;
  private static readonly CSR_MCAUSE: number = 0x342;
  private static readonly CSR_MIP: number = 0x344;
  private static readonly MSTATUS_MIE: number = 1 << 3;
  private static readonly MSTATUS_MPIE: number = 1 << 7;
  private static readonly MIE_MEIE: number = 1 << 11;
  private static readonly MIP_MEIP: number = 1 << 11;

  private setMachineExternalInterruptPending(pending: boolean): void {
    const current: number = this.readCsr(Rv32imState.CSR_MIP);
    if (pending) {
      this.writeCsr(Rv32imState.CSR_MIP, current | Rv32imState.MIP_MEIP);
    } else {
      this.writeCsr(Rv32imState.CSR_MIP, current & (~Rv32imState.MIP_MEIP));
    }
  }

  private isMachineExternalInterruptEnabled(): boolean {
    const mstatus: number = this.readCsr(Rv32imState.CSR_MSTATUS);
    const mie: number = this.readCsr(Rv32imState.CSR_MIE);
    const mip: number = this.readCsr(Rv32imState.CSR_MIP);
    return (mstatus & Rv32imState.MSTATUS_MIE) !== 0 &&
      (mie & Rv32imState.MIE_MEIE) !== 0 &&
      (mip & Rv32imState.MIP_MEIP) !== 0;
  }

  private takeMachineExternalInterrupt(): void {
    this.writeCsr(Rv32imState.CSR_MEPC, this.pc);
    this.writeCsr(Rv32imState.CSR_MCAUSE, (0x80000000 | 11) >>> 0);
    let mstatus: number = this.readCsr(Rv32imState.CSR_MSTATUS);
    if ((mstatus & Rv32imState.MSTATUS_MIE) !== 0) {
      mstatus = mstatus | Rv32imState.MSTATUS_MPIE;
    } else {
      mstatus = mstatus & (~Rv32imState.MSTATUS_MPIE);
    }
    mstatus = mstatus & (~Rv32imState.MSTATUS_MIE);
    this.writeCsr(Rv32imState.CSR_MSTATUS, mstatus);
    this.pc = this.readCsr(Rv32imState.CSR_MTVEC) >>> 0;
  }

  private machineReturn(): void {
    let mstatus: number = this.readCsr(Rv32imState.CSR_MSTATUS);
    if ((mstatus & Rv32imState.MSTATUS_MPIE) !== 0) {
      mstatus = mstatus | Rv32imState.MSTATUS_MIE;
    } else {
      mstatus = mstatus & (~Rv32imState.MSTATUS_MIE);
    }
    mstatus = mstatus | Rv32imState.MSTATUS_MPIE;
    this.writeCsr(Rv32imState.CSR_MSTATUS, mstatus);
    this.pc = this.readCsr(Rv32imState.CSR_MEPC) >>> 0;
  }

  private addTrace(pc: number, instruction: number, error: boolean, text: string): void {
    while (this.trace.length >= this.maxTraceEntries) {
      this.trace.pop();
    }
    this.trace.unshift(new SocCpuTrace(pc, instruction, error, text));
  }

  private haltWithError(message: string): void {
    this.errorMessage = message;
    this.simulationState = SOC_SIM_HALTED_BY_ERROR;
  }

  private decodeLoadStore(instr: number, opcode: number): number {
    const funct3: number = (instr >>> 12) & 0x7;
    const rd: number = (instr >>> 7) & 0x1F;
    const rs1: number = (instr >>> 15) & 0x1F;
    let address: number = 0;
    let access: number = SOC_ACCESS_WORD;
    let write: boolean = false;
    let value: number = 0;
    if (opcode === 0x03) {
      let imm: number = (instr >>> 20) & 0xFFF;
      if ((imm & 0x800) !== 0) {
        imm = imm | 0xFFFFF000;
      }
      if (funct3 === 0) {
        access = SOC_ACCESS_BYTE;
      } else if (funct3 === 1) {
        access = SOC_ACCESS_HALF_WORD;
      } else if (funct3 === 2) {
        access = SOC_ACCESS_WORD;
      } else if (funct3 === 4) {
        access = SOC_ACCESS_BYTE;
      } else if (funct3 === 5) {
        access = SOC_ACCESS_HALF_WORD;
      } else {
        return 2;
      }
      address = (this.getRegister(rs1) + imm) >>> 0;
    } else if (opcode === 0x23) {
      let imm: number = ((instr >>> 25) & 0x7F) << 5;
      imm = imm | ((instr >>> 7) & 0x1F);
      if ((imm & 0x800) !== 0) {
        imm = imm | 0xFFFFF000;
      }
      const rs2: number = (instr >>> 20) & 0x1F;
      if (funct3 === 0) {
        access = SOC_ACCESS_BYTE;
      } else if (funct3 === 1) {
        access = SOC_ACCESS_HALF_WORD;
      } else if (funct3 === 2) {
        access = SOC_ACCESS_WORD;
      } else {
        return 2;
      }
      address = (this.getRegister(rs1) + imm) >>> 0;
      write = true;
      value = this.getRegister(rs2) >>> 0;
    } else {
      return 2;
    }
    const trans: SocBusTransaction = this.performTransaction(this.bus,
      write ? SOC_WRITE_TRANSACTION : SOC_READ_TRANSACTION, address, value, access, false);
    if (trans.hasError()) {
      this.errorMessage = (write ? 'Store' : 'Load') + ' transaction error: ' +
        trans.getErrorMessage();
      return 3;
    }
    if (write) {
      return 0;
    }
    let loaded: number = trans.getReadData() >>> 0;
    if (funct3 === 0) {
      loaded = ((loaded << 24) >> 24) >>> 0;
    } else if (funct3 === 1) {
      loaded = ((loaded << 16) >> 16) >>> 0;
    } else if (funct3 === 4) {
      loaded = loaded & 0xFF;
    } else if (funct3 === 5) {
      loaded = loaded & 0xFFFF;
    }
    this.writeRegister(rd, loaded);
    return 0;
  }

  private decodeOpImm(instr: number, opcode: number): number {
    const funct3: number = (instr >>> 12) & 0x7;
    const rd: number = (instr >>> 7) & 0x1F;
    const rs1: number = (instr >>> 15) & 0x1F;
    let imm: number = (instr >>> 20) & 0xFFF;
    const funct7: number = (instr >>> 25) & 0x7F;
    if (opcode === 0x13) {
      if (funct3 === 1) {
        if (funct7 !== 0) {
          return 2;
        }
        imm = (instr >>> 20) & 0x1F;
      } else if (funct3 === 5) {
        if (funct7 !== 0 && funct7 !== 0x20) {
          return 2;
        }
        imm = (instr >>> 20) & 0x1F;
      } else if (funct3 === 2) {
        if ((imm & 0x800) !== 0) {
          imm = imm | 0xFFFFF000;
        }
      } else if (funct3 === 3) {
        if ((imm & 0x800) !== 0) {
          imm = imm | 0xFFFFF000;
        }
      } else if (funct3 === 4 || funct3 === 6 || funct3 === 7) {
        if ((imm & 0x800) !== 0) {
          imm = imm | 0xFFFFF000;
        }
      } else if (funct3 === 0) {
        if ((imm & 0x800) !== 0) {
          imm = imm | 0xFFFFF000;
        }
      } else {
        return 2;
      }
      const a: number = this.getRegister(rs1);
      let result: number = 0;
      switch (funct3) {
        case 0:
          result = (a + imm) >>> 0;
          break;
        case 2:
          result = socSigned(a) < socSigned(imm >>> 0) ? 1 : 0;
          break;
        case 3:
          result = (a >>> 0) < (imm >>> 0) ? 1 : 0;
          break;
        case 4:
          result = (a ^ (imm >>> 0)) >>> 0;
          break;
        case 6:
          result = (a | (imm >>> 0)) >>> 0;
          break;
        case 7:
          result = (a & (imm >>> 0)) >>> 0;
          break;
        case 1:
          result = (a << (imm & 0x1F)) >>> 0;
          break;
        case 5:
          if ((funct7 & 0x20) !== 0) {
            result = (socSigned(a) >> (imm & 0x1F)) >>> 0;
          } else {
            result = (a >>> (imm & 0x1F)) >>> 0;
          }
          break;
        default:
          return 2;
      }
      this.writeRegister(rd, result);
      return 0;
    }
    if (opcode === 0x37) {
      this.writeRegister(rd, instr & 0xFFFFF000);
      return 0;
    }
    if (opcode === 0x17) {
      const immU: number = (instr & 0xFFFFF000) >>> 0;
      this.writeRegister(rd, (this.pc + immU) >>> 0);
      return 0;
    }
    return 2;
  }

  private decodeOp(instr: number): number {
    const funct3: number = (instr >>> 12) & 0x7;
    const funct7: number = (instr >>> 25) & 0x7F;
    const rd: number = (instr >>> 7) & 0x1F;
    const rs1: number = (instr >>> 15) & 0x1F;
    const rs2: number = (instr >>> 20) & 0x1F;
    const a: number = this.getRegister(rs1) >>> 0;
    const b: number = this.getRegister(rs2) >>> 0;
    let result: number = 0;
    if (funct7 === 1) {
      switch (funct3) {
        case 0:
          result = Math.imul(socSigned(a), socSigned(b)) >>> 0;
          break;
        case 1:
          result = socMulHighSignedSigned(a, b);
          break;
        case 2:
          result = socMulHighSignedUnsigned(a, b);
          break;
        case 3:
          result = socMulHighUnsigned(a, b);
          break;
        case 4: {
          const sa: number = socSigned(a);
          const sb: number = socSigned(b);
          if (sb === 0) {
            result = 0xFFFFFFFF;
          } else if (sa === -2147483648 && sb === -1) {
            result = sa >>> 0;
          } else {
            result = Math.trunc(sa / sb) >>> 0;
          }
          break;
        }
        case 5:
          if ((b >>> 0) === 0) {
            result = 0xFFFFFFFF;
          } else {
            result = Math.floor((a >>> 0) / (b >>> 0)) >>> 0;
          }
          break;
        case 6: {
          const sa: number = socSigned(a);
          const sb: number = socSigned(b);
          if (sb === 0) {
            result = a >>> 0;
          } else if (sa === -2147483648 && sb === -1) {
            result = 0;
          } else {
            result = (sa - Math.trunc(sa / sb) * sb) >>> 0;
          }
          break;
        }
        case 7:
          if ((b >>> 0) === 0) {
            result = a >>> 0;
          } else {
            result = ((a >>> 0) % (b >>> 0)) >>> 0;
          }
          break;
        default:
          return 2;
      }
      this.writeRegister(rd, result);
      return 0;
    }
    switch (funct3) {
      case 0:
        if (funct7 === 0) {
          result = (a + b) >>> 0;
        } else if (funct7 === 0x20) {
          result = (a - b) >>> 0;
        } else {
          return 2;
        }
        break;
      case 1:
        if (funct7 !== 0) {
          return 2;
        }
        result = (a << (b & 0x1F)) >>> 0;
        break;
      case 2:
        if (funct7 !== 0) {
          return 2;
        }
        result = socSigned(a) < socSigned(b) ? 1 : 0;
        break;
      case 3:
        if (funct7 !== 0) {
          return 2;
        }
        result = (a >>> 0) < (b >>> 0) ? 1 : 0;
        break;
      case 4:
        if (funct7 !== 0) {
          return 2;
        }
        result = (a ^ b) >>> 0;
        break;
      case 5:
        if (funct7 === 0) {
          result = (a >>> (b & 0x1F)) >>> 0;
        } else if (funct7 === 0x20) {
          result = (socSigned(a) >> (b & 0x1F)) >>> 0;
        } else {
          return 2;
        }
        break;
      case 6:
        if (funct7 !== 0) {
          return 2;
        }
        result = (a | b) >>> 0;
        break;
      case 7:
        if (funct7 !== 0) {
          return 2;
        }
        result = (a & b) >>> 0;
        break;
      default:
        return 2;
    }
    this.writeRegister(rd, result);
    return 0;
  }

  private decodeBranch(instr: number): number {
    const funct3: number = (instr >>> 12) & 0x7;
    const rs1: number = (instr >>> 15) & 0x1F;
    const rs2: number = (instr >>> 20) & 0x1F;
    let imm: number = ((instr >>> 31) & 1) << 12;
    imm = imm | (((instr >>> 7) & 1) << 11);
    imm = imm | (((instr >>> 25) & 0x3F) << 5);
    imm = imm | (((instr >>> 8) & 0xF) << 1);
    if ((imm & 0x1000) !== 0) {
      imm = imm | 0xFFFFE000;
    }
    const a: number = this.getRegister(rs1) >>> 0;
    const b: number = this.getRegister(rs2) >>> 0;
    let taken: boolean = false;
    switch (funct3) {
      case 0:
        taken = a === b;
        break;
      case 1:
        taken = a !== b;
        break;
      case 4:
        taken = socSigned(a) < socSigned(b);
        break;
      case 5:
        taken = socSigned(a) >= socSigned(b);
        break;
      case 6:
        taken = (a >>> 0) < (b >>> 0);
        break;
      case 7:
        taken = (a >>> 0) >= (b >>> 0);
        break;
      default:
        return 2;
    }
    if (taken) {
      this.pc = (this.pc + imm) >>> 0;
      return 1;
    }
    return 0;
  }

  private decodeSystem(instr: number): number {
    const funct3: number = (instr >>> 12) & 0x7;
    if (funct3 === 0) {
      const funct12: number = (instr >>> 20) & 0xFFF;
      if (funct12 === 0 || funct12 === 1) {
        return 0;
      }
      if (funct12 === 0x302) {
        this.machineReturn();
        return 1;
      }
      return 2;
    }
    if (funct3 !== 1 && funct3 !== 2 && funct3 !== 3 &&
      funct3 !== 5 && funct3 !== 6 && funct3 !== 7) {
      return 2;
    }
    const rd: number = (instr >>> 7) & 0x1F;
    const rs1: number = (instr >>> 15) & 0x1F;
    const csrAddress: number = (instr >>> 20) & 0xFFF;
    if (this.csrIndex(csrAddress) < 0) {
      this.errorMessage = 'CSR 0x' + csrAddress.toString(16) + ' is not implemented';
      return 3;
    }
    const oldValue: number = this.readCsr(csrAddress);
    const immediateForm: boolean = funct3 >= 5;
    const source: number = immediateForm ? rs1 : this.getRegister(rs1);
    const op: number = funct3 >= 5 ? funct3 - 4 : funct3;
    if (op === 1) {
      if (rd !== 0) {
        this.writeRegister(rd, oldValue);
      }
      this.writeCsr(csrAddress, source);
      return 0;
    }
    if (rd !== 0) {
      this.writeRegister(rd, oldValue);
    }
    if (op === 2) {
      this.writeCsr(csrAddress, (oldValue | source) >>> 0);
    } else if (op === 3) {
      this.writeCsr(csrAddress, (oldValue & (~source)) >>> 0);
    } else {
      return 2;
    }
    return 0;
  }

  private runDecoded(instr: number): number {
    const opcode: number = instr & 0x7F;
    if (opcode === 0x03 || opcode === 0x23) {
      return this.decodeLoadStore(instr, opcode);
    }
    if (opcode === 0x13 || opcode === 0x37 || opcode === 0x17) {
      return this.decodeOpImm(instr, opcode);
    }
    if (opcode === 0x33) {
      return this.decodeOp(instr);
    }
    if (opcode === 0x63) {
      return this.decodeBranch(instr);
    }
    if (opcode === 0x6F) {
      const rd: number = (instr >>> 7) & 0x1F;
      let imm: number = ((instr >>> 31) & 1) << 20;
      imm = imm | (((instr >>> 12) & 0xFF) << 12);
      imm = imm | (((instr >>> 20) & 1) << 11);
      imm = imm | (((instr >>> 21) & 0x3FF) << 1);
      if ((imm & 0x100000) !== 0) {
        imm = imm | 0xFFE00000;
      }
      this.writeRegister(rd, (this.pc + 4) >>> 0);
      this.pc = (this.pc + imm) >>> 0;
      return 1;
    }
    if (opcode === 0x67) {
      const funct3: number = (instr >>> 12) & 0x7;
      if (funct3 !== 0) {
        return 2;
      }
      const rd: number = (instr >>> 7) & 0x1F;
      const rs1: number = (instr >>> 15) & 0x1F;
      let imm: number = (instr >>> 20) & 0xFFF;
      if ((imm & 0x800) !== 0) {
        imm = imm | 0xFFFFF000;
      }
      const target: number = ((this.getRegister(rs1) + imm) & 0xFFFFFFFE) >>> 0;
      this.writeRegister(rd, (this.pc + 4) >>> 0);
      this.pc = target;
      return 1;
    }
    if (opcode === 0x0F) {
      const fenceFunct3: number = (instr >>> 12) & 0x7;
      return fenceFunct3 === 0 ? 0 : 2;
    }
    if (opcode === 0x73) {
      return this.decodeSystem(instr);
    }
    return 2;
  }

  executeOne(): boolean {
    if (this.simulationState !== SOC_SIM_RUNNING) {
      return false;
    }
    if (this.isMachineExternalInterruptEnabled()) {
      this.takeMachineExternalInterrupt();
    }
    const fetchPc: number = this.pc >>> 0;
    const trans: SocBusTransaction = this.performTransaction(this.bus, SOC_READ_TRANSACTION,
      fetchPc, 0, SOC_ACCESS_WORD, false);
    if (trans.hasError()) {
      this.haltWithError('Fetch transaction error at 0x' +
        fetchPc.toString(16) + ': ' + trans.getErrorMessage());
      return false;
    }
    const instruction: number = trans.getReadData() >>> 0;
    const result: number = this.runDecoded(instruction);
    if (result === 2) {
      this.addTrace(fetchPc, instruction, true, 'invalid instruction');
      this.haltWithError('Invalid instruction 0x' + instruction.toString(16) +
        ' at 0x' + fetchPc.toString(16));
      this.pc = (this.pc + 4) >>> 0;
      return false;
    }
    if (result === 3) {
      this.addTrace(fetchPc, instruction, true, this.errorMessage);
      this.haltWithError(this.errorMessage);
      return false;
    }
    this.addTrace(fetchPc, instruction, false, '');
    if (result !== 1) {
      this.pc = (this.pc + 4) >>> 0;
    }
    return true;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const reset: Value = this.resetInputIndex < inputs.length ?
      inputs[this.resetInputIndex] : Value.UNKNOWN;
    const clock: Value = this.clockInputIndex < inputs.length ?
      inputs[this.clockInputIndex] : Value.UNKNOWN;
    if (socBitTrue(reset)) {
      this.resetCpu();
      return new Array<Value>(0);
    }
    const levels: boolean[] = new Array<boolean>(this.nrOfIrqs);
    for (let i: number = 0; i < this.nrOfIrqs; i++) {
      const index: number = i < this.irqInputIndices.length ? this.irqInputIndices[i] : -1;
      const value: Value = index >= 0 && index < inputs.length ? inputs[index] : Value.UNKNOWN;
      levels[i] = socBitTrue(value);
    }
    this.plic.updateFromIrqPorts(levels);
    this.setMachineExternalInterruptPending(this.plic.isMachineExternalInterruptPending());
    if (socBitFalse(this.lastClock) && socBitTrue(clock)) {
      this.executeOne();
    }
    this.lastClock = clock;
    return new Array<Value>(0);
  }
}

/* -------------------------------------------------------------------------- */
/* Nios2 CPU                                                                  */
/* -------------------------------------------------------------------------- */

export class Nios2State extends SocState {
  private readonly resetVector: number;
  private readonly exceptionVector: number;
  private readonly breakVector: number;
  private readonly nrOfIrqs: number;
  private readonly clockInputIndex: number;
  private readonly resetInputIndex: number;
  private readonly resultInputIndex: number;
  private readonly doneInputIndex: number;
  private readonly irqInputIndices: number[];
  private readonly outputDataA: number;
  private readonly outputDataB: number;
  private readonly outputStart: number;
  private readonly outputN: number;
  private readonly outputA: number;
  private readonly outputReadRa: number;
  private readonly outputB: number;
  private readonly outputReadRb: number;
  private readonly outputC: number;
  private readonly outputWriteRc: number;
  private readonly registers: number[] = new Array<number>(32);
  private readonly registersValid: boolean[] = new Array<boolean>(32);
  private readonly trace: SocCpuTrace[] = [];
  private readonly maxTraceEntries: number = 256;
  private pc: number = 0;
  private status: number = 0;
  private estatus: number = 0;
  private bstatus: number = 0;
  private ienable: number = 0;
  private ipending: number = 0;
  private lastClock: Value = Value.UNKNOWN;
  private lastRegisterWritten: number = -1;
  private simulationState: number = SOC_SIM_HALTED_BY_STOP;
  private errorMessage: string = '';
  private custWaiting: boolean = false;
  private custWriteRc: boolean = false;
  private custRegC: number = 0;
  private lastResult: Value = Value.UNKNOWN;
  private lastDone: Value = Value.UNKNOWN;
  private outDataA: number = 0;
  private outDataB: number = 0;
  private outStart: boolean = false;
  private outN: number = 0;
  private outA: number = 0;
  private outReadRa: boolean = false;
  private outB: number = 0;
  private outReadRb: boolean = false;
  private outC: number = 0;
  private outWriteRc: boolean = false;

  constructor(id: string, resetVector: number, exceptionVector: number, breakVector: number,
    nrOfIrqs: number, clockInputIndex: number, resetInputIndex: number,
    resultInputIndex: number, doneInputIndex: number, irqInputIndices: number[],
    outputDataA: number, outputDataB: number, outputStart: number, outputN: number,
    outputA: number, outputReadRa: number, outputB: number, outputReadRb: number,
    outputC: number, outputWriteRc: number) {
    super('Nios2s simulator', id);
    this.resetVector = resetVector >>> 0;
    this.exceptionVector = exceptionVector >>> 0;
    this.breakVector = breakVector >>> 0;
    this.nrOfIrqs = nrOfIrqs;
    this.clockInputIndex = clockInputIndex;
    this.resetInputIndex = resetInputIndex;
    this.resultInputIndex = resultInputIndex;
    this.doneInputIndex = doneInputIndex;
    this.irqInputIndices = irqInputIndices.slice();
    this.outputDataA = outputDataA;
    this.outputDataB = outputDataB;
    this.outputStart = outputStart;
    this.outputN = outputN;
    this.outputA = outputA;
    this.outputReadRa = outputReadRa;
    this.outputB = outputB;
    this.outputReadRb = outputReadRb;
    this.outputC = outputC;
    this.outputWriteRc = outputWriteRc;
    for (let i: number = 0; i < 32; i++) {
      this.registers[i] = 0;
      this.registersValid[i] = false;
    }
    this.registersValid[0] = true;
    this.resetCpu();
  }

  resetCpu(): void {
    this.pc = this.resetVector >>> 0;
    for (let i: number = 0; i < 32; i++) {
      this.registersValid[i] = false;
    }
    this.registersValid[0] = true;
    this.lastRegisterWritten = -1;
    this.status = 1 << 23;
    this.estatus = 0;
    this.bstatus = 0;
    this.ienable = 0;
    this.ipending = 0;
    this.trace.length = 0;
    this.simulationState = SOC_SIM_HALTED_BY_STOP;
    this.errorMessage = '';
    this.custWaiting = false;
    this.outStart = false;
  }

  getProgramCounter(): number {
    return this.pc >>> 0;
  }

  setProgramCounter(value: number): void {
    this.pc = value >>> 0;
  }

  getRegister(index: number): number {
    if (index <= 0 || index > 31) {
      return 0;
    }
    return this.registers[index] >>> 0;
  }

  setRegister(index: number, value: number): void {
    this.writeRegister(index, value);
  }

  private writeRegister(index: number, value: number): void {
    this.lastRegisterWritten = -1;
    if (index <= 0 || index > 31) {
      return;
    }
    this.registersValid[index] = true;
    this.registers[index] = value >>> 0;
    this.lastRegisterWritten = index;
  }

  isRegisterValid(index: number): boolean {
    if (index === 0) {
      return true;
    }
    if (index < 0 || index > 31) {
      return false;
    }
    return this.registersValid[index];
  }

  getLastRegisterWritten(): number {
    return this.lastRegisterWritten;
  }

  isRunning(): boolean {
    return this.simulationState === SOC_SIM_RUNNING;
  }

  isHalted(): boolean {
    return this.simulationState !== SOC_SIM_RUNNING;
  }

  getSimulationState(): number {
    return this.simulationState;
  }

  simButtonPressed(): void {
    if (this.simulationState === SOC_SIM_RUNNING) {
      this.simulationState = SOC_SIM_HALTED_BY_STOP;
    } else {
      this.simulationState = SOC_SIM_RUNNING;
    }
  }

  stopCpu(): void {
    this.simulationState = SOC_SIM_HALTED_BY_STOP;
  }

  getLastError(): string {
    return this.errorMessage;
  }

  getTrace(): SocCpuTrace[] {
    return this.trace.slice();
  }

  getStatus(): number {
    return this.status >>> 0;
  }

  getEstatus(): number {
    return this.estatus >>> 0;
  }

  getBstatus(): number {
    return this.bstatus >>> 0;
  }

  getIenable(): number {
    return this.ienable >>> 0;
  }

  getIpending(): number {
    return this.ipending >>> 0;
  }

  setIpending(value: number): void {
    this.ipending = value >>> 0;
  }

  getControlRegister(index: number): number {
    switch (index) {
      case 0:
        return this.status >>> 0;
      case 1:
        return this.estatus >>> 0;
      case 2:
        return this.bstatus >>> 0;
      case 3:
        return this.ienable >>> 0;
      case 4:
        return this.ipending >>> 0;
      default:
        return 0;
    }
  }

  setControlRegister(index: number, value: number): void {
    switch (index) {
      case 0:
        this.status = ((value & 1) | (1 << 23)) >>> 0;
        break;
      case 1:
        this.estatus = value >>> 0;
        break;
      case 2:
        this.bstatus = value >>> 0;
        break;
      case 3:
        this.ienable = value >>> 0;
        break;
      default:
        throw new Error('Nios2: unsupported control register ' + index);
    }
  }

  private addTrace(pc: number, instruction: number, error: boolean, text: string): void {
    while (this.trace.length >= this.maxTraceEntries) {
      this.trace.pop();
    }
    this.trace.unshift(new SocCpuTrace(pc, instruction, error, text));
  }

  private haltWithError(message: string): void {
    this.errorMessage = message;
    this.simulationState = SOC_SIM_HALTED_BY_ERROR;
  }

  private takeInterrupt(): void {
    this.estatus = this.status >>> 0;
    this.status = (this.status & (~1)) >>> 0;
    this.pc = this.exceptionVector >>> 0;
  }

  private endOfInterrupt(): void {
    this.status = this.estatus >>> 0;
    this.pc = this.getRegister(29) >>> 0;
  }

  private breakReq(): void {
    this.bstatus = this.status >>> 0;
    this.status = (this.status & (~1)) >>> 0;
    this.writeRegister(30, (this.pc + 4) >>> 0);
    this.pc = this.breakVector >>> 0;
  }

  private breakRet(): void {
    this.status = this.bstatus >>> 0;
    this.pc = this.getRegister(30) >>> 0;
  }

  private decodeLoadStore(instr: number, opcode: number): number {
    const ra: number = (instr >>> 27) & 0x1F;
    const rb: number = (instr >>> 22) & 0x1F;
    const immediate: number = (instr >>> 6) & 0xFFFF;
    let access: number = SOC_ACCESS_WORD;
    let isStore: boolean = false;
    let signed: boolean = false;
    let signedByte: boolean = false;
    let signedHalf: boolean = false;
    let valid: boolean = true;
    switch (opcode) {
      case 0x17:
      case 0x37:
        access = SOC_ACCESS_WORD;
        break;
      case 0x0F:
      case 0x2F:
        access = SOC_ACCESS_HALF_WORD;
        signedHalf = true;
        break;
      case 0x0B:
      case 0x2B:
        access = SOC_ACCESS_HALF_WORD;
        break;
      case 0x07:
      case 0x27:
        access = SOC_ACCESS_BYTE;
        signedByte = true;
        break;
      case 0x03:
      case 0x23:
        access = SOC_ACCESS_BYTE;
        break;
      case 0x15:
      case 0x35:
        access = SOC_ACCESS_WORD;
        isStore = true;
        break;
      case 0x0D:
      case 0x2D:
        access = SOC_ACCESS_HALF_WORD;
        isStore = true;
        break;
      case 0x05:
      case 0x25:
        access = SOC_ACCESS_BYTE;
        isStore = true;
        break;
      default:
        valid = false;
        break;
    }
    if (!valid) {
      return 2;
    }
    const address: number = ((this.getRegister(ra) >>> 0) + immediate) >>> 0;
    let value: number = 0;
    if (isStore) {
      value = this.getRegister(rb) >>> 0;
      if (access === SOC_ACCESS_BYTE) {
        value = value & 0xFF;
      } else if (access === SOC_ACCESS_HALF_WORD) {
        value = value & 0xFFFF;
      }
    }
    const trans: SocBusTransaction = this.performTransaction(this.bus,
      isStore ? SOC_WRITE_TRANSACTION : SOC_READ_TRANSACTION, address, value, access, false);
    if (trans.hasError()) {
      this.errorMessage = (isStore ? 'Store' : 'Load') + ' transaction error: ' +
        trans.getErrorMessage();
      return 3;
    }
    if (!isStore) {
      let loaded: number = trans.getReadData() >>> 0;
      if (opcode === 0x07 || opcode === 0x27) {
        loaded = ((loaded << 24) >> 24) >>> 0;
      } else if (opcode === 0x03 || opcode === 0x23) {
        loaded = loaded & 0xFF;
      } else if (opcode === 0x0F || opcode === 0x2F) {
        loaded = ((loaded << 16) >> 16) >>> 0;
      } else if (opcode === 0x0B || opcode === 0x2B) {
        loaded = loaded & 0xFFFF;
      }
      this.writeRegister(rb, loaded);
    }
    return 0;
  }

  private decodeIArithmetic(instr: number, opcode: number): number {
    const ra: number = (instr >>> 27) & 0x1F;
    const rb: number = (instr >>> 22) & 0x1F;
    const immediate: number = (instr >>> 6) & 0xFFFF;
    const a: number = this.getRegister(ra) >>> 0;
    const immHigh: number = (immediate << 16) >>> 0;
    const immSigned: number = ((immediate << 16) >> 16) >>> 0;
    let result: number = 0;
    switch (opcode) {
      case 0x0C:
        result = (a & immediate) >>> 0;
        break;
      case 0x14:
        result = (a | immediate) >>> 0;
        break;
      case 0x1C:
        result = (a ^ immediate) >>> 0;
        break;
      case 0x2C:
        result = (a & immHigh) >>> 0;
        break;
      case 0x34:
        result = (a | immHigh) >>> 0;
        break;
      case 0x3C:
        result = (a ^ immHigh) >>> 0;
        break;
      case 0x04:
        result = (a + immSigned) >>> 0;
        break;
      case 0x24:
        result = Math.imul(socSigned(a), socSigned(immSigned)) >>> 0;
        break;
      case 0x20:
        result = a === (immSigned >>> 0) ? 1 : 0;
        break;
      case 0x18:
        result = a !== (immSigned >>> 0) ? 1 : 0;
        break;
      case 0x08:
        result = socSigned(a) >= socSigned(immSigned) ? 1 : 0;
        break;
      case 0x28:
        result = (a >>> 0) >= ((immediate & 0xFFFF) >>> 0) ? 1 : 0;
        break;
      case 0x10:
        result = socSigned(a) < socSigned(immSigned) ? 1 : 0;
        break;
      case 0x30:
        result = (a >>> 0) < ((immediate & 0xFFFF) >>> 0) ? 1 : 0;
        break;
      default:
        return 2;
    }
    this.writeRegister(rb, result);
    return 0;
  }

  private decodeRType(instr: number): number {
    const ra: number = (instr >>> 27) & 0x1F;
    const rb: number = (instr >>> 22) & 0x1F;
    const rc: number = (instr >>> 17) & 0x1F;
    const opx: number = (instr >>> 11) & 0x3F;
    const imm5: number = (instr >>> 6) & 0x1F;
    const a: number = this.getRegister(ra) >>> 0;
    const b: number = this.getRegister(rb) >>> 0;
    let result: number = 0;
    let handled: boolean = true;
    let resultWritten: boolean = false;
    switch (opx) {
      case 0x0E:
        result = (a & b) >>> 0;
        break;
      case 0x16:
        result = (a | b) >>> 0;
        break;
      case 0x1E:
        result = (a ^ b) >>> 0;
        break;
      case 0x06:
        result = (~(a | b)) >>> 0;
        break;
      case 0x31:
        result = (a + b) >>> 0;
        break;
      case 0x39:
        result = (a - b) >>> 0;
        break;
      case 0x27:
        result = Math.imul(socSigned(a), socSigned(b)) >>> 0;
        break;
      case 0x25: {
        const sa: number = socSigned(a);
        const sb: number = socSigned(b);
        if (sb === 0) {
          result = 0;
        } else if (sa === -2147483648 && sb === -1) {
          result = sa >>> 0;
        } else {
          result = Math.trunc(sa / sb) >>> 0;
        }
        break;
      }
      case 0x24:
        result = b === 0 ? 0 : Math.floor((a >>> 0) / (b >>> 0)) >>> 0;
        break;
      case 0x1F:
        result = socMulHighSignedSigned(a, b);
        break;
      case 0x07:
        result = socMulHighUnsigned(a, b);
        break;
      case 0x17:
        result = socMulHighSignedUnsigned(a, b);
        break;
      case 0x20:
        result = a === b ? 1 : 0;
        break;
      case 0x18:
        result = a !== b ? 1 : 0;
        break;
      case 0x08:
        result = socSigned(a) >= socSigned(b) ? 1 : 0;
        break;
      case 0x28:
        result = (a >>> 0) >= (b >>> 0) ? 1 : 0;
        break;
      case 0x10:
        result = socSigned(a) < socSigned(b) ? 1 : 0;
        break;
      case 0x30:
        result = (a >>> 0) < (b >>> 0) ? 1 : 0;
        break;
      case 0x03: {
        if (imm5 !== 0) {
          return 2;
        }
        const sh: number = b & 0x1F;
        result = ((a << sh) | (a >>> (32 - sh))) >>> 0;
        break;
      }
      case 0x0B: {
        if (imm5 !== 0) {
          return 2;
        }
        const sh: number = b & 0x1F;
        result = ((a >>> sh) | (a << (32 - sh))) >>> 0;
        break;
      }
      case 0x13: {
        if (imm5 !== 0) {
          return 2;
        }
        result = (a << (b & 0x1F)) >>> 0;
        break;
      }
      case 0x3B: {
        if (imm5 !== 0) {
          return 2;
        }
        result = (socSigned(a) >> (b & 0x1F)) >>> 0;
        break;
      }
      case 0x1B: {
        if (imm5 !== 0) {
          return 2;
        }
        result = (a >>> (b & 0x1F)) >>> 0;
        break;
      }
      case 0x02: {
        if (rb !== 0) {
          return 2;
        }
        const sh: number = imm5 & 0x1F;
        result = ((a << sh) | (a >>> (32 - sh))) >>> 0;
        break;
      }
      case 0x12: {
        if (rb !== 0) {
          return 2;
        }
        result = (a << (imm5 & 0x1F)) >>> 0;
        break;
      }
      case 0x3A: {
        if (rb !== 0) {
          return 2;
        }
        result = (socSigned(a) >> (imm5 & 0x1F)) >>> 0;
        break;
      }
      case 0x1A: {
        if (rb !== 0) {
          return 2;
        }
        result = (a >>> (imm5 & 0x1F)) >>> 0;
        break;
      }
      case 0x1D:
        if (rc !== 31 || rb !== 0) {
          return 2;
        }
        this.writeRegister(31, (this.pc + 4) >>> 0);
        this.pc = a >>> 0;
        return 1;
      case 0x05:
        if (ra !== 31 || rb !== 0 || rc !== 0) {
          return 2;
        }
        this.pc = this.getRegister(31) >>> 0;
        return 1;
      case 0x0D:
        if (rb !== 0 || rc !== 0) {
          return 2;
        }
        this.pc = a >>> 0;
        return 1;
      case 0x2D:
        if (ra !== 0 || rb !== 0 || rc !== 0x1D) {
          return 2;
        }
        this.writeRegister(29, (this.pc + 4) >>> 0);
        this.takeInterrupt();
        return 1;
      case 0x01:
        if (ra !== 0x1D || rb !== 0x1E || rc !== 0 || imm5 !== 0) {
          return 2;
        }
        this.endOfInterrupt();
        return 1;
      case 0x34:
        if (ra !== 0 || rb !== 0 || rc !== 0x1E) {
          return 2;
        }
        this.breakReq();
        return 1;
      case 0x09:
        if (ra !== 0x1E || rb !== 0 || rc !== 0x1E || imm5 !== 0) {
          return 2;
        }
        this.breakRet();
        return 1;
      case 0x26:
        if (ra !== 0 || rb !== 0) {
          return 2;
        }
        this.writeRegister(rc, this.getControlRegister(imm5));
        resultWritten = true;
        break;
      case 0x2E:
        if (rb !== 0 || rc !== 0) {
          return 2;
        }
        if (imm5 < 0 || imm5 > 3) {
          this.errorMessage = 'Nios2: unsupported WRCTL control register ' + imm5;
          return 3;
        }
        this.setControlRegister(imm5, this.getRegister(ra));
        return 0;
      case 0x04:
      case 0x29:
      case 0x0C:
      case 0x36:
        return 0;
      default:
        handled = false;
        break;
    }
    if (!handled) {
      return 2;
    }
    if (resultWritten) {
      return 0;
    }
    this.writeRegister(rc, result);
    return 0;
  }

  private decodeBranch(instr: number, opcode: number): number {
    const ra: number = (instr >>> 27) & 0x1F;
    const rb: number = (instr >>> 22) & 0x1F;
    const immediate: number = (instr >>> 6) & 0xFFFF;
    let signedImm: number = (immediate << 16) >> 16;
    const a: number = this.getRegister(ra) >>> 0;
    const b: number = this.getRegister(rb) >>> 0;
    let taken: boolean = false;
    switch (opcode) {
      case 0x06:
        if (ra !== 0 || rb !== 0) {
          return 2;
        }
        taken = true;
        break;
      case 0x0E:
        taken = socSigned(a) >= socSigned(b);
        break;
      case 0x2E:
        taken = (a >>> 0) >= (b >>> 0);
        break;
      case 0x16:
        taken = socSigned(a) < socSigned(b);
        break;
      case 0x36:
        taken = (a >>> 0) < (b >>> 0);
        break;
      case 0x26:
        taken = a === b;
        break;
      case 0x1E:
        taken = a !== b;
        break;
      default:
        return 2;
    }
    if (taken) {
      this.pc = (this.pc + 4 + signedImm) >>> 0;
      return 1;
    }
    return 0;
  }

  private decodeCustom(instr: number): number {
    const ra: number = (instr >>> 27) & 0x1F;
    const rb: number = (instr >>> 22) & 0x1F;
    const rc: number = (instr >>> 17) & 0x1F;
    const opx: number = (instr >>> 6) & 0x7FF;
    const n: number = opx & 0xFF;
    const writeRc: boolean = ((opx >>> 8) & 1) !== 0;
    const readRb: boolean = ((opx >>> 9) & 1) !== 0;
    const readRa: boolean = ((opx >>> 10) & 1) !== 0;
    this.outDataA = this.getRegister(ra) >>> 0;
    this.outDataB = this.getRegister(rb) >>> 0;
    this.outStart = true;
    this.outN = n & 0xFF;
    this.outA = ra & 0x1F;
    this.outReadRa = readRa;
    this.outB = rb & 0x1F;
    this.outReadRb = readRb;
    this.outC = rc & 0x1F;
    this.outWriteRc = writeRc;
    this.custWaiting = true;
    this.custWriteRc = writeRc;
    this.custRegC = rc & 0x1F;
    return 0;
  }

  private runDecoded(instr: number): number {
    const opcode: number = instr & 0x3F;
    if (opcode === 0x3A) {
      return this.decodeRType(instr);
    }
    if (opcode === 0x32) {
      return this.decodeCustom(instr);
    }
    switch (opcode) {
      case 0x17:
      case 0x37:
      case 0x0F:
      case 0x2F:
      case 0x0B:
      case 0x2B:
      case 0x07:
      case 0x27:
      case 0x03:
      case 0x23:
      case 0x15:
      case 0x35:
      case 0x0D:
      case 0x2D:
      case 0x05:
      case 0x25:
        return this.decodeLoadStore(instr, opcode);
      case 0x0C:
      case 0x14:
      case 0x1C:
      case 0x2C:
      case 0x34:
      case 0x3C:
      case 0x04:
      case 0x24:
      case 0x20:
      case 0x18:
      case 0x08:
      case 0x28:
      case 0x10:
      case 0x30:
        return this.decodeIArithmetic(instr, opcode);
      case 0x06:
      case 0x0E:
      case 0x2E:
      case 0x16:
      case 0x36:
      case 0x26:
      case 0x1E:
        return this.decodeBranch(instr, opcode);
      case 0x00:
      case 0x01: {
        const ra: number = (instr >>> 27) & 0x1F;
        const rb: number = (instr >>> 22) & 0x1F;
        const imm26: number = (instr >>> 6) & 0x3FFFFFF;
        const target: number = ((imm26 << 2) >>> 0);
        if (opcode === 0x00) {
          if (ra !== 0 || rb !== 0) {
            return 2;
          }
          this.writeRegister(31, (this.pc + 4) >>> 0);
          this.pc = target;
          return 1;
        }
        if (ra !== 0 || rb !== 0) {
          return 2;
        }
        this.pc = target;
        return 1;
      }
      case 0x3B:
      case 0x1B:
      case 0x33:
      case 0x13: {
        const noopRb: number = (instr >>> 22) & 0x1F;
        return noopRb === 0 ? 0 : 2;
      }
      default:
        return 2;
    }
  }

  executeOne(): boolean {
    if (this.simulationState !== SOC_SIM_RUNNING) {
      return false;
    }
    if (this.custWaiting) {
      this.outStart = false;
      if (socBitTrue(this.lastDone)) {
        this.custWaiting = false;
        if (!this.custWriteRc) {
          const result: number = this.lastResult.isFullyDefined() ?
            (socValueToNumber(this.lastResult) >>> 0) : 0;
          this.writeRegister(this.custRegC, result);
        }
      } else if (socBitFalse(this.lastDone)) {
        return true;
      } else {
        this.custWaiting = false;
        this.haltWithError('Nios2: done pin error during custom instruction');
        return true;
      }
    }
    if ((this.status & 1) !== 0) {
      const masked: number = (this.ienable & this.ipending) >>> 0;
      if (masked !== 0) {
        this.writeRegister(29, this.pc);
        this.takeInterrupt();
      }
    }
    const fetchPc: number = this.pc >>> 0;
    const trans: SocBusTransaction = this.performTransaction(this.bus, SOC_READ_TRANSACTION,
      fetchPc, 0, SOC_ACCESS_WORD, false);
    if (trans.hasError()) {
      this.haltWithError('Fetch transaction error at 0x' +
        fetchPc.toString(16) + ': ' + trans.getErrorMessage());
      return false;
    }
    const instruction: number = trans.getReadData() >>> 0;
    this.lastRegisterWritten = -1;
    const result: number = this.runDecoded(instruction);
    if (result === 2) {
      this.addTrace(fetchPc, instruction, true, 'invalid instruction');
      this.haltWithError('Invalid instruction 0x' + instruction.toString(16) +
        ' at 0x' + fetchPc.toString(16));
      this.pc = (this.pc + 4) >>> 0;
      return false;
    }
    if (result === 3) {
      this.addTrace(fetchPc, instruction, true, this.errorMessage);
      this.haltWithError(this.errorMessage);
      return false;
    }
    this.addTrace(fetchPc, instruction, false, '');
    if (result !== 1) {
      this.pc = (this.pc + 4) >>> 0;
    }
    return true;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const reset: Value = this.resetInputIndex < inputs.length ?
      inputs[this.resetInputIndex] : Value.UNKNOWN;
    const clock: Value = this.clockInputIndex < inputs.length ?
      inputs[this.clockInputIndex] : Value.UNKNOWN;
    if (this.resetInputIndex >= 0) {
      this.lastResult = this.resultInputIndex < inputs.length ?
        inputs[this.resultInputIndex] : Value.UNKNOWN;
      this.lastDone = this.doneInputIndex < inputs.length ?
        inputs[this.doneInputIndex] : Value.UNKNOWN;
    }
    if (socBitTrue(reset)) {
      this.resetCpu();
    } else {
      if (socBitFalse(this.lastClock) && socBitTrue(clock)) {
        this.executeOne();
      }
      this.lastClock = clock;
    }
    let irqs: number = 0;
    for (let i: number = 0; i < this.nrOfIrqs; i++) {
      const index: number = i < this.irqInputIndices.length ? this.irqInputIndices[i] : -1;
      const value: Value = index >= 0 && index < inputs.length ? inputs[index] : Value.UNKNOWN;
      if (socBitTrue(value)) {
        irqs = (irqs | (1 << i)) >>> 0;
      }
    }
    this.setIpending(irqs);
    const outputs: Value[] = new Array<Value>(10);
    outputs[this.outputDataA] = socNumberToValue(32, this.outDataA);
    outputs[this.outputDataB] = socNumberToValue(32, this.outDataB);
    outputs[this.outputStart] = this.outStart ? Value.TRUE : Value.FALSE;
    outputs[this.outputN] = socNumberToValue(8, this.outN);
    outputs[this.outputA] = socNumberToValue(5, this.outA);
    outputs[this.outputReadRa] = this.outReadRa ? Value.TRUE : Value.FALSE;
    outputs[this.outputB] = socNumberToValue(5, this.outB);
    outputs[this.outputReadRb] = this.outReadRb ? Value.TRUE : Value.FALSE;
    outputs[this.outputC] = socNumberToValue(5, this.outC);
    outputs[this.outputWriteRc] = this.outWriteRc ? Value.TRUE : Value.FALSE;
    return outputs;
  }
}



/* -------------------------------------------------------------------------- */
/* Parallel input/output expander (SocPio)                                    */
/* -------------------------------------------------------------------------- */

export class PioState extends SocState {
  private readonly startAddress: number;
  private readonly width: number;
  private readonly direction: string;
  private readonly outputResetValue: number;
  private readonly outputSetClear: boolean;
  private readonly syncCapture: boolean;
  private readonly captureType: string;
  private readonly captureBitClear: boolean;
  private readonly genIrq: boolean;
  private readonly irqType: string;
  private readonly resetInputIndex: number;
  private readonly irqOutputIndex: number;
  private readonly inputPinIndices: number[];
  private readonly outputPinIndices: number[];
  private readonly bidir: boolean;
  private outputRegister: number = 0;
  private captureRegister: number = 0;
  private directionRegister: number = 0;
  private interruptMask: number = 0;
  private oldInputs: number = 0;
  private oldInputsValid: boolean = false;
  private lastInputsLevels: number = 0;
  private irqAsserted: boolean = false;

  constructor(id: string, startAddress: number, width: number, direction: string,
    outputResetValue: number, outputSetClear: boolean, syncCapture: boolean,
    captureType: string, captureBitClear: boolean, genIrq: boolean, irqType: string,
    resetInputIndex: number, irqOutputIndex: number, inputPinIndices: number[],
    outputPinIndices: number[]) {
    super('Parallel input/output expander', id);
    this.startAddress = startAddress >>> 0;
    this.width = width;
    this.direction = direction;
    this.outputResetValue = outputResetValue >>> 0;
    this.outputSetClear = outputSetClear;
    this.syncCapture = syncCapture;
    this.captureType = captureType;
    this.captureBitClear = captureBitClear;
    this.genIrq = genIrq;
    this.irqType = irqType;
    this.resetInputIndex = resetInputIndex;
    this.irqOutputIndex = irqOutputIndex;
    this.inputPinIndices = inputPinIndices.slice();
    this.outputPinIndices = outputPinIndices.slice();
    this.bidir = direction === 'bidir';
    this.outputRegister = this.outputResetValue;
  }

  isBusSlave(): boolean {
    return true;
  }

  getStartAddress(): number {
    return this.startAddress;
  }

  getMemorySize(): number {
    return 24;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.startAddress >>> 0;
    return addr >= start && addr < start + 24;
  }

  private inputGeneratesIrq(): boolean {
    return this.genIrq && this.direction !== 'output';
  }

  private effectiveIrqSource(inputs: number): number {
    if (this.irqType === 'edge') {
      return this.captureRegister >>> 0;
    }
    return inputs >>> 0;
  }

  resetPio(): void {
    this.outputRegister = this.outputResetValue >>> 0;
    this.captureRegister = 0;
    this.directionRegister = 0;
    this.oldInputs = 0;
    this.oldInputsValid = false;
    this.interruptMask = 0;
    this.irqAsserted = false;
  }

  private updateCaptureRegister(newInputs: number): void {
    if (this.oldInputsValid && newInputs === this.oldInputs) {
      return;
    }
    if (this.oldInputsValid && this.syncCapture) {
      for (let i: number = 0; i < this.width; i++) {
        const oldBit: number = (this.oldInputs >>> i) & 1;
        const newBit: number = (newInputs >>> i) & 1;
        let capture: boolean = false;
        if (this.captureType === 'any') {
          capture = oldBit !== newBit;
        } else if (this.captureType === 'rising') {
          capture = oldBit === 0 && newBit === 1;
        } else {
          capture = oldBit === 1 && newBit === 0;
        }
        if (capture) {
          this.captureRegister = (this.captureRegister | (1 << i)) >>> 0;
        }
      }
    }
    this.oldInputsValid = true;
    this.oldInputs = newInputs >>> 0;
  }

  private updateIrqFromInputs(inputs: number): void {
    if (this.inputGeneratesIrq()) {
      const irqSource: number = this.effectiveIrqSource(inputs);
      const irqs: number = (irqSource & (this.interruptMask >>> 0)) >>> 0;
      this.irqAsserted = irqs !== 0;
    } else {
      this.irqAsserted = false;
    }
  }

  private handleOperations(inputsArray: Value[], captureOnly: boolean): number {
    const resetValue: Value = this.resetInputIndex >= 0 &&
      this.resetInputIndex < inputsArray.length ?
      inputsArray[this.resetInputIndex] : Value.UNKNOWN;
    if (socBitTrue(resetValue)) {
      this.resetPio();
    }
    let inputs: number = 0;
    for (let i: number = 0; i < this.width; i++) {
      const index: number = i < this.inputPinIndices.length ? this.inputPinIndices[i] : -1;
      const value: Value = index >= 0 && index < inputsArray.length ?
        inputsArray[index] : Value.UNKNOWN;
      if (socBitTrue(value)) {
        inputs = (inputs | (1 << i)) >>> 0;
      }
    }
    this.lastInputsLevels = inputs >>> 0;
    this.updateIrqFromInputs(inputs);
    if (captureOnly) {
      return inputs >>> 0;
    }
    this.updateCaptureRegister(inputs);
    return inputs >>> 0;
  }

  private driveOutputs(outputs: Value[]): void {
    if (this.irqOutputIndex >= 0) {
      outputs[this.irqOutputIndex] = this.irqAsserted ? Value.TRUE : Value.FALSE;
    }
    if (this.direction === 'input') {
      return;
    }
    for (let i: number = 0; i < this.outputPinIndices.length && i < this.width; i++) {
      const index: number = this.outputPinIndices[i];
      if (index < 0 || index >= outputs.length) {
        continue;
      }
      const bit: boolean = ((this.outputRegister >>> i) & 1) !== 0;
      let isOutput: boolean = true;
      if (this.bidir) {
        isOutput = ((this.directionRegister >>> i) & 1) !== 0;
      }
      if (isOutput) {
        outputs[index] = bit ? Value.TRUE : Value.FALSE;
      } else {
        outputs[index] = Value.UNKNOWN;
      }
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const outputCount: number = (this.irqOutputIndex >= 0 ? 1 : 0) +
      this.outputPinIndices.length;
    const outputs: Value[] = new Array<Value>(outputCount);
    for (let i: number = 0; i < outputCount; i++) {
      outputs[i] = Value.UNKNOWN;
    }
    this.handleOperations(inputs, false);
    this.driveOutputs(outputs);
    return outputs;
  }

  getOutputRegister(): number {
    return this.outputRegister >>> 0;
  }

  getDirectionRegister(): number {
    return this.directionRegister >>> 0;
  }

  getCaptureRegister(): number {
    return this.captureRegister >>> 0;
  }

  getInterruptMask(): number {
    return this.interruptMask >>> 0;
  }

  isIrqAsserted(): boolean {
    return this.irqAsserted;
  }

  private handleDataWrite(trans: SocBusTransaction): void {
    if (this.direction === 'input') {
      trans.setError(SOC_ERROR_READ_ONLY);
      return;
    }
    this.outputRegister = trans.getWriteData() >>> 0;
  }

  private handleDataRead(trans: SocBusTransaction): void {
    if (this.direction === 'output') {
      trans.setError(SOC_ERROR_WRITE_ONLY);
      return;
    }
    // Mirrors upstream handleOperations(state, true): sample current input
    // levels without updating the edge-capture register.
    const inputs: number = this.lastInputsLevels >>> 0;
    this.updateIrqFromInputs(inputs);
    trans.setReadData(inputs);
  }

  private handleDirectionRegister(trans: SocBusTransaction): void {
    if (this.direction !== 'bidir') {
      trans.setError(SOC_ERROR_REGISTER_NOT_EXIST);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.directionRegister >>> 0);
    }
    if (trans.isWriteTransaction()) {
      this.directionRegister = trans.getWriteData() >>> 0;
    }
  }

  private handleIrqMaskRegister(trans: SocBusTransaction): void {
    if (!this.inputGeneratesIrq()) {
      trans.setError(SOC_ERROR_REGISTER_NOT_EXIST);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.interruptMask >>> 0);
    } else if (trans.isWriteTransaction()) {
      this.interruptMask = trans.getWriteData() >>> 0;
    }
  }

  private handleCaptureRegister(trans: SocBusTransaction): void {
    if (!this.syncCapture) {
      trans.setError(SOC_ERROR_REGISTER_NOT_EXIST);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.captureRegister >>> 0);
    }
    if (trans.isWriteTransaction()) {
      if (this.captureBitClear) {
        this.captureRegister = (this.captureRegister & (~(trans.getWriteData() >>> 0))) >>> 0;
      } else {
        this.captureRegister = 0;
      }
    }
  }

  private handleOutputBitOperation(trans: SocBusTransaction, clear: boolean): void {
    if (!this.outputSetClear) {
      trans.setError(SOC_ERROR_REGISTER_NOT_EXIST);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setError(SOC_ERROR_WRITE_ONLY);
      return;
    }
    const mask: number = trans.getWriteData() >>> 0;
    if (clear) {
      this.outputRegister = (this.outputRegister & (~mask)) >>> 0;
    } else {
      this.outputRegister = (this.outputRegister | mask) >>> 0;
    }
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    trans.setTransactionResponder(this.getName());
    if (trans.getAccessType() !== SOC_ACCESS_WORD) {
      trans.setError(SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED);
      return;
    }
    const index: number = (trans.getAddress() >>> 0) - (this.startAddress >>> 0);
    switch (index) {
      case 0x0:
        if (trans.isWriteTransaction()) {
          this.handleDataWrite(trans);
        }
        if (trans.isReadTransaction()) {
          this.handleDataRead(trans);
        }
        break;
      case 0x4:
        this.handleDirectionRegister(trans);
        break;
      case 0x8:
        this.handleIrqMaskRegister(trans);
        break;
      case 0xC:
        this.handleCaptureRegister(trans);
        break;
      case 0x10:
        this.handleOutputBitOperation(trans, false);
        break;
      case 0x14:
        this.handleOutputBitOperation(trans, true);
        break;
      default:
        trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
        break;
    }
  }
}

/* -------------------------------------------------------------------------- */
/* VGA screen                                                                 */
/* -------------------------------------------------------------------------- */

const SOC_VGA_MODES: string[] = ['160x120', '320x240', '640x480', '800x600', '1024x768'];
const SOC_VGA_WIDTHS: number[] = [160, 320, 640, 800, 1024];
const SOC_VGA_HEIGHTS: number[] = [120, 240, 480, 600, 768];

export class SocVgaState extends SocState {
  private readonly startAddress: number;
  private readonly bufferAddress: number;
  private readonly displayMode: number;
  private readonly softMasks: boolean[] = new Array<boolean>(5);
  private currentMode: number;
  private modeSetBySoftware: boolean = false;
  private width: number = 160;
  private height: number = 120;
  private pixels: number[] = new Array<number>(0);
  private reload: boolean = true;
  private adapter: SocVgaPlatformAdapter | null = null;

  constructor(id: string, startAddress: number, bufferAddress: number, displayMode: number,
    soft160: boolean, soft320: boolean, soft640: boolean, soft800: boolean,
    soft1024: boolean) {
    super('VGA screen', id);
    this.startAddress = startAddress >>> 0;
    this.bufferAddress = bufferAddress >>> 0;
    this.displayMode = displayMode;
    this.currentMode = displayMode;
    this.softMasks[0] = soft160;
    this.softMasks[1] = soft320;
    this.softMasks[2] = soft640;
    this.softMasks[3] = soft800;
    this.softMasks[4] = soft1024;
    this.applyModeSize(displayMode);
    this.reload = true;
  }

  isBusSlave(): boolean {
    return true;
  }

  isBusSniffer(): boolean {
    return true;
  }

  getStartAddress(): number {
    return this.startAddress;
  }

  getMemorySize(): number {
    return 4;
  }

  private applyModeSize(mode: number): void {
    const index: number = mode >= 0 && mode < 5 ? mode : 0;
    this.width = SOC_VGA_WIDTHS[index];
    this.height = SOC_VGA_HEIGHTS[index];
    this.pixels = new Array<number>(this.width * this.height);
    for (let i: number = 0; i < this.pixels.length; i++) {
      this.pixels[i] = 0;
    }
  }

  private sizeChanged(initialSize: boolean): boolean {
    if (initialSize && this.modeSetBySoftware) {
      return false;
    }
    this.reload = true;
    this.applyModeSize(this.currentMode);
    if (this.adapter !== null) {
      this.adapter.onFrame(this.width, this.height, this.pixels.slice());
    }
    return true;
  }

  private setSoftMode(mode: number): boolean {
    this.modeSetBySoftware = true;
    if (mode !== this.currentMode) {
      this.currentMode = mode;
      return this.sizeChanged(false);
    }
    return false;
  }

  private softCapabilityMask(): number {
    let mask: number = 0;
    for (let i: number = 0; i < 5; i++) {
      if (this.softMasks[i]) {
        mask = (mask | (1 << i)) >>> 0;
      }
    }
    return mask;
  }

  private sniffWrite(address: number, data: number): void {
    const dataSize: number = this.width * this.height;
    const start: number = this.bufferAddress >>> 0;
    const end: number = start + dataSize * 4;
    const addr: number = address >>> 0;
    if (addr < start || addr >= end) {
      return;
    }
    const index: number = Math.floor((addr - start) / 4);
    if (index < 0 || index >= dataSize) {
      return;
    }
    this.pixels[index] = data & 0xFFFFFF;
  }

  sniffTransaction(trans: SocBusTransaction): void {
    if (!trans.isWriteTransaction()) {
      return;
    }
    this.sniffWrite(trans.getAddress(), trans.getWriteData());
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    trans.setTransactionResponder(this.getName());
    if (trans.getAccessType() !== SOC_ACCESS_WORD) {
      trans.setError(SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.softCapabilityMask());
    }
    if (trans.isWriteTransaction()) {
      const data: number = trans.getWriteData() >>> 0;
      let mode: number = this.displayMode;
      for (let i: number = 0; i < 5; i++) {
        const modeMask: number = 1 << i;
        if (data === modeMask && this.softMasks[i]) {
          mode = i;
        }
      }
      this.setSoftMode(mode);
    }
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.startAddress >>> 0;
    return addr >= start && addr < start + 4;
  }

  private loadImage(): void {
    if (!this.reload) {
      return;
    }
    const dataSize: number = this.width * this.height;
    for (let index: number = 0; index < dataSize; index++) {
      const address: number = (this.bufferAddress + index * 4) >>> 0;
      const trans: SocBusTransaction = this.performTransaction(this.bus, SOC_READ_TRANSACTION,
        address, 0, SOC_ACCESS_WORD, true);
      const data: number = trans.hasError() ? 0 : (trans.getReadData() & 0xFFFFFF);
      this.pixels[index] = data;
    }
    this.reload = false;
  }

  refreshFrame(): void {
    this.loadImage();
    if (this.adapter !== null) {
      this.adapter.onFrame(this.width, this.height, this.pixels.slice());
    }
  }

  clearFrame(): void {
    this.reload = true;
    for (let i: number = 0; i < this.pixels.length; i++) {
      this.pixels[i] = 0;
    }
  }

  attachVgaAdapter(adapter: SocVgaPlatformAdapter | null): void {
    this.adapter = adapter;
  }

  isPlatformAdapterAttached(): boolean {
    return this.adapter !== null;
  }

  getPlatformStatus(): string {
    return this.adapter !== null ? 'platform-adapter-attached' : 'local-framebuffer';
  }

  getPixel(x: number, y: number): number {
    if (x < 0 || y < 0 || x >= this.width || y >= this.height) {
      return 0;
    }
    const index: number = y * this.width + x;
    return this.pixels[index] & 0xFFFFFF;
  }

  getPixelARGB(x: number, y: number): number {
    return (0xFF000000 | this.getPixel(x, y)) >>> 0;
  }

  getFrameWidth(): number {
    return this.width;
  }

  getFrameHeight(): number {
    return this.height;
  }

  getCurrentModeName(): string {
    return SOC_VGA_MODES[this.currentMode];
  }

  getBufferAddress(): number {
    return this.bufferAddress;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return new Array<Value>(0);
  }
}

/* -------------------------------------------------------------------------- */
/* DMA engine                                                                 */
/* -------------------------------------------------------------------------- */

export class SocDmaState extends SocState {
  private readonly startAddress: number;
  private readonly burstSize: number;
  private controlBus: SocBusState | null = null;
  private sourceBus: SocBusState | null = null;
  private destBus: SocBusState | null = null;
  private readonly resetInputIndex: number;
  private readonly clockInputIndex: number;
  private readonly irqOutputIndex: number;
  private srcAddr: number = 0;
  private dstAddr: number = 0;
  private length: number = 0;
  private control: number = 0;
  private busy: boolean = false;
  private done: boolean = false;
  private bytesDone: number = 0;
  private irqAsserted: boolean = false;
  private lastClock: Value = Value.UNKNOWN;

  constructor(id: string, startAddress: number, burstSize: number,
    resetInputIndex: number, clockInputIndex: number, irqOutputIndex: number) {
    super('DMA engine', id);
    this.startAddress = ((startAddress >>> 0) & 0xFFFFFFFC) >>> 0;
    this.burstSize = burstSize;
    this.resetInputIndex = resetInputIndex;
    this.clockInputIndex = clockInputIndex;
    this.irqOutputIndex = irqOutputIndex;
  }

  isBusSlave(): boolean {
    return true;
  }

  connectBus(bus: SocBusState | null): void {
    if (this.controlBus !== null && this.controlBus !== bus) {
      this.controlBus.detach(this);
    }
    this.controlBus = bus;
    if (bus !== null) {
      bus.attach(this);
    }
  }

  connectSourceBus(bus: SocBusState | null): void {
    this.sourceBus = bus;
  }

  connectDestBus(bus: SocBusState | null): void {
    this.destBus = bus;
  }

  attachedBus(): SocBusState | null {
    return this.controlBus;
  }

  getStartAddress(): number {
    return this.startAddress;
  }

  getMemorySize(): number {
    return 0x18;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.startAddress >>> 0;
    return addr >= start && addr < start + 0x18;
  }

  resetDma(): void {
    this.srcAddr = 0;
    this.dstAddr = 0;
    this.length = 0;
    this.control = 0;
    this.busy = false;
    this.done = false;
    this.bytesDone = 0;
    this.irqAsserted = false;
  }

  private effectiveSourceBus(): SocBusState | null {
    return this.sourceBus !== null ? this.sourceBus : this.controlBus;
  }

  private effectiveDestBus(): SocBusState | null {
    return this.destBus !== null ? this.destBus : this.controlBus;
  }

  private executeBurst(): void {
    if (!this.busy) {
      return;
    }
    if (this.controlBus === null && this.sourceBus === null && this.destBus === null) {
      return;
    }
    const remaining: number = this.length - this.bytesDone;
    const wordsToTransfer: number = Math.min(this.burstSize, Math.floor(remaining / 4));
    let wordsTransferred: number = 0;
    for (let i: number = 0; i < wordsToTransfer; i++) {
      const offset: number = this.bytesDone + i * 4;
      const srcAddress: number = (this.control & (1 << 3)) !== 0 ?
        (this.srcAddr >>> 0) : ((this.srcAddr + offset) >>> 0);
      const dstAddress: number = (this.control & (1 << 2)) !== 0 ?
        (this.dstAddr >>> 0) : ((this.dstAddr + offset) >>> 0);
      const readTrans: SocBusTransaction = this.performTransaction(
        this.effectiveSourceBus(), SOC_READ_TRANSACTION, srcAddress, 0, SOC_ACCESS_WORD, true);
      if (readTrans.hasError()) {
        break;
      }
      const writeTrans: SocBusTransaction = this.performTransaction(
        this.effectiveDestBus(), SOC_WRITE_TRANSACTION, dstAddress,
        readTrans.getReadData(), SOC_ACCESS_WORD, false);
      if (writeTrans.hasError()) {
        break;
      }
      wordsTransferred += 1;
    }
    this.bytesDone = (this.bytesDone + wordsTransferred * 4) >>> 0;
    if (this.bytesDone >= this.length) {
      this.busy = false;
      this.done = true;
      if ((this.control & (1 << 1)) !== 0) {
        this.irqAsserted = true;
      }
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const clock: Value = this.clockInputIndex < inputs.length ?
      inputs[this.clockInputIndex] : Value.UNKNOWN;
    const reset: Value = this.resetInputIndex < inputs.length ?
      inputs[this.resetInputIndex] : Value.UNKNOWN;
    if (socBitTrue(reset)) {
      this.resetDma();
      this.lastClock = clock;
    } else {
      if (socBitFalse(this.lastClock) && socBitTrue(clock)) {
        this.executeBurst();
      }
      this.lastClock = clock;
    }
    const outputs: Value[] = new Array<Value>(1);
    outputs[this.irqOutputIndex] = this.irqAsserted ? Value.TRUE : Value.FALSE;
    return outputs;
  }

  getSrcAddress(): number {
    return this.srcAddr >>> 0;
  }

  getDstAddress(): number {
    return this.dstAddr >>> 0;
  }

  getLength(): number {
    return this.length >>> 0;
  }

  getDmaControl(): number {
    return this.control >>> 0;
  }

  getDmaStatus(): number {
    let status: number = 0;
    if (this.busy) {
      status = (status | 1) >>> 0;
    }
    if (this.done) {
      status = (status | 2) >>> 0;
    }
    return status >>> 0;
  }

  isDmaBusy(): boolean {
    return this.busy;
  }

  isDmaDone(): boolean {
    return this.done;
  }

  getBytesDone(): number {
    return this.bytesDone >>> 0;
  }

  isIrqAsserted(): boolean {
    return this.irqAsserted;
  }

  private readRegisterInternal(offset: number): number {
    switch (offset) {
      case 0x00:
        return this.srcAddr >>> 0;
      case 0x04:
        return this.dstAddr >>> 0;
      case 0x08:
        return this.length >>> 0;
      case 0x0C:
        return this.control >>> 0;
      case 0x10:
        return this.getDmaStatus();
      case 0x14:
        return this.bytesDone >>> 0;
      default:
        return 0;
    }
  }

  private writeRegisterInternal(offset: number, value: number): number {
    const data: number = value >>> 0;
    switch (offset) {
      case 0x00:
        if (!this.busy) {
          this.srcAddr = (data & 0xFFFFFFFC) >>> 0;
        }
        return SOC_ERROR_NONE;
      case 0x04:
        if (!this.busy) {
          this.dstAddr = (data & 0xFFFFFFFC) >>> 0;
        }
        return SOC_ERROR_NONE;
      case 0x08:
        if (!this.busy) {
          this.length = (data & 0xFFFFFFFC) >>> 0;
        }
        return SOC_ERROR_NONE;
      case 0x0C:
        this.control = (data & 0x0E) >>> 0;
        if ((data & 1) !== 0 && !this.busy && this.length > 0) {
          this.busy = true;
          this.done = false;
          this.bytesDone = 0;
          this.irqAsserted = false;
        }
        return SOC_ERROR_NONE;
      case 0x10:
        if ((data & 2) !== 0) {
          this.done = false;
          this.irqAsserted = false;
        }
        return SOC_ERROR_NONE;
      case 0x14:
        return SOC_ERROR_READ_ONLY;
      default:
        return SOC_ERROR_MISALIGNED_ADDRESS;
    }
  }

  dmaReadRegister(offset: number): number {
    if (offset < 0 || offset >= 0x18 || (offset & 3) !== 0) {
      return 0;
    }
    return this.readRegisterInternal(offset);
  }

  dmaWriteRegister(offset: number, value: number): void {
    if (offset < 0 || offset >= 0x18 || (offset & 3) !== 0) {
      throw new Error('DMA engine: invalid register offset 0x' + offset.toString(16));
    }
    this.writeRegisterInternal(offset, value);
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    trans.setTransactionResponder(this.getName());
    if (trans.getAccessType() !== SOC_ACCESS_WORD) {
      trans.setError(SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED);
      return;
    }
    const offset: number = (trans.getAddress() >>> 0) - (this.startAddress >>> 0);
    if ((offset & 3) !== 0 || offset >= 0x18) {
      trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
      return;
    }
    if (trans.isReadTransaction()) {
      trans.setReadData(this.readRegisterInternal(offset));
    }
    if (trans.isWriteTransaction()) {
      const errorCode: number = this.writeRegisterInternal(offset, trans.getWriteData());
      if (errorCode !== SOC_ERROR_NONE) {
        trans.setError(errorCode);
      }
    }
  }
}

/* -------------------------------------------------------------------------- */
/* JTAG UART                                                                  */
/* -------------------------------------------------------------------------- */

export class SocJtagUartState extends SocState {
  private readonly startAddress: number;
  private readonly writeFifoSize: number;
  private readonly writeIrqThreshold: number;
  private readonly readFifoSize: number;
  private readonly readIrqThreshold: number;
  private readonly clockInputIndex: number;
  private readonly resetInputIndex: number;
  private readonly irqOutputIndex: number;
  private readonly readEnableOutputIndex: number;
  private readonly clearKeyboardOutputIndex: number;
  private readonly availableInputIndex: number;
  private readonly dataInInputIndex: number;
  private readonly dataOutOutputIndex: number;
  private readonly writeOutputIndex: number;
  private readonly clearTtyOutputIndex: number;
  private readonly writeFifo: number[] = [];
  private readonly readFifo: number[] = [];
  private readIrqEnable: boolean = false;
  private writeIrqEnable: boolean = false;
  private acBit: boolean = false;
  private lastReset: Value = Value.UNKNOWN;
  private lastClock: Value = Value.UNKNOWN;
  private doReset: boolean = false;
  private endReset: boolean = false;
  private outIrq: boolean = false;
  private outReadEnable: boolean = false;
  private outClearKeyboard: boolean = false;
  private outDataOut: number = 0;
  private outWrite: boolean = false;
  private outClearTty: boolean = false;
  private adapter: SocJtagUartPlatformAdapter | null = null;

  constructor(id: string, startAddress: number, writeFifoSize: number,
    writeIrqThreshold: number, readFifoSize: number, readIrqThreshold: number,
    clockInputIndex: number, resetInputIndex: number, irqOutputIndex: number,
    readEnableOutputIndex: number, clearKeyboardOutputIndex: number,
    availableInputIndex: number, dataInInputIndex: number,
    dataOutOutputIndex: number, writeOutputIndex: number, clearTtyOutputIndex: number) {
    super('JTAG UART', id);
    this.startAddress = startAddress >>> 0;
    this.writeFifoSize = writeFifoSize;
    this.writeIrqThreshold = writeIrqThreshold;
    this.readFifoSize = readFifoSize;
    this.readIrqThreshold = readIrqThreshold;
    this.clockInputIndex = clockInputIndex;
    this.resetInputIndex = resetInputIndex;
    this.irqOutputIndex = irqOutputIndex;
    this.readEnableOutputIndex = readEnableOutputIndex;
    this.clearKeyboardOutputIndex = clearKeyboardOutputIndex;
    this.availableInputIndex = availableInputIndex;
    this.dataInInputIndex = dataInInputIndex;
    this.dataOutOutputIndex = dataOutOutputIndex;
    this.writeOutputIndex = writeOutputIndex;
    this.clearTtyOutputIndex = clearTtyOutputIndex;
  }

  isBusSlave(): boolean {
    return true;
  }

  getStartAddress(): number {
    return this.startAddress;
  }

  getMemorySize(): number {
    return 8;
  }

  canHandleTransaction(trans: SocBusTransaction): boolean {
    const addr: number = trans.getAddress() >>> 0;
    const start: number = this.startAddress >>> 0;
    return addr >= start && addr < start + 8;
  }

  attachJtagAdapter(adapter: SocJtagUartPlatformAdapter | null): void {
    this.adapter = adapter;
  }

  isPlatformAdapterAttached(): boolean {
    return this.adapter !== null;
  }

  getPlatformStatus(): string {
    return this.adapter !== null ? 'platform-adapter-attached' : 'local-fifo-pins';
  }

  private resetFifoState(): void {
    this.writeFifo.length = 0;
    this.readFifo.length = 0;
    this.readIrqEnable = false;
    this.writeIrqEnable = false;
    this.acBit = false;
  }

  private readIrqPending(): boolean {
    if (!this.readIrqEnable) {
      return false;
    }
    const emptySpaces: number = this.readFifoSize - this.readFifo.length;
    return emptySpaces <= this.readIrqThreshold;
  }

  private writeIrqPending(): boolean {
    if (!this.writeIrqEnable) {
      return false;
    }
    return this.writeFifo.length <= this.writeIrqThreshold;
  }

  isJtagIrqPending(): boolean {
    return this.readIrqPending() || this.writeIrqPending();
  }

  getWriteFifoLength(): number {
    return this.writeFifo.length;
  }

  getReadFifoLength(): number {
    return this.readFifo.length;
  }

  getWriteFifoBytes(): number[] {
    return this.writeFifo.slice();
  }

  getReadFifoBytes(): number[] {
    return this.readFifo.slice();
  }

  writeDataRegister(value: number): void {
    const data: number = value & 0xFF;
    if (this.writeFifo.length >= this.writeFifoSize) {
      return;
    }
    this.writeFifo.push(data);
  }

  readDataRegister(): number {
    if (this.readFifo.length === 0) {
      return 0;
    }
    let result: number = (this.readFifo.shift() as number) & 0xFF;
    result = (result | (1 << 15)) >>> 0;
    result = (result | ((this.readFifo.length & 0xFFFF) << 16)) >>> 0;
    return result >>> 0;
  }

  writeControlRegister(value: number): void {
    const data: number = value >>> 0;
    this.readIrqEnable = (data & 1) !== 0;
    this.writeIrqEnable = (data & 2) !== 0;
    if ((data & (1 << 10)) !== 0) {
      this.acBit = false;
    }
  }

  readControlRegister(): number {
    let result: number = 0;
    if (this.readIrqEnable) {
      result = (result | 1) >>> 0;
    }
    if (this.writeIrqEnable) {
      result = (result | 2) >>> 0;
    }
    if (this.readIrqPending()) {
      result = (result | (1 << 8)) >>> 0;
    }
    if (this.writeIrqPending()) {
      result = (result | (1 << 9)) >>> 0;
    }
    if (this.acBit) {
      result = (result | (1 << 10)) >>> 0;
    }
    const available: number = this.writeFifoSize - this.writeFifo.length;
    result = (result | ((available & 0xFFFF) << 16)) >>> 0;
    return result >>> 0;
  }

  handleTransaction(trans: SocBusTransaction): void {
    if (!this.canHandleTransaction(trans)) {
      return;
    }
    trans.setTransactionResponder(this.getName());
    if (trans.getAccessType() !== SOC_ACCESS_WORD) {
      trans.setError(SOC_ERROR_ACCESS_TYPE_NOT_SUPPORTED);
      return;
    }
    const index: number = (trans.getAddress() >>> 0) - (this.startAddress >>> 0);
    if (index === 0) {
      if (trans.isReadTransaction()) {
        trans.setReadData(this.readDataRegister());
      }
      if (trans.isWriteTransaction()) {
        this.writeDataRegister(trans.getWriteData());
      }
      return;
    }
    if (index === 4) {
      if (trans.isReadTransaction()) {
        trans.setReadData(this.readControlRegister());
      }
      if (trans.isWriteTransaction()) {
        this.writeControlRegister(trans.getWriteData());
      }
      return;
    }
    trans.setError(SOC_ERROR_MISALIGNED_ADDRESS);
  }

  private driveResetOutputs(): void {
    this.outReadEnable = false;
    this.outClearKeyboard = true;
    this.outDataOut = 0;
    this.outWrite = false;
    this.outClearTty = true;
    this.outIrq = false;
  }

  private driveEndResetOutputs(): void {
    this.outReadEnable = false;
    this.outClearKeyboard = false;
    this.outDataOut = 0;
    this.outWrite = false;
    this.outClearTty = false;
    this.outIrq = false;
  }

  private handleClockRising(available: boolean, dataIn: number): void {
    this.outIrq = this.isJtagIrqPending();
    if (this.writeFifo.length === 0) {
      this.outWrite = false;
    } else {
      const value: number = this.writeFifo.shift() as number;
      this.acBit = true;
      this.outWrite = true;
      this.outDataOut = value & 0x7F;
      if (this.adapter !== null) {
        this.adapter.writeByte(value & 0xFF);
      }
    }
    if (available && !this.outReadEnable) {
      this.acBit = true;
      const pushed: number = dataIn < 0 ? -1 : (dataIn & 0x7F);
      if (this.readFifo.length < this.readFifoSize) {
        this.readFifo.push(pushed);
      }
      this.outReadEnable = true;
    } else {
      this.outReadEnable = false;
    }
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const curReset: Value = this.resetInputIndex < inputs.length ?
      inputs[this.resetInputIndex] : Value.UNKNOWN;
    const curClock: Value = this.clockInputIndex < inputs.length ?
      inputs[this.clockInputIndex] : Value.UNKNOWN;
    this.doReset = socBitFalse(this.lastReset) && socBitTrue(curReset);
    this.endReset = socBitUnknown(this.lastReset) ||
      (socBitTrue(this.lastReset) && socBitFalse(curReset));
    this.lastReset = curReset;
    if (this.doReset) {
      this.driveResetOutputs();
      this.resetFifoState();
      if (this.adapter !== null) {
        this.adapter.clear();
      }
    }
    if (this.endReset) {
      this.driveEndResetOutputs();
    }
    if (!socBitTrue(curReset)) {
      const rising: boolean = socBitFalse(this.lastClock) && socBitTrue(curClock);
      this.lastClock = curClock;
      if (rising) {
        const availableValue: Value = this.availableInputIndex < inputs.length ?
          inputs[this.availableInputIndex] : Value.UNKNOWN;
        const dataInValue: Value = this.dataInInputIndex < inputs.length ?
          inputs[this.dataInInputIndex] : Value.UNKNOWN;
        this.handleClockRising(socBitTrue(availableValue), socValueToNumber(dataInValue));
        if (this.adapter !== null) {
          const hostByte: number = this.adapter.readByte();
          if (hostByte >= 0 && this.readFifo.length < this.readFifoSize) {
            this.readFifo.push(hostByte & 0xFF);
            this.acBit = true;
          }
        }
      }
    }
    const outputs: Value[] = new Array<Value>(6);
    outputs[this.irqOutputIndex] = this.outIrq ? Value.TRUE : Value.FALSE;
    outputs[this.readEnableOutputIndex] = this.outReadEnable ? Value.TRUE : Value.FALSE;
    outputs[this.clearKeyboardOutputIndex] = this.outClearKeyboard ? Value.TRUE : Value.FALSE;
    outputs[this.dataOutOutputIndex] = socNumberToValue(7, this.outDataOut);
    outputs[this.writeOutputIndex] = this.outWrite ? Value.TRUE : Value.FALSE;
    outputs[this.clearTtyOutputIndex] = this.outClearTty ? Value.TRUE : Value.FALSE;
    return outputs;
  }
}

/* -------------------------------------------------------------------------- */
/* Component builders                                                         */
/* -------------------------------------------------------------------------- */

const SOC_RV32_IRQS: string[] = ['irqWidth', 'NR_OF_IRQS', 'nrOfIrqs', 'irqwidth'];
const SOC_RESET_VECTOR: string[] = ['resetVector', 'ResetVector', 'resetvector'];

function defaultBusId(id: string): string {
  return 'socbus_' + id;
}

function makeRv32im(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'Risc V IM simulator';
  const resetVector: number = socReadInt(attributes, SOC_RESET_VECTOR, 0, component) >>> 0;
  const nrOfIrqs: number = socReadWidth(attributes, SOC_RV32_IRQS, 0, 0, 32, component);
  const plicBase: number = socReadInt(attributes,
    ['plicBaseAddress', 'RV32IM_PLIC_BASE_ADDRESS', 'plicbaseaddress'],
    0x0C000000, component) >>> 0;
  const builder: SocPortBuilder = new SocPortBuilder();
  const resetIndex: number = builder.addInput('reset', 1, 0, 610);
  const clockIndex: number = builder.addInput('clock', 1, 0, 630);
  const irqIndices: number[] = new Array<number>(nrOfIrqs);
  for (let i: number = 0; i < nrOfIrqs; i++) {
    irqIndices[i] = builder.addInput('IRQ' + i, 1, 0, 10 + i * 10);
  }
  const state: Rv32imState = new Rv32imState(id, resetVector, nrOfIrqs, plicBase,
    resetIndex, clockIndex, irqIndices);
  return finishSocComponent(component, id, builder, state, attributes);
}

function makeNios2(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'Nios2s simulator';
  const resetVector: number = socReadInt(attributes, SOC_RESET_VECTOR, 0, component) >>> 0;
  const exceptionVector: number = socReadInt(attributes,
    ['exceptionVector', 'EXCEPTION_VECTOR', 'exceptionvector'], 0x14, component) >>> 0;
  const breakVector: number = socReadInt(attributes,
    ['breakVector', 'BREAK_VECTOR', 'breakvector'], 0x30, component) >>> 0;
  const nrOfIrqs: number = socReadWidth(attributes, SOC_RV32_IRQS, 0, 0, 32, component);
  const builder: SocPortBuilder = new SocPortBuilder();
  const clockIndex: number = builder.addInput('clock', 1, 0, 640);
  const resetIndex: number = builder.addInput('reset', 1, 0, 620);
  const outDataA: number = builder.addOutput('dataa', 32, 30, 0, 5);
  const outDataB: number = builder.addOutput('datab', 32, 80, 0, 5);
  const outStart: number = builder.addOutput('start', 1, 130, 0, 5);
  const outN: number = builder.addOutput('n', 8, 180, 0, 5);
  const outA: number = builder.addOutput('a', 5, 230, 0, 5);
  const outReadRa: number = builder.addOutput('readra', 1, 280, 0, 5);
  const outB: number = builder.addOutput('b', 5, 330, 0, 5);
  const outReadRb: number = builder.addOutput('readrb', 1, 380, 0, 5);
  const outC: number = builder.addOutput('c', 5, 430, 0, 5);
  const outWriteRc: number = builder.addOutput('writerc', 1, 480, 0, 5);
  const resultIndex: number = builder.addInput('result', 32, 610, 0);
  const doneIndex: number = builder.addInput('done', 1, 560, 0);
  const irqIndices: number[] = new Array<number>(nrOfIrqs);
  for (let i: number = 0; i < nrOfIrqs; i++) {
    irqIndices[i] = builder.addInput('IRQ' + i, 1, 0, 40 + i * 10);
  }
  const state: Nios2State = new Nios2State(id, resetVector, exceptionVector, breakVector,
    nrOfIrqs, clockIndex, resetIndex, resultIndex, doneIndex, irqIndices,
    outDataA, outDataB, outStart, outN, outA, outReadRa, outB, outReadRb, outC, outWriteRc);
  return finishSocComponent(component, id, builder, state, attributes);
}

function makeSocBus(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'SoC bus simulator';
  const traceSize: number = socReadInt(attributes, ['TraceSize', 'traceSize', 'NrOfTraces'],
    5, component);
  const traceVisible: boolean = socReadBool(attributes,
    ['TraceVisible', 'traceVisible'], true, component);
  const busIdRaw: string | undefined = socAttrAliases(attributes,
    ['SocBusIdentifier', 'busId', 'SocBusId']);
  const busId: string = busIdRaw === undefined || busIdRaw.trim().length === 0 ?
    defaultBusId(id) : busIdRaw.trim();
  const builder: SocPortBuilder = new SocPortBuilder();
  const resetIndex: number = builder.addInput('reset', 1, 0, 10);
  const state: SocBusState = new SocBusState(id, busId, traceSize, traceVisible, resetIndex);
  return finishSocComponent(component, id, builder, state, attributes);
}

function makeSocMemory(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'Memory simulator';
  const startAddress: number = socReadInt(attributes,
    ['StartAddress', 'startAddress', 'START_ADDRESS'], 0, component) >>> 0;
  const memSize: number = socReadWidth(attributes, ['MemSize', 'memSize', 'MEM_SIZE'],
    10, 10, 26, component);
  const sizeInBytes: number = Math.pow(2, memSize);
  const builder: SocPortBuilder = new SocPortBuilder();
  const state: SocMemoryState = new SocMemoryState(id, startAddress, sizeInBytes);
  return finishSocComponent(component, id, builder, state, attributes);
}

function parsePioDirection(raw: string | undefined, component: string): string {
  if (raw === undefined) {
    return 'input';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'bidir' || value === 'bidirectional') {
    return 'bidir';
  }
  if (value === 'inputonly' || value === 'input' || value === 'in') {
    return 'input';
  }
  if (value === 'outputonly' || value === 'output' || value === 'out') {
    return 'output';
  }
  if (value === 'inout' || value === 'inputoutput') {
    return 'inout';
  }
  throw new Error(component + ': invalid direction "' + raw + '"');
}

function parsePioCaptureType(raw: string | undefined, component: string): string {
  if (raw === undefined) {
    return 'rising';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'rising' || value === 'falling' || value === 'any') {
    return value;
  }
  throw new Error(component + ': invalid capture type "' + raw + '"');
}

function parsePioIrqType(raw: string | undefined, component: string): string {
  if (raw === undefined) {
    return 'level';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'level' || value === 'edge') {
    return value;
  }
  throw new Error(component + ': invalid IRQ type "' + raw + '"');
}

function makeSocPio(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'Parallel input/output expander';
  const startAddress: number = socReadInt(attributes,
    ['StartAddress', 'startAddress', 'START_ADDRESS'], 0, component) >>> 0;
  const width: number = socReadWidth(attributes, ['width', 'Width', 'WIDTH'],
    1, 1, 32, component);
  const direction: string = parsePioDirection(socAttrString(attributes, 'direction'), component);
  const outputResetValue: number = socReadInt(attributes,
    ['outputresetvalue', 'outputResetValue', 'PIO_OUT_RESET'], 0, component) >>> 0;
  const outputSetClear: boolean = socReadBool(attributes,
    ['outputbitsetclear', 'outputBitSetClear', 'PIO_OUT_BIT'], false, component);
  const syncCapture: boolean = socReadBool(attributes,
    ['inputssynccapt', 'inputsSyncCapture', 'PIO_SYNC_CAPT'], false, component);
  const captureType: string = parsePioCaptureType(
    socAttrString(attributes, 'capturetype'), component);
  const captureBitClear: boolean = socReadBool(attributes,
    ['inputscaptbit', 'inputsCaptureBit', 'PIO_CAPT_BIT'], false, component);
  const genIrqRaw: boolean = socReadBool(attributes,
    ['genirq', 'genIrq', 'PIO_GEN_IRQ'], false, component);
  const genIrq: boolean = direction !== 'output' && genIrqRaw;
  const irqType: string = parsePioIrqType(socAttrString(attributes, 'irqtype'), component);

  const builder: SocPortBuilder = new SocPortBuilder();
  const resetIndex: number = builder.addInput('reset', 1, 0, 110);
  let irqOutputIndex: number = -1;
  if (genIrq) {
    irqOutputIndex = builder.addOutput('IRQ', 1, 20, 0, 10);
  }
  const inputPinIndices: number[] = [];
  const outputPinIndices: number[] = [];
  if (direction === 'input' || direction === 'inout') {
    for (let b: number = 0; b < width; b++) {
      inputPinIndices.push(builder.addInput('in' + b, 1, 370 - b * 10, 120));
    }
  }
  if (direction === 'bidir') {
    for (let b: number = 0; b < width; b++) {
      const indices: SocInoutIndices = builder.addInout('io' + b, 1, 370 - b * 10, 0, 10);
      inputPinIndices.push(indices.inputIndex);
      outputPinIndices.push(indices.outputIndex);
    }
  } else if (direction === 'inout' || direction === 'output') {
    for (let b: number = 0; b < width; b++) {
      outputPinIndices.push(builder.addOutput('out' + b, 1, 370 - b * 10, 0, 10));
    }
  }
  const state: PioState = new PioState(id, startAddress, width, direction,
    outputResetValue, outputSetClear, syncCapture, captureType, captureBitClear,
    genIrq, irqType, resetIndex, irqOutputIndex, inputPinIndices, outputPinIndices);
  return finishSocComponent(component, id, builder, state, attributes);
}

function parseVgaModeIndex(raw: string | undefined, component: string): number {
  if (raw === undefined) {
    return 0;
  }
  const value: string = raw.trim().toLowerCase();
  for (let i: number = 0; i < SOC_VGA_MODES.length; i++) {
    if (value === SOC_VGA_MODES[i]) {
      return i;
    }
  }
  throw new Error(component + ': invalid display mode "' + raw + '"');
}

function makeSocVga(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'VGA screen';
  const startAddress: number = socReadInt(attributes,
    ['StartAddress', 'startAddress', 'START_ADDRESS'], 0, component) >>> 0;
  const bufferAddress: number = socReadInt(attributes,
    ['BufferAddress', 'bufferAddress', 'BUFFER_ADDRESS'], 0, component) >>> 0;
  const displayMode: number = parseVgaModeIndex(
    socAttrString(attributes, 'DisplayMode'), component);
  const soft160: boolean = socReadBool(attributes,
    ['soft160x120', 'SOFT_160_120', 'soft160'], true, component);
  const soft320: boolean = socReadBool(attributes,
    ['soft320x240', 'SOFT_320_240', 'soft320'], true, component);
  const soft640: boolean = socReadBool(attributes,
    ['soft640x480', 'SOFT_640_480', 'soft640'], true, component);
  const soft800: boolean = socReadBool(attributes,
    ['soft800x600', 'SOFT_800_600', 'soft800'], false, component);
  const soft1024: boolean = socReadBool(attributes,
    ['soft1024x768', 'SOFT_1024_768', 'soft1024'], false, component);
  const builder: SocPortBuilder = new SocPortBuilder();
  const state: SocVgaState = new SocVgaState(id, startAddress, bufferAddress, displayMode,
    soft160, soft320, soft640, soft800, soft1024);
  return finishSocComponent(component, id, builder, state, attributes);
}

function parseDmaBurstSize(raw: string | undefined, component: string): number {
  if (raw === undefined) {
    return 16;
  }
  const value: number = socParseInteger(raw, component, 'BurstSize');
  const options: number[] = [1, 2, 4, 8, 16, 32, 64, 128, 256];
  for (let i: number = 0; i < options.length; i++) {
    if (options[i] >= value) {
      return options[i];
    }
  }
  return 256;
}

function makeSocDma(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'DMA engine';
  const startAddress: number = socReadInt(attributes,
    ['StartAddress', 'startAddress', 'START_ADDRESS'], 0, component) >>> 0;
  const burstSize: number = parseDmaBurstSize(
    socAttrAliases(attributes, ['BurstSize', 'burstSize', 'BURST_SIZE']), component);
  const builder: SocPortBuilder = new SocPortBuilder();
  const resetIndex: number = builder.addInput('reset', 1, 0, 100);
  const clockIndex: number = builder.addInput('clock', 1, 0, 110);
  const irqIndex: number = builder.addOutput('IRQ', 1, 320, 100, 1);
  const state: SocDmaState = new SocDmaState(id, startAddress, burstSize,
    resetIndex, clockIndex, irqIndex);
  return finishSocComponent(component, id, builder, state, attributes);
}

function parseJtagFifoSize(raw: string | undefined, defaultValue: number,
  component: string, name: string): number {
  if (raw === undefined) {
    return defaultValue;
  }
  const text: string = raw.trim().toLowerCase();
  let value: number = 0;
  if (text === '1kb') {
    value = 1024;
  } else if (text === '2kb') {
    value = 2048;
  } else if (text === '4kb') {
    value = 4096;
  } else if (text === '8kb') {
    value = 8192;
  } else if (text === '16kb') {
    value = 16384;
  } else if (text === '32kb') {
    value = 32768;
  } else {
    value = socParseInteger(raw, component, name);
  }
  const options: number[] = [8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768];
  for (let i: number = 0; i < options.length; i++) {
    if (options[i] === value) {
      return value;
    }
  }
  throw new Error(component + ': ' + name + ' must be one of 8..32768 powers of two');
}

function makeSocJtagUart(id: string, attributes: Record<string, string>): SocComponentDefinition {
  const component: string = 'JTAG UART';
  const startAddress: number = socReadInt(attributes,
    ['StartAddress', 'startAddress', 'START_ADDRESS'], 0, component) >>> 0;
  const writeFifoSize: number = parseJtagFifoSize(
    socAttrAliases(attributes, ['WriteFifoSize', 'writeFifoSize']), 64, component,
    'WriteFifoSize');
  const writeIrqThreshold: number = socReadInt(attributes,
    ['WriteThreshold', 'writeThreshold', 'WRITE_IRQ_THRESHOLD'], 8, component);
  const readFifoSize: number = parseJtagFifoSize(
    socAttrAliases(attributes, ['ReadFifoSize', 'readFifoSize']), 64, component,
    'ReadFifoSize');
  const readIrqThreshold: number = socReadInt(attributes,
    ['ReadThreshold', 'readThreshold', 'READ_IRQ_THRESHOLD'], 8, component);

  const builder: SocPortBuilder = new SocPortBuilder();
  const clockIndex: number = builder.addInput('clock', 1, 0, 50);
  const resetIndex: number = builder.addInput('reset', 1, 0, 30);
  const irqIndex: number = builder.addOutput('IRQ', 1, 300, 50, 5);
  const readEnableIndex: number = builder.addOutput('read_enable', 1, 10, 0, 5);
  const clearKeyboardIndex: number = builder.addOutput('clear_keyboard', 1, 20, 0, 5);
  const availableIndex: number = builder.addInput('available', 1, 130, 0);
  const dataInIndex: number = builder.addInput('data_in', 7, 140, 0);
  const dataOutIndex: number = builder.addOutput('data_out', 7, 160, 0, 5);
  const writeIndex: number = builder.addOutput('write', 1, 180, 0, 5);
  const clearTtyIndex: number = builder.addOutput('clear_tty', 1, 190, 0, 5);
  const state: SocJtagUartState = new SocJtagUartState(id, startAddress,
    writeFifoSize, writeIrqThreshold, readFifoSize, readIrqThreshold,
    clockIndex, resetIndex, irqIndex, readEnableIndex, clearKeyboardIndex,
    availableIndex, dataInIndex, dataOutIndex, writeIndex, clearTtyIndex);
  return finishSocComponent(component, id, builder, state, attributes);
}

function normalizeSocName(name: string): string {
  return name.trim().toLowerCase().replace(/\s+/g, ' ');
}

export function createSocComponent(componentName: string, id: string,
  attributes: Record<string, string> = {}): SocComponentDefinition {
  if (typeof componentName !== 'string') {
    throw new Error('SoC component name must be a string');
  }
  if (typeof id !== 'string' || id.length === 0) {
    throw new Error('SoC component id must be a non-empty string');
  }
  const attrs: Record<string, string> = attributes === null || attributes === undefined ?
    {} : attributes;
  const name: string = normalizeSocName(componentName);
  switch (name) {
    case 'risc v im simulator':
    case 'risc-v im simulator':
    case 'rv32im risc v':
    case 'rv32im':
    case 'rv32imriscv':
      return makeRv32im(id, attrs);
    case 'nios2s simulator':
    case 'nios2':
    case 'nios2s':
    case 'nios ii':
      return makeNios2(id, attrs);
    case 'soc bus simulator':
    case 'soc bus':
    case 'socbus':
      return makeSocBus(id, attrs);
    case 'memory simulator':
    case 'soc memory':
    case 'socmem':
    case 'socmemory':
      return makeSocMemory(id, attrs);
    case 'parallel input/output expander':
    case 'parallel input output expander':
    case 'soc pio':
    case 'socpio':
    case 'pio':
      return makeSocPio(id, attrs);
    case 'vga screen':
    case 'soc vga':
    case 'socvga':
    case 'vga':
      return makeSocVga(id, attrs);
    case 'dma engine':
    case 'soc dma':
    case 'socdma':
    case 'dma':
      return makeSocDma(id, attrs);
    case 'jtag uart':
    case 'soc jtag uart':
    case 'jtaguart':
    case 'socjtaguart':
    case 'socjtagurat':
    case 'socjtag':
      return makeSocJtagUart(id, attrs);
    default:
      throw new Error('Unsupported SoC component "' + componentName + '"');
  }
}
