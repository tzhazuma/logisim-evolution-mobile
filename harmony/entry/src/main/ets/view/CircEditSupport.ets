/**
 * Helpers for the HarmonyOS .circ structure editor: rawfile component catalog
 * loading/search, default attributes for newly placed components and simple
 * world-space hit boxes shared with the canvas.
 */

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import type { CircCircuit, CircComponent, CircPoint } from '../core/CircProject';

export const CATALOG_RAWFILE: string = 'component-catalog.json';
export const EDIT_GRID: number = 10;

export interface CatalogEntry {
  library: string;
  componentName: string;
  category: string;
  sourcePath: string;
}

export interface EditBox {
  x: number;
  y: number;
  w: number;
  h: number;
}

const GATE_INPUT_NAMES: string[] = [
  'AND Gate', 'OR Gate', 'XOR Gate', 'NAND Gate', 'NOR Gate',
  'XNOR Gate', 'Odd Parity', 'Even Parity'
];

/** Loads and validates shared/component-catalog.json from rawfile. */
export async function loadComponentCatalog(context: common.UIAbilityContext): Promise<CatalogEntry[]> {
  const raw: Uint8Array = await context.resourceManager.getRawFileContent(CATALOG_RAWFILE);
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  const text: string = decoder.decodeToString(raw);
  return parseComponentCatalog(text);
}

export function parseComponentCatalog(text: string): CatalogEntry[] {
  const parsed: Object = JSON.parse(text) as Object;
  if (!Array.isArray(parsed)) {
    throw new Error('器件目录必须是 JSON 数组');
  }
  const rawList: CatalogEntry[] = parsed as CatalogEntry[];
  const out: CatalogEntry[] = [];
  for (let i: number = 0; i < rawList.length; i++) {
    const item: CatalogEntry = rawList[i];
    if (item === null || item === undefined || typeof item.library !== 'string' ||
      typeof item.componentName !== 'string' || item.library.length === 0 ||
      item.componentName.length === 0) {
      throw new Error('器件目录第 ' + i + ' 项缺少 library/componentName');
    }
    const category: string = typeof item.category === 'string' ? item.category : item.library;
    const sourcePath: string = typeof item.sourcePath === 'string' ? item.sourcePath : '';
    out.push({
      library: item.library,
      componentName: item.componentName,
      category: category,
      sourcePath: sourcePath
    });
  }
  if (out.length === 0) {
    throw new Error('器件目录为空');
  }
  return out;
}

export function catalogLibraries(entries: CatalogEntry[]): string[] {
  const out: string[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    if (out.indexOf(entries[i].library) < 0) {
      out.push(entries[i].library);
    }
  }
  return out;
}

export function filterCatalog(entries: CatalogEntry[], query: string,
  library: string): CatalogEntry[] {
  const needle: string = query.trim().toLowerCase();
  const out: CatalogEntry[] = [];
  for (let i: number = 0; i < entries.length; i++) {
    const entry: CatalogEntry = entries[i];
    if (library.length > 0 && entry.library !== library) {
      continue;
    }
    if (needle.length > 0) {
      const haystack: string = (entry.componentName + ' ' + entry.library + ' ' +
        entry.category).toLowerCase();
      if (haystack.indexOf(needle) < 0) {
        continue;
      }
    }
    out.push(entry);
  }
  return out;
}

export function snapToGrid(value: number): number {
  return Math.round(value / EDIT_GRID) * EDIT_GRID;
}

function hasPinLabel(circuit: CircCircuit, label: string): boolean {
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    if (component.name === 'Pin' && component.attributes['label'] === label) {
      return true;
    }
  }
  return false;
}

function hasProbeLabel(circuit: CircCircuit, label: string): boolean {
  for (let i: number = 0; i < circuit.components.length; i++) {
    const component: CircComponent = circuit.components[i];
    if (component.name === 'Probe' && component.attributes['label'] === label) {
      return true;
    }
  }
  return false;
}

function nextPinLabel(circuit: CircCircuit): string {
  for (let i: number = 0; i < 26; i++) {
    const candidate: string = String.fromCharCode(65 + i);
    if (!hasPinLabel(circuit, candidate)) {
      return candidate;
    }
  }
  let suffix: number = 1;
  while (hasPinLabel(circuit, 'P' + suffix)) {
    suffix++;
  }
  return 'P' + suffix;
}

function nextProbeLabel(circuit: CircCircuit): string {
  let suffix: number = 1;
  while (hasProbeLabel(circuit, 'P' + suffix)) {
    suffix++;
  }
  return 'P' + suffix;
}

/** Sensible default attributes so a catalog component maps immediately. */
export function defaultComponentAttributes(circuit: CircCircuit,
  componentName: string): Record<string, string> {
  const attributes: Record<string, string> = {};
  if (componentName === 'Pin') {
    attributes['label'] = nextPinLabel(circuit);
    attributes['facing'] = 'east';
    attributes['output'] = 'false';
    attributes['width'] = '1';
  } else if (componentName === 'Probe') {
    attributes['label'] = nextProbeLabel(circuit);
    attributes['width'] = '1';
  } else if (componentName === 'NOT Gate' || componentName === 'Buffer') {
    attributes['facing'] = 'east';
    attributes['width'] = '1';
  } else if (GATE_INPUT_NAMES.indexOf(componentName) >= 0) {
    attributes['facing'] = 'east';
    attributes['size'] = '50';
    attributes['width'] = '1';
    attributes['inputs'] = '2';
  }
  return attributes;
}

/** Hit box of a component in circuit coordinates; loc overrides for drag preview. */
export function editComponentBox(component: CircComponent, loc: CircPoint): EditBox {
  if (component.name === 'Pin') {
    const facing: string = component.attributes['facing'] !== undefined ?
      component.attributes['facing'] : 'east';
    if (facing === 'west') {
      return { x: loc.x, y: loc.y - 20, w: 44, h: 40 };
    }
    if (facing === 'north') {
      return { x: loc.x - 20, y: loc.y, w: 40, h: 44 };
    }
    if (facing === 'south') {
      return { x: loc.x - 20, y: loc.y - 44, w: 40, h: 44 };
    }
    return { x: loc.x - 44, y: loc.y - 20, w: 44, h: 40 };
  }
  if (component.name === 'Probe') {
    return { x: loc.x + 6, y: loc.y - 20, w: 40, h: 64 };
  }
  const sizeRaw: string | undefined = component.attributes['size'];
  const parsed: number = sizeRaw !== undefined ? Number(sizeRaw) : 50;
  const size: number = Number.isFinite(parsed) && parsed > 0 ? parsed : 50;
  const halfH: number = Math.max(20, size * 0.6);
  return { x: loc.x - size - 8, y: loc.y - halfH - 8, w: size + 24, h: halfH * 2 + 16 };
}

export function pointInEditBox(point: CircPoint, box: EditBox): boolean {
  return point.x >= box.x && point.x <= box.x + box.w &&
    point.y >= box.y && point.y <= box.y + box.h;
}
