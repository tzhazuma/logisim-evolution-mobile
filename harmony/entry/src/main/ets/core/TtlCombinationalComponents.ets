/**
 * Logisim Mobile - combinational TTL 74-series component factories.
 *
 * Pin order, physical pin numbers, unused pins, inout pins, canonical port offsets,
 * output propagation delays and per-device logic follow the upstream
 * com.cburch.logisim.std.ttl sources.  Ports are emitted in upstream port-index
 * order: physical pins 1..N with unused and power pins omitted, followed by GND
 * and VCC when the VccGndPorts attribute is true.  Geometry is computed for the
 * requested facing using the upstream AbstractTtlGate formulas (east is the
 * default).
 *
 * Four-state semantics:
 *   - Gate-array devices use Value.and/or/xor/not (X and E both normalize to E
 *     for indeterminate results, as in the rest of this core).
 *   - High impedance / open-drain release is represented by UNKNOWN (X), matching
 *     the upstream TTL models; ERROR (E) is only produced where upstream drives
 *     ERROR or where Value operations propagate an invalid value.
 *   - Truth-table devices that compare inputs with Value.TRUE / Value.FALSE treat
 *     X and E as the inactive level exactly where upstream does.
 *   - Output delays are per-port and mirror the upstream state.setPort delays
 *     (default 1 batch; 7410/7411/7427 use 2; 7413/7418/7420/7421 use 3/4;
 *     7451/7454 use 3; 7458 uses 5; 7464 uses 7; 7447 uses PlexersLibrary.DELAY).
 *
 * 7447 exposes BI/RBO as an inout port.  74245 and 74640 expose all 16 data
 * pins as inout ports; each inout port reads through nodeIndex (input side) and
 * drives through inoutNodeIndex (output side).
 *
 * The remaining sequential TTL devices are intentionally not implemented here.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { Value } from './Value';

/** Port direction strings used by TtlPortDefinition. */
export const TTL_PORT_INPUT: string = 'input';
export const TTL_PORT_OUTPUT: string = 'output';
export const TTL_PORT_INOUT: string = 'inout';

/** Upstream PlexersLibrary.DELAY, used by the 7447 segment and BI/RBO outputs. */
const PLEXER_DELAY: number = 3;

const NO_PINS: number[] = [];
const NO_DELAYS: number[] = [];

const GATE_AND: number = 0;
const GATE_OR: number = 1;
const GATE_XOR: number = 2;

const Q2_NAMES: string[] = [
  '1A', '1B', '1Y', '2A', '2B', '2Y', '3Y', '3A', '3B', '4Y', '4A', '4B'
];

const HEX_NAMES: string[] = [
  '1A', '1Y', '2A', '2Y', '3A', '3Y', '4Y', '4A', '5Y', '5A', '6Y', '6A'
];

const T3_NAMES: string[] = [
  '1A', '1B', '2A', '2B', '2C', '2Y', '3Y', '3A', '3B', '3C', '1Y', '1C'
];

const N7402_NAMES: string[] = [
  '1Y', '1A', '1B', '2Y', '2A', '2B', '3A', '3B', '3Y', '4A', '4B', '4Y'
];

const N7413_NAMES: string[] = [
  'A0', 'B0', 'C0', 'D0', 'Y0', 'Y1', 'D1', 'C1', 'B1', 'A1'
];

const N7430_NAMES: string[] = [
  'A', 'B', 'C', 'D', 'E', 'F', 'Y', 'G', 'H'
];

const N7438_NAMES: string[] = [
  '1A', '1B', '1Y', '2A', '2B', '2Y', '3Y', '3A', '3B', '4Y', '4A', '4B'
];

const N7442_NAMES: string[] = [
  'O0', 'O1', 'O2', 'O3', 'O4', 'O5', 'O6', 'O7', 'O8', 'O9',
  'D', 'C', 'B', 'A'
];

const N7447_NAMES: string[] = [
  'B', 'C', 'LT', 'BI/RBO', 'RBI', 'D', 'A',
  'e', 'd', 'c', 'b', 'a', 'g', 'f'
];

const N7451_NAMES: string[] = [
  'A1', 'A2', 'B2', 'C2', 'D2', 'Y2', 'Y1', 'C1', 'D1', 'B1'
];

const N7454_NAMES: string[] = [
  'A', 'C', 'D', 'E', 'F', 'Y', 'G', 'H', 'B'
];

const N7458_NAMES: string[] = [
  'A0', 'A1', 'B1', 'C1', 'D1', 'Y1', 'Y0', 'D0', 'E0', 'F0', 'B0', 'C0'
];

const N7464_NAMES: string[] = [
  'A', 'E', 'F', 'G', 'H', 'I', 'Y', 'J', 'K', 'B', 'C', 'D'
];

const N7485_NAMES: string[] = [
  'B3', 'A<B', 'A=B', 'A>B', 'A>B', 'A=B', 'A<B',
  'B0', 'A0', 'B1', 'A1', 'A2', 'B2', 'A3'
];

const N7487_NAMES: string[] = [
  'C', 'A1', 'Y1', 'A2', 'Y2', 'B', 'Y3', 'A3', 'Y4', 'A4'
];

const N74138_NAMES: string[] = [
  'A', 'B', 'C', 'nG2A Enable (active LOW)', 'nG2B Enable (active LOW)',
  'G1 Enable (active HIGH)', 'nY7', 'nY6', 'nY5', 'nY4', 'nY3', 'nY2',
  'nY1', 'nY0'
];

const N74139_NAMES: string[] = [
  '1nG Enable (active LOW)', '1A', '1B', '1nY0', '1nY1', '1nY2', '1nY3',
  '2nY3', '2nY2', '2nY1', '2nY0', '2B', '2A', '2nG Enable (active LOW)'
];

const N74148_NAMES: string[] = [
  'nI4', 'nI5', 'nI6', 'nI7', 'nEI', 'nA2', 'nA1', 'nA0',
  'nI0', 'nI1', 'nI2', 'nI3', 'nGS', 'nEO'
];

const N74151_NAMES: string[] = [
  'D3', 'D2', 'D1', 'D0', 'Y', 'W', 'nG', 'C', 'B', 'A', 'D7', 'D6', 'D5', 'D4'
];

const N74153_NAMES: string[] = [
  'n1E', 'S1', '1D3', '1D2', '1D1', '1D0', '1Y', '2Y',
  '2D0', '2D1', '2D2', '2D3', 'S0', 'n2E'
];

const N74157_NAMES: string[] = [
  'SELECT', '1A', '1B', '1Y', '2A', '2B', '2Y', '3Y', '3B', '3A', '4Y',
  '4B', '4A', 'nSTROBE (active LOW)'
];

const N74181_NAMES: string[] = [
  'B0', 'A0', 'S3', 'S2', 'S1', 'S0', 'nCi', 'M', 'F0', 'F1', 'F2',
  'F3', 'A=B', 'Pn', 'Co', 'Gn', 'B3', 'A3', 'B2', 'A2', 'B1', 'A1'
];

const N74182_NAMES: string[] = [
  'G1', 'P1', 'G0', 'P0', 'G3', 'P3', 'P', 'Cnz', 'G', 'Cny', 'Cnx',
  'Cn', 'G2', 'P2'
];

const N74240_NAMES: string[] = [
  'n1G', '1A1', 'n2Y4', '1A2', 'n2Y3', '1A3', 'n2Y2', '1A4', 'n2Y1',
  '2A1', 'n1Y4', '2A2', 'n1Y3', '2A3', 'n1Y2', '2A4', 'n1Y1', 'n2G'
];

const N74241_NAMES: string[] = [
  'n1G', '1A1', '2Y4', '1A2', '2Y3', '1A3', '2Y2', '1A4', '2Y1',
  '2A1', '1Y4', '2A2', '1Y3', '2A3', '1Y2', '2A4', '1Y1', '2G'
];

const N74244_NAMES: string[] = [
  'n1G', '1A1', '2Y4', '1A2', '2Y3', '1A3', '2Y2', '1A4', '2Y1',
  '2A1', '1Y4', '2A2', '1Y3', '2A3', '1Y2', '2A4', '1Y1', 'n2G'
];

const N74245_NAMES: string[] = [
  'DIR', 'A1', 'A2', 'A3', 'A4', 'A5', 'A6', 'A7', 'A8',
  'B8', 'B7', 'B6', 'B5', 'B4', 'B3', 'B2', 'B1', 'nOE'
];

const N74257_NAMES: string[] = [
  'S', '1I0', '1I1', '1Y', '2I0', '2I1', '2Y', '3Y',
  '3I1', '3I0', '4Y', '4I1', '4I0', 'nOE (Output enable, active low)'
];

const N74266_NAMES: string[] = [
  '1A', '1B', '1Y', '2Y', '2A', '2B', '3A', '3B', '3Y', '4Y', '4A', '4B'
];

const N74283_NAMES: string[] = [
  '∑2', 'B2', 'A2', '∑1', 'A1', 'B1', 'CIN', 'C4',
  '∑4', 'B4', 'A4', '∑3', 'A3', 'B3'
];

const N74365_NAMES: string[] = [
  'nOE1', '1A', '1Y', '2A', '2Y', '3A', '3Y',
  '4Y', '4A', '5Y', '5A', '6Y', '6A', 'nOE2'
];

const N74541_NAMES: string[] = [
  'nOE1', 'A1', 'A2', 'A3', 'A4', 'A5', 'A6', 'A7', 'A8',
  'Y8', 'Y7', 'Y6', 'Y5', 'Y4', 'Y3', 'Y2', 'Y1', 'nOE2'
];

const N74640_NAMES: string[] = [
  'DIR', 'A1', 'A2', 'A3', 'A4', 'A5', 'A6', 'A7', 'A8',
  'B8', 'B7', 'B6', 'B5', 'B4', 'B3', 'B2', 'B1', 'nOE'
];

const N74688_NAMES: string[] = [
  'nE', 'P0', 'Q0', 'P1', 'Q1', 'P2', 'Q2', 'P3', 'Q3',
  'P4', 'Q4', 'P5', 'Q5', 'P6', 'Q6', 'P7', 'Q7', 'nP=Q'
];

const N744075_NAMES: string[] = [
  '2A', '2B', '1A', '1B', '1C', '1Y', '2C', '2Y', '3Y', '3A', '3B', '3C'
];

/** One upstream port plus the node pin(s) it binds to. */
export class TtlPortDefinition {
  readonly name: string;
  readonly direction: string;
  readonly isOutput: boolean;
  readonly isInout: boolean;
  readonly width: number;
  readonly dx: number;
  readonly dy: number;
  readonly upstreamIndex: number;
  readonly nodeIndex: number;
  readonly inoutNodeIndex: number | undefined;
  readonly physicalPin: number;
  readonly delay: number;

  constructor(name: string, direction: string, isOutput: boolean, isInout: boolean,
    width: number, dx: number, dy: number, upstreamIndex: number,
    nodeIndex: number, inoutNodeIndex: number | undefined,
    physicalPin: number, delay: number) {
    this.name = name;
    this.direction = direction;
    this.isOutput = isOutput;
    this.isInout = isInout;
    this.width = width;
    this.dx = dx;
    this.dy = dy;
    this.upstreamIndex = upstreamIndex;
    this.nodeIndex = nodeIndex;
    this.inoutNodeIndex = inoutNodeIndex;
    this.physicalPin = physicalPin;
    this.delay = delay;
  }

  input(): boolean {
    return this.direction !== TTL_PORT_OUTPUT;
  }

  output(): boolean {
    return this.direction !== TTL_PORT_INPUT;
  }

  inputNodeIndex(): number {
    if (this.isOutput) {
      return -1;
    }
    return this.nodeIndex;
  }

  outputNodeIndex(): number {
    if (this.isOutput) {
      return this.nodeIndex;
    }
    if (this.isInout && this.inoutNodeIndex !== undefined) {
      return this.inoutNodeIndex;
    }
    return -1;
  }
}

/** Factory result consumed by the mapper. */
export class TtlCombinationalDefinition {
  readonly componentName: string;
  readonly id: string;
  readonly node: ComponentNode;
  readonly ports: TtlPortDefinition[];
  readonly pinCount: number;
  readonly width: number;
  readonly height: number;
  readonly facing: string;
  readonly vccGndPorts: boolean;

  constructor(componentName: string, id: string, node: ComponentNode,
    ports: TtlPortDefinition[], pinCount: number, width: number,
    height: number, facing: string, vccGndPorts: boolean) {
    this.componentName = componentName;
    this.id = id;
    this.node = node;
    this.ports = ports.slice();
    this.pinCount = pinCount;
    this.width = width;
    this.height = height;
    this.facing = facing;
    this.vccGndPorts = vccGndPorts;
  }

  port(name: string): TtlPortDefinition | null {
    const lower: string = name.toLowerCase();
    let fallback: TtlPortDefinition | null = null;
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].name === name) {
        return this.ports[i];
      }
      if (fallback === null && this.ports[i].name.toLowerCase() === lower) {
        fallback = this.ports[i];
      }
    }
    return fallback;
  }

  portAtPhysicalPin(pin: number): TtlPortDefinition | null {
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].physicalPin === pin) {
        return this.ports[i];
      }
    }
    return null;
  }

  portAtUpstreamIndex(index: number): TtlPortDefinition | null {
    if (index < 0 || index >= this.ports.length) {
      return null;
    }
    return this.ports[index];
  }

  inputPorts(): TtlPortDefinition[] {
    const out: TtlPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (!this.ports[i].isOutput) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  outputPorts(): TtlPortDefinition[] {
    const out: TtlPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isOutput || this.ports[i].isInout) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }

  inoutPorts(): TtlPortDefinition[] {
    const out: TtlPortDefinition[] = [];
    for (let i: number = 0; i < this.ports.length; i++) {
      if (this.ports[i].isInout) {
        out.push(this.ports[i]);
      }
    }
    return out;
  }
}

class TtlPoint {
  readonly dx: number;
  readonly dy: number;

  constructor(dx: number, dy: number) {
    this.dx = dx;
    this.dy = dy;
  }
}

/** Upstream port-index read/write view of a component's evaluate() arrays. */
class TtlContext {
  readonly inputByPort: number[];
  readonly outputByPort: number[];

  constructor(inputByPort: number[], outputByPort: number[]) {
    this.inputByPort = inputByPort;
    this.outputByPort = outputByPort;
  }

  read(inputs: Value[], port: number): Value {
    if (port < 0 || port >= this.inputByPort.length) {
      return Value.UNKNOWN;
    }
    const index: number = this.inputByPort[port];
    if (index < 0 || index >= inputs.length) {
      return Value.UNKNOWN;
    }
    return inputs[index];
  }

  write(outputs: Value[], port: number, value: Value): void {
    if (port < 0 || port >= this.outputByPort.length) {
      return;
    }
    const index: number = this.outputByPort[port];
    if (index < 0 || index >= outputs.length) {
      return;
    }
    outputs[index] = value;
  }
}

type TtlPropagate = (ctx: TtlContext, inputs: Value[], outputs: Value[]) => void;

class TtlEvaluator implements Evaluator {
  private readonly ctx: TtlContext;
  private readonly propagate: TtlPropagate;
  private readonly checkPower: boolean;
  private readonly gndPort: number;
  private readonly vccPort: number;

  constructor(ctx: TtlContext, propagate: TtlPropagate, vccGndPorts: boolean,
    gndPort: number, vccPort: number) {
    this.ctx = ctx;
    this.propagate = propagate;
    this.checkPower = vccGndPorts;
    this.gndPort = gndPort;
    this.vccPort = vccPort;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    const count: number = node.outputCount();
    const outputs: Value[] = new Array<Value>(count);
    for (let i: number = 0; i < count; i++) {
      outputs[i] = Value.UNKNOWN;
    }
    if (this.checkPower) {
      const gnd: Value = this.ctx.read(inputs, this.gndPort);
      const vcc: Value = this.ctx.read(inputs, this.vccPort);
      if (!gnd.equals(Value.FALSE) || !vcc.equals(Value.TRUE)) {
        return outputs;
      }
    }
    this.propagate(this.ctx, inputs, outputs);
    return outputs;
  }
}

class TtlChipSpec {
  readonly id: string;
  readonly pinCount: number;
  readonly height: number;
  readonly outputPins: number[];
  readonly inoutPins: number[];
  readonly unusedPins: number[];
  readonly portNames: string[];
  readonly portDelays: number[];
  readonly propagate: TtlPropagate;

  constructor(id: string, pinCount: number, height: number,
    outputPins: number[], inoutPins: number[], unusedPins: number[],
    portNames: string[], portDelays: number[], propagate: TtlPropagate) {
    this.id = id;
    this.pinCount = pinCount;
    this.height = height;
    this.outputPins = outputPins;
    this.inoutPins = inoutPins;
    this.unusedPins = unusedPins;
    this.portNames = portNames;
    this.portDelays = portDelays;
    this.propagate = propagate;
  }
}

function attrValue(attributes: Record<string, string>, name: string): string | undefined {
  if (attributes === null || attributes === undefined) {
    return undefined;
  }
  const direct: string | undefined = attributes[name];
  if (direct !== undefined && direct !== null) {
    return direct;
  }
  const lower: string = name.toLowerCase();
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === lower) {
      const value: string | undefined = attributes[keys[i]];
      if (value !== undefined && value !== null) {
        return value;
      }
    }
  }
  return undefined;
}

function readBoolAttr(attributes: Record<string, string>, name: string,
  defaultValue: boolean): boolean {
  const raw: string | undefined = attrValue(attributes, name);
  if (raw === undefined) {
    return defaultValue;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'true' || value === '1' || value === 'yes') {
    return true;
  }
  if (value === 'false' || value === '0' || value === 'no' || value === '') {
    return false;
  }
  throw new Error('TTL attribute "' + name + '" is not a boolean: "' + raw + '"');
}

function readFacing(attributes: Record<string, string>): string {
  const raw: string | undefined = attrValue(attributes, 'facing');
  if (raw === undefined) {
    return 'east';
  }
  const value: string = raw.trim().toLowerCase();
  if (value === 'east' || value === 'west' ||
    value === 'north' || value === 'south') {
    return value;
  }
  throw new Error('TTL facing is invalid: "' + raw + '"');
}

function readVccGnd(attributes: Record<string, string>): boolean {
  let primary: string | undefined = attrValue(attributes, 'VccGndPorts');
  if (primary === undefined) {
    primary = attrValue(attributes, 'vcc_gnd_ports');
  }
  if (primary !== undefined) {
    const normalized: string = primary.trim().toLowerCase();
    if (normalized === 'true' || normalized === '1' || normalized === 'yes') {
      return true;
    }
    if (normalized === 'false' || normalized === '0' ||
      normalized === 'no' || normalized === '') {
      return false;
    }
    throw new Error('TTL attribute "VccGndPorts" is not a boolean: "' + primary + '"');
  }
  return readBoolAttr(attributes, 'vccgnd', false);
}

function containsPin(pins: number[], pin: number): boolean {
  for (let i: number = 0; i < pins.length; i++) {
    if (pins[i] === pin) {
      return true;
    }
  }
  return false;
}

function portGeometry(pin: number, pinCount: number, width: number,
  height: number, facing: string): TtlPoint {
  const index: number = pin - 1;
  const half: number = Math.floor(pinCount / 2);
  let dx: number = 0;
  let dy: number = 0;
  if (index < half) {
    if (facing === 'east') {
      dx = index * 20 + 10;
      dy = height - 30;
    } else if (facing === 'west') {
      dx = -10 - 20 * index;
      dy = 30 - height;
    } else if (facing === 'north') {
      dx = width - 30;
      dy = -10 - 20 * index;
    } else {
      dx = 30 - width;
      dy = index * 20 + 10;
    }
  } else {
    const other: number = index - half;
    if (facing === 'east') {
      dx = width - other * 20 - 10;
      dy = -30;
    } else if (facing === 'west') {
      dx = -width + other * 20 + 10;
      dy = 30;
    } else if (facing === 'north') {
      dx = -30;
      dy = -height + other * 20 + 10;
    } else {
      dx = 30;
      dy = height - other * 20 - 10;
    }
  }
  return new TtlPoint(dx, dy);
}

function delayForPort(spec: TtlChipSpec, portIndex: number): number {
  if (spec.portDelays.length === 0) {
    return MIN_DELAY;
  }
  if (portIndex >= 0 && portIndex < spec.portDelays.length) {
    const delay: number = spec.portDelays[portIndex];
    if (Number.isSafeInteger(delay) && delay >= MIN_DELAY) {
      return delay;
    }
  }
  return MIN_DELAY;
}

function buildDefinition(spec: TtlChipSpec, id: string,
  attributes: Record<string, string>): TtlCombinationalDefinition {
  const facing: string = readFacing(attributes);
  const vccGnd: boolean = readVccGnd(attributes);
  const pinCount: number = spec.pinCount;
  const height: number = spec.height;
  const width: number = pinCount * 10;
  const gndPin: number = Math.floor(pinCount / 2);
  const vccPin: number = pinCount;

  let signalCount: number = 0;
  for (let pin: number = 1; pin <= pinCount; pin++) {
    if (pin === gndPin || pin === vccPin) {
      continue;
    }
    if (containsPin(spec.unusedPins, pin)) {
      continue;
    }
    signalCount += 1;
  }
  const totalPorts: number = signalCount + (vccGnd ? 2 : 0);
  if (spec.portNames.length > 0 && spec.portNames.length !== signalCount) {
    throw new Error('TTL ' + spec.id + ': expected ' + signalCount +
      ' port names, got ' + spec.portNames.length);
  }
  if (spec.portDelays.length > 0 && spec.portDelays.length !== signalCount) {
    throw new Error('TTL ' + spec.id + ': expected ' + signalCount +
      ' port delays, got ' + spec.portDelays.length);
  }

  const defs: TtlPortDefinition[] = [];
  const inputs: Port[] = [];
  const outputs: Port[] = [];
  const inputByPort: number[] = new Array<number>(totalPorts);
  const outputByPort: number[] = new Array<number>(totalPorts);
  for (let i: number = 0; i < totalPorts; i++) {
    inputByPort[i] = -1;
    outputByPort[i] = -1;
  }

  let portIndex: number = 0;
  for (let pin: number = 1; pin <= pinCount; pin++) {
    if (pin === gndPin || pin === vccPin) {
      continue;
    }
    if (containsPin(spec.unusedPins, pin)) {
      continue;
    }
    const isOutput: boolean = containsPin(spec.outputPins, pin);
    const isInout: boolean = containsPin(spec.inoutPins, pin);
    if (isOutput && isInout) {
      throw new Error('TTL ' + spec.id + ': pin ' + pin +
        ' cannot be both output and inout');
    }
    const name: string = spec.portNames.length > 0 ?
      spec.portNames[portIndex] : ('pin' + pin);
    const point: TtlPoint = portGeometry(pin, pinCount, width, height, facing);
    const delay: number = delayForPort(spec, portIndex);
    if (isInout) {
      const inIndex: number = inputs.length;
      inputs.push(new Port(1));
      inputByPort[portIndex] = inIndex;
      const outIndex: number = outputs.length;
      outputs.push(new Port(1, delay));
      outputByPort[portIndex] = outIndex;
      defs.push(new TtlPortDefinition(name, TTL_PORT_INOUT, false, true, 1,
        point.dx, point.dy, portIndex, inIndex, outIndex, pin, delay));
    } else if (isOutput) {
      const outIndex: number = outputs.length;
      outputs.push(new Port(1, delay));
      outputByPort[portIndex] = outIndex;
      defs.push(new TtlPortDefinition(name, TTL_PORT_OUTPUT, true, false, 1,
        point.dx, point.dy, portIndex, outIndex, undefined, pin, delay));
    } else {
      const inIndex: number = inputs.length;
      inputs.push(new Port(1));
      inputByPort[portIndex] = inIndex;
      defs.push(new TtlPortDefinition(name, TTL_PORT_INPUT, false, false, 1,
        point.dx, point.dy, portIndex, inIndex, undefined, pin, delay));
    }
    portIndex += 1;
  }

  if (vccGnd) {
    const gndPoint: TtlPoint = portGeometry(gndPin, pinCount, width, height, facing);
    const gndIndex: number = inputs.length;
    inputs.push(new Port(1));
    inputByPort[portIndex] = gndIndex;
    defs.push(new TtlPortDefinition('GND', TTL_PORT_INPUT, false, false, 1,
      gndPoint.dx, gndPoint.dy, portIndex, gndIndex, undefined, gndPin, MIN_DELAY));
    portIndex += 1;

    const vccPoint: TtlPoint = portGeometry(vccPin, pinCount, width, height, facing);
    const vccIndex: number = inputs.length;
    inputs.push(new Port(1));
    inputByPort[portIndex] = vccIndex;
    defs.push(new TtlPortDefinition('VCC', TTL_PORT_INPUT, false, false, 1,
      vccPoint.dx, vccPoint.dy, portIndex, vccIndex, undefined, vccPin, MIN_DELAY));
    portIndex += 1;
  }

  const ctx: TtlContext = new TtlContext(inputByPort, outputByPort);
  const evaluator: TtlEvaluator = new TtlEvaluator(ctx, spec.propagate,
    vccGnd, signalCount, signalCount + 1);
  const node: ComponentNode = new ComponentNode(id, inputs, outputs, evaluator);
  return new TtlCombinationalDefinition(spec.id, id, node, defs, pinCount,
    width, height, facing, vccGnd);
}

function boolValue(value: boolean): Value {
  return value ? Value.TRUE : Value.FALSE;
}

function readBool(ctx: TtlContext, inputs: Value[], port: number): boolean {
  return ctx.read(inputs, port).equals(Value.TRUE);
}

function readFalse(ctx: TtlContext, inputs: Value[], port: number): boolean {
  return ctx.read(inputs, port).equals(Value.FALSE);
}

function readKnown(ctx: TtlContext, inputs: Value[], port: number): boolean {
  const value: Value = ctx.read(inputs, port);
  return value.equals(Value.TRUE) || value.equals(Value.FALSE);
}

function writeBool(ctx: TtlContext, outputs: Value[], port: number,
  value: boolean): void {
  ctx.write(outputs, port, boolValue(value));
}

function applyGate(a: Value, b: Value, op: number): Value {
  if (op === GATE_AND) {
    return a.and(b);
  }
  if (op === GATE_OR) {
    return a.or(b);
  }
  return a.xor(b);
}

function xor3(a: boolean, b: boolean, c: boolean): boolean {
  return (a !== b) !== c;
}

/* ------------------------------------------------------------------ */
/* Gate-array devices                                                  */
/* ------------------------------------------------------------------ */

function propagateQuad2Op(ctx: TtlContext, inputs: Value[], outputs: Value[],
  op: number, invert: boolean): void {
  for (let i: number = 2; i < 6; i += 3) {
    let value: Value = applyGate(ctx.read(inputs, i - 1), ctx.read(inputs, i - 2), op);
    if (invert) {
      value = value.not();
    }
    ctx.write(outputs, i, value);
  }
  for (let i: number = 6; i < 12; i += 3) {
    let value: Value = applyGate(ctx.read(inputs, i + 1), ctx.read(inputs, i + 2), op);
    if (invert) {
      value = value.not();
    }
    ctx.write(outputs, i, value);
  }
}

function propagate7400(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_AND, true);
}

function propagate7402(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  for (let i: number = 0; i < 6; i += 3) {
    ctx.write(outputs, i,
      ctx.read(inputs, i + 1).or(ctx.read(inputs, i + 2)).not());
  }
  for (let i: number = 8; i < 12; i += 3) {
    ctx.write(outputs, i,
      ctx.read(inputs, i - 1).or(ctx.read(inputs, i - 2)).not());
  }
}

function propagate7404(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  for (let i: number = 1; i < 6; i += 2) {
    ctx.write(outputs, i, ctx.read(inputs, i - 1).not());
  }
  for (let i: number = 6; i < 12; i += 2) {
    ctx.write(outputs, i, ctx.read(inputs, i + 1).not());
  }
}

function openDrain7405(input: Value): Value {
  if (input.equals(Value.TRUE)) {
    return Value.FALSE;
  }
  if (input.equals(Value.FALSE)) {
    return Value.UNKNOWN;
  }
  return Value.ERROR;
}

function propagate7405(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  for (let i: number = 1; i < 6; i += 2) {
    ctx.write(outputs, i, openDrain7405(ctx.read(inputs, i - 1)));
  }
  for (let i: number = 6; i < 12; i += 2) {
    ctx.write(outputs, i, openDrain7405(ctx.read(inputs, i + 1)));
  }
}

function propagate7408(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_AND, false);
}

function propagate7410(ctx: TtlContext, inputs: Value[], outputs: Value[],
  inverted: boolean, isAnd: boolean): void {
  let value: Value = isAnd ?
    ctx.read(inputs, 2).and(ctx.read(inputs, 3).and(ctx.read(inputs, 4))) :
    ctx.read(inputs, 2).or(ctx.read(inputs, 3).or(ctx.read(inputs, 4)));
  ctx.write(outputs, 5, inverted ? value.not() : value);

  value = isAnd ?
    ctx.read(inputs, 0).and(ctx.read(inputs, 1).and(ctx.read(inputs, 11))) :
    ctx.read(inputs, 0).or(ctx.read(inputs, 1).or(ctx.read(inputs, 11)));
  ctx.write(outputs, 10, inverted ? value.not() : value);

  value = isAnd ?
    ctx.read(inputs, 7).and(ctx.read(inputs, 8).and(ctx.read(inputs, 9))) :
    ctx.read(inputs, 7).or(ctx.read(inputs, 8).or(ctx.read(inputs, 9)));
  ctx.write(outputs, 6, inverted ? value.not() : value);
}

function propagate7410Nand(ctx: TtlContext, inputs: Value[],
  outputs: Value[]): void {
  propagate7410(ctx, inputs, outputs, true, true);
}

function propagate7411(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate7410(ctx, inputs, outputs, false, true);
}

function propagate7427(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate7410(ctx, inputs, outputs, true, false);
}

function propagate7413(ctx: TtlContext, inputs: Value[], outputs: Value[],
  inverted: boolean): void {
  let value: Value = ctx.read(inputs, 0).and(ctx.read(inputs, 1)
    .and(ctx.read(inputs, 2).and(ctx.read(inputs, 3))));
  ctx.write(outputs, 4, inverted ? value.not() : value);
  value = ctx.read(inputs, 6).and(ctx.read(inputs, 7)
    .and(ctx.read(inputs, 8).and(ctx.read(inputs, 9))));
  ctx.write(outputs, 5, inverted ? value.not() : value);
}

function propagate7413Nand(ctx: TtlContext, inputs: Value[],
  outputs: Value[]): void {
  propagate7413(ctx, inputs, outputs, true);
}

function propagate7421And(ctx: TtlContext, inputs: Value[],
  outputs: Value[]): void {
  propagate7413(ctx, inputs, outputs, false);
}

function propagate7430(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const val1: Value = ctx.read(inputs, 0).and(ctx.read(inputs, 1)
    .and(ctx.read(inputs, 2).and(ctx.read(inputs, 3))));
  const val2: Value = val1.and(ctx.read(inputs, 4).and(ctx.read(inputs, 5)
    .and(ctx.read(inputs, 7).and(ctx.read(inputs, 8)))));
  ctx.write(outputs, 6, val2.not());
}

function propagate7432(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_OR, false);
}

function propagate7434(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  for (let i: number = 1; i < 6; i += 2) {
    ctx.write(outputs, i, ctx.read(inputs, i - 1));
  }
  for (let i: number = 6; i < 12; i += 2) {
    ctx.write(outputs, i, ctx.read(inputs, i + 1));
  }
}

function propagate7436(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_OR, true);
}

function openCollectorValue(logical: Value): Value {
  if (logical.equals(Value.TRUE)) {
    return Value.UNKNOWN;
  }
  if (logical.equals(Value.FALSE)) {
    return Value.FALSE;
  }
  return Value.ERROR;
}

function openCollector7438(a: Value, b: Value): Value {
  return openCollectorValue(a.and(b).not());
}

function propagate7438(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  ctx.write(outputs, 2, openCollector7438(
    ctx.read(inputs, 0), ctx.read(inputs, 1)));
  ctx.write(outputs, 5, openCollector7438(
    ctx.read(inputs, 3), ctx.read(inputs, 4)));
  ctx.write(outputs, 6, openCollector7438(
    ctx.read(inputs, 7), ctx.read(inputs, 8)));
  ctx.write(outputs, 9, openCollector7438(
    ctx.read(inputs, 10), ctx.read(inputs, 11)));
}

function propagate7486(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_XOR, false);
}

function propagate747266(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateQuad2Op(ctx, inputs, outputs, GATE_XOR, true);
}

/* ------------------------------------------------------------------ */
/* Decoders and display                                                */
/* ------------------------------------------------------------------ */

function propagate744x(ctx: TtlContext, inputs: Value[], outputs: Value[],
  mode: number): void {
  const aKnown: boolean = readKnown(ctx, inputs, 13);
  const bKnown: boolean = readKnown(ctx, inputs, 12);
  const cKnown: boolean = readKnown(ctx, inputs, 11);
  const dKnown: boolean = readKnown(ctx, inputs, 10);
  if (!aKnown || !bKnown || !cKnown || !dKnown) {
    for (let i: number = 0; i < 10; i++) {
      ctx.write(outputs, i, Value.UNKNOWN);
    }
    return;
  }
  let decode: number = 0;
  if (readBool(ctx, inputs, 13)) {
    decode |= 1;
  }
  if (readBool(ctx, inputs, 12)) {
    decode |= 2;
  }
  if (readBool(ctx, inputs, 11)) {
    decode |= 4;
  }
  if (readBool(ctx, inputs, 10)) {
    decode |= 8;
  }
  if (mode === 2) {
    const grayDecode: number[] = [2, 6, 7, 5, 4, 12, 13, 15, 14, 10];
    for (let i: number = 0; i < 10; i++) {
      ctx.write(outputs, i, decode === grayDecode[i] ? Value.FALSE : Value.TRUE);
    }
    return;
  }
  if (mode === 1) {
    decode -= 3;
  }
  for (let i: number = 0; i < 10; i++) {
    ctx.write(outputs, i, decode === i ? Value.FALSE : Value.TRUE);
  }
}

function propagate7442(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate744x(ctx, inputs, outputs, 0);
}

function propagate7443(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate744x(ctx, inputs, outputs, 1);
}

function propagate7444(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate744x(ctx, inputs, outputs, 2);
}

/* Active-low segment masks: bit 0=a, 1=b, 2=c, 3=d, 4=e, 5=f, 6=g. */
const SEGMENT_MASKS: number[] = [
  0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7C, 0x07,
  0x7F, 0x67, 0x58, 0x4C, 0x62, 0x69, 0x78, 0x00
];

function propagate7447(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const a: Value = ctx.read(inputs, 6);
  const b: Value = ctx.read(inputs, 0);
  const c: Value = ctx.read(inputs, 1);
  const d: Value = ctx.read(inputs, 5);
  let decode: number = -1;
  if (readKnown(ctx, inputs, 6) && readKnown(ctx, inputs, 0) &&
    readKnown(ctx, inputs, 1) && readKnown(ctx, inputs, 5)) {
    let powValue: number = 0;
    if (a.equals(Value.TRUE)) {
      powValue |= 1;
    }
    if (b.equals(Value.TRUE)) {
      powValue |= 2;
    }
    if (c.equals(Value.TRUE)) {
      powValue |= 4;
    }
    if (d.equals(Value.TRUE)) {
      powValue |= 8;
    }
    decode = powValue;
  }
  const original: number = decode;
  let inputValue: number = decode;
  if (readFalse(ctx, inputs, 3)) {
    inputValue = 15;
  } else if (readFalse(ctx, inputs, 2)) {
    inputValue = 8;
  } else if (readFalse(ctx, inputs, 4) && inputValue === 0) {
    inputValue = 15;
  }

  const segPorts: number[] = [11, 10, 9, 8, 7, 13, 12];
  if (inputValue < 0 || inputValue > 15) {
    for (let i: number = 0; i < segPorts.length; i++) {
      ctx.write(outputs, segPorts[i], Value.UNKNOWN);
    }
  } else {
    const mask: number = SEGMENT_MASKS[inputValue];
    for (let i: number = 0; i < segPorts.length; i++) {
      const lit: boolean = (mask & (1 << i)) !== 0;
      ctx.write(outputs, segPorts[i], lit ? Value.FALSE : Value.TRUE);
    }
  }

  const blankZero: boolean = readFalse(ctx, inputs, 4) && original === 0;
  const rbo: boolean = blankZero && !readFalse(ctx, inputs, 2);
  ctx.write(outputs, 3, rbo ? Value.FALSE : Value.UNKNOWN);
}

/* ------------------------------------------------------------------ */
/* AND-OR-INVERT / AND-OR gates                                        */
/* ------------------------------------------------------------------ */

function propagate7451(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  let val1: Value = ctx.read(inputs, 1).and(ctx.read(inputs, 2));
  let val2: Value = ctx.read(inputs, 3).and(ctx.read(inputs, 4));
  ctx.write(outputs, 5, val1.or(val2).not());
  val1 = ctx.read(inputs, 0).and(ctx.read(inputs, 9));
  val2 = ctx.read(inputs, 7).and(ctx.read(inputs, 8));
  ctx.write(outputs, 6, val1.or(val2).not());
}

function propagate7454(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const val1: Value = ctx.read(inputs, 0).and(ctx.read(inputs, 8));
  const val2: Value = ctx.read(inputs, 1).and(ctx.read(inputs, 2));
  const val3: Value = ctx.read(inputs, 3).and(ctx.read(inputs, 4));
  const val4: Value = ctx.read(inputs, 6).and(ctx.read(inputs, 7));
  ctx.write(outputs, 5, val1.or(val2.or(val3.or(val4))).not());
}

function propagate7458(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  let val1: Value = ctx.read(inputs, 1).and(ctx.read(inputs, 2));
  let val2: Value = ctx.read(inputs, 3).and(ctx.read(inputs, 4));
  ctx.write(outputs, 5, val1.or(val2));
  val1 = ctx.read(inputs, 0)
    .and(ctx.read(inputs, 11).and(ctx.read(inputs, 10)));
  val2 = ctx.read(inputs, 9)
    .and(ctx.read(inputs, 8).and(ctx.read(inputs, 7)));
  ctx.write(outputs, 6, val1.or(val2));
}

function propagate7464(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const val1: Value = ctx.read(inputs, 1).and(ctx.read(inputs, 2));
  const val2: Value = ctx.read(inputs, 3)
    .and(ctx.read(inputs, 4).and(ctx.read(inputs, 5)));
  const val3: Value = ctx.read(inputs, 7).and(ctx.read(inputs, 8));
  const val4: Value = ctx.read(inputs, 9).and(ctx.read(inputs, 10)
    .and(ctx.read(inputs, 11).and(ctx.read(inputs, 0))));
  const val5: Value = val1.or(val2.or(val3.or(val4)));
  ctx.write(outputs, 6, val5.not());
}

/* ------------------------------------------------------------------ */
/* Arithmetic, comparators and parity                                  */
/* ------------------------------------------------------------------ */

function propagate7485(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const a0: number = readBool(ctx, inputs, 8) ? 1 : 0;
  const a1: number = readBool(ctx, inputs, 10) ? 2 : 0;
  const a2: number = readBool(ctx, inputs, 11) ? 4 : 0;
  const a3: number = readBool(ctx, inputs, 13) ? 8 : 0;
  const b0: number = readBool(ctx, inputs, 7) ? 1 : 0;
  const b1: number = readBool(ctx, inputs, 9) ? 2 : 0;
  const b2: number = readBool(ctx, inputs, 12) ? 4 : 0;
  const b3: number = readBool(ctx, inputs, 0) ? 8 : 0;
  const a: number = a3 + a2 + a1 + a0;
  const b: number = b3 + b2 + b1 + b0;
  if (a > b) {
    ctx.write(outputs, 4, Value.TRUE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.FALSE);
  } else if (a < b) {
    ctx.write(outputs, 4, Value.FALSE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.TRUE);
  } else if (readBool(ctx, inputs, 2)) {
    ctx.write(outputs, 4, Value.FALSE);
    ctx.write(outputs, 5, Value.TRUE);
    ctx.write(outputs, 6, Value.FALSE);
  } else if (readBool(ctx, inputs, 1) && readBool(ctx, inputs, 3)) {
    ctx.write(outputs, 4, Value.FALSE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.FALSE);
  } else if (readBool(ctx, inputs, 1)) {
    ctx.write(outputs, 4, Value.FALSE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.TRUE);
  } else if (readBool(ctx, inputs, 3)) {
    ctx.write(outputs, 4, Value.TRUE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.FALSE);
  } else {
    ctx.write(outputs, 4, Value.TRUE);
    ctx.write(outputs, 5, Value.FALSE);
    ctx.write(outputs, 6, Value.TRUE);
  }
}

function propagate7487(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const b: Value = ctx.read(inputs, 5);
  const c: Value = ctx.read(inputs, 0);
  const ports: number[] = [1, 3, 7, 9];
  const outs: number[] = [2, 4, 6, 8];
  if (b.equals(Value.TRUE)) {
    const value: Value = c.not();
    for (let i: number = 0; i < outs.length; i++) {
      ctx.write(outputs, outs[i], value);
    }
  } else if (b.equals(Value.FALSE)) {
    if (c.equals(Value.TRUE)) {
      for (let i: number = 0; i < outs.length; i++) {
        ctx.write(outputs, outs[i], ctx.read(inputs, ports[i]));
      }
    } else if (c.equals(Value.FALSE)) {
      for (let i: number = 0; i < outs.length; i++) {
        ctx.write(outputs, outs[i], ctx.read(inputs, ports[i]).not());
      }
    } else {
      for (let i: number = 0; i < outs.length; i++) {
        ctx.write(outputs, outs[i], Value.ERROR);
      }
    }
  } else {
    for (let i: number = 0; i < outs.length; i++) {
      ctx.write(outputs, outs[i], Value.ERROR);
    }
  }
}

function propagate74181(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const a: boolean[] = [
    readBool(ctx, inputs, 1), readBool(ctx, inputs, 21),
    readBool(ctx, inputs, 19), readBool(ctx, inputs, 17)
  ];
  const b: boolean[] = [
    readBool(ctx, inputs, 0), readBool(ctx, inputs, 20),
    readBool(ctx, inputs, 18), readBool(ctx, inputs, 16)
  ];
  const bn: boolean[] = [!b[0], !b[1], !b[2], !b[3]];
  const s: boolean[] = [
    readBool(ctx, inputs, 5), readBool(ctx, inputs, 4),
    readBool(ctx, inputs, 3), readBool(ctx, inputs, 2)
  ];
  const ci: boolean = readBool(ctx, inputs, 6);
  const m: boolean = readBool(ctx, inputs, 7);

  const level1: boolean[] = new Array<boolean>(16);
  for (let i: number = 0; i < 4; i++) {
    level1[i] = a[i];
    level1[4 + i] = b[i];
    level1[8 + i] = bn[i];
    level1[12 + i] = s[i];
  }

  const x: boolean[] = new Array<boolean>(4);
  x[0] = pal32L1(level1, [0x00008011, 0x00004101]);
  x[1] = pal32L1(level1, [0x00008022, 0x00004202]);
  x[2] = pal32L1(level1, [0x00008044, 0x00004404]);
  x[3] = pal32L1(level1, [0x00008088, 0x00004808]);

  const y: boolean[] = new Array<boolean>(4);
  y[0] = pal32L1(level1, [0x00002100, 0x00001010, 0x00000001]);
  y[1] = pal32L1(level1, [0x00002200, 0x00001020, 0x00000002]);
  y[2] = pal32L1(level1, [0x00002400, 0x00001040, 0x00000004]);
  y[3] = pal32L1(level1, [0x00002800, 0x00001080, 0x00000008]);

  const level2: boolean[] = new Array<boolean>(10);
  for (let i: number = 0; i < 4; i++) {
    level2[i] = x[i];
    level2[4 + i] = y[i];
  }
  level2[8] = !m;
  level2[9] = ci;

  const z: boolean[] = new Array<boolean>(4);
  z[0] = pal32L1(level2, [0x00000300]);
  z[1] = pal32L1(level2, [0x00000301, 0x00000110]);
  z[2] = pal32L1(level2, [0x00000303, 0x00000112, 0x00000120]);
  z[3] = pal32L1(level2, [0x00000307, 0x00000116, 0x00000124, 0x00000140]);

  const p: boolean = pal32L1(level2, [0x0000000f]);
  const g: boolean = pal32L1(level2, [0x00000080, 0x00000048, 0x0000002c, 0x0000001e]);
  const co: boolean = !pal32L1(level2, [0x0000020f]) || !g;

  const f0: boolean = xor3(x[0], y[0], z[0]);
  const f1: boolean = xor3(x[1], y[1], z[1]);
  const f2: boolean = xor3(x[2], y[2], z[2]);
  const f3: boolean = xor3(x[3], y[3], z[3]);
  const eq: boolean = f0 && f1 && f2 && f3;

  writeBool(ctx, outputs, 13, p);
  writeBool(ctx, outputs, 15, g);
  writeBool(ctx, outputs, 14, co);
  ctx.write(outputs, 12, eq ? Value.UNKNOWN : Value.FALSE);
  writeBool(ctx, outputs, 11, f3);
  writeBool(ctx, outputs, 10, f2);
  writeBool(ctx, outputs, 9, f1);
  writeBool(ctx, outputs, 8, f0);
}

function pal32L1(input: boolean[], products: number[]): boolean {
  let orValue: boolean = false;
  for (let i: number = 0; i < products.length && !orValue; i++) {
    const product: number = products[i];
    let andValue: boolean = true;
    for (let j: number = 0; j < 32 && andValue; j++) {
      if ((product & (1 << j)) !== 0) {
        andValue = input[j];
      }
    }
    orValue = andValue;
  }
  return !orValue;
}

function propagate74182(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const p: boolean[] = [
    !readBool(ctx, inputs, 3), !readBool(ctx, inputs, 1),
    !readBool(ctx, inputs, 13), !readBool(ctx, inputs, 5)
  ];
  const g: boolean[] = [
    !readBool(ctx, inputs, 2), !readBool(ctx, inputs, 0),
    !readBool(ctx, inputs, 12), !readBool(ctx, inputs, 4)
  ];
  const ci: boolean = readBool(ctx, inputs, 11);
  const po: boolean = p[3] && p[2] && p[1] && p[0];
  const go: boolean = g[3] || (p[3] && g[2]) || (p[3] && p[2] && g[1]) ||
    (p[3] && p[2] && p[1] && g[0]);
  const cx: boolean = g[0] || (p[0] && ci);
  const cy: boolean = g[1] || (p[1] && g[0]) || (p[1] && p[0] && ci);
  const cz: boolean = g[2] || (p[2] && g[1]) || (p[2] && p[1] && g[0]) ||
    (p[2] && p[1] && p[0] && ci);
  writeBool(ctx, outputs, 6, !po);
  writeBool(ctx, outputs, 8, !go);
  writeBool(ctx, outputs, 10, cx);
  writeBool(ctx, outputs, 9, cy);
  writeBool(ctx, outputs, 7, cz);
}

function propagate74283(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const inputPorts: number[] = [4, 2, 12, 10, 5, 1, 13, 9, 6];
  for (let i: number = 0; i < inputPorts.length; i++) {
    const value: Value = ctx.read(inputs, inputPorts[i]);
    if (!value.equals(Value.TRUE) && !value.equals(Value.FALSE)) {
      const bad: Value = value.equals(Value.ERROR) ? Value.ERROR : Value.UNKNOWN;
      ctx.write(outputs, 3, bad);
      ctx.write(outputs, 0, bad);
      ctx.write(outputs, 11, bad);
      ctx.write(outputs, 8, bad);
      ctx.write(outputs, 7, bad);
      return;
    }
  }
  const a1: number = readBool(ctx, inputs, 4) ? 1 : 0;
  const a2: number = readBool(ctx, inputs, 2) ? 2 : 0;
  const a3: number = readBool(ctx, inputs, 12) ? 4 : 0;
  const a4: number = readBool(ctx, inputs, 10) ? 8 : 0;
  const b1: number = readBool(ctx, inputs, 5) ? 1 : 0;
  const b2: number = readBool(ctx, inputs, 1) ? 2 : 0;
  const b3: number = readBool(ctx, inputs, 13) ? 4 : 0;
  const b4: number = readBool(ctx, inputs, 9) ? 8 : 0;
  const cin: number = readBool(ctx, inputs, 6) ? 1 : 0;
  const sum: number = a1 + a2 + a3 + a4 + b1 + b2 + b3 + b4 + cin;
  writeBool(ctx, outputs, 3, (sum & 1) !== 0);
  writeBool(ctx, outputs, 0, (sum & 2) !== 0);
  writeBool(ctx, outputs, 11, (sum & 4) !== 0);
  writeBool(ctx, outputs, 8, (sum & 8) !== 0);
  writeBool(ctx, outputs, 7, (sum & 16) !== 0);
}

/* ------------------------------------------------------------------ */
/* Decoders, encoders, multiplexers                                    */
/* ------------------------------------------------------------------ */

function propagate74138(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const enabled: boolean = readBool(ctx, inputs, 5) &&
    readFalse(ctx, inputs, 3) && readFalse(ctx, inputs, 4);
  const a: number = readBool(ctx, inputs, 0) ? 1 : 0;
  const b: number = readBool(ctx, inputs, 1) ? 2 : 0;
  const c: number = readBool(ctx, inputs, 2) ? 4 : 0;
  const decode: number = a + b + c;
  for (let i: number = 0; i < 8; i++) {
    const port: number = 13 - i;
    writeBool(ctx, outputs, port, enabled ? (i === decode ? false : true) : true);
  }
}

function propagate74139Channel(ctx: TtlContext, inputs: Value[], outputs: Value[],
  enablePort: number, aPort: number, bPort: number, outPorts: number[]): void {
  const enabled: boolean = readFalse(ctx, inputs, enablePort);
  const a: number = readBool(ctx, inputs, aPort) ? 1 : 0;
  const b: number = readBool(ctx, inputs, bPort) ? 2 : 0;
  const select: number = a + b;
  for (let i: number = 0; i < outPorts.length; i++) {
    writeBool(ctx, outputs, outPorts[i],
      enabled ? (i === select ? false : true) : true);
  }
}

function propagate74139(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagate74139Channel(ctx, inputs, outputs, 0, 1, 2, [3, 4, 5, 6]);
  propagate74139Channel(ctx, inputs, outputs, 13, 12, 11, [10, 9, 8, 7]);
}

function propagate74148(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const ei: boolean = readFalse(ctx, inputs, 4);
  const inputPorts: number[] = [8, 9, 10, 11, 0, 1, 2, 3];
  let code: number = -1;
  if (ei) {
    for (let i: number = inputPorts.length - 1; i >= 0; i--) {
      if (readFalse(ctx, inputs, inputPorts[i])) {
        code = i;
        break;
      }
    }
  }
  const encoding: boolean = code >= 0;
  const a0: boolean = encoding && (code & 1) !== 0;
  const a1: boolean = encoding && (code & 2) !== 0;
  const a2: boolean = encoding && (code & 4) !== 0;
  const gs: boolean = encoding;
  const eo: boolean = ei && !encoding;
  writeBool(ctx, outputs, 7, !a0);
  writeBool(ctx, outputs, 6, !a1);
  writeBool(ctx, outputs, 5, !a2);
  writeBool(ctx, outputs, 12, !gs);
  writeBool(ctx, outputs, 13, !eo);
}

function propagate74151(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const g: Value = ctx.read(inputs, 6);
  if (g.equals(Value.TRUE)) {
    ctx.write(outputs, 4, Value.FALSE);
    ctx.write(outputs, 5, Value.TRUE);
    return;
  }
  if (g.equals(Value.ERROR)) {
    ctx.write(outputs, 4, Value.ERROR);
    ctx.write(outputs, 5, Value.ERROR);
    return;
  }
  const a: Value = ctx.read(inputs, 9);
  const b: Value = ctx.read(inputs, 8);
  const c: Value = ctx.read(inputs, 7);
  if (!g.equals(Value.FALSE) ||
    !(a.equals(Value.TRUE) || a.equals(Value.FALSE)) ||
    !(b.equals(Value.TRUE) || b.equals(Value.FALSE)) ||
    !(c.equals(Value.TRUE) || c.equals(Value.FALSE))) {
    ctx.write(outputs, 4, Value.UNKNOWN);
    ctx.write(outputs, 5, Value.UNKNOWN);
    return;
  }
  const select: number = (a.equals(Value.TRUE) ? 1 : 0) |
    (b.equals(Value.TRUE) ? 2 : 0) | (c.equals(Value.TRUE) ? 4 : 0);
  const dataPorts: number[] = [3, 2, 1, 0, 13, 12, 11, 10];
  const data: Value = ctx.read(inputs, dataPorts[select]);
  ctx.write(outputs, 4, data);
  ctx.write(outputs, 5, data.not());
}

function propagate74153Channel(ctx: TtlContext, inputs: Value[], outputs: Value[],
  enablePort: number, outputPort: number, dataPorts: number[],
  selectKnown: boolean, select: number): void {
  const enable: Value = ctx.read(inputs, enablePort);
  if (enable.equals(Value.TRUE)) {
    ctx.write(outputs, outputPort, Value.FALSE);
    return;
  }
  if (enable.equals(Value.ERROR)) {
    ctx.write(outputs, outputPort, Value.ERROR);
    return;
  }
  if (!enable.equals(Value.FALSE) || !selectKnown) {
    ctx.write(outputs, outputPort, Value.UNKNOWN);
    return;
  }
  ctx.write(outputs, outputPort, ctx.read(inputs, dataPorts[select]));
}

function propagate74153(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const s0: Value = ctx.read(inputs, 12);
  const s1: Value = ctx.read(inputs, 1);
  const selectKnown: boolean = (s0.equals(Value.TRUE) || s0.equals(Value.FALSE)) &&
    (s1.equals(Value.TRUE) || s1.equals(Value.FALSE));
  const select: number = (s0.equals(Value.TRUE) ? 1 : 0) |
    (s1.equals(Value.TRUE) ? 2 : 0);
  propagate74153Channel(ctx, inputs, outputs, 0, 6, [5, 4, 3, 2],
    selectKnown, select);
  propagate74153Channel(ctx, inputs, outputs, 13, 7, [8, 9, 10, 11],
    selectKnown, select);
}

function propagate74157Channel(ctx: TtlContext, inputs: Value[], outputs: Value[],
  strobe: Value, select: Value, aPort: number, bPort: number, outPort: number,
  invertOutput: boolean): void {
  if (strobe.equals(Value.TRUE)) {
    writeBool(ctx, outputs, outPort, invertOutput);
    return;
  }
  if (strobe.equals(Value.ERROR)) {
    ctx.write(outputs, outPort, Value.ERROR);
    return;
  }
  if (!strobe.equals(Value.FALSE)) {
    ctx.write(outputs, outPort, Value.UNKNOWN);
    return;
  }
  const a: Value = ctx.read(inputs, aPort);
  const b: Value = ctx.read(inputs, bPort);
  let chosen: Value;
  if (select.equals(Value.TRUE)) {
    chosen = b;
  } else if (select.equals(Value.FALSE)) {
    chosen = a;
  } else if (select.equals(Value.ERROR)) {
    chosen = Value.ERROR;
  } else if (a.equals(b)) {
    chosen = a;
  } else {
    chosen = Value.UNKNOWN;
  }
  ctx.write(outputs, outPort, invertOutput ? chosen.not() : chosen);
}

function propagate74157(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const strobe: Value = ctx.read(inputs, 13);
  const select: Value = ctx.read(inputs, 0);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 1, 2, 3, false);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 4, 5, 6, false);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 9, 8, 7, false);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 12, 11, 10, false);
}

function propagate74158(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const strobe: Value = ctx.read(inputs, 13);
  const select: Value = ctx.read(inputs, 0);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 1, 2, 3, true);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 4, 5, 6, true);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 9, 8, 7, true);
  propagate74157Channel(ctx, inputs, outputs, strobe, select, 12, 11, 10, true);
}

function channelOutput74257(outputEnable: Value, select: Value,
  source0: Value, source1: Value): Value {
  if (outputEnable.equals(Value.TRUE)) {
    return Value.UNKNOWN;
  }
  const driven: Value = selected74257(select, source0, source1);
  if (outputEnable.equals(Value.FALSE)) {
    return driven;
  }
  if (driven.equals(Value.UNKNOWN) && outputEnable.equals(Value.UNKNOWN)) {
    return Value.UNKNOWN;
  }
  if (outputEnable.equals(Value.ERROR) || driven.equals(Value.ERROR)) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function selected74257(select: Value, source0: Value, source1: Value): Value {
  if (select.equals(Value.TRUE)) {
    return source1;
  }
  if (select.equals(Value.FALSE)) {
    return source0;
  }
  if (source0.equals(source1)) {
    return source0;
  }
  if (select.equals(Value.ERROR) || source0.equals(Value.ERROR) ||
    source1.equals(Value.ERROR)) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function propagate74257(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const outputEnable: Value = ctx.read(inputs, 13);
  const select: Value = ctx.read(inputs, 0);
  const source0Ports: number[] = [1, 4, 9, 12];
  const source1Ports: number[] = [2, 5, 8, 11];
  const outPorts: number[] = [3, 6, 7, 10];
  for (let i: number = 0; i < 4; i++) {
    ctx.write(outputs, outPorts[i], channelOutput74257(outputEnable, select,
      ctx.read(inputs, source0Ports[i]), ctx.read(inputs, source1Ports[i])));
  }
}

/* ------------------------------------------------------------------ */
/* Three-state buffers and transceivers                                */
/* ------------------------------------------------------------------ */

function bufferOutput(enable: Value, active: Value, data: Value,
  inverted: boolean): Value {
  if (enable.equals(active)) {
    return inverted ? data.not() : data;
  }
  if (enable.equals(Value.ERROR)) {
    return Value.ERROR;
  }
  return Value.UNKNOWN;
}

function propagateOctalBuffers(ctx: TtlContext, inputs: Value[], outputs: Value[],
  ch1OutInv: boolean, ch1EnInv: boolean,
  ch2OutInv: boolean, ch2EnInv: boolean): void {
  const active1: Value = ch1EnInv ? Value.FALSE : Value.TRUE;
  const active2: Value = ch2EnInv ? Value.FALSE : Value.TRUE;
  const e1: Value = ctx.read(inputs, 0);
  const e2: Value = ctx.read(inputs, 17);
  ctx.write(outputs, 16, bufferOutput(e1, active1, ctx.read(inputs, 1), ch1OutInv));
  ctx.write(outputs, 14, bufferOutput(e1, active1, ctx.read(inputs, 3), ch1OutInv));
  ctx.write(outputs, 12, bufferOutput(e1, active1, ctx.read(inputs, 5), ch1OutInv));
  ctx.write(outputs, 10, bufferOutput(e1, active1, ctx.read(inputs, 7), ch1OutInv));
  ctx.write(outputs, 8, bufferOutput(e2, active2, ctx.read(inputs, 9), ch2OutInv));
  ctx.write(outputs, 6, bufferOutput(e2, active2, ctx.read(inputs, 11), ch2OutInv));
  ctx.write(outputs, 4, bufferOutput(e2, active2, ctx.read(inputs, 13), ch2OutInv));
  ctx.write(outputs, 2, bufferOutput(e2, active2, ctx.read(inputs, 15), ch2OutInv));
}

function propagate74240(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateOctalBuffers(ctx, inputs, outputs, true, true, true, true);
}

function propagate74241(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateOctalBuffers(ctx, inputs, outputs, false, true, false, false);
}

function propagate74244(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateOctalBuffers(ctx, inputs, outputs, false, true, false, true);
}

function propagateTransceiver(ctx: TtlContext, inputs: Value[],
  outputs: Value[], inverting: boolean): void {
  const oe: Value = ctx.read(inputs, 17);
  const dir: Value = ctx.read(inputs, 0);
  const driveAtoB: boolean = oe.equals(Value.FALSE) && dir.equals(Value.TRUE);
  const driveBtoA: boolean = oe.equals(Value.FALSE) && dir.equals(Value.FALSE);
  const controlError: boolean = oe.equals(Value.ERROR) ||
    (oe.equals(Value.FALSE) && dir.equals(Value.ERROR));
  for (let i: number = 1; i <= 8; i++) {
    const aPort: number = i;
    const bPort: number = 17 - i;
    const a: Value = ctx.read(inputs, aPort);
    const b: Value = ctx.read(inputs, bPort);
    if (driveAtoB) {
      ctx.write(outputs, bPort, inverting ? a.not() : a);
      ctx.write(outputs, aPort, Value.UNKNOWN);
    } else if (driveBtoA) {
      ctx.write(outputs, aPort, inverting ? b.not() : b);
      ctx.write(outputs, bPort, Value.UNKNOWN);
    } else if (controlError) {
      ctx.write(outputs, aPort, Value.ERROR);
      ctx.write(outputs, bPort, Value.ERROR);
    } else {
      ctx.write(outputs, aPort, Value.UNKNOWN);
      ctx.write(outputs, bPort, Value.UNKNOWN);
    }
  }
}

function propagate74245(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateTransceiver(ctx, inputs, outputs, false);
}

function propagate74365(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const oe1: Value = ctx.read(inputs, 0);
  const oe2: Value = ctx.read(inputs, 13);
  const inPorts: number[] = [1, 3, 5, 8, 10, 12];
  const outPorts: number[] = [2, 4, 6, 7, 9, 11];
  for (let i: number = 0; i < inPorts.length; i++) {
    let value: Value;
    if (oe1.equals(Value.ERROR) || oe2.equals(Value.ERROR)) {
      value = Value.ERROR;
    } else if (oe1.equals(Value.FALSE) && oe2.equals(Value.FALSE)) {
      value = ctx.read(inputs, inPorts[i]);
    } else {
      value = Value.UNKNOWN;
    }
    ctx.write(outputs, outPorts[i], value);
  }
}

function propagate74541(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const oe1: Value = ctx.read(inputs, 0);
  const oe2: Value = ctx.read(inputs, 17);
  const inPorts: number[] = [1, 2, 3, 4, 5, 6, 7, 8];
  const outPorts: number[] = [16, 15, 14, 13, 12, 11, 10, 9];
  for (let i: number = 0; i < inPorts.length; i++) {
    let value: Value;
    if (oe1.equals(Value.ERROR) || oe2.equals(Value.ERROR)) {
      value = Value.ERROR;
    } else if (oe1.equals(Value.FALSE) && oe2.equals(Value.FALSE)) {
      value = ctx.read(inputs, inPorts[i]);
    } else {
      value = Value.UNKNOWN;
    }
    ctx.write(outputs, outPorts[i], value);
  }
}

function propagate74640(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  propagateTransceiver(ctx, inputs, outputs, true);
}

function propagate74688(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  const pPorts: number[] = [1, 3, 5, 7, 9, 11, 13, 15];
  const qPorts: number[] = [2, 4, 6, 8, 10, 12, 14, 16];
  let match: boolean = true;
  for (let bit: number = 0; bit < 8; bit++) {
    const p: Value = ctx.read(inputs, pPorts[bit]);
    const q: Value = ctx.read(inputs, qPorts[bit]);
    if (!(p.equals(Value.TRUE) || p.equals(Value.FALSE)) || !p.equals(q)) {
      match = false;
      break;
    }
  }
  const low: boolean = readFalse(ctx, inputs, 0) && match;
  ctx.write(outputs, 17, low ? Value.FALSE : Value.TRUE);
}

function propagate744075(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  ctx.write(outputs, 5,
    ctx.read(inputs, 2).or(ctx.read(inputs, 3)).or(ctx.read(inputs, 4)));
  ctx.write(outputs, 7,
    ctx.read(inputs, 0).or(ctx.read(inputs, 1)).or(ctx.read(inputs, 6)));
  ctx.write(outputs, 8,
    ctx.read(inputs, 9).or(ctx.read(inputs, 10)).or(ctx.read(inputs, 11)));
}

function propagate74266(ctx: TtlContext, inputs: Value[], outputs: Value[]): void {
  ctx.write(outputs, 2, openCollectorXnor74266(
    ctx.read(inputs, 0), ctx.read(inputs, 1)));
  ctx.write(outputs, 3, openCollectorXnor74266(
    ctx.read(inputs, 4), ctx.read(inputs, 5)));
  ctx.write(outputs, 8, openCollectorXnor74266(
    ctx.read(inputs, 6), ctx.read(inputs, 7)));
  ctx.write(outputs, 9, openCollectorXnor74266(
    ctx.read(inputs, 10), ctx.read(inputs, 11)));
}

function openCollectorXnor74266(a: Value, b: Value): Value {
  return openCollectorValue(a.xor(b).not());
}

/* ------------------------------------------------------------------ */
/* Component specs and public factory                                  */
/* ------------------------------------------------------------------ */

function makeSpec(id: string, pinCount: number, height: number,
  outputPins: number[], inoutPins: number[], unusedPins: number[],
  portNames: string[], portDelays: number[], propagate: TtlPropagate): TtlChipSpec {
  return new TtlChipSpec(id, pinCount, height, outputPins, inoutPins,
    unusedPins, portNames, portDelays, propagate);
}

function normalizeTtlId(componentName: string): string {
  if (typeof componentName !== 'string') {
    throw new Error('TTL component name must be a string');
  }
  let text: string = componentName.trim();
  if (text.length === 0) {
    throw new Error('TTL component name must not be empty');
  }
  const dot: number = text.lastIndexOf('.');
  if (dot >= 0) {
    text = text.substring(dot + 1);
  }
  if (text.length >= 3 && text.substring(0, 3).toLowerCase() === 'ttl') {
    text = text.substring(3).trim();
  }
  if (text.length >= 4 && text.substring(0, 4).toLowerCase() === '74ls') {
    text = '74' + text.substring(4);
  }
  const colon: number = text.indexOf(':');
  if (colon >= 0) {
    text = text.substring(0, colon);
  }
  const space: number = text.indexOf(' ');
  if (space >= 0) {
    text = text.substring(0, space);
  }
  return text.trim();
}

function specFor(id: string): TtlChipSpec | null {
  if (id === '7400') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7400);
  }
  if (id === '7402') {
    return makeSpec(id, 14, 60, [1, 4, 10, 13], NO_PINS, NO_PINS,
      N7402_NAMES, NO_DELAYS, propagate7402);
  }
  if (id === '7404') {
    return makeSpec(id, 14, 60, [2, 4, 6, 8, 10, 12], NO_PINS, NO_PINS,
      HEX_NAMES, NO_DELAYS, propagate7404);
  }
  if (id === '7405') {
    return makeSpec(id, 14, 60, [2, 4, 6, 8, 10, 12], NO_PINS, NO_PINS,
      HEX_NAMES, NO_DELAYS, propagate7405);
  }
  if (id === '7408') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7408);
  }
  if (id === '7410') {
    const delays: number[] = [1, 1, 1, 1, 1, 2, 2, 1, 1, 1, 2, 1];
    return makeSpec(id, 14, 60, [6, 8, 12], NO_PINS, NO_PINS,
      T3_NAMES, delays, propagate7410Nand);
  }
  if (id === '7411') {
    const delays: number[] = [1, 1, 1, 1, 1, 2, 2, 1, 1, 1, 2, 1];
    return makeSpec(id, 14, 60, [6, 8, 12], NO_PINS, NO_PINS,
      T3_NAMES, delays, propagate7411);
  }
  if (id === '7413') {
    const delays: number[] = [1, 1, 1, 1, 3, 4, 1, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, [3, 11],
      N7413_NAMES, delays, propagate7413Nand);
  }
  if (id === '7414') {
    return makeSpec(id, 14, 60, [2, 4, 6, 8, 10, 12], NO_PINS, NO_PINS,
      HEX_NAMES, NO_DELAYS, propagate7404);
  }
  if (id === '7418') {
    const delays: number[] = [1, 1, 1, 1, 3, 4, 1, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, [3, 11],
      N7413_NAMES, delays, propagate7413Nand);
  }
  if (id === '7419') {
    return makeSpec(id, 14, 60, [2, 4, 6, 8, 10, 12], NO_PINS, NO_PINS,
      HEX_NAMES, NO_DELAYS, propagate7404);
  }
  if (id === '7420') {
    const delays: number[] = [1, 1, 1, 1, 3, 4, 1, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, [3, 11],
      N7413_NAMES, delays, propagate7413Nand);
  }
  if (id === '7421') {
    const delays: number[] = [1, 1, 1, 1, 3, 4, 1, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, [3, 11],
      N7413_NAMES, delays, propagate7421And);
  }
  if (id === '7424') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7400);
  }
  if (id === '7427') {
    const delays: number[] = [1, 1, 1, 1, 1, 2, 2, 1, 1, 1, 2, 1];
    return makeSpec(id, 14, 60, [6, 8, 12], NO_PINS, NO_PINS,
      T3_NAMES, delays, propagate7427);
  }
  if (id === '7430') {
    return makeSpec(id, 14, 60, [8], NO_PINS, [9, 10, 13],
      N7430_NAMES, NO_DELAYS, propagate7430);
  }
  if (id === '7432') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7432);
  }
  if (id === '7434') {
    return makeSpec(id, 14, 60, [2, 4, 6, 8, 10, 12], NO_PINS, NO_PINS,
      HEX_NAMES, NO_DELAYS, propagate7434);
  }
  if (id === '7436') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7436);
  }
  if (id === '7438') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      N7438_NAMES, NO_DELAYS, propagate7438);
  }
  if (id === '7442') {
    return makeSpec(id, 16, 60, [1, 2, 3, 4, 5, 6, 7, 9, 10, 11],
      NO_PINS, NO_PINS, N7442_NAMES, NO_DELAYS, propagate7442);
  }
  if (id === '7443') {
    return makeSpec(id, 16, 60, [1, 2, 3, 4, 5, 6, 7, 9, 10, 11],
      NO_PINS, NO_PINS, N7442_NAMES, NO_DELAYS, propagate7443);
  }
  if (id === '7444') {
    return makeSpec(id, 16, 60, [1, 2, 3, 4, 5, 6, 7, 9, 10, 11],
      NO_PINS, NO_PINS, N7442_NAMES, NO_DELAYS, propagate7444);
  }
  if (id === '7447') {
    const delays: number[] = [
      1, 1, 1, PLEXER_DELAY, 1, 1, 1,
      PLEXER_DELAY, PLEXER_DELAY, PLEXER_DELAY, PLEXER_DELAY,
      PLEXER_DELAY, PLEXER_DELAY, PLEXER_DELAY
    ];
    return makeSpec(id, 16, 60, [9, 10, 11, 12, 13, 14, 15],
      [4], NO_PINS, N7447_NAMES, delays, propagate7447);
  }
  if (id === '7451') {
    const delays: number[] = [1, 1, 1, 1, 1, 3, 3, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, [11, 12],
      N7451_NAMES, delays, propagate7451);
  }
  if (id === '7454') {
    const delays: number[] = [1, 1, 1, 1, 1, 3, 1, 1, 1];
    return makeSpec(id, 14, 60, [8], NO_PINS, [6, 11, 12],
      N7454_NAMES, delays, propagate7454);
  }
  if (id === '7458') {
    const delays: number[] = [1, 1, 1, 1, 1, 5, 5, 1, 1, 1, 1, 1];
    return makeSpec(id, 14, 60, [6, 8], NO_PINS, NO_PINS,
      N7458_NAMES, delays, propagate7458);
  }
  if (id === '7464') {
    const delays: number[] = [1, 1, 1, 1, 1, 1, 7, 1, 1, 1, 1, 1];
    return makeSpec(id, 14, 70, [8], NO_PINS, NO_PINS,
      N7464_NAMES, delays, propagate7464);
  }
  if (id === '7485') {
    return makeSpec(id, 16, 60, [5, 6, 7], NO_PINS, NO_PINS,
      N7485_NAMES, NO_DELAYS, propagate7485);
  }
  if (id === '7486') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7486);
  }
  if (id === '7487') {
    return makeSpec(id, 14, 60, [3, 6, 9, 12], NO_PINS, [4, 11],
      N7487_NAMES, NO_DELAYS, propagate7487);
  }
  if (id === '74132') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate7400);
  }
  if (id === '74138') {
    return makeSpec(id, 16, 60, [15, 14, 13, 12, 11, 10, 9, 7],
      NO_PINS, NO_PINS, N74138_NAMES, NO_DELAYS, propagate74138);
  }
  if (id === '74139') {
    return makeSpec(id, 16, 60, [4, 5, 6, 7, 12, 11, 10, 9],
      NO_PINS, NO_PINS, N74139_NAMES, NO_DELAYS, propagate74139);
  }
  if (id === '74148') {
    return makeSpec(id, 16, 60, [6, 7, 9, 14, 15],
      NO_PINS, NO_PINS, N74148_NAMES, NO_DELAYS, propagate74148);
  }
  if (id === '74151') {
    return makeSpec(id, 16, 60, [5, 6], NO_PINS, NO_PINS,
      N74151_NAMES, NO_DELAYS, propagate74151);
  }
  if (id === '74153') {
    return makeSpec(id, 16, 80, [7, 9], NO_PINS, NO_PINS,
      N74153_NAMES, NO_DELAYS, propagate74153);
  }
  if (id === '74157') {
    return makeSpec(id, 16, 60, [4, 7, 9, 12], NO_PINS, NO_PINS,
      N74157_NAMES, NO_DELAYS, propagate74157);
  }
  if (id === '74158') {
    return makeSpec(id, 16, 60, [4, 7, 9, 12], NO_PINS, NO_PINS,
      N74157_NAMES, NO_DELAYS, propagate74158);
  }
  if (id === '74181') {
    return makeSpec(id, 24, 60, [9, 10, 11, 13, 14, 15, 16, 17],
      NO_PINS, NO_PINS, N74181_NAMES, NO_DELAYS, propagate74181);
  }
  if (id === '74182') {
    return makeSpec(id, 16, 60, [7, 10, 12, 11, 9],
      NO_PINS, NO_PINS, N74182_NAMES, NO_DELAYS, propagate74182);
  }
  if (id === '74240') {
    return makeSpec(id, 20, 60, [3, 5, 7, 9, 12, 14, 16, 18],
      NO_PINS, NO_PINS, N74240_NAMES, NO_DELAYS, propagate74240);
  }
  if (id === '74241') {
    return makeSpec(id, 20, 60, [3, 5, 7, 9, 12, 14, 16, 18],
      NO_PINS, NO_PINS, N74241_NAMES, NO_DELAYS, propagate74241);
  }
  if (id === '74244') {
    return makeSpec(id, 20, 60, [3, 5, 7, 9, 12, 14, 16, 18],
      NO_PINS, NO_PINS, N74244_NAMES, NO_DELAYS, propagate74244);
  }
  if (id === '74245') {
    return makeSpec(id, 20, 60, NO_PINS,
      [2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18],
      NO_PINS, N74245_NAMES, NO_DELAYS, propagate74245);
  }
  if (id === '74257') {
    return makeSpec(id, 16, 60, [4, 7, 9, 12], NO_PINS, NO_PINS,
      N74257_NAMES, NO_DELAYS, propagate74257);
  }
  if (id === '74266') {
    return makeSpec(id, 14, 60, [3, 4, 10, 11], NO_PINS, NO_PINS,
      N74266_NAMES, NO_DELAYS, propagate74266);
  }
  if (id === '74283') {
    return makeSpec(id, 16, 60, [1, 4, 9, 10, 13], NO_PINS, NO_PINS,
      N74283_NAMES, NO_DELAYS, propagate74283);
  }
  if (id === '74365') {
    return makeSpec(id, 16, 60, [3, 5, 7, 9, 11, 13], NO_PINS, NO_PINS,
      N74365_NAMES, NO_DELAYS, propagate74365);
  }
  if (id === '74541') {
    return makeSpec(id, 20, 60, [11, 12, 13, 14, 15, 16, 17, 18],
      NO_PINS, NO_PINS, N74541_NAMES, NO_DELAYS, propagate74541);
  }
  if (id === '74640') {
    return makeSpec(id, 20, 60, NO_PINS,
      [2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18],
      NO_PINS, N74640_NAMES, NO_DELAYS, propagate74640);
  }
  if (id === '74688') {
    return makeSpec(id, 20, 60, [19], NO_PINS, NO_PINS,
      N74688_NAMES, NO_DELAYS, propagate74688);
  }
  if (id === '744075') {
    return makeSpec(id, 14, 60, [6, 9, 10], NO_PINS, NO_PINS,
      N744075_NAMES, NO_DELAYS, propagate744075);
  }
  if (id === '747266') {
    return makeSpec(id, 14, 60, [3, 6, 8, 11], NO_PINS, NO_PINS,
      Q2_NAMES, NO_DELAYS, propagate747266);
  }
  return null;
}

/**
 * Builds one combinational TTL device by catalog component name or identifier.
 * Accepted componentName forms: "7400", "7400: ...", "Ttl7400" and
 * "com.cburch.logisim.std.ttl.Ttl7400".
 *
 * attributes understands facing (east|west|north|south, default east) and
 * VccGndPorts (boolean, default false); other display attributes are ignored.
 */
export function createTtlCombinational(componentName: string, id: string,
  attributes: Record<string, string> = {}): TtlCombinationalDefinition {
  const ttlId: string = normalizeTtlId(componentName);
  const spec: TtlChipSpec | null = specFor(ttlId);
  if (spec === null) {
    throw new Error('Unsupported TTL combinational component "' +
      componentName + '"');
  }
  const attrs: Record<string, string> = attributes === null ||
    attributes === undefined ? {} : attributes;
  return buildDefinition(spec, id, attrs);
}
