/**
 * Logisim Mobile - WaveDrom JSON export for Chronogram traces.
 *
 * Produces a JSON document understood by WaveDrom (signal array with name,
 * wave and optional data, plus period metadata). Time is sampled on a fixed
 * tick grid; single-bit values map to 0/1, known multi-bit values use the
 * bus glyph '2' with a data entry, and values containing X/E map to 'x'.
 * Repeated consecutive values collapse to '.'.
 */

import { valueAtTick } from './ChronogramModel';
import { SignalTrace, TraceSample } from './SignalTrace';
import { Value } from './Value';

export interface WaveDromColumn {
  label: string;
  traceId: number;
  width: number;
}

export interface WaveDromExportOptions {
  startTick: number;
  endTick: number;
  period: number;
  title: string;
}

export interface WaveDromSignalLine {
  name: string;
  wave: string;
  data: string[];
}

/** JSON string quoting for arbitrary labels (quotes, backslashes, controls). */
export function jsonQuote(text: string): string {
  let out: string = '"';
  for (let i: number = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    const code: number = text.charCodeAt(i);
    if (ch === '"') {
      out += '\\"';
    } else if (ch === '\\') {
      out += '\\\\';
    } else if (ch === '\n') {
      out += '\\n';
    } else if (ch === '\r') {
      out += '\\r';
    } else if (ch === '\t') {
      out += '\\t';
    } else if (code < 32) {
      const hex: string = code.toString(16);
      out += '\\u' + '0000'.substring(hex.length) + hex;
    } else {
      out += ch;
    }
  }
  return out + '"';
}

/** True when a four-state value carries any unknown or error bit. */
function hasUnknownOrError(binary: string): boolean {
  return binary.indexOf('X') >= 0 || binary.indexOf('E') >= 0 ||
    binary.indexOf('U') >= 0 || binary.indexOf('-') >= 0;
}

/**
 * Builds one signal's WaveDrom wave/data pair over [startTick, endTick].
 * A missing value before the first retained sample is encoded as 'x'.
 */
export function encodeWaveDromSignal(trace: SignalTrace, column: WaveDromColumn,
  startTick: number, endTick: number, period: number): WaveDromSignalLine {
  const step: number = period > 0 ? Math.floor(period) : 1;
  const history: TraceSample[] = trace.history(column.traceId);
  let wave: string = '';
  const data: string[] = [];
  let lastChar: string = '';
  let lastValue: string = '';
  const end: number = endTick >= startTick ? endTick : startTick;
  const width: number = column.width > 0 ? column.width : 1;

  for (let t: number = Math.max(0, startTick); t <= end; t += step) {
    const value: Value | null = valueAtTick(history, t);
    let charCode: string = 'x';
    let valueText: string = 'x';
    let busData: string | null = null;
    if (value !== null) {
      const binary: string = value.toBinaryString();
      if (hasUnknownOrError(binary)) {
        charCode = 'x';
        valueText = binary;
      } else if (width <= 1) {
        charCode = binary === '1' ? '1' : '0';
        valueText = charCode;
      } else {
        charCode = '2';
        valueText = value.toHexString();
        busData = valueText;
      }
    }
    if (charCode === lastChar && valueText === lastValue) {
      wave += '.';
    } else {
      wave += charCode;
      if (busData !== null) {
        data.push(busData);
      }
      lastChar = charCode;
      lastValue = valueText;
    }
  }
  if (wave.length === 0) {
    wave = 'x';
  }
  const line: WaveDromSignalLine = {
    name: column.label,
    wave: wave,
    data: data
  };
  return line;
}

/** Builds the complete WaveDrom JSON text for the supplied visible signals. */
export function buildWaveDromJson(trace: SignalTrace, columns: WaveDromColumn[],
  options: WaveDromExportOptions): string {
  const period: number = options.period > 0 ? Math.floor(options.period) : 1;
  const lines: string[] = [];
  lines.push('{');
  lines.push('  "signal": [');
  for (let i: number = 0; i < columns.length; i++) {
    const line: WaveDromSignalLine = encodeWaveDromSignal(trace, columns[i],
      options.startTick, options.endTick, period);
    let item: string = '    { "name": ' + jsonQuote(line.name) +
      ', "wave": ' + jsonQuote(line.wave) +
      ', "period": ' + period;
    if (line.data.length > 0) {
      item += ', "data": [';
      for (let d: number = 0; d < line.data.length; d++) {
        if (d > 0) {
          item += ', ';
        }
        item += jsonQuote(line.data[d]);
      }
      item += ']';
    }
    item += ' }';
    if (i + 1 < columns.length) {
      item += ',';
    }
    lines.push(item);
  }
  lines.push('  ],');
  lines.push('  "head": { "text": ' + jsonQuote(options.title) + ' },');
  lines.push('  "foot": { "text": "Logisim Mobile Chronogram" },');
  lines.push('  "period": ' + period);
  lines.push('}');
  return lines.join('\n') + '\n';
}
