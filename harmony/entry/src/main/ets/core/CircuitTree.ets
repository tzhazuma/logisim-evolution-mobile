import type { CircComponent, CircProject } from './CircProject';
import { canonicalLibrary } from './ProjectLibraryManager';

export interface CircuitTreeNode {
  name: string;
  depth: number;
  main: boolean;
  current: boolean;
  cycle: boolean;
}

function resolveMainName(project: CircProject): string {
  if (project.mainName.length > 0 && project.circuit(project.mainName) !== null) {
    return project.mainName;
  }
  return project.circuits.length > 0 ? project.circuits[0].name : '';
}

function builtinLibraryNames(project: CircProject): string[] {
  const names: string[] = [];
  for (let i: number = 0; i < project.libraries.length; i++) {
    const desc: string = project.libraries[i].desc;
    const name: string = project.libraries[i].name;
    if (canonicalLibrary(desc).length > 0 || canonicalLibrary(name).length > 0) {
      names.push(name);
    }
  }
  return names;
}

function directDependencies(project: CircProject, builtins: string[]): Record<string, string[]> {
  const result: Record<string, string[]> = {};
  for (let c: number = 0; c < project.circuits.length; c++) {
    const circuitName: string = project.circuits[c].name;
    const children: string[] = [];
    const components: CircComponent[] = project.circuits[c].components;
    for (let i: number = 0; i < components.length; i++) {
      const component: CircComponent = components[i];
      if (project.circuit(component.name) === null) {
        continue;
      }
      if (builtins.indexOf(component.lib) >= 0) {
        continue;
      }
      if (children.indexOf(component.name) < 0) {
        children.push(component.name);
      }
    }
    result[circuitName] = children;
  }
  return result;
}

function emitNode(mainName: string, name: string, depth: number, currentCircuit: string,
  out: CircuitTreeNode[], deps: Record<string, string[]>, stack: string[],
  visited: string[]): void {
  const isMain: boolean = name === mainName;
  const isCurrent: boolean = name === currentCircuit;
  if (stack.indexOf(name) >= 0) {
    out.push({ name: name, depth: depth, main: isMain, current: isCurrent, cycle: true });
    return;
  }
  if (visited.indexOf(name) >= 0) {
    return;
  }
  visited.push(name);
  out.push({ name: name, depth: depth, main: isMain, current: isCurrent, cycle: false });
  stack.push(name);
  const children: string[] = deps[name] !== undefined ? deps[name] : [];
  for (let i: number = 0; i < children.length; i++) {
    emitNode(mainName, children[i], depth + 1, currentCircuit, out, deps, stack, visited);
  }
  stack.pop();
}

/**
 * Flattens the project circuit hierarchy starting at the main circuit. Every
 * circuit is included; disconnected circuits are appended as extra roots.
 */
export function buildCircuitTree(project: CircProject | null,
  currentCircuit: string): CircuitTreeNode[] {
  const out: CircuitTreeNode[] = [];
  if (project === null || project.circuits.length === 0) {
    return out;
  }
  const mainName: string = resolveMainName(project);
  const deps: Record<string, string[]> = directDependencies(project,
    builtinLibraryNames(project));
  const visited: string[] = [];
  const stack: string[] = [];
  if (mainName.length > 0) {
    emitNode(mainName, mainName, 0, currentCircuit, out, deps, stack, visited);
  }
  for (let i: number = 0; i < project.circuits.length; i++) {
    const name: string = project.circuits[i].name;
    if (visited.indexOf(name) < 0) {
      emitNode(mainName, name, 0, currentCircuit, out, deps, stack, visited);
    }
  }
  return out;
}
