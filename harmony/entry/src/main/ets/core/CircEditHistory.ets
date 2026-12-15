/**
 * Deep-copy helpers and bounded undo/redo history for editable .circ
 * circuits. CircProject/CircCircuit are plain mutable objects, so every
 * snapshot stored on either stack is a full clone; values handed back to the
 * caller are cloned again so later edits can never alias a stack entry.
 */

import type {
  CircCircuit,
  CircComponent,
  CircExtraAttribute,
  CircPoint,
  CircPreservedElement,
  CircWire
} from './CircProject';

export function cloneCircPoint(point: CircPoint): CircPoint {
  return { x: point.x, y: point.y };
}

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

function cloneAttributes(source: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const keys: string[] = Object.keys(source);
  for (let i: number = 0; i < keys.length; i++) {
    out[keys[i]] = source[keys[i]];
  }
  return out;
}

export function cloneCircComponent(component: CircComponent): CircComponent {
  const out: CircComponent = {
    lib: component.lib,
    name: component.name,
    loc: cloneCircPoint(component.loc),
    attributes: cloneAttributes(component.attributes)
  };
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(component.extraAttributes);
  if (extra !== undefined) {
    out.extraAttributes = extra;
  }
  const preserved: CircPreservedElement[] | undefined = clonePreserved(component.preservedElements);
  if (preserved !== undefined) {
    out.preservedElements = preserved;
  }
  return out;
}

export function cloneCircWire(wire: CircWire): CircWire {
  const out: CircWire = {
    from: cloneCircPoint(wire.from),
    to: cloneCircPoint(wire.to)
  };
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(wire.extraAttributes);
  if (extra !== undefined) {
    out.extraAttributes = extra;
  }
  const preserved: CircPreservedElement[] | undefined = clonePreserved(wire.preservedElements);
  if (preserved !== undefined) {
    out.preservedElements = preserved;
  }
  return out;
}

export function cloneCircCircuit(circuit: CircCircuit): CircCircuit {
  const components: CircComponent[] = new Array<CircComponent>(circuit.components.length);
  for (let i: number = 0; i < circuit.components.length; i++) {
    components[i] = cloneCircComponent(circuit.components[i]);
  }
  const wires: CircWire[] = new Array<CircWire>(circuit.wires.length);
  for (let i: number = 0; i < circuit.wires.length; i++) {
    wires[i] = cloneCircWire(circuit.wires[i]);
  }
  const out: CircCircuit = {
    name: circuit.name,
    attributes: cloneAttributes(circuit.attributes),
    components: components,
    wires: wires
  };
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(circuit.extraAttributes);
  if (extra !== undefined) {
    out.extraAttributes = extra;
  }
  const preserved: CircPreservedElement[] | undefined = clonePreserved(circuit.preservedElements);
  if (preserved !== undefined) {
    out.preservedElements = preserved;
  }
  return out;
}

/** Undo/redo stack of full circuit snapshots, bounded by a positive limit. */
export class CircEditHistory {
  private readonly limit: number;
  private readonly undoStack: CircCircuit[] = [];
  private readonly redoStack: CircCircuit[] = [];

  constructor(limit: number = 100) {
    if (!Number.isSafeInteger(limit) || limit <= 0) {
      throw new Error('CircEditHistory limit must be a positive integer');
    }
    this.limit = limit;
  }

  /** Records the state before a new edit and discards any redo branch. */
  record(before: CircCircuit): void {
    this.undoStack.push(cloneCircCircuit(before));
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    this.redoStack.length = 0;
  }

  /** Exchanges current with the latest undo snapshot; null when empty. */
  undo(current: CircCircuit): CircCircuit | null {
    if (this.undoStack.length === 0) {
      return null;
    }
    const previous: CircCircuit | undefined = this.undoStack.pop();
    if (previous === undefined) {
      return null;
    }
    this.redoStack.push(cloneCircCircuit(current));
    if (this.redoStack.length > this.limit) {
      this.redoStack.shift();
    }
    return cloneCircCircuit(previous);
  }

  /** Exchanges current with the latest redo snapshot; null when empty. */
  redo(current: CircCircuit): CircCircuit | null {
    if (this.redoStack.length === 0) {
      return null;
    }
    const next: CircCircuit | undefined = this.redoStack.pop();
    if (next === undefined) {
      return null;
    }
    this.undoStack.push(cloneCircCircuit(current));
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    return cloneCircCircuit(next);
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

  clear(): void {
    this.undoStack.length = 0;
    this.redoStack.length = 0;
  }

  clearRedo(): void {
    this.redoStack.length = 0;
  }
}
