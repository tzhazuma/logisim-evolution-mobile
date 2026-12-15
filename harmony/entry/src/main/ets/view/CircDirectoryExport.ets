/**
 * HarmonyOS per-file batch directory export helper.
 *
 * The DocumentViewPicker in the current SDK exposes only document save/select
 * (no folder picker), so directory batch export writes every circuit file
 * individually into the app sandbox under filesDir/circuit-exports/<name>-<ts>
 * using CircBatchExporter.writeDirectory and reports the resulting path.
 */

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import type { CircProject, CircCircuit } from '../core/CircProject';
import type { CircuitMappingResult } from '../core/CircSimulationMapper';
import { CircBatchExporter } from './BatchCircuitExporter';
import { CircBatchItem } from './BatchCircuitExporter';
import { SvgCircuitExporter } from './SvgCircuitExporter';

export interface DirectoryExportResult {
  directory: string;
  fileCount: number;
  fileNames: string[];
}

const ALLOWED_NAME_CHARS: string = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.';

export class CircDirectoryExporter {
  /** Builds one UTF-8 SVG item per non-empty circuit with unique file names. */
  static buildSvgItems(project: CircProject, mapping: CircuitMappingResult | null,
    currentCircuitName: string): CircBatchItem[] {
    const circuits: CircCircuit[] = project.circuits;
    const requested: string[] = [];
    const selected: CircCircuit[] = [];
    for (let i: number = 0; i < circuits.length; i++) {
      const circuit: CircCircuit = circuits[i];
      if (circuit.components.length === 0 && circuit.wires.length === 0) {
        continue;
      }
      const base: string = circuit.name.length > 0 ? circuit.name : 'circuit';
      requested.push(CircDirectoryExporter.withExtension(base, '.svg'));
      selected.push(circuit);
    }
    const names: string[] = CircDirectoryExporter.uniqueNames(requested);
    const encoder: util.TextEncoder = new util.TextEncoder();
    const items: CircBatchItem[] = [];
    for (let i: number = 0; i < selected.length; i++) {
      const circuit: CircCircuit = selected[i];
      const circuitMapping: CircuitMappingResult | null =
        circuit.name === currentCircuitName ? mapping : null;
      const text: string = SvgCircuitExporter.export(circuit, circuitMapping);
      const bytes: Uint8Array = encoder.encodeInto(text);
      items.push(new CircBatchItem(names[i], bytes));
    }
    return items;
  }

  /**
   * Writes every item individually into a fresh sandbox directory and returns
   * the directory path and written file names.
   */
  static async writeItems(context: common.Context, items: CircBatchItem[],
    baseName: string): Promise<DirectoryExportResult> {
    if (items === null || items === undefined || items.length === 0) {
      throw new Error('没有可导出的电路');
    }
    const safeBase: string = CircDirectoryExporter.sanitizeName(baseName, 'circuits');
    const directory: string = context.filesDir + '/circuit-exports/' + safeBase + '-' +
      String(Date.now());
    const paths: string[] = await CircBatchExporter.writeDirectory(directory, items);
    return { directory: directory, fileCount: paths.length, fileNames: paths };
  }

  /** Packs directory export items into a ZIP saved through the system picker. */
  static async saveZip(context: common.Context, items: CircBatchItem[],
    baseName: string): Promise<string | null> {
    if (items === null || items === undefined || items.length === 0) {
      throw new Error('没有可导出的电路');
    }
    const safeBase: string = CircDirectoryExporter.sanitizeName(baseName, 'circuits');
    return CircBatchExporter.saveZip(context, items, safeBase + '_dir');
  }

  /** Builds a compact file-list summary (base names) for status messages. */
  static summary(result: DirectoryExportResult): string {
    if (result === null || result === undefined || result.fileNames.length === 0) {
      return '（无文件）';
    }
    const names: string[] = [];
    const limit: number = Math.min(result.fileNames.length, 8);
    for (let i: number = 0; i < limit; i++) {
      const path: string = result.fileNames[i];
      const slash: number = path.lastIndexOf('/');
      names.push(slash >= 0 ? path.substring(slash + 1) : path);
    }
    const suffix: string = result.fileNames.length > limit ? ' 等' : '';
    return names.join('、') + suffix;
  }

  /** Sanitizes a file/directory name for per-file exports. */
  static sanitizeName(name: string, fallback: string): string {
    const source: string = name === null || name === undefined ? '' : name.trim();
    let safe: string = '';
    for (let i: number = 0; i < source.length && safe.length < 64; i++) {
      const ch: string = source.charAt(i);
      safe += ALLOWED_NAME_CHARS.indexOf(ch) >= 0 ? ch : '_';
    }
    safe = safe.replace(/\.+$/, '');
    if (safe.length === 0 || safe === '.' || safe === '..') {
      return fallback;
    }
    return safe;
  }

  private static withExtension(name: string, extension: string): string {
    const source: string = name === null || name === undefined ? '' : name.trim();
    if (source.toLowerCase().endsWith(extension)) {
      return source;
    }
    return source + extension;
  }

  private static uniqueNames(requested: string[]): string[] {
    const used: Map<string, number> = new Map<string, number>();
    const result: string[] = [];
    for (let i: number = 0; i < requested.length; i++) {
      const raw: string = requested[i];
      const dot: number = raw.lastIndexOf('.');
      const hasExt: boolean = dot > 0;
      const basePart: string = CircDirectoryExporter.sanitizeName(
        hasExt ? raw.substring(0, dot) : raw, 'circuit');
      const suffix: string = hasExt ? raw.substring(dot) : '';
      let candidate: string = basePart + suffix;
      let count: number = 1;
      while (used.has(candidate)) {
        count++;
        candidate = basePart + '-' + String(count) + suffix;
      }
      used.set(candidate, 1);
      result.push(candidate);
    }
    return result;
  }
}
