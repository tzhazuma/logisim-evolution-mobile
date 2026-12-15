/**
 * Pure TypeScript helpers for batch export: file name sanitizing and a
 * deterministic ZIP writer (STORE method, fixed 1980-01-01 timestamps, UTF-8
 * names). No platform APIs are used so these helpers are unit-testable.
 */

export class CircBatchZipEntry {
  name: string;
  data: Uint8Array;

  constructor(name: string, data: Uint8Array) {
    this.name = name;
    this.data = data;
  }
}

function buildCrcTable(): number[] {
  const table: number[] = [];
  for (let n: number = 0; n < 256; n++) {
    let c: number = n;
    for (let k: number = 0; k < 8; k++) {
      c = (c & 1) !== 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table.push(c >>> 0);
  }
  return table;
}

const CIRC_CRC_TABLE: number[] = buildCrcTable();

function crc32(data: Uint8Array): number {
  let crc: number = 0xFFFFFFFF;
  for (let i: number = 0; i < data.length; i++) {
    crc = CIRC_CRC_TABLE[(crc ^ data[i]) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) >>> 0;
}

function utf8Bytes(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i: number = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
        i++;
      }
    }
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
    } else {
      bytes.push(0xF0 | (code >> 18), 0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
    }
  }
  const result: Uint8Array = new Uint8Array(bytes.length);
  for (let i: number = 0; i < bytes.length; i++) {
    result[i] = bytes[i] & 0xFF;
  }
  return result;
}

class ZipByteBuilder {
  private bytes: number[] = [];

  length(): number {
    return this.bytes.length;
  }

  writeByte(value: number): void {
    this.bytes.push(value & 0xFF);
  }

  writeU16(value: number): void {
    this.bytes.push(value & 0xFF);
    this.bytes.push((value >>> 8) & 0xFF);
  }

  writeU32(value: number): void {
    this.bytes.push(value & 0xFF);
    this.bytes.push((value >>> 8) & 0xFF);
    this.bytes.push((value >>> 16) & 0xFF);
    this.bytes.push((value >>> 24) & 0xFF);
  }

  writeBytes(values: Uint8Array): void {
    for (let i: number = 0; i < values.length; i++) {
      this.bytes.push(values[i] & 0xFF);
    }
  }

  toUint8Array(): Uint8Array {
    const result: Uint8Array = new Uint8Array(this.bytes.length);
    for (let i: number = 0; i < this.bytes.length; i++) {
      result[i] = this.bytes[i] & 0xFF;
    }
    return result;
  }
}

/** Sanitizes a file name, keeping ASCII letters, digits, '-', '_' and '.'. */
export function circSanitizeFileName(name: string, fallback: string): string {
  const source: string = name === null || name === undefined ? '' : name.trim();
  let result: string = '';
  for (let i: number = 0; i < source.length && result.length < 64; i++) {
    const ch: string = source.charAt(i);
    const code: number = ch.charCodeAt(0);
    const allowed: boolean = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) || ch === '-' || ch === '_' || ch === '.';
    result += allowed ? ch : '_';
  }
  if (result.length === 0 || result === '.' || result === '..') {
    return fallback.length > 0 ? fallback : 'circuit';
  }
  return result;
}

/** Makes a list of file names unique by appending "-2", "-3", ... before extensions. */
export function circUniqueFileNames(requested: string[], fallback: string): string[] {
  const used: Set<string> = new Set<string>();
  const result: string[] = [];
  for (let i: number = 0; i < requested.length; i++) {
    const sanitized: string = circSanitizeFileName(requested[i], fallback);
    const dot: number = sanitized.lastIndexOf('.');
    const base: string = dot > 0 ? sanitized.substring(0, dot) : sanitized;
    const suffix: string = dot > 0 ? sanitized.substring(dot) : '';
    let candidate: string = sanitized;
    let counter: number = 1;
    while (used.has(candidate)) {
      counter++;
      candidate = base + '-' + String(counter) + suffix;
    }
    used.add(candidate);
    result.push(candidate);
  }
  return result;
}

/**
 * Builds a STORE-style ZIP archive. Entry order is preserved, duplicate names
 * are made unique and all timestamps are fixed for deterministic output.
 */
export function buildStoredZip(entries: CircBatchZipEntry[]): Uint8Array {
  const requested: string[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    requested.push(entries[i].name);
  }
  const names: string[] = circUniqueFileNames(requested, 'file');
  const out: ZipByteBuilder = new ZipByteBuilder();
  const offsets: number[] = [];
  const crcs: number[] = [];
  const sizes: number[] = [];
  const nameBytes: Uint8Array[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    const data: Uint8Array = entries[i].data;
    const encodedName: Uint8Array = utf8Bytes(names[i]);
    const crc: number = crc32(data);
    offsets.push(out.length());
    crcs.push(crc);
    sizes.push(data.length);
    nameBytes.push(encodedName);
    out.writeU32(0x04034B50);
    out.writeU16(20);
    out.writeU16(0x0800);
    out.writeU16(0);
    out.writeU16(0);
    out.writeU16(0x0021);
    out.writeU32(crc);
    out.writeU32(data.length);
    out.writeU32(data.length);
    out.writeU16(encodedName.length);
    out.writeU16(0);
    out.writeBytes(encodedName);
    out.writeBytes(data);
  }
  const centralOffset: number = out.length();
  for (let i: number = 0; i < entries.length; i++) {
    out.writeU32(0x02014B50);
    out.writeU16(20);
    out.writeU16(20);
    out.writeU16(0x0800);
    out.writeU16(0);
    out.writeU16(0);
    out.writeU16(0x0021);
    out.writeU32(crcs[i]);
    out.writeU32(sizes[i]);
    out.writeU32(sizes[i]);
    out.writeU16(nameBytes[i].length);
    out.writeU16(0);
    out.writeU16(0);
    out.writeU16(0);
    out.writeU16(0);
    out.writeU32(0);
    out.writeU32(offsets[i]);
    out.writeBytes(nameBytes[i]);
  }
  const centralSize: number = out.length() - centralOffset;
  out.writeU32(0x06054B50);
  out.writeU16(0);
  out.writeU16(0);
  out.writeU16(entries.length);
  out.writeU16(entries.length);
  out.writeU32(centralSize);
  out.writeU32(centralOffset);
  out.writeU16(0);
  return out.toUint8Array();
}
