/**
 * Logisim Mobile - .circ project merge and standalone subcircuit export.
 *
 * Mirrors the upstream File > Merge project workflow and the ExportSubcircuit
 * dialog at the CircProject level:
 *   - the selected circuit of a source project and every transitively
 *     referenced internal subcircuit are collected;
 *   - name collisions with the destination project rename the imported
 *     circuit (Name_1, Name_2, ...) and rewrite every subcircuit comp.name
 *     reference in the imported closure;
 *   - project libraries needed by imported circuits are reused by desc or
 *     added under a free numeric name, with component.lib remapped when a
 *     source library name collides with an unrelated destination library;
 *   - all circuit-level XML (attributes, extra attributes, preserved
 *     elements, wires, component XML) is carried through unchanged, and the
 *     destination project's source/version/main and root XML stay untouched;
 *   - export builds an independent project containing a circuit, all of its
 *     internal dependencies and only the libraries those circuits reference.
 *
 * Validation is strict and atomic: duplicate circuit names in either project,
 * missing subcircuit dependencies and circular references throw before the
 * destination project is mutated.
 *
 * Limitations: HDL-IP components (VHDL Entity, BLIF Component) are treated as
 * built-in library components and carried through as inline XML content;
 * external VHDL/BLIF source files or HDL entities referenced outside the
 * project are not resolved, merged or exported.
 */

import { CircProject } from './CircProject';
import type {
  CircCircuit,
  CircComponent,
  CircExtraAttribute,
  CircLibrary,
  CircPreservedElement
} from './CircProject';
import { cloneCircCircuit } from './CircEditHistory';

/** One imported circuit whose name collided and was changed. */
export interface MergeRename {
  originalName: string;
  mergedName: string;
}

/** Summary returned by a successful merge. */
export interface MergeResult {
  rootSourceName: string;
  rootMergedName: string;
  /** Merged circuit names in dependency-first order (root last). */
  addedCircuits: string[];
  renamed: MergeRename[];
  /** Destination library names newly added by the merge. */
  addedLibraries: string[];
  /** Source library name -> destination library name. */
  libraryMap: Record<string, string>;
}

/* ------------------------------------------------------------------ */
/* Deep clone helpers for project-level snapshots                      */
/* ------------------------------------------------------------------ */

function cloneExtraAttributes(source: CircExtraAttribute[] | undefined): CircExtraAttribute[] | undefined {
  if (source === undefined) {
    return undefined;
  }
  const out: CircExtraAttribute[] = [];
  for (let i: number = 0; i < source.length; i++) {
    out.push({ name: source[i].name, value: source[i].value });
  }
  return out;
}

function clonePreserved(source: CircPreservedElement[] | undefined): CircPreservedElement[] | undefined {
  if (source === undefined) {
    return undefined;
  }
  const out: CircPreservedElement[] = [];
  for (let i: number = 0; i < source.length; i++) {
    out.push({ name: source[i].name, raw: source[i].raw });
  }
  return out;
}

function cloneLibrary(library: CircLibrary): CircLibrary {
  const out: CircLibrary = {
    name: library.name,
    desc: library.desc
  };
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(library.extraAttributes);
  if (extra !== undefined) {
    out.extraAttributes = extra;
  }
  const preserved: CircPreservedElement[] | undefined = clonePreserved(library.preservedElements);
  if (preserved !== undefined) {
    out.preservedElements = preserved;
  }
  return out;
}

/** Deep clone used for merge undo/redo snapshots; never aliases the source. */
export function cloneCircProject(project: CircProject): CircProject {
  const copy: CircProject = new CircProject();
  copy.source = project.source;
  copy.version = project.version;
  copy.mainName = project.mainName;
  const libraries: CircLibrary[] = [];
  for (let i: number = 0; i < project.libraries.length; i++) {
    libraries.push(cloneLibrary(project.libraries[i]));
  }
  copy.libraries = libraries;
  const circuits: CircCircuit[] = [];
  for (let i: number = 0; i < project.circuits.length; i++) {
    circuits.push(cloneCircCircuit(project.circuits[i]));
  }
  copy.circuits = circuits;
  const rootExtra: CircExtraAttribute[] | undefined = cloneExtraAttributes(project.extraAttributes);
  copy.extraAttributes = rootExtra !== undefined ? rootExtra : [];
  const rootPreserved: CircPreservedElement[] | undefined = clonePreserved(project.preservedElements);
  copy.preservedElements = rootPreserved !== undefined ? rootPreserved : [];
  const mainExtra: CircExtraAttribute[] | undefined = cloneExtraAttributes(project.mainExtraAttributes);
  copy.mainExtraAttributes = mainExtra !== undefined ? mainExtra : [];
  const mainPreserved: CircPreservedElement[] | undefined = clonePreserved(project.mainPreservedElements);
  copy.mainPreservedElements = mainPreserved !== undefined ? mainPreserved : [];
  return copy;
}

function restoreCircProject(target: CircProject, snapshot: CircProject): void {
  target.source = snapshot.source;
  target.version = snapshot.version;
  target.mainName = snapshot.mainName;
  target.libraries = snapshot.libraries;
  target.circuits = snapshot.circuits;
  target.extraAttributes = snapshot.extraAttributes;
  target.preservedElements = snapshot.preservedElements;
  target.mainExtraAttributes = snapshot.mainExtraAttributes;
  target.mainPreservedElements = snapshot.mainPreservedElements;
}

/* ------------------------------------------------------------------ */
/* Validation and dependency traversal                                 */
/* ------------------------------------------------------------------ */

function validateCircuitNames(project: CircProject, label: string): void {
  const seen: Set<string> = new Set<string>();
  for (let i: number = 0; i < project.circuits.length; i++) {
    const name: string = project.circuits[i].name;
    if (name === null || name === undefined || name.length === 0) {
      throw new Error('Duplicate or empty circuit name in ' + label + ': circuit #' + i +
        ' has an empty name');
    }
    if (seen.has(name)) {
      throw new Error('Duplicate circuit name "' + name + '" in ' + label +
        '; rename one of the duplicate circuits before merging');
    }
    seen.add(name);
  }
}

function findLibrary(project: CircProject, name: string): CircLibrary | null {
  for (let i: number = 0; i < project.libraries.length; i++) {
    if (project.libraries[i].name === name) {
      return project.libraries[i];
    }
  }
  return null;
}

function isBuiltinLibrary(project: CircProject, lib: string): boolean {
  const name: string = lib.trim();
  if (name.length === 0) {
    return false;
  }
  const entry: CircLibrary | null = findLibrary(project, name);
  if (entry !== null) {
    return entry.desc.trim().startsWith('#');
  }
  return /^\d+$/.test(name);
}

function isSubcircuitComponent(project: CircProject, component: CircComponent): boolean {
  return !isBuiltinLibrary(project, component.lib);
}

class DependencyCollector {
  private readonly project: CircProject;
  private readonly label: string;
  private readonly stack: string[] = [];
  private readonly done: Set<string> = new Set<string>();
  private readonly ordered: string[] = [];

  constructor(project: CircProject, label: string) {
    this.project = project;
    this.label = label;
  }

  collect(rootName: string): string[] {
    validateCircuitNames(this.project, this.label);
    const root: CircCircuit | null = this.project.circuit(rootName);
    if (root === null) {
      throw new Error('Circuit "' + rootName + '" does not exist in ' + this.label);
    }
    this.visit(rootName);
    return this.ordered;
  }

  private visit(name: string): void {
    if (this.done.has(name)) {
      return;
    }
    for (let i: number = 0; i < this.stack.length; i++) {
      if (this.stack[i] === name) {
        const cycle: string[] = [];
        for (let j: number = i; j < this.stack.length; j++) {
          cycle.push(this.stack[j]);
        }
        cycle.push(name);
        throw new Error('Circular subcircuit reference in ' + this.label + ': ' +
          cycle.join(' -> '));
      }
    }
    const circuit: CircCircuit | null = this.project.circuit(name);
    if (circuit === null) {
      throw new Error('Missing subcircuit dependency "' + name + '" in ' + this.label);
    }
    this.stack.push(name);
    try {
      for (let c: number = 0; c < circuit.components.length; c++) {
        const component: CircComponent = circuit.components[c];
        if (!isSubcircuitComponent(this.project, component)) {
          continue;
        }
        const childName: string = component.name;
        if (childName === null || childName === undefined || childName.length === 0) {
          throw new Error('Circuit "' + name + '" component #' + c +
            ' has an empty subcircuit name');
        }
        if (this.project.circuit(childName) === null) {
          throw new Error('Circuit "' + name + '" component #' + c +
            ' references missing subcircuit "' + childName + '"');
        }
        this.visit(childName);
      }
    } finally {
      this.stack.pop();
    }
    this.done.add(name);
    this.ordered.push(name);
  }
}

/**
 * Returns the selected circuit and every reachable internal subcircuit in
 * dependency-first order (root last). Throws on duplicate circuit names,
 * a missing root, missing subcircuit dependencies and cycles.
 */
export function collectSubcircuitDependencies(project: CircProject,
  circuitName: string): string[] {
  if (project === null || project === undefined) {
    throw new Error('Project is missing');
  }
  if (circuitName === null || circuitName === undefined || circuitName.length === 0) {
    throw new Error('Circuit name to collect must not be empty');
  }
  return new DependencyCollector(project, 'project').collect(circuitName);
}

/* ------------------------------------------------------------------ */
/* Merge                                                               */
/* ------------------------------------------------------------------ */

function allocateCircuitName(originalName: string, used: Set<string>): string {
  if (!used.has(originalName)) {
    return originalName;
  }
  let suffix: number = 1;
  while (used.has(originalName + '_' + suffix)) {
    suffix++;
  }
  return originalName + '_' + suffix;
}

function platformLibraryName(used: Set<string>): string {
  let maxNumeric: number = -1;
  used.forEach((name: string): void => {
    if (/^\d+$/.test(name)) {
      const value: number = Number(name);
      if (Number.isSafeInteger(value) && value > maxNumeric) {
        maxNumeric = value;
      }
    }
  });
  let next: number = maxNumeric + 1;
  while (used.has(String(next))) {
    next++;
  }
  return String(next);
}

function findReusableLibrary(project: CircProject, source: CircLibrary): CircLibrary | null {
  for (let i: number = 0; i < project.libraries.length; i++) {
    const entry: CircLibrary = project.libraries[i];
    if (entry.name === source.name && entry.desc === source.desc) {
      return entry;
    }
  }
  for (let i: number = 0; i < project.libraries.length; i++) {
    const entry: CircLibrary = project.libraries[i];
    if (entry.desc === source.desc) {
      return entry;
    }
  }
  return null;
}

interface LibraryPlan {
  mapping: Map<string, string>;
  added: CircLibrary[];
  addedNames: string[];
}

function planLibraries(source: CircProject, destination: CircProject): LibraryPlan {
  const mapping: Map<string, string> = new Map<string, string>();
  const usedNames: Set<string> = new Set<string>();
  for (let i: number = 0; i < destination.libraries.length; i++) {
    usedNames.add(destination.libraries[i].name);
  }
  const plannedAdds: CircLibrary[] = [];
  const addedNames: string[] = [];
  for (let i: number = 0; i < source.libraries.length; i++) {
    const sourceLib: CircLibrary = source.libraries[i];
    if (mapping.has(sourceLib.name)) {
      continue;
    }
    const reusable: CircLibrary | null = findReusableLibrary(destination, sourceLib);
    if (reusable !== null) {
      mapping.set(sourceLib.name, reusable.name);
      continue;
    }
    let targetName: string = sourceLib.name;
    if (targetName.length === 0 || usedNames.has(targetName)) {
      targetName = platformLibraryName(usedNames);
    }
    const added: CircLibrary = cloneLibrary(sourceLib);
    added.name = targetName;
    plannedAdds.push(added);
    usedNames.add(targetName);
    addedNames.push(targetName);
    mapping.set(sourceLib.name, targetName);
  }
  return { mapping: mapping, added: plannedAdds, addedNames: addedNames };
}

function planMergedCircuits(source: CircProject, destination: CircProject,
  orderedNames: string[], libraryMap: Map<string, string>,
  renamed: MergeRename[]): CircCircuit[] {
  const usedNames: Set<string> = new Set<string>();
  for (let i: number = 0; i < destination.circuits.length; i++) {
    usedNames.add(destination.circuits[i].name);
  }
  const nameMap: Map<string, string> = new Map<string, string>();
  for (let i: number = 0; i < orderedNames.length; i++) {
    const original: string = orderedNames[i];
    const merged: string = allocateCircuitName(original, usedNames);
    usedNames.add(merged);
    nameMap.set(original, merged);
    if (merged !== original) {
      renamed.push({ originalName: original, mergedName: merged });
    }
  }
  const planned: CircCircuit[] = [];
  for (let i: number = 0; i < orderedNames.length; i++) {
    const originalName: string = orderedNames[i];
    const sourceCircuit: CircCircuit | null = source.circuit(originalName);
    if (sourceCircuit === null) {
      throw new Error('Missing subcircuit dependency "' + originalName + '" in source project');
    }
    const mergedName: string | undefined = nameMap.get(originalName);
    if (mergedName === undefined) {
      throw new Error('Internal merge error: no name assigned for "' + originalName + '"');
    }
    const cloned: CircCircuit = cloneCircCircuit(sourceCircuit);
    cloned.name = mergedName;
    if (cloned.attributes['circuit'] !== undefined) {
      cloned.attributes['circuit'] = mergedName;
    }
    for (let c: number = 0; c < cloned.components.length; c++) {
      const sourceComponent: CircComponent = sourceCircuit.components[c];
      const clonedComponent: CircComponent = cloned.components[c];
      if (isSubcircuitComponent(source, sourceComponent)) {
        const targetName: string | undefined = nameMap.get(sourceComponent.name);
        if (targetName === undefined) {
          throw new Error('Circuit "' + originalName + '" component #' + c +
            ' references missing subcircuit "' + sourceComponent.name + '"');
        }
        clonedComponent.name = targetName;
      }
      if (clonedComponent.lib.trim().length > 0) {
        const targetLib: string | undefined = libraryMap.get(sourceComponent.lib);
        if (targetLib !== undefined) {
          clonedComponent.lib = targetLib;
        }
      }
    }
    planned.push(cloned);
  }
  return planned;
}

/**
 * Validates and merges sourceCircuitName and its recursive internal
 * subcircuit dependencies from sourceProject into destinationProject.
 * On error nothing is mutated. On success the returned circuits have been
 * appended (dependencies first, root last) and missing libraries added.
 */
export function mergeCircuits(destinationProject: CircProject,
  sourceProject: CircProject, sourceCircuitName: string): MergeResult {
  if (destinationProject === null || destinationProject === undefined) {
    throw new Error('Destination project is missing');
  }
  if (sourceProject === null || sourceProject === undefined) {
    throw new Error('Source project is missing');
  }
  validateCircuitNames(destinationProject, 'destination project');
  const ordered: string[] = new DependencyCollector(sourceProject, 'source project')
    .collect(sourceCircuitName);
  const renamed: MergeRename[] = [];
  const libraryPlan: LibraryPlan = planLibraries(sourceProject, destinationProject);
  const libraryMap: Map<string, string> = libraryPlan.mapping;
  const planned: CircCircuit[] = planMergedCircuits(sourceProject, destinationProject,
    ordered, libraryMap, renamed);

  const result: MergeResult = {
    rootSourceName: sourceCircuitName,
    rootMergedName: planned[planned.length - 1].name,
    addedCircuits: [],
    renamed: renamed,
    addedLibraries: libraryPlan.addedNames.slice(),
    libraryMap: {}
  };
  libraryMap.forEach((value: string, key: string): void => {
    result.libraryMap[key] = value;
  });
  for (let i: number = 0; i < libraryPlan.added.length; i++) {
    destinationProject.libraries.push(libraryPlan.added[i]);
  }
  for (let i: number = 0; i < planned.length; i++) {
    destinationProject.circuits.push(planned[i]);
    result.addedCircuits.push(planned[i].name);
  }
  return result;
}

/**
 * Project-level merge with bounded undo/redo snapshots. Only merges performed
 * through this object are recorded; each merge is one history step that
 * restores/removes every imported circuit and library in one operation.
 */
export class CircProjectMerger {
  private readonly project: CircProject;
  private readonly limit: number;
  private readonly undoStack: CircProject[] = [];
  private readonly redoStack: CircProject[] = [];

  constructor(project: CircProject, limit: number = 100) {
    if (project === null || project === undefined) {
      throw new Error('CircProjectMerger requires a project');
    }
    if (!Number.isSafeInteger(limit) || limit <= 0) {
      throw new Error('CircProjectMerger limit must be a positive integer');
    }
    this.project = project;
    this.limit = limit;
  }

  merge(sourceProject: CircProject, sourceCircuitName: string): MergeResult {
    const before: CircProject = cloneCircProject(this.project);
    const result: MergeResult = mergeCircuits(this.project, sourceProject, sourceCircuitName);
    this.undoStack.push(before);
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    this.redoStack.length = 0;
    return result;
  }

  canUndo(): boolean {
    return this.undoStack.length > 0;
  }

  canRedo(): boolean {
    return this.redoStack.length > 0;
  }

  undoSize(): number {
    return this.undoStack.length;
  }

  redoSize(): number {
    return this.redoStack.length;
  }

  clearHistory(): void {
    this.undoStack.length = 0;
    this.redoStack.length = 0;
  }

  undo(): boolean {
    if (this.undoStack.length === 0) {
      return false;
    }
    const previous: CircProject | undefined = this.undoStack.pop();
    if (previous === undefined) {
      return false;
    }
    this.redoStack.push(cloneCircProject(this.project));
    if (this.redoStack.length > this.limit) {
      this.redoStack.shift();
    }
    restoreCircProject(this.project, cloneCircProject(previous));
    return true;
  }

  redo(): boolean {
    if (this.redoStack.length === 0) {
      return false;
    }
    const next: CircProject | undefined = this.redoStack.pop();
    if (next === undefined) {
      return false;
    }
    this.undoStack.push(cloneCircProject(this.project));
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    restoreCircProject(this.project, cloneCircProject(next));
    return true;
  }
}

/* ------------------------------------------------------------------ */
/* Standalone export                                                   */
/* ------------------------------------------------------------------ */

/**
 * Builds an independent CircProject containing circuitName (default main),
 * its recursive internal subcircuit dependencies, and only the libraries
 * referenced by those circuits. The source project is not modified.
 */
export function exportSubcircuitProject(project: CircProject,
  circuitName: string = ''): CircProject {
  if (project === null || project === undefined) {
    throw new Error('Project to export is missing');
  }
  validateCircuitNames(project, 'project');
  let rootName: string = circuitName.trim();
  if (rootName.length === 0) {
    rootName = project.mainName;
  }
  if (rootName.length === 0) {
    if (project.circuits.length === 0) {
      throw new Error('Project has no circuits to export');
    }
    rootName = project.circuits[0].name;
  }
  const ordered: string[] = new DependencyCollector(project, 'project').collect(rootName);
  const included: Set<string> = new Set<string>();
  for (let i: number = 0; i < ordered.length; i++) {
    included.add(ordered[i]);
  }
  const usedLibraries: Set<string> = new Set<string>();
  for (let i: number = 0; i < project.circuits.length; i++) {
    const circuit: CircCircuit = project.circuits[i];
    if (!included.has(circuit.name)) {
      continue;
    }
    for (let c: number = 0; c < circuit.components.length; c++) {
      const lib: string = circuit.components[c].lib.trim();
      if (lib.length > 0) {
        usedLibraries.add(lib);
      }
    }
  }

  const out: CircProject = new CircProject();
  out.source = project.source;
  out.version = project.version;
  out.mainName = rootName;
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(project.extraAttributes);
  out.extraAttributes = extra !== undefined ? extra : [];
  const preserved: CircPreservedElement[] | undefined = clonePreserved(project.preservedElements);
  out.preservedElements = preserved !== undefined ? preserved : [];
  const mainExtra: CircExtraAttribute[] | undefined = cloneExtraAttributes(project.mainExtraAttributes);
  out.mainExtraAttributes = mainExtra !== undefined ? mainExtra : [];
  const mainPreserved: CircPreservedElement[] | undefined = clonePreserved(project.mainPreservedElements);
  out.mainPreservedElements = mainPreserved !== undefined ? mainPreserved : [];
  for (let i: number = 0; i < project.libraries.length; i++) {
    const library: CircLibrary = project.libraries[i];
    if (usedLibraries.has(library.name)) {
      out.libraries.push(cloneLibrary(library));
    }
  }
  for (let i: number = 0; i < project.circuits.length; i++) {
    const circuit: CircCircuit = project.circuits[i];
    if (included.has(circuit.name)) {
      out.circuits.push(cloneCircCircuit(circuit));
    }
  }
  return out;
}

/** Convenience alias matching the upstream ExportSubcircuit action name. */
export function exportSubcircuit(project: CircProject,
  circuitName: string = ''): CircProject {
  return exportSubcircuitProject(project, circuitName);
}
