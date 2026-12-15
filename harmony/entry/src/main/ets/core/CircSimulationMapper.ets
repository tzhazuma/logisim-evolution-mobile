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
 *   Wiring    Pin, Probe, Power, Ground, Constant
 *   Gates     NOT Gate, Buffer, AND/OR/XOR/NAND/NOR/XNOR Gate, Odd/Even
 *             Parity, Controlled Buffer, Controlled Inverter
 *   Plexers   Multiplexer, Demultiplexer, Decoder
 *   Arith     Adder, Subtractor
 * Unknown component names and unsupported configurations throw Error with the
 * component index/name/location.
 */

import { ComponentNode, Evaluator, MIN_DELAY, Port } from './ComponentNode';
import { CircProject, pointKey } from './CircProject';
import type { CircCircuit, CircComponent, CircPoint, CircWire } from './CircProject';
import { Endpoint, Net } from './Net';
import type { Point } from './Net';
import { PlaRow, PullMode, StandardComponents } from './StandardComponents';
import { MAX_WIDTH, Sig, Value } from './Value';
import type { SimulationResult } from './Simulator';

const MAX_GATE_INPUTS: number = 64;
const MAX_SELECT_WIDTH: number = 6;

/** A port description before absolute coordinates and nets are resolved. */
interface PortDef {
  upstreamIndex: number;
  isOutput: boolean;
  nodeIndex: number;
  width: number;
  dx: number;
  dy: number;
}

interface BuiltComponent {
  node: ComponentNode;
  ports: PortDef[];
  label: string;
  pin: PinBinding | null;
  probe: ProbeBinding | null;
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

class EnabledDecoderEvaluator implements Evaluator {
  private readonly outputCount: number;
  private readonly disabledZero: boolean;

  constructor(outputCount: number, disabledZero: boolean) {
    this.outputCount = outputCount;
    this.disabledZero = disabledZero;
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
    const index: number = selectorIndex(inputs[0]);
    if (index < 0) {
      for (let i: number = 0; i < this.outputCount; i++) {
        out[i] = Value.ERROR;
      }
      return out;
    }
    for (let i: number = 0; i < this.outputCount; i++) {
      out[i] = i === index ? Value.TRUE : Value.FALSE;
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

/** Result of mapping one circuit: nets, component nodes, pins and probes. */
export class CircuitMappingResult {
  readonly nets: Net[];
  readonly components: MappedComponent[];
  readonly pins: PinBinding[];
  readonly probes: ProbeBinding[];

  constructor(nets: Net[], components: MappedComponent[],
    pins: PinBinding[], probes: ProbeBinding[]) {
    this.nets = nets.slice();
    this.components = components.slice();
    this.pins = pins.slice();
    this.probes = probes.slice();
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
    const built: BuiltComponent[] = new Array<BuiltComponent>(circuit.components.length);
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component === null || component === undefined) {
        throw new Error('Circuit "' + circuit.name + '" component ' + i + ' is missing');
      }
      built[i] = CircuitSimulationMapper.mapComponent(component, i, pins, probes);
    }

    const flat: FlatPort[] = [];
    for (let i: number = 0; i < built.length; i++) {
      const component: CircComponent = circuit.components[i];
      const b: BuiltComponent = built[i];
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

    const dsu: DisjointSet = new DisjointSet(wires.length);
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

    const portCluster: number[] = new Array<number>(flat.length);
    const portWire: number[] = new Array<number>(flat.length);
    for (let p: number = 0; p < flat.length; p++) {
      portCluster[p] = -1;
      portWire[p] = -1;
      const point: CircPoint = flat[p].point;
      for (let w: number = 0; w < wires.length; w++) {
        if (CircuitSimulationMapper.pointOnWire(point, wires[w])) {
          if (portWire[p] < 0) {
            portWire[p] = w;
          } else {
            dsu.union(portWire[p], w);
          }
        }
      }
    }

    const rootToCluster: Map<number, number> = new Map<number, number>();
    const clusterWires: number[][] = [];
    for (let w: number = 0; w < wires.length; w++) {
      const root: number = dsu.find(w);
      let clusterId: number | undefined = rootToCluster.get(root);
      if (clusterId === undefined) {
        clusterId = clusterWires.length;
        rootToCluster.set(root, clusterId);
        clusterWires.push([]);
      }
      clusterWires[clusterId].push(w);
    }
    for (let p: number = 0; p < flat.length; p++) {
      if (portWire[p] >= 0) {
        const root: number = dsu.find(portWire[p]);
        const clusterId: number | undefined = rootToCluster.get(root);
        portCluster[p] = clusterId === undefined ? -1 : clusterId;
      }
    }

    const nets: Net[] = new Array<Net>(clusterWires.length);
    for (let cid: number = 0; cid < clusterWires.length; cid++) {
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
      for (let p: number = 0; p < flat.length; p++) {
        if (portCluster[p] !== cid) {
          continue;
        }
        const fp: FlatPort = flat[p];
        pushPoint(fp.point.x, fp.point.y);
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
        const endpoint: Endpoint = new Endpoint(fp.componentId, fp.def.nodeIndex);
        if (fp.def.isOutput) {
          drivers.push(endpoint);
        } else {
          sinks.push(endpoint);
        }
      }
      if (width === 0) {
        width = 1;
      }
      nets[cid] = new Net(cid, width, points, drivers, sinks);
    }

    const mappedComponents: MappedComponent[] = new Array<MappedComponent>(built.length);
    let cursor: number = 0;
    for (let i: number = 0; i < built.length; i++) {
      const component: CircComponent = circuit.components[i];
      const b: BuiltComponent = built[i];
      const ports: MappedPort[] = new Array<MappedPort>(b.ports.length);
      for (let p: number = 0; p < b.ports.length; p++) {
        const fp: FlatPort = flat[cursor];
        cursor += 1;
        ports[p] = new MappedPort(
          i, fp.componentId, fp.componentName, fp.label,
          fp.def.upstreamIndex, fp.def.isOutput, fp.def.nodeIndex,
          fp.def.width, fp.point.x, fp.point.y, portCluster[cursor - 1]
        );
      }
      mappedComponents[i] = new MappedComponent(
        i, 'c' + i, component.lib, component.name, b.label, b.node, ports
      );
    }

    return new CircuitMappingResult(nets, mappedComponents, pins, probes);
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
    return CircuitSimulationMapper.mapCircuit(circuit);
  }

  private static mapComponent(component: CircComponent, index: number,
    pins: PinBinding[], probes: ProbeBinding[]): BuiltComponent {
    const name: string = component.name;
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
    if (name === 'Adder' || name === 'Subtractor') {
      return CircuitSimulationMapper.mapArithmetic(component, index);
    }
    throw CircuitSimulationMapper.componentError(component, index,
      'unsupported component "' + name + '"');
  }

  private static mapPin(component: CircComponent, index: number,
    pins: PinBinding[]): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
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
      } else if (behavior === 'simple') {
        tristate = false;
      } else if (behavior === 'pullup' || behavior === 'pulldown') {
        throw new Error(ctx + ': Pin behavior "' + behaviorRaw + '" is not supported');
      } else {
        throw new Error(ctx + ': invalid Pin behavior "' + behaviorRaw + '"');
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
    } else if (tristate) {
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
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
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
      width: width,
      dx: 0,
      dy: 0
    };
    return { node: node, ports: ports, label: label, pin: null, probe: binding };
  }

  private static mapConstantSource(component: CircComponent, index: number): BuiltComponent {
    const ctx: string = CircuitSimulationMapper.componentContext(component, index);
    const width: number = CircuitSimulationMapper.readWidth(component, 1, ctx);
    const label: string = CircuitSimulationMapper.readLabel(component);
    const id: string = 'c' + index;
    const state: boolean[] = new Array<boolean>(width);
    const name: string = component.name;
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
    CircuitSimulationMapper.checkPlexerDisabled(component, false, ctx);
    if (CircuitSimulationMapper.readBool(component, 'enable', false, ctx)) {
      throw new Error(ctx + ': Multiplexer enable input is not supported');
    }
    const inputs: number = 1 << selectWidth;
    if (inputs > MAX_WIDTH) {
      throw new Error(ctx + ': Multiplexer has too many inputs');
    }
    const wide: boolean = size === 40;
    const botLeft: boolean = selloc === 'bl';
    const selMult: number = botLeft ? 1 : -1;
    const places: PortPlace[] = new Array<PortPlace>(inputs + 2);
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

    const node: ComponentNode = StandardComponents.mux(id, width, inputs, selectWidth);
    const ports: PortDef[] = new Array<PortDef>(inputs + 2);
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
    CircuitSimulationMapper.checkPlexerDisabled(component, false, ctx);
    if (CircuitSimulationMapper.readBool(component, 'enable', false, ctx)) {
      throw new Error(ctx + ': Demultiplexer enable input is not supported');
    }
    const outputs: number = 1 << selectWidth;
    if (outputs > MAX_WIDTH) {
      throw new Error(ctx + ': Demultiplexer has too many outputs');
    }
    const selMult: number = selloc === 'bl' ? 1 : -1;
    const places: PortPlace[] = new Array<PortPlace>(outputs + 2);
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

    const node: ComponentNode = StandardComponents.demux(id, width, outputs, selectWidth);
    const ports: PortDef[] = new Array<PortDef>(outputs + 2);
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
      node = StandardComponents.decoder(id, selectWidth, outputs);
    } else {
      const inPorts: Port[] = new Array<Port>(2);
      inPorts[0] = new Port(selectWidth);
      inPorts[1] = new Port(1);
      const outPorts: Port[] = new Array<Port>(outputs);
      for (let i: number = 0; i < outputs; i++) {
        outPorts[i] = new Port(1);
      }
      node = new ComponentNode(id, inPorts, outPorts,
        new EnabledDecoderEvaluator(outputs, disabledZero));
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
    const triRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'tristate');
    if (triRaw !== undefined && CircuitSimulationMapper.parseBool(triRaw, ctx + ' tristate')) {
      throw new Error(ctx + ': tristate="true" is not supported');
    }
    const disabledRaw: string | undefined = CircuitSimulationMapper.readAttr(component, 'disabled');
    if (disabledRaw !== undefined) {
      const value: string = disabledRaw.trim();
      if (value !== '0') {
        throw new Error(ctx + ': disabled="' + disabledRaw + '" is not supported');
      }
    }
    return allowDefaultEnable;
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
