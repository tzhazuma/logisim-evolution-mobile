import type { Component, Connection } from './CircuitEngine';

export interface CircuitSnapshot {
  name: string;
  components: Component[];
  connections: Connection[];
  idSeq: number;
}

export function cloneSnapshot(snapshot: CircuitSnapshot): CircuitSnapshot {
  const components: Component[] = [];
  for (let i = 0; i < snapshot.components.length; i++) {
    const comp: Component = snapshot.components[i];
    components.push({
      id: comp.id,
      type: comp.type,
      label: comp.label,
      x: comp.x,
      y: comp.y,
      value: comp.value
    });
  }
  const connections: Connection[] = [];
  for (let i = 0; i < snapshot.connections.length; i++) {
    const conn: Connection = snapshot.connections[i];
    connections.push({ from: conn.from, to: conn.to, input: conn.input });
  }
  return {
    name: snapshot.name,
    components: components,
    connections: connections,
    idSeq: snapshot.idSeq
  };
}

export function snapshotEquals(a: CircuitSnapshot, b: CircuitSnapshot): boolean {
  if (a.name !== b.name || a.idSeq !== b.idSeq) {
    return false;
  }
  if (a.components.length !== b.components.length || a.connections.length !== b.connections.length) {
    return false;
  }
  for (let i = 0; i < a.components.length; i++) {
    const ca: Component = a.components[i];
    const cb: Component = b.components[i];
    if (ca.id !== cb.id || ca.type !== cb.type || ca.label !== cb.label ||
      ca.x !== cb.x || ca.y !== cb.y || ca.value !== cb.value) {
      return false;
    }
  }
  for (let i = 0; i < a.connections.length; i++) {
    const wa: Connection = a.connections[i];
    const wb: Connection = b.connections[i];
    if (wa.from !== wb.from || wa.to !== wb.to || wa.input !== wb.input) {
      return false;
    }
  }
  return true;
}

/**
 * Snapshot undo/redo history for the live CircuitEngine model. `record` takes
 * the state before a change; undo/redo exchange the current snapshot with the
 * opposite stack. Both stacks are bounded by `limit`.
 */
export class CircuitEditHistory {
  private readonly limit: number;
  private readonly undoStack: CircuitSnapshot[] = [];
  private readonly redoStack: CircuitSnapshot[] = [];

  constructor(limit: number = 100) {
    if (!Number.isInteger(limit) || limit <= 0) {
      throw new Error('CircuitEditHistory limit must be a positive integer');
    }
    this.limit = limit;
  }

  record(before: CircuitSnapshot): void {
    this.undoStack.push(cloneSnapshot(before));
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    this.redoStack.length = 0;
  }

  undo(current: CircuitSnapshot): CircuitSnapshot | null {
    if (this.undoStack.length === 0) {
      return null;
    }
    const previous: CircuitSnapshot | undefined = this.undoStack.pop();
    if (previous === undefined) {
      return null;
    }
    this.redoStack.push(cloneSnapshot(current));
    if (this.redoStack.length > this.limit) {
      this.redoStack.shift();
    }
    return cloneSnapshot(previous);
  }

  redo(current: CircuitSnapshot): CircuitSnapshot | null {
    if (this.redoStack.length === 0) {
      return null;
    }
    const next: CircuitSnapshot | undefined = this.redoStack.pop();
    if (next === undefined) {
      return null;
    }
    this.undoStack.push(cloneSnapshot(current));
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    return cloneSnapshot(next);
  }

  canUndo(): boolean {
    return this.undoStack.length > 0;
  }

  canRedo(): boolean {
    return this.redoStack.length > 0;
  }

  size(): number {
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
