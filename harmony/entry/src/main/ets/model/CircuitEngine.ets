/**
 * Logisim Mobile - circuit model and four-state simulation engine.
 *
 * Signal semantics follow Logisim's Value: 0, 1, unknown (floating / driven by
 * unknowns) and error (conflicting drivers). Every component has at most two
 * input ports and exactly one output port, matching shared/circuit-schema.json.
 */

import { CircuitEditHistory, cloneSnapshot, snapshotEquals } from './CircuitEditHistory';
import type { CircuitSnapshot } from './CircuitEditHistory';

export type CompType = 'input' | 'output' | 'and' | 'or' | 'xor' | 'not' | 'nand' | 'nor';

export enum Sig {
  ZERO = 0,
  ONE = 1,
  UNKNOWN = 2,
  ERROR = 3
}

export interface Component {
  id: string;
  type: CompType;
  label: string;
  x: number;
  y: number;
  value: boolean;
}

export interface Connection {
  from: string;
  to: string;
  input: number;
}

export interface Circuit {
  name: string;
  components: Component[];
  connections: Connection[];
}

interface ComponentJson {
  id: string;
  type: string;
  label?: string;
  x: number;
  y: number;
  value?: boolean;
}

interface ConnectionJson {
  from: string;
  to: string;
  input: number;
}

interface CircuitJson {
  format: string;
  version: number;
  name: string;
  components: ComponentJson[];
  connections: ConnectionJson[];
}

export const COMP_W: number = 96;
export const COMP_H: number = 64;
const HALF_W: number = COMP_W / 2;
const HALF_H: number = COMP_H / 2;

export interface Point {
  x: number;
  y: number;
}

/** Exact copy of shared/circuits/half-adder.json, loaded at first start. */
export const HALF_ADDER_JSON: string = `{
  "format": "logisim-mobile",
  "version": 1,
  "name": "Half Adder",
  "components": [
    { "id": "a", "type": "input", "label": "A", "x": 80, "y": 120, "value": false },
    { "id": "b", "type": "input", "label": "B", "x": 80, "y": 280, "value": false },
    { "id": "xor", "type": "xor", "label": "SUM", "x": 360, "y": 100 },
    { "id": "and", "type": "and", "label": "CARRY", "x": 360, "y": 280 },
    { "id": "sum", "type": "output", "label": "S", "x": 620, "y": 120 },
    { "id": "carry", "type": "output", "label": "C", "x": 620, "y": 300 }
  ],
  "connections": [
    { "from": "a", "to": "xor", "input": 0 },
    { "from": "b", "to": "xor", "input": 1 },
    { "from": "a", "to": "and", "input": 0 },
    { "from": "b", "to": "and", "input": 1 },
    { "from": "xor", "to": "sum", "input": 0 },
    { "from": "and", "to": "carry", "input": 0 }
  ]
}`;

export function emptyCircuit(): Circuit {
  return { name: '未命名', components: [], connections: [] };
}

export function isCompType(value: string): boolean {
  return value === 'input' || value === 'output' || value === 'and' || value === 'or' ||
    value === 'xor' || value === 'not' || value === 'nand' || value === 'nor';
}

export function inputCount(type: CompType): number {
  if (type === 'input') {
    return 0;
  }
  if (type === 'output' || type === 'not') {
    return 1;
  }
  return 2;
}

export function inputPortPos(comp: Component, index: number): Point {
  const count: number = inputCount(comp.type);
  if (count <= 1) {
    return { x: comp.x - HALF_W, y: comp.y };
  }
  return { x: comp.x - HALF_W, y: comp.y + (index === 0 ? -HALF_H * 0.5 : HALF_H * 0.5) };
}

export function outputPortPos(comp: Component): Point {
  return { x: comp.x + HALF_W, y: comp.y };
}

export function typeTitle(type: CompType): string {
  if (type === 'input') {
    return '输入';
  }
  if (type === 'output') {
    return '输出';
  }
  if (type === 'and') {
    return '与门';
  }
  if (type === 'or') {
    return '或门';
  }
  if (type === 'xor') {
    return '异或门';
  }
  if (type === 'not') {
    return '非门';
  }
  if (type === 'nand') {
    return '与非门';
  }
  return '或非门';
}

export function sigText(value: Sig): string {
  if (value === Sig.ZERO) {
    return '0';
  }
  if (value === Sig.ONE) {
    return '1';
  }
  if (value === Sig.UNKNOWN) {
    return 'X';
  }
  return 'E';
}

export function parseCircuitJson(text: string): Circuit | null {
  let raw: CircuitJson | null = null;
  try {
    raw = JSON.parse(text) as CircuitJson;
  } catch (err) {
    return null;
  }
  if (raw === null || raw === undefined) {
    return null;
  }
  if (raw.format !== 'logisim-mobile' || raw.version !== 1) {
    return null;
  }
  if (!Array.isArray(raw.components) || !Array.isArray(raw.connections)) {
    return null;
  }
  if (typeof raw.name !== 'string' || raw.name.length === 0) {
    return null;
  }

  const components: Component[] = [];
  const ids: Map<string, boolean> = new Map();
  for (let i = 0; i < raw.components.length; i++) {
    const item: ComponentJson = raw.components[i];
    if (item === null || item === undefined) {
      return null;
    }
    if (typeof item.id !== 'string' || typeof item.type !== 'string') {
      return null;
    }
    if (!/^[A-Za-z0-9_-]+$/.test(item.id) || !isCompType(item.type)) {
      return null;
    }
    if (typeof item.x !== 'number' || typeof item.y !== 'number') {
      return null;
    }
    if (ids.has(item.id)) {
      return null;
    }
    ids.set(item.id, true);
    const label: string = typeof item.label === 'string' ? item.label : item.id;
    const value: boolean = typeof item.value === 'boolean' ? item.value : false;
    components.push({
      id: item.id,
      type: item.type as CompType,
      label: label,
      x: item.x,
      y: item.y,
      value: value
    });
  }

  const connections: Connection[] = [];
  for (let i = 0; i < raw.connections.length; i++) {
    const item: ConnectionJson = raw.connections[i];
    if (item === null || item === undefined) {
      return null;
    }
    if (typeof item.from !== 'string' || typeof item.to !== 'string') {
      return null;
    }
    if (typeof item.input !== 'number') {
      return null;
    }
    const index: number = Math.round(item.input);
    if (index < 0 || index > 1) {
      return null;
    }
    if (!ids.has(item.from) || !ids.has(item.to) || item.from === item.to) {
      return null;
    }
    const target: Component | undefined = findInList(components, item.to);
    if (target === undefined || index >= inputCount(target.type)) {
      return null;
    }
    connections.push({ from: item.from, to: item.to, input: index });
  }

  return { name: raw.name, components: components, connections: connections };
}

function findInList(list: Component[], id: string): Component | undefined {
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      return list[i];
    }
  }
  return undefined;
}

/* ------------------------------------------------------------------ */
/* Four-state simulation                                               */
/* ------------------------------------------------------------------ */

export class SimResult {
  signals: Map<string, Sig> = new Map();
  ports: Map<string, Sig> = new Map();
  oscillating: Map<string, boolean> = new Map();
  converged: boolean = true;
  iterations: number = 0;

  signalOf(id: string): Sig {
    const value: Sig | undefined = this.signals.get(id);
    return value === undefined ? Sig.UNKNOWN : value;
  }

  portOf(id: string, input: number): Sig {
    const value: Sig | undefined = this.ports.get(id + '#' + input);
    return value === undefined ? Sig.UNKNOWN : value;
  }

  hasOscillation(): boolean {
    let found: boolean = false;
    this.oscillating.forEach((flag: boolean) => {
      if (flag) {
        found = true;
      }
    });
    return found;
  }
}

function invert(value: Sig): Sig {
  if (value === Sig.ZERO) {
    return Sig.ONE;
  }
  if (value === Sig.ONE) {
    return Sig.ZERO;
  }
  return Sig.ERROR;
}

function andOp(a: Sig, b: Sig): Sig {
  if (a === Sig.ZERO || b === Sig.ZERO) {
    return Sig.ZERO;
  }
  if (a !== Sig.ONE || b !== Sig.ONE) {
    return Sig.ERROR;
  }
  return Sig.ONE;
}

function orOp(a: Sig, b: Sig): Sig {
  if (a === Sig.ONE || b === Sig.ONE) {
    return Sig.ONE;
  }
  if (a !== Sig.ZERO || b !== Sig.ZERO) {
    return Sig.ERROR;
  }
  return Sig.ZERO;
}

function xorOp(a: Sig, b: Sig): Sig {
  if ((a !== Sig.ZERO && a !== Sig.ONE) || (b !== Sig.ZERO && b !== Sig.ONE)) {
    return Sig.ERROR;
  }
  return a !== b ? Sig.ONE : Sig.ZERO;
}

function gateOp(type: CompType, a: Sig, b: Sig): Sig {
  if (type === 'and' || type === 'nand') {
    const base: Sig = andOp(a, b);
    return type === 'nand' ? invert(base) : base;
  }
  if (type === 'or' || type === 'nor') {
    const base: Sig = orOp(a, b);
    return type === 'nor' ? invert(base) : base;
  }
  return xorOp(a, b);
}

/**
 * Resolves one input port from all drivers attached to it. Multiple drivers of
 * the same value are fine; conflicting known values produce ERROR. UNKNOWN
 * yields to a known driver, and a port with no known driver remains UNKNOWN.
 */
function resolvePort(signals: Map<string, Sig>, drivers: Map<string, string[]>, key: string): Sig {
  const list: string[] | undefined = drivers.get(key);
  if (list === undefined || list.length === 0) {
    return Sig.UNKNOWN;
  }
  let hasZero: boolean = false;
  let hasOne: boolean = false;
  for (let i = 0; i < list.length; i++) {
    const value: Sig | undefined = signals.get(list[i]);
    if (value === undefined) {
      continue;
    }
    if (value === Sig.ERROR) {
      return Sig.ERROR;
    }
    if (value === Sig.UNKNOWN) {
      continue;
    } else if (value === Sig.ZERO) {
      hasZero = true;
    } else {
      hasOne = true;
    }
  }
  if (hasZero && hasOne) {
    return Sig.ERROR;
  }
  if (hasOne) {
    return Sig.ONE;
  }
  if (hasZero) {
    return Sig.ZERO;
  }
  return Sig.UNKNOWN;
}

function evalComponent(comp: Component, signals: Map<string, Sig>,
  drivers: Map<string, string[]>): Sig {
  if (comp.type === 'input') {
    return comp.value ? Sig.ONE : Sig.ZERO;
  }
  const key0: string = comp.id + '#0';
  if (comp.type === 'output') {
    return resolvePort(signals, drivers, key0);
  }
  const a: Sig = resolvePort(signals, drivers, key0);
  if (comp.type === 'not') {
    return invert(a);
  }
  const b: Sig = resolvePort(signals, drivers, comp.id + '#1');
  return gateOp(comp.type, a, b);
}

function buildDrivers(circuit: Circuit, byId: Map<string, Component>): Map<string, string[]> {
  const drivers: Map<string, string[]> = new Map();
  for (let i = 0; i < circuit.connections.length; i++) {
    const conn: Connection = circuit.connections[i];
    if (!byId.has(conn.from) || !byId.has(conn.to)) {
      continue;
    }
    const key: string = conn.to + '#' + conn.input;
    const list: string[] | undefined = drivers.get(key);
    if (list === undefined) {
      drivers.set(key, [conn.from]);
    } else {
      list.push(conn.from);
    }
  }
  return drivers;
}

export function simulate(circuit: Circuit): SimResult {
  const result: SimResult = new SimResult();
  const byId: Map<string, Component> = new Map();
  const comps: Component[] = circuit.components;
  for (let i = 0; i < comps.length; i++) {
    byId.set(comps[i].id, comps[i]);
  }
  const drivers: Map<string, string[]> = buildDrivers(circuit, byId);

  let signals: Map<string, Sig> = new Map();
  for (let i = 0; i < comps.length; i++) {
    const comp: Component = comps[i];
    signals.set(comp.id, comp.type === 'input' ? (comp.value ? Sig.ONE : Sig.ZERO) : Sig.ZERO);
  }

  const maxIter: number = Math.max(64, comps.length * 6 + 24);
  const changeCounts: Map<string, number> = new Map();
  let converged: boolean = false;
  let iterations: number = 0;

  while (iterations < maxIter) {
    const next: Map<string, Sig> = new Map();
    for (let i = 0; i < comps.length; i++) {
      next.set(comps[i].id, evalComponent(comps[i], signals, drivers));
    }
    iterations++;
    let changed: boolean = false;
    for (let i = 0; i < comps.length; i++) {
      const id: string = comps[i].id;
      if (next.get(id) !== signals.get(id)) {
        changed = true;
        const count: number | undefined = changeCounts.get(id);
        changeCounts.set(id, (count === undefined ? 0 : count) + 1);
      }
    }
    signals = next;
    if (!changed) {
      converged = true;
      break;
    }
  }

  if (!converged) {
    for (let i = 0; i < comps.length; i++) {
      const id: string = comps[i].id;
      const count: number | undefined = changeCounts.get(id);
      if (count !== undefined && count >= 4) {
        result.oscillating.set(id, true);
        signals.set(id, Sig.ERROR);
      }
    }
    for (let pass = 0; pass < 8; pass++) {
      const next: Map<string, Sig> = new Map();
      for (let i = 0; i < comps.length; i++) {
        const comp: Component = comps[i];
        if (result.oscillating.has(comp.id)) {
          next.set(comp.id, Sig.ERROR);
        } else {
          next.set(comp.id, evalComponent(comp, signals, drivers));
        }
      }
      signals = next;
    }
  }

  result.signals = signals;
  result.converged = converged;
  result.iterations = iterations;
  for (let i = 0; i < circuit.connections.length; i++) {
    const conn: Connection = circuit.connections[i];
    if (!byId.has(conn.from) || !byId.has(conn.to)) {
      continue;
    }
    result.ports.set(conn.to + '#' + conn.input, resolvePort(signals, drivers, conn.to + '#' + conn.input));
  }
  return result;
}

/* ------------------------------------------------------------------ */
/* Editing engine                                                      */
/* ------------------------------------------------------------------ */

export interface ClipboardComponent {
  type: CompType;
  label: string;
  x: number;
  y: number;
  value: boolean;
}

export const PASTE_OFFSET: number = 40;

export class CircuitEngine {
  circuit: Circuit = emptyCircuit();
  sim: SimResult = new SimResult();
  private idSeq: number = 0;
  private history: CircuitEditHistory = new CircuitEditHistory(100);
  private dragSnapshot: CircuitSnapshot | null = null;
  private clipboard: ClipboardComponent | null = null;
  private pasteCount: number = 0;

  constructor() {
    this.loadSample();
  }

  findById(id: string): Component | undefined {
    return findInList(this.circuit.components, id);
  }

  recompute(): void {
    this.sim = simulate(this.circuit);
  }

  captureSnapshot(): CircuitSnapshot {
    return cloneSnapshot({
      name: this.circuit.name,
      components: this.circuit.components,
      connections: this.circuit.connections,
      idSeq: this.idSeq
    });
  }

  private applySnapshot(snapshot: CircuitSnapshot): void {
    const keptValues: Map<string, boolean> = new Map();
    for (let i = 0; i < this.circuit.components.length; i++) {
      const comp: Component = this.circuit.components[i];
      if (comp.type === 'input') {
        keptValues.set(comp.id, comp.value);
      }
    }
    const components: Component[] = [];
    for (let i = 0; i < snapshot.components.length; i++) {
      const src: Component = snapshot.components[i];
      let value: boolean = src.value;
      if (src.type === 'input' && keptValues.has(src.id)) {
        const kept: boolean | undefined = keptValues.get(src.id);
        value = kept === undefined ? src.value : kept;
      }
      components.push({
        id: src.id,
        type: src.type,
        label: src.label,
        x: src.x,
        y: src.y,
        value: value
      });
    }
    const connections: Connection[] = [];
    for (let i = 0; i < snapshot.connections.length; i++) {
      const src: Connection = snapshot.connections[i];
      connections.push({ from: src.from, to: src.to, input: src.input });
    }
    this.circuit = { name: snapshot.name, components: components, connections: connections };
    this.idSeq = snapshot.idSeq;
    this.recompute();
  }

  canUndo(): boolean {
    return this.history.canUndo();
  }

  canRedo(): boolean {
    return this.history.canRedo();
  }

  historySize(): number {
    return this.history.size();
  }

  redoHistorySize(): number {
    return this.history.redoSize();
  }

  undo(): boolean {
    const previous: CircuitSnapshot | null = this.history.undo(this.captureSnapshot());
    if (previous === null) {
      return false;
    }
    this.dragSnapshot = null;
    this.applySnapshot(previous);
    return true;
  }

  redo(): boolean {
    const next: CircuitSnapshot | null = this.history.redo(this.captureSnapshot());
    if (next === null) {
      return false;
    }
    this.dragSnapshot = null;
    this.applySnapshot(next);
    return true;
  }

  /** Starts grouping a canvas drag; the current snapshot is held until endDrag/cancelDrag. */
  beginDrag(id: string): boolean {
    if (this.dragSnapshot !== null || this.findById(id) === undefined) {
      return false;
    }
    this.dragSnapshot = this.captureSnapshot();
    return true;
  }

  /** Commits the active drag as one history entry when geometry changed. */
  endDrag(): boolean {
    if (this.dragSnapshot === null) {
      return false;
    }
    const before: CircuitSnapshot = this.dragSnapshot;
    this.dragSnapshot = null;
    if (snapshotEquals(before, this.captureSnapshot())) {
      return false;
    }
    this.history.record(before);
    this.recompute();
    return true;
  }

  /** Reverts the active drag without recording history. */
  cancelDrag(): void {
    if (this.dragSnapshot === null) {
      return;
    }
    const before: CircuitSnapshot = this.dragSnapshot;
    this.dragSnapshot = null;
    this.applySnapshot(before);
  }

  private computeId(type: CompType): string {
    let n: number = this.idSeq + 1;
    while (findInList(this.circuit.components, type + n) !== undefined) {
      n++;
    }
    this.idSeq = n;
    return type + n;
  }

  private defaultLabel(type: CompType): string {
    let count: number = 0;
    for (let i = 0; i < this.circuit.components.length; i++) {
      if (this.circuit.components[i].type === type) {
        count++;
      }
    }
    if (type === 'input') {
      return 'IN' + (count + 1);
    }
    if (type === 'output') {
      return 'OUT' + (count + 1);
    }
    return type.toUpperCase() + (count + 1);
  }

  addComponent(type: CompType, x: number, y: number): Component {
    const before: CircuitSnapshot = this.captureSnapshot();
    const comp: Component = {
      id: this.computeId(type),
      type: type,
      label: this.defaultLabel(type),
      x: Math.round(x),
      y: Math.round(y),
      value: false
    };
    this.circuit.components.push(comp);
    this.history.record(before);
    this.recompute();
    return comp;
  }

  /** Renames one component; returns false when the component is missing, the
   *  trimmed label is empty, or the label is unchanged. Records one history item. */
  renameComponent(id: string, label: string): boolean {
    const comp: Component | undefined = this.findById(id);
    if (comp === undefined) {
      return false;
    }
    const cleaned: string = label.trim();
    if (cleaned.length === 0 || cleaned === comp.label) {
      return false;
    }
    const before: CircuitSnapshot = this.captureSnapshot();
    comp.label = cleaned;
    this.history.record(before);
    this.recompute();
    return true;
  }

  hasClipboard(): boolean {
    return this.clipboard !== null;
  }

  /** Copies a component into the in-app clipboard without touching history. */
  copyComponent(id: string): boolean {
    const comp: Component | undefined = this.findById(id);
    if (comp === undefined) {
      return false;
    }
    this.clipboard = {
      type: comp.type,
      label: comp.label,
      x: comp.x,
      y: comp.y,
      value: comp.value
    };
    this.pasteCount = 0;
    return true;
  }

  /** Pastes the clipboard as a new id at a cascading offset with no wires.
   *  Records one history item and returns the new component. */
  pasteClipboard(): Component | null {
    if (this.clipboard === null) {
      return null;
    }
    const src: ClipboardComponent = this.clipboard;
    const before: CircuitSnapshot = this.captureSnapshot();
    this.pasteCount++;
    const offset: number = PASTE_OFFSET * this.pasteCount;
    const comp: Component = {
      id: this.computeId(src.type),
      type: src.type,
      label: src.label,
      x: Math.round(src.x + offset),
      y: Math.round(src.y + offset),
      value: src.type === 'input' ? src.value : false
    };
    this.circuit.components.push(comp);
    this.history.record(before);
    this.recompute();
    return comp;
  }

  /** Creates an independent duplicate of a component with a new id and offset,
   *  without copying any connections. Records one history item. */
  duplicateComponent(id: string): Component | null {
    const source: Component | undefined = this.findById(id);
    if (source === undefined) {
      return null;
    }
    const before: CircuitSnapshot = this.captureSnapshot();
    const comp: Component = {
      id: this.computeId(source.type),
      type: source.type,
      label: source.label,
      x: Math.round(source.x + PASTE_OFFSET),
      y: Math.round(source.y + PASTE_OFFSET),
      value: source.type === 'input' ? source.value : false
    };
    this.circuit.components.push(comp);
    this.history.record(before);
    this.recompute();
    return comp;
  }

  removeComponent(id: string): boolean {
    if (this.findById(id) === undefined) {
      return false;
    }
    const before: CircuitSnapshot = this.captureSnapshot();
    this.circuit.components = this.circuit.components.filter((c: Component) => c.id !== id);
    this.circuit.connections = this.circuit.connections.filter(
      (conn: Connection) => conn.from !== id && conn.to !== id);
    this.history.record(before);
    this.recompute();
    return true;
  }

  toggleInput(id: string): boolean {
    const comp: Component | undefined = this.findById(id);
    if (comp === undefined || comp.type !== 'input') {
      return false;
    }
    comp.value = !comp.value;
    this.recompute();
    return true;
  }

  connect(from: string, to: string, input: number): boolean {
    if (from === to) {
      return false;
    }
    const source: Component | undefined = this.findById(from);
    const target: Component | undefined = this.findById(to);
    if (source === undefined || target === undefined) {
      return false;
    }
    if (source.type === 'output' || inputCount(target.type) === 0) {
      return false;
    }
    if (input < 0 || input >= inputCount(target.type)) {
      return false;
    }
    for (let i = 0; i < this.circuit.connections.length; i++) {
      const conn: Connection = this.circuit.connections[i];
      if (conn.from === from && conn.to === to && conn.input === input) {
        return false;
      }
    }
    const before: CircuitSnapshot = this.captureSnapshot();
    this.circuit.connections.push({ from: from, to: to, input: input });
    this.history.record(before);
    this.recompute();
    return true;
  }

  removeConnectionAt(index: number): boolean {
    if (index < 0 || index >= this.circuit.connections.length) {
      return false;
    }
    const before: CircuitSnapshot = this.captureSnapshot();
    this.circuit.connections.splice(index, 1);
    this.history.record(before);
    this.recompute();
    return true;
  }

  clear(): void {
    const before: CircuitSnapshot = this.captureSnapshot();
    if (before.name === '未命名' && before.components.length === 0 && before.connections.length === 0) {
      return;
    }
    this.history.record(before);
    this.dragSnapshot = null;
    this.circuit = { name: '未命名', components: [], connections: [] };
    this.idSeq = 0;
    this.recompute();
  }

  loadSample(): void {
    const parsed: Circuit | null = parseCircuitJson(HALF_ADDER_JSON);
    this.circuit = parsed === null ? emptyCircuit() : parsed;
    this.idSeq = 0;
    this.history.clear();
    this.dragSnapshot = null;
    this.recompute();
  }

  /** Resets to the built-in half adder as one undoable edit. */
  resetSample(): void {
    const before: CircuitSnapshot = this.captureSnapshot();
    const parsed: Circuit | null = parseCircuitJson(HALF_ADDER_JSON);
    this.circuit = parsed === null ? emptyCircuit() : parsed;
    this.idSeq = 0;
    this.dragSnapshot = null;
    if (!snapshotEquals(before, this.captureSnapshot())) {
      this.history.record(before);
    } else {
      this.history.clearRedo();
    }
    this.recompute();
  }

  /** Returns null on success, otherwise a human readable error. */
  loadJson(text: string): string | null {
    const parsed: Circuit | null = parseCircuitJson(text);
    if (parsed === null) {
      return '电路 JSON 不符合 logisim-mobile v1 格式';
    }
    this.circuit = parsed;
    this.idSeq = 0;
    this.history.clear();
    this.dragSnapshot = null;
    this.recompute();
    return null;
  }

  saveJson(): string {
    const file: CircuitJson = {
      format: 'logisim-mobile',
      version: 1,
      name: this.circuit.name,
      components: [],
      connections: []
    };
    for (let i = 0; i < this.circuit.components.length; i++) {
      const comp: Component = this.circuit.components[i];
      if (comp.type === 'input') {
        file.components.push({
          id: comp.id,
          type: comp.type,
          label: comp.label,
          x: comp.x,
          y: comp.y,
          value: comp.value
        });
      } else {
        file.components.push({
          id: comp.id,
          type: comp.type,
          label: comp.label,
          x: comp.x,
          y: comp.y
        });
      }
    }
    for (let i = 0; i < this.circuit.connections.length; i++) {
      const conn: Connection = this.circuit.connections[i];
      file.connections.push({ from: conn.from, to: conn.to, input: conn.input });
    }
    return JSON.stringify(file, null, 2);
  }

  /** Plain-text list of output values, e.g. "S=0  C=0". */
  outputText(): string {
    let text: string = '';
    for (let i = 0; i < this.circuit.components.length; i++) {
      const comp: Component = this.circuit.components[i];
      if (comp.type !== 'output') {
        continue;
      }
      if (text.length > 0) {
        text += '  ';
      }
      text += comp.label + '=' + sigText(this.sim.signalOf(comp.id));
    }
    return text;
  }
}
