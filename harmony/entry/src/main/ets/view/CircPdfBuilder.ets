/**
 * Minimal single-page PDF writer for circuit exports.
 *
 * The circuit is rendered by the caller onto an OffscreenCanvas and encoded as
 * a baseline JPEG. This builder embeds those JPEG bytes as a DCTDecode image
 * XObject on one automatically oriented A4 page, with a complete object table,
 * byte-accurate xref table, trailer and startxref. No platform PDF capability
 * is needed and the output is a regular PDF 1.4 document.
 */

export interface CircPdfBuildResult {
  bytes: Uint8Array;
  pageWidth: number;
  pageHeight: number;
  landscape: boolean;
}

export enum CircPrintPaper {
  A4 = 'A4',
  LETTER = 'Letter'
}

export enum CircPrintOrientation {
  AUTO = 'auto',
  PORTRAIT = 'portrait',
  LANDSCAPE = 'landscape'
}

export enum CircPrintScaleMode {
  FIT_PAGE = 'fit',
  ACTUAL_SIZE = 'actual'
}

export interface CircPdfOptions {
  paper: CircPrintPaper;
  orientation: CircPrintOrientation;
  scaleMode: CircPrintScaleMode;
}

export function defaultCircPdfOptions(): CircPdfOptions {
  return {
    paper: CircPrintPaper.A4,
    orientation: CircPrintOrientation.AUTO,
    scaleMode: CircPrintScaleMode.FIT_PAGE
  };
}

export interface CircPdfPageInfo {
  pageWidth: number;
  pageHeight: number;
  landscape: boolean;
  paperLabel: string;
  orientationLabel: string;
  scaleLabel: string;
  margin: number;
}

/** Computes the page geometry/orientation labels shown in the print preview panel. */
export function circPdfPageInfo(imageWidth: number, imageHeight: number,
  options: CircPdfOptions): CircPdfPageInfo {
  const resolved: CircPdfOptions = options === null || options === undefined ?
    defaultCircPdfOptions() : options;
  const w: number = Number.isFinite(imageWidth) && imageWidth > 0 ? imageWidth : 1;
  const h: number = Number.isFinite(imageHeight) && imageHeight > 0 ? imageHeight : 1;
  const shortSide: number = resolved.paper === CircPrintPaper.LETTER ? LETTER_SHORT : A4_SHORT;
  const longSide: number = resolved.paper === CircPrintPaper.LETTER ? LETTER_LONG : A4_LONG;
  let landscape: boolean = w > h;
  if (resolved.orientation === CircPrintOrientation.LANDSCAPE) {
    landscape = true;
  } else if (resolved.orientation === CircPrintOrientation.PORTRAIT) {
    landscape = false;
  }
  const paperLabel: string = resolved.paper === CircPrintPaper.LETTER ? 'Letter' : 'A4';
  const orientationLabel: string = landscape ? '横向' : '纵向';
  const scaleLabel: string = resolved.scaleMode === CircPrintScaleMode.ACTUAL_SIZE ?
    '实际大小' : '适应页面';
  return {
    pageWidth: landscape ? longSide : shortSide,
    pageHeight: landscape ? shortSide : longSide,
    landscape: landscape,
    paperLabel: paperLabel,
    orientationLabel: orientationLabel,
    scaleLabel: scaleLabel,
    margin: PAGE_MARGIN
  };
}

const A4_SHORT: number = 595;
const A4_LONG: number = 842;
const LETTER_SHORT: number = 612;
const LETTER_LONG: number = 792;
/** At 96 dpi one bitmap pixel maps to 0.75 PDF points for actual-size printing. */
const ACTUAL_SIZE_PT_PER_PX: number = 0.75;
const PAGE_MARGIN: number = 24;
const PDF_HEADER: string = '%PDF-1.4\n';
const PDF_BINARY_COMMENT: number[] = [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A];

export class CircPdfBuilder {
  /**
   * Builds a one-page PDF that contains the given JPEG image, preserving its
   * aspect ratio and centering it on an A4 page. The page is portrait when the
   * image is taller than it is wide and landscape otherwise.
   */
  static buildJpegPdf(jpeg: Uint8Array, imageWidth: number, imageHeight: number): CircPdfBuildResult {
    return CircPdfBuilder.buildJpegPdfWithOptions(jpeg, imageWidth, imageHeight,
      defaultCircPdfOptions());
  }

  /**
   * Builds a one-page PDF that contains the given JPEG image using the chosen
   * paper, orientation and scale options.
   */
  static buildJpegPdfWithOptions(jpeg: Uint8Array, imageWidth: number, imageHeight: number,
    options: CircPdfOptions): CircPdfBuildResult {
    if (jpeg === null || jpeg === undefined || jpeg.length === 0) {
      throw new Error('PDF 图像数据为空');
    }
    const imgW: number = Number.isFinite(imageWidth) ? Math.max(1, Math.round(imageWidth)) : 0;
    const imgH: number = Number.isFinite(imageHeight) ? Math.max(1, Math.round(imageHeight)) : 0;
    if (imgW <= 0 || imgH <= 0) {
      throw new Error('PDF 图像尺寸无效');
    }

    const resolved: CircPdfOptions = options === null || options === undefined ?
      defaultCircPdfOptions() : options;
    const shortSide: number = resolved.paper === CircPrintPaper.LETTER ? LETTER_SHORT : A4_SHORT;
    const longSide: number = resolved.paper === CircPrintPaper.LETTER ? LETTER_LONG : A4_LONG;
    let landscape: boolean = imgW > imgH;
    if (resolved.orientation === CircPrintOrientation.LANDSCAPE) {
      landscape = true;
    } else if (resolved.orientation === CircPrintOrientation.PORTRAIT) {
      landscape = false;
    }
    const pageWidth: number = landscape ? longSide : shortSide;
    const pageHeight: number = landscape ? shortSide : longSide;
    let drawW: number;
    let drawH: number;
    let drawX: number;
    let drawY: number;
    if (resolved.scaleMode === CircPrintScaleMode.ACTUAL_SIZE) {
      drawW = imgW * ACTUAL_SIZE_PT_PER_PX;
      drawH = imgH * ACTUAL_SIZE_PT_PER_PX;
      drawX = (pageWidth - drawW) / 2;
      drawY = (pageHeight - drawH) / 2;
    } else {
      const availW: number = pageWidth - PAGE_MARGIN * 2;
      const availH: number = pageHeight - PAGE_MARGIN * 2;
      const scale: number = Math.min(availW / imgW, availH / imgH);
      drawW = imgW * scale;
      drawH = imgH * scale;
      drawX = (pageWidth - drawW) / 2;
      drawY = (pageHeight - drawH) / 2;
    }

    const content: string = 'q\n' + CircPdfBuilder.num(drawW) + ' 0 0 ' + CircPdfBuilder.num(drawH) +
      ' ' + CircPdfBuilder.num(drawX) + ' ' + CircPdfBuilder.num(drawY) + ' cm\n/Im0 Do\nQ\n';

    const obj1: Uint8Array = CircPdfBuilder.ascii('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    const obj2: Uint8Array = CircPdfBuilder.ascii('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n');
    const obj3: Uint8Array = CircPdfBuilder.ascii('3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ' +
      pageWidth + ' ' + pageHeight + '] /Resources << /ProcSet [/PDF /ImageC] /XObject << /Im0 4 0 R >> >> ' +
      '/Contents 5 0 R >>\nendobj\n');
    const obj4Head: Uint8Array = CircPdfBuilder.ascii('4 0 obj\n<< /Type /XObject /Subtype /Image /Width ' +
      imgW + ' /Height ' + imgH + ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ' +
      jpeg.length + ' >>\nstream\n');
    const obj4Tail: Uint8Array = CircPdfBuilder.ascii('\nendstream\nendobj\n');
    const obj5: Uint8Array = CircPdfBuilder.ascii('5 0 obj\n<< /Length ' + content.length +
      ' >>\nstream\n' + content + 'endstream\nendobj\n');

    const chunks: Uint8Array[] = [];
    let offset: number = 0;
    const push = (data: Uint8Array): void => {
      chunks.push(data);
      offset += data.length;
    };

    push(CircPdfBuilder.ascii(PDF_HEADER));
    const comment: Uint8Array = new Uint8Array(PDF_BINARY_COMMENT.length);
    for (let i: number = 0; i < PDF_BINARY_COMMENT.length; i++) {
      comment[i] = PDF_BINARY_COMMENT[i];
    }
    push(comment);

    const offsets: number[] = [];
    offsets.push(offset);
    push(obj1);
    offsets.push(offset);
    push(obj2);
    offsets.push(offset);
    push(obj3);
    offsets.push(offset);
    push(obj4Head);
    push(jpeg);
    push(obj4Tail);
    offsets.push(offset);
    push(obj5);

    const xrefOffset: number = offset;
    let xref: string = 'xref\n0 ' + (offsets.length + 1) + '\n0000000000 65535 f \n';
    for (let i: number = 0; i < offsets.length; i++) {
      xref += CircPdfBuilder.pad10(offsets[i]) + ' 00000 n \n';
    }
    xref += 'trailer\n<< /Size ' + (offsets.length + 1) + ' /Root 1 0 R >>\nstartxref\n' +
      xrefOffset + '\n%%EOF\n';
    push(CircPdfBuilder.ascii(xref));

    const bytes: Uint8Array = new Uint8Array(offset);
    let cursor: number = 0;
    for (let i: number = 0; i < chunks.length; i++) {
      bytes.set(chunks[i], cursor);
      cursor += chunks[i].length;
    }

    return { bytes: bytes, pageWidth: pageWidth, pageHeight: pageHeight, landscape: landscape };
  }

  private static ascii(text: string): Uint8Array {
    const out: Uint8Array = new Uint8Array(text.length);
    for (let i: number = 0; i < text.length; i++) {
      out[i] = text.charCodeAt(i) & 0xFF;
    }
    return out;
  }

  private static pad10(value: number): string {
    const text: string = String(value);
    if (text.length >= 10) {
      return text;
    }
    return '0000000000'.substring(text.length) + text;
  }

  private static num(value: number): string {
    if (Math.abs(value) < 0.0005) {
      return '0';
    }
    return value.toFixed(3);
  }
}
