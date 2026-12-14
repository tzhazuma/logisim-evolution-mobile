/**
 * Logisim Mobile - deterministic event queue for circuit simulation.
 *
 * Events are kept in time/serial/netId order, so draining a batch always
 * yields the same sequence for the same offered events. Each offered event
 * gets the next serial number, which breaks ties between events scheduled
 * for the same time. Batch times advance monotonically; clear() only drops
 * pending events and keeps time and serial moving forward.
 */

import { CircuitEvent } from './CircuitEvent';
import { Value } from './Value';

export const DEFAULT_MAX_EVENTS: number = 10000;

export class EventQueue {
  private readonly events: CircuitEvent[] = [];
  private readonly maxEvents: number;
  private time: number = 0;
  private serial: number = 0;

  constructor(maxEvents: number = DEFAULT_MAX_EVENTS) {
    if (!Number.isSafeInteger(maxEvents) || maxEvents <= 0) {
      throw new Error('EventQueue maxEvents must be a positive safe integer');
    }
    this.maxEvents = maxEvents;
  }

  /** Schedules one net update; a delay of zero or less counts as one tick. */
  offer(netId: number, value: Value, delay: number): CircuitEvent {
    if (!Number.isSafeInteger(delay)) {
      throw new Error('EventQueue delay must be a safe integer');
    }
    if (this.events.length >= this.maxEvents) {
      throw new Error('EventQueue exceeded maxEvents of ' + this.maxEvents);
    }
    if (!Number.isSafeInteger(this.serial)) {
      throw new Error('EventQueue serial overflow');
    }
    const effectiveDelay: number = delay <= 0 ? 1 : delay;
    const eventTime: number = this.time + effectiveDelay;
    if (!Number.isSafeInteger(eventTime)) {
      throw new Error('EventQueue event time overflow');
    }
    const event: CircuitEvent = new CircuitEvent(eventTime, this.serial, netId, value);
    this.serial += 1;
    this.insert(event);
    return event;
  }

  /** Time of the earliest pending event, or the current time when idle. */
  peekTime(): number {
    if (this.events.length === 0) {
      return this.time;
    }
    return this.events[0].time;
  }

  currentTime(): number {
    return this.time;
  }

  /**
   * Removes and returns every event at the earliest pending time, in order,
   * then advances the queue time to that time.
   */
  drainBatch(): CircuitEvent[] {
    if (this.events.length === 0) {
      return [];
    }
    const batchTime: number = this.events[0].time;
    let count: number = 1;
    while (count < this.events.length && this.events[count].time === batchTime) {
      count += 1;
    }
    const batch: CircuitEvent[] = this.events.splice(0, count);
    this.time = batchTime;
    return batch;
  }

  isEmpty(): boolean {
    return this.events.length === 0;
  }

  size(): number {
    return this.events.length;
  }

  clear(): void {
    this.events.length = 0;
  }

  private insert(event: CircuitEvent): void {
    let low: number = 0;
    let high: number = this.events.length;
    while (low < high) {
      const mid: number = (low + high) >>> 1;
      if (this.events[mid].compareTo(event) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    this.events.splice(low, 0, event);
  }
}
