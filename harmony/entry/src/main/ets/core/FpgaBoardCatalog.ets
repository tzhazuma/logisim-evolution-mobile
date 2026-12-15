/**
 * Logisim Mobile - FPGA board catalog and rawfile library loader.
 *
 * The catalog mirrors shared/board-catalog.json (format
 * "logisim-board-catalog", version 1). Board XML resources live under the
 * HarmonyOS rawfile tree at boards/<id>.xml. No filesystem API is used here:
 * callers pass rawfile text in, which keeps this core usable from both the
 * app and the temporary Node self-check.
 */

import { FpgaBoard, FpgaBoardError, parseFpgaBoardXml } from './FpgaBoardModel';

export class FpgaCatalogBoardEntry {
  readonly id: string;
  readonly name: string;
  readonly description: string;
  readonly sourcePath: string;
  readonly sourceRoot: string;
  readonly rawfilePath: string;
  readonly ioComponentCount: number;
  readonly ioPinCount: number;

  constructor(id: string, name: string, description: string, sourcePath: string,
    sourceRoot: string, rawfilePath: string, ioComponentCount: number,
    ioPinCount: number) {
    this.id = id;
    this.name = name;
    this.description = description;
    this.sourcePath = sourcePath;
    this.sourceRoot = sourceRoot;
    this.rawfilePath = rawfilePath;
    this.ioComponentCount = ioComponentCount;
    this.ioPinCount = ioPinCount;
  }
}

export class FpgaBoardCatalog {
  readonly format: string;
  readonly version: number;
  readonly declaredBoardCount: number;
  readonly declaredTotalIoComponents: number;
  readonly declaredTotalIoPins: number;
  readonly entries: FpgaCatalogBoardEntry[];

  constructor(format: string, version: number, declaredBoardCount: number,
    declaredTotalIoComponents: number, declaredTotalIoPins: number,
    entries: FpgaCatalogBoardEntry[]) {
    this.format = format;
    this.version = version;
    this.declaredBoardCount = declaredBoardCount;
    this.declaredTotalIoComponents = declaredTotalIoComponents;
    this.declaredTotalIoPins = declaredTotalIoPins;
    this.entries = entries;
  }

  entry(id: string): FpgaCatalogBoardEntry | null {
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].id === id) {
        return this.entries[i];
      }
    }
    return null;
  }

  ids(): string[] {
    const out: string[] = [];
    for (let i: number = 0; i < this.entries.length; i++) {
      out.push(this.entries[i].id);
    }
    return out;
  }

  static parse(text: string): FpgaBoardCatalog {
    let parsed: object;
    try {
      parsed = JSON.parse(text) as object;
    } catch (err) {
      const message: string = err instanceof Error ? err.message : String(err);
      throw new FpgaBoardError('board catalog is not valid JSON: ' + message,
        'board-catalog.json', 0);
    }
    if (parsed === null || typeof parsed !== 'object' ||
      Array.isArray(parsed)) {
      throw new FpgaBoardError('board catalog root must be a JSON object',
        'board-catalog.json', 0);
    }
    const record: Record<string, Object> = parsed as Record<string, Object>;
    const formatValue: Object | undefined = record['format'];
    if (formatValue !== 'logisim-board-catalog') {
      throw new FpgaBoardError('board catalog format must be "logisim-board-catalog"',
        'board-catalog.json', 0);
    }
    const versionValue: Object | undefined = record['version'];
    if (typeof versionValue !== 'number' || versionValue !== 1) {
      throw new FpgaBoardError('board catalog version must be 1',
        'board-catalog.json', 0);
    }
    const statsValue: Object | undefined = record['stats'];
    if (statsValue === null || statsValue === undefined ||
      typeof statsValue !== 'object' || Array.isArray(statsValue)) {
      throw new FpgaBoardError('board catalog is missing its stats object',
        'board-catalog.json', 0);
    }
    const stats: Record<string, Object> = statsValue as Record<string, Object>;
    const boardCount: number = FpgaBoardCatalog.numberField(stats,
      'boardCount', 'stats');
    const totalIoComponents: number = FpgaBoardCatalog.numberField(stats,
      'totalIoComponents', 'stats');
    const totalIoPins: number = FpgaBoardCatalog.numberField(stats,
      'totalIoPins', 'stats');
    const boardsValue: Object | undefined = record['boards'];
    if (boardsValue === null || boardsValue === undefined ||
      !Array.isArray(boardsValue)) {
      throw new FpgaBoardError('board catalog is missing its boards array',
        'board-catalog.json', 0);
    }
    const rawBoards: Object[] = boardsValue as Object[];
    if (rawBoards.length !== boardCount) {
      throw new FpgaBoardError('board catalog stats.boardCount is ' + boardCount +
        ' but boards has ' + rawBoards.length + ' entries',
        'board-catalog.json', 0);
    }
    const entries: FpgaCatalogBoardEntry[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < rawBoards.length; i++) {
      const item: Object = rawBoards[i];
      if (item === null || typeof item !== 'object' || Array.isArray(item)) {
        throw new FpgaBoardError('board catalog entry #' + i +
          ' must be an object', 'board-catalog.json', 0);
      }
      const boardRecord: Record<string, Object> = item as Record<string, Object>;
      const id: string = FpgaBoardCatalog.stringField(boardRecord, 'id',
        'boards[' + i + ']');
      if (!/^[A-Za-z0-9._-]+$/.test(id)) {
        throw new FpgaBoardError('board catalog id "' + id +
          '" is not a safe resource name', 'board-catalog.json', 0);
      }
      if (seen.has(id)) {
        throw new FpgaBoardError('board catalog has duplicate id "' + id + '"',
          'board-catalog.json', 0);
      }
      seen.add(id);
      const name: string = FpgaBoardCatalog.stringField(boardRecord, 'name',
        'boards[' + i + ']');
      const description: string = FpgaBoardCatalog.stringField(boardRecord,
        'description', 'boards[' + i + ']');
      const sourcePath: string = FpgaBoardCatalog.stringField(boardRecord,
        'sourcePath', 'boards[' + i + ']');
      const sourceRoot: string = FpgaBoardCatalog.stringField(boardRecord,
        'sourceRoot', 'boards[' + i + ']');
      let componentCount: number = 0;
      let pinCount: number = 0;
      const ioValue: Object | undefined = boardRecord['ioResources'];
      if (ioValue !== undefined && ioValue !== null &&
        typeof ioValue === 'object' && !Array.isArray(ioValue)) {
        const io: Record<string, Object> = ioValue as Record<string, Object>;
        componentCount = FpgaBoardCatalog.optionalNumberField(io,
          'componentCount');
        pinCount = FpgaBoardCatalog.optionalNumberField(io, 'totalPins');
      }
      entries.push(new FpgaCatalogBoardEntry(id, name, description, sourcePath,
        sourceRoot, 'boards/' + id + '.xml', componentCount, pinCount));
    }
    return new FpgaBoardCatalog('logisim-board-catalog', 1, boardCount,
      totalIoComponents, totalIoPins, entries);
  }

  private static stringField(record: Record<string, Object>, key: string,
    context: string): string {
    const value: Object | undefined = record[key];
    if (typeof value !== 'string' || value.length === 0) {
      throw new FpgaBoardError('board catalog ' + context + '.' + key +
        ' must be a non-empty string', 'board-catalog.json', 0);
    }
    return value;
  }

  private static numberField(record: Record<string, Object>, key: string,
    context: string): number {
    const value: Object | undefined = record[key];
    if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
      throw new FpgaBoardError('board catalog ' + context + '.' + key +
        ' must be a non-negative integer', 'board-catalog.json', 0);
    }
    return value;
  }

  private static optionalNumberField(record: Record<string, Object>,
    key: string): number {
    const value: Object | undefined = record[key];
    if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
      return 0;
    }
    return value;
  }
}

/** One rawfile resource passed to the loader. */
export class FpgaBoardResource {
  readonly path: string;
  readonly text: string;

  constructor(path: string, text: string) {
    this.path = path;
    this.text = text;
  }
}

function normalizeResourcePath(path: string): string {
  let normalized: string = path.replace(/\\/g, '/');
  while (normalized.startsWith('./')) {
    normalized = normalized.substring(2);
  }
  while (normalized.startsWith('/')) {
    normalized = normalized.substring(1);
  }
  return normalized;
}

function resourceBasename(path: string): string {
  const normalized: string = normalizeResourcePath(path);
  const slash: number = normalized.lastIndexOf('/');
  return slash >= 0 ? normalized.substring(slash + 1) : normalized;
}

/** A catalog plus all parsed board models, keyed by catalog id. */
export class FpgaBoardLibrary {
  readonly catalog: FpgaBoardCatalog;
  readonly boards: FpgaBoard[];

  constructor(catalog: FpgaBoardCatalog, boards: FpgaBoard[]) {
    this.catalog = catalog;
    this.boards = boards.slice();
  }

  board(id: string): FpgaBoard | null {
    for (let i: number = 0; i < this.boards.length; i++) {
      if (this.boards[i].id === id) {
        return this.boards[i];
      }
    }
    return null;
  }

  ids(): string[] {
    const out: string[] = [];
    for (let i: number = 0; i < this.boards.length; i++) {
      out.push(this.boards[i].id);
    }
    return out;
  }

  totalIoComponents(): number {
    let total: number = 0;
    for (let i: number = 0; i < this.boards.length; i++) {
      total += this.boards[i].components.length;
    }
    return total;
  }

  totalIoPins(): number {
    let total: number = 0;
    for (let i: number = 0; i < this.boards.length; i++) {
      total += this.boards[i].pins.length;
    }
    return total;
  }

  /**
   * Loads every catalog board from supplied rawfile texts. Missing XMLs,
   * duplicate/ambiguous resource basenames and root-name mismatches throw
   * FpgaBoardError instead of silently skipping boards.
   */
  static load(catalogText: string, resources: FpgaBoardResource[]): FpgaBoardLibrary {
    const catalog: FpgaBoardCatalog = FpgaBoardCatalog.parse(catalogText);
    const byPath: Map<string, string> = new Map<string, string>();
    const byBasename: Map<string, string[]> = new Map<string, string[]>();
    for (let i: number = 0; i < resources.length; i++) {
      const normalized: string = normalizeResourcePath(resources[i].path);
      if (byPath.has(normalized)) {
        throw new FpgaBoardError('duplicate board resource path "' + normalized + '"',
          normalized, 0);
      }
      byPath.set(normalized, resources[i].text);
      const base: string = resourceBasename(normalized);
      const list: string[] = byBasename.get(base) ?? [];
      list.push(normalized);
      byBasename.set(base, list);
    }

    const boards: FpgaBoard[] = [];
    const missing: string[] = [];
    for (let i: number = 0; i < catalog.entries.length; i++) {
      const entry: FpgaCatalogBoardEntry = catalog.entries[i];
      let path: string | null = null;
      if (byPath.has(entry.rawfilePath)) {
        path = entry.rawfilePath;
      } else {
        const candidate: string[] = byBasename.get(entry.id + '.xml') ?? [];
        if (candidate.length === 1) {
          path = candidate[0];
        } else if (candidate.length > 1) {
          throw new FpgaBoardError('ambiguous rawfile resources for board "' +
            entry.id + '": ' + candidate.join(', '), entry.rawfilePath, 0);
        }
      }
      if (path === null) {
        missing.push(entry.rawfilePath);
        continue;
      }
      const text: string = byPath.get(path) as string;
      const board: FpgaBoard = parseFpgaBoardXml(text, entry.rawfilePath, entry.id);
      if (board.name !== entry.name) {
        throw new FpgaBoardError('board XML root <' + board.name +
          '> does not match catalog name "' + entry.name + '" for ' + entry.id,
          entry.rawfilePath, 0);
      }
      boards.push(board);
    }
    if (missing.length > 0) {
      throw new FpgaBoardError('missing board XML resources: ' +
        missing.join(', '), 'board-catalog.json', 0);
    }
    if (boards.length !== catalog.entries.length) {
      throw new FpgaBoardError('loaded ' + boards.length + ' boards but catalog lists ' +
        catalog.entries.length, 'board-catalog.json', 0);
    }
    return new FpgaBoardLibrary(catalog, boards);
  }
}
