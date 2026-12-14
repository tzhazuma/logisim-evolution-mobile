/**
 * Logisim Mobile - editable circuit document.
 *
 * A document owns one circuit name, its placed components and its nets. It is
 * the single source of truth that edit commands mutate: component and net ids
 * are unique inside the document, and every net endpoint must name a component
 * that is present.
 *
 * CircuitComponent and Net are immutable values, so copy() is a true snapshot:
 * the copy owns its component and net arrays while sharing the immutable value
 * objects. Adding, removing or moving anything on one document never changes
 * the other. Removing a component also strips its endpoints from every net and
 * drops nets that only served that component, so the endpoint ids always stay
 * consistent with the component table.
 */

import { Endpoint, Net, Point } from './Net';

/**
 * One placed component. Coordinates are the component center on the canvas
 * grid. name is the library component name (for example "AND Gate") and lib is
 * the optional library key used by .circ files.
 */
export class CircuitComponent {
  readonly id: string;
  readonly name: string;
  readonly lib: string;
  readonly x: number;
  readonly y: number;

  constructor(id: string, name: string, x: number, y: number, lib: string = '') {
    if (typeof id !== 'string' || id.length === 0) {
      throw new Error('CircuitComponent id must be a non-empty string');
    }
    if (typeof name !== 'string' || name.length === 0) {
      throw new Error('CircuitComponent name must be a non-empty string');
    }
    if (typeof lib !== 'string') {
      throw new Error('CircuitComponent lib must be a string');
    }
    CircuitComponent.checkCoordinate(x, 'x');
    CircuitComponent.checkCoordinate(y, 'y');
    this.id = id;
    this.name = name;
    this.lib = lib;
    this.x = x;
    this.y = y;
  }

  /** Copy of this component's canvas position. */
  getPosition(): Point {
    return { x: this.x, y: this.y };
  }

  /** Returns a moved copy; this component is never mutated. */
  moveTo(x: number, y: number): CircuitComponent {
    return new CircuitComponent(this.id, this.name, x, y, this.lib);
  }

  equals(other: CircuitComponent): boolean {
    if (other === null || other === undefined) {
      return false;
    }
    return this.id === other.id && this.name === other.name &&
      this.lib === other.lib && this.x === other.x && this.y === other.y;
  }

  private static checkCoordinate(value: number, axis: string): void {
    if (!Number.isFinite(value)) {
      throw new Error('CircuitComponent ' + axis + ' must be finite');
    }
  }
}

export class CircuitDocument {
  private name: string;
  private components: CircuitComponent[];
  private nets: Net[];

  /**
   * Builds a document and validates its invariants. The arrays are copied, so
   * later changes to the caller's arrays do not leak into the document.
   */
  constructor(name: string, components: CircuitComponent[] = [],
    nets: Net[] = []) {
    CircuitDocument.checkName(name);
    if (!Array.isArray(components)) {
      throw new Error('CircuitDocument components must be an array');
    }
    if (!Array.isArray(nets)) {
      throw new Error('CircuitDocument nets must be an array');
    }
    this.name = name;
    this.components = [];
    for (let i: number = 0; i < components.length; i++) {
      const component: CircuitComponent = components[i];
      if (component === null || component === undefined) {
        throw new Error('CircuitDocument component at index ' + i + ' is missing');
      }
      if (this.componentIndex(component.id) >= 0) {
        throw new Error('Duplicate component id "' + component.id + '"');
      }
      this.components.push(component);
    }
    this.nets = [];
    for (let i: number = 0; i < nets.length; i++) {
      const net: Net = nets[i];
      if (net === null || net === undefined) {
        throw new Error('CircuitDocument net at index ' + i + ' is missing');
      }
      if (this.netIndex(net.id) >= 0) {
        throw new Error('Duplicate net id ' + net.id);
      }
      if (!this.endpointsExist(net)) {
        throw new Error('Net ' + net.id + ' references a missing component');
      }
      this.nets.push(net);
    }
  }

  getName(): string {
    return this.name;
  }

  /** Renames the circuit; false when the name is not a non-empty string. */
  setName(name: string): boolean {
    if (typeof name !== 'string' || name.length === 0) {
      return false;
    }
    this.name = name;
    return true;
  }

  getComponents(): CircuitComponent[] {
    return this.components.slice();
  }

  getComponent(id: string): CircuitComponent | null {
    const index: number = this.componentIndex(id);
    return index < 0 ? null : this.components[index];
  }

  hasComponent(id: string): boolean {
    return this.componentIndex(id) >= 0;
  }

  componentCount(): number {
    return this.components.length;
  }

  componentIds(): string[] {
    const ids: string[] = [];
    for (let i: number = 0; i < this.components.length; i++) {
      ids.push(this.components[i].id);
    }
    return ids;
  }

  getNets(): Net[] {
    return this.nets.slice();
  }

  getNet(id: number): Net | null {
    const index: number = this.netIndex(id);
    return index < 0 ? null : this.nets[index];
  }

  hasNet(id: number): boolean {
    return this.netIndex(id) >= 0;
  }

  netCount(): number {
    return this.nets.length;
  }

  netIds(): number[] {
    const ids: number[] = [];
    for (let i: number = 0; i < this.nets.length; i++) {
      ids.push(this.nets[i].id);
    }
    return ids;
  }

  /** Adds a component; false for a duplicate id or a missing value. */
  addComponent(component: CircuitComponent): boolean {
    if (component === null || component === undefined) {
      return false;
    }
    if (this.componentIndex(component.id) >= 0) {
      return false;
    }
    this.components.push(component);
    return true;
  }

  /**
   * Removes a component and every endpoint that names it. Nets left without a
   * driver or sink are dropped; nets that still connect other components stay.
   */
  removeComponent(id: string): boolean {
    const index: number = this.componentIndex(id);
    if (index < 0) {
      return false;
    }
    this.components.splice(index, 1);
    const kept: Net[] = [];
    for (let i: number = 0; i < this.nets.length; i++) {
      const net: Net = this.nets[i];
      if (!CircuitDocument.netUses(net, id)) {
        kept.push(net);
        continue;
      }
      const rebuilt: Net = CircuitDocument.stripEndpoints(net, id);
      const drivers: Endpoint[] = rebuilt.getDrivers();
      const sinks: Endpoint[] = rebuilt.getSinks();
      if (drivers.length === 0 && sinks.length === 0) {
        continue;
      }
      kept.push(rebuilt);
    }
    this.nets = kept;
    return true;
  }

  /** Moves a component; false when the id is unknown or a coordinate is not finite. */
  moveComponent(id: string, x: number, y: number): boolean {
    const index: number = this.componentIndex(id);
    if (index < 0) {
      return false;
    }
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      return false;
    }
    this.components[index] = this.components[index].moveTo(x, y);
    return true;
  }

  /** Adds a net; false for a duplicate id or an endpoint without a component. */
  addNet(net: Net): boolean {
    if (net === null || net === undefined) {
      return false;
    }
    if (this.netIndex(net.id) >= 0) {
      return false;
    }
    if (!this.endpointsExist(net)) {
      return false;
    }
    this.nets.push(net);
    return true;
  }

  /** Removes a net by id; false when no such net exists. */
  removeNet(id: number): boolean {
    const index: number = this.netIndex(id);
    if (index < 0) {
      return false;
    }
    this.nets.splice(index, 1);
    return true;
  }

  /**
   * Immutable snapshot. Component and net arrays are copied, and the value
   * objects themselves are immutable, so the copy and this document diverge
   * independently from here on.
   */
  copy(): CircuitDocument {
    return new CircuitDocument(this.name, this.components.slice(),
      this.nets.slice());
  }

  /**
   * Replaces this document's contents with a snapshot taken by copy().
   * Returns false for a missing snapshot; restoring the same instance is a
   * no-op that still succeeds.
   */
  restore(snapshot: CircuitDocument): boolean {
    if (snapshot === null || snapshot === undefined) {
      return false;
    }
    if (snapshot === this) {
      return true;
    }
    this.name = snapshot.name;
    this.components = snapshot.components.slice();
    this.nets = snapshot.nets.slice();
    return true;
  }

  private componentIndex(id: string): number {
    if (typeof id !== 'string' || id.length === 0) {
      return -1;
    }
    for (let i: number = 0; i < this.components.length; i++) {
      if (this.components[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  private netIndex(id: number): number {
    if (!Number.isSafeInteger(id) || id < 0) {
      return -1;
    }
    for (let i: number = 0; i < this.nets.length; i++) {
      if (this.nets[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  private endpointsExist(net: Net): boolean {
    const drivers: Endpoint[] = net.getDrivers();
    const sinks: Endpoint[] = net.getSinks();
    for (let i: number = 0; i < drivers.length; i++) {
      if (!this.hasComponent(drivers[i].componentId)) {
        return false;
      }
    }
    for (let i: number = 0; i < sinks.length; i++) {
      if (!this.hasComponent(sinks[i].componentId)) {
        return false;
      }
    }
    return true;
  }

  private static netUses(net: Net, componentId: string): boolean {
    const drivers: Endpoint[] = net.getDrivers();
    const sinks: Endpoint[] = net.getSinks();
    for (let i: number = 0; i < drivers.length; i++) {
      if (drivers[i].componentId === componentId) {
        return true;
      }
    }
    for (let i: number = 0; i < sinks.length; i++) {
      if (sinks[i].componentId === componentId) {
        return true;
      }
    }
    return false;
  }

  private static stripEndpoints(net: Net, componentId: string): Net {
    const drivers: Endpoint[] = [];
    const sinks: Endpoint[] = [];
    const oldDrivers: Endpoint[] = net.getDrivers();
    const oldSinks: Endpoint[] = net.getSinks();
    for (let i: number = 0; i < oldDrivers.length; i++) {
      if (oldDrivers[i].componentId !== componentId) {
        drivers.push(oldDrivers[i]);
      }
    }
    for (let i: number = 0; i < oldSinks.length; i++) {
      if (oldSinks[i].componentId !== componentId) {
        sinks.push(oldSinks[i]);
      }
    }
    return new Net(net.id, net.width, net.getPoints(), drivers, sinks);
  }

  private static checkName(name: string): void {
    if (typeof name !== 'string' || name.length === 0) {
      throw new Error('CircuitDocument name must be a non-empty string');
    }
  }
}
