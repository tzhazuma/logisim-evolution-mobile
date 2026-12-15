/**
 * Logisim Mobile - captured signal changes for the chronogram kernel.
 *
 * record() accepts samples in non-decreasing time order. Several nets may
 * change at the same tick; each net keeps only its last value for that tick,
 * so a repeated record at one time overwrites instead of appending. The
 * buffer is bounded; once the limit is reached the oldest sample is dropped,
 * which keeps the most recent window available for display and export.
 *
 * Global samples live in a ring buffer and each net keeps an indexed array
 * with a head offset, so record/eviction are amortized O(1) and lookups do
 * not copy the whole net history.
 */

import { Value } from './Value';

export const DEFAULT_MAX_SAMPLES: number = 10000;

const CSV_HEADER: string = 'time,netId,value';

/** One change of one net: the value holds from `time` until the net changes again. */
export class TraceSample {
  readonly time: number;
  readonly netId: number;
  readonly value: Value;

  constructor(time: number, netId: number, value: Value) {
    if (!Number.isSafeInteger(time)) {
      throw new Error('TraceSample time must be a safe integer');
    }
    if (!Number.isSafeInteger(netId) || netId < 0) {
      throw new Error('TraceSample netId must be a non-negative safe integer');
    }
    if (value === null || value === undefined) {
      throw new Error('TraceSample value is missing');
    }
    this.time = time;
    this.netId = netId;
    this.value = value;
  }
}

/** Inclusive time span covered by the retained samples. */
export interface TraceTimeRange {
  readonly start: number;
  readonly end: number;
}

interface NetHistory {
  items: TraceSample[];
  start: number;
}

export class SignalTrace {
  private readonly capacity: number;
  private ring: TraceSample[] = [];
  private head: number = 0;
  private count: number = 0;
  private readonly index: Map<number, NetHistory> = new Map<number, NetHistory>();

  constructor(capacity: number = DEFAULT_MAX_SAMPLES) {
    if (!Number.isSafeInteger(capacity) || capacity <= 0) {
      throw new Error('SignalTrace capacity must be a positive safe integer');
    }
    this.capacity = capacity;
  }

  /**
   * Appends a change, or overwrites the value already stored for this net at
   * this exact time. Throws when time moves backwards.
   */
  record(time: number, netId: number, value: Value): void {
    const sample: TraceSample = new TraceSample(time, netId, value);
    if (this.count > 0) {
      const lastTime: number = this.logicalAt(this.count - 1).time;
      if (time < lastTime) {
        throw new Error('SignalTrace time must not decrease');
      }
      if (time === lastTime) {
        const at: number = this.findInBlock(time, netId);
        if (at >= 0) {
          const physical: number = (this.head + at) % this.ring.length;
          this.ring[physical] = sample;
          const list: NetHistory | undefined = this.index.get(netId);
          if (list !== undefined && list.start < list.items.length) {
            list.items[list.items.length - 1] = sample;
          }
          return;
        }
      }
    }
    if (this.count === this.capacity) {
      const dropped: TraceSample = this.ring[this.head];
      this.ring[this.head] = sample;
      this.head = (this.head + 1) % this.ring.length;
      this.removeFromIndex(dropped);
    } else {
      this.append(sample);
    }
    let list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined) {
      list = { items: [], start: 0 };
      this.index.set(netId, list);
    }
    list.items.push(sample);
  }

  /** Net IDs that still have at least one retained sample, ascending. */
  netIds(): number[] {
    const ids: number[] = [];
    this.index.forEach((list: NetHistory, netId: number) => {
      if (list.start < list.items.length) {
        ids.push(netId);
      }
    });
    ids.sort((a: number, b: number): number => a - b);
    return ids;
  }

  /** Retained changes of one net, in time order; empty when the net is unknown. */
  history(netId: number): TraceSample[] {
    const list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined || list.start >= list.items.length) {
      return [];
    }
    return list.items.slice(list.start);
  }

  /** Number of retained changes of one net (no array copy). */
  historyCount(netId: number): number {
    const list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined) {
      return 0;
    }
    return list.items.length - list.start;
  }

  /** Retained change `position` of one net in time order, or null when out of range. */
  historyAt(netId: number, position: number): TraceSample | null {
    const list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined || position < 0) {
      return null;
    }
    const at: number = list.start + position;
    if (at >= list.items.length) {
      return null;
    }
    return list.items[at];
  }

  /** Last retained position of `netId` with time <= tick, or -1 when none. */
  lastIndexAtOrBefore(netId: number, tick: number): number {
    const list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined || list.start >= list.items.length) {
      return -1;
    }
    let low: number = list.start;
    let high: number = list.items.length - 1;
    let found: number = -1;
    while (low <= high) {
      const mid: number = Math.floor((low + high) / 2);
      if (list.items[mid].time <= tick) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found < 0 ? -1 : found - list.start;
  }

  /** Value holding at `tick` (last sample with time <= tick), or null before first sample. */
  valueAtTick(netId: number, tick: number): Value | null {
    if (tick < 0) {
      return null;
    }
    const list: NetHistory | undefined = this.index.get(netId);
    if (list === undefined || list.start >= list.items.length) {
      return null;
    }
    let low: number = list.start;
    let high: number = list.items.length - 1;
    let found: number = -1;
    while (low <= high) {
      const mid: number = Math.floor((low + high) / 2);
      if (list.items[mid].time <= tick) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found < 0 ? null : list.items[found].value;
  }

  /** First and last retained time, or null before anything is recorded. */
  timeRange(): TraceTimeRange | null {
    if (this.count === 0) {
      return null;
    }
    const range: TraceTimeRange = {
      start: this.ring[this.head].time,
      end: this.logicalAt(this.count - 1).time
    };
    return range;
  }

  /** Retained sample count. */
  size(): number {
    return this.count;
  }

  /** All retained samples as CSV rows in time order. */
  toCsv(): string {
    const lines: string[] = [CSV_HEADER];
    for (let i: number = 0; i < this.count; i += 1) {
      const sample: TraceSample = this.logicalAt(i);
      lines.push(sample.time + ',' + sample.netId + ',' + sample.value.toBinaryString());
    }
    return lines.join('\n') + '\n';
  }

  clear(): void {
    this.ring = [];
    this.head = 0;
    this.count = 0;
    this.index.clear();
  }

  private logicalAt(position: number): TraceSample {
    return this.ring[(this.head + position) % this.ring.length];
  }

  private append(sample: TraceSample): void {
    if (this.count < this.ring.length) {
      this.ring[(this.head + this.count) % this.ring.length] = sample;
      this.count += 1;
      return;
    }
    const grown: number = Math.min(this.capacity, Math.max(16, this.ring.length * 2));
    const next: TraceSample[] = new Array<TraceSample>(grown);
    for (let i: number = 0; i < this.count; i += 1) {
      next[i] = this.ring[(this.head + i) % this.ring.length];
    }
    next[this.count] = sample;
    this.ring = next;
    this.head = 0;
    this.count += 1;
  }

  private removeFromIndex(dropped: TraceSample): void {
    const list: NetHistory | undefined = this.index.get(dropped.netId);
    if (list === undefined) {
      return;
    }
    list.start += 1;
    if (list.start >= list.items.length) {
      this.index.delete(dropped.netId);
    } else if (list.start >= 64 && list.start * 2 >= list.items.length) {
      list.items = list.items.slice(list.start);
      list.start = 0;
    }
  }

  /** Logical index of the net's sample inside the trailing block of `time`, or -1. */
  private findInBlock(time: number, netId: number): number {
    for (let i: number = this.count - 1; i >= 0; i -= 1) {
      const sample: TraceSample = this.logicalAt(i);
      if (sample.time !== time) {
        return -1;
      }
      if (sample.netId === netId) {
        return i;
      }
    }
    return -1;
  }
}
