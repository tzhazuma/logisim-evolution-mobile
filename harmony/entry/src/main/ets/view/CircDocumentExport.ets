/**
 * HarmonyOS export helpers for the circuit document panel.
 *
 * - CircPdfExporter encodes the offscreen canvas to JPEG and wraps it in a
 *   minimal single-page PDF (built by CircPdfBuilder), then writes it to a
 *   location chosen with the system DocumentViewPicker using a .pdf filter.
 * - CircPngSharer encodes the offscreen canvas to PNG in the app cache
 *   directory and opens the system share panel with its app file URI.
 *
 * All PixelMaps, image packers and file descriptors are released in finally
 * blocks so cancel and failure paths do not leak resources.
 */

import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { BusinessError, print } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { systemShare } from '@kit.ShareKit';
import { CircPngExporter } from './CircImageExport';
import {
  CircPdfBuilder,
  CircPdfBuildResult,
  CircPdfOptions
} from './CircPdfBuilder';

const PDF_SUFFIX: string = '.pdf';
const DEFAULT_PDF_NAME: string = 'circuit.pdf';
const PDF_SUFFIX_CHOICES: string[] = ['PDF 文档 (.pdf)|.pdf'];
const JPEG_QUALITY: number = 95;
const PNG_QUALITY: number = 100;
/** Picker reports a cancelled dialog as an unknown-error BusinessError. */
const PICKER_CANCELLED_CODE: number = 13900042;
const SHARE_DIR_NAME: string = 'circuit-share';

export class CircPdfExporter {
  /** Builds a safe "<circuit name>.pdf" file name from a circuit name. */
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
      return DEFAULT_PDF_NAME;
    }
    return safe.toLowerCase().endsWith(PDF_SUFFIX) ? safe : safe + PDF_SUFFIX;
  }

  /**
   * Renders the already-drawn offscreen canvas as a single-page PDF, asks the
   * user where to save it and writes the document there. Resolves to the
   * written URI, or null when the picker was cancelled.
   */
  static async saveCanvas(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string): Promise<string | null> {
    const jpeg: Uint8Array = await CircPdfExporter.encodeJpeg(ctx, width, height);
    const pdf: CircPdfBuildResult = CircPdfBuilder.buildJpegPdf(jpeg, width, height);
    const uri: string | null = await CircPdfExporter.pickPdfUri(context, suggestedName);
    if (uri === null) {
      return null;
    }
    const bytes: Uint8Array = pdf.bytes;
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, buffer);
    } finally {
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

  static async encodeJpeg(ctx: OffscreenCanvasRenderingContext2D, width: number,
    height: number): Promise<Uint8Array> {
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      try {
        pixelMap = ctx.getPixelMap(0, 0, width, height);
      } catch (err) {
        pixelMap = null;
      }
      if (pixelMap !== null) {
        packer = image.createImagePacker();
        const options: image.PackingOption = { format: 'image/jpeg', quality: JPEG_QUALITY };
        const encoded: ArrayBuffer = await packer.packToData(pixelMap, options);
        return new Uint8Array(encoded);
      }
      const dataUrl: string = ctx.toDataURL('image/jpeg');
      if (dataUrl.indexOf('base64,') < 0) {
        throw new Error('离屏画布未生成 JPEG 数据');
      }
      const base64: string = dataUrl.substring(dataUrl.indexOf('base64,') + 7);
      return new util.Base64Helper().decodeSync(base64);
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (err) {
          // Pixel data is already encoded; release failure is ignored.
        }
      }
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (err) {
          // Pixel data is no longer needed; release failure is ignored.
        }
      }
    }
  }

  static async pickPdfUri(context: common.Context, suggestedName: string): Promise<string | null> {
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.newFileNames = [CircPdfExporter.fileName(suggestedName)];
    options.fileSuffixChoices = PDF_SUFFIX_CHOICES;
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
      throw new Error('选择 PDF 保存位置失败：' + message);
    }
  }
}

export interface PrintedPdfFile {
  path: string;
  displayName: string;
}

export class CircPdfPrinter {
  private static readonly PRINT_DIR_NAME: string = 'circuit-print';

  /**
   * Renders the offscreen circuit canvas to a single-page print-ready PDF with
   * the chosen paper/orientation/scale options and stores it in the app cache.
   */
  static async buildPrintPdf(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string,
    options: CircPdfOptions): Promise<PrintedPdfFile> {
    const jpeg: Uint8Array = await CircPdfExporter.encodeJpeg(ctx, width, height);
    const pdf: CircPdfBuildResult = CircPdfBuilder.buildJpegPdfWithOptions(jpeg, width, height,
      options);
    const dir: string = context.cacheDir + '/' + CircPdfPrinter.PRINT_DIR_NAME;
    CircPdfPrinter.ensureDir(dir);
    CircPdfPrinter.cleanupDir(dir);
    const displayName: string = CircPdfExporter.fileName(suggestedName);
    const path: string = dir + '/print-' + String(Date.now()) + '-' + displayName;
    const bytes: Uint8Array = pdf.bytes;
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset,
      bytes.byteOffset + bytes.byteLength);
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE |
        fileIo.OpenMode.TRUNC;
      file = await fileIo.open(path, mode);
      await fileIo.write(file.fd, buffer);
    } catch (err) {
      CircPdfPrinter.unlinkQuietly(path);
      throw err as Error;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (err) {
          // Content has been written; close failure cannot be acted on here.
        }
      }
    }
    return { path: path, displayName: displayName };
  }

  /**
   * Builds a print-ready PDF with the chosen options and saves it through the
   * system document picker. Resolves to the written URI, or null on cancel.
   */
  static async savePrintPdf(context: common.Context, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string,
    options: CircPdfOptions): Promise<string | null> {
    const jpeg: Uint8Array = await CircPdfExporter.encodeJpeg(ctx, width, height);
    const pdf: CircPdfBuildResult = CircPdfBuilder.buildJpegPdfWithOptions(jpeg, width, height,
      options);
    const uri: string | null = await CircPdfExporter.pickPdfUri(context, suggestedName);
    if (uri === null) {
      return null;
    }
    const bytes: Uint8Array = pdf.bytes;
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset,
      bytes.byteOffset + bytes.byteLength);
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE |
        fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, buffer);
    } finally {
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

  /**
   * Opens the system print preview dialog for the sandbox PDF file. Print job
   * state changes are reported through onState with values: blocked, succeed,
   * fail, cancel.
   */
  static async printPdfFile(context: common.UIAbilityContext, path: string,
    onState: (state: string) => void): Promise<void> {
    const uri: string = fileUri.getUriFromPath(path);
    const task: print.PrintTask = await print.print([uri], context);
    task.on('block', (): void => {
      onState('blocked');
    });
    task.on('succeed', (): void => {
      onState('succeed');
    });
    task.on('fail', (): void => {
      onState('fail');
    });
    task.on('cancel', (): void => {
      onState('cancel');
    });
  }

  /**
   * Opens the system share panel with the print-ready PDF so it can be sent to
   * a print service or another app. onClosed runs when the panel closes.
   * Resolves to true while the panel is still open.
   */
  static async sharePdfFile(context: common.UIAbilityContext, path: string, displayName: string,
    onClosed: () => void): Promise<boolean> {
    const uri: string = fileUri.getUriFromPath(path);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PDF,
      uri: uri,
      title: displayName,
      label: 'PDF',
      description: 'Logisim 电路图 PDF'
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const options: systemShare.ShareControllerOptions = {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DETAIL
    };
    let controller: systemShare.ShareController;
    try {
      controller = new systemShare.ShareController(data);
    } catch (err) {
      throw new Error('无法创建系统分享面板：' + CircPdfPrinter.describe(err as Object));
    }
    let closed: boolean = false;
    let dismissHandler: () => void = (): void => {};
    dismissHandler = (): void => {
      if (closed) {
        return;
      }
      closed = true;
      try {
        controller.off('dismiss', dismissHandler);
      } catch (err) {
        // Listener cleanup failure does not affect the closed panel.
      }
      onClosed();
    };
    try {
      controller.on('dismiss', dismissHandler);
      await controller.show(context, options);
    } catch (err) {
      closed = true;
      try {
        controller.off('dismiss', dismissHandler);
      } catch (offErr) {
        // Listener cleanup failure does not affect the error path.
      }
      throw new Error('无法打开系统分享面板，可能没有可用的接收应用：' +
        CircPdfPrinter.describe(err as Object));
    }
    return !closed;
  }

  static describeError(err: Object): string {
    return CircPdfPrinter.describe(err);
  }

  private static ensureDir(dir: string): void {
    try {
      fileIo.mkdirSync(dir, true);
    } catch (err) {
      if (!fileIo.accessSync(dir)) {
        throw err as Error;
      }
    }
  }

  private static cleanupDir(dir: string): void {
    try {
      const names: string[] = fileIo.listFileSync(dir);
      for (let i: number = 0; i < names.length; i++) {
        if (names[i].toLowerCase().endsWith('.pdf')) {
          CircPdfPrinter.unlinkQuietly(dir + '/' + names[i]);
        }
      }
    } catch (err) {
      // Old print copies are best-effort cleanup only.
    }
  }

  private static unlinkQuietly(path: string): void {
    try {
      fileIo.unlinkSync(path);
    } catch (err) {
      // Temporary print file may already be gone.
    }
  }

  private static describe(err: Object): string {
    const error: BusinessError = err as BusinessError;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }
}

export class CircTextExporter {
  /** Builds a safe "<circuit name><suffix>" file name from a circuit name. */
  static fileName(name: string, suffix: string, defaultName: string): string {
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
      return defaultName;
    }
    return safe.toLowerCase().endsWith(suffix.toLowerCase()) ? safe : safe + suffix;
  }

  /**
   * Asks the user where to save a text file (SVG/TikZ/...) and writes the
   * UTF-8 text there. Resolves to the written URI, or null when cancelled.
   */
  static async saveText(context: common.Context, text: string, suggestedName: string,
    suffix: string, defaultName: string, suffixChoices: string[]): Promise<string | null> {
    const displayName: string = CircTextExporter.fileName(suggestedName, suffix, defaultName);
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.newFileNames = [displayName];
    options.fileSuffixChoices = suffixChoices;
    let uri: string | null = null;
    try {
      const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
      if (uris.length === 0) {
        return null;
      }
      uri = uris[0];
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === PICKER_CANCELLED_CODE) {
        return null;
      }
      const message: string = error.message !== undefined && error.message.length > 0 ?
        error.message : 'error code ' + String(error.code);
      throw new Error('选择保存位置失败：' + message);
    }
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, text);
    } finally {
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
}

export class CircPngSharer {
  /**
   * Encodes the offscreen canvas as PNG in the app cache directory and opens
   * the system share panel for its app file URI. The temporary file is removed
   * when the panel closes or opening the panel fails. Resolves to true while
   * the panel is still open, or false if it was already dismissed. onClosed is
   * invoked when the share panel closes.
   */
  static async shareCanvas(context: common.UIAbilityContext, ctx: OffscreenCanvasRenderingContext2D,
    width: number, height: number, suggestedName: string, onClosed: () => void): Promise<boolean> {
    const png: Uint8Array = await CircPngSharer.encodePng(ctx, width, height);
    const dir: string = context.cacheDir + '/' + SHARE_DIR_NAME;
    CircPngSharer.ensureDir(dir);
    CircPngSharer.cleanupDir(dir);
    const displayName: string = CircPngExporter.fileName(suggestedName);
    const filePath: string = dir + '/share-' + String(Date.now()) + '-' + displayName;
    const buffer: ArrayBuffer = png.buffer.slice(png.byteOffset, png.byteOffset + png.byteLength);
    try {
      await CircPngSharer.writeSandboxFile(filePath, buffer);
    } catch (err) {
      CircPngSharer.unlinkQuietly(filePath);
      throw err as Error;
    }

    const uri: string = fileUri.getUriFromPath(filePath);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PNG,
      uri: uri,
      title: displayName,
      label: 'IMAGE',
      description: 'Logisim 电路图'
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const options: systemShare.ShareControllerOptions = {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DETAIL
    };
    let controller: systemShare.ShareController;
    try {
      controller = new systemShare.ShareController(data);
    } catch (err) {
      CircPngSharer.unlinkQuietly(filePath);
      throw new Error('无法创建系统分享面板：' + CircPngSharer.describe(err as Object));
    }

    let closed: boolean = false;
    let dismissHandler: () => void = (): void => {};
    dismissHandler = (): void => {
      if (closed) {
        return;
      }
      closed = true;
      try {
        controller.off('dismiss', dismissHandler);
      } catch (err) {
        // Listener cleanup failure does not affect the closed panel.
      }
      CircPngSharer.unlinkQuietly(filePath);
      onClosed();
    };
    try {
      controller.on('dismiss', dismissHandler);
      await controller.show(context, options);
    } catch (err) {
      closed = true;
      try {
        controller.off('dismiss', dismissHandler);
      } catch (offErr) {
        // Listener cleanup failure does not affect the error path.
      }
      CircPngSharer.unlinkQuietly(filePath);
      throw new Error('无法打开系统分享面板，可能没有可用的接收应用：' +
        CircPngSharer.describe(err as Object));
    }
    return !closed;
  }

  private static async encodePng(ctx: OffscreenCanvasRenderingContext2D, width: number,
    height: number): Promise<Uint8Array> {
    let pixelMap: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      try {
        pixelMap = ctx.getPixelMap(0, 0, width, height);
      } catch (err) {
        pixelMap = null;
      }
      if (pixelMap !== null) {
        packer = image.createImagePacker();
        const options: image.PackingOption = { format: 'image/png', quality: PNG_QUALITY };
        const encoded: ArrayBuffer = await packer.packToData(pixelMap, options);
        return new Uint8Array(encoded);
      }
      const dataUrl: string = ctx.toDataURL('image/png');
      if (dataUrl.indexOf('base64,') < 0) {
        throw new Error('离屏画布未生成 PNG 数据');
      }
      const base64: string = dataUrl.substring(dataUrl.indexOf('base64,') + 7);
      return new util.Base64Helper().decodeSync(base64);
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (err) {
          // Pixel data is already encoded; release failure is ignored.
        }
      }
      if (pixelMap !== null) {
        try {
          await pixelMap.release();
        } catch (err) {
          // Pixel data is no longer needed; release failure is ignored.
        }
      }
    }
  }

  private static ensureDir(dir: string): void {
    try {
      fileIo.mkdirSync(dir, true);
    } catch (err) {
      if (!fileIo.accessSync(dir)) {
        throw err as Error;
      }
    }
  }

  private static cleanupDir(dir: string): void {
    try {
      const names: string[] = fileIo.listFileSync(dir);
      for (let i: number = 0; i < names.length; i++) {
        if (names[i].toLowerCase().endsWith('.png')) {
          CircPngSharer.unlinkQuietly(dir + '/' + names[i]);
        }
      }
    } catch (err) {
      // Old share copies are best-effort cleanup only.
    }
  }

  private static async writeSandboxFile(path: string, buffer: ArrayBuffer): Promise<void> {
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(path, mode);
      await fileIo.write(file.fd, buffer);
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (err) {
          // Content has been written; close failure cannot be acted on here.
        }
      }
    }
  }

  private static unlinkQuietly(path: string): void {
    try {
      fileIo.unlinkSync(path);
    } catch (err) {
      // Temporary share file may already be gone.
    }
  }

  private static describe(err: Object): string {
    const error: Error = err as Error;
    if (error !== null && error !== undefined && error.message !== undefined &&
      error.message.length > 0) {
      return error.message;
    }
    return String(err);
  }
}

/**
 * Writes raw binary export payloads (JPEG, GIF, ZIP, ...) to a location chosen
 * with the system DocumentViewPicker, or directly to a content URI. Used by
 * the JPEG/GIF and batch exporters so the picker and file handling logic stays
 * in one place.
 */
export class CircBinaryExporter {
  /** Builds a safe "<circuit name><suffix>" file name from a circuit name. */
  static fileName(name: string, suffix: string, defaultName: string): string {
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
      return defaultName;
    }
    return safe.toLowerCase().endsWith(suffix.toLowerCase()) ? safe : safe + suffix;
  }

  /**
   * Asks the user where to save a binary file and writes the bytes there.
   * Resolves to the written URI, or null when the picker was cancelled.
   */
  static async saveBytes(context: common.Context, bytes: Uint8Array, suggestedName: string,
    suffix: string, defaultName: string, suffixChoices: string[]): Promise<string | null> {
    if (bytes === null || bytes === undefined || bytes.length === 0) {
      throw new Error('导出数据为空');
    }
    const displayName: string = CircBinaryExporter.fileName(suggestedName, suffix, defaultName);
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.newFileNames = [displayName];
    options.fileSuffixChoices = suffixChoices;
    let uri: string | null = null;
    try {
      const uris: string[] = await new picker.DocumentViewPicker(context).save(options);
      if (uris.length === 0) {
        return null;
      }
      uri = uris[0];
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === PICKER_CANCELLED_CODE) {
        return null;
      }
      const message: string = error.message !== undefined && error.message.length > 0 ?
        error.message : 'error code ' + String(error.code);
      throw new Error('选择保存位置失败：' + message);
    }
    await CircBinaryExporter.writeUri(uri, bytes);
    return uri;
  }

  /** Writes bytes to an existing content URI, truncating and creating as needed. */
  static async writeUri(uri: string, bytes: Uint8Array): Promise<void> {
    const buffer: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    let file: fileIo.File | null = null;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = await fileIo.open(uri, mode);
      await fileIo.write(file.fd, buffer);
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (err) {
          // Content has been written; close failure cannot be acted on here.
        }
      }
    }
  }

  /** Writes bytes to a sandbox file path, creating or truncating it. */
  static async writePath(path: string, bytes: Uint8Array): Promise<void> {
    await CircBinaryExporter.writeUri(path, bytes);
  }
}
