/**
 * HarmonyOS JPEG export helper for circuit canvases.
 *
 * The circuit is drawn by the caller onto an OffscreenCanvas. Its pixels are
 * taken either as a PixelMap encoded with ImagePacker ("image/jpeg") or, when
 * getPixelMap is unavailable, as a JPEG data URL. Bytes are validated for the
 * JPEG SOI/EOI markers before being written through the system save picker.
 */

import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { CircBinaryExporter } from './CircDocumentExport';

const JPEG_SUFFIX: string = '.jpg';
const DEFAULT_JPEG_NAME: string = 'circuit.jpg';
const JPEG_SUFFIX_CHOICES: string[] = ['JPEG 图片 (.jpg)|.jpg'];
const DEFAULT_JPEG_QUALITY: number = 90;
const MIN_JPEG_QUALITY: number = 1;
const MAX_JPEG_QUALITY: number = 100;

export class CircJpegExporter {
  /** Builds a safe "<circuit name>.jpg" file name from a circuit name. */
  static fileName(name: string): string {
    return CircBinaryExporter.fileName(name, JPEG_SUFFIX, DEFAULT_JPEG_NAME);
  }

  /** Clamps a JPEG quality value into the valid 1..100 range. */
  static clampQuality(quality: number): number {
    if (!Number.isFinite(quality)) {
      return DEFAULT_JPEG_QUALITY;
    }
    return Math.max(MIN_JPEG_QUALITY, Math.min(MAX_JPEG_QUALITY, Math.round(quality)));
  }

  /**
   * Encodes the offscreen canvas as JPEG bytes. Uses ImagePacker with a
   * PixelMap when available, falling back to the canvas JPEG data URL.
   */
  static async encodeCanvas(ctx: OffscreenCanvasRenderingContext2D, width: number,
    height: number, quality: number = DEFAULT_JPEG_QUALITY): Promise<Uint8Array> {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      throw new Error('画布尺寸无效');
    }
    let pixelMap: image.PixelMap | null = null;
    try {
      try {
        pixelMap = ctx.getPixelMap(0, 0, width, height);
      } catch (err) {
        pixelMap = null;
      }
      if (pixelMap !== null) {
        const encoded: Uint8Array = await CircJpegExporter.encodePixelMap(pixelMap, quality);
        return CircJpegExporter.requireValidJpeg(encoded);
      }
      const dataUrl: string = ctx.toDataURL('image/jpeg');
      if (dataUrl.indexOf('base64,') < 0) {
        throw new Error('离屏画布未生成 JPEG 数据');
      }
      const base64: string = dataUrl.substring(dataUrl.indexOf('base64,') + 7);
      const decoded: Uint8Array = new util.Base64Helper().decodeSync(base64);
      return CircJpegExporter.requireValidJpeg(decoded);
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

  /**
   * Encodes an existing PixelMap as JPEG bytes. The caller keeps ownership of
   * the PixelMap; only the temporary ImagePacker is released.
   */
  static async encodePixelMap(pixelMap: image.PixelMap, quality: number): Promise<Uint8Array> {
    if (pixelMap === null || pixelMap === undefined) {
      throw new Error('PixelMap 为空');
    }
    let packer: image.ImagePacker | null = null;
    try {
      packer = image.createImagePacker();
      const options: image.PackingOption = {
        format: 'image/jpeg',
        quality: CircJpegExporter.clampQuality(quality)
      };
      const encoded: ArrayBuffer = await packer.packToData(pixelMap, options);
      const bytes: Uint8Array = new Uint8Array(encoded);
      return CircJpegExporter.requireValidJpeg(bytes);
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (err) {
          // Pixel data is already encoded; release failure is ignored.
        }
      }
    }
  }

  /** Validates that bytes start with FF D8 (SOI) and end with FF D9 (EOI). */
  static requireValidJpeg(bytes: Uint8Array): Uint8Array {
    if (bytes === null || bytes === undefined || bytes.length < 4) {
      throw new Error('JPEG 编码结果为空');
    }
    if (bytes[0] !== 0xFF || bytes[1] !== 0xD8) {
      throw new Error('JPEG 编码结果缺少 SOI 标记');
    }
    if (bytes[bytes.length - 2] !== 0xFF || bytes[bytes.length - 1] !== 0xD9) {
      throw new Error('JPEG 编码结果缺少 EOI 标记');
    }
    return bytes;
  }

  /**
   * Encodes the offscreen canvas as JPEG, asks the user where to save it and
   * writes the bytes there. Resolves to the written URI, or null when the user
   * cancelled the picker.
   */
  static async saveCanvas(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string,
    quality: number = DEFAULT_JPEG_QUALITY): Promise<string | null> {
    const bytes: Uint8Array = await CircJpegExporter.encodeCanvas(ctx, width, height, quality);
    return CircBinaryExporter.saveBytes(context, bytes, suggestedName, JPEG_SUFFIX,
      DEFAULT_JPEG_NAME, JPEG_SUFFIX_CHOICES);
  }
}
