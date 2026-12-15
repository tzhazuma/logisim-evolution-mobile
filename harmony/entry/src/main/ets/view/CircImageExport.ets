/**
 * Logisim Mobile - PNG export helper for the circuit document view.
 *
 * The circuit is rendered into an OffscreenCanvas; the finished pixels are
 * obtained either as a PixelMap (getPixelMap) encoded with ImagePacker's
 * packToFile("image/png"), or, when getPixelMap is unavailable, as a PNG data
 * URL decoded from base64. The result is written to the content URI returned
 * by the system DocumentViewPicker, so no storage permission is required.
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';

const PNG_SUFFIX: string = '.png';
const DEFAULT_PNG_NAME: string = 'circuit.png';
const PNG_SUFFIX_CHOICES: string[] = ['PNG 图片 (.png)|.png'];
/** Picker reports a cancelled dialog as an unknown-error BusinessError. */
const PICKER_CANCELLED_CODE: number = 13900042;
const PNG_QUALITY: number = 100;

export class CircPngExporter {
  /** Builds a safe "<circuit name>.png" file name from a circuit name. */
  static fileName(name: string): string {
    let cleaned: string = name.trim();
    let safe: string = '';
    for (let i: number = 0; i < cleaned.length; i++) {
      const ch: string = cleaned.charAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' ||
        ch === '"' || ch === '<' || ch === '>' || ch === '|') {
        safe += '_';
      } else {
        safe += ch;
      }
    }
    safe = safe.replace(/\.+$/, '').trim();
    if (safe.length === 0) {
      return DEFAULT_PNG_NAME;
    }
    return safe.toLowerCase().endsWith(PNG_SUFFIX) ? safe : safe + PNG_SUFFIX;
  }

  /**
   * Encodes the offscreen canvas as PNG, asks the user where to save it and
   * writes the bytes there. Resolves to the written URI, or null when the
   * user cancelled the picker.
   */
  static async saveCanvas(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string): Promise<string | null> {
    let pixelMap: image.PixelMap | null = null;
    try {
      pixelMap = ctx.getPixelMap(0, 0, width, height);
    } catch (err) {
      pixelMap = null;
    }
    let dataUrl: string = '';
    if (pixelMap === null) {
      dataUrl = ctx.toDataURL('image/png');
      if (dataUrl.indexOf('base64,') < 0) {
        throw new Error('离屏画布未生成 PNG 数据');
      }
    }

    const uri: string | null = await CircPngExporter.pickPngUri(context, suggestedName);
    if (uri === null) {
      await CircPngExporter.releasePixelMap(pixelMap);
      return null;
    }

    let file: fileIo.File | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      if (pixelMap !== null) {
        packer = image.createImagePacker();
        const options: image.PackingOption = { format: 'image/png', quality: PNG_QUALITY };
        await packer.packToFile(pixelMap, file.fd, options);
      } else {
        const base64: string = dataUrl.substring(dataUrl.indexOf('base64,') + 7);
        const bytes: Uint8Array = new util.Base64Helper().decodeSync(base64);
        const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        await fileIo.write(file.fd, buffer);
      }
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (err) {
          // The encoded file is already complete; release failure is ignored.
        }
      }
      await CircPngExporter.releasePixelMap(pixelMap);
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (err) {
          // Content has been written; close failure cannot be acted on here.
        }
      }
    }
    return uri;
  }

  private static async pickPngUri(context: common.Context, suggestedName: string): Promise<string | null> {
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.newFileNames = [CircPngExporter.fileName(suggestedName)];
    options.fileSuffixChoices = PNG_SUFFIX_CHOICES;
    try {
      const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
      if (uris.length === 0) {
        return null;
      }
      return uris[0];
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === PICKER_CANCELLED_CODE) {
        return null;
      }
      const message: string = error.message !== undefined && error.message.length > 0 ?
        error.message : 'error code ' + String(error.code);
      throw new Error('选择保存位置失败：' + message);
    }
  }

  private static async releasePixelMap(pixelMap: image.PixelMap | null): Promise<void> {
    if (pixelMap === null) {
      return;
    }
    try {
      await pixelMap.release();
    } catch (err) {
      // Pixel data is no longer needed; release failure is ignored.
    }
  }
}
