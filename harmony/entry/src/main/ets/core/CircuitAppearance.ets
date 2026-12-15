/**
 * Circuit appearance and bounded custom-appearance overrides for a .circ circuit.
 *
 * The upstream circuit attribute `appearance` is read and written with values
 * `classic` and `evolution`; absent means `classic`. Overrides use deterministic
 * circuit attributes: `appearance-label` for the symbol label and
 * `appearance-pins` encoded as `index:position:percentEncodedLabel;...`.
 * Unknown XML (preservedElements), attributes and part order are carried through.
 */
import type {
  CircCircuit,
  CircCircuitPart,
  CircComponent,
  CircExtraAttribute,
  CircPreservedElement,
  CircWire
} from './CircProject';
import { parseXml } from './CircXmlReader';
import type { XmlElement, XmlOrderedChild } from './CircXmlReader';

export const APPEARANCE_ATTR: string = 'appearance';
export const APPEARANCE_LABEL_ATTR: string = 'appearance-label';
export const APPEARANCE_PINS_ATTR: string = 'appearance-pins';
export const APPEARANCE_CLASSIC: string = 'classic';
export const APPEARANCE_EVOLUTION: string = 'evolution';
export const APPEARANCE_POSITIONS: string[] = ['auto', 'north', 'south', 'east', 'west'];

export interface AppearancePinEntry {
  index: number;
  name: string;
  defaultLabel: string;
  labelOverride: string;
  position: string;
}

export interface AppearanceState {
  mode: string;
  rawMode: string;
  modeExplicit: boolean;
  symbolLabel: string;
  pins: AppearancePinEntry[];
  hasCustomAppearXml: boolean;
  hasOverrides: boolean;
}

function cloneAttributes(source: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const keys: string[] = Object.keys(source);
  for (let i: number = 0; i < keys.length; i++) {
    out[keys[i]] = source[keys[i]];
  }
  return out;
}

function removeAttribute(attributes: Record<string, string>, name: string): Record<string, string> {
  const out: Record<string, string> = {};
  const keys: string[] = Object.keys(attributes);
  for (let i: number = 0; i < keys.length; i++) {
    if (keys[i] !== name) {
      out[keys[i]] = attributes[keys[i]];
    }
  }
  return out;
}

function cloneExtraAttributes(source: CircExtraAttribute[] | undefined): CircExtraAttribute[] | undefined {
  if (source === undefined) {
    return undefined;
  }
  const out: CircExtraAttribute[] = [];
  for (let i: number = 0; i < source.length; i++) {
    out.push({ name: source[i].name, value: source[i].value });
  }
  return out;
}

function clonePreserved(source: CircPreservedElement[] | undefined): CircPreservedElement[] | undefined {
  if (source === undefined) {
    return undefined;
  }
  const out: CircPreservedElement[] = [];
  for (let i: number = 0; i < source.length; i++) {
    out.push({ name: source[i].name, raw: source[i].raw });
  }
  return out;
}

function cloneParts(source: CircCircuitPart[] | undefined): CircCircuitPart[] | undefined {
  if (source === undefined) {
    return undefined;
  }
  const out: CircCircuitPart[] = [];
  for (let i: number = 0; i < source.length; i++) {
    const part: CircCircuitPart = source[i];
    const copy: CircCircuitPart = { kind: part.kind, index: part.index, key: part.key };
    if (part.preserved !== undefined) {
      copy.preserved = { name: part.preserved.name, raw: part.preserved.raw };
    }
    out.push(copy);
  }
  return out;
}

function cloneCircuit(circuit: CircCircuit, attributes: Record<string, string>): CircCircuit {
  const components: CircComponent[] = circuit.components.slice();
  const wires: CircWire[] = circuit.wires.slice();
  const out: CircCircuit = {
    name: circuit.name,
    attributes: attributes,
    components: components,
    wires: wires
  };
  const extra: CircExtraAttribute[] | undefined = cloneExtraAttributes(circuit.extraAttributes);
  if (extra !== undefined) {
    out.extraAttributes = extra;
  }
  const preserved: CircPreservedElement[] | undefined = clonePreserved(circuit.preservedElements);
  if (preserved !== undefined) {
    out.preservedElements = preserved;
  }
  const parts: CircCircuitPart[] | undefined = cloneParts(circuit.parts);
  if (parts !== undefined) {
    out.parts = parts;
  }
  return out;
}

export function effectiveAppearanceMode(circuit: CircCircuit): string {
  const raw: string | undefined = circuit.attributes[APPEARANCE_ATTR];
  if (raw === undefined || raw.trim().length === 0) {
    return APPEARANCE_CLASSIC;
  }
  const value: string = raw.trim().toLowerCase();
  if (value === APPEARANCE_EVOLUTION || value === 'logisim_evolution') {
    return APPEARANCE_EVOLUTION;
  }
  if (value === 'custom') {
    return 'custom';
  }
  return APPEARANCE_CLASSIC;
}

function normalizePosition(raw: string | undefined): string {
  if (raw === undefined) {
    return 'auto';
  }
  const value: string = raw.trim().toLowerCase();
  for (let i: number = 0; i < APPEARANCE_POSITIONS.length; i++) {
    if (APPEARANCE_POSITIONS[i] === value) {
      return value;
    }
  }
  return 'auto';
}

function percentEncode(value: string): string {
  const encoded: string = encodeURIComponent(value);
  let out: string = '';
  for (let i: number = 0; i < encoded.length; i++) {
    const c: string = encoded.charAt(i);
    if (c === '!' || c === '\'' || c === '(' || c === ')' || c === '*') {
      const code: number = encoded.charCodeAt(i);
      const hex: string = code.toString(16).toUpperCase();
      out += '%' + (hex.length < 2 ? '0' + hex : hex);
    } else {
      out += c;
    }
  }
  return out;
}

function percentDecode(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch (err) {
    return value;
  }
}

interface DecodedPin {
  position: string;
  label: string;
}

function decodePins(raw: string | undefined): Map<number, DecodedPin> {
  const result: Map<number, DecodedPin> = new Map<number, DecodedPin>();
  if (raw === undefined || raw.trim().length === 0) {
    return result;
  }
  const entries: string[] = raw.split(';');
  for (let i: number = 0; i < entries.length; i++) {
    const entry: string = entries[i];
    if (entry.length === 0) {
      continue;
    }
    const first: number = entry.indexOf(':');
    const second: number = first >= 0 ? entry.indexOf(':', first + 1) : -1;
    if (first <= 0 || second < 0) {
      continue;
    }
    const index: number = Number(entry.substring(0, first));
    if (!Number.isSafeInteger(index) || index < 0) {
      continue;
    }
    const position: string = normalizePosition(entry.substring(first + 1, second));
    const label: string = percentDecode(entry.substring(second + 1));
    result.set(index, { position: position, label: label });
  }
  return result;
}

function encodePins(pinLabels: Map<number, string>, pinPositions: Map<number, string>): string {
  const indices: number[] = [];
  pinLabels.forEach((value: string, key: number) => {
    if (indices.indexOf(key) < 0) {
      indices.push(key);
    }
  });
  pinPositions.forEach((value: string, key: number) => {
    if (indices.indexOf(key) < 0) {
      indices.push(key);
    }
  });
  indices.sort((a: number, b: number): number => a - b);
  const parts: string[] = [];
  for (let i: number = 0; i < indices.length; i++) {
    const index: number = indices[i];
    const rawLabel: string | undefined = pinLabels.get(index);
    const label: string = rawLabel === undefined ? '' : rawLabel.trim();
    const position: string = normalizePosition(pinPositions.get(index));
    if (label.length === 0 && position === 'auto') {
      continue;
    }
    parts.push(String(index) + ':' + position + ':' + percentEncode(label));
  }
  return parts.join(';');
}

export function readCircuitAppearance(circuit: CircCircuit): AppearanceState {
  const raw: string | undefined = circuit.attributes[APPEARANCE_ATTR];
  const mode: string = effectiveAppearanceMode(circuit);
  const labelRaw: string | undefined = circuit.attributes[APPEARANCE_LABEL_ATTR];
  const symbolLabel: string = labelRaw === undefined ? '' : labelRaw;
  const decoded: Map<number, DecodedPin> = decodePins(circuit.attributes[APPEARANCE_PINS_ATTR]);
  const pins: AppearancePinEntry[] = [];
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    if (component.name !== 'Pin') {
      continue;
    }
    const defaultLabel: string | undefined = component.attributes['label'];
    const override: DecodedPin | undefined = decoded.get(i);
    pins.push({
      index: i,
      name: component.name,
      defaultLabel: defaultLabel === undefined ? '' : defaultLabel,
      labelOverride: override === undefined ? '' : override.label,
      position: override === undefined ? 'auto' : override.position
    });
  }
  let hasAppear: boolean = false;
  const preserved: CircPreservedElement[] = circuit.preservedElements ?? [];
  for (let i: number = 0; i < preserved.length; i++) {
    if (preserved[i].name === 'appear') {
      hasAppear = true;
      break;
    }
  }
  const hasOverrides: boolean = (labelRaw !== undefined && labelRaw.length > 0) || decoded.size > 0;
  return {
    mode: mode,
    rawMode: raw === undefined ? '' : raw,
    modeExplicit: raw !== undefined && raw.trim().length > 0,
    symbolLabel: symbolLabel,
    pins: pins,
    hasCustomAppearXml: hasAppear,
    hasOverrides: hasOverrides
  };
}

export function effectivePinLabel(pin: AppearancePinEntry): string {
  return pin.labelOverride.length > 0 ? pin.labelOverride : pin.defaultLabel;
}

export function pinLabelOverride(circuit: CircCircuit, index: number): string {
  const state: AppearanceState = readCircuitAppearance(circuit);
  for (let i: number = 0; i < state.pins.length; i++) {
    if (state.pins[i].index === index) {
      return state.pins[i].labelOverride;
    }
  }
  return '';
}

/** Returns the explicit appearance-pins side override, or '' when auto. */
export function pinPositionOverride(circuit: CircCircuit, index: number): string {
  const state: AppearanceState = readCircuitAppearance(circuit);
  for (let i: number = 0; i < state.pins.length; i++) {
    if (state.pins[i].index === index) {
      return state.pins[i].position === 'auto' ? '' : state.pins[i].position;
    }
  }
  return '';
}

export function withAppearanceMode(circuit: CircCircuit, mode: string): CircCircuit {
  const normalized: string = mode.trim().toLowerCase() === APPEARANCE_CLASSIC ?
    APPEARANCE_CLASSIC : APPEARANCE_EVOLUTION;
  const attributes: Record<string, string> = cloneAttributes(circuit.attributes);
  attributes[APPEARANCE_ATTR] = normalized;
  return cloneCircuit(circuit, attributes);
}

export function withAppearanceOverrides(circuit: CircCircuit, symbolLabel: string,
  pinLabels: Map<number, string>, pinPositions: Map<number, string>): CircCircuit {
  const attributes: Record<string, string> = cloneAttributes(circuit.attributes);
  const label: string = symbolLabel.trim();
  const pins: string = encodePins(pinLabels, pinPositions);
  let out: Record<string, string> = attributes;
  if (label.length > 0) {
    out[APPEARANCE_LABEL_ATTR] = label;
  } else {
    out = removeAttribute(out, APPEARANCE_LABEL_ATTR);
  }
  if (pins.length > 0) {
    out[APPEARANCE_PINS_ATTR] = pins;
  } else {
    out = removeAttribute(out, APPEARANCE_PINS_ATTR);
  }
  return cloneCircuit(circuit, out);
}

export function resetAppearance(circuit: CircCircuit): CircCircuit {
  let attributes: Record<string, string> = cloneAttributes(circuit.attributes);
  attributes = removeAttribute(attributes, APPEARANCE_ATTR);
  attributes = removeAttribute(attributes, APPEARANCE_LABEL_ATTR);
  attributes = removeAttribute(attributes, APPEARANCE_PINS_ATTR);
  const cleared: CircCircuit = cloneCircuit(circuit, attributes);
  return withAppearRaw(cleared, null);
}

export function previewAppearanceLines(circuit: CircCircuit): string[] {
  const state: AppearanceState = readCircuitAppearance(circuit);
  const lines: string[] = [];
  const title: string = state.symbolLabel.length > 0 ? state.symbolLabel : circuit.name;
  const width: number = Math.max(8, title.length + 4);
  let border: string = '+';
  for (let i: number = 0; i < width; i++) {
    border += '-';
  }
  border += '+';
  lines.push('模拟符号预览（只读）');
  lines.push(border);
  lines.push('|  ' + title + '  |');
  lines.push(border);
  lines.push('模式：' + state.mode + (state.modeExplicit ? '' : '（缺省）'));
  if (state.pins.length === 0) {
    lines.push('（当前电路没有 Pin 引脚）');
    return lines;
  }
  for (let i: number = 0; i < state.pins.length; i++) {
    const pin: AppearancePinEntry = state.pins[i];
    let side: string = pin.position;
    if (side === 'auto') {
      const facing: string | undefined = circuit.components[pin.index].attributes['facing'];
      side = facing === undefined || facing.length === 0 ? 'east' : facing;
    }
    lines.push(side.toUpperCase() + ' [' + pin.index + '] ' + effectivePinLabel(pin));
  }
  return lines;
}

/* ------------------------------------------------------------------ */
/* Custom graphical symbol appearance (<appear> shapes)                */
/* ------------------------------------------------------------------ */

export const SHAPE_KINDS: string[] = [
  'rect', 'ellipse', 'line', 'polyline', 'polygon', 'text', 'circ-anchor', 'circ-port',
  'path', 'curve', 'image'
];
export const SHAPE_UNKNOWN: string = 'unknown';
const MAX_COORD: number = 100000;
const MAX_PATH_LENGTH: number = 4096;
const MAX_HREF_LENGTH: number = 2000000;

export interface AppearanceShape {
  kind: string;
  x: number;
  y: number;
  width: number;
  height: number;
  cornerRadius: number;
  cx: number;
  cy: number;
  rx: number;
  ry: number;
  x1: number;
  y1: number;
  x2: number;
  y2: number;
  points: string;
  text: string;
  stroke: string;
  fill: string;
  strokeWidth: number;
  fontFamily: string;
  fontSize: number;
  fontStyle: string;
  fontWeight: string;
  textAnchor: string;
  facing: string;
  dir: string;
  pin: string;
  pathD: string;
  controlX: number;
  controlY: number;
  href: string;
  hrefAttribute: string;
  scale: string;
  extraAttributes: CircExtraAttribute[];
  unknown: boolean;
  unknownTag: string;
  unknownRaw: string;
}

export interface AppearanceShapesState {
  shapes: AppearanceShape[];
  hasAppear: boolean;
  unsupportedCount: number;
}

export function defaultAppearanceShape(kind: string): AppearanceShape {
  const shape: AppearanceShape = {
    kind: kind,
    x: 0,
    y: 0,
    width: 80,
    height: 60,
    cornerRadius: -1,
    cx: 40,
    cy: 30,
    rx: 40,
    ry: 30,
    x1: 0,
    y1: 0,
    x2: 80,
    y2: 0,
    points: '0,0 40,30 80,0',
    text: 'Label',
    stroke: '#000000',
    fill: '#ffffff',
    strokeWidth: 1,
    fontFamily: 'SansSerif',
    fontSize: 12,
    fontStyle: 'plain',
    fontWeight: 'plain',
    textAnchor: 'start',
    facing: 'east',
    dir: 'in',
    pin: '0,0',
    pathD: 'M0,0 Q40,30 80,0',
    controlX: 40,
    controlY: 30,
    href: '',
    hrefAttribute: 'href',
    scale: '',
    extraAttributes: [],
    unknown: false,
    unknownTag: '',
    unknownRaw: ''
  };
  if (kind === 'polygon') {
    shape.points = '0,0 80,0 40,60';
  } else if (kind === 'line') {
    shape.fill = 'none';
  } else if (kind === 'polyline') {
    shape.fill = 'none';
  } else if (kind === 'text') {
    shape.x = 10;
    shape.y = 30;
  } else if (kind === 'circ-anchor') {
    shape.x = 40;
    shape.y = 30;
  } else if (kind === 'path') {
    shape.stroke = '#000000';
    shape.fill = 'none';
  } else if (kind === 'curve') {
    shape.x1 = 0;
    shape.y1 = 0;
    shape.controlX = 40;
    shape.controlY = 30;
    shape.x2 = 80;
    shape.y2 = 0;
    shape.stroke = '#000000';
    shape.fill = 'none';
  } else if (kind === 'image') {
    shape.width = 60;
    shape.height = 60;
    shape.href = '';
    shape.scale = 'fit';
  }
  return shape;
}

export function copyAppearanceShape(shape: AppearanceShape): AppearanceShape {
  const extra: CircExtraAttribute[] = [];
  for (let i: number = 0; i < shape.extraAttributes.length; i++) {
    extra.push({ name: shape.extraAttributes[i].name, value: shape.extraAttributes[i].value });
  }
  const out: AppearanceShape = {
    kind: shape.kind,
    x: shape.x,
    y: shape.y,
    width: shape.width,
    height: shape.height,
    cornerRadius: shape.cornerRadius,
    cx: shape.cx,
    cy: shape.cy,
    rx: shape.rx,
    ry: shape.ry,
    x1: shape.x1,
    y1: shape.y1,
    x2: shape.x2,
    y2: shape.y2,
    points: shape.points,
    text: shape.text,
    stroke: shape.stroke,
    fill: shape.fill,
    strokeWidth: shape.strokeWidth,
    fontFamily: shape.fontFamily,
    fontSize: shape.fontSize,
    fontStyle: shape.fontStyle,
    fontWeight: shape.fontWeight,
    textAnchor: shape.textAnchor,
    facing: shape.facing,
    dir: shape.dir,
    pin: shape.pin,
    pathD: shape.pathD,
    controlX: shape.controlX,
    controlY: shape.controlY,
    href: shape.href,
    hrefAttribute: shape.hrefAttribute,
    scale: shape.scale,
    extraAttributes: extra,
    unknown: shape.unknown,
    unknownTag: shape.unknownTag,
    unknownRaw: shape.unknownRaw
  };
  return out;
}

export function copyAppearanceShapes(shapes: AppearanceShape[]): AppearanceShape[] {
  const out: AppearanceShape[] = [];
  for (let i: number = 0; i < shapes.length; i++) {
    out.push(copyAppearanceShape(shapes[i]));
  }
  return out;
}

export function appearanceShapeSummary(shape: AppearanceShape): string {
  if (shape.unknown) {
    return '保留原始节点 <' + shape.unknownTag + '>';
  }
  if (shape.kind === 'rect') {
    return '矩形 (' + shape.x + ',' + shape.y + ') ' + shape.width + '×' + shape.height;
  }
  if (shape.kind === 'ellipse') {
    return '椭圆 c(' + shape.cx + ',' + shape.cy + ') r(' + shape.rx + ',' + shape.ry + ')';
  }
  if (shape.kind === 'line') {
    return '直线 (' + shape.x1 + ',' + shape.y1 + ')-(' + shape.x2 + ',' + shape.y2 + ')';
  }
  if (shape.kind === 'polyline') {
    return '折线 ' + shape.points;
  }
  if (shape.kind === 'polygon') {
    return '多边形 ' + shape.points;
  }
  if (shape.kind === 'text') {
    return '文本 "' + shape.text + '" (' + shape.x + ',' + shape.y + ')';
  }
  if (shape.kind === 'circ-anchor') {
    return '锚点 (' + shape.x + ',' + shape.y + ') ' + shape.facing;
  }
  if (shape.kind === 'circ-port') {
    return '端口 (' + shape.x + ',' + shape.y + ') ' + shape.dir + ' pin=' + shape.pin;
  }
  if (shape.kind === 'path') {
    return '路径 ' + (shape.pathD.length > 32 ? shape.pathD.substring(0, 32) + '…' : shape.pathD);
  }
  if (shape.kind === 'curve') {
    return '曲线 (' + shape.x1 + ',' + shape.y1 + ') c(' + shape.controlX + ',' +
      shape.controlY + ') (' + shape.x2 + ',' + shape.y2 + ')';
  }
  if (shape.kind === 'image') {
    return '图片 (' + shape.x + ',' + shape.y + ') ' + shape.width + '×' + shape.height +
      (shape.href.length === 0 ? '（未设置源）' : ' ' + shape.href);
  }
  return shape.kind;
}

function outOfRange(value: number): boolean {
  return !Number.isSafeInteger(value) || value < -MAX_COORD || value > MAX_COORD;
}

function validateColor(value: string, label: string): string {
  if (value === 'none') {
    return '';
  }
  if (!/^#[0-9a-fA-F]{6}$/.test(value)) {
    return label + '格式应为 #RRGGBB 或 none';
  }
  return '';
}

function validateStroke(shape: AppearanceShape): string {
  const colorError: string = validateColor(shape.stroke, '描边色');
  if (colorError.length > 0) {
    return colorError;
  }
  if (!Number.isSafeInteger(shape.strokeWidth) || shape.strokeWidth < 0 ||
    shape.strokeWidth > 1000) {
    return '线宽必须在 0..1000 之间';
  }
  return '';
}

function validatePoints(raw: string, minPoints: number): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '顶点列表不能为空';
  }
  const tokens: string[] = trimmed.split(/[ ,\n\r\t]+/);
  if (tokens.length % 2 !== 0) {
    return '顶点坐标必须成对出现 x,y';
  }
  if (tokens.length / 2 < minPoints) {
    return '至少需要 ' + minPoints + ' 个顶点';
  }
  for (let i: number = 0; i < tokens.length; i++) {
    if (!/^-?\d+$/.test(tokens[i])) {
      return '顶点坐标必须为整数：' + tokens[i];
    }
    const value: number = Number(tokens[i]);
    if (outOfRange(value)) {
      return '顶点坐标超出范围';
    }
  }
  return '';
}

/** Returns an empty string when the shape is valid, otherwise an error message. */
export function validateAppearanceShape(shape: AppearanceShape): string {
  if (shape.unknown) {
    return shape.unknownRaw.length > 0 ? '' : '不支持的图形节点缺少原始 XML';
  }
  if (shape.kind === 'rect') {
    if (!Number.isSafeInteger(shape.width) || !Number.isSafeInteger(shape.height) ||
      shape.width <= 0 || shape.height <= 0 || shape.width > MAX_COORD ||
      shape.height > MAX_COORD) {
      return '宽高必须在 1..' + MAX_COORD + ' 之间';
    }
    if (!Number.isSafeInteger(shape.cornerRadius) || shape.cornerRadius < -1 ||
      shape.cornerRadius > MAX_COORD) {
      return '圆角半径必须在 0..' + MAX_COORD + ' 之间（-1 表示无圆角）';
    }
    if (outOfRange(shape.x) || outOfRange(shape.y)) {
      return '坐标超出范围';
    }
    const strokeError: string = validateStroke(shape);
    if (strokeError.length > 0) {
      return strokeError;
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'ellipse') {
    if (!Number.isSafeInteger(shape.rx) || !Number.isSafeInteger(shape.ry) ||
      shape.rx <= 0 || shape.ry <= 0 || shape.rx > MAX_COORD || shape.ry > MAX_COORD) {
      return '椭圆半径必须为正数';
    }
    if (outOfRange(shape.cx) || outOfRange(shape.cy)) {
      return '坐标超出范围';
    }
    const strokeError: string = validateStroke(shape);
    if (strokeError.length > 0) {
      return strokeError;
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'line') {
    if (outOfRange(shape.x1) || outOfRange(shape.y1) || outOfRange(shape.x2) ||
      outOfRange(shape.y2)) {
      return '坐标超出范围';
    }
    return validateStroke(shape);
  }
  if (shape.kind === 'polyline' || shape.kind === 'polygon') {
    const pointError: string = validatePoints(shape.points,
      shape.kind === 'polygon' ? 3 : 2);
    if (pointError.length > 0) {
      return pointError;
    }
    const strokeError: string = validateStroke(shape);
    if (strokeError.length > 0) {
      return strokeError;
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'text') {
    if (outOfRange(shape.x) || outOfRange(shape.y)) {
      return '坐标超出范围';
    }
    if (shape.text.length > 200) {
      return '文本长度不能超过 200';
    }
    if (!Number.isSafeInteger(shape.fontSize) || shape.fontSize < 1 || shape.fontSize > 500) {
      return '字号必须在 1..500 之间';
    }
    if (shape.fontFamily.trim().length === 0 || shape.fontFamily.length > 64) {
      return '字体名不能为空且不超过 64 字符';
    }
    if (shape.fontStyle !== 'plain' && shape.fontStyle !== 'italic') {
      return '字形只能是 plain 或 italic';
    }
    if (shape.fontWeight !== 'plain' && shape.fontWeight !== 'bold') {
      return '粗细只能是 plain 或 bold';
    }
    if (shape.textAnchor !== 'start' && shape.textAnchor !== 'middle' &&
      shape.textAnchor !== 'end') {
      return '对齐只能是 start/middle/end';
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'circ-anchor') {
    if (outOfRange(shape.x) || outOfRange(shape.y)) {
      return '坐标超出范围';
    }
    if (shape.facing !== 'east' && shape.facing !== 'south' && shape.facing !== 'west' &&
      shape.facing !== 'north') {
      return '朝向只能是 east/south/west/north';
    }
    return '';
  }
  if (shape.kind === 'circ-port') {
    if (outOfRange(shape.x) || outOfRange(shape.y)) {
      return '坐标超出范围';
    }
    if (shape.dir !== 'in' && shape.dir !== 'out') {
      return '端口方向只能是 in 或 out';
    }
    if (!/^-?\d+,-?\d+$/.test(shape.pin)) {
      return '引脚坐标格式应为 x,y';
    }
    return '';
  }
  if (shape.kind === 'path') {
    const pathError: string = validatePathData(shape.pathD);
    if (pathError.length > 0) {
      return pathError;
    }
    const strokeError: string = validateStroke(shape);
    if (strokeError.length > 0) {
      return strokeError;
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'curve') {
    if (outOfRange(shape.x1) || outOfRange(shape.y1) || outOfRange(shape.x2) ||
      outOfRange(shape.y2) || outOfRange(shape.controlX) || outOfRange(shape.controlY)) {
      return '坐标超出范围';
    }
    const strokeError: string = validateStroke(shape);
    if (strokeError.length > 0) {
      return strokeError;
    }
    return validateColor(shape.fill, '填充色');
  }
  if (shape.kind === 'image') {
    if (outOfRange(shape.x) || outOfRange(shape.y)) {
      return '坐标超出范围';
    }
    if (!Number.isSafeInteger(shape.width) || !Number.isSafeInteger(shape.height) ||
      shape.width <= 0 || shape.height <= 0 || shape.width > MAX_COORD ||
      shape.height > MAX_COORD) {
      return '宽高必须在 1..' + MAX_COORD + ' 之间';
    }
    if (shape.href.length > MAX_HREF_LENGTH) {
      return '图片地址过长（最多 ' + MAX_HREF_LENGTH + ' 字符）';
    }
    for (let i: number = 0; i < shape.href.length; i++) {
      const code: number = shape.href.charCodeAt(i);
      if (code < 0x20 || code === 0x7f) {
        return '图片地址不能包含控制字符';
      }
    }
    if (shape.scale.length > 32) {
      return '缩放参数过长';
    }
    return '';
  }
  return '未知图形类型：' + shape.kind;
}

function validatePathData(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '路径 d 不能为空';
  }
  if (trimmed.length > MAX_PATH_LENGTH) {
    return '路径 d 过长（最多 ' + MAX_PATH_LENGTH + ' 字符）';
  }
  if (!/^[MmLlHhVvQqCcSsTtZz0-9eE+\-.,\s]+$/.test(trimmed)) {
    return '路径 d 含不支持的字符';
  }
  const first: string = trimmed.charAt(0);
  if (first !== 'M' && first !== 'm') {
    return '路径 d 必须以 M 或 m 开头';
  }
  if (!/\d/.test(trimmed)) {
    return '路径 d 缺少坐标';
  }
  return '';
}

function escapeAttr(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&apos;').replace(/\r/g, '&#13;')
    .replace(/\n/g, '&#10;').replace(/\t/g, '&#9;');
}

function escapeText(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function attributeText(attrs: CircExtraAttribute[]): string {
  let out: string = '';
  for (let i: number = 0; i < attrs.length; i++) {
    out += ' ' + attrs[i].name + '="' + escapeAttr(attrs[i].value) + '"';
  }
  return out;
}

function serializeShape(shape: AppearanceShape): string {
  if (shape.unknown) {
    return shape.unknownRaw;
  }
  const attrs: CircExtraAttribute[] = [];
  const put = (name: string, value: string): void => {
    for (let i: number = 0; i < attrs.length; i++) {
      if (attrs[i].name === name) {
        return;
      }
    }
    attrs.push({ name: name, value: value });
  };
  if (shape.kind === 'rect') {
    put('x', String(shape.x));
    put('y', String(shape.y));
    put('width', String(shape.width));
    put('height', String(shape.height));
    if (shape.cornerRadius >= 0) {
      put('rx', String(shape.cornerRadius));
    }
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'ellipse') {
    put('cx', String(shape.cx));
    put('cy', String(shape.cy));
    put('rx', String(shape.rx));
    put('ry', String(shape.ry));
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'line') {
    put('x1', String(shape.x1));
    put('y1', String(shape.y1));
    put('x2', String(shape.x2));
    put('y2', String(shape.y2));
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'polyline' || shape.kind === 'polygon') {
    put('points', shape.points);
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'text') {
    put('x', String(shape.x));
    put('y', String(shape.y));
    put('fill', shape.fill);
    put('font-family', shape.fontFamily);
    put('font-size', String(shape.fontSize));
    put('font-style', shape.fontStyle);
    put('font-weight', shape.fontWeight);
    put('text-anchor', shape.textAnchor);
  } else if (shape.kind === 'circ-anchor') {
    put('x', String(shape.x));
    put('y', String(shape.y));
    put('facing', shape.facing);
  } else if (shape.kind === 'circ-port') {
    put('x', String(shape.x));
    put('y', String(shape.y));
    put('dir', shape.dir);
    put('pin', shape.pin);
  } else if (shape.kind === 'path') {
    put('d', shape.pathD);
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'curve') {
    put('d', 'M' + shape.x1 + ',' + shape.y1 + ' Q' + shape.controlX + ',' +
      shape.controlY + ' ' + shape.x2 + ',' + shape.y2);
    put('stroke', shape.stroke);
    put('fill', shape.fill);
    if (shape.strokeWidth !== 1) {
      put('stroke-width', String(shape.strokeWidth));
    }
  } else if (shape.kind === 'image') {
    put('x', String(shape.x));
    put('y', String(shape.y));
    put('width', String(shape.width));
    put('height', String(shape.height));
    if (shape.href.length > 0) {
      const key: string = shape.hrefAttribute.length > 0 ? shape.hrefAttribute : 'href';
      put(key, shape.href);
    }
    if (shape.scale.length > 0) {
      put('scale', shape.scale);
    }
  } else {
    throw new Error('不支持的图形类型：' + shape.kind);
  }
  for (let i: number = 0; i < shape.extraAttributes.length; i++) {
    put(shape.extraAttributes[i].name, shape.extraAttributes[i].value);
  }
  if (shape.kind === 'text') {
    return '<text' + attributeText(attrs) + '>' + escapeText(shape.text) + '</text>';
  }
  if (shape.kind === 'curve') {
    return '<path' + attributeText(attrs) + '/>';
  }
  return '<' + shape.kind + attributeText(attrs) + '/>';
}

function findAppearRaw(circuit: CircCircuit): string {
  const preserved: CircPreservedElement[] = circuit.preservedElements ?? [];
  for (let i: number = 0; i < preserved.length; i++) {
    if (preserved[i].name === 'appear') {
      return preserved[i].raw;
    }
  }
  return '';
}

function unknownShapeFromRaw(tag: string, raw: string): AppearanceShape {
  const shape: AppearanceShape = defaultAppearanceShape(SHAPE_UNKNOWN);
  shape.unknown = true;
  shape.unknownTag = tag;
  shape.unknownRaw = raw;
  return shape;
}

function parseIntAttr(attrs: Record<string, string>, key: string, fallback: number,
  required: boolean, consumed: Set<string>): number {
  const raw: string | undefined = attrs[key];
  if (raw === undefined) {
    if (required) {
      throw new Error('missing ' + key);
    }
    return fallback;
  }
  consumed.add(key);
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    if (required) {
      throw new Error('empty ' + key);
    }
    return fallback;
  }
  if (!/^-?\d+$/.test(trimmed)) {
    throw new Error('invalid integer ' + key);
  }
  return Number(trimmed);
}

function readColorAttr(attrs: Record<string, string>, key: string, fallback: string,
  consumed: Set<string>): string {
  const raw: string | undefined = attrs[key];
  if (raw === undefined) {
    return fallback;
  }
  consumed.add(key);
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return fallback;
  }
  return trimmed.toLowerCase() === 'none' ? 'none' : trimmed;
}

function readStringAttr(attrs: Record<string, string>, key: string, fallback: string,
  consumed: Set<string>): string {
  const raw: string | undefined = attrs[key];
  if (raw === undefined) {
    return fallback;
  }
  consumed.add(key);
  return raw.length === 0 ? fallback : raw;
}

function parseShapeElement(element: XmlElement): AppearanceShape {
  const tag: string = element.name;
  const attrs: Record<string, string> = element.attributes;
  const consumed: Set<string> = new Set<string>();
  let shape: AppearanceShape;
  if (tag === 'rect') {
    shape = defaultAppearanceShape('rect');
    shape.x = parseIntAttr(attrs, 'x', 0, true, consumed);
    shape.y = parseIntAttr(attrs, 'y', 0, true, consumed);
    shape.width = parseIntAttr(attrs, 'width', 60, true, consumed);
    shape.height = parseIntAttr(attrs, 'height', 40, true, consumed);
    shape.cornerRadius = parseIntAttr(attrs, 'rx', -1, false, consumed);
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'ellipse') {
    shape = defaultAppearanceShape('ellipse');
    shape.cx = parseIntAttr(attrs, 'cx', 0, true, consumed);
    shape.cy = parseIntAttr(attrs, 'cy', 0, true, consumed);
    shape.rx = parseIntAttr(attrs, 'rx', 30, true, consumed);
    shape.ry = parseIntAttr(attrs, 'ry', 20, true, consumed);
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'line') {
    shape = defaultAppearanceShape('line');
    shape.x1 = parseIntAttr(attrs, 'x1', 0, true, consumed);
    shape.y1 = parseIntAttr(attrs, 'y1', 0, true, consumed);
    shape.x2 = parseIntAttr(attrs, 'x2', 0, true, consumed);
    shape.y2 = parseIntAttr(attrs, 'y2', 0, true, consumed);
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'polyline' || tag === 'polygon') {
    shape = defaultAppearanceShape(tag);
    const points: string | undefined = attrs['points'];
    if (points === undefined) {
      throw new Error('missing points');
    }
    consumed.add('points');
    shape.points = points;
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'text') {
    shape = defaultAppearanceShape('text');
    shape.x = parseIntAttr(attrs, 'x', 0, true, consumed);
    shape.y = parseIntAttr(attrs, 'y', 0, true, consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    consumed.add('stroke');
    consumed.add('stroke-width');
    consumed.add('stroke-opacity');
    consumed.add('fill-opacity');
    shape.fontFamily = readStringAttr(attrs, 'font-family', 'SansSerif', consumed);
    shape.fontSize = parseIntAttr(attrs, 'font-size', 12, false, consumed);
    shape.fontStyle = readStringAttr(attrs, 'font-style', 'plain', consumed);
    shape.fontWeight = readStringAttr(attrs, 'font-weight', 'plain', consumed);
    shape.textAnchor = readStringAttr(attrs, 'text-anchor', 'start', consumed);
    shape.text = element.text;
  } else if (tag === 'circ-anchor' || tag === 'circ-origin') {
    shape = defaultAppearanceShape('circ-anchor');
    if (attrs['width'] !== undefined && attrs['height'] !== undefined) {
      const px: number = parseIntAttr(attrs, 'x', 0, true, consumed);
      const py: number = parseIntAttr(attrs, 'y', 0, true, consumed);
      const w: number = parseIntAttr(attrs, 'width', 0, true, consumed);
      const h: number = parseIntAttr(attrs, 'height', 0, true, consumed);
      shape.x = Math.round(px + w / 2);
      shape.y = Math.round(py + h / 2);
    } else {
      consumed.add('width');
      consumed.add('height');
      shape.x = parseIntAttr(attrs, 'x', 0, true, consumed);
      shape.y = parseIntAttr(attrs, 'y', 0, true, consumed);
    }
    shape.facing = readStringAttr(attrs, 'facing', 'east', consumed);
  } else if (tag === 'circ-port') {
    shape = defaultAppearanceShape('circ-port');
    if (attrs['width'] !== undefined && attrs['height'] !== undefined) {
      const px: number = parseIntAttr(attrs, 'x', 0, true, consumed);
      const py: number = parseIntAttr(attrs, 'y', 0, true, consumed);
      const w: number = parseIntAttr(attrs, 'width', 0, true, consumed);
      const h: number = parseIntAttr(attrs, 'height', 0, true, consumed);
      shape.x = Math.round(px + w / 2);
      shape.y = Math.round(py + h / 2);
    } else {
      consumed.add('width');
      consumed.add('height');
      shape.x = parseIntAttr(attrs, 'x', 0, true, consumed);
      shape.y = parseIntAttr(attrs, 'y', 0, true, consumed);
    }
    shape.dir = readStringAttr(attrs, 'dir', 'in', consumed);
    const pin: string | undefined = attrs['pin'];
    if (pin === undefined) {
      throw new Error('missing pin');
    }
    consumed.add('pin');
    shape.pin = pin;
  } else if (tag === 'path') {
    shape = defaultAppearanceShape('path');
    const d: string | undefined = attrs['d'];
    if (d === undefined) {
      throw new Error('missing d');
    }
    consumed.add('d');
    shape.pathD = d;
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'curve') {
    shape = defaultAppearanceShape('curve');
    shape.x1 = parseIntAttr(attrs, 'x1', 0, true, consumed);
    shape.y1 = parseIntAttr(attrs, 'y1', 0, true, consumed);
    shape.x2 = parseIntAttr(attrs, 'x2', 0, true, consumed);
    shape.y2 = parseIntAttr(attrs, 'y2', 0, true, consumed);
    if (attrs['cx'] !== undefined && attrs['cy'] !== undefined) {
      shape.controlX = parseIntAttr(attrs, 'cx', 0, true, consumed);
      shape.controlY = parseIntAttr(attrs, 'cy', 0, true, consumed);
    } else if (attrs['controlX'] !== undefined && attrs['controlY'] !== undefined) {
      shape.controlX = parseIntAttr(attrs, 'controlX', 0, true, consumed);
      shape.controlY = parseIntAttr(attrs, 'controlY', 0, true, consumed);
    } else if (attrs['control-x'] !== undefined && attrs['control-y'] !== undefined) {
      shape.controlX = parseIntAttr(attrs, 'control-x', 0, true, consumed);
      shape.controlY = parseIntAttr(attrs, 'control-y', 0, true, consumed);
    } else {
      throw new Error('missing control point');
    }
    shape.stroke = readColorAttr(attrs, 'stroke', 'none', consumed);
    shape.fill = readColorAttr(attrs, 'fill', '#000000', consumed);
    shape.strokeWidth = parseIntAttr(attrs, 'stroke-width', 1, false, consumed);
  } else if (tag === 'image') {
    shape = defaultAppearanceShape('image');
    shape.x = parseIntAttr(attrs, 'x', 0, true, consumed);
    shape.y = parseIntAttr(attrs, 'y', 0, true, consumed);
    shape.width = parseIntAttr(attrs, 'width', 60, true, consumed);
    shape.height = parseIntAttr(attrs, 'height', 60, true, consumed);
    shape.scale = readStringAttr(attrs, 'scale', '', consumed);
    if (attrs['href'] !== undefined) {
      consumed.add('href');
      shape.hrefAttribute = 'href';
      shape.href = attrs['href'];
    } else if (attrs['xlink:href'] !== undefined) {
      consumed.add('xlink:href');
      shape.hrefAttribute = 'xlink:href';
      shape.href = attrs['xlink:href'];
    } else {
      shape.hrefAttribute = 'href';
      shape.href = '';
    }
  } else {
    return unknownShapeFromRaw(tag, element.raw);
  }
  const keys: string[] = Object.keys(attrs);
  for (let i: number = 0; i < keys.length; i++) {
    if (!consumed.has(keys[i])) {
      shape.extraAttributes.push({ name: keys[i], value: attrs[keys[i]] });
    }
  }
  if (validateAppearanceShape(shape).length > 0) {
    return unknownShapeFromRaw(tag, element.raw);
  }
  return shape;
}

export function readAppearanceShapes(circuit: CircCircuit): AppearanceShapesState {
  const raw: string = findAppearRaw(circuit);
  if (raw.length === 0) {
    return { shapes: [], hasAppear: false, unsupportedCount: 0 };
  }
  const shapes: AppearanceShape[] = [];
  let unsupported: number = 0;
  try {
    const root: XmlElement = parseXml(raw);
    for (let i: number = 0; i < root.orderedChildren.length; i++) {
      const entry: XmlOrderedChild = root.orderedChildren[i];
      const child: XmlElement | null = entry.element;
      if (child === null) {
        const saved: CircPreservedElement | null = entry.preserved;
        if (saved !== null && saved.raw.trim().length > 0) {
          shapes.push(unknownShapeFromRaw(saved.name, saved.raw));
          unsupported++;
        }
        continue;
      }
      const parsed: AppearanceShape = parseShapeElement(child);
      if (parsed.unknown) {
        unsupported++;
      }
      shapes.push(parsed);
    }
  } catch (err) {
    return { shapes: [unknownShapeFromRaw('appear', raw)], hasAppear: true, unsupportedCount: 1 };
  }
  return { shapes: shapes, hasAppear: true, unsupportedCount: unsupported };
}

export function withAppearanceShapes(circuit: CircCircuit, shapes: AppearanceShape[]): CircCircuit {
  const oldRaw: string = findAppearRaw(circuit);
  let appearAttrs: Record<string, string> = {};
  if (oldRaw.length > 0) {
    try {
      const root: XmlElement = parseXml(oldRaw);
      appearAttrs = root.attributes;
    } catch (err) {
      appearAttrs = {};
    }
  }
  let newRaw: string = '';
  if (shapes.length > 0) {
    const attrList: CircExtraAttribute[] = [];
    const attrKeys: string[] = Object.keys(appearAttrs);
    for (let i: number = 0; i < attrKeys.length; i++) {
      attrList.push({ name: attrKeys[i], value: appearAttrs[attrKeys[i]] });
    }
    let body: string = '';
    for (let i: number = 0; i < shapes.length; i++) {
      const error: string = validateAppearanceShape(shapes[i]);
      if (error.length > 0) {
        throw new Error('图形 #' + (i + 1) + '：' + error);
      }
      body += serializeShape(shapes[i]);
    }
    newRaw = '<appear' + attributeText(attrList) + '>' + body + '</appear>';
  }
  return withAppearRaw(circuit, newRaw.length > 0 ? newRaw : null);
}

function withAppearRaw(circuit: CircCircuit, newRaw: string | null): CircCircuit {
  const oldPreserved: CircPreservedElement[] = circuit.preservedElements ?? [];
  let replacement: CircPreservedElement | null = null;
  if (newRaw !== null) {
    replacement = { name: 'appear', raw: newRaw };
  }
  const preservedOut: CircPreservedElement[] = [];
  let preservedReplaced: boolean = false;
  for (let i: number = 0; i < oldPreserved.length; i++) {
    if (oldPreserved[i].name === 'appear') {
      if (!preservedReplaced && replacement !== null) {
        preservedOut.push(replacement);
        preservedReplaced = true;
      }
      continue;
    }
    preservedOut.push({ name: oldPreserved[i].name, raw: oldPreserved[i].raw });
  }
  if (replacement !== null && !preservedReplaced) {
    preservedOut.unshift(replacement);
  }
  let partsOut: CircCircuitPart[] | undefined = undefined;
  if (circuit.parts !== undefined) {
    partsOut = [];
    let partReplaced: boolean = false;
    for (let i: number = 0; i < circuit.parts.length; i++) {
      const part: CircCircuitPart = circuit.parts[i];
      if (part.kind === 'preserved' && part.preserved !== undefined &&
        part.preserved.name === 'appear') {
        if (!partReplaced && replacement !== null) {
          const copy: CircCircuitPart = {
            kind: 'preserved', index: part.index, key: part.key, preserved: replacement
          };
          partsOut.push(copy);
          partReplaced = true;
        }
        continue;
      }
      const copy: CircCircuitPart = { kind: part.kind, index: part.index, key: part.key };
      if (part.preserved !== undefined) {
        copy.preserved = { name: part.preserved.name, raw: part.preserved.raw };
      }
      partsOut.push(copy);
    }
    if (replacement !== null && !partReplaced) {
      let insertAt: number = partsOut.length;
      for (let i: number = 0; i < partsOut.length; i++) {
        if (partsOut[i].kind === 'component' || partsOut[i].kind === 'wire') {
          insertAt = i;
          break;
        }
      }
      partsOut.splice(insertAt, 0, {
        kind: 'preserved', index: -1, key: '', preserved: replacement
      });
    }
  }
  const attributes: Record<string, string> = cloneAttributes(circuit.attributes);
  const out: CircCircuit = {
    name: circuit.name,
    attributes: attributes,
    components: circuit.components.slice(),
    wires: circuit.wires.slice(),
    preservedElements: preservedOut,
    extraAttributes: cloneExtraAttributes(circuit.extraAttributes)
  };
  if (partsOut !== undefined) {
    out.parts = partsOut;
  }
  return out;
}
