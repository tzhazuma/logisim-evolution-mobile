import { RECOVERY_COMPLETED_KEY, RECOVERY_SNAPSHOT_KEY } from './StoreKeys';
import type { KeyValueBackend } from './StoreKeys';

export const RECOVERY_PENDING: string = '0';
export const RECOVERY_COMPLETED: string = '1';

export interface RecoverySnapshot {
  json: string;
  name: string;
  savedAt: number;
  dirty: boolean;
}

interface RecoverySnapshotJson {
  json?: string;
  name?: string;
  savedAt?: number;
  dirty?: boolean;
}

/**
 * Crash-recovery journal stored beside the normal circuit save.
 *
 * Every edit writes a temporary snapshot and marks the session pending. A
 * successful save (debounced, manual, page hide, or editor switch) clears the
 * snapshot and writes the completed marker. If the app dies before that
 * marker is written, the next launch can offer the pending snapshot.
 */
export class RecoveryStore {
  private readonly backend: KeyValueBackend;
  private readonly snapshotKey: string;
  private readonly completedKey: string;

  constructor(backend: KeyValueBackend,
    snapshotKey: string = RECOVERY_SNAPSHOT_KEY,
    completedKey: string = RECOVERY_COMPLETED_KEY) {
    this.backend = backend;
    this.snapshotKey = snapshotKey;
    this.completedKey = completedKey;
  }

  writePending(json: string, name: string, savedAt: number): boolean {
    if (json.length === 0) {
      return false;
    }
    const snapshot: RecoverySnapshot = {
      json: json,
      name: name,
      savedAt: savedAt,
      dirty: true
    };
    const wroteSnapshot: boolean = this.backend.putString(this.snapshotKey, JSON.stringify(snapshot));
    if (!wroteSnapshot) {
      return false;
    }
    const wroteMarker: boolean = this.backend.putString(this.completedKey, RECOVERY_PENDING);
    return wroteMarker;
  }

  markCompleted(): boolean {
    const removed: boolean = this.backend.removeString(this.snapshotKey);
    const marked: boolean = this.backend.putString(this.completedKey, RECOVERY_COMPLETED);
    return removed && marked;
  }

  discard(): boolean {
    return this.markCompleted();
  }

  hasSnapshot(): boolean {
    return this.backend.getString(this.snapshotKey).length > 0;
  }

  readSnapshot(): RecoverySnapshot | null {
    const raw: string = this.backend.getString(this.snapshotKey);
    if (raw.length === 0) {
      return null;
    }
    let parsed: RecoverySnapshotJson | null = null;
    try {
      parsed = JSON.parse(raw) as RecoverySnapshotJson;
    } catch (err) {
      return null;
    }
    if (parsed === null || parsed === undefined) {
      return null;
    }
    if (typeof parsed.json !== 'string' || parsed.json.length === 0) {
      return null;
    }
    const name: string = typeof parsed.name === 'string' ? parsed.name : '';
    let savedAt: number = 0;
    if (typeof parsed.savedAt === 'number' && Number.isFinite(parsed.savedAt) && parsed.savedAt >= 0) {
      savedAt = parsed.savedAt;
    }
    const dirty: boolean = typeof parsed.dirty === 'boolean' ? parsed.dirty : true;
    return { json: parsed.json, name: name, savedAt: savedAt, dirty: dirty };
  }

  /** True only when a readable snapshot exists and no completion marker was written. */
  isPending(): boolean {
    if (this.backend.getString(this.completedKey) === RECOVERY_COMPLETED) {
      return false;
    }
    return this.readSnapshot() !== null;
  }

  readPending(): RecoverySnapshot | null {
    if (!this.isPending()) {
      return null;
    }
    return this.readSnapshot();
  }
}
