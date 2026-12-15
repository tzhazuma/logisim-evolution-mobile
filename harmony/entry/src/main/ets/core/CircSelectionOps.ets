/**
 * Multi-selection editing operations for the .circ editor core.
 *
 * All transforms are immutable: they clone the addressed circuit and return a
 * new CircCircuit (or a result carrying it), leaving the input and any
 * CircProjectEditor history untouched. Component geometry in the .circ model is
 * the component centre (loc), so the selection bounding box is the box of those
 * centres and alignment snaps the centre coordinate. Coordinates are snapped
 * deterministically to a grid (default 10, the Logisim grid); pass a different
 * grid such as 100 for a coarser grid, or 0 to disable snapping.
 *
 * Every index list is normalized first: duplicates are removed, indices are
 * sorted ascending, and out-of-range indices throw. UI summaries use the lenient
 * sanitizeSelection instead.
 */

import type { CircCircuit, CircComponent, CircPoint } from './CircProject';
import { cloneCircCircuit } from './CircEditHistory';

/** Default Logisim canvas grid. */
export const CIRC_SELECTION_DEFAULT_GRID: number = 10;

const MAX_ATTRIBUTE_DIMENSION: number = 64;
const EDIT_FACINGS: string[] = ['east', 'south', 'west', 'north'];

/** Alignment mode for alignSelection. */
export enum CircAlignMode {
  LEFT = 'left',
  RIGHT = 'right',
  TOP = 'top',
  BOTTOM = 'bottom',
  CENTER_H = 'center_h',
  CENTER_V = 'center_v'
}

/** Distribution axis for distributeSelection. */
export enum CircDistributeAxis {
  HORIZONTAL = 'horizontal',
  VERTICAL = 'vertical'
}

/** Bounding box of the selected component centres. */
export class CircSelectionBounds {
  readonly minX: number;
  readonly minY: number;
  readonly maxX: number;
  readonly maxY: number;

  constructor(minX: number, minY: number, maxX: number, maxY: number) {
    this.minX = minX;
    this.minY = minY;
    this.maxX = maxX;
    this.maxY = maxY;
  }

  width(): number {
    return this.maxX - this.minX;
  }

  height(): number {
    return this.maxY - this.minY;
  }

  /** Deterministic centre (rounds toward negative infinity for odd spans). */
  centerX(): number {
    return Math.floor((this.minX + this.maxX) / 2);
  }

  centerY(): number {
    return Math.floor((this.minY + this.maxY) / 2);
  }
}

/** Selection overview for the UI: count, bounds (null when empty) and kind counts. */
export interface CircSelectionSummary {
  count: number;
  bounds: CircSelectionBounds | null;
  kinds: Record<string, number>;
}

/** One attribute value change on one selected component. */
export interface CircAttributeChange {
  componentIndex: number;
  attribute: string;
  oldValue: string | null;
  newValue: string | null;
}

/** Report returned by batch attribute edits. */
export interface CircChangeReport {
  totalSelected: number;
  changedComponents: number;
  unchangedComponents: number;
  skippedComponents: number;
  changes: CircAttributeChange[];
}

/** Optional batch attribute edits; undefined/blank fields are ignored. */
export interface CircBatchEditOptions {
  facing?: string;
  labelPrefix?: string;
  width?: string;
  inputs?: string;
}

/** Result of a geometric transform (align/distribute/move). */
export interface CircTransformResult {
  circuit: CircCircuit;
  movedComponents: number;
}

/** Result of a batch attribute edit. */
export interface CircEditResult {
  circuit: CircCircuit;
  report: CircChangeReport;
}

function requireCircuit(circuit: CircCircuit): void {
  if (circuit === null || circuit === undefined) {
    throw new Error('circuit must not be null');
  }
}

function validateGrid(grid: number): void {
  if (!Number.isSafeInteger(grid) || grid < 0) {
    throw new Error('grid must be a non-negative integer, found ' + grid);
  }
}

/** Rounds value to the nearest multiple of grid; grid 0 returns value. */
function snap(value: number, grid: number): number {
  if (grid === 0) {
    return value;
  }
  return Math.floor((value + Math.floor(grid / 2)) / grid) * grid;
}

/** Deterministic round-half-up division for a possibly negative numerator. */
function roundDiv(numerator: number, denominator: number): number {
  return Math.floor((2 * numerator + denominator) / (2 * denominator));
}

function validateFacing(raw: string): string {
  const value: string = raw.trim().toLowerCase();
  if (EDIT_FACINGS.indexOf(value) < 0) {
    throw new Error('facing must be east, south, west or north, found "' + raw + '"');
  }
  return value;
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

function effectiveFacing(component: CircComponent): string {
  const raw: string | undefined = component.attributes['facing'];
  if (raw !== undefined && raw.trim().length > 0) {
    return raw.trim().toLowerCase();
  }
  if (component.name === 'Power') {
    return 'north';
  }
  if (component.name === 'Ground' || component.name === 'Pull Resistor') {
    return 'south';
  }
  if (component.name === 'Tunnel') {
    return 'west';
  }
  return 'east';
}

function nextFacing(facing: string): string {
  const index: number = EDIT_FACINGS.indexOf(facing);
  return EDIT_FACINGS[(index + 1) % EDIT_FACINGS.length];
}

// ---------------------------------------------------------------------------------------------
// Selection normalization and inspection.

/**
 * Deduplicates and sorts indices, throwing when any index is out of range.
 * A null array throws ("selection indices must not be null").
 */
export function normalizeSelection(componentCount: number, indices: number[] | null): number[] {
  if (!Number.isSafeInteger(componentCount) || componentCount < 0) {
    throw new Error('component count must not be negative: ' + componentCount);
  }
  if (indices === null || indices === undefined) {
    throw new Error('selection indices must not be null');
  }
  const seen: boolean[] = new Array<boolean>(componentCount);
  for (let i: number = 0; i < componentCount; i++) {
    seen[i] = false;
  }
  for (let i: number = 0; i < indices.length; i++) {
    const index: number = indices[i];
    if (!Number.isSafeInteger(index) || index < 0 || index >= componentCount) {
      throw new Error('component index out of range: ' + index +
        ' (component count ' + componentCount + ')');
    }
    seen[index] = true;
  }
  const result: number[] = [];
  for (let i: number = 0; i < componentCount; i++) {
    if (seen[i]) {
      result.push(i);
    }
  }
  return result;
}

/**
 * Lenient normalization for UI paths: null yields an empty array, out-of-range
 * and duplicate indices are dropped, and the result is sorted ascending.
 */
export function sanitizeSelection(componentCount: number, indices: number[] | null): number[] {
  if (indices === null || indices === undefined || componentCount <= 0) {
    return [];
  }
  const seen: boolean[] = new Array<boolean>(componentCount);
  for (let i: number = 0; i < componentCount; i++) {
    seen[i] = false;
  }
  for (let i: number = 0; i < indices.length; i++) {
    const index: number = indices[i];
    if (Number.isSafeInteger(index) && index >= 0 && index < componentCount) {
      seen[index] = true;
    }
  }
  const result: number[] = [];
  for (let i: number = 0; i < componentCount; i++) {
    if (seen[i]) {
      result.push(i);
    }
  }
  return result;
}

/** Bounding box of the selected components, or null when nothing is selected. */
export function selectionBounds(circuit: CircCircuit,
  indices: number[] | null): CircSelectionBounds | null {
  requireCircuit(circuit);
  const normalized: number[] = sanitizeSelection(circuit.components.length, indices);
  if (normalized.length === 0) {
    return null;
  }
  let minX: number = Number.MAX_SAFE_INTEGER;
  let minY: number = Number.MAX_SAFE_INTEGER;
  let maxX: number = Number.MIN_SAFE_INTEGER;
  let maxY: number = Number.MIN_SAFE_INTEGER;
  for (let i: number = 0; i < normalized.length; i++) {
    const loc: CircPoint = circuit.components[normalized[i]].loc;
    minX = Math.min(minX, loc.x);
    minY = Math.min(minY, loc.y);
    maxX = Math.max(maxX, loc.x);
    maxY = Math.max(maxY, loc.y);
  }
  return new CircSelectionBounds(minX, minY, maxX, maxY);
}

/**
 * UI summary: selected count, bounds (null when empty) and component-kind counts
 * keyed by component name in sorted order. Out-of-range indices are ignored.
 */
export function selectionSummary(circuit: CircCircuit,
  indices: number[] | null): CircSelectionSummary {
  requireCircuit(circuit);
  const normalized: number[] = sanitizeSelection(circuit.components.length, indices);
  const counts: Record<string, number> = {};
  for (let i: number = 0; i < normalized.length; i++) {
    const name: string = circuit.components[normalized[i]].name;
    const existing: number | undefined = counts[name];
    counts[name] = existing === undefined ? 1 : existing + 1;
  }
  const kinds: Record<string, number> = {};
  const names: string[] = Object.keys(counts).sort();
  for (let i: number = 0; i < names.length; i++) {
    kinds[names[i]] = counts[names[i]];
  }
  return {
    count: normalized.length,
    bounds: selectionBounds(circuit, normalized),
    kinds: kinds
  };
}

// ---------------------------------------------------------------------------------------------
// Alignment and distribution.

/**
 * Aligns selected component centres to the selection bounds edge/centre.
 * The target is snapped to grid (default 10, 0 disables) and applied to every
 * selected component; the perpendicular coordinate is preserved.
 */
export function alignSelection(circuit: CircCircuit, indices: number[],
  mode: CircAlignMode, grid: number = CIRC_SELECTION_DEFAULT_GRID): CircTransformResult {
  requireCircuit(circuit);
  if (mode === null || mode === undefined) {
    throw new Error('align mode must not be null');
  }
  validateGrid(grid);
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  if (normalized.length === 0) {
    return { circuit: circuit, movedComponents: 0 };
  }
  const bounds: CircSelectionBounds = selectionBounds(circuit, normalized) as CircSelectionBounds;
  const updated: CircCircuit = cloneCircCircuit(circuit);
  let moved: number = 0;
  for (let i: number = 0; i < normalized.length; i++) {
    const component: CircComponent = updated.components[normalized[i]];
    if (mode === CircAlignMode.LEFT) {
      const targetX: number = snap(bounds.minX, grid);
      if (component.loc.x !== targetX) {
        component.loc = { x: targetX, y: component.loc.y };
        moved++;
      }
    } else if (mode === CircAlignMode.RIGHT) {
      const targetX: number = snap(bounds.maxX, grid);
      if (component.loc.x !== targetX) {
        component.loc = { x: targetX, y: component.loc.y };
        moved++;
      }
    } else if (mode === CircAlignMode.TOP) {
      const targetY: number = snap(bounds.minY, grid);
      if (component.loc.y !== targetY) {
        component.loc = { x: component.loc.x, y: targetY };
        moved++;
      }
    } else if (mode === CircAlignMode.BOTTOM) {
      const targetY: number = snap(bounds.maxY, grid);
      if (component.loc.y !== targetY) {
        component.loc = { x: component.loc.x, y: targetY };
        moved++;
      }
    } else if (mode === CircAlignMode.CENTER_H) {
      const targetX: number = snap(bounds.centerX(), grid);
      if (component.loc.x !== targetX) {
        component.loc = { x: targetX, y: component.loc.y };
        moved++;
      }
    } else if (mode === CircAlignMode.CENTER_V) {
      const targetY: number = snap(bounds.centerY(), grid);
      if (component.loc.y !== targetY) {
        component.loc = { x: component.loc.x, y: targetY };
        moved++;
      }
    } else {
      throw new Error('unsupported align mode: ' + mode);
    }
  }
  if (moved === 0) {
    return { circuit: circuit, movedComponents: 0 };
  }
  return { circuit: updated, movedComponents: moved };
}

/**
 * Distributes selected components so the sorted positions along axis have equal
 * spacing between the first and last positions, which stay anchored. With fewer
 * than three components the circuit is returned unchanged. Intermediate
 * coordinates are rounded deterministically and snapped to grid (0 disables);
 * the perpendicular coordinate is preserved.
 */
export function distributeSelection(circuit: CircCircuit, indices: number[],
  axis: CircDistributeAxis, grid: number = CIRC_SELECTION_DEFAULT_GRID): CircTransformResult {
  requireCircuit(circuit);
  if (axis === null || axis === undefined) {
    throw new Error('distribute axis must not be null');
  }
  validateGrid(grid);
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  if (normalized.length < 3) {
    return { circuit: circuit, movedComponents: 0 };
  }
  const horizontal: boolean = axis === CircDistributeAxis.HORIZONTAL;
  const order: number[] = normalized.slice();
  order.sort((left: number, right: number): number => {
    const a: CircComponent = circuit.components[left];
    const b: CircComponent = circuit.components[right];
    const primary: number = horizontal ? a.loc.x - b.loc.x : a.loc.y - b.loc.y;
    if (primary !== 0) {
      return primary;
    }
    return left - right;
  });
  const first: CircComponent = circuit.components[order[0]];
  const last: CircComponent = circuit.components[order[order.length - 1]];
  const start: number = horizontal ? first.loc.x : first.loc.y;
  const end: number = horizontal ? last.loc.x : last.loc.y;
  const span: number = end - start;
  const steps: number = order.length - 1;
  const updated: CircCircuit = cloneCircCircuit(circuit);
  let moved: number = 0;
  for (let position: number = 1; position < order.length - 1; position++) {
    const index: number = order[position];
    const component: CircComponent = updated.components[index];
    const raw: number = start + roundDiv(position * span, steps);
    const target: number = snap(raw, grid);
    if (horizontal) {
      if (component.loc.x !== target) {
        component.loc = { x: target, y: component.loc.y };
        moved++;
      }
    } else {
      if (component.loc.y !== target) {
        component.loc = { x: component.loc.x, y: target };
        moved++;
      }
    }
  }
  if (moved === 0) {
    return { circuit: circuit, movedComponents: 0 };
  }
  return { circuit: updated, movedComponents: moved };
}

// ---------------------------------------------------------------------------------------------
// Batch operations.

/**
 * Applies facing/label-prefix/width/inputs edits to every selected component and
 * returns the change report. Facing and label prefix apply to all selected
 * components; width and inputs are only applied to components that already
 * declare that attribute ("where valid").
 */
export function batchEditSelection(circuit: CircCircuit, indices: number[],
  options: CircBatchEditOptions): CircEditResult {
  requireCircuit(circuit);
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  const opts: CircBatchEditOptions = options === null || options === undefined ? {} : options;

  let facing: string | null = null;
  if (opts.facing !== undefined && opts.facing !== null) {
    facing = validateFacing(opts.facing);
  }
  let width: string | null = null;
  if (opts.width !== undefined && opts.width !== null && opts.width.trim().length > 0) {
    width = validateDimension(opts.width, 'width');
  }
  let inputs: string | null = null;
  if (opts.inputs !== undefined && opts.inputs !== null && opts.inputs.trim().length > 0) {
    inputs = validateDimension(opts.inputs, 'inputs');
  }
  const labelPrefix: string | null =
    opts.labelPrefix !== undefined && opts.labelPrefix !== null ? opts.labelPrefix : null;

  const updated: CircCircuit = cloneCircCircuit(circuit);
  const changes: CircAttributeChange[] = [];
  let changedComponents: number = 0;
  let unchangedComponents: number = 0;
  let skippedComponents: number = 0;

  for (let i: number = 0; i < normalized.length; i++) {
    const index: number = normalized[i];
    const component: CircComponent = updated.components[index];
    let changed: boolean = false;
    let skipped: boolean = false;

    if (facing !== null) {
      const oldFacing: string | undefined = component.attributes['facing'];
      if (oldFacing !== facing) {
        component.attributes['facing'] = facing;
        changes.push({
          componentIndex: index,
          attribute: 'facing',
          oldValue: oldFacing === undefined ? null : oldFacing,
          newValue: facing
        });
        changed = true;
      }
    }
    if (labelPrefix !== null) {
      const oldLabel: string | undefined = component.attributes['label'];
      const nextLabel: string = labelPrefix + (oldLabel === undefined ? '' : oldLabel);
      if (!(oldLabel === undefined && nextLabel.length === 0) && nextLabel !== oldLabel) {
        component.attributes['label'] = nextLabel;
        changes.push({
          componentIndex: index,
          attribute: 'label',
          oldValue: oldLabel === undefined ? null : oldLabel,
          newValue: nextLabel
        });
        changed = true;
      }
    }
    if (width !== null) {
      if (Object.keys(component.attributes).indexOf('width') >= 0) {
        const oldWidth: string | undefined = component.attributes['width'];
        if (oldWidth !== width) {
          component.attributes['width'] = width;
          changes.push({
            componentIndex: index,
            attribute: 'width',
            oldValue: oldWidth === undefined ? null : oldWidth,
            newValue: width
          });
          changed = true;
        }
      } else {
        skipped = true;
      }
    }
    if (inputs !== null) {
      if (Object.keys(component.attributes).indexOf('inputs') >= 0) {
        const oldInputs: string | undefined = component.attributes['inputs'];
        if (oldInputs !== inputs) {
          component.attributes['inputs'] = inputs;
          changes.push({
            componentIndex: index,
            attribute: 'inputs',
            oldValue: oldInputs === undefined ? null : oldInputs,
            newValue: inputs
          });
          changed = true;
        }
      } else {
        skipped = true;
      }
    }

    if (changed) {
      changedComponents++;
    } else if (skipped) {
      skippedComponents++;
    } else {
      unchangedComponents++;
    }
  }

  const report: CircChangeReport = {
    totalSelected: normalized.length,
    changedComponents: changedComponents,
    unchangedComponents: unchangedComponents,
    skippedComponents: skippedComponents,
    changes: changes
  };
  if (changedComponents === 0) {
    return { circuit: circuit, report: report };
  }
  return { circuit: updated, report: report };
}

/**
 * Deletes all selected components (highest index first). Wires and all other
 * circuit/project data are preserved.
 */
export function deleteSelection(circuit: CircCircuit, indices: number[]): CircCircuit {
  requireCircuit(circuit);
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  if (normalized.length === 0) {
    return circuit;
  }
  const updated: CircCircuit = cloneCircCircuit(circuit);
  for (let i: number = normalized.length - 1; i >= 0; i--) {
    updated.components.splice(normalized[i], 1);
  }
  return updated;
}

/** Rotates every selected component clockwise (east -> south -> west -> north -> east). */
export function rotateSelection(circuit: CircCircuit, indices: number[]): CircCircuit {
  requireCircuit(circuit);
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  if (normalized.length === 0) {
    return circuit;
  }
  const updated: CircCircuit = cloneCircCircuit(circuit);
  for (let i: number = 0; i < normalized.length; i++) {
    const component: CircComponent = updated.components[normalized[i]];
    component.attributes['facing'] = nextFacing(effectiveFacing(component));
  }
  return updated;
}

/** Translates every selected component by (dx, dy), preserving the relative layout. */
export function moveSelection(circuit: CircCircuit, indices: number[],
  dx: number, dy: number): CircTransformResult {
  requireCircuit(circuit);
  if (!Number.isSafeInteger(dx) || !Number.isSafeInteger(dy)) {
    throw new Error('move delta must be integers');
  }
  const normalized: number[] = normalizeSelection(circuit.components.length, indices);
  if (normalized.length === 0 || (dx === 0 && dy === 0)) {
    return { circuit: circuit, movedComponents: 0 };
  }
  const updated: CircCircuit = cloneCircCircuit(circuit);
  let moved: number = 0;
  for (let i: number = 0; i < normalized.length; i++) {
    const component: CircComponent = updated.components[normalized[i]];
    const nx: number = component.loc.x + dx;
    const ny: number = component.loc.y + dy;
    if (!Number.isSafeInteger(nx) || !Number.isSafeInteger(ny)) {
      throw new Error('move overflows canvas coordinates');
    }
    if (component.loc.x !== nx || component.loc.y !== ny) {
      component.loc = { x: nx, y: ny };
      moved++;
    }
  }
  if (moved === 0) {
    return { circuit: circuit, movedComponents: 0 };
  }
  return { circuit: updated, movedComponents: moved };
}
