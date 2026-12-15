/**
 * Adapter from SubcircuitExpander's flat ExpandedCircuit to the
 * CircuitMappingResult consumed by pages, TruthTable and Chronogram.
 *
 * Root components keep their original circuit index: root Pin/Probe bindings
 * are the original mapper bindings, and every root slot (including dropped
 * subcircuit slots) stays at its original position in `components` so
 * pinAt(originalIndex), component('c' + originalIndex) and
 * readSimulatedProbe()/Chronogram array indexing all agree. Dropped slots are
 * represented by an inert zero-port component node; expanded instance
 * components are appended after the root slots with their path-prefixed ids
 * and independent state.
 *
 * Limitations: expanded nets are rebuilt by SubcircuitExpander as plain Net
 * instances, so PulledNet pull behavior and SplitterNet bit-level splitting
 * are not preserved after flattening. Only top-level Pins/Probes are exposed
 * through pins/probes; probes inside instances stay as expanded components.
 */

import { ComponentNode, Evaluator, Port } from './ComponentNode';
import {
  CircuitMappingResult,
  MappedAdvancedIo,
  MappedComponent,
  MappedHdlTcl,
  MappedIo,
  MappedMemory,
  MappedPort,
  MappedSoc,
  MappedTtl,
  MappedWiringState,
  PinBinding,
  ProbeBinding
} from './CircSimulationMapper';
import type { CircProject } from './CircProject';
import {
  ExpandedCircuit,
  ExpandedComponentInfo,
  ExpandedMappingSource,
  ExpandedPortInfo,
  ExpandedRootSlot,
  expandSubcircuits
} from './SubcircuitExpander';
import { Value } from './Value';

class InertEvaluator implements Evaluator {
  evaluate(node: ComponentNode, inputs: Value[]): Value[] {
    return [];
  }
}

function buildMappedComponent(info: ExpandedComponentInfo, index: number,
  node: ComponentNode): MappedComponent {
  const ports: MappedPort[] = new Array<MappedPort>(info.ports.length);
  for (let i: number = 0; i < info.ports.length; i++) {
    const port: ExpandedPortInfo = info.ports[i];
    ports[i] = new MappedPort(
      index, info.id, port.componentName, port.label,
      port.upstreamIndex, port.isOutput, port.nodeIndex,
      port.width, port.x, port.y, port.netId
    );
  }
  return new MappedComponent(index, info.id, info.lib, info.name, info.label,
    node, ports);
}

function buildPlaceholderComponent(slot: ExpandedRootSlot, index: number,
  inertEvaluator: Evaluator): MappedComponent {
  const id: string = 'c' + slot.originalIndex;
  const node: ComponentNode = new ComponentNode(id,
    new Array<Port>(0), new Array<Port>(0), inertEvaluator);
  return new MappedComponent(index, id, slot.lib, slot.name, slot.label,
    node, new Array<MappedPort>(0));
}

/**
 * Adapts an already-expanded circuit into a CircuitMappingResult. Reuses the
 * root PinBinding/ProbeBinding instances so state, setters and simulation
 * updates stay live for the original component ids and indices.
 */
export function adaptExpandedCircuit(expanded: ExpandedCircuit): CircuitMappingResult {
  if (expanded === null || expanded === undefined) {
    throw new Error('Expanded circuit to adapt is missing');
  }
  const nodeById: Map<string, ComponentNode> = new Map<string, ComponentNode>();
  for (let i: number = 0; i < expanded.components.length; i++) {
    const node: ComponentNode = expanded.components[i];
    if (nodeById.has(node.id)) {
      throw new Error('Expanded circuit has duplicate component "' + node.id + '"');
    }
    nodeById.set(node.id, node);
  }
  const infos: ExpandedComponentInfo[] = expanded.componentInfos;
  if (infos.length !== expanded.components.length) {
    throw new Error('Expanded circuit is missing component metadata (' +
      infos.length + ' infos for ' + expanded.components.length + ' components)');
  }

  const components: MappedComponent[] = [];
  const consumed: Set<string> = new Set<string>();
  const inertEvaluator: Evaluator = new InertEvaluator();
  for (let i: number = 0; i < expanded.rootSlots.length; i++) {
    const slot: ExpandedRootSlot = expanded.rootSlots[i];
    if (slot.originalIndex !== components.length) {
      throw new Error('Root slot index ' + slot.originalIndex +
        ' is not aligned with component position ' + components.length);
    }
    if (slot.component === null) {
      const placeholder: MappedComponent =
        buildPlaceholderComponent(slot, components.length, inertEvaluator);
      components.push(placeholder);
      consumed.add(placeholder.id);
      continue;
    }
    const info: ExpandedComponentInfo = slot.component;
    if (consumed.has(info.id)) {
      throw new Error('Duplicate expanded component metadata for "' + info.id + '"');
    }
    const node: ComponentNode | undefined = nodeById.get(info.id);
    if (node === undefined) {
      throw new Error('Expanded circuit has no node for component "' + info.id + '"');
    }
    components.push(buildMappedComponent(info, components.length, node));
    consumed.add(info.id);
  }
  for (let i: number = 0; i < infos.length; i++) {
    const info: ExpandedComponentInfo = infos[i];
    if (consumed.has(info.id)) {
      continue;
    }
    const node: ComponentNode | undefined = nodeById.get(info.id);
    if (node === undefined) {
      throw new Error('Expanded circuit has no node for component "' + info.id + '"');
    }
    components.push(buildMappedComponent(info, components.length, node));
    consumed.add(info.id);
  }

  const indexById: Map<string, number> = new Map<string, number>();
  for (let i: number = 0; i < components.length; i++) {
    indexById.set(components[i].id, i);
  }
  const memories: MappedMemory[] = [];
  const ios: MappedIo[] = [];
  const advancedIos: MappedAdvancedIo[] = [];
  const wiringStates: MappedWiringState[] = [];
  const ttls: MappedTtl[] = [];
  const hdlTcls: MappedHdlTcl[] = [];
  const socs: MappedSoc[] = [];
  for (let s: number = 0; s < expanded.mappingSources.length; s++) {
    const source: ExpandedMappingSource = expanded.mappingSources[s];
    const prefix: string = source.prefix;
    const sourceId = (localId: string): string =>
      prefix.length > 0 ? prefix + '/' + localId : localId;
    const sourceMapping: CircuitMappingResult = source.mapping;
    for (let i: number = 0; i < sourceMapping.memories.length; i++) {
      const entry: MappedMemory = sourceMapping.memories[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      memories.push(new MappedMemory(index, newId, entry.componentName,
        entry.label, entry.definition));
    }
    for (let i: number = 0; i < sourceMapping.ios.length; i++) {
      const entry: MappedIo = sourceMapping.ios[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      ios.push(new MappedIo(index, newId, entry.componentName,
        entry.label, entry.definition));
    }
    for (let i: number = 0; i < sourceMapping.advancedIos.length; i++) {
      const entry: MappedAdvancedIo = sourceMapping.advancedIos[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      advancedIos.push(new MappedAdvancedIo(index, newId, entry.componentName,
        entry.label, entry.definition));
    }
    for (let i: number = 0; i < sourceMapping.wiringStates.length; i++) {
      const entry: MappedWiringState = sourceMapping.wiringStates[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      wiringStates.push(new MappedWiringState(index, newId, entry.componentName,
        entry.label, entry.definition));
    }
    for (let i: number = 0; i < sourceMapping.ttls.length; i++) {
      const entry: MappedTtl = sourceMapping.ttls[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      const node: ComponentNode | undefined = nodeById.get(newId);
      if (index === undefined || node === undefined) {
        continue;
      }
      ttls.push(new MappedTtl(index, newId, entry.componentName, entry.label,
        node, entry.combinational, entry.sequential));
    }
    for (let i: number = 0; i < sourceMapping.hdlTcls.length; i++) {
      const entry: MappedHdlTcl = sourceMapping.hdlTcls[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      hdlTcls.push(new MappedHdlTcl(index, newId, entry.componentName,
        entry.label, entry.definition));
    }
    for (let i: number = 0; i < sourceMapping.socs.length; i++) {
      const entry: MappedSoc = sourceMapping.socs[i];
      const newId: string = sourceId(entry.componentId);
      const index: number | undefined = indexById.get(newId);
      if (index === undefined) {
        continue;
      }
      socs.push(new MappedSoc(index, newId, entry.componentName,
        entry.canonicalName, entry.label, entry.definition));
    }
  }

  const pins: PinBinding[] = expanded.rootPinBindings.slice();
  const probes: ProbeBinding[] = expanded.rootProbeBindings.slice();
  return new CircuitMappingResult(expanded.nets.slice(), components, pins, probes,
    memories, ios, advancedIos, wiringStates, ttls, hdlTcls, socs);
}

/** Expands project/circuitName and adapts it to a CircuitMappingResult. */
export function mapExpandedProject(project: CircProject,
  circuitName: string = ''): CircuitMappingResult {
  const expanded: ExpandedCircuit = expandSubcircuits(project, circuitName);
  return adaptExpandedCircuit(expanded);
}

/** Convenience class facade for callers that prefer a named entry point. */
export class ExpandedProjectMapper {
  static mapExpanded(expanded: ExpandedCircuit): CircuitMappingResult {
    return adaptExpandedCircuit(expanded);
  }

  static mapProject(project: CircProject,
    circuitName: string = ''): CircuitMappingResult {
    return mapExpandedProject(project, circuitName);
  }
}
