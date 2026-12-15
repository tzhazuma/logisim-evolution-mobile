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
  return cloneCircuit(circuit, attributes);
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
