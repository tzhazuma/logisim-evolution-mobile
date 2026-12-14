import { Value, MAX_WIDTH } from './Value';

export interface Point {
  readonly x: number;
  readonly y: number;
}

export class Endpoint {
  readonly componentId: string;
  readonly portId: number;

  constructor(componentId: string, portId: number) {
    if (typeof componentId !== 'string' || componentId.length === 0) {
      throw new Error('Endpoint componentId must be a non-empty string');
    }
    if (!Number.isSafeInteger(portId) || portId < 0) {
      throw new Error('Endpoint portId must be a non-negative safe integer');
    }
    this.componentId = componentId;
    this.portId = portId;
  }

  key(): string {
    return this.componentId + ':' + this.portId;
  }

  equals(other: Endpoint): boolean {
    return this.componentId === other.componentId && this.portId === other.portId;
  }

  toString(): string {
    return this.key();
  }
}

export class Net {
  readonly id: number;
  readonly width: number;
  private readonly points: Point[];
  private readonly drivers: Endpoint[];
  private readonly sinks: Endpoint[];

  constructor(id: number, width: number, points: Point[],
    drivers: Endpoint[], sinks: Endpoint[]) {
    if (!Number.isSafeInteger(id) || id < 0) {
      throw new Error('Net id must be a non-negative safe integer');
    }
    if (!Number.isInteger(width) || width < 1 || width > MAX_WIDTH) {
      throw new Error('Net width must be an integer in 1..' + MAX_WIDTH);
    }
    Net.checkPoints(points);
    Net.checkEndpoints(drivers, 'drivers');
    Net.checkEndpoints(sinks, 'sinks');
    this.id = id;
    this.width = width;
    this.points = points.slice();
    this.drivers = Net.uniqueEndpoints(drivers, 'drivers');
    this.sinks = Net.uniqueEndpoints(sinks, 'sinks');
  }

  private static checkPoints(points: Point[]): void {
    if (!Array.isArray(points)) {
      throw new Error('Net points must be an array');
    }
    for (let i: number = 0; i < points.length; i++) {
      const point: Point = points[i];
      if (point === null || point === undefined ||
        !Number.isFinite(point.x) || !Number.isFinite(point.y)) {
        throw new Error('Net point at index ' + i + ' is invalid');
      }
    }
  }

  private static checkEndpoints(endpoints: Endpoint[], role: string): void {
    if (!Array.isArray(endpoints)) {
      throw new Error('Net ' + role + ' must be an array');
    }
    for (let i: number = 0; i < endpoints.length; i++) {
      const endpoint: Endpoint = endpoints[i];
      if (endpoint === null || endpoint === undefined) {
        throw new Error('Net ' + role + ' contains a missing endpoint');
      }
    }
  }

  private static uniqueEndpoints(endpoints: Endpoint[], role: string): Endpoint[] {
    const result: Endpoint[] = [];
    for (let i: number = 0; i < endpoints.length; i++) {
      const endpoint: Endpoint = endpoints[i];
      for (let j: number = 0; j < result.length; j++) {
        if (result[j].equals(endpoint)) {
          throw new Error('Duplicate ' + role + ' entry: ' + endpoint.key());
        }
      }
      result.push(endpoint);
    }
    return result;
  }

  getPoints(): Point[] {
    return this.points.slice();
  }

  getDrivers(): Endpoint[] {
    return this.drivers.slice();
  }

  getSinks(): Endpoint[] {
    return this.sinks.slice();
  }

  resolve(drivenValues: Map<string, Value>): Value {
    if (drivenValues === null || drivenValues === undefined) {
      return Value.unknown(this.width);
    }
    let merged: Value = Value.NIL;
    let any: boolean = false;
    for (let i: number = 0; i < this.drivers.length; i++) {
      const raw: Value | undefined = Net.lookup(drivenValues, this.drivers[i]);
      const value: Value = raw === undefined ? Value.unknown(this.width) :
        Net.fitWidth(raw, this.width);
      merged = merged.combine(value);
      any = true;
    }
    return any ? merged : Value.unknown(this.width);
  }

  private static lookup(drivenValues: Map<string, Value>, endpoint: Endpoint): Value | undefined {
    let value: Value | undefined = drivenValues.get(endpoint.key());
    if (value === undefined) {
      value = drivenValues.get(endpoint.componentId);
    }
    return value;
  }

  private static fitWidth(value: Value, width: number): Value {
    if (value.width() === width) {
      return value;
    }
    if (value.width() < width) {
      return value.extendWidth(width, Value.UNKNOWN);
    }
    return Value.error(width);
  }
}
