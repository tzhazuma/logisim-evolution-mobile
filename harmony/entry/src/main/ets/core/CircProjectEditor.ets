/**
 * Structural editor for the current circuit of a CircProject.
 *
 * Only the addressed circuit is mutated; other circuits, project libraries,
 * unknown XML (extraAttributes/preservedElements), root metadata and all
 * circuit-level attributes are carried through untouched. Every operation
 * records a deep-cloned before snapshot in CircEditHistory, and undo/redo
 * replace the circuit entry in project.circuits with another clone.
 */

import { CircProject } from './CircProject';
import type {
  CircCircuit,
  CircComponent,
  CircLibrary,
  CircPoint
} from './CircProject';
import {
  CircEditHistory,
  cloneCircComponent,
  cloneCircPoint
} from './CircEditHistory';

export const EDIT_FACINGS: string[] = ['east', 'south', 'west', 'north'];
const MAX_ATTRIBUTE_DIMENSION: number = 64;

/** Optional property changes applied atomically to one component. */
export interface CircComponentChanges {
  label?: string;
  facing?: string;
  width?: string;
  inputs?: string;
}

interface PlannedAttribute {
  name: string;
  value: string;
}

function validateDimension(raw: string, label: string): string {
  const text: string = raw.trim();
  if (!/^\d+$/.test(text)) {
    throw new Error(label + ' must be an integer 1..' + MAX_ATTRIBUTE_DIMENSION +
      ', found "' + raw + '"');
  }
  const value: number = Number(text);
  if (!Number.isSafeInteger(value) || value < 1 || value > MAX_ATTRIBUTE_DIMENSION) {
    throw new Error(label + ' must be in 1..' + MAX_ATTRIBUTE_DIMENSION +
      ', found "' + raw + '"');
  }
  return String(value);
}

function validateFacing(raw: string): string {
  const value: string = raw.trim().toLowerCase();
  if (facingIndex(value) < 0) {
    throw new Error('facing must be east, south, west or north, found "' + raw + '"');
  }
  return value;
}

function facingIndex(value: string): number {
  for (let i: number = 0; i < EDIT_FACINGS.length; i++) {
    if (EDIT_FACINGS[i] === value) {
      return i;
    }
  }
  return -1;
}

function canonicalLibraryName(raw: string): string {
  let text: string = raw.trim();
  if (text.startsWith('#')) {
    text = text.substring(1);
  }
  return text.trim().toLowerCase();
}

export class CircProjectEditor {
  private readonly project: CircProject;
  private readonly circuitName: string;
  private readonly history: CircEditHistory;

  constructor(project: CircProject, circuitName: string = '', limit: number = 100) {
    if (project === null || project === undefined) {
      throw new Error('CircProjectEditor requires a project');
    }
    this.project = project;
    const target: string = circuitName.length > 0 ? circuitName : project.mainName;
    if (project.circuit(target) === null) {
      throw new Error('Circuit "' + target + '" does not exist in the project');
    }
    this.circuitName = target;
    this.history = new CircEditHistory(limit);
  }

  circuitNameValue(): string {
    return this.circuitName;
  }

  currentCircuit(): CircCircuit | null {
    return this.project.circuit(this.circuitName);
  }

  private circuitSlot(): number {
    for (let i: number = 0; i < this.project.circuits.length; i++) {
      if (this.project.circuits[i].name === this.circuitName) {
        return i;
      }
    }
    return -1;
  }

  private replaceCurrent(updated: CircCircuit): boolean {
    const slot: number = this.circuitSlot();
    if (slot < 0) {
      return false;
    }
    this.project.circuits[slot] = updated;
    return true;
  }

  canUndo(): boolean {
    return this.history.canUndo();
  }

  canRedo(): boolean {
    return this.history.canRedo();
  }

  undoCount(): number {
    return this.history.undoSize();
  }

  redoCount(): number {
    return this.history.redoSize();
  }

  clearHistory(): void {
    this.history.clear();
  }

  /**
   * Resolves a canonical catalog library (for example "Gates") to the
   * project's <lib> name, adding a <lib desc="#Library"> entry when absent.
   */
  resolveLibraryName(library: string): string {
    const canonical: string = canonicalLibraryName(library);
    if (canonical.length === 0) {
      throw new Error('Library name must not be empty');
    }
    for (let i: number = 0; i < this.project.libraries.length; i++) {
      const entry: CircLibrary = this.project.libraries[i];
      if (canonicalLibraryName(entry.desc) === canonical ||
        canonicalLibraryName(entry.name) === canonical) {
        return entry.name;
      }
    }
    let maxNumeric: number = -1;
    for (let i: number = 0; i < this.project.libraries.length; i++) {
      const name: string = this.project.libraries[i].name;
      if (/^\d+$/.test(name)) {
        const value: number = Number(name);
        if (Number.isSafeInteger(value) && value > maxNumeric) {
          maxNumeric = value;
        }
      }
    }
    const nextName: string = String(maxNumeric + 1);
    const added: CircLibrary = {
      name: nextName,
      desc: '#' + library.trim().replace(/^#/, '')
    };
    this.project.libraries.push(added);
    return nextName;
  }

  /** Appends a deep copy of the component and returns its new index. */
  addComponent(lib: string, name: string, loc: CircPoint,
    attributes: Record<string, string> = {}): number {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null) {
      throw new Error('Circuit "' + this.circuitName + '" is no longer available');
    }
    if (name.length === 0) {
      throw new Error('Component name must not be empty');
    }
    if (!Number.isFinite(loc.x) || !Number.isFinite(loc.y)) {
      throw new Error('Component location must be finite');
    }
    const attributesCopy: Record<string, string> = {};
    const keys: string[] = Object.keys(attributes);
    for (let i: number = 0; i < keys.length; i++) {
      attributesCopy[keys[i]] = attributes[keys[i]];
    }
    const component: CircComponent = {
      lib: lib,
      name: name,
      loc: cloneCircPoint(loc),
      attributes: attributesCopy
    };
    this.history.record(circuit);
    circuit.components.push(component);
    return circuit.components.length - 1;
  }

  deleteComponent(index: number): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return false;
    }
    this.history.record(circuit);
    circuit.components.splice(index, 1);
    return true;
  }

  moveComponent(index: number, x: number, y: number): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return false;
    }
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      throw new Error('Component location must be finite');
    }
    const component: CircComponent = circuit.components[index];
    if (component.loc.x === x && component.loc.y === y) {
      return false;
    }
    this.history.record(circuit);
    component.loc = { x: x, y: y };
    return true;
  }

  /** Validates and applies label/facing/width/inputs changes as one undo step. */
  updateComponent(index: number, changes: CircComponentChanges): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return false;
    }
    const component: CircComponent = circuit.components[index];
    const planned: PlannedAttribute[] = [];
    if (changes.label !== undefined && component.attributes['label'] !== changes.label) {
      planned.push({ name: 'label', value: changes.label });
    }
    if (changes.facing !== undefined) {
      const facing: string = validateFacing(changes.facing);
      if (component.attributes['facing'] !== facing) {
        planned.push({ name: 'facing', value: facing });
      }
    }
    if (changes.width !== undefined && changes.width.trim().length > 0) {
      const width: string = validateDimension(changes.width, 'width');
      if (component.attributes['width'] !== width) {
        planned.push({ name: 'width', value: width });
      }
    }
    if (changes.inputs !== undefined && changes.inputs.trim().length > 0) {
      const inputs: string = validateDimension(changes.inputs, 'inputs');
      if (component.attributes['inputs'] !== inputs) {
        planned.push({ name: 'inputs', value: inputs });
      }
    }
    if (planned.length === 0) {
      return false;
    }
    this.history.record(circuit);
    for (let i: number = 0; i < planned.length; i++) {
      component.attributes[planned[i].name] = planned[i].value;
    }
    return true;
  }

  /** Applies free-form component attributes (for example a PLA table) as one undo step. */
  updateComponentAttributes(index: number, changes: Record<string, string>): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return false;
    }
    const component: CircComponent = circuit.components[index];
    const names: string[] = Object.keys(changes);
    const planned: PlannedAttribute[] = [];
    for (let i: number = 0; i < names.length; i++) {
      const name: string = names[i];
      const value: string = changes[name];
      if (typeof value !== 'string') {
        throw new Error('Attribute "' + name + '" must be a string');
      }
      if (component.attributes[name] !== value) {
        planned.push({ name: name, value: value });
      }
    }
    if (planned.length === 0) {
      return false;
    }
    this.history.record(circuit);
    for (let i: number = 0; i < planned.length; i++) {
      component.attributes[planned[i].name] = planned[i].value;
    }
    return true;
  }

  setComponentAttribute(index: number, name: string, value: string): boolean {
    if (name === 'label') {
      return this.updateComponent(index, { label: value });
    }
    if (name === 'facing') {
      return this.updateComponent(index, { facing: value });
    }
    if (name === 'width') {
      return this.updateComponent(index, { width: value });
    }
    if (name === 'inputs') {
      return this.updateComponent(index, { inputs: value });
    }
    throw new Error('Unsupported editable attribute "' + name + '"');
  }

  setLabel(index: number, label: string): boolean {
    return this.updateComponent(index, { label: label });
  }

  setFacing(index: number, facing: string): boolean {
    return this.updateComponent(index, { facing: facing });
  }

  setWidth(index: number, width: string): boolean {
    return this.updateComponent(index, { width: width });
  }

  setInputs(index: number, inputs: string): boolean {
    return this.updateComponent(index, { inputs: inputs });
  }

  /** Rotates clockwise: east -> south -> west -> north -> east. */
  rotateComponent(index: number): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null || index < 0 || index >= circuit.components.length) {
      return false;
    }
    const component: CircComponent = circuit.components[index];
    const currentRaw: string | undefined = component.attributes['facing'];
    const current: string = currentRaw !== undefined && facingIndex(currentRaw.trim().toLowerCase()) >= 0 ?
      currentRaw.trim().toLowerCase() : 'east';
    const next: string = EDIT_FACINGS[(facingIndex(current) + 1) % EDIT_FACINGS.length];
    return this.updateComponent(index, { facing: next });
  }

  undo(): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null) {
      return false;
    }
    const previous: CircCircuit | null = this.history.undo(circuit);
    if (previous === null) {
      return false;
    }
    return this.replaceCurrent(previous);
  }

  redo(): boolean {
    const circuit: CircCircuit | null = this.currentCircuit();
    if (circuit === null) {
      return false;
    }
    const next: CircCircuit | null = this.history.redo(circuit);
    if (next === null) {
      return false;
    }
    return this.replaceCurrent(next);
  }
}
