import {
  CIRCUIT_KEY,
  RECENT_PROJECTS_KEY,
  RECOVERY_COMPLETED_KEY,
  RECOVERY_SNAPSHOT_KEY
} from './StoreKeys';
import type { KeyValueBackend } from './StoreKeys';
import { AutoSaveController } from './AutoSaveController';
import type { TimerScheduler } from './AutoSaveController';
import {
  DEFAULT_RECENT_LIMIT,
  RECENT_KIND_LEGACY,
  RecentProjects,
  RecentProject
} from './RecentProjects';
import { RecoveryStore } from './RecoveryStore';
import type { RecoverySnapshot } from './RecoveryStore';

export const AUTO_SAVE_DELAY_MS: number = 800;

export type SaveReason = 'manual' | 'auto' | 'hide' | 'switch' | 'recent' | 'restore';

/**
 * Optional key/namespace overrides so another document editor (for example the
 * .circ panel) can reuse this session without touching the legacy JSON keys.
 */
export interface AutoSaveSessionOptions {
  projectKey?: string;
  snapshotKey?: string;
  completedKey?: string;
  recentKey?: string;
  recentKind?: string;
  recentIdPrefix?: string;
}

/**
 * Coordinates dirty tracking, debounced auto-save, crash-recovery snapshots and
 * the recent-project list. The UI feeds the current serialized document
 * through noteModel() and reacts to the callbacks.
 */
export class AutoSaveSession {
  private readonly backend: KeyValueBackend;
  private readonly autoSave: AutoSaveController;
  private readonly recentLimit: number;
  private readonly recoveryStore: RecoveryStore;
  private recent: RecentProjects;
  private readonly projectKey: string;
  private readonly recentKey: string;
  private readonly recentKind: string;
  private readonly recentIdPrefix: string;

  private lastSavedJson: string = '';
  private lastObservedJson: string = '';
  private latestJson: string = '';
  private latestName: string = '';
  private dirtyFlag: boolean = false;
  private completedFlag: boolean = false;
  private stateTextValue: string = '已保存';

  onSaved: (reason: SaveReason, name: string, json: string) => void =
    (reason: SaveReason, name: string, json: string): void => {
    };
  onStateChanged: (dirty: boolean, stateText: string) => void =
    (dirty: boolean, stateText: string): void => {
    };
  onRecentChanged: (items: RecentProject[]) => void =
    (items: RecentProject[]): void => {
    };

  constructor(backend: KeyValueBackend, timer: TimerScheduler,
    delayMs: number = AUTO_SAVE_DELAY_MS, recentLimit: number = DEFAULT_RECENT_LIMIT,
    options: AutoSaveSessionOptions = {}) {
    this.backend = backend;
    this.autoSave = new AutoSaveController(delayMs, timer);
    this.recentLimit = recentLimit;
    this.projectKey = options.projectKey !== undefined ? options.projectKey : CIRCUIT_KEY;
    const snapshotKey: string = options.snapshotKey !== undefined ?
      options.snapshotKey : RECOVERY_SNAPSHOT_KEY;
    const completedKey: string = options.completedKey !== undefined ?
      options.completedKey : RECOVERY_COMPLETED_KEY;
    this.recentKey = options.recentKey !== undefined ? options.recentKey : RECENT_PROJECTS_KEY;
    this.recentKind = options.recentKind !== undefined ?
      options.recentKind : RECENT_KIND_LEGACY;
    this.recentIdPrefix = options.recentIdPrefix !== undefined ?
      options.recentIdPrefix : 'legacy:';
    this.recoveryStore = new RecoveryStore(backend, snapshotKey, completedKey);
    this.recent = new RecentProjects(recentLimit);
  }

  getAutoSaveDelayMs(): number {
    return this.autoSave.getDelayMs();
  }

  isDirty(): boolean {
    return this.dirtyFlag;
  }

  stateText(): string {
    return this.stateTextValue;
  }

  isAutoSaveScheduled(): boolean {
    return this.autoSave.isScheduled();
  }

  /** Sets the clean baseline after startup/restore without touching recovery. */
  initialize(json: string, name: string): void {
    this.autoSave.cancel();
    this.lastSavedJson = json;
    this.lastObservedJson = json;
    this.latestJson = json;
    this.latestName = name;
    this.completedFlag = false;
    this.setDirty(false, '已保存');
  }

  /** Feeds the latest model JSON; a changed dirty document restarts debounce. */
  noteModel(json: string, name: string): void {
    this.latestJson = json;
    this.latestName = name;
    if (json === this.lastObservedJson) {
      return;
    }
    this.lastObservedJson = json;
    this.completedFlag = false;
    if (json === this.lastSavedJson) {
      this.autoSave.cancel();
      this.recoveryStore.markCompleted();
      this.setDirty(false, '已保存');
      return;
    }
    this.recoveryStore.writePending(json, name, Date.now());
    this.setDirty(true, '未保存');
    this.autoSave.schedule((): void => {
      this.saveNow('auto');
    });
  }

  /** Immediate save; also used by manual save, page hide and editor switch. */
  saveNow(reason: SaveReason): boolean {
    this.autoSave.cancel();
    if (this.latestJson.length === 0) {
      return false;
    }
    if (!this.backend.putString(this.projectKey, this.latestJson)) {
      this.setDirty(true, '保存失败');
      return false;
    }
    this.lastSavedJson = this.latestJson;
    this.lastObservedJson = this.latestJson;
    this.completedFlag = false;
    this.recoveryStore.markCompleted();
    this.recordRecent(this.latestJson, this.latestName);
    this.setDirty(false, '已保存');
    this.onSaved(reason, this.latestName, this.latestJson);
    return true;
  }

  /**
   * Marks the workspace normally completed: clears the private draft, removes
   * the recovery snapshot, writes the completed marker and optionally records
   * the document in the recent list.
   */
  completeAndClearDraft(recordRecent: boolean = true): boolean {
    this.autoSave.cancel();
    let ok: boolean = true;
    if (!this.backend.removeString(this.projectKey)) {
      ok = false;
    }
    if (this.latestJson.length > 0 && recordRecent) {
      this.recordRecent(this.latestJson, this.latestName);
    }
    if (!this.recoveryStore.markCompleted()) {
      ok = false;
    }
    this.lastSavedJson = this.latestJson;
    this.lastObservedJson = this.latestJson;
    this.completedFlag = true;
    this.setDirty(false, '已保存');
    return ok;
  }

  /** Lifecycle flush: cancels pending debounce and writes immediately. */
  flushNow(reason: SaveReason): boolean {
    this.autoSave.cancel();
    if (this.latestJson.length === 0) {
      return false;
    }
    if (this.completedFlag && !this.dirtyFlag) {
      return true;
    }
    return this.saveNow(reason);
  }

  /**
   * Switches the current document baseline (restore from store or reopen a
   * recent project). With persist=true the document is written immediately and
   * recorded as recent; with persist=false the existing store copy is reused.
   */
  adoptProject(json: string, name: string, persist: boolean, reason: SaveReason): boolean {
    this.autoSave.cancel();
    this.latestJson = json;
    this.latestName = name;
    this.completedFlag = false;
    if (persist) {
      return this.saveNow(reason);
    }
    this.lastSavedJson = json;
    this.lastObservedJson = json;
    this.recoveryStore.markCompleted();
    this.setDirty(false, '已保存');
    return true;
  }

  recentList(): RecentProject[] {
    return this.recent.list();
  }

  findRecent(id: string): RecentProject | null {
    return this.recent.find(id);
  }

  loadStoredRecent(): RecentProject[] {
    const raw: string = this.backend.getString(this.recentKey);
    this.recent = RecentProjects.parse(raw, this.recentLimit);
    if (raw.length > 0) {
      this.backend.putString(this.recentKey, this.recent.toJson());
    }
    this.notifyRecent();
    return this.recent.list();
  }

  removeRecent(id: string): boolean {
    if (!this.recent.remove(id)) {
      return false;
    }
    this.backend.putString(this.recentKey, this.recent.toJson());
    this.notifyRecent();
    return true;
  }

  hasPendingRecovery(): boolean {
    return this.recoveryStore.isPending();
  }

  hasCorruptRecovery(): boolean {
    return this.recoveryStore.hasSnapshot() && this.recoveryStore.readSnapshot() === null;
  }

  pendingRecovery(): RecoverySnapshot | null {
    return this.recoveryStore.readPending();
  }

  discardRecovery(): void {
    this.recoveryStore.discard();
    this.autoSave.cancel();
  }

  private recordRecent(json: string, name: string): void {
    const item: RecentProject = {
      id: this.recentIdPrefix + name,
      kind: this.recentKind,
      name: name,
      payload: json,
      uri: '',
      updatedAt: Date.now()
    };
    this.recent.add(item);
    this.backend.putString(this.recentKey, this.recent.toJson());
    this.notifyRecent();
  }

  private setDirty(dirty: boolean, stateText: string): void {
    this.dirtyFlag = dirty;
    this.stateTextValue = stateText;
    this.onStateChanged(dirty, stateText);
  }

  private notifyRecent(): void {
    this.onRecentChanged(this.recent.list());
  }
}
