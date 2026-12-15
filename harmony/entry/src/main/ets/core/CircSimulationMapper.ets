/**
 * Logisim Mobile - maps one Logisim Evolution circuit (CircCircuit) to the
 * Simulator's Net / ComponentNode model.
 *
 * Wire segments are merged into nets by coordinate connectivity:
 *   - segments sharing an endpoint, a T junction, or a collinear overlap connect
 *   - perpendicular crossings with no endpoint at the crossing do not connect
 *   - a component port lying on a wire attaches that port to the wire's net
 * Component ports use the offsets from the upstream Logisim Evolution factory
 * sources (std/wiring, std/gates, std/plexers, std/arith); loc is the factory
 * origin, not the visual center of the symbol.
 *
 * Supported components:
 *   Wiring    Pin, Probe, Power, Ground, Constant, Splitter, Tunnel,
 *             Pull Resistor, Bit Extender
 *   Wiring-State  Clock, POR, Transistor, Transmission Gate, Do not connect
 *   BFH       Binary to BCD, BCD to seven segment
 *   Advanced I/O  LED Matrix, TTY, Port I/O, Reptar Local Bus, Telnet,
 *             Real-Time Clock, Matrix Keypad, RGB Video, PLA (PlaRom),
 *             Digital oscilloscope, NE555
 *   Gates     NOT Gate, Buffer, AND/OR/XOR/NAND/NOR/XNOR Gate, Odd/Even
 *             Parity, Controlled Buffer, Controlled Inverter, PLA
 *   Plexers   Multiplexer, Demultiplexer, Decoder, Priority Encoder,
 *             Bit Selector
 *   Arith     Adder, Subtractor, Multiplier, Divider, Negator, Exponentiator,
 *             Square Root, Absolute, Comparator, Minimum and Maximum, Shifter,
 *             Bit Adder, Bit Finder
 *   Memory    D/T/J-K/S-R Flip-Flop, Register, Counter, Shift Register,
 *             Random Generator, RAM, ROM, Dual Port RAM
 *   TTL       All 85 TTL 74-series components (54 combinational and 31
 *             sequential), including VccGndPorts and inout ports
 *   HDL-IP    VHDL Entity, BLIF Component
 *   TCL       TCL REDS console, TCL generic
 *   Soc       RISC-V IM simulator, Nios2s simulator, SoC bus simulator,
 *             Memory simulator, Parallel I/O expander, VGA screen, DMA engine,
 *             JTAG UART
 *   I/O       Button, Dip switch, Joystick, Keyboard, LED, LED Bar, RGB LED,
 *             7-Segment Display, Hex Digit Display, Switch, Buzzer, Slider,
 *             Two-Way Switch, 2-Pin LED
 * Memory and I/O state objects stay owned by the mapping result so UI code can
 * inspect or drive them after the simulator has run.
 * Unknown component names, unknown attributes and unsupported configurations
 * throw Error with the component index/name/location.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { CircProject, pointKey } from './CircProject';
import type { CircCircuit, CircComponent, CircLibrary, CircPoint, CircWire } from './CircProject';
import { Endpoint, Net } from './Net';
import type { Point } from './Net';
import { PlaRow, PullMode, StandardComponents } from './StandardComponents';
import { MAX_WIDTH, Sig, Value } from './Value';
import { createBitExtender, createEmptyNode, createSplitter, defaultSplitterBitEnd, DriverBit, PullAccumulator, PullConfig, PullKind, PulledNet, SplitterEvaluator, SplitterNet, SplitterSpec } from './WiringComponents';
import type { SimulationResult } from './Simulator';
import { createPlexerComponent } from './PlexerComponents';
import type { Definition as PlexerDefinition, PlexerConfig, PlexerPort } from './PlexerComponents';
import { createArithmeticComponent } from './ArithmeticComponents';
import type { ArithmeticDefinition, ArithmeticOptions, ArithmeticPortDefinition } from './ArithmeticComponents';
import { createFloatingPointComponent } from './FloatingPointComponents';
import type { FPDefinition, FPPortDefinition, FloatingPointAttributes } from './FloatingPointComponents';
import { createMemoryComponent } from './MemoryComponents';
import type { MemoryDefinition, MemoryPortDefinition } from './MemoryComponents';
import { createIoComponent } from './IoComponents';
import type { IoDefinition, IoPortDefinition, IoStateController } from './IoComponents';
import { createAdvancedIoComponent } from './AdvancedIoComponents';
import type { AdvancedIoDefinition, AdvancedIoPortDefinition, AdvancedIoState } from './AdvancedIoComponents';
import { ClockState, createWiringStateComponent, PorState } from './WiringStateComponents';
import type { WiringDefinition, WiringPortDefinition, WiringState } from './WiringStateComponents';
import { createTtlCombinational, TTL_PORT_INOUT, TTL_PORT_INPUT, TTL_PORT_OUTPUT } from './TtlCombinationalComponents';
import type { TtlCombinationalDefinition, TtlPortDefinition } from './TtlCombinationalComponents';
import { createTtlSequential } from './TtlSequentialComponents';
import type { TtlSequentialDefinition, TtlSequentialPortDefinition } from './TtlSequentialComponents';
import { BlifComponentState, createHdlTclComponent, HdlTclDefinition, HdlTclPortDefinition, HdlTclState, TclComponentState, VhdlEntityState } from './HdlTclComponents';
import { createSocComponent, Nios2State, PioState, Rv32imState, SocBusState, SocComponentDefinition, SocDmaState, SocJtagUartState, SocMemoryState, SocPortDefinition, SocState, SocVgaState } from './SocComponents';

const MAX_GATE_INPUTS: number = 64;
const MAX_SELECT_WIDTH: number = 6;

const TTL_COMBINATIONAL_IDS: string[] = [
  '7400', '7402', '7404', '7405', '7408', '7410', '7411', '7413', '7414',
  '7418', '7419', '7420', '7421', '7424', '7427', '7430', '7432', '7434',
  '7436', '7438', '7442', '7443', '7444', '7447', '7451', '7454', '7458',
  '7464', '7485', '7486', '7487', '74132', '74138', '74139', '74148',
  '74151', '74153', '74157', '74158', '74181', '74182', '74240', '74241',
  '74244', '74245', '74257', '74266', '74283', '74365', '74541', '74640',
  '74688', '744075', '747266'
];

const TTL_SEQUENTIAL_IDS: string[] = [
  '7474', '7476', '7493', '74107', '74123', '74125', '74161', '74163',
  '74164', '74165', '74166', '74173', '74175', '74190', '74192', '74193',
  '74194', '74259', '74273', '74299', '74374', '74377', '74381', '74393',
  '74390', '74594', '74595', '74670', '744017', '744060', '744094'
];

const TTL_ATTRIBUTE_NAMES: string[] = [
  'facing', 'label', 'labelfont', 'labelloc', 'appearance',
  'vccgndports', 'vccgnd', 'vcc_gnd_ports', 'showvccgnd',
  'startupunknown', 'memstartunknown', 'startunknown',
  '1rext', 'rext1', '1cext', 'cext1', '2rext', 'rext2', '2cext', 'cext2'
];

/** A port description before absolute coordinates and nets are resolved. */
interface PortDef {
  upstreamIndex: number;
  isOutput: boolean;
  nodeIndex: number;
  width: number;
  dx: number;
  dy: number;
  inoutNodeIndex?: number;
  noEndpoint?: boolean;
  flexibleWidth?: boolean;
}

interface BuiltComponent {
  node: ComponentNode;
  ports: PortDef[];
  label: string;
  pin: PinBinding | null;
  probe: ProbeBinding | null;
  splitter?: SplitterEvaluator;
  splitterSpec?: SplitterSpec;
  tunnelLabel?: string;
  pullKind?: PullKind;
}

interface PullRecord {
  item: number;
  kind: PullKind;
}

interface FlatPort {
  componentIndex: number;
  componentId: string;
  componentName: string;
  label: string;
  def: PortDef;
  point: CircPoint;
  netId: number;
}

interface PortPlace {
  x: number;
  y: number;
}

class DisjointSet {
  private readonly parent: number[];

  constructor(count: number) {
    this.parent = new Array<number>(count);
    for (let i: number = 0; i < count; i++) {
      this.parent[i] = i;
    }
  }

  find(value: number): number {
    let root: number = value;
    while (this.parent[root] !== root) {
      root = this.parent[root];
    }
    let current: number = value;
    while (this.parent[current] !== current) {
      const next: number = this.parent[current];
      this.parent[current] = root;
      current = next;
    }
    return root;
  }

  union(left: number, right: number): void {
    const a: number = this.find(left);
    const b: number = this.find(right);
    if (a !== b) {
      if (a < b) {
        this.parent[b] = a;
      } else {
        this.parent[a] = b;
      }
    }
  }
}

class ExactlyOneEvaluator implements Evaluator {
  private readonly negated: boolean[];

  constructor(negated: boolean[] = []) {
    this.negated = negated.slice();
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const width: number = node.outputWidth(0);
    const bits: Sig[] = new Array<Sig>(width);
    for (let bit: number = 0; bit < width; bit++) {
      let count: number = 0;
      for (let i: number = 0; i < inputs.length; i++) {
        let value: Value = inputs[i].get(bit);
        if (i < this.negated.length && this.negated[i]) {
          value = value.not();
        }
        if (value.equals(Value.TRUE)) {
          count++;
        } else if (!value.equals(Value.FALSE)) {
          count = -1;
          break;
        }
      }
      bits[bit] = count < 0 ? Sig.ERROR : count === 1 ? Sig.ONE : Sig.ZERO;
    }
    const out: Value[] = new Array<Value>(1);
    out[0] = Value.create(bits);
    return out;
  }
}

function zeroValue(width: number): Value {
  const bits: boolean[] = new Array<boolean>(width);
  for (let i: number = 0; i < width; i++) {
    bits[i] = false;
  }
  return Value.known(width, bits);
}

class PlainMuxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly inputCount: number;

  constructor(width: number, inputCount: number) {
    this.width = width;
    this.inputCount = inputCount;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    const selector: Value = inputs[this.inputCount];
    for (let i: number = 0; i < selector.width(); i++) {
      if (selector.get(i).equals(Value.ERROR)) {
        out[0] = Value.error(this.width);
        return out;
      }
    }
    const selected: number = selectorIndex(selector);
    if (selected < 0 || selected >= this.inputCount) {
      out[0] = Value.unknown(this.width);
      return out;
    }
    out[0] = inputs[selected];
    return out;
  }
}

class PlainDemuxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly outputCount: number;
  private readonly tristate: boolean;

  constructor(width: number, outputCount: number, tristate: boolean) {
    this.width = width;
    this.outputCount = outputCount;
    this.tristate = tristate;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.outputCount);
    const base: Value = this.tristate ? Value.unknown(this.width) : zeroValue(this.width);
    const selector: Value = inputs[1];
    let error: boolean = false;
    for (let i: number = 0; i < selector.width(); i++) {
      if (selector.get(i).equals(Value.ERROR)) {
        error = true;
      }
    }
    let selected: number = -1;
    let fill: Value = base;
    if (error) {
      fill = Value.error(this.width);
    } else {
      selected = selectorIndex(selector);
      if (selected < 0) {
        fill = Value.unknown(this.width);
      }
    }
    for (let i: number = 0; i < this.outputCount; i++) {
      out[i] = i === selected ? inputs[0] : fill;
    }
    return out;
  }
}

class PlainDecoderEvaluator implements Evaluator {
  private readonly outputCount: number;
  private readonly tristate: boolean;

  constructor(outputCount: number, tristate: boolean) {
    this.outputCount = outputCount;
    this.tristate = tristate;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.outputCount);
    const base: Value = this.tristate ? Value.UNKNOWN : Value.FALSE;
    const selector: Value = inputs[0];
    let error: boolean = false;
    for (let i: number = 0; i < selector.width(); i++) {
      if (selector.get(i).equals(Value.ERROR)) {
        error = true;
      }
    }
    let selected: number = -1;
    let fill: Value = base;
    if (error) {
      fill = Value.ERROR;
    } else {
      selected = selectorIndex(selector);
      if (selected < 0) {
        fill = Value.UNKNOWN;
      }
    }
    for (let i: number = 0; i < this.outputCount; i++) {
      out[i] = i === selected ? Value.TRUE : fill;
    }
    return out;
  }
}

class EnabledMuxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly inputCount: number;
  private readonly disabledZero: boolean;

  constructor(width: number, inputCount: number, disabledZero: boolean) {
    this.width = width;
    this.inputCount = inputCount;
    this.disabledZero = disabledZero;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(1);
    const enable: Value = inputs[this.inputCount + 1];
    if (enable.equals(Value.FALSE)) {
      out[0] = this.disabledZero ? zeroValue(this.width) : Value.unknown(this.width);
      return out;
    }
    if (enable.equals(Value.ERROR)) {
      out[0] = Value.error(this.width);
      return out;
    }
    const selector: Value = inputs[this.inputCount];
    for (let i: number = 0; i < selector.width(); i++) {
      if (selector.get(i).equals(Value.ERROR)) {
        out[0] = Value.error(this.width);
        return out;
      }
    }
    const selected: number = selectorIndex(selector);
    out[0] = selected < 0 ? Value.unknown(this.width) : inputs[selected];
    return out;
  }
}

class EnabledDemuxEvaluator implements Evaluator {
  private readonly width: number;
  private readonly outputCount: number;
  private readonly disabledZero: boolean;
  private readonly tristate: boolean;

  constructor(width: number, outputCount: number, disabledZero: boolean, tristate: boolean) {
    this.width = width;
    this.outputCount = outputCount;
    this.disabledZero = disabledZero;
    this.tristate = tristate;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.outputCount);
    let base: Value = this.tristate ? Value.unknown(this.width) : zeroValue(this.width);
    let selected: number = -1;
    const enable: Value = inputs[2];
    if (enable.equals(Value.FALSE)) {
      base = this.disabledZero ? zeroValue(this.width) : Value.unknown(this.width);
    } else if (enable.equals(Value.ERROR)) {
      base = Value.error(this.width);
    } else {
      const selector: Value = inputs[1];
      let error: boolean = false;
      for (let i: number = 0; i < selector.width(); i++) {
        if (selector.get(i).equals(Value.ERROR)) {
          error = true;
        }
      }
      if (error) {
        base = Value.error(this.width);
      } else {
        selected = selectorIndex(selector);
        if (selected < 0) {
          base = Value.unknown(this.width);
        }
      }
    }
    for (let i: number = 0; i < this.outputCount; i++) {
      out[i] = i === selected ? inputs[0] : base;
    }
    return out;
  }
}

class EnabledDecoderEvaluator implements Evaluator {
  private readonly outputCount: number;
  private readonly disabledZero: boolean;
  private readonly tristate: boolean;

  constructor(outputCount: number, disabledZero: boolean, tristate: boolean) {
    this.outputCount = outputCount;
    this.disabledZero = disabledZero;
    this.tristate = tristate;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const out: Value[] = new Array<Value>(this.outputCount);
    if (inputs.length < 2) {
      const error: Value = Value.ERROR;
      for (let i: number = 0; i < this.outputCount; i++) {
        out[i] = error;
      }
      return out;
    }
    const enable: Value = inputs[1];
    if (enable.equals(Value.FALSE)) {
      const base: Value = this.disabledZero ? Value.FALSE : Value.UNKNOWN;
      for (let i: number = 0; i < this.outputCount; i++) {
        out[i] = base;
      }
      return out;
    }
    if (enable.equals(Value.ERROR)) {
      for (let i: number = 0; i < this.outputCount; i++) {
        out[i] = Value.ERROR;
      }
      return out;
    }
    const selector: Value = inputs[0];
    for (let i: number = 0; i < selector.width(); i++) {
      if (selector.get(i).equals(Value.ERROR)) {
        for (let j: number = 0; j < this.outputCount; j++) {
          out[j] = Value.ERROR;
        }
        return out;
      }
    }
    const index: number = selectorIndex(selector);
    const base: Value = this.tristate ? Value.UNKNOWN : Value.FALSE;
    if (index < 0) {
      for (let i: number = 0; i < this.outputCount; i++) {
        out[i] = Value.UNKNOWN;
      }
      return out;
    }
    for (let i: number = 0; i < this.outputCount; i++) {
      out[i] = i === index ? Value.TRUE : base;
    }
    return out;
  }
}

/** A mapped Pin component. Input pins are driven from state; output pins observe. */
export class PinBinding {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly label: string;
  readonly width: number;
  readonly output: boolean;
  readonly tristate: boolean;
  private readonly state: boolean[];

  constructor(componentIndex: number, componentId: string, label: string,
    width: number, output: boolean, tristate: boolean, state: boolean[]) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.label = label;
    this.width = width;
    this.output = output;
    this.tristate = tristate;
    this.state = state;
  }

  getState(): boolean[] {
    return this.state.slice();
  }

  bit(index: number): boolean {
    PinBinding.checkBit(index, this.width);
    return this.state[index];
  }

  value(): Value {
    return Value.known(this.width, this.state);
  }

  setState(bits: boolean[]): void {
    this.requireInput();
    PinBinding.checkBits(bits, this.width);
    for (let i: number = 0; i < this.width; i++) {
      this.state[i] = bits[i];
    }
  }

  setBit(index: number, value: boolean): void {
    this.requireInput();
    PinBinding.checkBit(index, this.width);
    if (typeof value !== 'boolean') {
      throw new Error('Pin "' + this.label + '" bit value must be a boolean');
    }
    this.state[index] = value;
  }

  toggle(index: number = 0): void {
    this.requireInput();
    PinBinding.checkBit(index, this.width);
    this.state[index] = !this.state[index];
  }

  private requireInput(): void {
    if (this.output) {
      throw new Error('Pin "' + this.label + '" is an output pin and cannot be driven');
    }
  }

  private static checkBit(index: number, width: number): void {
    if (!Number.isSafeInteger(index) || index < 0 || index >= width) {
      throw new Error('Pin bit index ' + index + ' is out of range 0..' + (width - 1));
    }
  }

  private static checkBits(bits: boolean[], width: number): void {
    if (!Array.isArray(bits) || bits.length !== width) {
      throw new Error('Pin state must have ' + width + ' boolean entries');
    }
    for (let i: number = 0; i < width; i++) {
      if (typeof bits[i] !== 'boolean') {
        throw new Error('Pin state entry ' + i + ' is not a boolean');
      }
    }
  }
}

/** A mapped Probe component. state keeps the last known bits it observed. */
export class ProbeBinding {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly label: string;
  readonly width: number;
  private readonly state: boolean[];

  constructor(componentIndex: number, componentId: string, label: string,
    width: number, state: boolean[]) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.label = label;
    this.width = width;
    this.state = state;
  }

  getState(): boolean[] {
    return this.state.slice();
  }

  bit(index: number): boolean {
    if (!Number.isSafeInteger(index) || index < 0 || index >= this.width) {
      throw new Error('Probe bit index ' + index + ' is out of range 0..' + (this.width - 1));
    }
    return this.state[index];
  }

  value(): Value {
    return Value.known(this.width, this.state);
  }
}

/** One component port in a mapping result, with upstream and node indices. */
export class MappedPort {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly upstreamIndex: number;
  readonly isOutput: boolean;
  readonly nodeIndex: number;
  readonly width: number;
  readonly x: number;
  readonly y: number;
  readonly netId: number;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, upstreamIndex: number, isOutput: boolean, nodeIndex: number,
    width: number, x: number, y: number, netId: number) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.upstreamIndex = upstreamIndex;
    this.isOutput = isOutput;
    this.nodeIndex = nodeIndex;
    this.width = width;
    this.x = x;
    this.y = y;
    this.netId = netId;
  }
}

export class MappedComponent {
  readonly index: number;
  readonly id: string;
  readonly lib: string;
  readonly name: string;
  readonly label: string;
  readonly node: ComponentNode;
  readonly ports: MappedPort[];

  constructor(index: number, id: string, lib: string, name: string, label: string,
    node: ComponentNode, ports: MappedPort[]) {
    this.index = index;
    this.id = id;
    this.lib = lib;
    this.name = name;
    this.label = label;
    this.node = node;
    this.ports = ports.slice();
  }

  portByUpstream(portIndex: number): MappedPort | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].upstreamIndex === portIndex) {
        return this.ports[i];
      }
    }
    return null;
  }

  netIdAt(portIndex: number): number {
    const port: MappedPort | null = this.portByUpstream(portIndex);
    if (port === null) {
      throw new Error('Component "' + this.id + '" has no upstream port ' + portIndex);
    }
    return port.netId;
  }
}

/** A mapped Memory component with its live MemoryDefinition state object. */
export class MappedMemory {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly definition: MemoryDefinition;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, definition: MemoryDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.definition = definition;
  }

  loadHex(text: string): void {
    this.definition.loadHex(text);
  }

  clear(): void {
    this.definition.clear();
  }

  read(address: number): Value {
    return this.definition.read(address);
  }

  write(address: number, value: Value): void {
    this.definition.write(address, value);
  }
}

/** A mapped advanced I/O / BFH component with its live AdvancedIoDefinition. */
export class MappedAdvancedIo {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly definition: AdvancedIoDefinition;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, definition: AdvancedIoDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.definition = definition;
  }

  stateController(): AdvancedIoState {
    return this.definition.state;
  }

  state(): AdvancedIoState {
    return this.definition.state;
  }
}

/** A mapped stateful wiring component (Clock, POR, Transistor, Transmission Gate, Do not connect). */
export class MappedWiringState {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly definition: WiringDefinition;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, definition: WiringDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.definition = definition;
  }

  stateController(): WiringState {
    return this.definition.state;
  }

  state(): WiringState {
    return this.definition.state;
  }

  /** Clock state (simulator ticks) or null for the other wiring components. */
  clockState(): ClockState | null {
    return this.definition.state instanceof ClockState ? this.definition.state : null;
  }

  /** POR state (elapsed milliseconds) or null for the other wiring components. */
  porState(): PorState | null {
    return this.definition.state instanceof PorState ? this.definition.state : null;
  }

  tick(time: number): boolean {
    return this.definition.tick(time);
  }

  advance(deltaTime: number): boolean {
    return this.definition.advance(deltaTime);
  }

  reset(): void {
    this.definition.reset();
  }

  getValue(): Value {
    return this.definition.getValue();
  }

  timeUnit(): string {
    return this.definition.state.timeUnit();
  }
}

/** A mapped TTL 74-series component with its combinational or sequential definition. */
export class MappedTtl {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly node: ComponentNode;
  readonly combinational: TtlCombinationalDefinition | null;
  readonly sequential: TtlSequentialDefinition | null;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, node: ComponentNode,
    combinational: TtlCombinationalDefinition | null,
    sequential: TtlSequentialDefinition | null) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.node = node;
    this.combinational = combinational;
    this.sequential = sequential;
  }

  isCombinational(): boolean {
    return this.combinational !== null;
  }

  isSequential(): boolean {
    return this.sequential !== null;
  }

  definition(): TtlCombinationalDefinition | TtlSequentialDefinition {
    if (this.combinational !== null) {
      return this.combinational;
    }
    if (this.sequential !== null) {
      return this.sequential;
    }
    throw new Error('TTL component "' + this.componentId + '" has no definition');
  }

  /** The retained definition object owning the component's port metadata and live state. */
  state(): TtlCombinationalDefinition | TtlSequentialDefinition {
    return this.definition();
  }
}

/** A mapped HDL-IP / TCL component with its HdlTclDefinition and live state. */
export class MappedHdlTcl {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly library: string;
  readonly category: string;
  readonly requiresGlobalClock: boolean;
  readonly clockPortName: string;
  readonly node: ComponentNode;
  readonly definition: HdlTclDefinition;
  readonly attributes: Record<string, string>;
  readonly ports: HdlTclPortDefinition[];

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, definition: HdlTclDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.library = definition.library;
    this.category = definition.category;
    this.requiresGlobalClock = definition.requiresGlobalClock;
    this.clockPortName = definition.clockPortName;
    this.node = definition.node;
    this.definition = definition;
    this.attributes = definition.attributes;
    this.ports = MappedHdlTcl.normalizePorts(definition.ports);
  }

  private static normalizePorts(ports: HdlTclPortDefinition[]): HdlTclPortDefinition[] {
    const out: HdlTclPortDefinition[] = new Array<HdlTclPortDefinition>(ports.length);
    let inputIndex: number = 0;
    let outputIndex: number = 0;
    for (let i: number = 0; i < ports.length; i++) {
      const port: HdlTclPortDefinition = ports[i];
      const nodeIndex: number = port.isOutput ? outputIndex++ : inputIndex++;
      out[i] = new HdlTclPortDefinition(port.name, port.direction, port.width,
        port.dx, port.dy, port.index, nodeIndex, port.delay);
    }
    return out;
  }

  state(): HdlTclState {
    return this.definition.state;
  }

  content(): string {
    return this.definition.content();
  }

  serializedAttributes(): Record<string, string> {
    return this.definition.serializedAttributes();
  }

  inputPorts(): HdlTclPortDefinition[] {
    const out: HdlTclPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isInput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): HdlTclPortDefinition[] {
    const out: HdlTclPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): HdlTclPortDefinition | null {
    const lower: string = name.toLowerCase();
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name || this.ports[i].name.toLowerCase() === lower) {
        return this.ports[i];
      }
    }
    return null;
  }

  portByUpstream(upstreamIndex: number): HdlTclPortDefinition | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].upstreamIndex === upstreamIndex) {
        return this.ports[i];
      }
    }
    return null;
  }

  attribute(name: string): string | undefined {
    const direct: string | undefined = this.attributes[name];
    if (direct !== undefined) {
      return direct;
    }
    const lower: string = name.toLowerCase();
    const keys: string[] = Object.keys(this.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === lower) {
        return this.attributes[keys[i]];
      }
    }
    return undefined;
  }

  lastError(): string | null {
    return this.definition.state.lastError;
  }

  evaluate(inputs: Value[]): Value[] {
    return this.definition.evaluate(inputs);
  }

  vhdlState(): VhdlEntityState | null {
    return this.definition.state instanceof VhdlEntityState ?
      this.definition.state : null;
  }

  blifState(): BlifComponentState | null {
    return this.definition.state instanceof BlifComponentState ?
      this.definition.state : null;
  }

  tclState(): TclComponentState | null {
    return this.definition.state instanceof TclComponentState ?
      this.definition.state : null;
  }
}

/** A mapped SoC component with its SocComponentDefinition, ports and live state. */
export class MappedSoc {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly canonicalName: string;
  readonly label: string;
  readonly library: string = 'Soc';
  readonly category: string = 'System On a Chip';
  readonly node: ComponentNode;
  readonly definition: SocComponentDefinition;
  readonly attributes: Record<string, string>;
  readonly ports: SocPortDefinition[];

  constructor(componentIndex: number, componentId: string, componentName: string,
    canonicalName: string, label: string, definition: SocComponentDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.canonicalName = canonicalName;
    this.label = label;
    this.node = definition.node;
    this.definition = definition;
    this.attributes = definition.attributes;
    this.ports = definition.ports.slice();
  }

  state(): SocState {
    return this.definition.state;
  }

  connectBus(bus: SocBusState | null): void {
    this.definition.connectBus(bus);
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

  bidirectionalPorts(): SocPortDefinition[] {
    const out: SocPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isBidirectional) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  port(name: string): SocPortDefinition | null {
    const direct: SocPortDefinition | null = this.definition.port(name);
    if (direct !== null) {
      return direct;
    }
    const alias: string = MappedSoc.portAlias(this.canonicalName, name);
    if (alias.length === 0) {
      return null;
    }
    return this.definition.port(alias);
  }

  private static portAlias(canonicalName: string, name: string): string {
    const lower: string = name.trim().toLowerCase();
    if (canonicalName === 'Risc V IM simulator') {
      if (lower === 'reset') {
        return 'reset';
      }
      if (lower === 'clock' || lower === 'clk') {
        return 'clock';
      }
      if (lower.startsWith('irq') && lower.length > 3) {
        return 'IRQ' + lower.substring(3);
      }
    } else if (canonicalName === 'Nios2s simulator') {
      if (lower === 'clk') {
        return 'clock';
      }
      if (lower.startsWith('irq') && lower.length > 3) {
        return 'IRQ' + lower.substring(3);
      }
    } else if (canonicalName === 'Parallel input/output expander') {
      if (lower === 'irq') {
        return 'IRQ';
      }
      if (lower.startsWith('input') && lower.length > 5) {
        return 'in' + lower.substring(5);
      }
      if (lower.startsWith('inpin') && lower.length > 5) {
        return 'in' + lower.substring(5);
      }
      if (lower.startsWith('output') && lower.length > 6) {
        return 'out' + lower.substring(6);
      }
      if (lower.startsWith('bidir') && lower.length > 5) {
        return 'io' + lower.substring(5);
      }
      if (lower.startsWith('pin') && lower.length > 3) {
        return 'out' + lower.substring(3);
      }
    } else if (canonicalName === 'JTAG UART') {
      if (lower === 'clk') {
        return 'clock';
      }
      if (lower === 'irq') {
        return 'IRQ';
      }
      if (lower === 'keyboardreadenable') {
        return 'read_enable';
      }
      if (lower === 'clearkeyb') {
        return 'clear_keyboard';
      }
      if (lower === 'keybavailable') {
        return 'available';
      }
      if (lower === 'keybdata') {
        return 'data_in';
      }
      if (lower === 'ttydata') {
        return 'data_out';
      }
      if (lower === 'ttywrite') {
        return 'write';
      }
      if (lower === 'cleartty') {
        return 'clear_tty';
      }
    }
    return '';
  }

  attribute(name: string): string | undefined {
    const direct: string | undefined = this.attributes[name];
    if (direct !== undefined) {
      return direct;
    }
    const lower: string = name.toLowerCase();
    const keys: string[] = Object.keys(this.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === lower) {
        return this.attributes[keys[i]];
      }
    }
    return undefined;
  }

  rv32imState(): Rv32imState | null {
    return this.definition.state instanceof Rv32imState ? this.definition.state : null;
  }

  nios2State(): Nios2State | null {
    return this.definition.state instanceof Nios2State ? this.definition.state : null;
  }

  busState(): SocBusState | null {
    return this.definition.state instanceof SocBusState ? this.definition.state : null;
  }

  memoryState(): SocMemoryState | null {
    return this.definition.state instanceof SocMemoryState ? this.definition.state : null;
  }

  pioState(): PioState | null {
    return this.definition.state instanceof PioState ? this.definition.state : null;
  }

  vgaState(): SocVgaState | null {
    return this.definition.state instanceof SocVgaState ? this.definition.state : null;
  }

  dmaState(): SocDmaState | null {
    return this.definition.state instanceof SocDmaState ? this.definition.state : null;
  }

  jtagUartState(): SocJtagUartState | null {
    return this.definition.state instanceof SocJtagUartState ? this.definition.state : null;
  }
}

/** A mapped I/O component with its live IoDefinition state object. */
export class MappedIo {
  readonly componentIndex: number;
  readonly componentId: string;
  readonly componentName: string;
  readonly label: string;
  readonly definition: IoDefinition;

  constructor(componentIndex: number, componentId: string, componentName: string,
    label: string, definition: IoDefinition) {
    this.componentIndex = componentIndex;
    this.componentId = componentId;
    this.componentName = componentName;
    this.label = label;
    this.definition = definition;
  }

  stateController(): IoStateController {
    return this.definition.state;
  }
}

/**
 * Result of mapping one circuit: nets, component nodes, pins, probes and the
 * live Memory / I/O state objects. State is reachable by component id via
 * memoryById/ioById (entries), memoryStateById/ioStateById (definitions) and
 * stateById (either kind).
 */
export class CircuitMappingResult {
  readonly nets: Net[];
  readonly components: MappedComponent[];
  readonly pins: PinBinding[];
  readonly probes: ProbeBinding[];
  readonly memories: MappedMemory[];
  readonly ios: MappedIo[];
  readonly advancedIos: MappedAdvancedIo[];
  readonly wiringStates: MappedWiringState[];
  readonly ttls: MappedTtl[];
  readonly hdlTcls: MappedHdlTcl[];
  readonly socs: MappedSoc[];

  constructor(nets: Net[], components: MappedComponent[],
    pins: PinBinding[], probes: ProbeBinding[],
    memories: MappedMemory[] = [], ios: MappedIo[] = [],
    advancedIos: MappedAdvancedIo[] = [], wiringStates: MappedWiringState[] = [],
    ttls: MappedTtl[] = [], hdlTcls: MappedHdlTcl[] = [],
    socs: MappedSoc[] = []) {
    this.nets = nets.slice();
    this.components = components.slice();
    this.pins = pins.slice();
    this.probes = probes.slice();
    this.memories = memories.slice();
    this.ios = ios.slice();
    this.advancedIos = advancedIos.slice();
    this.wiringStates = wiringStates.slice();
    this.ttls = ttls.slice();
    this.hdlTcls = hdlTcls.slice();
    this.socs = socs.slice();
  }

  nodes(): ComponentNode[] {
    const out: ComponentNode[] = new Array<ComponentNode>(this.components.length);
    for (let i: number = 0; i < this.components.length; i++) {
      out[i] = this.components[i].node;
    }
    return out;
  }

  component(componentId: string): MappedComponent | null {
    for (let i: number = 0; i < this.components.length; i++) {
      if (this.components[i].id === componentId) {
        return this.components[i];
      }
    }
    return null;
  }

  /** Finds the Memory state entry for a component id such as "c0". */
  memoryById(componentId: string): MappedMemory | null {
    for (let i: number = 0; i < this.memories.length; i++) {
      if (this.memories[i].componentId === componentId) {
        return this.memories[i];
      }
    }
    return null;
  }

  requireMemoryById(componentId: string): MappedMemory {
    const memory: MappedMemory | null = this.memoryById(componentId);
    if (memory === null) {
      throw new Error('No Memory component with id "' + componentId + '"');
    }
    return memory;
  }

  /** Finds the I/O state entry for a component id such as "c0". */
  ioById(componentId: string): MappedIo | null {
    for (let i: number = 0; i < this.ios.length; i++) {
      if (this.ios[i].componentId === componentId) {
        return this.ios[i];
      }
    }
    return null;
  }

  requireIoById(componentId: string): MappedIo {
    const io: MappedIo | null = this.ioById(componentId);
    if (io === null) {
      throw new Error('No I/O component with id "' + componentId + '"');
    }
    return io;
  }

  /** Returns the live MemoryDefinition for a Memory component id. */
  memoryStateById(componentId: string): MemoryDefinition | null {
    const memory: MappedMemory | null = this.memoryById(componentId);
    return memory === null ? null : memory.definition;
  }

  requireMemoryStateById(componentId: string): MemoryDefinition {
    return this.requireMemoryById(componentId).definition;
  }

  /** Returns the live IoDefinition for an I/O component id. */
  ioStateById(componentId: string): IoDefinition | null {
    const io: MappedIo | null = this.ioById(componentId);
    return io === null ? null : io.definition;
  }

  requireIoStateById(componentId: string): IoDefinition {
    return this.requireIoById(componentId).definition;
  }

  /** Returns the Memory or I/O state object for a component id. */
  stateById(componentId: string): MemoryDefinition | IoDefinition | null {
    const memory: MemoryDefinition | null = this.memoryStateById(componentId);
    if (memory !== null) {
      return memory;
    }
    return this.ioStateById(componentId);
  }

  requireStateById(componentId: string): MemoryDefinition | IoDefinition {
    const state: MemoryDefinition | IoDefinition | null = this.stateById(componentId);
    if (state === null) {
      throw new Error('No Memory or I/O component with id "' + componentId + '"');
    }
    return state;
  }

  /** Finds the advanced I/O / BFH entry for a component id such as "c0". */
  advancedIoById(componentId: string): MappedAdvancedIo | null {
    for (let i: number = 0; i < this.advancedIos.length; i++) {
      if (this.advancedIos[i].componentId === componentId) {
        return this.advancedIos[i];
      }
    }
    return null;
  }

  requireAdvancedIoById(componentId: string): MappedAdvancedIo {
    const entry: MappedAdvancedIo | null = this.advancedIoById(componentId);
    if (entry === null) {
      throw new Error('No advanced I/O component with id "' + componentId + '"');
    }
    return entry;
  }

  advancedIoStateById(componentId: string): AdvancedIoState | null {
    const entry: MappedAdvancedIo | null = this.advancedIoById(componentId);
    return entry === null ? null : entry.definition.state;
  }

  requireAdvancedIoStateById(componentId: string): AdvancedIoState {
    return this.requireAdvancedIoById(componentId).definition.state;
  }

  /** Finds the stateful wiring entry for a component id such as "c0". */
  wiringStateById(componentId: string): MappedWiringState | null {
    for (let i: number = 0; i < this.wiringStates.length; i++) {
      if (this.wiringStates[i].componentId === componentId) {
        return this.wiringStates[i];
      }
    }
    return null;
  }

  requireWiringStateById(componentId: string): MappedWiringState {
    const entry: MappedWiringState | null = this.wiringStateById(componentId);
    if (entry === null) {
      throw new Error('No stateful wiring component with id "' + componentId + '"');
    }
    return entry;
  }

  /** Returns the live ClockState for a Clock component id. */
  clockStateById(componentId: string): ClockState | null {
    const entry: MappedWiringState | null = this.wiringStateById(componentId);
    return entry === null ? null : entry.clockState();
  }

  requireClockStateById(componentId: string): ClockState {
    const entry: MappedWiringState = this.requireWiringStateById(componentId);
    const clock: ClockState | null = entry.clockState();
    if (clock === null) {
      throw new Error('Component "' + componentId + '" is not a Clock');
    }
    return clock;
  }

  /** Returns the live PorState for a POR component id. */
  porStateById(componentId: string): PorState | null {
    const entry: MappedWiringState | null = this.wiringStateById(componentId);
    return entry === null ? null : entry.porState();
  }

  requirePorStateById(componentId: string): PorState {
    const entry: MappedWiringState = this.requireWiringStateById(componentId);
    const por: PorState | null = entry.porState();
    if (por === null) {
      throw new Error('Component "' + componentId + '" is not a POR');
    }
    return por;
  }

  /** Finds the TTL entry for a component id such as "c0". */
  ttlById(componentId: string): MappedTtl | null {
    for (let i: number = 0; i < this.ttls.length; i++) {
      if (this.ttls[i].componentId === componentId) {
        return this.ttls[i];
      }
    }
    return null;
  }

  requireTtlById(componentId: string): MappedTtl {
    const entry: MappedTtl | null = this.ttlById(componentId);
    if (entry === null) {
      throw new Error('No TTL component with id "' + componentId + '"');
    }
    return entry;
  }

  /** Ids of mapped TTL components, in circuit order. */
  ttlIds(): string[] {
    const out: string[] = new Array<string>(this.ttls.length);
    for (let i: number = 0; i < this.ttls.length; i++) {
      out[i] = this.ttls[i].componentId;
    }
    return out;
  }

  /** Returns the combinational or sequential TTL definition for a component id. */
  ttlDefinitionById(componentId: string): TtlCombinationalDefinition | TtlSequentialDefinition | null {
    const entry: MappedTtl | null = this.ttlById(componentId);
    return entry === null ? null : entry.definition();
  }

  requireTtlDefinitionById(componentId: string): TtlCombinationalDefinition | TtlSequentialDefinition {
    return this.requireTtlById(componentId).definition();
  }

  /** Returns the live TTL definition/state object for a component id. */
  ttlStateById(componentId: string): TtlCombinationalDefinition | TtlSequentialDefinition | null {
    return this.ttlDefinitionById(componentId);
  }

  requireTtlStateById(componentId: string): TtlCombinationalDefinition | TtlSequentialDefinition {
    return this.requireTtlDefinitionById(componentId);
  }

  ttlCombinationalDefinitionById(componentId: string): TtlCombinationalDefinition | null {
    const entry: MappedTtl | null = this.ttlById(componentId);
    return entry === null ? null : entry.combinational;
  }

  requireTtlCombinationalDefinitionById(componentId: string): TtlCombinationalDefinition {
    const entry: MappedTtl = this.requireTtlById(componentId);
    if (entry.combinational === null) {
      throw new Error('Component "' + componentId + '" is not a combinational TTL component');
    }
    return entry.combinational;
  }

  ttlSequentialDefinitionById(componentId: string): TtlSequentialDefinition | null {
    const entry: MappedTtl | null = this.ttlById(componentId);
    return entry === null ? null : entry.sequential;
  }

  requireTtlSequentialDefinitionById(componentId: string): TtlSequentialDefinition {
    const entry: MappedTtl = this.requireTtlById(componentId);
    if (entry.sequential === null) {
      throw new Error('Component "' + componentId + '" is not a sequential TTL component');
    }
    return entry.sequential;
  }

  /** Finds the HDL-IP / TCL entry for a component id such as "c0". */
  hdlTclById(componentId: string): MappedHdlTcl | null {
    for (let i: number = 0; i < this.hdlTcls.length; i++) {
      if (this.hdlTcls[i].componentId === componentId) {
        return this.hdlTcls[i];
      }
    }
    return null;
  }

  requireHdlTclById(componentId: string): MappedHdlTcl {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    if (entry === null) {
      throw new Error('No HDL-IP or TCL component with id "' + componentId + '"');
    }
    return entry;
  }

  /** Ids of mapped HDL-IP / TCL components, in circuit order. */
  hdlTclIds(): string[] {
    const out: string[] = new Array<string>(this.hdlTcls.length);
    for (let i: number = 0; i < this.hdlTcls.length; i++) {
      out[i] = this.hdlTcls[i].componentId;
    }
    return out;
  }

  hdlTclDefinitionById(componentId: string): HdlTclDefinition | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.definition;
  }

  requireHdlTclDefinitionById(componentId: string): HdlTclDefinition {
    return this.requireHdlTclById(componentId).definition;
  }

  hdlTclStateById(componentId: string): HdlTclState | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.definition.state;
  }

  requireHdlTclStateById(componentId: string): HdlTclState {
    return this.requireHdlTclById(componentId).definition.state;
  }

  hdlTclAttributesById(componentId: string): Record<string, string> | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.attributes;
  }

  hdlTclPortById(componentId: string, portName: string): HdlTclPortDefinition | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.port(portName);
  }

  vhdlStateById(componentId: string): VhdlEntityState | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.vhdlState();
  }

  requireVhdlStateById(componentId: string): VhdlEntityState {
    const state: VhdlEntityState | null = this.vhdlStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a VHDL Entity');
    }
    return state;
  }

  blifStateById(componentId: string): BlifComponentState | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.blifState();
  }

  requireBlifStateById(componentId: string): BlifComponentState {
    const state: BlifComponentState | null = this.blifStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a BLIF Component');
    }
    return state;
  }

  tclStateById(componentId: string): TclComponentState | null {
    const entry: MappedHdlTcl | null = this.hdlTclById(componentId);
    return entry === null ? null : entry.tclState();
  }

  requireTclStateById(componentId: string): TclComponentState {
    const state: TclComponentState | null = this.tclStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a TCL component');
    }
    return state;
  }

  /** Finds the SoC entry for a component id such as "c0". */
  socById(componentId: string): MappedSoc | null {
    for (let i: number = 0; i < this.socs.length; i++) {
      if (this.socs[i].componentId === componentId) {
        return this.socs[i];
      }
    }
    return null;
  }

  requireSocById(componentId: string): MappedSoc {
    const entry: MappedSoc | null = this.socById(componentId);
    if (entry === null) {
      throw new Error('No SoC component with id "' + componentId + '"');
    }
    return entry;
  }

  /** Ids of mapped SoC components, in circuit order. */
  socIds(): string[] {
    const out: string[] = new Array<string>(this.socs.length);
    for (let i: number = 0; i < this.socs.length; i++) {
      out[i] = this.socs[i].componentId;
    }
    return out;
  }

  socDefinition(componentId: string): SocComponentDefinition | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.definition;
  }

  socDefinitionById(componentId: string): SocComponentDefinition | null {
    return this.socDefinition(componentId);
  }

  requireSocDefinitionById(componentId: string): SocComponentDefinition {
    return this.requireSocById(componentId).definition;
  }

  socState(componentId: string): SocState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.definition.state;
  }

  socStateById(componentId: string): SocState | null {
    return this.socState(componentId);
  }

  requireSocStateById(componentId: string): SocState {
    return this.requireSocById(componentId).definition.state;
  }

  socAttributes(componentId: string): Record<string, string> | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.attributes;
  }

  socAttributesById(componentId: string): Record<string, string> | null {
    return this.socAttributes(componentId);
  }

  socPort(componentId: string, portName: string): SocPortDefinition | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.port(portName);
  }

  socPortById(componentId: string, portName: string): SocPortDefinition | null {
    return this.socPort(componentId, portName);
  }

  rv32imStateById(componentId: string): Rv32imState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.rv32imState();
  }

  requireRv32imStateById(componentId: string): Rv32imState {
    const state: Rv32imState | null = this.rv32imStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a Risc V IM simulator');
    }
    return state;
  }

  nios2StateById(componentId: string): Nios2State | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.nios2State();
  }

  requireNios2StateById(componentId: string): Nios2State {
    const state: Nios2State | null = this.nios2StateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a Nios2s simulator');
    }
    return state;
  }

  busStateById(componentId: string): SocBusState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.busState();
  }

  requireBusStateById(componentId: string): SocBusState {
    const state: SocBusState | null = this.busStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a SoC bus simulator');
    }
    return state;
  }

  socMemoryStateById(componentId: string): SocMemoryState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.memoryState();
  }

  requireSocMemoryStateById(componentId: string): SocMemoryState {
    const state: SocMemoryState | null = this.socMemoryStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a Memory simulator');
    }
    return state;
  }

  pioStateById(componentId: string): PioState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.pioState();
  }

  requirePioStateById(componentId: string): PioState {
    const state: PioState | null = this.pioStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a Parallel input/output expander');
    }
    return state;
  }

  vgaStateById(componentId: string): SocVgaState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.vgaState();
  }

  requireVgaStateById(componentId: string): SocVgaState {
    const state: SocVgaState | null = this.vgaStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a VGA screen');
    }
    return state;
  }

  dmaStateById(componentId: string): SocDmaState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.dmaState();
  }

  requireDmaStateById(componentId: string): SocDmaState {
    const state: SocDmaState | null = this.dmaStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a DMA engine');
    }
    return state;
  }

  jtagUartStateById(componentId: string): SocJtagUartState | null {
    const entry: MappedSoc | null = this.socById(componentId);
    return entry === null ? null : entry.jtagUartState();
  }

  requireJtagUartStateById(componentId: string): SocJtagUartState {
    const state: SocJtagUartState | null = this.jtagUartStateById(componentId);
    if (state === null) {
      throw new Error('Component "' + componentId + '" is not a JTAG UART');
    }
    return state;
  }

  findPin(label: string): PinBinding | null {
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].label === label) {
        return this.pins[i];
      }
    }
    return null;
  }

  requirePin(label: string): PinBinding {
    const matches: PinBinding[] = this.pinsWithLabel(label);
    if (matches.length === 0) {
      throw new Error('No Pin with label "' + label + '"');
    }
    if (matches.length > 1) {
      throw new Error('Multiple Pins with label "' + label + '"');
    }
    return matches[0];
  }

  pinsWithLabel(label: string): PinBinding[] {
    const out: PinBinding[] = [];
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].label === label) {
        out.push(this.pins[i]);
      }
    }
    return out;
  }

  pinAt(componentIndex: number): PinBinding | null {
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].componentIndex === componentIndex) {
        return this.pins[i];
      }
    }
    return null;
  }

  findProbe(label: string): ProbeBinding | null {
    for (let i: number = 0; i < this.probes.length; i++) {
      if (this.probes[i].label === label) {
        return this.probes[i];
      }
    }
    return null;
  }

  requireProbe(label: string): ProbeBinding {
    const matches: ProbeBinding[] = this.probesWithLabel(label);
    if (matches.length === 0) {
      throw new Error('No Probe with label "' + label + '"');
    }
    if (matches.length > 1) {
      throw new Error('Multiple Probes with label "' + label + '"');
    }
    return matches[0];
  }

  probesWithLabel(label: string): ProbeBinding[] {
    const out: ProbeBinding[] = [];
    for (let i: number = 0; i < this.probes.length; i++) {
      if (this.probes[i].label === label) {
        out.push(this.probes[i]);
      }
    }
    return out;
  }

  probeAt(componentIndex: number): ProbeBinding | null {
    for (let i: number = 0; i < this.probes.length; i++) {
      if (this.probes[i].componentIndex === componentIndex) {
        return this.probes[i];
      }
    }
    return null;
  }

  setPinState(label: string, bits: boolean[]): void {
    this.requirePin(label).setState(bits);
  }

  setPinBit(label: string, bitIndex: number, value: boolean): void {
    this.requirePin(label).setBit(bitIndex, value);
  }

  togglePin(label: string, bitIndex: number = 0): void {
    this.requirePin(label).toggle(bitIndex);
  }

  readProbe(label: string): Value {
    return this.requireProbe(label).value();
  }

  /** Reads the four-state value committed to the probe net by a simulation run. */
  readSimulatedProbe(label: string, result: SimulationResult): Value {
    const probe: ProbeBinding = this.requireProbe(label);
    const component: MappedComponent = this.components[probe.componentIndex];
    const port: MappedPort | null = component.portByUpstream(0);
    if (port === null || port.netId < 0) {
      return Value.unknown(probe.width);
    }
    const value: Value | undefined = result.values.get(port.netId);
    return value === undefined ? Value.unknown(probe.width) : value;
  }
}

/** Entry point: maps a parsed CircCircuit into Simulator inputs. */
class AnnotationNoopEvaluator implements Evaluator {
  evaluate(_node: ComponentNode, _inputs: Value[]): Value[] {
    return [];
  }
}

export class CircuitSimulationMapper {
  static mapCircuit(circuit: CircCircuit): CircuitMappingResult {
    if (circuit === null || circuit === undefined) {
      throw new Error('Circuit to map is missing');
    }
    if (!Array.isArray(circuit.components)) {
      throw new Error('Circuit "' + circuit.name + '" components must be an array');
    }
    if (!Array.isArray(circuit.wires)) {
      throw new Error('Circuit "' + circuit.name + '" wires must be an array');
    }
    const wires: CircWire[] = circuit.wires;
    for (let i: number = 0; i < wires.length; i++) {
      const wire: CircWire = wires[i];
      if (wire === null || wire === undefined || wire.from === null ||
        wire.from === undefined || wire.to === null || wire.to === undefined) {
        throw new Error('Circuit "' + circuit.name + '" wire ' + i + ' is invalid');
      }
      if (!Number.isFinite(wire.from.x) || !Number.isFinite(wire.from.y) ||
        !Number.isFinite(wire.to.x) || !Number.isFinite(wire.to.y)) {
        throw new Error('Circuit "' + circuit.name + '" wire ' + i + ' has non-finite coordinates');
      }
      if (wire.from.x !== wire.to.x && wire.from.y !== wire.to.y) {
        throw new Error('Circuit "' + circuit.name + '" wire ' + i + ' is not orthogonal');
      }
    }

    const pins: PinBinding[] = [];
    const probes: ProbeBinding[] = [];
    const memories: MappedMemory[] = [];
    const ios: MappedIo[] = [];
    const advancedIos: MappedAdvancedIo[] = [];
    const wiringStates: MappedWiringState[] = [];
    const ttls: MappedTtl[] = [];
    const hdlTcls: MappedHdlTcl[] = [];
    const socs: MappedSoc[] = [];
    const built: BuiltComponent[] = new Array<BuiltComponent>(circuit.components.length);
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component === null || component === undefined) {
        throw new Error('Circuit "' + circuit.name + '" component ' + i + ' is missing');
      }
      built[i] = CircuitSimulationMapper.mapComponent(component, i, pins, probes,
        memories, ios, advancedIos, wiringStates, ttls, hdlTcls, socs);
    }

    const flat: FlatPort[] = [];
    const firstFlat: number[] = new Array<number>(built.length);
    for (let i: number = 0; i < built.length; i++) {
      const component: CircComponent = circuit.components[i];
      const b: BuiltComponent = built[i];
      firstFlat[i] = flat.length;
      for (let p: number = 0; p < b.ports.length; p++) {
        const def: PortDef = b.ports[p];
        const point: CircPoint = {
          x: component.loc.x + def.dx,
          y: component.loc.y + def.dy
        };
        flat.push({
          componentIndex: i,
          componentId: 'c' + i,
          componentName: component.name,
          label: b.label,
          def: def,
          point: point,
          netId: -1
        });
      }
    }

    const wireCount: number = wires.length;
    const itemCount: number = wireCount + flat.length;
    const dsu: DisjointSet = new DisjointSet(itemCount);
    for (let i: number = 0; i < wires.length; i++) {
      for (let j: number = i + 1; j < wires.length; j++) {
        const a: CircWire = wires[i];
        const b: CircWire = wires[j];
        if (CircuitSimulationMapper.pointOnWire(a.from, b) ||
          CircuitSimulationMapper.pointOnWire(a.to, b) ||
          CircuitSimulationMapper.pointOnWire(b.from, a) ||
          CircuitSimulationMapper.pointOnWire(b.to, a)) {
          dsu.union(i, j);
        }
      }
    }

    const pointItems: Map<string, number> = new Map<string, number>();
    for (let p: number = 0; p < flat.length; p++) {
      const fp: FlatPort = flat[p];
      const item: number = wireCount + p;
      const point: CircPoint = fp.point;
      for (let w: number = 0; w < wires.length; w++) {
        if (CircuitSimulationMapper.pointOnWire(point, wires[w])) {
          dsu.union(item, w);
        }
      }
      const key: string = point.x + ',' + point.y;
      const previous: number | undefined = pointItems.get(key);
      if (previous === undefined) {
        pointItems.set(key, item);
      } else {
        dsu.union(previous, item);
      }
    }

    const tunnelItems: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < built.length; i++) {
      const label: string | undefined = built[i].tunnelLabel;
      if (label !== undefined && label.length > 0) {
        const item: number = wireCount + firstFlat[i];
        const previous: number | undefined = tunnelItems.get(label);
        if (previous === undefined) {
          tunnelItems.set(label, item);
        } else {
          dsu.union(previous, item);
        }
      }
    }

    const pullRecords: PullRecord[] = [];
    for (let i: number = 0; i < built.length; i++) {
      const kind: PullKind | undefined = built[i].pullKind;
      if (kind !== undefined) {
        pullRecords.push({ item: wireCount + firstFlat[i], kind: kind });
      }
    }

    const rootToCluster: Map<number, number> = new Map<number, number>();
    const clusterRoots: number[] = [];
    const clusterWires: number[][] = [];
    const clusterFlats: number[][] = [];
    for (let item: number = 0; item < itemCount; item++) {
      const root: number = dsu.find(item);
      let clusterId: number | undefined = rootToCluster.get(root);
      if (clusterId === undefined) {
        clusterId = clusterWires.length;
        rootToCluster.set(root, clusterId);
        clusterRoots.push(root);
        clusterWires.push([]);
        clusterFlats.push([]);
      }
      if (item < wireCount) {
        clusterWires[clusterId].push(item);
      } else {
        clusterFlats[clusterId].push(item - wireCount);
      }
    }

    const rootPulls: Map<number, PullAccumulator> = new Map<number, PullAccumulator>();
    for (let i: number = 0; i < pullRecords.length; i++) {
      const record: PullRecord = pullRecords[i];
      const root: number = dsu.find(record.item);
      let acc: PullAccumulator | undefined = rootPulls.get(root);
      if (acc === undefined) {
        acc = new PullAccumulator();
        rootPulls.set(root, acc);
      }
      acc.add(record.kind);
    }

    const netCount: number = clusterWires.length;
    const netWidths: number[] = new Array<number>(netCount);
    const netPoints: Point[][] = new Array<Point[]>(netCount);
    const netDrivers: Endpoint[][] = new Array<Endpoint[]>(netCount);
    const netSinks: Endpoint[][] = new Array<Endpoint[]>(netCount);
    const netHasSplitter: boolean[] = new Array<boolean>(netCount);
    const netPulls: PullConfig[] = new Array<PullConfig>(netCount);
    for (let cid: number = 0; cid < netCount; cid++) {
      const wireIndices: number[] = clusterWires[cid];
      const points: Point[] = [];
      const pointKeys: Set<string> = new Set<string>();
      const pushPoint = (x: number, y: number): void => {
        const key: string = x + ',' + y;
        if (!pointKeys.has(key)) {
          pointKeys.add(key);
          points.push({ x: x, y: y });
        }
      };
      for (let wi: number = 0; wi < wireIndices.length; wi++) {
        const wire: CircWire = wires[wireIndices[wi]];
        pushPoint(wire.from.x, wire.from.y);
        pushPoint(wire.to.x, wire.to.y);
      }
      const drivers: Endpoint[] = [];
      const sinks: Endpoint[] = [];
      let width: number = 0;
      let firstPort: FlatPort | null = null;
      let hasSplitter: boolean = false;
      const flatIndices: number[] = clusterFlats[cid];
      for (let fi: number = 0; fi < flatIndices.length; fi++) {
        const fp: FlatPort = flat[flatIndices[fi]];
        pushPoint(fp.point.x, fp.point.y);
        if (fp.def.width > 0 && !(fp.def.flexibleWidth === true)) {
          if (width === 0) {
            width = fp.def.width;
            firstPort = fp;
          } else if (width !== fp.def.width) {
            const firstDesc: string = firstPort === null ? 'net driver' :
              (firstPort.componentId + '.' + firstPort.def.upstreamIndex);
            throw new Error('Net ' + cid + ' width conflict: port ' +
              firstDesc + ' has width ' + width + ' but port ' +
              fp.componentId + '.' + fp.def.upstreamIndex + ' (' + fp.componentName +
              ' "' + fp.label + '") has width ' + fp.def.width);
          }
        }
        if (!(fp.def.noEndpoint === true) && fp.def.width > 0 && fp.def.nodeIndex >= 0) {
          const endpoint: Endpoint = new Endpoint(fp.componentId, fp.def.nodeIndex);
          if (fp.def.isOutput) {
            drivers.push(endpoint);
          } else {
            sinks.push(endpoint);
          }
          if (fp.def.inoutNodeIndex !== undefined && fp.def.inoutNodeIndex >= 0) {
            drivers.push(new Endpoint(fp.componentId, fp.def.inoutNodeIndex));
          }
          if (built[fp.componentIndex].splitter !== undefined) {
            hasSplitter = true;
          }
        }
      }
      if (width === 0) {
        width = 1;
      }
      const acc: PullAccumulator | undefined = rootPulls.get(clusterRoots[cid]);
      netWidths[cid] = width;
      netPoints[cid] = points;
      netDrivers[cid] = drivers;
      netSinks[cid] = sinks;
      netHasSplitter[cid] = hasSplitter;
      netPulls[cid] = acc === undefined ? new PullConfig() : acc.toConfig();
    }

    const flatNetId: number[] = new Array<number>(flat.length);
    for (let p: number = 0; p < flat.length; p++) {
      const cid: number | undefined = rootToCluster.get(dsu.find(wireCount + p));
      flatNetId[p] = cid === undefined ? -1 : cid;
    }

    const nets: Net[] = new Array<Net>(netCount);
    let anySplitterNet: boolean = false;
    for (let cid: number = 0; cid < netCount; cid++) {
      if (netHasSplitter[cid]) {
        anySplitterNet = true;
      }
    }
    if (!anySplitterNet) {
      for (let cid: number = 0; cid < netCount; cid++) {
        const config: PullConfig = netPulls[cid];
        if (config.hasAny()) {
          nets[cid] = new PulledNet(cid, netWidths[cid], netPoints[cid],
            netDrivers[cid], netSinks[cid], config);
        } else {
          nets[cid] = new Net(cid, netWidths[cid], netPoints[cid],
            netDrivers[cid], netSinks[cid]);
        }
      }
    } else {
      const netBitOffset: number[] = new Array<number>(netCount);
      let totalBits: number = 0;
      for (let cid: number = 0; cid < netCount; cid++) {
        netBitOffset[cid] = totalBits;
        totalBits += netWidths[cid];
      }
      const bitDsu: DisjointSet = new DisjointSet(totalBits);
      for (let i: number = 0; i < built.length; i++) {
        const spec: SplitterSpec | undefined = built[i].splitterSpec;
        if (spec === undefined) {
          continue;
        }
        const base: number = firstFlat[i];
        const mainNet: number = flatNetId[base];
        if (mainNet < 0) {
          continue;
        }
        for (let bit: number = 0; bit < spec.incoming; bit++) {
          const end: number = spec.bitEnd[bit];
          if (end <= 0) {
            continue;
          }
          const branchNet: number = flatNetId[base + end];
          if (branchNet < 0) {
            continue;
          }
          const threadBit: number = spec.bitThread[bit];
          bitDsu.union(netBitOffset[mainNet] + bit,
            netBitOffset[branchNet] + threadBit);
        }
      }

      const splitterOutputKeys: Set<string> = new Set<string>();
      for (let i: number = 0; i < built.length; i++) {
        const spec: SplitterSpec | undefined = built[i].splitterSpec;
        if (spec === undefined) {
          continue;
        }
        for (let end: number = 0; end <= spec.fanout; end++) {
          const nodeIndex: number = spec.inputIndexByEnd[end];
          if (nodeIndex >= 0) {
            splitterOutputKeys.add('c' + i + ':' + nodeIndex);
          }
        }
      }

      const sourcesByThread: DriverBit[][] = new Array<DriverBit[]>(totalBits);
      const pullsByThread: (PullAccumulator | null)[] = new Array<PullAccumulator | null>(totalBits);
      for (let t: number = 0; t < totalBits; t++) {
        sourcesByThread[t] = [];
        pullsByThread[t] = null;
      }
      for (let cid: number = 0; cid < netCount; cid++) {
        const width: number = netWidths[cid];
        const drivers: Endpoint[] = netDrivers[cid];
        for (let d: number = 0; d < drivers.length; d++) {
          const endpoint: Endpoint = drivers[d];
          if (splitterOutputKeys.has(endpoint.key())) {
            continue;
          }
          for (let bit: number = 0; bit < width; bit++) {
            const rep: number = bitDsu.find(netBitOffset[cid] + bit);
            sourcesByThread[rep].push(new DriverBit(endpoint.key(),
              endpoint.componentId, bit));
          }
        }
        const pull: PullConfig = netPulls[cid];
        if (pull.hasAny()) {
          for (let bit: number = 0; bit < width; bit++) {
            const rep: number = bitDsu.find(netBitOffset[cid] + bit);
            let acc: PullAccumulator | null = pullsByThread[rep];
            if (acc === null) {
              acc = new PullAccumulator();
              pullsByThread[rep] = acc;
            }
            acc.merge(pull);
          }
        }
      }
      for (let cid: number = 0; cid < netCount; cid++) {
        const width: number = netWidths[cid];
        if (!netHasSplitter[cid]) {
          const config: PullConfig = netPulls[cid];
          if (config.hasAny()) {
            nets[cid] = new PulledNet(cid, width, netPoints[cid],
              netDrivers[cid], netSinks[cid], config);
          } else {
            nets[cid] = new Net(cid, width, netPoints[cid],
              netDrivers[cid], netSinks[cid]);
          }
          continue;
        }
        const bitSources: DriverBit[][] = new Array<DriverBit[]>(width);
        const bitPulls: PullConfig[] = new Array<PullConfig>(width);
        for (let bit: number = 0; bit < width; bit++) {
          const rep: number = bitDsu.find(netBitOffset[cid] + bit);
          bitSources[bit] = sourcesByThread[rep];
          const acc: PullAccumulator | null = pullsByThread[rep];
          bitPulls[bit] = acc === null ? new PullConfig() : acc.toConfig();
        }
        nets[cid] = new SplitterNet(cid, width, netPoints[cid],
          netDrivers[cid], netSinks[cid], bitSources, bitPulls);
      }
    }

    for (let i: number = 0; i < built.length; i++) {
      const evaluator: SplitterEvaluator | undefined = built[i].splitter;
      if (evaluator === undefined) {
        continue;
      }
      for (let p: number = 0; p < built[i].ports.length; p++) {
        const def: PortDef = built[i].ports[p];
        if (def.width <= 0) {
          continue;
        }
        const flatIndex: number = firstFlat[i] + p;
        const cid: number = flatNetId[flatIndex];
        if (cid >= 0 && netPulls[cid].hasAny()) {
          evaluator.setEndPull(def.upstreamIndex, netPulls[cid]);
        }
      }
    }

    const mappedComponents: MappedComponent[] = new Array<MappedComponent>(built.length);
    let cursor: number = 0;
    for (let i: number = 0; i < built.length; i++) {
      const component: CircComponent = circuit.components[i];
      const b: BuiltComponent = built[i];
      const ports: MappedPort[] = new Array<MappedPort>(b.ports.length);
      for (let p: number = 0; p < b.ports.length; p++) {
        const fp: FlatPort = flat[cursor];
        const netId: number = flatNetId[cursor];
        const portWidth: number = fp.def.flexibleWidth === true && netId >= 0 ?
          nets[netId].width : fp.def.width;
        cursor += 1;
        ports[p] = new MappedPort(
          i, fp.componentId, fp.componentName, fp.label,
          fp.def.upstreamIndex, fp.def.isOutput, fp.def.nodeIndex,
          portWidth, fp.point.x, fp.point.y, netId
        );
      }
      mappedComponents[i] = new MappedComponent(
        i, 'c' + i, component.lib, component.name, b.label, b.node, ports
      );
    }

    return new CircuitMappingResult(nets, mappedComponents, pins, probes,
      memories, ios, advancedIos, wiringStates, ttls, hdlTcls, socs);
  }

  /** Maps a circuit from a project by name; defaults to the main circuit. */
  static mapProject(project: CircProject, circuitName: string = ''): CircuitMappingResult {
    if (project === null || project === undefined) {
      throw new Error('Project to map is missing');
    }
    const name: string = circuitName.length > 0 ? circuitName : project.mainName;
    const circuit: CircCircuit | null = project.circuit(name);
    if (circuit === null) {
      throw new Error('Project has no circuit named "' + name + '"');
    }
    const libMap: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < project.libraries.length; i++) {
      const library: CircLibrary = project.libraries[i];
      const rawDesc: string = library.desc.trim();
      const canonical: string = rawDesc.startsWith('#') ? rawDesc.substring(1) : rawDesc;
      libMap.set(library.name, canonical);
    }
    let sameLibraries: boolean = true;
    const resolvedComponents: CircComponent[] = new Array<CircComponent>(circuit.components.length);
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      const canonical: string | undefined = libMap.get(component.lib);
      if (canonical !== undefined && canonical.length > 0 && canonical !== component.lib) {
        sameLibraries = false;
        resolvedComponents[i] = {
          lib: canonical,
          name: component.name,
          loc: component.loc,
          attributes: component.attributes,
          extraAttributes: component.extraAttributes,
          preservedElements: component.preservedElements,
          parts: component.parts
        };
      } else {
        resolvedComponents[i] = component;
      }
    }
    if (sameLibraries) {
      return CircuitSimulationMapper.mapCircuit(circuit);
    }
    const resolvedCircuit: CircCircuit = {
      name: circuit.name,
      attributes: circuit.attributes,
      components: resolvedComponents,
      wires: circuit.wires,
      extraAttributes: circuit.extraAttributes,
      preservedElements: circuit.preservedElements,
      parts: circuit.parts
    };
    return CircuitSimulationMapper.mapCircuit(resolvedCircuit);
  }

  private static mapComponent(component: CircComponent, index: number,
    pins: PinBinding[], probes: ProbeBinding[], memories: MappedMemory[],
    ios: MappedIo[], advancedIos: MappedAdvancedIo[],
    wiringStates: MappedWiringState[], ttls: MappedTtl[],
    hdlTcls: MappedHdlTcl[], socs: MappedSoc[]): BuiltComponent {
    const name: string = component.name;
    if (name === 'Text' || name === 'Image') {
      // Upstream Base canvas annotations have no simulation ports.
      const annotationNode: ComponentNode = new ComponentNode('c' + index,
        new Array<Port>(0), new Array<Port>(0), new AnnotationNoopEvaluator());
      return {
        node: annotationNode,
        ports: new Array<PortDef>(0),
        label: '',
        pin: null,
        probe: null
      };
    }
    const hdlTclName: string = CircuitSimulationMapper.hdlTclName(name);
    if (hdlTclName.length > 0) {
      return CircuitSimulationMapper.mapHdlTcl(component, index, hdlTcls, hdlTclName);
    }
    const socName: string = CircuitSimulationMapper.socName(name);
    if (socName.length > 0) {
      return CircuitSimulationMapper.mapSoc(component, index, socs, socName);
    }
    if (CircuitSimulationMapper.isTtlComponent(component)) {
      return CircuitSimulationMapper.mapTtl(component, index, ttls);
    }
    if (CircuitSimulationMapper.fpName(name).length > 0) {
      return CircuitSimulationMapper.mapFloatingPoint(component, index);
    }
    if (CircuitSimulationMapper.memoryName(name).length > 0) {
      return CircuitSimulationMapper.mapMemory(component, index, memories);
    }
    if (CircuitSimulationMapper.ioName(name).length > 0) {
      return CircuitSimulationMapper.mapIo(component, index, ios);
    }
    if (CircuitSimulationMapper.wiringStateName(name).length > 0) {
      return CircuitSimulationMapper.mapWiringState(component, index, wiringStates);
    }
    if (CircuitSimulationMapper.advancedIoName(name).length > 0 ||
      (name === 'PLA' && (component.lib === 'Input/Output-Extra' ||
        CircuitSimulationMapper.isAdvancedPla(component)))) {
      return CircuitSimulationMapper.mapAdvancedIo(component, index, advancedIos);
    }
    if (name === 'Pin') {
      return CircuitSimulationMapper.mapPin(component, index, pins);
    }
    if (name === 'Probe') {
      return CircuitSimulationMapper.mapProbe(component, index, probes);
    }
    if (name === 'Power' || name === 'Ground' || name === 'Constant') {
      return CircuitSimulationMapper.mapConstantSource(component, index);
    }
    if (name === 'NOT Gate') {
      return CircuitSimulationMapper.mapNotGate(component, index);
    }
    if (name === 'AND Gate' || name === 'OR Gate' || name === 'XOR Gate' ||
      name === 'NAND Gate' || name === 'NOR Gate') {
      return CircuitSimulationMapper.mapGate(component, index);
    }
    if (name === 'XNOR Gate' || name === 'Odd Parity' || name === 'Even Parity') {
      return CircuitSimulationMapper.mapParityGate(component, index);
    }
    if (name === 'PLA') {
      return CircuitSimulationMapper.mapPla(component, index);
    }
    if (name === 'Buffer') {
      return CircuitSimulationMapper.mapBuffer(component, index);
    }
    if (name === 'Controlled Buffer' || name === 'Controlled Inverter') {
      return CircuitSimulationMapper.mapControlledBuffer(component, index);
    }
    if (name === 'Multiplexer') {
      return CircuitSimulationMapper.mapMux(component, index);
    }
    if (name === 'Demultiplexer') {
      return CircuitSimulationMapper.mapDemux(component, index);
    }
    if (name === 'Decoder') {
      return CircuitSimulationMapper.mapDecoder(component, index);
    }
    if (name === 'Priority Encoder' || name === 'BitSelector' || name === 'Bit Selector') {
      return CircuitSimulationMapper.mapExtendedPlexer(component, index);
    }
    if (name === 'Adder' || name === 'Subtractor') {
      return CircuitSimulationMapper.mapArithmetic(component, index);
    }
    if (name === 'Multiplier' || name === 'Divider' || name === 'Negator' ||
      name === 'Exponentiator' || name === 'Square Root' || name === 'Absolute' ||
      name === 'Comparator' || name === 'Minimum and Maximum' || name === 'Shifter' ||
      name === 'Bit Adder' || name === 'Bit Finder') {
      return CircuitSimulationMapper.mapRemainingArithmetic(component, index);
    }
    if (name === 'Splitter') {
      return CircuitSimulationMapper.mapSplitter(component, index);
    }
    if (name === 'Tunnel') {
      return CircuitSimulationMapper.mapTunnel(component, index);
    }
    if (name === 'Pull Resistor') {
      return CircuitSimulationMapper.mapPullResistor(component, index);
    }
    if (name === 'Bit Extender') {
      return CircuitSimulationMapper.mapBitExtender(component, index);
    }
    throw CircuitSimulationMapper.componentError(component, index,
      'unsupported component "' + name + '"');
  }

  private static mapPin(component: CircComponent, index: number,
    pins: PinBinding[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    CircuitSimulationMapper.checkKnownAttributes(component,
      ['facing', 'width', 'output', 'type', 'tristate', 'behavior', 'pull',
        'label', 'labelloc', 'labelfont', 'radix', 'appearance', 'initial'], ctx);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;

    let output: boolean = false;
    const typeRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'type');
    if (typeRaw !== undefined) {
      const typeValue: string = typeRaw.trim().toLowerCase();
      if (typeValue === 'output') {
        output = true;
      } else if (typeValue === 'input') {
        output = false;
      } else {
        throw new Error(ctx + ': invalid Pin type "' + typeRaw + '"');
      }
    } else if (CircuitSimulationMapper.readAttr(component, 'output') !== undefined) {
      output = CircuitSimulationMapper.readBool(component, 'output', false, ctx);
    }

    let tristate: boolean = false;
    const behaviorRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'behavior');
    if (behaviorRaw !== undefined) {
      const behavior: string = behaviorRaw.trim().toLowerCase();
      if (behavior === 'tristate') {
        tristate = true;
      } else if (behavior === 'simple' || behavior === 'pullup' ||
        behavior === 'pulldown') {
        tristate = false;
      } else {
        throw new Error(ctx + ': invalid Pin behavior "' + behaviorRaw + '"');
      }
    } else if (CircuitSimulationMapper.readAttr(component, 'pull') !== undefined) {
      const pullRaw: string = CircuitSimulationMapper.readAttr(component, 'pull') as string;
      const pullValue: string = pullRaw.trim().toLowerCase();
      if (pullValue === 'up' || pullValue === 'down') {
        tristate = false;
      } else {
        throw new Error(ctx + ': invalid Pin pull "' + pullRaw + '"');
      }
    } else if (CircuitSimulationMapper.readAttr(component, 'tristate') !== undefined) {
      tristate = CircuitSimulationMapper.readBool(component, 'tristate', false, ctx);
    }
    if (output) {
      tristate = false;
    }

    const state: boolean[] = new Array<boolean>(width);
    if (output) {
      for (let i: number = 0; i < width; i++) {
        state[i] = false;
      }
    } else {
      const initialRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'initial');
      const bits: boolean[] = CircuitSimulationMapper.parseValueBits(
        initialRaw === undefined ? '0' : initialRaw, width, ctx + ' initial');
      for (let i: number = 0; i < width; i++) {
        state[i] = bits[i];
      }
    }

    const node: ComponentNode = output ?
      StandardComponents.probe(id, width, state) :
      StandardComponents.inputPin(id, width, state);
    const binding: PinBinding = new PinBinding(index, id, label, width, output, tristate, state);
    pins.push(binding);
    const ports: PortDef[] = new Array<PortDef>(1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: !output,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    return { node: node, ports: ports, label: label, pin: binding, probe: null };
  }

  private static mapProbe(component: CircComponent, index: number,
    probes: ProbeBinding[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    CircuitSimulationMapper.checkKnownAttributes(component,
      ['facing', 'width', 'label', 'labelloc', 'labelfont', 'radix', 'appearance'],
      ctx);
    CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const hasWidth: boolean = CircuitSimulationMapper.readAttr(component, 'width') !== undefined;
    const width: number = hasWidth ?
      CircuitSimulationMapper.readWidth(component, 1, ctx) : 1;
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const state: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      state[i] = false;
    }
    const node: ComponentNode = StandardComponents.probe(id, width, state);
    const binding: ProbeBinding = new ProbeBinding(index, id, label, width, state);
    probes.push(binding);
    const ports: PortDef[] = new Array<PortDef>(1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: false,
      nodeIndex: 0,
      width: hasWidth ? width : 0,
      dx: 0,
      dy: 0,
      flexibleWidth: !hasWidth
    };
    return { node: node, ports: ports, label: label, pin: null, probe: binding };
  }

  private static mapConstantSource(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    const allowed: string[] = name === 'Constant' ?
      ['facing', 'width', 'value'] : ['facing', 'width'];
    CircuitSimulationMapper.checkKnownAttributes(component, allowed, ctx);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    CircuitSimulationMapper.readFacing(component,
      name === 'Power' ? 'north' : (name === 'Ground' ? 'south' : 'east'), ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const state: boolean[] = new Array<boolean>(width);
    if (name === 'Power') {
      for (let i: number = 0; i < width; i++) {
        state[i] = true;
      }
    } else if (name === 'Ground') {
      for (let i: number = 0; i < width; i++) {
        state[i] = false;
      }
    } else {
      const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'value');
      if (raw === undefined) {
        for (let i: number = 0; i < width; i++) {
          state[i] = true;
        }
      } else {
        const bits: boolean[] = CircuitSimulationMapper.parseValueBits(raw, width, ctx + ' value');
        for (let i: number = 0; i < width; i++) {
          state[i] = bits[i];
        }
      }
    }
    const node: ComponentNode = StandardComponents.constant(id, width, state);
    const ports: PortDef[] = new Array<PortDef>(1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapNotGate(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const size: number = CircuitSimulationMapper.readNotSize(component, ctx);
    CircuitSimulationMapper.checkGateOutput(component, ctx);
    const dx: number = size === 20 ? -20 : -30;
    const input: CircPoint = CircuitSimulationMapper.translateFacing(0, 0, facing, dx, 0);
    const node: ComponentNode = StandardComponents.not(id, width);
    const ports: PortDef[] = new Array<PortDef>(2);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    ports[1] = {
      upstreamIndex: 1,
      isOutput: false,
      nodeIndex: 0,
      width: width,
      dx: input.x,
      dy: input.y
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapGate(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const name: string = component.name;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const size: number = CircuitSimulationMapper.readGateSize(component, ctx);
    let inputs: number = 2;
    const inputsRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'inputs');
    if (inputsRaw !== undefined) {
      inputs = CircuitSimulationMapper.parseInt(inputsRaw, ctx + ' inputs');
      if (inputs < 2 || inputs > MAX_GATE_INPUTS) {
        throw new Error(ctx + ': gate inputs must be in 2..' + MAX_GATE_INPUTS);
      }
    }
    CircuitSimulationMapper.checkGateOutput(component, ctx);
    const negatedInputs: boolean[] = CircuitSimulationMapper.readNegatedInputs(
      component, inputs, ctx);
    const isXor: boolean = name === 'XOR Gate';
    const bonusWidth: number = isXor ? 10 : 0;
    const negateOutput: boolean = name === 'NAND Gate' || name === 'NOR Gate';
    let xorOdd: boolean = false;
    if (isXor) {
      const xorRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'xor');
      if (xorRaw !== undefined) {
        const xorValue: string = xorRaw.trim().toLowerCase();
        if (xorValue !== '1' && xorValue !== 'odd') {
          throw new Error(ctx + ': invalid XOR behavior "' + xorRaw + '"');
        }
        xorOdd = xorValue === 'odd';
      }
    }

    let node: ComponentNode;
    if (name === 'AND Gate') {
      node = StandardComponents.and(id, width, inputs, MIN_DELAY, negatedInputs);
    } else if (name === 'OR Gate') {
      node = StandardComponents.or(id, width, inputs, MIN_DELAY, negatedInputs);
    } else if (name === 'XOR Gate') {
      if (xorOdd) {
        node = StandardComponents.xor(id, width, inputs, MIN_DELAY, negatedInputs);
      } else {
        const inputPorts: Port[] = new Array<Port>(inputs);
        for (let i: number = 0; i < inputs; i++) {
          inputPorts[i] = new Port(width);
        }
        node = new ComponentNode(id, inputPorts, [new Port(width)],
          new ExactlyOneEvaluator(negatedInputs));
      }
    } else if (name === 'NAND Gate') {
      node = StandardComponents.nand(id, width, inputs, MIN_DELAY, negatedInputs);
    } else {
      node = StandardComponents.nor(id, width, inputs, MIN_DELAY, negatedInputs);
    }

    const ports: PortDef[] = new Array<PortDef>(inputs + 1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    for (let i: number = 0; i < inputs; i++) {
      const off: CircPoint = CircuitSimulationMapper.gateInputOffset(
        inputs, i, size, facing, bonusWidth, negateOutput, negatedInputs[i]);
      ports[i + 1] = {
        upstreamIndex: i + 1,
        isOutput: false,
        nodeIndex: i,
        width: width,
        dx: off.x,
        dy: off.y
      };
    }
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapParityGate(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    const isXnor: boolean = name === 'XNOR Gate';
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const size: number = CircuitSimulationMapper.readGateSize(component, ctx);
    const inputs: number = CircuitSimulationMapper.readGateInputs(component, ctx);
    const allowed: string[] = isXnor ?
      ['width', 'facing', 'size', 'inputs', 'label', 'labelFont', 'out', 'xor'] :
      ['width', 'facing', 'size', 'inputs', 'label', 'labelFont', 'out'];
    CircuitSimulationMapper.checkAllowedAttributes(component, allowed, inputs, ctx);
    const negatedInputs: boolean[] = CircuitSimulationMapper.readNegatedInputs(
      component, inputs, ctx);
    const pull: PullMode = CircuitSimulationMapper.readGateOutput(component, ctx);
    let oddParity: boolean = false;
    if (isXnor) {
      const xorRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'xor');
      if (xorRaw !== undefined) {
        const xorValue: string = xorRaw.trim().toLowerCase();
        if (xorValue !== '1' && xorValue !== 'odd') {
          throw new Error(ctx + ': invalid XOR behavior "' + xorRaw + '"');
        }
        oddParity = xorValue === 'odd';
      }
    }

    let node: ComponentNode;
    if (isXnor) {
      node = StandardComponents.xnor(id, width, inputs, oddParity, MIN_DELAY, pull,
        negatedInputs);
    } else if (name === 'Odd Parity') {
      node = StandardComponents.oddParity(id, width, inputs, MIN_DELAY, pull, negatedInputs);
    } else {
      node = StandardComponents.evenParity(id, width, inputs, MIN_DELAY, pull, negatedInputs);
    }

    const bonusWidth: number = isXnor ? 10 : 0;
    const negateOutput: boolean = isXnor;
    const ports: PortDef[] = new Array<PortDef>(inputs + 1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    for (let i: number = 0; i < inputs; i++) {
      const off: CircPoint = CircuitSimulationMapper.gateInputOffset(
        inputs, i, size, facing, bonusWidth, negateOutput, negatedInputs[i]);
      ports[i + 1] = {
        upstreamIndex: i + 1,
        isOutput: false,
        nodeIndex: i,
        width: width,
        dx: off.x,
        dy: off.y
      };
    }
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapPla(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const inWidth: number = CircuitSimulationMapper.readPlaWidth(component, 'in_width', ctx);
    const outWidth: number = CircuitSimulationMapper.readPlaWidth(component, 'out_width', ctx);
    const allowed: string[] = [
      'facing', 'in_width', 'out_width', 'table', 'label', 'labelFont',
      'label_loc', 'labelloc'
    ];
    CircuitSimulationMapper.checkAllowedAttributes(component, allowed, 0, ctx);
    const tableRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'table');
    const rows: PlaRow[] = CircuitSimulationMapper.parsePlaRows(
      tableRaw === undefined ? '' : tableRaw, inWidth, outWidth, ctx);
    const node: ComponentNode = StandardComponents.pla(id, inWidth, outWidth, rows);
    const out: CircPoint = CircuitSimulationMapper.translateFacing(0, 0, facing, 50, 0);
    const ports: PortDef[] = new Array<PortDef>(2);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: false,
      nodeIndex: 0,
      width: inWidth,
      dx: 0,
      dy: 0
    };
    ports[1] = {
      upstreamIndex: 1,
      isOutput: true,
      nodeIndex: 0,
      width: outWidth,
      dx: out.x,
      dy: out.y
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static readPlaWidth(component: CircComponent, name: string, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, name);
    if (raw === undefined) {
      return 2;
    }
    let text: string = raw.trim();
    if (text.startsWith('/')) {
      text = text.substring(1);
    }
    const width: number = CircuitSimulationMapper.parseInt(text, ctx + ' ' + name);
    if (width < 1 || width > MAX_WIDTH) {
      throw new Error(ctx + ': PLA ' + name + ' must be in 1..' + MAX_WIDTH);
    }
    return width;
  }

  private static stripPlaSeparators(line: string): string {
    return line.replace(/[|\s]/g, '').trim();
  }

  private static checkPlaChars(bits: string, name: string, ctx: string, rowNumber: number): void {
    for (let i: number = 0; i < bits.length; i++) {
      const ch: string = bits.charAt(i);
      if (ch !== '0' && ch !== '1' && ch !== 'x') {
        throw new Error(ctx + ': invalid PLA table row ' + rowNumber +
          ' ' + name + ' bit "' + ch + '"');
      }
    }
  }

  private static parsePlaRows(text: string, inWidth: number, outWidth: number,
    ctx: string): PlaRow[] {
    const rows: PlaRow[] = [];
    const lines: string[] = text.split('\n');
    for (let lineIndex: number = 0; lineIndex < lines.length; lineIndex++) {
      const line: string = lines[lineIndex];
      const hash: number = line.indexOf('#');
      const io: string = (hash >= 0 ? line.substring(0, hash) : line).trim();
      if (io.length === 0) {
        continue;
      }
      let inBits: string = '';
      let outBits: string = '';
      if (/^[01x]+\s+[01]+$/.test(io)) {
        const sep: number = io.indexOf(' ');
        if (sep < 0) {
          continue;
        }
        inBits = io.substring(0, sep).trim();
        outBits = io.substring(sep + 1).trim();
      } else if (io.indexOf('||') >= 0) {
        const sep: number = io.indexOf('||');
        inBits = CircuitSimulationMapper.stripPlaSeparators(io.substring(0, sep));
        outBits = CircuitSimulationMapper.stripPlaSeparators(io.substring(sep + 1));
      } else {
        throw new Error(ctx + ': invalid PLA table row ' + (lineIndex + 1) +
          ' "' + line.trim() + '"');
      }
      if (inBits.length === 0 && outBits.length === 0) {
        continue;
      }
      const rowNumber: number = lineIndex + 1;
      CircuitSimulationMapper.checkPlaChars(inBits, 'input', ctx, rowNumber);
      CircuitSimulationMapper.checkPlaChars(outBits, 'output', ctx, rowNumber);
      if (inBits.length !== inWidth) {
        throw new Error(ctx + ': PLA table row ' + rowNumber + ' has ' +
          inBits.length + ' input bits but in_width is ' + inWidth);
      }
      if (outBits.length !== outWidth) {
        throw new Error(ctx + ': PLA table row ' + rowNumber + ' has ' +
          outBits.length + ' output bits but out_width is ' + outWidth);
      }
      rows.push(new PlaRow(inBits, outBits));
    }
    return rows;
  }

  private static mapBuffer(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    CircuitSimulationMapper.checkAllowedAttributes(component,
      ['width', 'facing', 'label', 'labelFont', 'out'], 0, ctx);
    const pull: PullMode = CircuitSimulationMapper.readGateOutput(component, ctx);
    const node: ComponentNode = StandardComponents.buffer(id, width, MIN_DELAY, pull);
    const input: CircPoint = CircuitSimulationMapper.translateFacing(0, 0, facing, -20, 0);
    const ports: PortDef[] = new Array<PortDef>(2);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    ports[1] = {
      upstreamIndex: 1,
      isOutput: false,
      nodeIndex: 0,
      width: width,
      dx: input.x,
      dy: input.y
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapControlledBuffer(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    const isInverter: boolean = name === 'Controlled Inverter';
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const controlRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'control');
    let control: string = 'right';
    if (controlRaw !== undefined) {
      control = controlRaw.trim().toLowerCase();
      if (control !== 'right' && control !== 'left') {
        throw new Error(ctx + ': invalid control option "' + controlRaw + '"');
      }
    }
    let size: number = 30;
    if (isInverter) {
      size = CircuitSimulationMapper.readNotSize(component, ctx);
    }
    const allowed: string[] = isInverter ?
      ['width', 'facing', 'size', 'control', 'label', 'labelFont'] :
      ['width', 'facing', 'control', 'label', 'labelFont'];
    CircuitSimulationMapper.checkAllowedAttributes(component, allowed, 0, ctx);

    const bodyWidth: number = isInverter && size !== 20 ? 30 : 20;
    const d: number = bodyWidth - 20;
    const dataOff: CircPoint = CircuitSimulationMapper.translateFacing(
      0, 0, facing, -(20 + d), 0);
    const rightOffset: number = control === 'left' ? 10 : -10;
    const controlOff: CircPoint = CircuitSimulationMapper.translateFacing(
      0, 0, facing, -(10 + d), -rightOffset);

    const node: ComponentNode = StandardComponents.controlledBuffer(id, width, isInverter);
    const ports: PortDef[] = new Array<PortDef>(3);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    ports[1] = {
      upstreamIndex: 1,
      isOutput: false,
      nodeIndex: 0,
      width: width,
      dx: dataOff.x,
      dy: dataOff.y
    };
    ports[2] = {
      upstreamIndex: 2,
      isOutput: false,
      nodeIndex: 1,
      width: 1,
      dx: controlOff.x,
      dy: controlOff.y
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapMux(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const selectWidth: number = CircuitSimulationMapper.readSelectWidth(component, ctx);
    const selloc: string = CircuitSimulationMapper.readSelectLoc(component, ctx);
    const size: number = CircuitSimulationMapper.readPlexerSize(component, 40, ctx);
    const disabledZero: boolean = CircuitSimulationMapper.checkPlexerDisabled(component, true, ctx);
    const enable: boolean = CircuitSimulationMapper.readBool(component, 'enable', false, ctx);
    const inputs: number = 1 << selectWidth;
    if (inputs > MAX_WIDTH) {
      throw new Error(ctx + ': Multiplexer has too many inputs');
    }
    const wide: boolean = size === 40;
    const botLeft: boolean = selloc === 'bl';
    const selMult: number = botLeft ? 1 : -1;
    const places: PortPlace[] = new Array<PortPlace>(inputs + 3);
    let selX: number = 0;
    let selY: number = 0;
    if (inputs === 2) {
      const w: number = size === 20 ? 20 : 30;
      const s: number = size === 20 ? 10 : 20;
      if (facing === 'west') {
        places[0] = { x: w, y: -10 };
        places[1] = { x: w, y: 10 };
        selX = s;
        selY = selMult * 20;
      } else if (facing === 'north') {
        places[0] = { x: -10, y: w };
        places[1] = { x: 10, y: w };
        selX = selMult * -20;
        selY = s;
      } else if (facing === 'south') {
        places[0] = { x: -10, y: -w };
        places[1] = { x: 10, y: -w };
        selX = selMult * -20;
        selY = -s;
      } else {
        places[0] = { x: -w, y: -10 };
        places[1] = { x: -w, y: 10 };
        selX = -s;
        selY = selMult * 20;
      }
    } else {
      const w: number = size === 20 ? 20 : 40;
      const s: number = size === 20 ? 10 : 20;
      let dx: number = -Math.floor(inputs / 2) * 10;
      let ddx: number = 10;
      let dy: number = -Math.floor(inputs / 2) * 10;
      let ddy: number = 10;
      if (facing === 'west') {
        dx = w;
        ddx = 0;
        selX = s;
        selY = selMult * (dy + 10 * inputs);
      } else if (facing === 'north') {
        dy = w;
        ddy = 0;
        selX = selMult * dx;
        selY = s;
      } else if (facing === 'south') {
        dy = -w;
        ddy = 0;
        selX = selMult * dx;
        selY = -s;
      } else {
        dx = -w;
        ddx = 0;
        selX = -s;
        selY = selMult * (dy + 10 * inputs);
      }
      for (let i: number = 0; i < inputs; i++) {
        places[i] = { x: dx, y: dy };
        dx += ddx;
        dy += ddy;
      }
    }
    const vertical: boolean = facing !== 'north' && facing !== 'south';
    if (!wide && !vertical && botLeft && inputs > 2) {
      selX -= 10;
    } else if (!wide && vertical && !botLeft && inputs > 2) {
      selY -= 10;
    }
    places[inputs] = { x: selX, y: selY };
    places[inputs + 1] = { x: 0, y: 0 };

    let node: ComponentNode;
    if (enable) {
      const inputPorts: Port[] = new Array<Port>(inputs + 2);
      for (let i: number = 0; i < inputs; i++) {
        inputPorts[i] = new Port(width);
      }
      inputPorts[inputs] = new Port(selectWidth);
      inputPorts[inputs + 1] = new Port(1);
      node = new ComponentNode(id, inputPorts, [new Port(width)],
        new EnabledMuxEvaluator(width, inputs, disabledZero));
    } else {
      const inputPorts: Port[] = new Array<Port>(inputs + 1);
      for (let i: number = 0; i < inputs; i++) {
        inputPorts[i] = new Port(width);
      }
      inputPorts[inputs] = new Port(selectWidth);
      node = new ComponentNode(id, inputPorts, [new Port(width)],
        new PlainMuxEvaluator(width, inputs));
    }
    const ports: PortDef[] = new Array<PortDef>(enable ? inputs + 3 : inputs + 2);
    for (let i: number = 0; i < inputs; i++) {
      ports[i] = {
        upstreamIndex: i,
        isOutput: false,
        nodeIndex: i,
        width: width,
        dx: places[i].x,
        dy: places[i].y
      };
    }
    ports[inputs] = {
      upstreamIndex: inputs,
      isOutput: false,
      nodeIndex: inputs,
      width: selectWidth,
      dx: places[inputs].x,
      dy: places[inputs].y
    };
    ports[inputs + 1] = {
      upstreamIndex: inputs + 1,
      isOutput: true,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    if (enable) {
      const enablePoint: CircPoint = CircuitSimulationMapper.translateFacing(
        selX, selY, facing, 10, 0);
      ports[inputs + 2] = {
        upstreamIndex: inputs + 2,
        isOutput: false,
        nodeIndex: inputs + 1,
        width: 1,
        dx: enablePoint.x,
        dy: enablePoint.y
      };
    }
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapDemux(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const selectWidth: number = CircuitSimulationMapper.readSelectWidth(component, ctx);
    const selloc: string = CircuitSimulationMapper.readSelectLoc(component, ctx);
    const disabledZero: boolean = CircuitSimulationMapper.checkPlexerDisabled(component, true, ctx);
    const enable: boolean = CircuitSimulationMapper.readBool(component, 'enable', false, ctx);
    const tristate: boolean = CircuitSimulationMapper.readBool(component, 'tristate', false, ctx);
    const outputs: number = 1 << selectWidth;
    if (outputs > MAX_WIDTH) {
      throw new Error(ctx + ': Demultiplexer has too many outputs');
    }
    const selMult: number = selloc === 'bl' ? 1 : -1;
    const places: PortPlace[] = new Array<PortPlace>(outputs + 3);
    let selX: number = 0;
    let selY: number = 0;
    if (outputs === 2) {
      if (facing === 'west') {
        places[0] = { x: -30, y: -10 };
        places[1] = { x: -30, y: 10 };
        selX = -20;
        selY = selMult * 20;
      } else if (facing === 'north') {
        places[0] = { x: -10, y: -30 };
        places[1] = { x: 10, y: -30 };
        selX = selMult * -20;
        selY = -20;
      } else if (facing === 'south') {
        places[0] = { x: -10, y: 30 };
        places[1] = { x: 10, y: 30 };
        selX = selMult * -20;
        selY = 20;
      } else {
        places[0] = { x: 30, y: -10 };
        places[1] = { x: 30, y: 10 };
        selX = 20;
        selY = selMult * 20;
      }
    } else {
      let dx: number = -Math.floor(outputs / 2) * 10;
      let ddx: number = 10;
      let dy: number = dx;
      let ddy: number = 10;
      if (facing === 'west') {
        dx = -40;
        ddx = 0;
        selX = -20;
        selY = selMult * (dy + 10 * outputs);
      } else if (facing === 'north') {
        dy = -40;
        ddy = 0;
        selX = selMult * dx;
        selY = -20;
      } else if (facing === 'south') {
        dy = 40;
        ddy = 0;
        selX = selMult * dx;
        selY = 20;
      } else {
        dx = 40;
        ddx = 0;
        selX = 20;
        selY = selMult * (dy + 10 * outputs);
      }
      for (let i: number = 0; i < outputs; i++) {
        places[i] = { x: dx, y: dy };
        dx += ddx;
        dy += ddy;
      }
    }
    places[outputs] = { x: selX, y: selY };
    places[outputs + 1] = { x: 0, y: 0 };

    let node: ComponentNode;
    const outputPorts: Port[] = new Array<Port>(outputs);
    for (let i: number = 0; i < outputs; i++) {
      outputPorts[i] = new Port(width);
    }
    if (enable) {
      const inputPorts: Port[] = [new Port(width), new Port(selectWidth), new Port(1)];
      node = new ComponentNode(id, inputPorts, outputPorts,
        new EnabledDemuxEvaluator(width, outputs, disabledZero, tristate));
    } else {
      const inputPorts: Port[] = [new Port(width), new Port(selectWidth)];
      node = new ComponentNode(id, inputPorts, outputPorts,
        new PlainDemuxEvaluator(width, outputs, tristate));
    }
    const ports: PortDef[] = new Array<PortDef>(enable ? outputs + 3 : outputs + 2);
    for (let i: number = 0; i < outputs; i++) {
      ports[i] = {
        upstreamIndex: i,
        isOutput: true,
        nodeIndex: i,
        width: width,
        dx: places[i].x,
        dy: places[i].y
      };
    }
    ports[outputs] = {
      upstreamIndex: outputs,
      isOutput: false,
      nodeIndex: 1,
      width: selectWidth,
      dx: places[outputs].x,
      dy: places[outputs].y
    };
    ports[outputs + 1] = {
      upstreamIndex: outputs + 1,
      isOutput: false,
      nodeIndex: 0,
      width: width,
      dx: 0,
      dy: 0
    };
    if (enable) {
      const enablePoint: CircPoint = CircuitSimulationMapper.translateFacing(
        selX, selY, facing, -10, 0);
      ports[outputs + 2] = {
        upstreamIndex: outputs + 2,
        isOutput: false,
        nodeIndex: 2,
        width: 1,
        dx: enablePoint.x,
        dy: enablePoint.y
      };
    }
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapDecoder(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const selectWidth: number = CircuitSimulationMapper.readSelectWidth(component, ctx);
    const selloc: string = CircuitSimulationMapper.readSelectLoc(component, ctx);
    const disabledZero: boolean = CircuitSimulationMapper.checkPlexerDisabled(component, true, ctx);
    const enable: boolean = CircuitSimulationMapper.readBool(component, 'enable', true, ctx);
    const outputs: number = 1 << selectWidth;
    if (outputs > MAX_WIDTH) {
      throw new Error(ctx + ': Decoder has too many outputs');
    }
    const places: PortPlace[] = new Array<PortPlace>(outputs + (enable ? 2 : 1));
    if (outputs === 2) {
      if (facing === 'north' || facing === 'south') {
        const y: number = facing === 'north' ? -10 : 10;
        if (selloc === 'tr') {
          places[0] = { x: -30, y: y };
          places[1] = { x: -10, y: y };
        } else {
          places[0] = { x: 10, y: y };
          places[1] = { x: 30, y: y };
        }
      } else {
        const x: number = facing === 'west' ? -10 : 10;
        if (selloc === 'tr') {
          places[0] = { x: x, y: 10 };
          places[1] = { x: x, y: 30 };
        } else {
          places[0] = { x: x, y: -30 };
          places[1] = { x: x, y: -10 };
        }
      }
    } else {
      let dx: number;
      let ddx: number;
      let dy: number;
      let ddy: number;
      if (facing === 'north' || facing === 'south') {
        dy = facing === 'north' ? -20 : 20;
        ddy = 0;
        dx = selloc === 'tr' ? -10 * outputs : 0;
        ddx = 10;
      } else {
        dx = facing === 'west' ? -20 : 20;
        ddx = 0;
        dy = selloc === 'tr' ? 0 : -10 * outputs;
        ddy = 10;
      }
      for (let i: number = 0; i < outputs; i++) {
        places[i] = { x: dx, y: dy };
        dx += ddx;
        dy += ddy;
      }
    }
    const selPlace: PortPlace = { x: 0, y: 0 };
    const enPlace: CircPoint = CircuitSimulationMapper.translateFacing(0, 0, facing, -10, 0);

    let node: ComponentNode;
    if (!enable) {
      const inPorts: Port[] = new Array<Port>(1);
      inPorts[0] = new Port(selectWidth);
      const outPorts: Port[] = new Array<Port>(outputs);
      for (let i: number = 0; i < outputs; i++) {
        outPorts[i] = new Port(1);
      }
      node = new ComponentNode(id, inPorts, outPorts,
        new PlainDecoderEvaluator(outputs, CircuitSimulationMapper.readBool(component, 'tristate', false, ctx)));
    } else {
      const inPorts: Port[] = new Array<Port>(2);
      inPorts[0] = new Port(selectWidth);
      inPorts[1] = new Port(1);
      const outPorts: Port[] = new Array<Port>(outputs);
      for (let i: number = 0; i < outputs; i++) {
        outPorts[i] = new Port(1);
      }
      node = new ComponentNode(id, inPorts, outPorts,
        new EnabledDecoderEvaluator(outputs, disabledZero,
          CircuitSimulationMapper.readBool(component, 'tristate', false, ctx)));
    }

    const ports: PortDef[] = new Array<PortDef>(outputs + (enable ? 2 : 1));
    for (let i: number = 0; i < outputs; i++) {
      ports[i] = {
        upstreamIndex: i,
        isOutput: true,
        nodeIndex: i,
        width: 1,
        dx: places[i].x,
        dy: places[i].y
      };
    }
    ports[outputs] = {
      upstreamIndex: outputs,
      isOutput: false,
      nodeIndex: 0,
      width: selectWidth,
      dx: selPlace.x,
      dy: selPlace.y
    };
    if (enable) {
      ports[outputs + 1] = {
        upstreamIndex: outputs + 1,
        isOutput: false,
        nodeIndex: 1,
        width: 1,
        dx: enPlace.x,
        dy: enPlace.y
      };
    }
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapExtendedPlexer(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    const priority: boolean = component.name === 'Priority Encoder';
    const kind: string = priority ? 'Priority Encoder' : 'BitSelector';
    const allowed: string[] = priority ? ['facing', 'select', 'disabled'] :
      ['facing', 'select_loc', 'width', 'group'];
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      if (allowed.indexOf(keys[i]) < 0) {
        throw new Error(ctx + ': unknown attribute "' + keys[i] + '"');
      }
    }
    let config: PlexerConfig;
    let selectLoc: string = 'bl';
    if (priority) {
      const selectRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'select');
      const select: number = selectRaw === undefined ? 3 :
        CircuitSimulationMapper.parseInt(selectRaw, ctx + ' select');
      if (select < 1 || select > 5) {
        throw new Error(ctx + ': Priority Encoder select must be in 1..5');
      }
      const disabledRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'disabled');
      const disabled: string = disabledRaw === undefined ? '0' : disabledRaw.trim().toUpperCase();
      if (disabled !== '0' && disabled !== 'Z') {
        throw new Error(ctx + ': invalid disabled value "' + disabledRaw + '"');
      }
      config = { id: id, kind: kind, select: select, disabled: disabled };
    } else {
      const width: number = CircuitSimulationMapper.readWidth(component, 8, ctx);
      const groupRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'group');
      const group: number = groupRaw === undefined ? 1 :
        CircuitSimulationMapper.parseInt(groupRaw, ctx + ' group');
      if (group < 1 || group > MAX_WIDTH) {
        throw new Error(ctx + ': group must be in 1..' + MAX_WIDTH);
      }
      selectLoc = CircuitSimulationMapper.readSelectLoc(component, ctx);
      config = { id: id, kind: kind, width: width, group: group, selectLoc: selectLoc };
    }
    const definition: PlexerDefinition = createPlexerComponent(config);
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const finalSelectLoc: string = selectLoc === 'tr' ? 'tr' : 'bl';
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: PlexerPort = definition.ports[i];
      let point: CircPoint = CircuitSimulationMapper.rotatePlexerOffset(facing, port.dx, port.dy);
      if (!priority && port.name === 'select') {
        point = {
          x: facing === 'west' ? 10 : -10,
          y: (facing === 'east' || facing === 'north') === (finalSelectLoc === 'bl') ? 10 : -10
        };
      }
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: point.x,
        dy: point.y
      };
    }
    return { node: definition.node, ports: ports, label: '', pin: null, probe: null };
  }

  private static rotatePlexerOffset(facing: string, dx: number, dy: number): CircPoint {
    if (facing === 'west') {
      return { x: -dx, y: -dy };
    }
    if (facing === 'north') {
      return { x: dy, y: -dx };
    }
    if (facing === 'south') {
      return { x: dy, y: dx };
    }
    return { x: dx, y: dy };
  }

  private static mapRemainingArithmetic(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      if (key === 'width' || key === 'label' || key === 'labelfont') {
        continue;
      }
      const modeComponent: boolean = name === 'Multiplier' || name === 'Divider' ||
        name === 'Exponentiator' || name === 'Comparator' || name === 'Minimum and Maximum';
      const valid: boolean = (key === 'mode' && modeComponent) ||
        (key === 'inputs' && name === 'Bit Adder') ||
        (key === 'shift' && name === 'Shifter') ||
        (key === 'type' && name === 'Bit Finder');
      if (!valid) {
        throw new Error(ctx + ': unsupported attribute "' + key + '"');
      }
    }
    const width: number = CircuitSimulationMapper.readWidth(component, 8, ctx);
    let inputCount: number = 1;
    const inputsRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'inputs');
    if (inputsRaw !== undefined) {
      inputCount = CircuitSimulationMapper.parseInt(inputsRaw, ctx + ' inputs');
      if (inputCount < 1 || inputCount > 64) {
        throw new Error(ctx + ': inputs must be in 1..64');
      }
    }
    const options: ArithmeticOptions = {
      mode: CircuitSimulationMapper.readAttr(component, 'mode'),
      inputs: inputCount,
      shift: CircuitSimulationMapper.readAttr(component, 'shift'),
      type: CircuitSimulationMapper.readAttr(component, 'type')
    };
    const definition: ArithmeticDefinition = createArithmeticComponent(name, 'c' + index,
      width, options);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: ArithmeticPortDefinition = definition.ports[i];
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    return { node: definition.node, ports: ports,
      label: CircuitSimulationMapper.readLabel(component), pin: null, probe: null };
  }

  private static mapArithmetic(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 8, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const isAdder: boolean = component.name === 'Adder';
    const node: ComponentNode = isAdder ?
      StandardComponents.add(id, width) :
      StandardComponents.subtract(id, width);
    const ports: PortDef[] = new Array<PortDef>(5);
    ports[0] = { upstreamIndex: 0, isOutput: false, nodeIndex: 0, width: width, dx: -40, dy: -10 };
    ports[1] = { upstreamIndex: 1, isOutput: false, nodeIndex: 1, width: width, dx: -40, dy: 10 };
    ports[2] = { upstreamIndex: 2, isOutput: true, nodeIndex: 0, width: width, dx: 0, dy: 0 };
    ports[3] = { upstreamIndex: 3, isOutput: false, nodeIndex: 2, width: 1, dx: -20, dy: -20 };
    ports[4] = { upstreamIndex: 4, isOutput: true, nodeIndex: 1, width: 1, dx: -20, dy: 20 };
    return { node: node, ports: ports, label: label, pin: null, probe: null };
  }

  private static fpName(name: string): string {
    if (name.startsWith('Floating Point ') || name === 'Integer to Floating Point') {
      return name;
    }
    switch (name) {
      case 'FPConstant': return 'Floating Point Constant';
      case 'FPAdder': return 'Floating Point Adder';
      case 'FPSubtractor': return 'Floating Point Subtractor';
      case 'FPMultiplier': return 'Floating Point Multiplier';
      case 'FPDivider': return 'Floating Point Divider';
      case 'FPNegator': return 'Floating Point Negator';
      case 'FPExponentiator': return 'Floating Point Exponentiator';
      case 'FPLogarithm': return 'Floating Point Logarithm';
      case 'FPSquareRoot': return 'Floating Point Square Root';
      case 'FPAbsolute': return 'Floating Point Absolute';
      case 'FPComparator': return 'Floating Point Comparator';
      case 'FPMinimumAndMaximum': return 'Floating Point Minimum and Maximum';
      case 'FPRound': return 'Floating Point Round';
      case 'FPTrigonometry': return 'Floating Point Trigonometry';
      case 'FPClassificator': return 'Floating Point Classificator';
      case 'FPConverter': return 'Floating Point Converter';
      case 'FPToInteger': return 'Floating Point to Integer';
      case 'IntegerToFP': return 'Integer to Floating Point';
      default: return '';
    }
  }

  private static mapFloatingPoint(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const attrs: FloatingPointAttributes = {};
    const allowed: string[] = ['fpwidth', 'value', 'multiplymode', 'mode', 'type',
      'fpwidthin', 'fpwidthout', 'width', 'label', 'labelfont'];
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i].toLowerCase();
      if (allowed.indexOf(key) < 0) {
        throw new Error(ctx + ': unsupported attribute "' + keys[i] + '"');
      }
      attrs[key === 'multiplymode' ? 'multiplyMode' : key] = component.attributes[keys[i]];
    }
    const name: string = CircuitSimulationMapper.fpName(component.name);
    const definition: FPDefinition = createFloatingPointComponent(name, 'c' + index, attrs);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: FPPortDefinition = definition.ports[i];
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    return { node: definition.node, ports: ports,
      label: CircuitSimulationMapper.readLabel(component), pin: null, probe: null };
  }

  private static mapMemory(component: CircComponent, index: number,
    memories: MappedMemory[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkKnownAttributes(component,
      CircuitSimulationMapper.memoryAttributeNames(name), ctx);
    const definition: MemoryDefinition = createMemoryComponent(name, id,
      component.attributes);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: MemoryPortDefinition = definition.ports[i];
      if (port.direction !== 'input' && port.direction !== 'output') {
        throw new Error(ctx + ': memory port "' + port.name +
          '" has invalid direction "' + port.direction + '"');
      }
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.direction === 'output',
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    memories.push(new MappedMemory(index, id, definition.componentName, label,
      definition));
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapIo(component: CircComponent, index: number,
    ios: MappedIo[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const canonical: string = CircuitSimulationMapper.ioName(component.name);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkKnownAttributes(component,
      CircuitSimulationMapper.ioAttributeNames(canonical), ctx);
    const definition: IoDefinition = createIoComponent(component.name, id,
      component.attributes);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: IoPortDefinition = definition.ports[i];
      ports[i] = {
        upstreamIndex: port.index,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    ios.push(new MappedIo(index, id, definition.componentName, label, definition));
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static memoryName(name: string): string {
    if (name === 'D Flip-Flop' || name === 'T Flip-Flop' ||
      name === 'J-K Flip-Flop' || name === 'S-R Flip-Flop' ||
      name === 'Register' || name === 'Counter' || name === 'Shift Register' ||
      name === 'Random Generator' || name === 'RAM' || name === 'ROM' ||
      name === 'Dual Port RAM') {
      return name;
    }
    return '';
  }

  private static ioName(name: string): string {
    if (name === 'Button' || name === 'Joystick' || name === 'Keyboard' ||
      name === 'LED' || name === 'LED Bar' || name === 'RGB LED' ||
      name === '7-Segment Display' || name === 'Hex Digit Display' ||
      name === 'Switch' || name === 'Buzzer' || name === 'Slider' ||
      name === 'Two-Way Switch' || name === '2-Pin LED') {
      return name;
    }
    if (name === 'Dip switch' || name === 'DipSwitch') {
      return 'Dip switch';
    }
    if (name === 'Led') {
      return 'LED';
    }
    if (name === 'LedBar') {
      return 'LED Bar';
    }
    if (name === 'RGBLED') {
      return 'RGB LED';
    }
    if (name === 'SevenSegment') {
      return '7-Segment Display';
    }
    if (name === 'HexDigit') {
      return 'Hex Digit Display';
    }
    if (name === 'TwoWaySwitch') {
      return 'Two-Way Switch';
    }
    if (name === 'TWOPINLED' || name === 'TwoPinLed') {
      return '2-Pin LED';
    }
    return '';
  }

  /**
   * Attributes read by MemoryComponents plus upstream display/configuration
   * attributes that are stored in .circ files but do not change the simulation
   * model. Names are lowercase; matching is case-insensitive.
   */
  private static memoryAttributeNames(name: string): string[] {
    if (name === 'D Flip-Flop' || name === 'T Flip-Flop' ||
      name === 'J-K Flip-Flop' || name === 'S-R Flip-Flop') {
      return ['trigger', 'label', 'labelfont', 'appearance',
        'startupunknown', 'startunknown', 'memstartunknown'];
    }
    if (name === 'Register') {
      return ['width', 'trigger', 'label', 'labelloc', 'labelfont',
        'showintab', 'appearance', 'startupunknown', 'startunknown',
        'memstartunknown'];
    }
    if (name === 'Counter') {
      return ['width', 'max', 'ongoal', 'trigger', 'label', 'labelloc',
        'labelfont', 'showintab', 'appearance', 'startupunknown',
        'startunknown', 'memstartunknown'];
    }
    if (name === 'Shift Register') {
      return ['width', 'length', 'parallel', 'trigger', 'label', 'labelfont',
        'appearance', 'startupunknown', 'startunknown', 'memstartunknown'];
    }
    if (name === 'Random Generator') {
      return ['width', 'seed', 'trigger', 'label', 'labelfont', 'appearance',
        'startunknown', 'memstartunknown'];
    }
    if (name === 'RAM' || name === 'Dual Port RAM') {
      return ['addrwidth', 'datawidth', 'enables', 'type', 'clearpin',
        'trigger', 'asyncread', 'readbehav', 'line', 'misaligned', 'databus',
        'byteenables', 'contents', 'label', 'labelfont', 'labelvisible',
        'appearance', 'startupunknown', 'startunknown', 'memstartunknown'];
    }
    if (name === 'ROM') {
      return ['addrwidth', 'datawidth', 'line', 'misaligned', 'contents',
        'label', 'labelfont', 'labelvisible', 'appearance', 'startupunknown',
        'startunknown', 'memstartunknown'];
    }
    return [];
  }

  /**
   * Attributes read by IoComponents plus upstream display/configuration
   * attributes that are stored in .circ files but do not change the simulation
   * model. Names are lowercase; matching is case-insensitive.
   */
  private static ioAttributeNames(name: string): string[] {
    if (name === 'Button') {
      return ['facing', 'color', 'press', 'label', 'labelloc', 'labelfont',
        'labelcolor', 'labelvisible', 'mapinfo'];
    }
    if (name === 'Dip switch') {
      return ['facing', 'label', 'labelloc', 'labelfont', 'labelcolor',
        'labelvisible', 'number', 'resetbehavior', 'positions', 'mapinfo'];
    }
    if (name === 'Joystick') {
      return ['facing', 'width', 'bits', 'color', 'bg'];
    }
    if (name === 'Keyboard') {
      return ['buflen', 'trigger', 'edgetrigger'];
    }
    if (name === 'LED') {
      return ['facing', 'color', 'offcolor', 'active', 'label', 'labelloc',
        'labelfont', 'labelcolor', 'labelvisible', 'mapinfo'];
    }
    if (name === 'LED Bar') {
      return ['inputtype', 'facing', 'height', 'matrixcols', 'matrixrows',
        'selloc', 'color', 'offcolor', 'persist', 'dotshape', 'label',
        'labelloc', 'labelfont', 'labelcolor', 'labelvisible', 'mapinfo'];
    }
    if (name === 'RGB LED') {
      return ['facing', 'active', 'label', 'labelloc', 'labelfont',
        'labelcolor', 'labelvisible', 'mapinfo'];
    }
    if (name === '7-Segment Display') {
      return ['color', 'offcolor', 'bg', 'active', 'decimalpoint', 'input',
        'inputmode', 'facing', 'busside', 'label', 'labelloc', 'labelfont',
        'labelvisible', 'mapinfo'];
    }
    if (name === 'Hex Digit Display') {
      return ['color', 'offcolor', 'bg', 'facing', 'decimalpoint', 'label',
        'labelloc', 'labelfont', 'labelvisible', 'mapinfo'];
    }
    if (name === 'Switch') {
      return ['facing', 'width', 'color', 'label', 'labelloc', 'labelfont'];
    }
    if (name === 'Buzzer') {
      return ['facing', 'selloc', 'freq_measure', 'vol_width', 'label',
        'labelfont', 'waveform', 'channel', 'smooth_level', 'smooth_width'];
    }
    if (name === 'Slider') {
      return ['facing', 'width', 'radix', 'color', 'label', 'labelfont',
        'labelvisible', 'direction'];
    }
    if (name === 'Two-Way Switch') {
      return ['mode', 'facing', 'width', 'color', 'label', 'labelloc',
        'labelfont'];
    }
    if (name === '2-Pin LED') {
      return ['facing', 'color', 'offcolor', 'bipolar', 'reversecolor',
        'label', 'labelloc', 'labelfont', 'labelcolor', 'labelvisible'];
    }
    return [];
  }

  private static checkKnownAttributes(component: CircComponent, allowed: string[],
    ctx: string): void {
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const lower: string = key.toLowerCase();
      let known: boolean = false;
      for (let j: number = 0; j < allowed.length; j++) {
        if (allowed[j] === lower) {
          known = true;
          break;
        }
      }
      if (!known) {
        throw new Error(ctx + ': unknown attribute "' + key + '"');
      }
    }
  }

  private static advancedIoName(name: string): string {
    const normalized: string = name.trim().toLowerCase().replace(/\s+/g, ' ');
    switch (normalized) {
      case 'binary to bcd':
      case 'binary to bcd converter':
      case 'binary_to_bcd_converter':
      case 'binarytobcd':
      case 'bin to bcd':
        return 'Binary to BCD';
      case 'bcd to seven segment':
      case 'bcd to seven segment display':
      case 'bcd to 7 segment':
      case 'bcd to 7-segment display':
      case 'bcd_to_7_segment_decoder':
      case 'bcdtosevensegmentdisplay':
        return 'BCD to seven segment';
      case 'led matrix':
      case 'ledmatrix':
      case 'dotmatrix':
      case 'led matrix (dotmatrix)':
        return 'LED Matrix';
      case 'tty':
      case 'tty component':
        return 'TTY';
      case 'port i/o':
      case 'port i/o (portio)':
      case 'port io':
      case 'portio':
        return 'Port I/O';
      case 'reptar local bus':
      case 'reptar lb':
      case 'reptarlb':
        return 'Reptar Local Bus';
      case 'telnet':
        return 'Telnet';
      case 'real-time clock':
      case 'real time clock':
      case 'realtimeclock':
        return 'Real-Time Clock';
      case 'matrix keypad':
      case 'matrixkeypad':
        return 'Matrix Keypad';
      case 'rgb video':
      case 'rgbvideo':
      case 'video':
        return 'RGB Video';
      case 'pla rom':
      case 'plarom':
      case 'programmable logic array':
        return 'PLA';
      case 'digital oscilloscope':
      case 'digitaloscilloscope':
      case 'digital oscilloscope component':
        return 'Digital oscilloscope';
      case 'ne555':
        return 'NE555';
      default:
        return '';
    }
  }

  private static isAdvancedPla(component: CircComponent): boolean {
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i].toLowerCase();
      if (key === 'inputs' || key === 'and' || key === 'outputs' ||
        key === 'contents' || key === 'select' || key === 'selection') {
        return true;
      }
    }
    return false;
  }

  private static advancedIoAttributeNames(name: string): string[] {
    if (name === 'Binary to BCD') {
      return ['binvalue', 'width', 'label', 'labelfont', 'labelloc', 'label_loc',
        'labelcolor', 'labelvisible'];
    }
    if (name === 'BCD to seven segment') {
      return ['input', 'label', 'labelfont', 'labelloc', 'label_loc',
        'labelcolor', 'labelvisible'];
    }
    if (name === 'LED Matrix') {
      return ['matrixcols', 'matrixrows', 'inputtype', 'selloc', 'persist',
        'dotshape', 'label', 'labelfont', 'labelloc', 'label_loc', 'labelcolor',
        'labelvisible'];
    }
    if (name === 'TTY') {
      return ['rows', 'cols', 'trigger', 'edgetrigger', 'label', 'labelfont',
        'labelloc', 'label_loc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Port I/O') {
      return ['facing', 'number', 'size', 'direction', 'label', 'labelfont',
        'labelloc', 'label_loc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Reptar Local Bus') {
      return ['facing', 'label', 'labelfont', 'labelloc', 'label_loc',
        'labelcolor', 'labelvisible'];
    }
    if (name === 'Telnet') {
      return ['port', 'buflen', 'telnetmode', 'trigger', 'edgetrigger', 'label',
        'labelfont', 'labelloc', 'label_loc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Real-Time Clock') {
      return ['facing', 'timetype', 'porsize', 'label', 'labelfont', 'labelloc',
        'label_loc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Matrix Keypad') {
      return ['mode', 'size', 'label', 'labelfont', 'labelloc', 'label_loc',
        'labelcolor', 'labelvisible'];
    }
    if (name === 'RGB Video') {
      return ['resolution', 'width', 'height', 'color', 'scale', 'reset',
        'cursor', 'label', 'labelfont', 'labelloc', 'label_loc', 'labelcolor',
        'labelvisible'];
    }
    if (name === 'PLA') {
      return ['inputs', 'and', 'outputs', 'contents', 'select', 'selection',
        'label', 'labelfont', 'labelloc', 'label_loc', 'labelcolor',
        'labelvisible'];
    }
    if (name === 'Digital oscilloscope') {
      return ['inputs', 'nstate', 'frontlines', 'showclock', 'label',
        'labelfont', 'labelloc', 'label_loc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'NE555') {
      return ['mode', 'r1', 'c1', 'label', 'labelfont', 'labelloc', 'label_loc',
        'labelcolor', 'labelvisible'];
    }
    return ['label', 'labelfont', 'labelloc', 'label_loc', 'labelcolor',
      'labelvisible'];
  }

  private static mapAdvancedIo(component: CircComponent, index: number,
    advancedIos: MappedAdvancedIo[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const name: string = component.name;
    let canonical: string = CircuitSimulationMapper.advancedIoName(name);
    if (canonical.length === 0 && name === 'PLA' &&
      (component.lib === 'Input/Output-Extra' ||
        CircuitSimulationMapper.isAdvancedPla(component))) {
      canonical = 'PLA';
    }
    if (canonical.length === 0) {
      throw CircuitSimulationMapper.componentError(component, index,
        'unsupported advanced I/O component "' + name + '"');
    }
    CircuitSimulationMapper.checkKnownAttributes(component,
      CircuitSimulationMapper.advancedIoAttributeNames(canonical), ctx);
    const definition: AdvancedIoDefinition =
      createAdvancedIoComponent(canonical, 'c' + index, component.attributes);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: AdvancedIoPortDefinition = definition.ports[i];
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    const label: string = CircuitSimulationMapper.readLabel(component);
    advancedIos.push(new MappedAdvancedIo(index, 'c' + index,
      definition.componentName, label, definition));
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static normalizeTtlId(raw: string): string {
    let text: string = raw.trim();
    if (text.length === 0) {
      return '';
    }
    const dot: number = text.lastIndexOf('.');
    if (dot >= 0) {
      text = text.substring(dot + 1).trim();
    }
    if (text.length > 3 && text.substring(0, 3).toLowerCase() === 'ttl') {
      text = text.substring(3).trim();
    }
    const colon: number = text.indexOf(':');
    if (colon > 0) {
      text = text.substring(0, colon).trim();
    }
    const space: number = text.indexOf(' ');
    if (space > 0) {
      text = text.substring(0, space).trim();
    }
    const upper: string = text.toUpperCase();
    const prefixes: string[] = ['74ALS', '74HCT', '74HC', '74LS', '74F', '74S'];
    for (let i: number = 0; i < prefixes.length; i++) {
      const prefix: string = prefixes[i];
      if (upper.startsWith(prefix) && upper.length > prefix.length) {
        return '74' + upper.substring(prefix.length);
      }
    }
    return upper;
  }

  private static isTtlComponent(component: CircComponent): boolean {
    const lib: string = component.lib.trim().toLowerCase();
    if (lib === 'ttl') {
      return true;
    }
    const raw: string = component.name.trim();
    if (raw.length > 3 && raw.substring(0, 3).toLowerCase() === 'ttl') {
      return true;
    }
    const ttlId: string = CircuitSimulationMapper.normalizeTtlId(raw);
    return TTL_COMBINATIONAL_IDS.indexOf(ttlId) >= 0 ||
      TTL_SEQUENTIAL_IDS.indexOf(ttlId) >= 0;
  }

  private static lowercaseAttributes(component: CircComponent): Record<string, string> {
    const out: Record<string, string> = {};
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const value: string | undefined = component.attributes[key];
      if (value !== undefined) {
        out[key.toLowerCase()] = value;
      }
    }
    return out;
  }

  private static validateTtlAttributes(attrs: Record<string, string>, ctx: string): void {
    const booleanKeys: string[] = [
      'vccgndports', 'vccgnd', 'vcc_gnd_ports', 'showvccgnd',
      'startupunknown', 'memstartunknown', 'startunknown'
    ];
    for (let i: number = 0; i < booleanKeys.length; i++) {
      const key: string = booleanKeys[i];
      const raw: string | undefined = attrs[key];
      if (raw === undefined) {
        continue;
      }
      const lower: string = raw.trim().toLowerCase();
      if (lower !== 'true' && lower !== 'false' && lower !== '1' && lower !== '0' &&
        lower !== 'yes' && lower !== 'no' && lower !== 'on' && lower !== 'off' &&
        lower !== '') {
        throw new Error(ctx + ': TTL attribute "' + key + '" is not a boolean: "' + raw + '"');
      }
    }
    const numericKeys: string[] = [
      '1rext', 'rext1', '1cext', 'cext1', '2rext', 'rext2', '2cext', 'cext2'
    ];
    for (let i: number = 0; i < numericKeys.length; i++) {
      const key: string = numericKeys[i];
      const raw: string | undefined = attrs[key];
      if (raw === undefined) {
        continue;
      }
      const parsed: number = Number(raw.trim());
      if (raw.trim().length === 0 || !Number.isFinite(parsed)) {
        throw new Error(ctx + ': TTL attribute "' + key + '" is not a number: "' + raw + '"');
      }
    }
  }

  private static mapTtlPort(port: TtlPortDefinition, ctx: string): PortDef {
    let isOutput: boolean = false;
    let nodeIndex: number = -1;
    let inoutNodeIndex: number | undefined = undefined;
    if (port.direction === TTL_PORT_OUTPUT) {
      isOutput = true;
      nodeIndex = port.nodeIndex;
    } else if (port.direction === TTL_PORT_INPUT) {
      isOutput = false;
      nodeIndex = port.nodeIndex;
    } else if (port.direction === TTL_PORT_INOUT) {
      if (port.inoutNodeIndex === undefined || port.inoutNodeIndex < 0) {
        throw new Error(ctx + ': TTL inout port "' + port.name + '" is missing its output pin');
      }
      isOutput = false;
      nodeIndex = port.nodeIndex;
      inoutNodeIndex = port.inoutNodeIndex;
    } else {
      throw new Error(ctx + ': TTL port "' + port.name + '" has invalid direction "' +
        port.direction + '"');
    }
    return {
      upstreamIndex: port.upstreamIndex,
      isOutput: isOutput,
      nodeIndex: nodeIndex,
      width: port.width,
      dx: port.dx,
      dy: port.dy,
      inoutNodeIndex: inoutNodeIndex
    };
  }

  private static mapTtlSequentialPort(port: TtlSequentialPortDefinition, ctx: string): PortDef {
    let isOutput: boolean = false;
    let nodeIndex: number = -1;
    let inoutNodeIndex: number | undefined = undefined;
    if (port.direction === TTL_PORT_OUTPUT) {
      isOutput = true;
      nodeIndex = port.nodeIndex;
    } else if (port.direction === TTL_PORT_INPUT) {
      isOutput = false;
      nodeIndex = port.nodeIndex;
    } else if (port.direction === TTL_PORT_INOUT) {
      if (port.inoutNodeIndex < 0) {
        throw new Error(ctx + ': TTL inout port "' + port.name + '" is missing its output pin');
      }
      isOutput = false;
      nodeIndex = port.nodeIndex;
      inoutNodeIndex = port.inoutNodeIndex;
    } else {
      throw new Error(ctx + ': TTL port "' + port.name + '" has invalid direction "' +
        port.direction + '"');
    }
    return {
      upstreamIndex: port.upstreamIndex,
      isOutput: isOutput,
      nodeIndex: nodeIndex,
      width: port.width,
      dx: port.dx,
      dy: port.dy,
      inoutNodeIndex: inoutNodeIndex
    };
  }

  private static socName(name: string): string {
    const compact: string = name.trim().toLowerCase().replace(/[^a-z0-9]/g, '');
    if (compact === 'riscvims' || compact === 'riscvimsimulator' ||
      compact === 'rv32im' || compact === 'rv32imsimulator' ||
      compact === 'rv32imriscv' || compact === 'riscvim') {
      return 'Risc V IM simulator';
    }
    if (compact === 'nios2s' || compact === 'nios2ssimulator' ||
      compact === 'nios2' || compact === 'nios2simulator' ||
      compact === 'niosii') {
      return 'Nios2s simulator';
    }
    if (compact === 'socbussimulator' || compact === 'socbus') {
      return 'SoC bus simulator';
    }
    if (compact === 'memorysimulator' || compact === 'socmemory' ||
      compact === 'socmem') {
      return 'Memory simulator';
    }
    if (compact === 'parallelinputoutputexpander' ||
      compact === 'parallelinputoutput' || compact === 'parallelioexpander' ||
      compact === 'socpio' || compact === 'pio') {
      return 'Parallel input/output expander';
    }
    if (compact === 'vgascreen' || compact === 'socvga' || compact === 'vga') {
      return 'VGA screen';
    }
    if (compact === 'dmaengine' || compact === 'socdma' || compact === 'dma') {
      return 'DMA engine';
    }
    if (compact === 'jtag' || compact === 'jtaguart' ||
      compact === 'socjtag' || compact === 'socjtaguart' ||
      compact === 'socjtagurat') {
      return 'JTAG UART';
    }
    return '';
  }

  private static socAttributes(component: CircComponent): Record<string, string> {
    const out: Record<string, string> = {};
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i].trim();
      const value: string | undefined = component.attributes[keys[i]];
      if (key.length === 0 || value === undefined) {
        continue;
      }
      out[key.toLowerCase()] = value;
    }
    return out;
  }

  private static mapSoc(component: CircComponent, index: number,
    socs: MappedSoc[], canonicalName: string): BuiltComponent {
    const id: string = 'c' + index;
    const attrs: Record<string, string> =
      CircuitSimulationMapper.socAttributes(component);
    let definition: SocComponentDefinition;
    try {
      definition = createSocComponent(canonicalName, id, attrs);
    } catch (error) {
      const failure: Error = error as Error;
      throw CircuitSimulationMapper.componentError(component, index,
        'invalid ' + canonicalName + ' configuration: ' + failure.message);
    }
    const labelValue: string | undefined = attrs['label'];
    const label: string = labelValue === undefined ?
      CircuitSimulationMapper.readLabel(component) : labelValue;
    const mappedEntry: MappedSoc = new MappedSoc(index, id, definition.componentName,
      canonicalName, label, definition);
    const ports: PortDef[] = new Array<PortDef>(mappedEntry.ports.length);
    for (let i: number = 0; i < mappedEntry.ports.length; i++) {
      const port: SocPortDefinition = mappedEntry.ports[i];
      if (port.isBidirectional) {
        if (port.inoutNodeIndex < 0) {
          throw CircuitSimulationMapper.componentError(component, index,
            'SoC inout port "' + port.name + '" is missing its output pin');
        }
        ports[i] = {
          upstreamIndex: port.upstreamIndex,
          isOutput: false,
          nodeIndex: port.nodeIndex,
          width: port.width,
          dx: port.dx,
          dy: port.dy,
          inoutNodeIndex: port.inoutNodeIndex
        };
      } else if (port.isOutput) {
        ports[i] = {
          upstreamIndex: port.upstreamIndex,
          isOutput: true,
          nodeIndex: port.nodeIndex,
          width: port.width,
          dx: port.dx,
          dy: port.dy
        };
      } else {
        ports[i] = {
          upstreamIndex: port.upstreamIndex,
          isOutput: false,
          nodeIndex: port.nodeIndex,
          width: port.width,
          dx: port.dx,
          dy: port.dy
        };
      }
    }
    socs.push(mappedEntry);
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static hdlTclName(name: string): string {
    const compact: string = name.trim().toLowerCase().replace(/[^a-z0-9]/g, '');
    if (compact === 'vhdlentity' || compact === 'vhdlentitycomponent' ||
      compact === 'vhdl' || compact === 'vhdlcomponent') {
      return 'VHDL Entity';
    }
    if (compact === 'blifcomponent' || compact === 'blifcircuit' ||
      compact === 'blif' || compact === 'blifcircuitcomponent') {
      return 'BLIF Component';
    }
    if (compact === 'tclconsolereds' || compact === 'tclredsconsole' ||
      compact === 'tclreds' || compact === 'redsconsole') {
      return 'TCL REDS console';
    }
    if (compact === 'tclgeneric' || compact === 'tclgenericcomponent') {
      return 'TCL generic';
    }
    return '';
  }

  private static hdlTclAttributes(component: CircComponent): Record<string, string> {
    const out: Record<string, string> = {};
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const value: string | undefined = component.attributes[key];
      if (value === undefined) {
        continue;
      }
      const lower: string = key.trim().toLowerCase();
      let canonical: string = key;
      if (lower === 'content') {
        canonical = 'content';
      } else if (lower === 'label') {
        canonical = 'label';
      } else if (lower === 'labelfont') {
        canonical = 'labelFont';
      } else if (lower === 'labelvisibility') {
        canonical = 'labelVisibility';
      } else if (lower === 'filepath') {
        canonical = 'filePath';
      } else if (lower === 'script') {
        canonical = 'script';
      } else if (lower === 'vhdlsimname' || lower === 'simname') {
        canonical = 'vhdlSimName';
      }
      out[canonical] = value;
    }
    const visibility: string | undefined = out['labelVisibility'];
    if (visibility !== undefined) {
      const lowerVisibility: string = visibility.trim().toLowerCase();
      if (lowerVisibility === 'true' || lowerVisibility === 'false') {
        out['labelVisibility'] = lowerVisibility;
      }
    }
    return out;
  }

  private static mapHdlTcl(component: CircComponent, index: number,
    hdlTcls: MappedHdlTcl[], canonicalName: string): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    const attrs: Record<string, string> =
      CircuitSimulationMapper.hdlTclAttributes(component);
    let definition: HdlTclDefinition;
    try {
      definition = createHdlTclComponent(canonicalName, id, attrs);
    } catch (error) {
      const failure: Error = error as Error;
      throw CircuitSimulationMapper.componentError(component, index,
        'invalid ' + canonicalName + ' configuration: ' + failure.message);
    }
    const labelValue: string | undefined = definition.attributes['label'];
    const label: string = labelValue === undefined ? '' : labelValue;
    const mappedEntry: MappedHdlTcl =
      new MappedHdlTcl(index, id, definition.componentName, label, definition);
    const ports: PortDef[] = new Array<PortDef>(mappedEntry.ports.length);
    for (let i: number = 0; i < mappedEntry.ports.length; i++) {
      const port: HdlTclPortDefinition = mappedEntry.ports[i];
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: port.isOutput,
        nodeIndex: port.nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy
      };
    }
    hdlTcls.push(mappedEntry);
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapTtl(component: CircComponent, index: number,
    ttls: MappedTtl[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkKnownAttributes(component, TTL_ATTRIBUTE_NAMES, ctx);
    CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const attrs: Record<string, string> = CircuitSimulationMapper.lowercaseAttributes(component);
    CircuitSimulationMapper.validateTtlAttributes(attrs, ctx);
    const ttlId: string = CircuitSimulationMapper.normalizeTtlId(component.name);
    if (ttlId.length === 0) {
      throw CircuitSimulationMapper.componentError(component, index,
        'unsupported TTL component "' + component.name + '"');
    }
    const isCombinational: boolean = TTL_COMBINATIONAL_IDS.indexOf(ttlId) >= 0;
    const isSequential: boolean = TTL_SEQUENTIAL_IDS.indexOf(ttlId) >= 0;
    if (!isCombinational && !isSequential) {
      throw CircuitSimulationMapper.componentError(component, index,
        'unsupported TTL component "' + component.name + '"');
    }
    if (isCombinational) {
      let definition: TtlCombinationalDefinition;
      try {
        definition = createTtlCombinational(ttlId, id, attrs);
      } catch (error) {
        const failure: Error = error as Error;
        throw CircuitSimulationMapper.componentError(component, index,
          'invalid TTL configuration: ' + failure.message);
      }
      const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
      for (let i: number = 0; i < definition.ports.length; i++) {
        const port: TtlPortDefinition = definition.ports[i];
        ports[i] = CircuitSimulationMapper.mapTtlPort(port, ctx);
      }
      ttls.push(new MappedTtl(index, id, definition.componentName, label,
        definition.node, definition, null));
      return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
    }
    let definition: TtlSequentialDefinition;
    try {
      definition = createTtlSequential(ttlId, id, attrs);
    } catch (error) {
      const failure: Error = error as Error;
      throw CircuitSimulationMapper.componentError(component, index,
        'invalid TTL configuration: ' + failure.message);
    }
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: TtlSequentialPortDefinition = definition.ports[i];
      ports[i] = CircuitSimulationMapper.mapTtlSequentialPort(port, ctx);
    }
    ttls.push(new MappedTtl(index, id, definition.componentName, label,
      definition.node, null, definition));
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static wiringStateName(name: string): string {
    if (name === 'Clock') {
      return 'Clock';
    }
    if (name === 'POR' || name === 'PowerOnReset' || name === 'Power On Reset') {
      return 'POR';
    }
    if (name === 'Transistor') {
      return 'Transistor';
    }
    if (name === 'Transmission Gate' || name === 'TransmissionGate') {
      return 'Transmission Gate';
    }
    if (name === 'Do not connect' || name === 'DoNotConnect' || name === 'NoConnect') {
      return 'Do not connect';
    }
    return '';
  }

  private static wiringStateAttributeNames(name: string): string[] {
    if (name === 'Clock') {
      return ['facing', 'highduration', 'lowduration', 'phaseoffset', 'label',
        'labelfont', 'labelloc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'POR') {
      return ['facing', 'porsize', 'portransition', 'porhighduration', 'label',
        'labelfont', 'labelloc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Transistor') {
      return ['type', 'facing', 'selloc', 'select_loc', 'width', 'label',
        'labelfont', 'labelloc', 'labelcolor', 'labelvisible'];
    }
    if (name === 'Transmission Gate') {
      return ['facing', 'selloc', 'select_loc', 'width', 'label', 'labelfont',
        'labelloc', 'labelcolor', 'labelvisible'];
    }
    return ['facing', 'width', 'label', 'labelfont', 'labelloc', 'labelcolor',
      'labelvisible'];
  }

  private static canonicalWiringAttributes(component: CircComponent,
    ctx: string): Record<string, string> {
    const out: Record<string, string> = {};
    const keys: string[] = Object.keys(component.attributes);
    for (let i: number = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const value: string | undefined = component.attributes[key];
      if (value === undefined) {
        continue;
      }
      const lower: string = key.toLowerCase();
      if (lower === 'highduration' || lower === 'lowduration' ||
        lower === 'phaseoffset') {
        const canonical: string = lower === 'highduration' ? 'highDuration' :
          (lower === 'lowduration' ? 'lowDuration' : 'phaseOffset');
        if (!/^[+-]?\d+$/.test(value.trim())) {
          throw new Error(ctx + ': ' + key + ' must be an integer');
        }
        out[canonical] = value;
      } else if (lower === 'facing' || lower === 'porsize' || lower === 'type' ||
        lower === 'selloc' || lower === 'select_loc' || lower === 'width') {
        out[lower] = value;
      } else if (lower === 'portransition') {
        out['porTransition'] = value;
      } else if (lower === 'porhighduration') {
        out['PorHighDuration'] = value;
      }
    }
    return out;
  }

  private static mapWiringState(component: CircComponent, index: number,
    wiringStates: MappedWiringState[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const canonical: string = CircuitSimulationMapper.wiringStateName(component.name);
    if (canonical.length === 0) {
      throw CircuitSimulationMapper.componentError(component, index,
        'unsupported stateful wiring component "' + component.name + '"');
    }
    CircuitSimulationMapper.checkKnownAttributes(component,
      CircuitSimulationMapper.wiringStateAttributeNames(canonical), ctx);
    const attrs: Record<string, string> = CircuitSimulationMapper
      .canonicalWiringAttributes(component, ctx);
    const id: string = 'c' + index;
    const definition: WiringDefinition =
      createWiringStateComponent(canonical, id, attrs);
    const ports: PortDef[] = new Array<PortDef>(definition.ports.length);
    for (let i: number = 0; i < definition.ports.length; i++) {
      const port: WiringPortDefinition = definition.ports[i];
      let isOutput: boolean = false;
      let nodeIndex: number = -1;
      let inoutNodeIndex: number | undefined = undefined;
      if (port.bidirectional) {
        nodeIndex = port.nodeInputIndex >= 0 ? port.nodeInputIndex : -1;
        if (port.nodeOutputIndex >= 0) {
          inoutNodeIndex = port.nodeOutputIndex;
        }
        isOutput = false;
      } else if (port.nodeOutputIndex >= 0) {
        isOutput = true;
        nodeIndex = port.nodeOutputIndex;
      } else {
        isOutput = false;
        nodeIndex = port.nodeInputIndex;
      }
      ports[i] = {
        upstreamIndex: port.upstreamIndex,
        isOutput: isOutput,
        nodeIndex: nodeIndex,
        width: port.width,
        dx: port.dx,
        dy: port.dy,
        inoutNodeIndex: inoutNodeIndex
      };
    }
    const label: string = CircuitSimulationMapper.readLabel(component);
    wiringStates.push(new MappedWiringState(index, id,
      definition.componentName, label, definition));
    return { node: definition.node, ports: ports, label: label, pin: null, probe: null };
  }

  private static mapSplitter(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    const incoming: number = CircuitSimulationMapper.readIncoming(component, ctx);
    const fanoutRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'fanout');
    let fanout: number = 2;
    if (fanoutRaw !== undefined) {
      fanout = CircuitSimulationMapper.parseInt(fanoutRaw, ctx + ' fanout');
      if (fanout < 1 || fanout > 64) {
        throw new Error(ctx + ': Splitter fanout must be in 1..64');
      }
    }
    const appearRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'appear');
    let appear: string = 'left';
    if (appearRaw !== undefined) {
      appear = appearRaw.trim().toLowerCase();
      if (appear !== 'left' && appear !== 'right' && appear !== 'center' &&
        appear !== 'legacy') {
        throw new Error(ctx + ': invalid Splitter appear "' + appearRaw + '"');
      }
    }
    let spacing: number = 1;
    const spacingRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'spacing');
    if (spacingRaw !== undefined) {
      spacing = CircuitSimulationMapper.parseInt(spacingRaw, ctx + ' spacing');
      if (spacing < 1 || spacing > 9) {
        throw new Error(ctx + ': Splitter spacing must be in 1..9');
      }
    }
    const facing: string = CircuitSimulationMapper.readFacing(component, 'east', ctx);

    const baseAllowed: string[] = ['facing', 'fanout', 'incoming', 'appear', 'spacing'];
    const bitEnd: number[] = defaultSplitterBitEnd(fanout, incoming);
    const keys: string[] = Object.keys(component.attributes);
    for (let k: number = 0; k < keys.length; k++) {
      const key: string = keys[k];
      if (baseAllowed.indexOf(key) >= 0) {
        continue;
      }
      const match: RegExpExecArray | null = /^bit(\d+)$/.exec(key);
      if (match === null) {
        throw new Error(ctx + ': unknown attribute "' + key + '"');
      }
      const bitIndex: number = Number(match[1]);
      if (!Number.isSafeInteger(bitIndex) || bitIndex < 0 || bitIndex >= incoming) {
        throw new Error(ctx + ': invalid Splitter bit attribute "' + key + '"');
      }
      const raw: string | undefined = component.attributes[key];
      if (raw === undefined) {
        continue;
      }
      const text: string = raw.trim();
      if (text.toLowerCase() === 'none') {
        bitEnd[bitIndex] = 0;
      } else {
        const value: number = CircuitSimulationMapper.parseInt(text, ctx + ' ' + key);
        if (value < 0 || value >= fanout) {
          throw new Error(ctx + ': invalid Splitter bit end "' + raw + '"');
        }
        bitEnd[bitIndex] = value + 1;
      }
    }

    const spec: SplitterSpec = createSplitter(id, incoming, fanout, bitEnd,
      appear, facing, spacing);
    const ports: PortDef[] = new Array<PortDef>(fanout + 1);
    for (let end: number = 0; end <= fanout; end++) {
      const width: number = spec.endWidths[end];
      const nodeIndex: number = spec.inputIndexByEnd[end];
      if (width > 0 && nodeIndex >= 0) {
        ports[end] = {
          upstreamIndex: end,
          isOutput: false,
          nodeIndex: nodeIndex,
          inoutNodeIndex: nodeIndex,
          width: width,
          dx: spec.endX[end],
          dy: spec.endY[end]
        };
      } else {
        ports[end] = {
          upstreamIndex: end,
          isOutput: false,
          nodeIndex: -1,
          width: 0,
          dx: spec.endX[end],
          dy: spec.endY[end],
          noEndpoint: true
        };
      }
    }
    return { node: spec.node, ports: ports, label: '', pin: null, probe: null,
      splitter: spec.evaluator, splitterSpec: spec };
  }

  private static readIncoming(component: CircComponent, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'incoming');
    if (raw === undefined) {
      return 2;
    }
    let text: string = raw.trim();
    if (text.startsWith('/')) {
      text = text.substring(1);
    }
    const width: number = CircuitSimulationMapper.parseInt(text, ctx + ' incoming');
    if (width < 1 || width > MAX_WIDTH) {
      throw new Error(ctx + ': Splitter incoming width must be in 1..' + MAX_WIDTH);
    }
    return width;
  }

  private static mapTunnel(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkAllowedAttributes(component,
      ['facing', 'width', 'label', 'labelFont'], 0, ctx);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    CircuitSimulationMapper.readFacing(component, 'west', ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const node: ComponentNode = createEmptyNode(id);
    const ports: PortDef[] = new Array<PortDef>(1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: false,
      nodeIndex: -1,
      width: width,
      dx: 0,
      dy: 0,
      noEndpoint: true
    };
    return { node: node, ports: ports, label: label, pin: null, probe: null,
      tunnelLabel: label.trim() };
  }

  private static mapPullResistor(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkAllowedAttributes(component,
      ['pull', 'facing'], 0, ctx);
    CircuitSimulationMapper.readFacing(component, 'south', ctx);
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'pull');
    let kind: PullKind = PullKind.ZERO;
    if (raw !== undefined) {
      const value: string = raw.trim();
      if (value === '0') {
        kind = PullKind.ZERO;
      } else if (value === '1') {
        kind = PullKind.ONE;
      } else if (value.toLowerCase() === 'x') {
        kind = PullKind.ERROR;
      } else {
        throw new Error(ctx + ': invalid Pull Resistor pull value "' + raw + '"');
      }
    }
    const node: ComponentNode = createEmptyNode(id);
    const ports: PortDef[] = new Array<PortDef>(1);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: false,
      nodeIndex: -1,
      width: 0,
      dx: 0,
      dy: 0,
      noEndpoint: true,
      flexibleWidth: true
    };
    return { node: node, ports: ports, label: '', pin: null, probe: null,
      pullKind: kind };
  }

  private static mapBitExtender(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const id: string = 'c' + index;
    CircuitSimulationMapper.checkAllowedAttributes(component,
      ['in_width', 'out_width', 'type', 'facing'], 0, ctx);
    const inWidth: number = CircuitSimulationMapper.readExtenderWidth(
      component, 'in_width', 8, ctx);
    const outWidth: number = CircuitSimulationMapper.readExtenderWidth(
      component, 'out_width', 16, ctx);
    const typeRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'type');
    let type: string = 'sign';
    if (typeRaw !== undefined) {
      type = typeRaw.trim().toLowerCase();
      if (type !== 'zero' && type !== 'one' && type !== 'sign' && type !== 'input') {
        throw new Error(ctx + ': invalid Bit Extender type "' + typeRaw + '"');
      }
    }
    CircuitSimulationMapper.readFacing(component, 'east', ctx);
    const node: ComponentNode = createBitExtender(id, inWidth, outWidth, type);
    const portCount: number = type === 'input' ? 3 : 2;
    const ports: PortDef[] = new Array<PortDef>(portCount);
    ports[0] = {
      upstreamIndex: 0,
      isOutput: true,
      nodeIndex: 0,
      width: outWidth,
      dx: 0,
      dy: 0
    };
    ports[1] = {
      upstreamIndex: 1,
      isOutput: false,
      nodeIndex: 0,
      width: inWidth,
      dx: -40,
      dy: 0
    };
    if (type === 'input') {
      ports[2] = {
        upstreamIndex: 2,
        isOutput: false,
        nodeIndex: 1,
        width: 1,
        dx: -20,
        dy: -20
      };
    }
    return { node: node, ports: ports, label: '', pin: null, probe: null };
  }

  private static readExtenderWidth(component: CircComponent, name: string,
    defaultValue: number, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, name);
    if (raw === undefined) {
      return defaultValue;
    }
    let text: string = raw.trim();
    if (text.startsWith('/')) {
      text = text.substring(1);
    }
    const width: number = CircuitSimulationMapper.parseInt(text, ctx + ' ' + name);
    if (width < 1 || width > MAX_WIDTH) {
      throw new Error(ctx + ': Bit Extender ' + name +
        ' must be in 1..' + MAX_WIDTH);
    }
    return width;
  }

  private static readGateInputs(component: CircComponent, ctx: string): number {
    const inputsRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'inputs');
    if (inputsRaw === undefined) {
      return 2;
    }
    const inputs: number = CircuitSimulationMapper.parseInt(inputsRaw, ctx + ' inputs');
    if (inputs < 2 || inputs > MAX_GATE_INPUTS) {
      throw new Error(ctx + ': gate inputs must be in 2..' + MAX_GATE_INPUTS);
    }
    return inputs;
  }

  private static readGateOutput(component: CircComponent, ctx: string): PullMode {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'out');
    if (raw === undefined) {
      return PullMode.NORMAL;
    }
    const value: string = raw.trim().toLowerCase();
    if (value === '01') {
      return PullMode.NORMAL;
    }
    if (value === '0z') {
      return PullMode.ZERO_Z;
    }
    if (value === 'z1') {
      return PullMode.Z_ONE;
    }
    throw new Error(ctx + ': invalid gate output mode "' + raw + '"');
  }

  private static checkAllowedAttributes(component: CircComponent, allowed: string[],
    negateInputs: number, ctx: string): void {
    const keys: string[] = Object.keys(component.attributes);
    for (let k: number = 0; k < keys.length; k++) {
      const key: string = keys[k];
      if (allowed.indexOf(key) >= 0) {
        continue;
      }
      const match: RegExpExecArray | null = /^negate(\d+)$/.exec(key);
      if (match !== null && negateInputs > 0) {
        const index: number = Number(match[1]);
        if (!Number.isSafeInteger(index) || index < 0 || index >= negateInputs) {
          throw new Error(ctx + ': invalid negated input attribute "' + key + '"');
        }
        const value: string | undefined = component.attributes[key];
        if (value !== undefined) {
          CircuitSimulationMapper.parseBool(value, ctx + ' ' + key);
        }
        continue;
      }
      throw new Error(ctx + ': unknown attribute "' + key + '"');
    }
  }

  private static readNegatedInputs(component: CircComponent, inputCount: number,
    ctx: string): boolean[] {
    const negated: boolean[] = new Array<boolean>(inputCount);
    for (let i: number = 0; i < inputCount; i++) {
      negated[i] = false;
    }
    const keys: string[] = Object.keys(component.attributes);
    for (let k: number = 0; k < keys.length; k++) {
      const key: string = keys[k];
      const match: RegExpExecArray | null = /^negate(\d+)$/.exec(key);
      if (match === null) {
        if (key.startsWith('negate')) {
          throw new Error(ctx + ': invalid negated input attribute "' + key + '"');
        }
        continue;
      }
      const index: number = Number(match[1]);
      if (!Number.isSafeInteger(index) || index < 0 || index >= inputCount) {
        throw new Error(ctx + ': invalid negated input attribute "' + key + '"');
      }
      const value: string | undefined = component.attributes[key];
      if (value !== undefined) {
        negated[index] = CircuitSimulationMapper.parseBool(value, ctx + ' ' + key);
      }
    }
    return negated;
  }

  /* ---------------------------------------------------------------- */
  /* Coordinate helpers                                                */
  /* ---------------------------------------------------------------- */

  private static pointOnWire(point: CircPoint, wire: CircWire): boolean {
    if (wire.from.y === wire.to.y) {
      const minX: number = Math.min(wire.from.x, wire.to.x);
      const maxX: number = Math.max(wire.from.x, wire.to.x);
      return point.y === wire.from.y && point.x >= minX && point.x <= maxX;
    }
    if (wire.from.x === wire.to.x) {
      const minY: number = Math.min(wire.from.y, wire.to.y);
      const maxY: number = Math.max(wire.from.y, wire.to.y);
      return point.x === wire.from.x && point.y >= minY && point.y <= maxY;
    }
    return false;
  }

  private static translateFacing(x: number, y: number, facing: string,
    dist: number, right: number): CircPoint {
    if (facing === 'east') {
      return { x: x + dist, y: y + right };
    }
    if (facing === 'west') {
      return { x: x - dist, y: y - right };
    }
    if (facing === 'south') {
      return { x: x - right, y: y + dist };
    }
    return { x: x + right, y: y - dist };
  }

  private static gateInputOffset(inputs: number, index: number, size: number,
    facing: string, bonusWidth: number, negateOutput: boolean,
    negatedInput: boolean): CircPoint {
    let skipStart: number;
    let skipDist: number;
    let skipLowerEven: number;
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
    } else {
      skipStart = -5;
      skipDist = 10;
      skipLowerEven = 10;
    }
    let dy: number;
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
    const dx: number = size + bonusWidth + (negateOutput ? 10 : 0) +
      (negatedInput ? 10 : 0);
    if (facing === 'north') {
      return { x: dy, y: dx };
    }
    if (facing === 'south') {
      return { x: dy, y: -dx };
    }
    if (facing === 'west') {
      return { x: dx, y: dy };
    }
    return { x: -dx, y: dy };
  }

  /* ---------------------------------------------------------------- */
  /* Attribute parsing                                                 */
  /* ---------------------------------------------------------------- */

  private static readAttr(component: CircComponent, name: string): string | undefined {
    const attrs: Record<string, string> = component.attributes;
    const value: string | undefined = attrs[name];
    return value;
  }

  private static readLabel(component: CircComponent): string {
    const value: string | undefined = CircuitSimulationMapper.readAttr(component, 'label');
    return value === undefined ? '' : value;
  }

  private static parseBool(raw: string, ctx: string): boolean {
    const value: string = raw.trim().toLowerCase();
    if (value === 'true') {
      return true;
    }
    if (value === 'false') {
      return false;
    }
    throw new Error(ctx + ': expected true or false, found "' + raw + '"');
  }

  private static readBool(component: CircComponent, name: string,
    defaultValue: boolean, ctx: string): boolean {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, name);
    if (raw === undefined) {
      return defaultValue;
    }
    return CircuitSimulationMapper.parseBool(raw, ctx + ' ' + name);
  }

  private static parseInt(raw: string, ctx: string): number {
    const value: string = raw.trim();
    if (!/^[+-]?\d+$/.test(value)) {
      throw new Error(ctx + ': invalid integer "' + raw + '"');
    }
    const parsed: number = Number(value);
    if (!Number.isSafeInteger(parsed)) {
      throw new Error(ctx + ': integer out of range "' + raw + '"');
    }
    return parsed;
  }

  private static readWidth(component: CircComponent, defaultValue: number,
    ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'width');
    if (raw === undefined) {
      return defaultValue;
    }
    let value: string = raw.trim();
    if (value.startsWith('/')) {
      value = value.substring(1);
    }
    const width: number = CircuitSimulationMapper.parseInt(value, ctx + ' width');
    if (width < 1 || width > MAX_WIDTH) {
      throw new Error(ctx + ': width must be in 1..' + MAX_WIDTH);
    }
    return width;
  }

  private static readSelectWidth(component: CircComponent, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'select');
    if (raw === undefined) {
      return 1;
    }
    let value: string = raw.trim();
    if (value.startsWith('/')) {
      value = value.substring(1);
    }
    const width: number = CircuitSimulationMapper.parseInt(value, ctx + ' select');
    if (width < 1) {
      throw new Error(ctx + ': select width must be at least 1');
    }
    if (width > MAX_SELECT_WIDTH) {
      throw new Error(ctx + ': select width ' + width +
        ' needs more than ' + MAX_WIDTH + ' ports, which is not supported');
    }
    return width;
  }

  private static readFacing(component: CircComponent, defaultValue: string,
    ctx: string): string {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'facing');
    if (raw === undefined) {
      return defaultValue;
    }
    const value: string = raw.trim().toLowerCase();
    if (value !== 'east' && value !== 'west' && value !== 'north' && value !== 'south') {
      throw new Error(ctx + ': invalid facing "' + raw + '"');
    }
    return value;
  }

  private static readGateSize(component: CircComponent, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'size');
    if (raw === undefined) {
      return 50;
    }
    const text: string = raw.trim().toLowerCase();
    if (text === 'narrow') {
      return 30;
    }
    if (text === 'normal') {
      return 50;
    }
    if (text === 'wide') {
      return 70;
    }
    const size: number = CircuitSimulationMapper.parseInt(raw, ctx + ' size');
    if (size !== 30 && size !== 50 && size !== 70) {
      throw new Error(ctx + ': gate size must be 30, 50 or 70, found "' + raw + '"');
    }
    return size;
  }

  private static readNotSize(component: CircComponent, ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'size');
    if (raw === undefined) {
      return 30;
    }
    const text: string = raw.trim().toLowerCase();
    if (text === 'narrow') {
      return 20;
    }
    if (text === 'wide') {
      return 30;
    }
    const size: number = CircuitSimulationMapper.parseInt(raw, ctx + ' size');
    if (size !== 20 && size !== 30) {
      throw new Error(ctx + ': NOT gate size must be 20 or 30, found "' + raw + '"');
    }
    return size;
  }

  private static readPlexerSize(component: CircComponent, defaultValue: number,
    ctx: string): number {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'size');
    if (raw === undefined) {
      return defaultValue;
    }
    const text: string = raw.trim().toLowerCase();
    if (text === 'narrow') {
      return 20;
    }
    if (text === 'wide') {
      return 40;
    }
    const size: number = CircuitSimulationMapper.parseInt(raw, ctx + ' size');
    if (size !== 20 && size !== 40) {
      throw new Error(ctx + ': plexer size must be 20 or 40, found "' + raw + '"');
    }
    return size;
  }

  private static readSelectLoc(component: CircComponent, ctx: string): string {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'selloc');
    if (raw === undefined) {
      return 'bl';
    }
    const value: string = raw.trim().toLowerCase();
    if (value !== 'bl' && value !== 'tr') {
      throw new Error(ctx + ': invalid select location "' + raw + '"');
    }
    return value;
  }

  private static checkGateOutput(component: CircComponent, ctx: string): void {
    const raw: string | undefined = CircuitSimulationMapper.readAttr(component, 'out');
    if (raw === undefined) {
      return;
    }
    const value: string = raw.trim().toLowerCase();
    if (value !== '01') {
      throw new Error(ctx + ': tri-state gate output "' + raw + '" is not supported');
    }
  }

  private static checkPlexerDisabled(component: CircComponent, allowDefaultEnable: boolean,
    ctx: string): boolean {
    const disabledRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'disabled');
    if (disabledRaw === undefined) {
      return allowDefaultEnable;
    }
    const value: string = disabledRaw.trim().toLowerCase();
    if (value === '0') {
      return true;
    }
    if (value === 'z') {
      return false;
    }
    throw new Error(ctx + ': invalid disabled value "' + disabledRaw + '"');
  }

  private static parseValueBits(raw: string, width: number, ctx: string): boolean[] {
    let text: string = raw.trim();
    if (text.length === 0) {
      throw new Error(ctx + ': empty numeric value');
    }
    let negative: boolean = false;
    if (text.startsWith('-')) {
      negative = true;
      text = text.substring(1);
    } else if (text.startsWith('+')) {
      text = text.substring(1);
    }
    let base: number = 10;
    let digits: string = text;
    const lower: string = text.toLowerCase();
    if (lower.startsWith('0x')) {
      base = 16;
      digits = text.substring(2);
    } else if (lower.startsWith('0b')) {
      base = 2;
      digits = text.substring(2);
    } else if (lower.startsWith('0o')) {
      base = 8;
      digits = text.substring(2);
    } else if (text.length > 1 && text.startsWith('0')) {
      base = 8;
      digits = text.substring(1);
    }
    if (digits.length === 0) {
      throw new Error(ctx + ': invalid numeric value "' + raw + '"');
    }
    const bits: boolean[] = new Array<boolean>(width);
    for (let i: number = 0; i < width; i++) {
      bits[i] = false;
    }
    for (let i: number = 0; i < digits.length; i++) {
      const digit: number = CircuitSimulationMapper.digitValue(digits.charAt(i), base);
      if (digit < 0) {
        throw new Error(ctx + ': invalid digit in value "' + raw + '"');
      }
      CircuitSimulationMapper.mulAddBits(bits, base, digit);
    }
    if (negative) {
      CircuitSimulationMapper.twosComplement(bits);
    }
    return bits;
  }

  private static digitValue(ch: string, base: number): number {
    let value: number = -1;
    if (ch >= '0' && ch <= '9') {
      value = ch.charCodeAt(0) - 48;
    } else if (ch >= 'a' && ch <= 'f') {
      value = ch.charCodeAt(0) - 87;
    } else if (ch >= 'A' && ch <= 'F') {
      value = ch.charCodeAt(0) - 55;
    }
    if (value < 0 || value >= base) {
      return -1;
    }
    return value;
  }

  private static mulAddBits(bits: boolean[], base: number, add: number): void {
    let carry: number = add;
    for (let i: number = 0; i < bits.length; i++) {
      const current: number = (bits[i] ? 1 : 0) * base + carry;
      bits[i] = (current & 1) === 1;
      carry = Math.floor(current / 2);
    }
  }

  private static twosComplement(bits: boolean[]): void {
    let carry: number = 1;
    for (let i: number = 0; i < bits.length; i++) {
      const value: number = (bits[i] ? 0 : 1) + carry;
      bits[i] = (value & 1) === 1;
      carry = Math.floor(value / 2);
    }
  }

  private static componentContext(component: CircComponent, index: number): string {
    return 'Component c' + index + ' ("' + component.name + '"' +
      (component.lib.length > 0 ? ', lib ' + component.lib : '') +
      ' at ' + pointKey(component.loc) + ')';
  }

  private static componentError(component: CircComponent, index: number,
    message: string): Error {
    return new Error(CircuitSimulationMapper.componentContext(component, index) + ': ' + message);
  }
}

/** One-bit selector index; any X/E bit or overflow yields -1. */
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

export function mapCircCircuit(circuit: CircCircuit): CircuitMappingResult {
  return CircuitSimulationMapper.mapCircuit(circuit);
}
