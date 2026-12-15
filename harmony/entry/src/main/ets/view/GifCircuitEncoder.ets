/**
 * Pure TypeScript GIF89a encoder (palette quantization + GIF LZW).
 *
 * No platform or ArkUI APIs are used, so the encoder can run in any JS runtime
 * and is unit-testable. Input frames are RGBA_8888 byte arrays (four bytes per
 * pixel, matching Canvas ImageData / PixelMap RGBA_8888). Pixels are flattened
 * onto white, mapped to a deterministic palette (exact colors when at most 256
 * are present, otherwise weighted median-cut across all frames) and encoded
 * as a single-frame or animated (Netscape loop extension) GIF89a.
 */

export const GIF_DEFAULT_DELAY_CENTIS: number = 50;
export const GIF_DEFAULT_LOOP_COUNT: number = 0;
export const GIF_MAX_DIMENSION: number = 65535;
export const GIF_MAX_PIXELS: number = 16000000;
export const GIF_MAX_FRAMES: number = 240;
const GIF_MAX_PALETTE: number = 256;
const GIF_MAX_LZW_CODES: number = 4096;
const GIF_WHITE: number = 0xFFFFFF;

export class GifColorEntry {
  color: number;
  count: number;

  constructor(color: number, count: number) {
    this.color = color;
    this.count = count;
  }

  channel(channel: number): number {
    if (channel === 0) {
      return (this.color >> 16) & 0xFF;
    }
    if (channel === 1) {
      return (this.color >> 8) & 0xFF;
    }
    return this.color & 0xFF;
  }
}

export class GifColorBox {
  entries: GifColorEntry[];

  constructor(entries: GifColorEntry[]) {
    this.entries = entries;
  }

  channelRange(channel: number): number {
    let min: number = 255;
    let max: number = 0;
    for (let i: number = 0; i < this.entries.length; i++) {
      const value: number = this.entries[i].channel(channel);
      if (value < min) {
        min = value;
      }
      if (value > max) {
        max = value;
      }
    }
    return max - min;
  }

  maxRange(): number {
    return Math.max(this.channelRange(0), Math.max(this.channelRange(1), this.channelRange(2)));
  }

  dominantChannel(): number {
    const r: number = this.channelRange(0);
    const g: number = this.channelRange(1);
    const b: number = this.channelRange(2);
    if (r >= g && r >= b) {
      return 0;
    }
    if (g >= b) {
      return 1;
    }
    return 2;
  }

  weightedSplit(): number {
    let total: number = 0;
    for (let i: number = 0; i < this.entries.length; i++) {
      total += this.entries[i].count;
    }
    const half: number = Math.floor(total / 2);
    let cumulative: number = 0;
    let split: number = 0;
    for (let i: number = 0; i < this.entries.length - 1; i++) {
      cumulative += this.entries[i].count;
      split = i;
      if (cumulative >= half) {
        break;
      }
    }
    if (split < 0) {
      split = 0;
    }
    if (split > this.entries.length - 2) {
      split = this.entries.length - 2;
    }
    return split;
  }

  averageColor(): number {
    let total: number = 0;
    let r: number = 0;
    let g: number = 0;
    let b: number = 0;
    for (let i: number = 0; i < this.entries.length; i++) {
      const entry: GifColorEntry = this.entries[i];
      total += entry.count;
      r += ((entry.color >> 16) & 0xFF) * entry.count;
      g += ((entry.color >> 8) & 0xFF) * entry.count;
      b += (entry.color & 0xFF) * entry.count;
    }
    if (total === 0) {
      return 0;
    }
    const avgR: number = Math.min(255, Math.floor((r + total / 2) / total));
    const avgG: number = Math.min(255, Math.floor((g + total / 2) / total));
    const avgB: number = Math.min(255, Math.floor((b + total / 2) / total));
    return (avgR << 16) | (avgG << 8) | avgB;
  }
}

class GifPalette {
  colors: number[];
  tableSize: number;
  bits: number;

  constructor(colors: number[]) {
    this.colors = colors;
    let size: number = 2;
    while (size < colors.length) {
      size <<= 1;
    }
    this.tableSize = Math.min(256, size);
    let b: number = 1;
    while ((1 << b) < this.tableSize) {
      b++;
    }
    this.bits = Math.max(1, b);
  }

  nearestIndex(rgb: number): number {
    const r: number = (rgb >> 16) & 0xFF;
    const g: number = (rgb >> 8) & 0xFF;
    const b: number = rgb & 0xFF;
    let best: number = 0;
    let bestDistance: number = Number.MAX_VALUE;
    for (let i: number = 0; i < this.colors.length; i++) {
      const c: number = this.colors[i];
      const dr: number = r - ((c >> 16) & 0xFF);
      const dg: number = g - ((c >> 8) & 0xFF);
      const db: number = b - (c & 0xFF);
      const distance: number = dr * dr + dg * dg + db * db;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    return best;
  }
}

class GifByteSink {
  private data: number[] = [];

  writeByte(value: number): void {
    this.data.push(value & 0xFF);
  }

  writeU16(value: number): void {
    this.data.push(value & 0xFF);
    this.data.push((value >> 8) & 0xFF);
  }

  writeAscii(text: string): void {
    for (let i: number = 0; i < text.length; i++) {
      this.data.push(text.charCodeAt(i) & 0xFF);
    }
  }

  writeBlock(values: number[]): void {
    for (let i: number = 0; i < values.length; i++) {
      this.data.push(values[i] & 0xFF);
    }
  }

  length(): number {
    return this.data.length;
  }

  toUint8Array(): Uint8Array {
    const result: Uint8Array = new Uint8Array(this.data.length);
    for (let i: number = 0; i < this.data.length; i++) {
      result[i] = this.data[i] & 0xFF;
    }
    return result;
  }
}

class GifBitPacker {
  private bytes: number[] = [];
  private buffer: number = 0;
  private bitCount: number = 0;

  write(code: number, size: number): void {
    this.buffer |= (code & ((1 << size) - 1)) << this.bitCount;
    this.bitCount += size;
    while (this.bitCount >= 8) {
      this.bytes.push(this.buffer & 0xFF);
      this.buffer = this.buffer >>> 8;
      this.bitCount -= 8;
    }
  }

  finish(): number[] {
    if (this.bitCount > 0) {
      this.bytes.push(this.buffer & 0xFF);
      this.buffer = 0;
      this.bitCount = 0;
    }
    return this.bytes;
  }
}

export class CircGifEncoder {
  /** Encodes one RGBA frame as a static GIF89a. */
  static encode(width: number, height: number, rgba: Uint8Array,
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Uint8Array {
    if (rgba === null || rgba === undefined) {
      throw new Error('GIF 像素数据为空');
    }
    return CircGifEncoder.encodeFrames(width, height, [rgba], delayCentis, loopCount);
  }

  /**
   * Encodes one or more equally sized RGBA_8888 frames as a GIF89a. One frame
   * yields a static image; multiple frames yield an animated GIF with the
   * Netscape 2.0 loop extension and a graphic control extension per frame.
   * {@code delayCentis} is the per-frame delay in 1/100 s.
   */
  static encodeFrames(width: number, height: number, frames: Uint8Array[],
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Uint8Array {
    CircGifEncoder.validateDimensions(width, height);
    if (frames === null || frames === undefined || frames.length === 0) {
      throw new Error('至少需要一帧 GIF 图像');
    }
    if (frames.length > GIF_MAX_FRAMES) {
      throw new Error('GIF 帧数过多');
    }
    const pixelCount: number = width * height;
    const expectedBytes: number = pixelCount * 4;
    for (let i: number = 0; i < frames.length; i++) {
      const frame: Uint8Array = frames[i];
      if (frame === null || frame === undefined || frame.length !== expectedBytes) {
        throw new Error('GIF 帧像素数量与尺寸不匹配');
      }
    }
    const delay: number = CircGifEncoder.clampU16(delayCentis);
    const loop: number = Math.max(0, Math.min(65535, Math.trunc(loopCount)));

    const histogram: Map<number, number> = new Map<number, number>();
    const rgbFrames: Uint32Array[] = [];
    for (let f: number = 0; f < frames.length; f++) {
      const source: Uint8Array = frames[f];
      const rgb: Uint32Array = new Uint32Array(pixelCount);
      for (let i: number = 0; i < pixelCount; i++) {
        const offset: number = i * 4;
        const color: number = CircGifEncoder.flattenRgba(source[offset], source[offset + 1],
          source[offset + 2], source[offset + 3]);
        rgb[i] = color;
        const previous: number | undefined = histogram.get(color);
        histogram.set(color, previous === undefined ? 1 : previous + 1);
      }
      rgbFrames.push(rgb);
    }

    const palette: GifPalette = CircGifEncoder.buildPalette(histogram);
    const indexByColor: Map<number, number> = new Map<number, number>();
    histogram.forEach((_count: number, color: number): void => {
      indexByColor.set(color, palette.nearestIndex(color));
    });

    const out: GifByteSink = new GifByteSink();
    out.writeAscii('GIF89a');
    out.writeU16(width);
    out.writeU16(height);
    out.writeByte(0x80 | 0x70 | (palette.bits - 1));
    out.writeByte(0x00);
    out.writeByte(0x00);
    for (let i: number = 0; i < palette.tableSize; i++) {
      const color: number = i < palette.colors.length ? palette.colors[i] : 0;
      out.writeByte((color >> 16) & 0xFF);
      out.writeByte((color >> 8) & 0xFF);
      out.writeByte(color & 0xFF);
    }

    const animated: boolean = frames.length > 1;
    if (animated) {
      out.writeByte(0x21);
      out.writeByte(0xFF);
      out.writeByte(0x0B);
      out.writeAscii('NETSCAPE2.0');
      out.writeByte(0x03);
      out.writeByte(0x01);
      out.writeU16(loop);
      out.writeByte(0x00);
    }

    const minCodeSize: number = Math.max(2, palette.bits);
    for (let f: number = 0; f < rgbFrames.length; f++) {
      if (animated) {
        out.writeByte(0x21);
        out.writeByte(0xF9);
        out.writeByte(0x04);
        out.writeByte(0x04);
        out.writeU16(delay);
        out.writeByte(0x00);
        out.writeByte(0x00);
      }
      out.writeByte(0x2C);
      out.writeU16(0);
      out.writeU16(0);
      out.writeU16(width);
      out.writeU16(height);
      out.writeByte(0x00);

      const rgb: Uint32Array = rgbFrames[f];
      const indices: Uint8Array = new Uint8Array(pixelCount);
      for (let i: number = 0; i < pixelCount; i++) {
        const index: number | undefined = indexByColor.get(rgb[i]);
        indices[i] = index === undefined ? 0 : index;
      }
      CircGifEncoder.writeLzwImageData(out, indices, minCodeSize);
    }
    out.writeByte(0x3B);
    return out.toUint8Array();
  }

  private static validateDimensions(width: number, height: number): void {
    if (!Number.isFinite(width) || !Number.isFinite(height) ||
      width <= 0 || height <= 0 || Math.trunc(width) !== width || Math.trunc(height) !== height) {
      throw new Error('GIF 尺寸必须为正整数');
    }
    if (width > GIF_MAX_DIMENSION || height > GIF_MAX_DIMENSION) {
      throw new Error('GIF 尺寸超过 65535 像素');
    }
    if (width * height > GIF_MAX_PIXELS) {
      throw new Error('GIF 帧像素数超过限制');
    }
  }

  private static clampU16(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    return Math.max(0, Math.min(65535, Math.trunc(value)));
  }

  private static flattenRgba(r: number, g: number, b: number, a: number): number {
    if (a >= 255) {
      return ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);
    }
    if (a <= 0) {
      return GIF_WHITE;
    }
    const nr: number = Math.floor((r * a + 255 * (255 - a) + 127) / 255);
    const ng: number = Math.floor((g * a + 255 * (255 - a) + 127) / 255);
    const nb: number = Math.floor((b * a + 255 * (255 - a) + 127) / 255);
    return (Math.min(255, nr) << 16) | (Math.min(255, ng) << 8) | Math.min(255, nb);
  }

  private static buildPalette(histogram: Map<number, number>): GifPalette {
    const unique: number[] = [];
    histogram.forEach((_count: number, color: number): void => {
      unique.push(color);
    });
    unique.sort((a: number, b: number): number => a - b);
    if (unique.length <= GIF_MAX_PALETTE) {
      return new GifPalette(unique);
    }

    const entries: GifColorEntry[] = [];
    for (let i: number = 0; i < unique.length; i++) {
      const count: number | undefined = histogram.get(unique[i]);
      entries.push(new GifColorEntry(unique[i], count === undefined ? 0 : count));
    }
    const boxes: GifColorBox[] = [new GifColorBox(entries)];
    while (boxes.length < GIF_MAX_PALETTE) {
      let targetIndex: number = -1;
      let bestRange: number = 0;
      let bestSize: number = 0;
      for (let i: number = 0; i < boxes.length; i++) {
        const box: GifColorBox = boxes[i];
        if (box.entries.length <= 1) {
          continue;
        }
        const range: number = box.maxRange();
        if (range > bestRange ||
          (range === bestRange && range > 0 && box.entries.length > bestSize)) {
          targetIndex = i;
          bestRange = range;
          bestSize = box.entries.length;
        }
      }
      if (targetIndex < 0 || bestRange === 0) {
        break;
      }
      const box: GifColorBox = boxes[targetIndex];
      const channel: number = box.dominantChannel();
      box.entries.sort((a: GifColorEntry, b: GifColorEntry): number => {
        const diff: number = a.channel(channel) - b.channel(channel);
        return diff !== 0 ? diff : (a.color - b.color);
      });
      const split: number = box.weightedSplit();
      const left: GifColorEntry[] = box.entries.slice(0, split + 1);
      const right: GifColorEntry[] = box.entries.slice(split + 1);
      boxes.splice(targetIndex, 1);
      boxes.push(new GifColorBox(left));
      boxes.push(new GifColorBox(right));
    }
    const colors: number[] = [];
    for (let i: number = 0; i < boxes.length; i++) {
      colors.push(boxes[i].averageColor());
    }
    return new GifPalette(colors);
  }

  private static writeLzwImageData(out: GifByteSink, indices: Uint8Array,
    minCodeSize: number): void {
    out.writeByte(minCodeSize);
    const clearCode: number = 1 << minCodeSize;
    const eoiCode: number = clearCode + 1;
    let nextCode: number = eoiCode + 1;
    let codeSize: number = minCodeSize + 1;
    const dictionary: Map<number, number> = new Map<number, number>();

    const bits: GifBitPacker = new GifBitPacker();
    bits.write(clearCode, codeSize);
    let prefix: number = indices[0] & 0xFF;
    for (let i: number = 1; i < indices.length; i++) {
      const k: number = indices[i] & 0xFF;
      const key: number = (prefix << 8) | k;
      const found: number | undefined = dictionary.get(key);
      if (found !== undefined) {
        prefix = found;
        continue;
      }
      bits.write(prefix, codeSize);
      if (nextCode < GIF_MAX_LZW_CODES) {
        dictionary.set(key, nextCode);
        nextCode++;
        if (nextCode > (1 << codeSize) && codeSize < 12) {
          codeSize++;
        }
      } else {
        bits.write(clearCode, codeSize);
        dictionary.clear();
        nextCode = eoiCode + 1;
        codeSize = minCodeSize + 1;
      }
      prefix = k;
    }
    bits.write(prefix, codeSize);
    bits.write(eoiCode, codeSize);
    const packed: number[] = bits.finish();
    for (let offset: number = 0; offset < packed.length; offset += 255) {
      const length: number = Math.min(255, packed.length - offset);
      out.writeByte(length);
      for (let i: number = 0; i < length; i++) {
        out.writeByte(packed[offset + i]);
      }
    }
    out.writeByte(0x00);
  }
}
