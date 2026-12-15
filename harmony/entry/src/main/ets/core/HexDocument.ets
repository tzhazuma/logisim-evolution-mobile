/**
 * Logisim Mobile - interactive RAM/ROM HEX document model.
 *
 * Owns parsing, validation, formatting and dirty tracking for a live
 * MemoryDefinition. Reads and writes go straight through the component's
 * MemoryDefinition methods, so edits affect the real RAM/ROM evaluator state.
 *
 * Supported HEX input formats mirror the upstream HexFrame loader:
 *   - v2.0 raw (words, repeat count `count*word`, `#` comments)
 *   - v3.0 hex words plain
 *   - v3.0 hex words addressed (`addr: words` per line)
 *   - addr/data: raw word stream
 *   - bare word lists without a header
 *
 * Unlike the lenient component loader, every address and data word is
 * checked for overflow before the memory is modified.
 */

import { MemoryDefinition } from './MemoryComponents';
import { Sig, Value } from './Value';

export const HEX_FORMAT_V2_RAW: string = 'v2.0 raw';
export const HEX_FORMAT_V3_ADDRESSED: string = 'v3.0 addressed';
const MAX_EXPORT_WORDS: number = 1048576;
const WORDS_PER_LINE: number = 16;

function stripComment(line: string): string {
  const hash: number = line.indexOf('#');
  return hash >= 0 ? line.substring(0, hash) : line;
}

function digitValue(ch: string): number {
  const code: number = ch.charCodeAt(0);
  if (code >= 48 && code <= 57) {
    return code - 48;
  }
  if (code >= 97 && code <= 102) {
    return code - 97 + 10;
  }
  if (code >= 65 && code <= 70) {
    return code - 65 + 10;
  }
  return -1;
}

function valueFromBits(bits: number[]): Value {
  const width: number = bits.length;
  const sigs: Sig[] = new Array<Sig>(width);
  for (let i: number = 0; i < width; i++) {
    sigs[i] = bits[i] === 1 ? Sig.ONE : Sig.ZERO;
  }
  return Value.create(sigs);
}

/** Parses a hex word and rejects values that do not fit in dataWidth bits. */
export function parseHexWord(token: string, dataWidth: number): Value {
  let text: string = token.trim();
  if (text.length === 0) {
    throw new Error('Empty HEX word');
  }
  if (text.startsWith('0x') || text.startsWith('0X')) {
    text = text.substring(2);
  }
  if (text.length === 0) {
    throw new Error('Empty HEX word "' + token + '"');
  }
  const bits: number[] = new Array<number>(dataWidth);
  for (let i: number = 0; i < dataWidth; i++) {
    bits[i] = 0;
  }
  for (let i: number = 0; i < text.length; i++) {
    const digit: number = digitValue(text.charAt(i));
    if (digit < 0) {
      throw new Error('Invalid hex digit in word "' + token + '"');
    }
    let carry: number = digit;
    for (let b: number = 0; b < dataWidth; b++) {
      const cur: number = bits[b] * 16 + carry;
      bits[b] = cur & 1;
      carry = Math.floor(cur / 2);
    }
    if (carry !== 0) {
      throw new Error('HEX word "' + token + '" overflows ' + dataWidth + ' bits');
    }
  }
  return valueFromBits(bits);
}

/** Parses an address token (hex, optional 0x prefix and trailing colon). */
export function parseHexAddressToken(token: string): number {
  let text: string = token.trim();
  if (text.startsWith('0x') || text.startsWith('0X')) {
    text = text.substring(2);
  }
  if (text.endsWith(':')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.length === 0) {
    throw new Error('Empty HEX address');
  }
  let value: number = 0;
  for (let i: number = 0; i < text.length; i++) {
    const digit: number = digitValue(text.charAt(i));
    if (digit < 0) {
      throw new Error('Invalid HEX address "' + token + '"');
    }
    value = value * 16 + digit;
    if (!Number.isSafeInteger(value)) {
      throw new Error('HEX address "' + token + '" is out of range');
    }
  }
  return value;
}

function checkAddress(addr: number, depth: number): void {
  if (!Number.isInteger(addr) || addr < 0 || addr >= depth) {
    throw new Error('HEX address ' + addr + ' out of range (0..' + (depth - 1) + ')');
  }
}

function storeWord(cells: Map<number, Value>, addr: number, value: Value,
  depth: number): void {
  checkAddress(addr, depth);
  cells.set(addr, value);
}

function parseRawWordLines(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let addr: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const lower: string = text.toLowerCase();
    if (lower.startsWith('v2.0 raw') || lower.startsWith('v3.0 ')) {
      continue;
    }
    const tokens: string[] = text.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      const token: string = tokens[t];
      if (token.length === 0) {
        continue;
      }
      const star: number = token.indexOf('*');
      if (star > 0) {
        const countText: string = token.substring(0, star).trim();
        if (!/^[+-]?\d+$/.test(countText)) {
          throw new Error('Invalid repeat count "' + token + '" in HEX');
        }
        const count: number = Number(countText);
        if (!Number.isSafeInteger(count) || count < 0) {
          throw new Error('Invalid repeat count "' + token + '" in HEX');
        }
        const value: Value = parseHexWord(token.substring(star + 1), dataWidth);
        if (addr + count > depth) {
          throw new Error('HEX repeat extends past address range (0..' + (depth - 1) + ')');
        }
        for (let n: number = 0; n < count; n++) {
          storeWord(cells, addr, value, depth);
          addr += 1;
        }
      } else {
        const value: Value = parseHexWord(token, dataWidth);
        storeWord(cells, addr, value, depth);
        addr += 1;
      }
    }
  }
}

function parsePlainWordLines(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let addr: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const tokens: string[] = text.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      if (tokens[t].length === 0) {
        continue;
      }
      const value: Value = parseHexWord(tokens[t], dataWidth);
      storeWord(cells, addr, value, depth);
      addr += 1;
    }
  }
}

function parseAddressedWordLines(lines: string[], start: number, dataWidth: number,
  depth: number, cells: Map<number, Value>): void {
  let current: number = 0;
  for (let i: number = start; i < lines.length; i++) {
    const text: string = stripComment(lines[i]).trim();
    if (text.length === 0) {
      continue;
    }
    const colon: number = text.indexOf(':');
    let dataText: string = text;
    if (colon >= 0) {
      current = parseHexAddressToken(text.substring(0, colon));
      checkAddress(current, depth);
      dataText = text.substring(colon + 1).trim();
    }
    if (dataText.length === 0) {
      continue;
    }
    const tokens: string[] = dataText.split(/\s+/);
    for (let t: number = 0; t < tokens.length; t++) {
      if (tokens[t].length === 0) {
        continue;
      }
      const value: Value = parseHexWord(tokens[t], dataWidth);
      storeWord(cells, current, value, depth);
      current += 1;
    }
  }
}

/**
 * Parses HEX text into address -> Value cells, enforcing address range and
 * word width overflow. Throws on malformed input without touching memory.
 */
export function parseHexText(text: string, addrWidth: number, dataWidth: number): Map<number, Value> {
  if (typeof text !== 'string') {
    throw new Error('HEX contents must be a string');
  }
  if (!Number.isInteger(addrWidth) || addrWidth < 1 || addrWidth > 24) {
    throw new Error('HEX address width must be an integer in 1..24');
  }
  if (!Number.isInteger(dataWidth) || dataWidth < 1 || dataWidth > 64) {
    throw new Error('HEX data width must be an integer in 1..64');
  }
  const depth: number = 2 ** addrWidth;
  const lines: string[] = text.split(/\r?\n/);
  const cells: Map<number, Value> = new Map<number, Value>();
  let header: number = -1;
  let headerText: string = '';
  for (let i: number = 0; i < lines.length; i++) {
    const trimmed: string = stripComment(lines[i]).trim();
    if (trimmed.length > 0) {
      header = i;
      headerText = trimmed.toLowerCase();
      break;
    }
  }
  if (header < 0) {
    return cells;
  }
  if (headerText.startsWith('addr/data:')) {
    parseRawWordLines(lines, header + 1, dataWidth, depth, cells);
    return cells;
  }
  if (headerText.startsWith('v2.0')) {
    const headerLine: string = stripComment(lines[header]);
    const lowerLine: string = headerLine.toLowerCase();
    const marker: number = lowerLine.indexOf('v2.0 raw');
    const rest: string = marker >= 0 ? headerLine.substring(marker + 8).trim() : '';
    if (rest.length > 0) {
      const adjusted: string[] = lines.slice();
      adjusted.splice(header + 1, 0, rest);
      parseRawWordLines(adjusted, header + 1, dataWidth, depth, cells);
    } else {
      parseRawWordLines(lines, header + 1, dataWidth, depth, cells);
    }
    return cells;
  }
  if (headerText.startsWith('v3.0')) {
    if (headerText.indexOf('hex words') >= 0) {
      let addressed: boolean = headerText.indexOf('addressed') >= 0;
      if (!addressed && headerText.indexOf('plain') < 0) {
        addressed = false;
        for (let i: number = header + 1; i < lines.length; i++) {
          if (stripComment(lines[i]).indexOf(':') >= 0) {
            addressed = true;
            break;
          }
        }
      }
      if (addressed) {
        parseAddressedWordLines(lines, header + 1, dataWidth, depth, cells);
      } else {
        parsePlainWordLines(lines, header + 1, dataWidth, depth, cells);
      }
      return cells;
    }
    throw new Error('Unsupported HEX format: ' + headerText +
      ' (v3.0 hex words and v2.0 raw are supported)');
  }
  parseRawWordLines(lines, header, dataWidth, depth, cells);
  return cells;
}

function padLeft(text: string, width: number, fill: string): string {
  let out: string = text;
  while (out.length < width) {
    out = fill + out;
  }
  return out;
}

/** Live HEX editor over one real MemoryDefinition (RAM, ROM or Dual RAM). */
export class HexDocument {
  readonly memory: MemoryDefinition;
  readonly addrWidth: number;
  readonly dataWidth: number;
  readonly depth: number;
  readonly hexDigits: number;
  private dirtyFlag: boolean = false;
  private cursor: number = 0;
  private source: string = '';

  constructor(memory: MemoryDefinition) {
    if (memory === null || memory === undefined) {
      throw new Error('HEX editor requires a memory component');
    }
    if (memory.addrWidth < 1 || memory.addrWidth > 24 ||
      memory.dataWidth < 1 || memory.dataWidth > 64) {
      throw new Error('Component "' + memory.componentName + '" does not expose a valid memory geometry');
    }
    this.memory = memory;
    this.addrWidth = memory.addrWidth;
    this.dataWidth = memory.dataWidth;
    this.depth = 2 ** this.addrWidth;
    this.hexDigits = Math.ceil(this.dataWidth / 4);
  }

  isDirty(): boolean {
    return this.dirtyFlag;
  }

  cursorAddress(): number {
    return this.cursor;
  }

  sourceName(): string {
    return this.source;
  }

  markSaved(name: string): void {
    this.dirtyFlag = false;
    this.source = name;
  }

  formatAddress(address: number): string {
    this.requireAddress(address);
    return padLeft(address.toString(16), Math.max(2, Math.ceil(this.addrWidth / 4)), '0');
  }

  formatWord(value: Value): string {
    return padLeft(value.toHexString(), this.hexDigits, '0');
  }

  wordText(address: number): string {
    return this.formatWord(this.readWord(address));
  }

  addressFromText(text: string): number {
    const value: number = parseHexAddressToken(text);
    this.requireAddress(value);
    return value;
  }

  private requireAddress(address: number): void {
    if (!Number.isInteger(address) || address < 0 || address >= this.depth) {
      throw new Error('Address ' + address + ' out of range (0..' + (this.depth - 1) + ')');
    }
  }

  readWord(address: number): Value {
    this.requireAddress(address);
    return this.memory.read(address);
  }

  /** Parses and validates HEX text, then replaces the live memory contents. */
  loadHex(text: string, sourceName: string = ''): number {
    const cells: Map<number, Value> = parseHexText(text, this.addrWidth, this.dataWidth);
    this.memory.clear();
    cells.forEach((value: Value, address: number) => {
      this.memory.write(address, value);
    });
    this.dirtyFlag = true;
    this.source = sourceName;
    return cells.size;
  }

  /** Parses and writes one word to a live address. */
  writeWord(address: number, text: string): Value {
    this.requireAddress(address);
    const value: Value = parseHexWord(text, this.dataWidth);
    this.memory.write(address, value);
    this.dirtyFlag = true;
    this.cursor = address;
    return value;
  }

  writeWordValue(address: number, value: Value): void {
    this.requireAddress(address);
    if (value.width() !== this.dataWidth) {
      throw new Error('Value width ' + value.width() + ' does not match data width ' + this.dataWidth);
    }
    this.memory.write(address, value);
    this.dirtyFlag = true;
    this.cursor = address;
  }

  clear(): void {
    this.memory.clear();
    this.dirtyFlag = true;
  }

  /** Moves the editor cursor to an address token; returns the address. */
  jumpTo(text: string): number {
    const address: number = this.addressFromText(text);
    this.cursor = address;
    return address;
  }

  goToAddress(address: number): void {
    this.requireAddress(address);
    this.cursor = address;
  }

  /** Serializes the full memory. Supports v2.0 raw and v3.0 addressed. */
  exportHex(format: string = HEX_FORMAT_V2_RAW): string {
    if (this.depth > MAX_EXPORT_WORDS) {
      throw new Error('Memory too large to export in one HEX file (' + this.depth +
        ' words, limit ' + MAX_EXPORT_WORDS + ')');
    }
    if (format === HEX_FORMAT_V2_RAW) {
      const words: string[] = new Array<string>(this.depth);
      for (let address: number = 0; address < this.depth; address++) {
        words[address] = this.wordText(address);
      }
      const out: string[] = ['v2.0 raw'];
      this.appendLines(out, words, '');
      return out.join('\n') + '\n';
    }
    if (format === HEX_FORMAT_V3_ADDRESSED) {
      const addressDigits: number = Math.max(2, Math.ceil(this.addrWidth / 4));
      const out: string[] = ['v3.0 hex words addressed'];
      let lineWords: string[] = [];
      let lineAddr: number = 0;
      for (let address: number = 0; address < this.depth; address++) {
        if (lineWords.length === 0) {
          lineAddr = address;
        }
        lineWords.push(this.wordText(address));
        if (lineWords.length === WORDS_PER_LINE) {
          out.push(padLeft(lineAddr.toString(16), addressDigits, '0') + ': ' + lineWords.join(' '));
          lineWords = [];
        }
      }
      if (lineWords.length > 0) {
        out.push(padLeft(lineAddr.toString(16), addressDigits, '0') + ': ' + lineWords.join(' '));
      }
      return out.join('\n') + '\n';
    }
    throw new Error('Unsupported HEX export format: ' + format);
  }

  private appendLines(out: string[], words: string[], prefix: string): void {
    for (let i: number = 0; i < words.length; i += WORDS_PER_LINE) {
      const end: number = Math.min(words.length, i + WORDS_PER_LINE);
      const chunk: string[] = words.slice(i, end);
      out.push(prefix + chunk.join(' '));
    }
  }
}
