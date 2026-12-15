/**
 * HarmonyOS batch export helper for circuit frames.
 *
 * Callers render circuits/frames into RGBA_8888 byte arrays (for example via
 * CircGifExporter.captureFrame or the existing circuit renderer) and pass them
 * as CircBatchFrame entries. The helper encodes every frame as JPEG (through
 * ImageKit) or GIF (through the pure CircGifEncoder), makes names unique, and
 * can write the results to a sandbox directory or pack them into a ZIP archive
 * that is saved through the system save picker.
 */

import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { CircBinaryExporter } from './CircDocumentExport';
import { CircGifEncoder, GIF_DEFAULT_DELAY_CENTIS, GIF_DEFAULT_LOOP_COUNT } from './GifCircuitEncoder';
import { CircJpegExporter } from './JpegCircuitExporter';
import {
  CircBatchZipEntry,
  buildStoredZip,
  circSanitizeFileName,
  circUniqueFileNames
} from './CircBatchZip';

const ZIP_SUFFIX: string = '.zip';
const DEFAULT_ZIP_NAME: string = 'circuits.zip';
const ZIP_SUFFIX_CHOICES: string[] = ['ZIP 压缩包 (.zip)|.zip'];

export enum CircBatchFormat {
  JPEG = 0,
  GIF = 1
}

/** One rendered RGBA_8888 frame to include in a batch export. */
export class CircBatchFrame {
  name: string;
  width: number;
  height: number;
  rgba: Uint8Array;

  constructor(name: string, width: number, height: number, rgba: Uint8Array) {
    this.name = name;
    this.width = width;
    this.height = height;
    this.rgba = rgba;
  }
}

/** One encoded export file ready to write or pack. */
export class CircBatchItem {
  name: string;
  data: Uint8Array;

  constructor(name: string, data: Uint8Array) {
    this.name = name;
    this.data = data;
  }
}

export class CircBatchExporter {
  /** Builds a safe ".zip" file name for a batch export. */
  static zipFileName(name: string): string {
    return CircBinaryExporter.fileName(name, ZIP_SUFFIX, DEFAULT_ZIP_NAME);
  }

  /** Encodes every frame as a single static GIF89a. Synchronous and pure TS. */
  static encodeGifFrames(frames: CircBatchFrame[],
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): CircBatchItem[] {
    if (frames === null || frames === undefined) {
      throw new Error('批量导出的帧为空');
    }
    const requested: string[] = [];
    for (let i: number = 0; i < frames.length; i++) {
      requested.push(CircBatchExporter.withExtension(frames[i].name, '.gif'));
    }
    const names: string[] = circUniqueFileNames(requested, 'circuit.gif');
    const items: CircBatchItem[] = [];
    for (let i: number = 0; i < frames.length; i++) {
      const frame: CircBatchFrame = frames[i];
      const data: Uint8Array = CircGifEncoder.encode(frame.width, frame.height, frame.rgba,
        delayCentis, loopCount);
      items.push(new CircBatchItem(names[i], data));
    }
    return items;
  }

  /** Encodes every frame as JPEG through ImageKit. */
  static async encodeJpegFrames(frames: CircBatchFrame[],
    quality: number = 90): Promise<CircBatchItem[]> {
    if (frames === null || frames === undefined) {
      throw new Error('批量导出的帧为空');
    }
    const requested: string[] = [];
    for (let i: number = 0; i < frames.length; i++) {
      requested.push(CircBatchExporter.withExtension(frames[i].name, '.jpg'));
    }
    const names: string[] = circUniqueFileNames(requested, 'circuit.jpg');
    const items: CircBatchItem[] = [];
    for (let i: number = 0; i < frames.length; i++) {
      const frame: CircBatchFrame = frames[i];
      const bytes: Uint8Array = await CircBatchExporter.encodeJpegFrame(frame, quality);
      items.push(new CircBatchItem(names[i], bytes));
    }
    return items;
  }

  /** Encodes a single RGBA_8888 frame as JPEG using ImageKit. */
  static async encodeJpegFrame(frame: CircBatchFrame, quality: number): Promise<Uint8Array> {
    if (frame === null || frame === undefined) {
      throw new Error('帧数据为空');
    }
    if (!Number.isFinite(frame.width) || !Number.isFinite(frame.height) ||
      frame.width <= 0 || frame.height <= 0) {
      throw new Error('帧尺寸无效');
    }
    const expected: number = frame.width * frame.height * 4;
    if (frame.rgba === null || frame.rgba === undefined || frame.rgba.length !== expected) {
      throw new Error('帧像素数量与尺寸不匹配');
    }
    const buffer: ArrayBuffer = frame.rgba.buffer.slice(
      frame.rgba.byteOffset, frame.rgba.byteOffset + frame.rgba.byteLength);
    const size: image.Size = { width: frame.width, height: frame.height };
    const options: image.InitializationOptions = {
      size: size,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.OPAQUE,
      editable: false
    };
    let pixelMap: image.PixelMap | null = null;
    try {
      pixelMap = await image.createPixelMap(buffer, options);
      return await CircJpegExporter.encodePixelMap(pixelMap, quality);
    } finally {
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (err) {
          // Pixel data is no longer needed; release failure is ignored.
        }
      }
    }
  }

  /** Encodes frames in the requested format, returning named items in order. */
  static async encodeFrames(frames: CircBatchFrame[], format: CircBatchFormat,
    quality: number = 90, delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Promise<CircBatchItem[]> {
    if (format === CircBatchFormat.GIF) {
      return CircBatchExporter.encodeGifFrames(frames, delayCentis, loopCount);
    }
    if (format === CircBatchFormat.JPEG) {
      return await CircBatchExporter.encodeJpegFrames(frames, quality);
    }
    throw new Error('不支持的批量导出格式');
  }

  /** Packs encoded items into a deterministic STORE-style ZIP archive. */
  static buildZip(items: CircBatchItem[]): Uint8Array {
    if (items === null || items === undefined) {
      throw new Error('批量导出条目为空');
    }
    const entries: CircBatchZipEntry[] = [];
    for (let i: number = 0; i < items.length; i++) {
      entries.push(new CircBatchZipEntry(items[i].name, items[i].data));
    }
    return buildStoredZip(entries);
  }

  /**
   * Writes every item into a sandbox directory (created when needed) using
   * unique sanitized file names and returns the written paths.
   */
  static async writeDirectory(directory: string, items: CircBatchItem[]): Promise<string[]> {
    if (directory === null || directory === undefined || directory.length === 0) {
      throw new Error('导出目录为空');
    }
    if (items === null || items === undefined) {
      throw new Error('批量导出条目为空');
    }
    try {
      fileIo.mkdirSync(directory, true);
    } catch (err) {
      if (!fileIo.accessSync(directory)) {
        throw err as Error;
      }
    }
    const requested: string[] = [];
    for (let i: number = 0; i < items.length; i++) {
      requested.push(items[i].name);
    }
    const names: string[] = circUniqueFileNames(requested, 'circuit');
    const paths: string[] = [];
    for (let i: number = 0; i < items.length; i++) {
      const path: string = directory + '/' + names[i];
      await CircBinaryExporter.writePath(path, items[i].data);
      paths.push(path);
    }
    return paths;
  }

  /** Packs items into ZIP and saves it through the system save picker. */
  static async saveZip(context: common.Context, items: CircBatchItem[],
    suggestedName: string): Promise<string | null> {
    if (items === null || items === undefined || items.length === 0) {
      throw new Error('批量导出条目为空');
    }
    const zip: Uint8Array = CircBatchExporter.buildZip(items);
    return CircBinaryExporter.saveBytes(context, zip, suggestedName, ZIP_SUFFIX,
      DEFAULT_ZIP_NAME, ZIP_SUFFIX_CHOICES);
  }

  /** Builds a safe single file name for one item. */
  static fileName(name: string, fallback: string = 'circuit'): string {
    return circSanitizeFileName(name, fallback);
  }

  private static withExtension(name: string, extension: string): string {
    const source: string = name === null || name === undefined ? '' : name.trim();
    if (source.toLowerCase().endsWith(extension)) {
      return source;
    }
    return source + extension;
  }
}
