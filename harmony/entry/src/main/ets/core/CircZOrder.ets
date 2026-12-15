/**
 * Component Z-order edits for the Harmony editor. Components later in
 * circuit.components draw on top, and the XML writer emits them in the same
 * order, so moving selected components to the end/start changes both.
 */

import type { CircCircuit, CircComponent } from './CircProject';

export interface CircZOrderResult {
  circuit: CircCircuit;
  selectedIndices: number[];
  changed: boolean;
}

function sanitize(circuit: CircCircuit, indices: number[]): number[] {
  const count: number = circuit.components.length;
  const selected: number[] = [];
  for (let i: number = 0; i < indices.length; i++) {
    const index: number = indices[i];
    if (index >= 0 && index < count && selected.indexOf(index) < 0) {
      selected.push(index);
    }
  }
  selected.sort((a: number, b: number): number => a - b);
  return selected;
}

function reorder(circuit: CircCircuit, indices: number[], front: boolean): CircZOrderResult {
  const selected: number[] = sanitize(circuit, indices);
  if (selected.length === 0) {
    return { circuit: circuit, selectedIndices: [], changed: false };
  }
  const count: number = circuit.components.length;
  const unselected: number[] = [];
  for (let i: number = 0; i < count; i++) {
    if (selected.indexOf(i) < 0) {
      unselected.push(i);
    }
  }
  const order: number[] = [];
  if (front) {
    for (let i: number = 0; i < unselected.length; i++) {
      order.push(unselected[i]);
    }
    for (let i: number = 0; i < selected.length; i++) {
      order.push(selected[i]);
    }
  } else {
    for (let i: number = 0; i < selected.length; i++) {
      order.push(selected[i]);
    }
    for (let i: number = 0; i < unselected.length; i++) {
      order.push(unselected[i]);
    }
  }
  let identity: boolean = true;
  for (let i: number = 0; i < count; i++) {
    if (order[i] !== i) {
      identity = false;
      break;
    }
  }
  if (identity) {
    return { circuit: circuit, selectedIndices: selected, changed: false };
  }
  const oldToNew: number[] = [];
  for (let i: number = 0; i < count; i++) {
    oldToNew.push(0);
  }
  const components: CircComponent[] = [];
  for (let newIndex: number = 0; newIndex < count; newIndex++) {
    const oldIndex: number = order[newIndex];
    oldToNew[oldIndex] = newIndex;
    components.push(circuit.components[oldIndex]);
  }
  const selectedNew: number[] = [];
  for (let i: number = 0; i < selected.length; i++) {
    selectedNew.push(oldToNew[selected[i]]);
  }
  const updated: CircCircuit = {
    name: circuit.name,
    attributes: circuit.attributes,
    components: components,
    wires: circuit.wires
  };
  if (circuit.extraAttributes !== undefined) {
    updated.extraAttributes = circuit.extraAttributes;
  }
  if (circuit.preservedElements !== undefined) {
    updated.preservedElements = circuit.preservedElements;
  }
  return { circuit: updated, selectedIndices: selectedNew, changed: true };
}

export function bringToFront(circuit: CircCircuit, indices: number[]): CircZOrderResult {
  return reorder(circuit, indices, true);
}

export function sendToBack(circuit: CircCircuit, indices: number[]): CircZOrderResult {
  return reorder(circuit, indices, false);
}
