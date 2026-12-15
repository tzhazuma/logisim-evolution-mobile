/**
 * HarmonyOS GIF export helper for circuit canvases.
 *
 * Pixels are read from the caller's OffscreenCanvas (via getImageData, with a
 * PixelMap fallback) and encoded by the pure-TypeScript CircGifEncoder, so no
 * native GIF capability is required. Single-frame and animated outputs are
 * written through the system save picker.
 */

import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { CircBinaryExporter } from './CircDocumentExport';
import {
  CircGifEncoder,
  GIF_DEFAULT_DELAY_CENTIS,
  GIF_DEFAULT_LOOP_COUNT,
  GIF_MAX_FRAMES
} from './GifCircuitEncoder';

const GIF_SUFFIX: string = '.gif';
const DEFAULT_GIF_NAME: string = 'circuit.gif';
const GIF_SUFFIX_CHOICES: string[] = ['GIF 图片 (.gif)|.gif'];

export class CircGifExporter {
  /** Builds a safe "<circuit name>.gif" file name from a circuit name. */
  static fileName(name: string): string {
    return CircBinaryExporter.fileName(name, GIF_SUFFIX, DEFAULT_GIF_NAME);
  }

  /**
   * Reads an RGBA_8888 frame from the offscreen canvas. Uses getImageData when
   * available and falls back to reading a PixelMap into a buffer.
   */
  static async captureFrame(ctx: OffscreenCanvasRenderingContext2D, width: number,
    height: number): Promise<Uint8Array> {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      throw new Error('画布尺寸无效');
    }
    const expected: number = width * height * 4;
    try {
      const imageData: ImageData = ctx.getImageData(0, 0, width, height);
      const source: Uint8ClampedArray = imageData.data;
      if (source.length === expected) {
        const rgba: Uint8Array = new Uint8Array(expected);
        for (let i: number = 0; i < expected; i++) {
          rgba[i] = source[i] & 0xFF;
        }
        return rgba;
      }
    } catch (err) {
      // Fall through to the PixelMap path below.
    }
    let pixelMap: image.PixelMap | null = null;
    try {
      pixelMap = ctx.getPixelMap(0, 0, width, height);
      const buffer: ArrayBuffer = new ArrayBuffer(expected);
      await pixelMap.readPixelsToBuffer(buffer);
      return new Uint8Array(buffer);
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

  /** Encodes the offscreen canvas as a single-frame GIF89a. */
  static async encodeCanvas(ctx: OffscreenCanvasRenderingContext2D, width: number,
    height: number, delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Promise<Uint8Array> {
    const rgba: Uint8Array = await CircGifExporter.captureFrame(ctx, width, height);
    return CircGifEncoder.encode(width, height, rgba, delayCentis, loopCount);
  }

  /**
   * Encodes several RGBA_8888 frames captured from canvases of the same size as
   * an animated (or, for one frame, static) GIF89a.
   */
  static encodeFrames(width: number, height: number, frames: Uint8Array[],
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Uint8Array {
    if (frames === null || frames === undefined || frames.length === 0) {
      throw new Error('至少需要一帧 GIF 图像');
    }
    if (frames.length > GIF_MAX_FRAMES) {
      throw new Error('GIF 帧数过多');
    }
    return CircGifEncoder.encodeFrames(width, height, frames, delayCentis, loopCount);
  }

  /**
   * Encodes pre-captured RGBA_8888 frames as an animated GIF and writes the
   * bytes through the system save picker. Resolves to the written URI, or null
   * when the user cancelled the picker.
   */
  static async saveFrames(context: common.Context, width: number, height: number,
    frames: Uint8Array[], suggestedName: string,
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Promise<string | null> {
    const bytes: Uint8Array = CircGifExporter.encodeFrames(width, height, frames,
      delayCentis, loopCount);
    return CircGifExporter.saveEncoded(context, bytes, suggestedName);
  }

  /** Writes already encoded GIF bytes through the system save picker. */
  static async saveEncoded(context: common.Context, bytes: Uint8Array,
    suggestedName: string): Promise<string | null> {
    return CircBinaryExporter.saveBytes(context, bytes, suggestedName, GIF_SUFFIX,
      DEFAULT_GIF_NAME, GIF_SUFFIX_CHOICES);
  }

  /**
   * Encodes the offscreen canvas as GIF, asks the user where to save it and
   * writes the bytes there. Resolves to the written URI, or null when the user
   * cancelled the picker.
   */
  static async saveCanvas(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string,
    delayCentis: number = GIF_DEFAULT_DELAY_CENTIS,
    loopCount: number = GIF_DEFAULT_LOOP_COUNT): Promise<string | null> {
    const bytes: Uint8Array = await CircGifExporter.encodeCanvas(ctx, width, height,
      delayCentis, loopCount);
    return CircGifExporter.saveEncoded(context, bytes, suggestedName);
  }
}
