/**
 * Helpers for upstream Logisim-evolution Base library canvas annotations
 * (Text and Image components). Annotations are stored as ordinary
 * <comp lib=".." name="Text"/"Image"> elements so existing CircProject XML,
 * undo, autosave and export paths preserve them unchanged.
 */
import type { CircComponent } from './CircProject';

export const ANNOTATION_LIBRARY: string = 'Base';
export const ANNOTATION_TEXT: string = 'Text';
export const ANNOTATION_IMAGE: string = 'Image';
export const DEFAULT_FONT_FAMILY: string = 'SansSerif';
export const DEFAULT_FONT_STYLE: string = 'plain';
export const DEFAULT_FONT_SIZE: number = 12;
export const DEFAULT_COLOR: string = '#000000';
export const DEFAULT_HALIGN: string = 'center';
export const DEFAULT_VALIGN: string = 'base';
export const DEFAULT_SCALE: string = 'fit';

export interface AnnotationFont {
  family: string;
  style: string;
  size: number;
  bold: boolean;
  italic: boolean;
}

export interface AnnotationBounds {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}

export function isTextAnnotation(component: CircComponent | null): boolean {
  return component !== null && component.name === ANNOTATION_TEXT;
}

export function isImageAnnotation(component: CircComponent | null): boolean {
  return component !== null && component.name === ANNOTATION_IMAGE;
}

export function isAnnotationComponent(component: CircComponent | null): boolean {
  return isTextAnnotation(component) || isImageAnnotation(component);
}

export function parseAnnotationFont(raw: string | undefined): AnnotationFont {
  let family: string = DEFAULT_FONT_FAMILY;
  let style: string = DEFAULT_FONT_STYLE;
  let size: number = DEFAULT_FONT_SIZE;
  if (raw !== undefined && raw.trim().length > 0) {
    const parts: string[] = raw.trim().split(/\s+/);
    if (parts.length >= 3) {
      const parsedSize: number = Number(parts[parts.length - 1]);
      const candidateStyle: string = parts[parts.length - 2].toLowerCase();
      if (Number.isFinite(parsedSize) && parsedSize >= 4 && parsedSize <= 200 &&
        (candidateStyle === 'plain' || candidateStyle === 'italic' ||
          candidateStyle === 'bold' || candidateStyle === 'bolditalic')) {
        size = Math.round(parsedSize);
        style = candidateStyle;
        const familyParts: string[] = parts.slice(0, parts.length - 2);
        if (familyParts.length > 0) {
          family = familyParts.join(' ');
        }
      }
    }
  }
  return {
    family: family,
    style: style,
    size: size,
    bold: style === 'bold' || style === 'bolditalic',
    italic: style === 'italic' || style === 'bolditalic'
  };
}

export function formatAnnotationFont(family: string, style: string, size: number): string {
  const safeFamily: string = family.trim().length > 0 ? family.trim() : DEFAULT_FONT_FAMILY;
  const lowerStyle: string = style.trim().toLowerCase();
  const safeStyle: string = (lowerStyle === 'plain' || lowerStyle === 'italic' ||
    lowerStyle === 'bold' || lowerStyle === 'bolditalic') ? lowerStyle : DEFAULT_FONT_STYLE;
  const safeSize: number = Math.max(4, Math.min(200, Math.round(size)));
  return safeFamily + ' ' + safeStyle + ' ' + safeSize;
}

export function normalizeAnnotationFont(raw: string | undefined): string {
  const font: AnnotationFont = parseAnnotationFont(raw);
  return formatAnnotationFont(font.family, font.style, font.size);
}

export function normalizeHAlign(raw: string | undefined): string {
  const value: string = raw === undefined ? '' : raw.trim().toLowerCase();
  return value === 'left' || value === 'right' || value === 'center' ? value : DEFAULT_HALIGN;
}

export function normalizeVAlign(raw: string | undefined): string {
  const value: string = raw === undefined ? '' : raw.trim().toLowerCase();
  return value === 'top' || value === 'base' || value === 'bottom' || value === 'center' ?
    value : DEFAULT_VALIGN;
}

export function normalizeImageScale(raw: string | undefined): string {
  const value: string = raw === undefined ? '' : raw.trim().toLowerCase();
  return value === 'fit' || value === 'stretch' || value === 'cover' ? value : DEFAULT_SCALE;
}

export function isValidAnnotationColor(raw: string): boolean {
  const text: string = raw.trim();
  if (text.length === 0) {
    return true;
  }
  return /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(text) ||
    /^0[xX][0-9a-fA-F]{6}$/.test(text);
}

export function normalizeAnnotationColor(raw: string | undefined): string {
  if (raw === undefined || raw.trim().length === 0) {
    return DEFAULT_COLOR;
  }
  let text: string = raw.trim();
  if (text.startsWith('0x') || text.startsWith('0X')) {
    text = '#' + text.substring(2);
  }
  if (!text.startsWith('#')) {
    text = '#' + text;
  }
  const hex: string = text.substring(1);
  if (/^[0-9a-fA-F]{3}$/.test(hex)) {
    return ('#' + hex.charAt(0) + hex.charAt(0) + hex.charAt(1) + hex.charAt(1) +
      hex.charAt(2) + hex.charAt(2)).toLowerCase();
  }
  if (/^[0-9a-fA-F]{6}$/.test(hex)) {
    return ('#' + hex).toLowerCase();
  }
  if (/^[0-9a-fA-F]{8}$/.test(hex)) {
    // Canvas accepts #rrggbbaa; keep the same upstream alpha order.
    return ('#' + hex).toLowerCase();
  }
  return DEFAULT_COLOR;
}

export function textAnnotationAttributes(text: string, font: string, color: string,
  halign: string, valign: string): Record<string, string> {
  const attributes: Record<string, string> = {};
  attributes['text'] = text;
  attributes['font'] = normalizeAnnotationFont(font);
  attributes['color'] = normalizeAnnotationColor(color);
  attributes['halign'] = normalizeHAlign(halign);
  attributes['valign'] = normalizeVAlign(valign);
  return attributes;
}

export function imageAnnotationAttributes(source: string, width: number, height: number,
  scale: string): Record<string, string> {
  const attributes: Record<string, string> = {};
  attributes['image'] = source;
  attributes['width'] = String(Math.max(1, Math.min(4096, Math.round(width))));
  attributes['height'] = String(Math.max(1, Math.min(4096, Math.round(height))));
  attributes['scale'] = normalizeImageScale(scale);
  return attributes;
}

function parseDimension(raw: string | undefined, fallback: number): number {
  if (raw === undefined || raw.trim().length === 0) {
    return fallback;
  }
  const value: number = Number(raw.trim());
  if (!Number.isFinite(value)) {
    return fallback;
  }
  return Math.max(1, Math.min(4096, Math.round(value)));
}

export function annotationImageWidth(component: CircComponent): number {
  return parseDimension(component.attributes['width'], 80);
}

export function annotationImageHeight(component: CircComponent): number {
  return parseDimension(component.attributes['height'], 60);
}

export function annotationTextBounds(component: CircComponent, locX: number,
  locY: number): AnnotationBounds {
  const font: AnnotationFont = parseAnnotationFont(component.attributes['font']);
  const raw: string | undefined = component.attributes['text'];
  const text: string = raw === undefined ? '' : raw;
  const lines: string[] = text.split('\n');
  const charWidth: number = font.size * (font.bold ? 0.68 : 0.62);
  let width: number = 0;
  for (let l: number = 0; l < lines.length; l++) {
    let lineWidth: number = 0;
    const line: string = lines[l];
    for (let i: number = 0; i < line.length; i++) {
      lineWidth += line.charCodeAt(i) > 0x2E80 ? font.size * 1.05 : charWidth;
    }
    width = Math.max(width, lineWidth);
  }
  width = Math.max(font.size * 0.6, width);
  const height: number = Math.max(font.size, lines.length * font.size * 1.25);
  const halign: string = normalizeHAlign(component.attributes['halign']);
  const valign: string = normalizeVAlign(component.attributes['valign']);
  let left: number = locX;
  if (halign === 'center') {
    left = locX - width / 2;
  } else if (halign === 'right') {
    left = locX - width;
  }
  let top: number = locY;
  if (valign === 'center') {
    top = locY - height / 2;
  } else if (valign === 'bottom') {
    top = locY - height;
  } else if (valign === 'base') {
    top = locY - height + font.size * 0.25;
  }
  return { minX: left, minY: top, maxX: left + width, maxY: top + height };
}

export function annotationBounds(component: CircComponent, locX: number,
  locY: number): AnnotationBounds | null {
  if (isTextAnnotation(component)) {
    return annotationTextBounds(component, locX, locY);
  }
  if (isImageAnnotation(component)) {
    return {
      minX: locX,
      minY: locY,
      maxX: locX + annotationImageWidth(component),
      maxY: locY + annotationImageHeight(component)
    };
  }
  return null;
}

export function annotationImageSourceName(source: string | undefined): string {
  if (source === undefined || source.trim().length === 0) {
    return 'image';
  }
  const text: string = source.trim();
  if (text.startsWith('data:image/')) {
    const comma: number = text.indexOf(',');
    const length: number = comma >= 0 ? Math.max(0, text.length - comma - 1) : text.length;
    return 'data:image (' + String(length) + ' chars)';
  }
  const slash: number = Math.max(text.lastIndexOf('/'), text.lastIndexOf('\\'));
  return slash >= 0 && slash + 1 < text.length ? text.substring(slash + 1) : text;
}
