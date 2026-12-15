/**
 * Logisim Mobile - recursive subcircuit expansion for a CircProject.
 *
 * A component whose library is absent or custom and whose name matches a
 * circuit in the project is a subcircuit instance. expandSubcircuits() maps
 * the requested circuit (and every instance it reaches) with
 * CircuitSimulationMapper, removes each instance boundary Pin component, and
 * joins the parent net at the instance port geometry to the child net that was
 * attached to the matching internal Pin. The result is one flat list of
 * ComponentNode / Net objects whose component ids carry their instance path
 * prefix so every instance has its own state and endpoints.
 *
 * Port geometry follows the upstream CircuitAppearance / SubcircuitFactory:
 *   - classic: pins are grouped on the side opposite their facing, sorted by
 *     canvas location, and placed on a 10-unit grid
 *   - logisim_evolution: inputs are on the west edge and outputs on the east
 *     edge, 20 units apart, with the box width derived from pin labels/title
 *   - the instance facing rotates the default east-facing port offsets
 * Custom and FPGA/Holy Cross appearances have no geometry in CircProject and throw.
 *
 * Limitations: nets are rebuilt as plain Net instances, so PulledNet /
 * SplitterNet net-level specialization from the mapper is not retained after
 * flattening. Boundary connections happen only at Pin ports; parent wires that
 * cross a subcircuit box without touching a port stay independent.
 */

import { ComponentNode, Evaluator, Port } from './ComponentNode';
import { CircuitSimulationMapper, PinBinding, ProbeBinding } from './CircSimulationMapper';
import type { CircuitMappingResult, MappedComponent, MappedPort } from './CircSimulationMapper';
import type { CircCircuit, CircComponent, CircPoint } from './CircProject';
import type { CircProject } from './CircProject';
import { Endpoint, Net } from './Net';
import type { Point } from './Net';
import { Value } from './Value';

/** Forwards evaluation to the original mapped node while the wrapper carries the prefixed id. */
class DelegatingEvaluator implements Evaluator {
  private readonly target: ComponentNode;

  constructor(target: ComponentNode) {
    this.target = target;
  }

  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return this.target.evaluate(inputs);
  }
}

function renamedNode(oldNode: ComponentNode, id: string): ComponentNode {
  const inputs: Port[] = [];
  for (let i: number = 0; i < oldNode.inputCount(); i++) {
    inputs.push(new Port(oldNode.inputWidth(i)));
  }
  const outputs: Port[] = [];
  for (let i: number = 0; i < oldNode.outputCount(); i++) {
    outputs.push(new Port(oldNode.outputWidth(i), oldNode.outputDelay(i)));
  }
  return new ComponentNode(id, inputs, outputs, new DelegatingEvaluator(oldNode));
}

class NetUnion {
  private readonly parent: number[] = [];

  add(): number {
    const id: number = this.parent.length;
    this.parent.push(id);
    return id;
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

interface RawNet {
  width: number;
  points: Point[];
  drivers: Endpoint[];
  sinks: Endpoint[];
}

interface PinInfo {
  componentIndex: number;
  label: string;
  width: number;
  output: boolean;
  facing: string;
  loc: CircPoint;
}

interface PortOffset {
  pin: PinInfo;
  dx: number;
  dy: number;
}

interface PlaceholderPort {
  modifiedIndex: number;
  childPinIndex: number;
  childPin: PinInfo;
}

interface InstanceWork {
  childName: string;
  childPrefix: string;
  instanceIndex: number;
  ports: PlaceholderPort[];
}

interface RawPortMeta {
  upstreamIndex: number;
  isOutput: boolean;
  nodeIndex: number;
  width: number;
  x: number;
  y: number;
  label: string;
  componentName: string;
  rawNetId: number;
}

interface RawComponentMeta {
  order: number;
  id: string;
  lib: string;
  name: string;
  label: string;
  ports: RawPortMeta[];
}

interface RootSlotSource {
  originalIndex: number;
  rawOrder: number;
  lib: string;
  name: string;
  label: string;
}

interface GroupedRawNet {
  raw: RawNet;
  index: number;
}

/** A top-level Pin exposed by the expanded circuit. */
export class ExpandedPin {
  readonly componentId: string;
  readonly label: string;
  readonly width: number;
  readonly output: boolean;
  readonly tristate: boolean;
  private readonly binding: PinBinding;

  constructor(componentId: string, binding: PinBinding) {
    this.componentId = componentId;
    this.label = binding.label;
    this.width = binding.width;
    this.output = binding.output;
    this.tristate = binding.tristate;
    this.binding = binding;
  }

  getState(): boolean[] {
    return this.binding.getState();
  }

  bit(index: number): boolean {
    return this.binding.bit(index);
  }

  value(): Value {
    return this.binding.value();
  }

  setState(bits: boolean[]): void {
    this.binding.setState(bits);
  }

  setBit(index: number, value: boolean): void {
    this.binding.setBit(index, value);
  }

  toggle(index: number = 0): void {
    this.binding.toggle(index);
  }
}

/** One expanded component port with its final flattened net id. */
export interface ExpandedPortInfo {
  readonly upstreamIndex: number;
  readonly isOutput: boolean;
  readonly nodeIndex: number;
  readonly width: number;
  readonly x: number;
  readonly y: number;
  readonly label: string;
  readonly componentName: string;
  readonly netId: number;
}

/** Mapping metadata retained for one expanded component. */
export interface ExpandedComponentInfo {
  readonly id: string;
  readonly lib: string;
  readonly name: string;
  readonly label: string;
  readonly ports: ExpandedPortInfo[];
}

/**
 * One original root-circuit component slot. A null component marks a
 * subcircuit/dropped slot kept only so root indices stay aligned with the
 * original circuit; it has no expanded node or ports.
 */
export interface ExpandedRootSlot {
  readonly originalIndex: number;
  readonly lib: string;
  readonly name: string;
  readonly label: string;
  readonly component: ExpandedComponentInfo | null;
}

/** One occurrence's original mapping result, with its expanded-id prefix. */
export interface ExpandedMappingSource {
  readonly prefix: string;
  readonly mapping: CircuitMappingResult;
}

/** Flat result of expanding one project circuit and all of its subcircuit instances. */
export class ExpandedCircuit {
  readonly circuitName: string;
  readonly nets: Net[];
  readonly components: ComponentNode[];
  readonly pins: ExpandedPin[];
  readonly componentInfos: ExpandedComponentInfo[];
  readonly rootSlots: ExpandedRootSlot[];
  readonly rootPinBindings: PinBinding[];
  readonly rootProbeBindings: ProbeBinding[];
  readonly mappingSources: ExpandedMappingSource[];

  constructor(circuitName: string, nets: Net[], components: ComponentNode[],
    pins: ExpandedPin[], componentInfos: ExpandedComponentInfo[] = [],
    rootSlots: ExpandedRootSlot[] = [], rootPinBindings: PinBinding[] = [],
    rootProbeBindings: ProbeBinding[] = [],
    mappingSources: ExpandedMappingSource[] = []) {
    this.circuitName = circuitName;
    this.nets = nets.slice();
    this.components = components.slice();
    this.pins = pins.slice();
    this.componentInfos = componentInfos.slice();
    this.rootSlots = rootSlots.slice();
    this.rootPinBindings = rootPinBindings.slice();
    this.rootProbeBindings = rootProbeBindings.slice();
    this.mappingSources = mappingSources.slice();
  }

  componentInfo(id: string): ExpandedComponentInfo | null {
    for (let i: number = 0; i < this.componentInfos.length; i++) {
      if (this.componentInfos[i].id === id) {
        return this.componentInfos[i];
      }
    }
    return null;
  }

  nodes(): ComponentNode[] {
    return this.components.slice();
  }

  getComponents(): ComponentNode[] {
    return this.components.slice();
  }

  getNets(): Net[] {
    return this.nets.slice();
  }

  component(id: string): ComponentNode | null {
    for (let i: number = 0; i < this.components.length; i++) {
      if (this.components[i].id === id) {
        return this.components[i];
      }
    }
    return null;
  }

  pin(label: string): ExpandedPin | null {
    return this.findPin(label);
  }

  findPin(label: string): ExpandedPin | null {
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].label === label) {
        return this.pins[i];
      }
    }
    return null;
  }

  pinsWithLabel(label: string): ExpandedPin[] {
    const out: ExpandedPin[] = [];
    for (let i: number = 0; i < this.pins.length; i++) {
      if (this.pins[i].label === label) {
        out.push(this.pins[i]);
      }
    }
    return out;
  }

  requirePin(label: string): ExpandedPin {
    const matches: ExpandedPin[] = this.pinsWithLabel(label);
    if (matches.length === 0) {
      throw new Error('No Pin with label "' + label + '"');
    }
    if (matches.length > 1) {
      throw new Error('Multiple Pins with label "' + label + '"');
    }
    return matches[0];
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
}

interface SortablePin {
  pin: PinInfo;
  order: number;
}

function sortPins(pins: PinInfo[], horizontal: boolean): PinInfo[] {
  const wrapped: SortablePin[] = [];
  for (let i: number = 0; i < pins.length; i++) {
    wrapped.push({ pin: pins[i], order: i });
  }
  wrapped.sort((left: SortablePin, right: SortablePin): number => {
    const a: CircPoint = left.pin.loc;
    const b: CircPoint = right.pin.loc;
    if (horizontal) {
      if (a.x !== b.x) {
        return a.x - b.x;
      }
      if (a.y !== b.y) {
        return a.y - b.y;
      }
    } else {
      if (a.y !== b.y) {
        return a.y - b.y;
      }
      if (a.x !== b.x) {
        return a.x - b.x;
      }
    }
    return left.order - right.order;
  });
  const out: PinInfo[] = [];
  for (let i: number = 0; i < wrapped.length; i++) {
    out.push(wrapped[i].pin);
  }
  return out;
}

function reverseFacing(facing: string): string {
  if (facing === 'east') {
    return 'west';
  }
  if (facing === 'west') {
    return 'east';
  }
  if (facing === 'north') {
    return 'south';
  }
  return 'north';
}

function rotateFromEast(dx: number, dy: number, facing: string): CircPoint {
  if (facing === 'north') {
    return { x: dy, y: -dx };
  }
  if (facing === 'west') {
    return { x: -dx, y: -dy };
  }
  if (facing === 'south') {
    return { x: -dy, y: dx };
  }
  return { x: dx, y: dy };
}

function classicDimension(maxThis: number, maxOthers: number): number {
  if (maxThis < 3) {
    return 30;
  }
  if (maxOthers === 0) {
    return 10 * maxThis;
  }
  return 10 * maxThis + 10;
}

function classicOffset(numFacing: number, numOpposite: number, maxOthers: number): number {
  const maxThis: number = Math.max(numFacing, numOpposite);
  let maxOffs: number;
  if (maxThis <= 1) {
    maxOffs = maxOthers === 0 ? 15 : 10;
  } else if (maxThis === 2) {
    maxOffs = 10;
  } else {
    maxOffs = maxOthers === 0 ? 5 : 10;
  }
  return maxOffs + 10 * Math.floor((maxThis - numFacing) / 2);
}

class Expander {
  private readonly project: CircProject;
  private readonly rawNets: RawNet[] = [];
  private readonly rawNodes: ComponentNode[] = [];
  private readonly union: NetUnion = new NetUnion();
  private readonly rootPins: ExpandedPin[] = [];
  private readonly rootPinBindings: PinBinding[] = [];
  private readonly rootProbeBindings: ProbeBinding[] = [];
  private readonly rawComponentMetas: RawComponentMeta[] = [];
  private readonly rootSlotSources: RootSlotSource[] = [];
  private readonly mappingSources: ExpandedMappingSource[] = [];
  private readonly rawToFinal: number[] = [];
  private readonly stack: string[] = [];

  constructor(project: CircProject) {
    this.project = project;
  }

  run(circuitName: string): ExpandedCircuit {
    const name: string = circuitName.length > 0 ? circuitName : this.project.mainName;
    if (name.length === 0) {
      throw new Error('Project has no main circuit name');
    }
    const root: CircCircuit | null = this.project.circuit(name);
    if (root === null) {
      throw new Error('Project has no circuit named "' + name + '"');
    }
    if (!this.hasSubcircuitInstance(root)) {
      return this.directExpansion(name, root);
    }
    this.expandOccurrence(name, '', true);
    const nets: Net[] = this.buildFinalNets();
    const componentInfos: ExpandedComponentInfo[] =
      this.buildComponentInfos();
    const rootSlots: ExpandedRootSlot[] = this.buildRootSlots(componentInfos);
    return new ExpandedCircuit(name, nets, this.rawNodes.slice(),
      this.rootPins.slice(), componentInfos, rootSlots,
      this.rootPinBindings.slice(), this.rootProbeBindings.slice(),
      this.mappingSources.slice());
  }

  private hasSubcircuitInstance(circuit: CircCircuit): boolean {
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component !== null && component !== undefined &&
        this.isSubcircuitComponent(component)) {
        return true;
      }
    }
    return false;
  }

  /**
   * Leaves a flat circuit on the direct mapper result so PulledNet and
   * SplitterNet net classes (and their thread/tunnel resolution) survive
   * expansion unchanged.
   */
  private directExpansion(name: string, circuit: CircCircuit): ExpandedCircuit {
    this.validateAppearance(circuit);
    const mapping: CircuitMappingResult = CircuitSimulationMapper.mapCircuit(circuit);
    this.mappingSources.push({ prefix: '', mapping: mapping });
    const infos: ExpandedComponentInfo[] = new Array<ExpandedComponentInfo>(
      mapping.components.length);
    const infoById: Map<string, ExpandedComponentInfo> = new Map<string, ExpandedComponentInfo>();
    for (let i: number = 0; i < mapping.components.length; i++) {
      const mapped: MappedComponent = mapping.components[i];
      const ports: ExpandedPortInfo[] = new Array<ExpandedPortInfo>(mapped.ports.length);
      for (let p: number = 0; p < mapped.ports.length; p++) {
        const port: MappedPort = mapped.ports[p];
        ports[p] = {
          upstreamIndex: port.upstreamIndex,
          isOutput: port.isOutput,
          nodeIndex: port.nodeIndex,
          width: port.width,
          x: port.x,
          y: port.y,
          label: port.label,
          componentName: port.componentName,
          netId: port.netId
        };
      }
      const info: ExpandedComponentInfo = {
        id: mapped.id,
        lib: mapped.lib,
        name: mapped.name,
        label: mapped.label,
        ports: ports
      };
      infos[i] = info;
      infoById.set(info.id, info);
    }
    const rootSlots: ExpandedRootSlot[] = new Array<ExpandedRootSlot>(
      circuit.components.length);
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      const info: ExpandedComponentInfo | undefined = infoById.get('c' + i);
      rootSlots[i] = {
        originalIndex: i,
        lib: component.lib,
        name: component.name,
        label: component.attributes['label'] ?? '',
        component: info === undefined ? null : info
      };
    }
    const pins: ExpandedPin[] = new Array<ExpandedPin>(mapping.pins.length);
    for (let i: number = 0; i < mapping.pins.length; i++) {
      const binding: PinBinding = mapping.pins[i];
      pins[i] = new ExpandedPin(binding.componentId, binding);
    }
    const nodes: ComponentNode[] = new Array<ComponentNode>(mapping.components.length);
    for (let i: number = 0; i < mapping.components.length; i++) {
      nodes[i] = mapping.components[i].node;
    }
    return new ExpandedCircuit(name, mapping.nets.slice(), nodes, pins, infos,
      rootSlots, mapping.pins.slice(), mapping.probes.slice(),
      this.mappingSources.slice());
  }

  private buildComponentInfos(): ExpandedComponentInfo[] {
    const infos: ExpandedComponentInfo[] = new Array<ExpandedComponentInfo>(
      this.rawComponentMetas.length);
    for (let i: number = 0; i < this.rawComponentMetas.length; i++) {
      const meta: RawComponentMeta = this.rawComponentMetas[i];
      const ports: ExpandedPortInfo[] = new Array<ExpandedPortInfo>(meta.ports.length);
      for (let p: number = 0; p < meta.ports.length; p++) {
        const rawPort: RawPortMeta = meta.ports[p];
        let netId: number = -1;
        if (rawPort.rawNetId >= 0 && rawPort.rawNetId < this.rawToFinal.length) {
          netId = this.rawToFinal[rawPort.rawNetId];
        }
        ports[p] = {
          upstreamIndex: rawPort.upstreamIndex,
          isOutput: rawPort.isOutput,
          nodeIndex: rawPort.nodeIndex,
          width: rawPort.width,
          x: rawPort.x,
          y: rawPort.y,
          label: rawPort.label,
          componentName: rawPort.componentName,
          netId: netId
        };
      }
      infos[meta.order] = {
        id: meta.id,
        lib: meta.lib,
        name: meta.name,
        label: meta.label,
        ports: ports
      };
    }
    return infos;
  }

  private buildRootSlots(infos: ExpandedComponentInfo[]): ExpandedRootSlot[] {
    const slots: ExpandedRootSlot[] = new Array<ExpandedRootSlot>(
      this.rootSlotSources.length);
    for (let i: number = 0; i < this.rootSlotSources.length; i++) {
      const source: RootSlotSource = this.rootSlotSources[i];
      const component: ExpandedComponentInfo | null = source.rawOrder >= 0 ?
        infos[source.rawOrder] : null;
      slots[i] = {
        originalIndex: source.originalIndex,
        lib: component !== null ? component.lib : source.lib,
        name: component !== null ? component.name : source.name,
        label: component !== null ? component.label : source.label,
        component: component
      };
    }
    return slots;
  }

  private expandOccurrence(circuitName: string, prefix: string,
    isRoot: boolean): Map<number, number> {
    const cycleAt: number = this.stack.indexOf(circuitName);
    if (cycleAt >= 0) {
      const cycle: string[] = [];
      for (let i: number = cycleAt; i < this.stack.length; i++) {
        cycle.push(this.stack[i]);
      }
      cycle.push(circuitName);
      throw new Error('Circular subcircuit reference: ' + cycle.join(' -> '));
    }
    const circuit: CircCircuit | null = this.project.circuit(circuitName);
    if (circuit === null) {
      throw new Error('Project has no circuit named "' + circuitName + '"');
    }
    this.stack.push(circuitName);
    try {
      return this.expandCircuit(circuit, prefix, isRoot);
    } finally {
      this.stack.pop();
    }
  }

  private expandCircuit(circuit: CircCircuit, prefix: string,
    isRoot: boolean): Map<number, number> {
    this.validateAppearance(circuit);
    const pins: PinInfo[] = this.pinsOf(circuit);
    const componentCount: number = circuit.components.length;
    const base: (CircComponent | null)[] = new Array<CircComponent | null>(componentCount);
    for (let i: number = 0; i < componentCount; i++) {
      base[i] = null;
    }
    const extras: CircComponent[] = [];
    const instances: InstanceWork[] = [];
    const placeholderIndices: Set<number> = new Set<number>();
    const dummyIndices: Set<number> = new Set<number>();

    for (let i: number = 0; i < componentCount; i++) {
      const component: CircComponent = circuit.components[i];
      if (component === null || component === undefined) {
        throw new Error('Circuit "' + circuit.name + '" component ' + i + ' is missing');
      }
      if (this.isSubcircuitComponent(component)) {
        const child: CircCircuit | null = this.project.circuit(component.name);
        if (child === null) {
          throw new Error('Circuit "' + circuit.name + '" component ' + i +
            ' (' + component.name + ') references missing circuit "' + component.name + '"');
        }
        const childPins: PinInfo[] = this.pinsOf(child);
        const offsets: PortOffset[] = this.portOffsets(child, childPins);
        const facing: string = this.instanceFacing(component, circuit, i);
        const work: InstanceWork = {
          childName: component.name,
          childPrefix: prefix.length > 0 ? prefix + '/' + component.name + '#' + i :
            component.name + '#' + i,
          instanceIndex: i,
          ports: []
        };
        if (offsets.length === 0) {
          const dummy: CircComponent = {
            lib: '0',
            name: 'Tunnel',
            loc: component.loc,
            attributes: this.singleAttribute('label',
              '__sub_empty_' + circuit.name + '_' + i + '_' + this.rawNodes.length)
          };
          base[i] = dummy;
          dummyIndices.add(i);
        }
        for (let p: number = 0; p < offsets.length; p++) {
          const off: PortOffset = offsets[p];
          const rotated: CircPoint = rotateFromEast(off.dx, off.dy, facing);
          const point: CircPoint = {
            x: component.loc.x + rotated.x,
            y: component.loc.y + rotated.y
          };
          const synthetic: CircComponent = {
            lib: '0',
            name: 'Pin',
            loc: point,
            attributes: this.syntheticPinAttributes(circuit.name, i,
              off.pin.componentIndex, off.pin.width)
          };
          let modifiedIndex: number;
          if (p === 0) {
            base[i] = synthetic;
            modifiedIndex = i;
          } else {
            modifiedIndex = componentCount + extras.length;
            extras.push(synthetic);
          }
          placeholderIndices.add(modifiedIndex);
          work.ports.push({
            modifiedIndex: modifiedIndex,
            childPinIndex: off.pin.componentIndex,
            childPin: off.pin
          });
        }
        instances.push(work);
      } else {
        base[i] = component;
      }
    }

    const modifiedComponents: CircComponent[] = new Array<CircComponent>(
      componentCount + extras.length);
    for (let i: number = 0; i < componentCount; i++) {
      const current: CircComponent | null = base[i];
      if (current === null || current === undefined) {
        throw new Error('Circuit "' + circuit.name + '" component ' + i + ' was not placed');
      }
      modifiedComponents[i] = current;
    }
    for (let i: number = 0; i < extras.length; i++) {
      modifiedComponents[componentCount + i] = extras[i];
    }

    const modified: CircCircuit = {
      name: circuit.name,
      attributes: circuit.attributes,
      components: modifiedComponents,
      wires: circuit.wires
    };
    const mapping: CircuitMappingResult = CircuitSimulationMapper.mapCircuit(modified);
    this.mappingSources.push({ prefix: prefix, mapping: mapping });

    const droppedIndices: Set<number> = new Set<number>();
    placeholderIndices.forEach((value: number): void => {
      droppedIndices.add(value);
    });
    dummyIndices.forEach((value: number): void => {
      droppedIndices.add(value);
    });
    if (!isRoot) {
      for (let i: number = 0; i < pins.length; i++) {
        droppedIndices.add(pins[i].componentIndex);
      }
    }

    const skipNetIds: Set<number> = new Set<number>();
    for (let i: number = 0; i < mapping.components.length; i++) {
      const mapped: MappedComponent = mapping.components[i];
      if (dummyIndices.has(i)) {
        const port: MappedPort | null = mapped.portByUpstream(0);
        if (port !== null && port.netId >= 0) {
          skipNetIds.add(port.netId);
        }
      }
    }

    const idMap: Map<string, string> = new Map<string, string>();
    const keptIndices: number[] = [];
    const keptNewIds: string[] = [];
    for (let i: number = 0; i < mapping.components.length; i++) {
      if (droppedIndices.has(i)) {
        continue;
      }
      const mapped: MappedComponent = mapping.components[i];
      const localId: string = 'c' + i;
      const newId: string = prefix.length > 0 ? prefix + '/' + localId : localId;
      const node: ComponentNode = renamedNode(mapped.node, newId);
      this.rawNodes.push(node);
      idMap.set(localId, newId);
      keptIndices.push(i);
      keptNewIds.push(newId);
    }

    const localToRaw: Map<number, number> = new Map<number, number>();
    for (let i: number = 0; i < mapping.nets.length; i++) {
      if (skipNetIds.has(i)) {
        continue;
      }
      const source: Net = mapping.nets[i];
      const drivers: Endpoint[] = [];
      const sourceDrivers: Endpoint[] = source.getDrivers();
      for (let d: number = 0; d < sourceDrivers.length; d++) {
        const remapped: Endpoint | null = this.remapEndpoint(sourceDrivers[d], idMap);
        if (remapped !== null) {
          drivers.push(remapped);
        }
      }
      const sinks: Endpoint[] = [];
      const sourceSinks: Endpoint[] = source.getSinks();
      for (let s: number = 0; s < sourceSinks.length; s++) {
        const remapped: Endpoint | null = this.remapEndpoint(sourceSinks[s], idMap);
        if (remapped !== null) {
          sinks.push(remapped);
        }
      }
      const raw: RawNet = {
        width: source.width,
        points: source.getPoints(),
        drivers: drivers,
        sinks: sinks
      };
      const rawId: number = this.union.add();
      this.rawNets.push(raw);
      localToRaw.set(i, rawId);
    }

    const rootOrderByIndex: Map<number, number> = new Map<number, number>();
    for (let k: number = 0; k < keptIndices.length; k++) {
      const localIndex: number = keptIndices[k];
      const mapped: MappedComponent = mapping.components[localIndex];
      const ports: RawPortMeta[] = new Array<RawPortMeta>(mapped.ports.length);
      for (let p: number = 0; p < mapped.ports.length; p++) {
        const port: MappedPort = mapped.ports[p];
        let rawNetId: number = -1;
        if (port.netId >= 0) {
          const raw: number | undefined = localToRaw.get(port.netId);
          if (raw !== undefined) {
            rawNetId = raw;
          }
        }
        ports[p] = {
          upstreamIndex: port.upstreamIndex,
          isOutput: port.isOutput,
          nodeIndex: port.nodeIndex,
          width: port.width,
          x: port.x,
          y: port.y,
          label: port.label,
          componentName: port.componentName,
          rawNetId: rawNetId
        };
      }
      const order: number = this.rawComponentMetas.length;
      this.rawComponentMetas.push({
        order: order,
        id: keptNewIds[k],
        lib: mapped.lib,
        name: mapped.name,
        label: mapped.label,
        ports: ports
      });
      if (isRoot && localIndex < componentCount) {
        rootOrderByIndex.set(localIndex, order);
      }
    }
    if (isRoot) {
      for (let j: number = 0; j < componentCount; j++) {
        const component: CircComponent = circuit.components[j];
        const labelRaw: string | undefined = component.attributes['label'];
        const order: number | undefined = rootOrderByIndex.get(j);
        this.rootSlotSources.push({
          originalIndex: j,
          rawOrder: order === undefined ? -1 : order,
          lib: component.lib,
          name: component.name,
          label: labelRaw === undefined ? '' : labelRaw
        });
      }
    }

    const boundaryNets: Map<number, number> = new Map<number, number>();
    if (!isRoot) {
      for (let i: number = 0; i < pins.length; i++) {
        const pin: PinInfo = pins[i];
        const mapped: MappedComponent | null = mapping.component('c' + pin.componentIndex);
        if (mapped === null) {
          throw new Error('Circuit "' + circuit.name + '" pin ' + pin.label +
            ' was not mapped');
        }
        const port: MappedPort | null = mapped.portByUpstream(0);
        if (port === null || port.netId < 0) {
          throw new Error('Circuit "' + circuit.name + '" pin ' + pin.label +
            ' has no net');
        }
        const rawId: number | undefined = localToRaw.get(port.netId);
        if (rawId === undefined) {
          throw new Error('Circuit "' + circuit.name + '" pin ' + pin.label +
            ' net was dropped');
        }
        boundaryNets.set(pin.componentIndex, rawId);
      }
    } else {
      for (let i: number = 0; i < mapping.pins.length; i++) {
        const binding: PinBinding = mapping.pins[i];
        const newId: string | undefined = idMap.get(binding.componentId);
        if (newId === undefined) {
          continue;
        }
        this.rootPins.push(new ExpandedPin(newId, binding));
        this.rootPinBindings.push(binding);
      }
      for (let i: number = 0; i < mapping.probes.length; i++) {
        const binding: ProbeBinding = mapping.probes[i];
        const newId: string | undefined = idMap.get(binding.componentId);
        if (newId === undefined) {
          continue;
        }
        this.rootProbeBindings.push(binding);
      }
    }

    for (let w: number = 0; w < instances.length; w++) {
      const work: InstanceWork = instances[w];
      const childBoundary: Map<number, number> =
        this.expandOccurrence(work.childName, work.childPrefix, false);
      for (let p: number = 0; p < work.ports.length; p++) {
        const port: PlaceholderPort = work.ports[p];
        const parentRaw: number | undefined = this.placeholderNet(
          mapping, localToRaw, port.modifiedIndex, circuit, work);
        const childRaw: number | undefined = childBoundary.get(port.childPinIndex);
        if (parentRaw === undefined || childRaw === undefined) {
          throw new Error('Subcircuit "' + work.childName + '" instance ' +
            work.instanceIndex + ' in circuit "' + circuit.name +
            '" could not connect pin "' + port.childPin.label + '"');
        }
        const parentNet: RawNet = this.rawNets[parentRaw];
        const childNet: RawNet = this.rawNets[childRaw];
        if (parentNet.width !== childNet.width) {
          throw new Error('Subcircuit "' + work.childName + '" instance ' +
            work.instanceIndex + ' in circuit "' + circuit.name + '" pin "' +
            port.childPin.label + '" width mismatch: parent net width ' +
            parentNet.width + ' vs pin width ' + childNet.width);
        }
        this.union.union(parentRaw, childRaw);
      }
    }

    return boundaryNets;
  }

  private placeholderNet(mapping: CircuitMappingResult,
    localToRaw: Map<number, number>, modifiedIndex: number,
    circuit: CircCircuit, work: InstanceWork): number | undefined {
    const mapped: MappedComponent | null = mapping.component('c' + modifiedIndex);
    if (mapped === null) {
      throw new Error('Subcircuit "' + work.childName + '" placeholder ' +
        modifiedIndex + ' in circuit "' + circuit.name + '" was not mapped');
    }
    const port: MappedPort | null = mapped.portByUpstream(0);
    if (port === null || port.netId < 0) {
      return undefined;
    }
    return localToRaw.get(port.netId);
  }

  private remapEndpoint(endpoint: Endpoint, idMap: Map<string, string>): Endpoint | null {
    const newId: string | undefined = idMap.get(endpoint.componentId);
    if (newId === undefined) {
      return null;
    }
    return new Endpoint(newId, endpoint.portId);
  }

  private isBuiltinLibrary(lib: string): boolean {
    const name: string = lib.trim();
    if (name.length === 0) {
      return false;
    }
    for (let i: number = 0; i < this.project.libraries.length; i++) {
      const entry = this.project.libraries[i];
      if (entry.name === name) {
        return entry.desc.trim().startsWith('#');
      }
    }
    return /^\d+$/.test(name);
  }

  private isSubcircuitComponent(component: CircComponent): boolean {
    return !this.isBuiltinLibrary(component.lib);
  }

  private singleAttribute(name: string, value: string): Record<string, string> {
    const attrs: Record<string, string> = {};
    attrs[name] = value;
    return attrs;
  }

  private syntheticPinAttributes(circuitName: string, instanceIndex: number,
    pinIndex: number, width: number): Record<string, string> {
    const attrs: Record<string, string> = {};
    attrs['label'] = '__sub_port_' + circuitName + '_' + instanceIndex + '_' + pinIndex;
    attrs['width'] = String(width);
    attrs['output'] = 'false';
    attrs['facing'] = 'east';
    return attrs;
  }

  private instanceFacing(component: CircComponent, circuit: CircCircuit,
    index: number): string {
    const raw: string | undefined = component.attributes['facing'];
    if (raw === undefined) {
      return 'east';
    }
    const value: string = raw.trim().toLowerCase();
    if (value !== 'east' && value !== 'west' && value !== 'north' && value !== 'south') {
      throw new Error('Circuit "' + circuit.name + '" component ' + index +
        ': invalid subcircuit facing "' + raw + '"');
    }
    return value;
  }

  private pinsOf(circuit: CircCircuit): PinInfo[] {
    const pins: PinInfo[] = [];
    for (let i: number = 0; i < circuit.components.length; i++) {
      const component: CircComponent = circuit.components[i];
      if (component === null || component === undefined) {
        continue;
      }
      if (this.isSubcircuitComponent(component)) {
        continue;
      }
      if (component.name !== 'Pin') {
        continue;
      }
      pins.push(this.parsePin(component, i, circuit));
    }
    return pins;
  }

  private parsePin(component: CircComponent, index: number,
    circuit: CircCircuit): PinInfo {
    const ctx: string = 'Circuit "' + circuit.name + '" pin ' + index;
    const width: number = this.parseWidth(component, ctx);
    const label: string = this.readLabel(component);
    let output: boolean = false;
    const typeRaw: string | undefined = component.attributes['type'];
    if (typeRaw !== undefined) {
      const typeValue: string = typeRaw.trim().toLowerCase();
      if (typeValue === 'output') {
        output = true;
      } else if (typeValue === 'input') {
        output = false;
      } else {
        throw new Error(ctx + ': invalid Pin type "' + typeRaw + '"');
      }
    } else if (component.attributes['output'] !== undefined) {
      output = this.parseBool(component.attributes['output'], ctx + ' output');
    }
    let facing: string = 'east';
    const facingRaw: string | undefined = component.attributes['facing'];
    if (facingRaw !== undefined) {
      facing = facingRaw.trim().toLowerCase();
      if (facing !== 'east' && facing !== 'west' &&
        facing !== 'north' && facing !== 'south') {
        throw new Error(ctx + ': invalid Pin facing "' + facingRaw + '"');
      }
    }
    return {
      componentIndex: index,
      label: label,
      width: width,
      output: output,
      facing: facing,
      loc: component.loc
    };
  }

  private readLabel(component: CircComponent): string {
    const value: string | undefined = component.attributes['label'];
    return value === undefined ? '' : value;
  }

  private parseBool(raw: string, ctx: string): boolean {
    const value: string = raw.trim().toLowerCase();
    if (value === 'true') {
      return true;
    }
    if (value === 'false') {
      return false;
    }
    throw new Error(ctx + ': expected true or false, found "' + raw + '"');
  }

  private parseWidth(component: CircComponent, ctx: string): number {
    const raw: string | undefined = component.attributes['width'];
    if (raw === undefined) {
      return 1;
    }
    let value: string = raw.trim();
    if (value.startsWith('/')) {
      value = value.substring(1);
    }
    if (!/^[+-]?\d+$/.test(value)) {
      throw new Error(ctx + ': invalid Pin width "' + raw + '"');
    }
    const width: number = Number(value);
    if (!Number.isInteger(width) || width < 1 || width > 64) {
      throw new Error(ctx + ': Pin width must be in 1..64');
    }
    return width;
  }

  private portOffsets(circuit: CircCircuit, pins: PinInfo[]): PortOffset[] {
    const appearance: string = this.validateAppearance(circuit);
    if (appearance === 'logisim_evolution') {
      return this.evolutionOffsets(circuit, pins);
    }
    return this.classicOffsets(pins);
  }

  private validateAppearance(circuit: CircCircuit): string {
    const appearance: string = this.appearanceOf(circuit);
    if (appearance === 'classic' || appearance === 'logisim_evolution') {
      return appearance;
    }
    if (appearance === 'custom') {
      throw new Error('Circuit "' + circuit.name +
        '" uses custom appearance, which SubcircuitExpander does not support');
    }
    if (appearance === 'fpga' || appearance === 'evolution') {
      throw new Error('Circuit "' + circuit.name +
        '" uses FPGA/Holy Cross appearance, which SubcircuitExpander does not support');
    }
    throw new Error('Circuit "' + circuit.name + '" appearance "' + appearance +
      '" is not supported by SubcircuitExpander (supported: classic, logisim_evolution)');
  }

  private appearanceOf(circuit: CircCircuit): string {
    const raw: string | undefined = circuit.attributes['appearance'];
    if (raw === undefined || raw.trim().length === 0) {
      return circuit.attributes['circuitnamedbox'] === undefined ?
        'classic' : 'logisim_evolution';
    }
    return raw.trim().toLowerCase();
  }

  private classicOffsets(pins: PinInfo[]): PortOffset[] {
    const north: PinInfo[] = [];
    const south: PinInfo[] = [];
    const east: PinInfo[] = [];
    const west: PinInfo[] = [];
    for (let i: number = 0; i < pins.length; i++) {
      const pin: PinInfo = pins[i];
      const edge: string = reverseFacing(pin.facing);
      if (edge === 'north') {
        north.push(pin);
      } else if (edge === 'south') {
        south.push(pin);
      } else if (edge === 'east') {
        east.push(pin);
      } else {
        west.push(pin);
      }
    }
    const northSorted: PinInfo[] = sortPins(north, true);
    const southSorted: PinInfo[] = sortPins(south, true);
    const eastSorted: PinInfo[] = sortPins(east, false);
    const westSorted: PinInfo[] = sortPins(west, false);
    const numNorth: number = northSorted.length;
    const numSouth: number = southSorted.length;
    const numEast: number = eastSorted.length;
    const numWest: number = westSorted.length;
    const maxVert: number = Math.max(numNorth, numSouth);
    const maxHorz: number = Math.max(numEast, numWest);
    const offsNorth: number = classicOffset(numNorth, numSouth, maxHorz);
    const offsSouth: number = classicOffset(numSouth, numNorth, maxHorz);
    const offsEast: number = classicOffset(numEast, numWest, maxVert);
    const offsWest: number = classicOffset(numWest, numEast, maxVert);
    const width: number = classicDimension(maxVert, maxHorz);
    const height: number = classicDimension(maxHorz, maxVert);

    let ax: number = 0;
    let ay: number = 0;
    if (numEast > 0) {
      ax = width;
      ay = offsEast;
    } else if (numNorth > 0) {
      ax = offsNorth;
      ay = 0;
    } else if (numWest > 0) {
      ax = 0;
      ay = offsWest;
    } else if (numSouth > 0) {
      ax = offsSouth;
      ay = height;
    }

    const out: PortOffset[] = [];
    for (let i: number = 0; i < westSorted.length; i++) {
      out.push({ pin: westSorted[i], dx: -ax, dy: offsWest - ay + i * 10 });
    }
    for (let i: number = 0; i < eastSorted.length; i++) {
      out.push({ pin: eastSorted[i], dx: width - ax, dy: offsEast - ay + i * 10 });
    }
    for (let i: number = 0; i < northSorted.length; i++) {
      out.push({ pin: northSorted[i], dx: offsNorth - ax + i * 10, dy: -ay });
    }
    for (let i: number = 0; i < southSorted.length; i++) {
      out.push({ pin: southSorted[i], dx: offsSouth - ax + i * 10, dy: height - ay });
    }
    return out;
  }

  private evolutionOffsets(circuit: CircCircuit, pins: PinInfo[]): PortOffset[] {
    const west: PinInfo[] = [];
    const east: PinInfo[] = [];
    let maxLeftLabelLength: number = 0;
    let maxRightLabelLength: number = 0;
    for (let i: number = 0; i < pins.length; i++) {
      const pin: PinInfo = pins[i];
      const labelWidth: number = pin.label.length * 8;
      if (pin.output) {
        east.push(pin);
        if (labelWidth > maxRightLabelLength) {
          maxRightLabelLength = labelWidth;
        }
      } else {
        west.push(pin);
        if (labelWidth > maxLeftLabelLength) {
          maxLeftLabelLength = labelWidth;
        }
      }
    }
    const westSorted: PinInfo[] = sortPins(west, false);
    const eastSorted: PinInfo[] = sortPins(east, false);
    const numEast: number = eastSorted.length;
    const numWest: number = westSorted.length;
    const fixedRaw: string | undefined = circuit.attributes['circuitnamedboxfixedsize'];
    const fixed: boolean = fixedRaw !== undefined &&
      fixedRaw.trim().toLowerCase() === 'true';
    const titleWidth: number = circuit.name.length * 8;
    const textWidth: number = fixed ? 25 * 8 :
      Math.max(maxLeftLabelLength + maxRightLabelLength + 35, titleWidth + 15);
    const width: number = Math.floor(textWidth / 10) * 10 + 20;
    const ax: number = numEast > 0 ? width : 0;
    const out: PortOffset[] = [];
    for (let i: number = 0; i < westSorted.length; i++) {
      out.push({ pin: westSorted[i], dx: -ax, dy: i * 20 });
    }
    for (let i: number = 0; i < eastSorted.length; i++) {
      out.push({ pin: eastSorted[i], dx: width - ax, dy: i * 20 });
    }
    return out;
  }

  private buildFinalNets(): Net[] {
    const groups: Map<number, GroupedRawNet[]> = new Map<number, GroupedRawNet[]>();
    const order: number[] = [];
    for (let i: number = 0; i < this.rawNets.length; i++) {
      const root: number = this.union.find(i);
      let group: GroupedRawNet[] | undefined = groups.get(root);
      if (group === undefined) {
        group = [];
        groups.set(root, group);
        order.push(root);
      }
      group.push({ raw: this.rawNets[i], index: i });
    }
    this.rawToFinal.length = 0;
    for (let i: number = 0; i < this.rawNets.length; i++) {
      this.rawToFinal.push(-1);
    }
    const nets: Net[] = [];
    for (let n: number = 0; n < order.length; n++) {
      const group: GroupedRawNet[] = groups.get(order[n]) as GroupedRawNet[];
      const width: number = group[0].raw.width;
      const points: Point[] = [];
      const pointKeys: Set<string> = new Set<string>();
      const drivers: Endpoint[] = [];
      const sinkList: Endpoint[] = [];
      const driverKeys: Set<string> = new Set<string>();
      const sinkKeys: Set<string> = new Set<string>();
      for (let g: number = 0; g < group.length; g++) {
        const raw: RawNet = group[g].raw;
        this.rawToFinal[group[g].index] = n;
        if (raw.width !== width) {
          throw new Error('Net width conflict after subcircuit expansion: ' +
            width + ' vs ' + raw.width);
        }
        for (let p: number = 0; p < raw.points.length; p++) {
          const point: Point = raw.points[p];
          const key: string = point.x + ',' + point.y;
          if (!pointKeys.has(key)) {
            pointKeys.add(key);
            points.push(point);
          }
        }
        for (let d: number = 0; d < raw.drivers.length; d++) {
          const endpoint: Endpoint = raw.drivers[d];
          if (!driverKeys.has(endpoint.key())) {
            driverKeys.add(endpoint.key());
            drivers.push(endpoint);
          }
        }
        for (let s: number = 0; s < raw.sinks.length; s++) {
          const endpoint: Endpoint = raw.sinks[s];
          if (!sinkKeys.has(endpoint.key())) {
            sinkKeys.add(endpoint.key());
            sinkList.push(endpoint);
          }
        }
      }
      nets.push(new Net(n, width, points, drivers, sinkList));
    }
    return nets;
  }
}

/**
 * Expands circuitName (or the project main circuit when empty) and every
 * subcircuit instance reachable from it into flat ComponentNode / Net objects.
 * Throws on missing circuits, circular references, width conflicts, and
 * appearance kinds without geometry in CircProject.
 */
export function expandSubcircuits(project: CircProject,
  circuitName: string = ''): ExpandedCircuit {
  if (project === null || project === undefined) {
    throw new Error('Project to expand is missing');
  }
  if (typeof circuitName !== 'string') {
    throw new Error('Circuit name to expand must be a string');
  }
  return new Expander(project).run(circuitName);
}
