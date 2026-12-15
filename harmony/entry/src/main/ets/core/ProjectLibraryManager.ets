import type { CircComponent, CircLibrary, CircProject } from './CircProject';

export interface LibraryInfo {
  name: string;
  desc: string;
  references: number;
  unused: boolean;
}

export const CANONICAL_LIBRARIES: string[] = [
  'Wiring', 'Gates', 'Plexers', 'Arithmetic', 'FPArithmetic', 'Memory', 'I/O',
  'Input/Output-Extra', 'TTL', 'BFH-Praktika', 'Soc', 'HDL-IP', 'TCL'
];

/** Maps library descs/short names to the canonical library name, or '' when unknown. */
export function canonicalLibrary(raw: string): string {
  let name: string = raw.trim();
  if (name.startsWith('#')) {
    name = name.substring(1);
  }
  name = name.trim().toLowerCase();
  switch (name) {
    case 'wiring':
      return 'Wiring';
    case 'gates':
      return 'Gates';
    case 'plexers':
      return 'Plexers';
    case 'arithmetic':
      return 'Arithmetic';
    case 'fparithmetic':
    case 'floatingpoint':
      return 'FPArithmetic';
    case 'memory':
      return 'Memory';
    case 'i/o':
      return 'I/O';
    case 'input/output-extra':
      return 'Input/Output-Extra';
    case 'ttl':
      return 'TTL';
    case 'bfh-praktika':
    case 'bfhpraktika':
    case 'bfh':
      return 'BFH-Praktika';
    case 'soc':
    case 'systemonachip':
    case 'system-on-a-chip':
      return 'Soc';
    case 'hdl-ip':
    case 'hdlip':
    case 'hdl':
      return 'HDL-IP';
    case 'tcl':
      return 'TCL';
    default:
      return '';
  }
}

export function referenceCount(project: CircProject, libraryName: string): number {
  let count: number = 0;
  for (let c: number = 0; c < project.circuits.length; c++) {
    const components: CircComponent[] = project.circuits[c].components;
    for (let i: number = 0; i < components.length; i++) {
      if (components[i].lib.length > 0 && components[i].lib === libraryName) {
        count++;
      }
    }
  }
  return count;
}

export function listProjectLibraries(project: CircProject): LibraryInfo[] {
  const result: LibraryInfo[] = [];
  for (let i: number = 0; i < project.libraries.length; i++) {
    const library: CircLibrary = project.libraries[i];
    const refs: number = referenceCount(project, library.name);
    result.push({
      name: library.name,
      desc: library.desc,
      references: refs,
      unused: refs === 0
    });
  }
  return result;
}

export function nextLibraryId(project: CircProject): string {
  let max: number = -1;
  const used: string[] = [];
  for (let i: number = 0; i < project.libraries.length; i++) {
    const name: string = project.libraries[i].name;
    used.push(name);
    if (/^\d+$/.test(name.trim())) {
      const value: number = Number(name.trim());
      if (Number.isSafeInteger(value) && value > max) {
        max = value;
      }
    }
  }
  let candidate: number = max + 1;
  while (used.indexOf(String(candidate)) >= 0) {
    candidate++;
  }
  return String(candidate);
}

/** Adds one canonical library with a generated unused numeric id; returns that id. */
export function addProjectLibrary(project: CircProject, canonical: string): string {
  let normalized: string = '';
  for (let i: number = 0; i < CANONICAL_LIBRARIES.length; i++) {
    if (CANONICAL_LIBRARIES[i].toLowerCase() === canonical.trim().toLowerCase()) {
      normalized = CANONICAL_LIBRARIES[i];
      break;
    }
  }
  if (normalized.length === 0) {
    normalized = canonicalLibrary(canonical);
  }
  if (normalized.length === 0) {
    throw new Error('未知库：' + canonical);
  }
  for (let i: number = 0; i < project.libraries.length; i++) {
    const library: CircLibrary = project.libraries[i];
    if (canonicalLibrary(library.desc) === normalized ||
      canonicalLibrary(library.name) === normalized) {
      throw new Error('库已存在：#' + normalized + '（id=' + library.name + '）');
    }
  }
  const id: string = nextLibraryId(project);
  const added: CircLibrary = { name: id, desc: '#' + normalized };
  project.libraries.push(added);
  return id;
}

/** Removes a library only when no component references its id. */
export function removeProjectLibrary(project: CircProject, libraryName: string): void {
  let index: number = -1;
  for (let i: number = 0; i < project.libraries.length; i++) {
    if (project.libraries[i].name === libraryName) {
      index = i;
      break;
    }
  }
  if (index < 0) {
    throw new Error('未找到库：' + libraryName);
  }
  const refs: number = referenceCount(project, libraryName);
  if (refs > 0) {
    throw new Error('库 ' + libraryName + ' 仍被 ' + refs + ' 个组件引用，不能删除');
  }
  project.libraries.splice(index, 1);
}

export function setProjectMainCircuit(project: CircProject, circuitName: string): void {
  if (project.circuit(circuitName) === null) {
    throw new Error('电路不存在：' + circuitName);
  }
  project.mainName = circuitName;
}
