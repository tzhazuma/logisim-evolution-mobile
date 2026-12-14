/**
 * Logisim Mobile - one immutable net-value update in a simulation timeline.
 *
 * Events order by time, then serial, then netId, so two runs of the same
 * circuit produce the same ordering regardless of map or queue iteration.
 * time and serial must be safe integers; Value is immutable.
 */

import { Value } from './Value';

export class CircuitEvent {
  readonly time: number;
  readonly serial: number;
  readonly netId: number;
  readonly value: Value;

  constructor(time: number, serial: number, netId: number, value: Value) {
    if (!Number.isSafeInteger(time)) {
      throw new Error('CircuitEvent time must be a safe integer');
    }
    if (!Number.isSafeInteger(serial)) {
      throw new Error('CircuitEvent serial must be a safe integer');
    }
    if (!Number.isSafeInteger(netId) || netId < 0) {
      throw new Error('CircuitEvent netId must be a non-negative safe integer');
    }
    if (value === null || value === undefined) {
      throw new Error('CircuitEvent value is missing');
    }
    this.time = time;
    this.serial = serial;
    this.netId = netId;
    this.value = value;
  }

  /** Negative when this event happens first; zero only for equal ordering keys. */
  compareTo(other: CircuitEvent): number {
    if (this.time !== other.time) {
      return this.time < other.time ? -1 : 1;
    }
    if (this.serial !== other.serial) {
      return this.serial < other.serial ? -1 : 1;
    }
    if (this.netId !== other.netId) {
      return this.netId < other.netId ? -1 : 1;
    }
    return 0;
  }

  equals(other: CircuitEvent): boolean {
    if (other === null || other === undefined) {
      return false;
    }
    return this.time === other.time && this.serial === other.serial &&
      this.netId === other.netId && this.value.equals(other.value);
  }

  static compare(left: CircuitEvent, right: CircuitEvent): number {
    return left.compareTo(right);
  }
}
