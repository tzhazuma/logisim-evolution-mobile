/**
 * Read-only circuit and project statistics for the .circ document screen.
 * Memory/clock counts and approximate nets are structural heuristics.
 */

import type { CircCircuit, CircComponent, CircProject, CircLibrary, CircPoint } from './CircProject';

export interface CircuitStats {
  circuitName: string;
  componentCount: number;
  wireCount: number;
  pinCount: number;
  inputPinCount: number;
  outputPinCount: number;
  memoryCount: number;
  clockCount: number;
  subcircuitCount: number;
  approximateNets: number;
  libraryRows: string[];
  typeRows: string[];
  projectCircuitCount: number;
  projectComponentCount: number;
  projectWireCount: number;
}

function stripHash(raw: string): string {
  let text: string = raw.trim();
  while (text.startsWith('#')) {
    text = text.substring(1);
  }
  return text;
}

function libraryLabel(project: CircProject, rawLib: string): string {
  if (rawLib.length === 0) {
    return '(none)';
  }
  for (let i: number = 0; i < project.libraries.length; i++) {
    const library: CircLibrary = project.libraries[i];
    if (library.name === rawLib) {
      const desc: string = stripHash(library.desc);
      return desc.length > 0 ? desc : library.name;
    }
  }
  const stripped: string = stripHash(rawLib);
  const lowered: string = stripped.toLowerCase();
  for (let i: number = 0; i < project.libraries.length; i++) {
    const library: CircLibrary = project.libraries[i];
    if (stripHash(library.desc).toLowerCase() === lowered ||
      stripHash(library.name).toLowerCase() === lowered) {
      const desc: string = stripHash(library.desc);
      return desc.length > 0 ? desc : library.name;
    }
  }
  return stripped;
}

function isMemoryComponent(lowerName: string): boolean {
  return lowerName.indexOf('ram') >= 0 || lowerName.indexOf('rom') >= 0 ||
    lowerName.indexOf('register') >= 0 || lowerName.indexOf('memory') >= 0 ||
    lowerName.indexOf('counter') >= 0 || lowerName.indexOf('latch') >= 0 ||
    lowerName.indexOf('flip-flop') >= 0 || lowerName.indexOf('flipflop') >= 0 ||
    lowerName.indexOf('flip flop') >= 0 || lowerName.indexOf('shift') >= 0 ||
    lowerName.indexOf('eeprom') >= 0;
}

function approximateNets(circuit: CircCircuit): number {
  if (circuit.wires.length === 0) {
    return 0;
  }
  const pointIds: Map<string, number> = new Map<string, number>();
  const parent: number[] = [];
  const pointId = (point: CircPoint): number => {
    const key: string = point.x + ',' + point.y;
    const existing: number | undefined = pointIds.get(key);
    if (existing !== undefined) {
      return existing;
    }
    const id: number = parent.length;
    parent.push(id);
    pointIds.set(key, id);
    return id;
  };
  const find = (start: number): number => {
    let current: number = start;
    while (parent[current] !== current) {
      const grand: number = parent[parent[current]];
      parent[current] = grand;
      current = parent[current];
    }
    return current;
  };
  for (let i: number = 0; i < circuit.wires.length; i++) {
    const a: number = find(pointId(circuit.wires[i].from));
    const b: number = find(pointId(circuit.wires[i].to));
    if (a !== b) {
      parent[a] = b;
    }
  }
  let groups: number = 0;
  for (let i: number = 0; i < parent.length; i++) {
    if (parent[i] === i) {
      groups++;
    }
  }
  return groups;
}

export function computeCircuitStats(project: CircProject, circuit: CircCircuit): CircuitStats {
  const byLibrary: Map<string, number> = new Map<string, number>();
  const byType: Map<string, number> = new Map<string, number>();
  let pins: number = 0;
  let inputPins: number = 0;
  let outputPins: number = 0;
  let memory: number = 0;
  let clocks: number = 0;
  let subcircuits: number = 0;
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    const name: string = component.name;
    const lower: string = name.toLowerCase();
    if (name === 'Pin') {
      pins++;
      const output: string | undefined = component.attributes['output'];
      const type: string | undefined = component.attributes['type'];
      if ((output !== undefined && output.toLowerCase() === 'true') ||
        (type !== undefined && type.toLowerCase() === 'output')) {
        outputPins++;
      } else {
        inputPins++;
      }
    }
    if (isMemoryComponent(lower)) {
      memory++;
    }
    if (lower.indexOf('clock') >= 0) {
      clocks++;
    }
    if (project.circuit(name) !== null) {
      subcircuits++;
    }
    const library: string = libraryLabel(project, component.lib);
    const libraryCount: number | undefined = byLibrary.get(library);
    byLibrary.set(library, libraryCount === undefined ? 1 : libraryCount + 1);
    const typeCount: number | undefined = byType.get(name);
    byType.set(name, typeCount === undefined ? 1 : typeCount + 1);
  }
  const libraryKeys: string[] = [];
  byLibrary.forEach((_value: number, key: string) => {
    libraryKeys.push(key);
  });
  libraryKeys.sort((a: string, b: string): number => a.localeCompare(b));
  const libraryRows: string[] = [];
  for (let i: number = 0; i < libraryKeys.length; i++) {
    const count: number | undefined = byLibrary.get(libraryKeys[i]);
    libraryRows.push(libraryKeys[i] + ': ' + (count === undefined ? 0 : count));
  }
  const typeKeys: string[] = [];
  byType.forEach((_value: number, key: string) => {
    typeKeys.push(key);
  });
  typeKeys.sort((a: string, b: string): number => {
    const ac: number = byType.get(a) ?? 0;
    const bc: number = byType.get(b) ?? 0;
    if (ac !== bc) {
      return bc - ac;
    }
    return a.localeCompare(b);
  });
  const typeRows: string[] = [];
  const typeLimit: number = 8;
  for (let i: number = 0; i < typeKeys.length && i < typeLimit; i++) {
    const count: number | undefined = byType.get(typeKeys[i]);
    typeRows.push(typeKeys[i] + ': ' + (count === undefined ? 0 : count));
  }
  if (typeKeys.length > typeLimit) {
    let rest: number = 0;
    for (let i: number = typeLimit; i < typeKeys.length; i++) {
      const count: number | undefined = byType.get(typeKeys[i]);
      rest += count === undefined ? 0 : count;
    }
    typeRows.push('... (+' + (typeKeys.length - typeLimit) + ' 类, ' + rest + ')');
  }
  let projectComponents: number = 0;
  let projectWires: number = 0;
  for (let i: number = 0; i < project.circuits.length; i++) {
    projectComponents += project.circuits[i].components.length;
    projectWires += project.circuits[i].wires.length;
  }
  return {
    circuitName: circuit.name,
    componentCount: circuit.components.length,
    wireCount: circuit.wires.length,
    pinCount: pins,
    inputPinCount: inputPins,
    outputPinCount: outputPins,
    memoryCount: memory,
    clockCount: clocks,
    subcircuitCount: subcircuits,
    approximateNets: approximateNets(circuit),
    libraryRows: libraryRows,
    typeRows: typeRows,
    projectCircuitCount: project.circuits.length,
    projectComponentCount: projectComponents,
    projectWireCount: projectWires
  };
}

export function formatCircuitStats(stats: CircuitStats): string[] {
  const lines: string[] = [];
  lines.push('当前电路：' + stats.circuitName);
  lines.push('组件总数：' + stats.componentCount);
  lines.push('导线数：' + stats.wireCount);
  lines.push('顶层引脚：' + stats.pinCount + '（输入 ' + stats.inputPinCount +
    ' / 输出 ' + stats.outputPinCount + '）');
  lines.push('存储/时序器件：' + stats.memoryCount);
  lines.push('时钟器件：' + stats.clockCount);
  lines.push('层级子电路实例：' + stats.subcircuitCount +
    '（工程共 ' + stats.projectCircuitCount + ' 个电路）');
  lines.push('近似网络（导线连通组）：' + stats.approximateNets);
  lines.push('按库统计：' + (stats.libraryRows.length === 0 ? '无' :
    stats.libraryRows.join('，')));
  lines.push('主要类型：' + (stats.typeRows.length === 0 ? '无' :
    stats.typeRows.join('，')));
  lines.push('整个工程：' + stats.projectCircuitCount + ' 个电路，' +
    stats.projectComponentCount + ' 个组件，' + stats.projectWireCount + ' 条导线');
  return lines;
}
