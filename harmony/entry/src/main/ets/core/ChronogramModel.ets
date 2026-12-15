/**
 * Pure helpers behind ChronogramPanel: label filtering, selection-aware
 * visibility, held value lookup at a tick and the visible-signal CSV table.
 */

import { SignalTrace, TraceSample } from './SignalTrace';
import { Value } from './Value';

export interface ChronogramCsvColumn {
  label: string;
  traceId: number;
}

/** Case-insensitive, trimmed label filter. Empty filter matches everything. */
export function normalizeFilter(text: string): string {
  return text.trim().toLowerCase();
}

export function matchesFilter(label: string, filter: string): boolean {
  const needle: string = normalizeFilter(filter);
  if (needle.length === 0) {
    return true;
  }
  return label.toLowerCase().indexOf(needle) >= 0;
}

/**
 * Indices of rows that are both selected and matched by the filter, in row
 * order. Selection itself is never modified by filtering.
 */
export function visibleIndices(labels: string[], selected: boolean[], filter: string): number[] {
  const out: number[] = [];
  const count: number = Math.min(labels.length, selected.length);
  for (let i: number = 0; i < count; i++) {
    if (selected[i] && matchesFilter(labels[i], filter)) {
      out.push(i);
    }
  }
  return out;
}

/**
 * Value holding at `tick`: the last sample whose time is <= tick, so long
 * unchanged intervals still report their carried value. Null before the
 * first retained sample (or for an empty history).
 */
export function valueAtTick(history: TraceSample[], tick: number): Value | null {
  if (history.length === 0 || tick < 0) {
    return null;
  }
  let low: number = 0;
  let high: number = history.length - 1;
  let found: number = -1;
  while (low <= high) {
    const mid: number = Math.floor((low + high) / 2);
    if (history[mid].time <= tick) {
      found = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  if (found < 0) {
    return null;
  }
  return history[found].value;
}

export function traceValueAtTick(trace: SignalTrace, traceId: number, tick: number): Value | null {
  return valueAtTick(trace.history(traceId), tick);
}

/** Quotes a CSV field when it contains a separator, quote or line break. */
export function csvEscape(text: string): string {
  let needsQuote: boolean = false;
  for (let i: number = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === ',' || ch === '"' || ch === '\n' || ch === '\r') {
      needsQuote = true;
      break;
    }
  }
  if (!needsQuote) {
    return text;
  }
  let out: string = '"';
  for (let i: number = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === '"') {
      out += '""';
    } else {
      out += ch;
    }
  }
  return out + '"';
}

/**
 * Wide CSV table: one row per tick in [startTick, endTick] and one column per
 * supplied (visible) signal. A signal's value is carried forward from its
 * latest change at or before that tick, so flat intervals are explicit.
 * Ticks before a signal's first retained sample export as an empty cell.
 */
export function buildChronogramCsv(trace: SignalTrace, columns: ChronogramCsvColumn[],
  startTick: number, endTick: number): string {
  const header: string[] = ['tick', 'time_ms'];
  for (let c: number = 0; c < columns.length; c++) {
    header.push(csvEscape(columns[c].label));
  }
  const lines: string[] = [header.join(',')];
  if (endTick < startTick) {
    return lines.join('\n') + '\n';
  }
  const histories: TraceSample[][] = [];
  const cursors: number[] = [];
  const current: string[] = [];
  for (let c: number = 0; c < columns.length; c++) {
    histories.push(trace.history(columns[c].traceId));
    cursors.push(0);
    current.push('');
  }
  for (let tick: number = startTick; tick <= endTick; tick++) {
    const row: string[] = [String(tick), String(tick)];
    for (let c: number = 0; c < columns.length; c++) {
      const history: TraceSample[] = histories[c];
      let at: number = cursors[c];
      while (at < history.length && history[at].time <= tick) {
        current[c] = history[at].value.toBinaryString();
        at++;
      }
      cursors[c] = at;
      row.push(csvEscape(current[c]));
    }
    lines.push(row.join(','));
  }
  return lines.join('\n') + '\n';
}
