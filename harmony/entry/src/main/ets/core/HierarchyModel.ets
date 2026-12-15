/**
 * Read-only hierarchy / live-state inspection model for the .circ document screen.
 *
 * Walks the project circuit definitions using the same subcircuit rule as
 * SubcircuitExpander (component library is not a builtin library). Missing and
 * cyclic subcircuit references become flagged leaf nodes instead of throwing.
 * Nothing in this module mutates the project.
 *
 * Expanded mapper ids follow SubcircuitExpander's naming:
 *   - root component at index i:            c<i>
 *   - child of instance at root index i:    <ComponentName>#<i>/c<localIndex>
 *   - nested instances append /<Name>#<i>
 */

import type {
  CircCircuit,
  CircComponent,
  CircLibrary,
  CircProject,
  CircWire
} from './CircProject';
import type {
  CircuitMappingResult,
  MappedComponent,
  PinBinding
} from './CircSimulationMapper';
import type { SimulationResult } from './Simulator';
import type { ClockState } from './WiringStateComponents';
import { Value } from './Value';

const MAX_DEPTH: number = 10;
const MAX_NODES: number = 300;
const MAX_VALUE_ITEMS: number = 6;

/** One occurrence of a circuit in the hierarchy tree. */
export class HierarchyNode {
  readonly circuitName: string;
  readonly instanceName: string;
  readonly label: string;
  readonly instanceIndex: number;
  readonly x: number;
  readonly y: number;
  readonly depth: number;
  readonly mappingPrefix: string;
  readonly key: string;
  readonly path: string;
  readonly root: boolean;
  readonly cyclic: boolean;
  readonly missing: boolean;
  readonly note: string;
  readonly parent: HierarchyNode | null;
  readonly children: HierarchyNode[] = [];

  constructor(circuitName: string, instanceName: string, label: string,
    instanceIndex: number, x: number, y: number, depth: number,
    mappingPrefix: string, key: string, path: string, root: boolean,
    cyclic: boolean, missing: boolean, note: string, parent: HierarchyNode | null) {
    this.circuitName = circuitName;
    this.instanceName = instanceName;
    this.label = label;
    this.instanceIndex = instanceIndex;
    this.x = x;
    this.y = y;
    this.depth = depth;
    this.mappingPrefix = mappingPrefix;
    this.key = key;
    this.path = path;
    this.root = root;
    this.cyclic = cyclic;
    this.missing = missing;
    this.note = note;
    this.parent = parent;
  }

  enterable(): boolean {
    return !this.cyclic && !this.missing;
  }
}

/** One rendered row in the hierarchy panel tree. */
export interface HierarchyRow {
  key: string;
  nodeKey: string;
  text: string;
  color: string;
  indent: number;
}

function isBuiltinLibrary(project: CircProject, lib: string): boolean {
  const name: string = lib.trim();
  if (name.length === 0) {
    return false;
  }
  for (let i: number = 0; i < project.libraries.length; i++) {
    const entry: CircLibrary = project.libraries[i];
    if (entry.name === name) {
      return entry.desc.trim().startsWith('#');
    }
  }
  return /^\d+$/.test(name);
}

function isBuiltinComponent(project: CircProject, component: CircComponent): boolean {
  return isBuiltinLibrary(project, component.lib);
}

/** Builds the hierarchy tree rooted at circuitName (main circuit when empty). */
export function buildHierarchyTree(project: CircProject | null,
  circuitName: string = ''): HierarchyNode | null {
  if (project === null) {
    return null;
  }
  let name: string = circuitName;
  if (name.length === 0) {
    name = project.mainName;
  }
  if (name.length === 0 && project.circuits.length > 0) {
    name = project.circuits[0].name;
  }
  if (name.length === 0) {
    return null;
  }
  const rootCircuit: CircCircuit | null = project.circuit(name);
  if (rootCircuit === null) {
    return null;
  }
  const budget: number[] = [MAX_NODES];
  const root: HierarchyNode = new HierarchyNode(name, name, name, -1, 0, 0, 0,
    '', 'root:' + name, name, true, false, false, '', null);
  budget[0] = budget[0] - 1;
  const stack: string[] = [name];
  buildChildren(project, rootCircuit, root, stack, budget);
  return root;
}

function buildChildren(project: CircProject, circuit: CircCircuit, parent: HierarchyNode,
  stack: string[], budget: number[]): void {
  if (parent.depth >= MAX_DEPTH) {
    return;
  }
  const components: CircComponent[] = circuit.components;
  for (let i: number = 0; i < components.length; i++) {
    if (budget[0] <= 0) {
      return;
    }
    const component: CircComponent = components[i];
    if (isBuiltinComponent(project, component)) {
      continue;
    }
    const childName: string = component.name;
    const rawLabel: string | undefined = component.attributes['label'];
    const label: string = rawLabel !== undefined && rawLabel.length > 0 ?
      rawLabel : childName;
    const prefix: string = parent.mappingPrefix.length > 0 ?
      parent.mappingPrefix + '/' + childName + '#' + i : childName + '#' + i;
    const labelPart: string = label === childName ? childName :
      label + ' (' + childName + ')';
    const path: string = parent.path + ' \u203a ' + labelPart + ' #' + i;
    const childCircuit: CircCircuit | null = project.circuit(childName);
    if (childCircuit === null) {
      parent.children.push(new HierarchyNode(childName, childName, label, i,
        component.loc.x, component.loc.y, parent.depth + 1, prefix,
        prefix + childName, path, false, false, true,
        '缺失子电路 "' + childName + '"', parent));
      budget[0] = budget[0] - 1;
      continue;
    }
    if (stack.indexOf(childCircuit.name) >= 0) {
      parent.children.push(new HierarchyNode(childCircuit.name, childName, label, i,
        component.loc.x, component.loc.y, parent.depth + 1, prefix,
        prefix + childCircuit.name, path, false, true, false,
        '循环引用: ' + stack.join(' -> ') + ' -> ' + childCircuit.name, parent));
      budget[0] = budget[0] - 1;
      continue;
    }
    const child: HierarchyNode = new HierarchyNode(childCircuit.name, childName, label, i,
      component.loc.x, component.loc.y, parent.depth + 1, prefix,
      prefix + childCircuit.name, path, false, false, false, '', parent);
    budget[0] = budget[0] - 1;
    parent.children.push(child);
    stack.push(childCircuit.name);
    buildChildren(project, childCircuit, child, stack, budget);
    stack.pop();
  }
}

/** Finds a node by key, or null. */
export function findHierarchyNode(root: HierarchyNode | null,
  key: string): HierarchyNode | null {
  if (root === null || key.length === 0) {
    return null;
  }
  if (root.key === key) {
    return root;
  }
  for (let i: number = 0; i < root.children.length; i++) {
    const found: HierarchyNode | null = findHierarchyNode(root.children[i], key);
    if (found !== null) {
      return found;
    }
  }
  return null;
}

/** Depth-first flattening of the tree. */
export function flattenHierarchy(root: HierarchyNode | null): HierarchyNode[] {
  const out: HierarchyNode[] = [];
  if (root !== null) {
    collectHierarchy(root, out);
  }
  return out;
}

function collectHierarchy(node: HierarchyNode, out: HierarchyNode[]): void {
  out.push(node);
  for (let i: number = 0; i < node.children.length; i++) {
    collectHierarchy(node.children[i], out);
  }
}

/** Expanded mapper id for a local component of this scope. */
export function hierarchyMappedId(node: HierarchyNode, componentIndex: number): string {
  return node.mappingPrefix.length > 0 ?
    node.mappingPrefix + '/c' + componentIndex : 'c' + componentIndex;
}

function liveValue(node: HierarchyNode, componentIndex: number, component: CircComponent,
  mapping: CircuitMappingResult | null,
  simulation: SimulationResult | null): string | null {
  if (mapping === null) {
    return null;
  }
  const id: string = hierarchyMappedId(node, componentIndex);
  const mapped: MappedComponent | null = mapping.component(id);
  if (mapped === null) {
    return null;
  }
  const clock: ClockState | null = mapping.clockStateById(id);
  if (clock !== null) {
    return clock.getValue().toHexString();
  }
  if (node.root && component.name === 'Pin') {
    const pin: PinBinding | null = mapping.pinAt(componentIndex);
    if (pin !== null) {
      return pin.value().toHexString();
    }
  }
  if (simulation === null) {
    return null;
  }
  if (mapped.ports.length > 0) {
    const netId: number = mapped.ports[0].netId;
    if (netId >= 0) {
      const value: Value | undefined = simulation.values.get(netId);
      if (value !== undefined) {
        return value.toHexString();
      }
    }
  }
  return null;
}

/** Compact one-line summary (counts plus live outputs/pins/clocks) for a node. */
export function summarizeHierarchyScope(project: CircProject, node: HierarchyNode,
  mapping: CircuitMappingResult | null,
  simulation: SimulationResult | null): string {
  if (node.missing) {
    return '状态: ' + node.note;
  }
  if (node.cyclic) {
    return '状态: ' + node.note;
  }
  const circuit: CircCircuit | null = project.circuit(node.circuitName);
  if (circuit === null) {
    return '状态: 找不到电路定义';
  }
  const components: CircComponent[] = circuit.components;
  let subcircuits: number = 0;
  const live: string[] = [];
  for (let i: number = 0; i < components.length; i++) {
    const component: CircComponent = components[i];
    if (!isBuiltinComponent(project, component)) {
      subcircuits++;
      continue;
    }
    if (live.length >= MAX_VALUE_ITEMS) {
      continue;
    }
    const value: string | null = liveValue(node, i, component, mapping, simulation);
    if (value === null) {
      continue;
    }
    const rawLabel: string | undefined = component.attributes['label'];
    const name: string = rawLabel !== undefined && rawLabel.length > 0 ?
      rawLabel : component.name + '#' + i;
    live.push(name + '=' + value);
  }
  let text: string = '组件 ' + components.length + ' · 导线 ' + circuit.wires.length +
    ' · 实例 ' + subcircuits;
  if (live.length === 0) {
    text += ' · 状态: ' + (mapping === null ? '未映射' : '无引脚值');
  } else {
    text += ' · ' + live.join(' ');
    if (live.length >= MAX_VALUE_ITEMS && components.length > MAX_VALUE_ITEMS) {
      text += ' ...';
    }
  }
  return text;
}

/** Detailed read-only inspection lines for one scope. */
export function hierarchyScopeLines(project: CircProject | null, node: HierarchyNode | null,
  mapping: CircuitMappingResult | null,
  simulation: SimulationResult | null): string[] {
  const lines: string[] = [];
  if (project === null || node === null) {
    lines.push('没有可检查的范围');
    return lines;
  }
  lines.push('路径: ' + node.path + (node.root ? ' （顶层）' : ' （子电路实例 · 只读）'));
  if (node.missing) {
    lines.push(node.note);
    lines.push('该实例引用的子电路不在当前工程中，无法进入检查。');
    return lines;
  }
  if (node.cyclic) {
    lines.push(node.note);
    lines.push('检测到循环引用，已停止展开该分支。');
    return lines;
  }
  const circuit: CircCircuit | null = project.circuit(node.circuitName);
  if (circuit === null) {
    lines.push('找不到电路定义 "' + node.circuitName + '"');
    return lines;
  }
  let subcircuits: number = 0;
  for (let i: number = 0; i < circuit.components.length; i++) {
    if (!isBuiltinComponent(project, circuit.components[i])) {
      subcircuits++;
    }
  }
  lines.push('电路: ' + circuit.name + ' · 组件 ' + circuit.components.length +
    ' · 导线 ' + circuit.wires.length + ' · 子电路实例 ' + subcircuits);
  lines.push('实时状态: ' + summarizeHierarchyScope(project, node, mapping, simulation));
  lines.push('映射前缀: ' + (node.mappingPrefix.length > 0 ? node.mappingPrefix : '(根)'));
  lines.push('—— 本地组件（只读）——');
  const componentLimit: number = Math.min(circuit.components.length, 120);
  for (let i: number = 0; i < componentLimit; i++) {
    const component: CircComponent = circuit.components[i];
    const rawLabel: string | undefined = component.attributes['label'];
    const label: string = rawLabel !== undefined && rawLabel.length > 0 ?
      rawLabel : component.name;
    const where: string = '@(' + component.loc.x + ',' + component.loc.y + ')';
    if (!isBuiltinComponent(project, component)) {
      const childMissing: boolean = project.circuit(component.name) === null;
      lines.push('  #' + i + ' [子电路] ' + label + ' -> ' + component.name +
        (childMissing ? ' (缺失)' : '') + ' ' + where);
      continue;
    }
    const id: string = hierarchyMappedId(node, i);
    const value: string | null = liveValue(node, i, component, mapping, simulation);
    const kind: string = component.name;
    const mappedPresent: boolean = mapping !== null && mapping.component(id) !== null;
    const boundaryPort: boolean = !mappedPresent && !node.root && component.name === 'Pin';
    lines.push('  #' + i + ' [' + kind + '] ' + label + ' id=' + id +
      (value === null ? '' : ' = ' + value) +
      (boundaryPort ? ' （边界端口，已合并入父级网络）' : '') + ' ' + where);
  }
  if (circuit.components.length > componentLimit) {
    lines.push('  ... 其余 ' + (circuit.components.length - componentLimit) +
      ' 个组件未列出');
  }
  lines.push('—— 本地导线（只读）——');
  const wireLimit: number = Math.min(circuit.wires.length, 80);
  for (let i: number = 0; i < wireLimit; i++) {
    const wire: CircWire = circuit.wires[i];
    lines.push('  w#' + i + ' (' + wire.from.x + ',' + wire.from.y + ') -> (' +
      wire.to.x + ',' + wire.to.y + ')');
  }
  if (circuit.wires.length > wireLimit) {
    lines.push('  ... 其余 ' + (circuit.wires.length - wireLimit) + ' 条导线未列出');
  }
  return lines;
}

/** Builds the tree rows (with live summaries) for the hierarchy panel. */
export function buildHierarchyRows(project: CircProject, root: HierarchyNode,
  scope: HierarchyNode, mapping: CircuitMappingResult | null,
  simulation: SimulationResult | null): HierarchyRow[] {
  const nodes: HierarchyNode[] = flattenHierarchy(root);
  const limit: number = Math.min(nodes.length, 140);
  const rows: HierarchyRow[] = [];
  for (let i: number = 0; i < limit; i++) {
    const node: HierarchyNode = nodes[i];
    const current: boolean = node.key === scope.key;
    const mark: string = (current ? '▶ ' : '') +
      (node.cyclic ? '[循环] ' : '') + (node.missing ? '[缺失] ' : '');
    const position: string = node.root ? '顶层' : '#' + node.instanceIndex +
      ' @(' + node.x + ',' + node.y + ')';
    const summary: string = summarizeHierarchyScope(project, node, mapping, simulation);
    const row: HierarchyRow = {
      key: node.key + '|' + i,
      nodeKey: node.key,
      text: mark + node.label + ' [' + node.circuitName + '] ' + position + '\n    ' + summary,
      color: current ? '#7dd3fc' : ((node.cyclic || node.missing) ? '#fbbf24' : '#e2e8f0'),
      indent: node.depth
    };
    rows.push(row);
  }
  if (nodes.length > limit) {
    const truncated: HierarchyRow = {
      key: 'truncated|' + nodes.length,
      nodeKey: '',
      text: '... 其余 ' + (nodes.length - limit) + ' 个层级节点未列出',
      color: '#64748b',
      indent: 0
    };
    rows.push(truncated);
  }
  return rows;
}
