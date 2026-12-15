export const DEFAULT_RECENT_LIMIT: number = 8;
export const RECENT_KIND_LEGACY: string = 'legacy';
export const RECENT_KIND_URI: string = 'uri';

export interface RecentProject {
  id: string;
  kind: string;
  name: string;
  /** Inline payload for the legacy circuit JSON editor. */
  payload: string;
  /** Document URI for future .circ pages. */
  uri: string;
  updatedAt: number;
}

interface RecentProjectJson {
  id?: string;
  kind?: string;
  name?: string;
  payload?: string;
  uri?: string;
  updatedAt?: number;
}

/**
 * Pure recent-project list shared by the legacy circuit editor and future
 * .circ pages: newest first, de-duplicated by id or non-empty URI, capped at a
 * configurable limit. Malformed persisted entries are skipped; usable-looking
 * entries with a missing payload/URI are kept so the UI can flag and remove
 * them when the user tries to reopen them.
 */
export class RecentProjects {
  private readonly limit: number;
  private items: RecentProject[] = [];

  constructor(limit: number = DEFAULT_RECENT_LIMIT) {
    this.limit = limit > 0 ? Math.floor(limit) : DEFAULT_RECENT_LIMIT;
  }

  getLimit(): number {
    return this.limit;
  }

  size(): number {
    return this.items.length;
  }

  list(): RecentProject[] {
    const out: RecentProject[] = [];
    for (let i = 0; i < this.items.length; i++) {
      out.push(RecentProjects.cloneItem(this.items[i]));
    }
    return out;
  }

  find(id: string): RecentProject | null {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === id) {
        return RecentProjects.cloneItem(this.items[i]);
      }
    }
    return null;
  }

  add(project: RecentProject): boolean {
    const normalized: RecentProject | null = RecentProjects.normalize(project);
    if (normalized === null) {
      return false;
    }
    const kept: RecentProject[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const existing: RecentProject = this.items[i];
      const sameId: boolean = existing.id === normalized.id;
      const sameUri: boolean = normalized.uri.length > 0 && existing.uri === normalized.uri;
      if (!sameId && !sameUri) {
        kept.push(existing);
      }
    }
    kept.unshift(normalized);
    while (kept.length > this.limit) {
      kept.pop();
    }
    this.items = kept;
    return true;
  }

  remove(id: string): boolean {
    const kept: RecentProject[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id !== id) {
        kept.push(this.items[i]);
      }
    }
    const changed: boolean = kept.length !== this.items.length;
    this.items = kept;
    return changed;
  }

  clear(): void {
    this.items = [];
  }

  isUnusableById(id: string): boolean {
    const item: RecentProject | null = this.find(id);
    if (item === null) {
      return true;
    }
    return RecentProjects.isUnusable(item);
  }

  static isUnusable(item: RecentProject): boolean {
    if (item.kind === RECENT_KIND_URI) {
      return item.uri.trim().length === 0;
    }
    if (item.kind === RECENT_KIND_LEGACY) {
      return item.payload.trim().length === 0;
    }
    return item.payload.trim().length === 0 && item.uri.trim().length === 0;
  }

  toJson(): string {
    return JSON.stringify(this.items);
  }

  static parse(raw: string, limit: number = DEFAULT_RECENT_LIMIT): RecentProjects {
    const result: RecentProjects = new RecentProjects(limit);
    if (raw.length === 0) {
      return result;
    }
    let rawList: RecentProjectJson[] | null = null;
    try {
      const parsed: RecentProjectJson[] = JSON.parse(raw) as RecentProjectJson[];
      if (!Array.isArray(parsed)) {
        return result;
      }
      rawList = parsed;
    } catch (err) {
      return result;
    }
    if (rawList === null) {
      return result;
    }
    for (let i = 0; i < rawList.length; i++) {
      const rawItem: RecentProjectJson = rawList[i];
      if (rawItem === null || rawItem === undefined) {
        continue;
      }
      const candidate: RecentProject = {
        id: typeof rawItem.id === 'string' ? rawItem.id : '',
        kind: typeof rawItem.kind === 'string' ? rawItem.kind : '',
        name: typeof rawItem.name === 'string' ? rawItem.name : '',
        payload: typeof rawItem.payload === 'string' ? rawItem.payload : '',
        uri: typeof rawItem.uri === 'string' ? rawItem.uri : '',
        updatedAt: typeof rawItem.updatedAt === 'number' ? rawItem.updatedAt : 0
      };
      const normalized: RecentProject | null = RecentProjects.normalize(candidate);
      if (normalized === null) {
        continue;
      }
      if (result.items.length >= result.limit) {
        continue;
      }
      let duplicate: boolean = false;
      for (let j = 0; j < result.items.length; j++) {
        const existing: RecentProject = result.items[j];
        if (existing.id === normalized.id ||
          (normalized.uri.length > 0 && existing.uri === normalized.uri)) {
          duplicate = true;
          break;
        }
      }
      if (!duplicate) {
        result.items.push(normalized);
      }
    }
    return result;
  }

  private static cloneItem(item: RecentProject): RecentProject {
    return {
      id: item.id,
      kind: item.kind,
      name: item.name,
      payload: item.payload,
      uri: item.uri,
      updatedAt: item.updatedAt
    };
  }

  private static normalize(project: RecentProject): RecentProject | null {
    if (project === null || project === undefined) {
      return null;
    }
    const id: string = typeof project.id === 'string' ? project.id.trim() : '';
    if (id.length === 0) {
      return null;
    }
    const kindRaw: string = typeof project.kind === 'string' ? project.kind.trim() : '';
    const kind: string = kindRaw.length > 0 ? kindRaw : RECENT_KIND_LEGACY;
    const nameRaw: string = typeof project.name === 'string' ? project.name.trim() : '';
    const name: string = nameRaw.length > 0 ? nameRaw : id;
    const payload: string = typeof project.payload === 'string' ? project.payload : '';
    const uri: string = typeof project.uri === 'string' ? project.uri.trim() : '';
    let updatedAt: number = typeof project.updatedAt === 'number' ? project.updatedAt : 0;
    if (!Number.isFinite(updatedAt) || updatedAt < 0) {
      updatedAt = 0;
    }
    return {
      id: id,
      kind: kind,
      name: name,
      payload: payload,
      uri: uri,
      updatedAt: updatedAt
    };
  }
}
