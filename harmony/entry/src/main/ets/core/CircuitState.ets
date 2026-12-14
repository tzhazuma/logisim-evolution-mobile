/**
 * Logisim Mobile - one circuit's live simulation state.
 *
 * Every circuit level owns its net values and child states, while all levels
 * share the root event queue. Subcircuit signal values remain isolated from
 * sibling instances. Net widths are fixed at construction; every net starts
 * unknown and reset() restores that. Paths passed to readPath() are relative
 * to this state and use dots:
 *
 *   "12"                 net 12 in this circuit
 *   "alu.out.3"          net 3 inside child "out" of child "alu"
 *
 * step() drains the earliest event batch and applies it atomically: all events
 * are validated before any value is written. The returned net ids are the
 * nets whose value differs from before the batch, sorted ascending.
 */

import { CircuitEvent } from './CircuitEvent';
import { EventQueue } from './EventQueue';
import { Value, MAX_WIDTH } from './Value';

export class CircuitState {
  readonly parent: CircuitState | null;
  readonly name: string;
  readonly eventQueue: EventQueue;
  readonly netWidths: Map<number, number>;
  readonly netValues: Map<number, Value>;
  readonly children: Map<string, CircuitState>;

  /**
   * Builds a state for the given net widths. A non-null parent registers the
   * new state in parent.children under name, so names must be unique there.
   */
  constructor(netWidths: Map<number, number>, parent: CircuitState | null = null,
    name: string = '') {
    if (netWidths === null || netWidths === undefined) {
      throw new Error('CircuitState netWidths is missing');
    }
    if (parent !== null) {
      CircuitState.checkName(name);
    }
    this.parent = parent;
    this.name = name;
    this.eventQueue = parent === null ? new EventQueue() : parent.eventQueue;
    this.netWidths = new Map<number, number>();
    this.netValues = new Map<number, Value>();
    this.children = new Map<string, CircuitState>();
    netWidths.forEach((width: number, netId: number): void => {
      CircuitState.checkNetId(netId);
      CircuitState.checkWidth(width);
      this.netWidths.set(netId, width);
      this.netValues.set(netId, Value.unknown(width));
    });
    if (parent !== null) {
      if (parent.children.has(name)) {
        throw new Error('CircuitState already has a child named "' + name + '"');
      }
      parent.children.set(name, this);
    }
  }

  /** Creates, registers and returns a child state for one subcircuit instance. */
  createChildState(name: string, netWidths: Map<number, number>): CircuitState {
    CircuitState.checkName(name);
    return new CircuitState(netWidths, this, name);
  }

  getChild(name: string): CircuitState | null {
    const child: CircuitState | undefined = this.children.get(name);
    return child === undefined ? null : child;
  }

  hasNet(netId: number): boolean {
    return this.netWidths.has(netId);
  }

  getNetWidth(netId: number): number {
    const width: number | undefined = this.netWidths.get(netId);
    if (width === undefined) {
      throw new Error('CircuitState has no net ' + netId);
    }
    return width;
  }

  /** Local read; undeclared nets are an error rather than a silent unknown. */
  getValue(netId: number): Value {
    const width: number = this.getNetWidth(netId);
    const value: Value | undefined = this.netValues.get(netId);
    return value === undefined ? Value.unknown(width) : value;
  }

  /** Local write; the value must match the net width. True when it changed. */
  setValue(netId: number, value: Value): boolean {
    const width: number = this.getNetWidth(netId);
    if (value === null || value === undefined) {
      throw new Error('CircuitState value for net ' + netId + ' is missing');
    }
    if (value.width() !== width) {
      throw new Error('Value width ' + value.width() + ' does not match net ' +
        netId + ' width ' + width);
    }
    const current: Value | undefined = this.netValues.get(netId);
    if (current !== undefined && current.equals(value)) {
      return false;
    }
    this.netValues.set(netId, value);
    return true;
  }

  /**
   * Reads a net through dot-separated child names; the last segment is a net
   * id. The path is relative to this state.
   */
  readPath(path: string): Value {
    if (typeof path !== 'string' || path.length === 0) {
      throw new Error('CircuitState path must be a non-empty string');
    }
    const parts: string[] = path.split('.');
    let state: CircuitState = this;
    for (let i: number = 0; i < parts.length - 1; i++) {
      const segment: string = parts[i];
      const child: CircuitState | undefined = state.children.get(segment);
      if (child === undefined) {
        throw new Error('CircuitState path has no child "' + segment + '"');
      }
      state = child;
    }
    return state.getValue(CircuitState.parseNetId(parts[parts.length - 1]));
  }

  /**
   * Drains the earliest event batch, applies it, and returns the sorted ids
   * of nets whose final value differs from before the batch.
   */
  step(): number[] {
    const batch: CircuitEvent[] = this.eventQueue.drainBatch();
    for (let i: number = 0; i < batch.length; i++) {
      this.checkEvent(batch[i]);
    }
    const before: Map<number, Value> = new Map<number, Value>();
    const touched: number[] = [];
    for (let i: number = 0; i < batch.length; i++) {
      const event: CircuitEvent = batch[i];
      if (!before.has(event.netId)) {
        const current: Value = this.getValue(event.netId);
        before.set(event.netId, current);
        touched.push(event.netId);
      }
      this.netValues.set(event.netId, event.value);
    }
    const changed: number[] = [];
    for (let i: number = 0; i < touched.length; i++) {
      const netId: number = touched[i];
      const oldValue: Value | undefined = before.get(netId);
      const newValue: Value | undefined = this.netValues.get(netId);
      if (oldValue !== undefined && newValue !== undefined && !oldValue.equals(newValue)) {
        changed.push(netId);
      }
    }
    changed.sort((left: number, right: number): number => left - right);
    return changed;
  }

  /** Clears pending events and sets every net, recursively, back to unknown. */
  reset(): void {
    this.eventQueue.clear();
    this.netWidths.forEach((width: number, netId: number): void => {
      this.netValues.set(netId, Value.unknown(width));
    });
    this.children.forEach((child: CircuitState): void => {
      child.reset();
    });
  }

  getQueue(): EventQueue {
    return this.eventQueue;
  }

  private checkEvent(event: CircuitEvent): void {
    if (event === null || event === undefined) {
      throw new Error('CircuitState event is missing');
    }
    const width: number | undefined = this.netWidths.get(event.netId);
    if (width === undefined) {
      throw new Error('CircuitState event targets unknown net ' + event.netId);
    }
    if (event.value.width() !== width) {
      throw new Error('Event value width ' + event.value.width() +
        ' does not match net ' + event.netId + ' width ' + width);
    }
  }

  private static checkName(name: string): void {
    if (typeof name !== 'string' || name.length === 0) {
      throw new Error('CircuitState child name must be a non-empty string');
    }
    if (name.indexOf('.') >= 0) {
      throw new Error('CircuitState child name must not contain "."');
    }
  }

  private static checkNetId(netId: number): void {
    if (!Number.isSafeInteger(netId) || netId < 0) {
      throw new Error('CircuitState netId must be a non-negative safe integer');
    }
  }

  private static checkWidth(width: number): void {
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('CircuitState net width must be an integer in 1..' + MAX_WIDTH);
    }
  }

  private static parseNetId(text: string): number {
    if (text.length === 0) {
      throw new Error('CircuitState path is missing a net id');
    }
    for (let i: number = 0; i < text.length; i++) {
      const code: number = text.charCodeAt(i);
      if (code < 48 || code > 57) {
        throw new Error('CircuitState path segment "' + text + '" is not a net id');
      }
    }
    const netId: number = Number(text);
    CircuitState.checkNetId(netId);
    return netId;
  }
}
