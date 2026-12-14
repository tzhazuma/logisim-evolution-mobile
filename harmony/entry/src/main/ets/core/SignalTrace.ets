/**
 * Logisim Mobile - captured signal changes for the chronogram kernel.
 *
 * record() accepts samples in non-decreasing time order. Several nets may
 * change at the same tick; each net keeps only its last value for that tick,
 * so a repeated record at one time overwrites instead of appending. The
 * buffer is bounded; once the limit is reached the oldest sample is dropped,
 * which keeps the most recent window available for display and export.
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

export class SignalTrace {
  private readonly capacity: number;
  private readonly samples: TraceSample[] = [];
  private readonly index: Map<number, TraceSample[]> = new Map<number, TraceSample[]>();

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
    const count: number = this.samples.length;
    if (count > 0) {
      const lastTime: number = this.samples[count - 1].time;
      if (time < lastTime) {
        throw new Error('SignalTrace time must not decrease');
      }
      if (time === lastTime) {
        const at: number = this.findInBlock(time, netId);
        if (at >= 0) {
          this.samples[at] = sample;
          const list: TraceSample[] | undefined = this.index.get(netId);
          if (list !== undefined) {
            list[list.length - 1] = sample;
          }
          return;
        }
      }
    }
    this.samples.push(sample);
    let list: TraceSample[] | undefined = this.index.get(netId);
    if (list === undefined) {
      list = [];
      this.index.set(netId, list);
    }
    list.push(sample);
    this.trim();
  }

  /** Net IDs that still have at least one retained sample, ascending. */
  netIds(): number[] {
    const ids: number[] = [];
    this.index.forEach((list: TraceSample[], netId: number) => {
      ids.push(netId);
    });
    ids.sort((a: number, b: number): number => a - b);
    return ids;
  }

  /** Retained changes of one net, in time order; empty when the net is unknown. */
  history(netId: number): TraceSample[] {
    const list: TraceSample[] | undefined = this.index.get(netId);
    if (list === undefined) {
      return [];
    }
    return list.slice();
  }

  /** First and last retained time, or null before anything is recorded. */
  timeRange(): TraceTimeRange | null {
    if (this.samples.length === 0) {
      return null;
    }
    const range: TraceTimeRange = {
      start: this.samples[0].time,
      end: this.samples[this.samples.length - 1].time
    };
    return range;
  }

  /** Retained sample count. */
  size(): number {
    return this.samples.length;
  }

  /** All retained samples as CSV rows in time order. */
  toCsv(): string {
    const lines: string[] = [CSV_HEADER];
    for (let i: number = 0; i < this.samples.length; i += 1) {
      const sample: TraceSample = this.samples[i];
      lines.push(sample.time + ',' + sample.netId + ',' + sample.value.toBinaryString());
    }
    return lines.join('\n') + '\n';
  }

  clear(): void {
    this.samples.length = 0;
    this.index.clear();
  }

  /** Index of the net's sample inside the trailing block of `time`, or -1. */
  private findInBlock(time: number, netId: number): number {
    for (let i: number = this.samples.length - 1; i >= 0; i -= 1) {
      const sample: TraceSample = this.samples[i];
      if (sample.time !== time) {
        return -1;
      }
      if (sample.netId === netId) {
        return i;
      }
    }
    return -1;
  }

  private trim(): void {
    while (this.samples.length > this.capacity) {
      const dropped: TraceSample | undefined = this.samples.shift();
      if (dropped === undefined) {
        return;
      }
      const list: TraceSample[] | undefined = this.index.get(dropped.netId);
      if (list === undefined) {
        continue;
      }
      list.shift();
      if (list.length === 0) {
        this.index.delete(dropped.netId);
      }
    }
  }
}
