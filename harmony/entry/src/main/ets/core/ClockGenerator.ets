/**
 * Logisim Mobile - single-bit clock source driven by EventQueue.
 *
 * The generator keeps the current clock value, the number of half cycles
 * already emitted and a halfPeriod expressed in simulation ticks. Calling
 * start(queue, netId) publishes the current value for that net and arms the
 * next toggle; when the event is drained, tick(queue, netId) flips the value
 * and schedules the following half cycle.
 *
 * At most one event per net is pending at any time, so repeated start calls
 * for the same net never accumulate duplicate events. EventQueue treats
 * delays below one tick as one tick, which halfPeriod >= 1 already satisfies.
 */

import { EventQueue } from './EventQueue';
import { Value } from './Value';

/** Smallest permitted half period in simulation ticks. */
export const MIN_HALF_PERIOD: number = 1;

export class ClockGenerator {
  private readonly halfPeriod: number;
  private readonly pendingNets: Set<number> = new Set<number>();

  private enabled: boolean = false;
  private value: Value = Value.FALSE;
  private halfCycle: number = 0;

  /** Creates a disabled generator with a half period of one tick and a low value. */
  constructor(halfPeriod: number = MIN_HALF_PERIOD) {
    if (!Number.isSafeInteger(halfPeriod) || halfPeriod < MIN_HALF_PERIOD) {
      throw new Error('halfPeriod must be at least ' + MIN_HALF_PERIOD + ': ' + halfPeriod);
    }
    this.halfPeriod = halfPeriod;
  }

  getHalfPeriod(): number {
    return this.halfPeriod;
  }

  isEnabled(): boolean {
    return this.enabled;
  }

  getValue(): Value {
    return this.value;
  }

  getHalfCycle(): number {
    return this.halfCycle;
  }

  /** Returns whether an event for netId is still waiting in the queue. */
  isPending(netId: number): boolean {
    return this.pendingNets.has(netId);
  }

  /**
   * Enables the generator and schedules the current value for netId. The
   * offered event is the trigger for the next toggle; call tick when it is
   * drained. Does nothing when an event for that net is already pending.
   */
  start(queue: EventQueue, netId: number): void {
    if (queue === null || queue === undefined) {
      throw new Error('queue must not be null');
    }
    this.enabled = true;
    this.schedule(queue, netId);
  }

  /**
   * Handles a drained clock event: marks the net as no longer pending, flips
   * the current value and schedules the next half cycle while enabled.
   */
  tick(queue: EventQueue, netId: number): void {
    if (queue === null || queue === undefined) {
      throw new Error('queue must not be null');
    }
    this.pendingNets.delete(netId);
    if (!this.enabled) {
      return;
    }
    this.value = this.value.equals(Value.TRUE) ? Value.FALSE : Value.TRUE;
    this.halfCycle += 1;
    this.schedule(queue, netId);
  }

  /** Stops emitting new half cycles; already queued events are left untouched. */
  stop(): void {
    this.enabled = false;
  }

  /**
   * Restores the initial state: disabled, value FALSE, zero half cycles and
   * no pending nets. Call after clearing the associated EventQueue so stale
   * events are discarded.
   */
  reset(): void {
    this.enabled = false;
    this.value = Value.FALSE;
    this.halfCycle = 0;
    this.pendingNets.clear();
  }

  private schedule(queue: EventQueue, netId: number): void {
    if (this.pendingNets.has(netId)) {
      return;
    }
    const delay: number = Math.max(1, this.halfPeriod);
    queue.offer(netId, this.value, delay);
    this.pendingNets.add(netId);
  }
}
