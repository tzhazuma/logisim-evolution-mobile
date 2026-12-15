import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { CIRCUIT_KEY, STORE_NAME } from './StoreKeys';
import type { KeyValueBackend } from './StoreKeys';

/**
 * Preferences-backed key/value store. The legacy circuit JSON lives under
 * `circuit`; auto-save recovery and recent-project data share the same store.
 */
export class CircuitStore implements KeyValueBackend {
  private prefs: preferences.Preferences | null = null;

  open(context: common.Context | undefined): void {
    if (context === undefined || this.prefs !== null) {
      return;
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (err) {
      this.prefs = null;
    }
  }

  isOpen(): boolean {
    return this.prefs !== null;
  }

  getString(key: string): string {
    if (this.prefs === null) {
      return '';
    }
    try {
      const value = this.prefs.getSync(key, '');
      if (typeof value === 'string') {
        return value;
      }
    } catch (err) {
      return '';
    }
    return '';
  }

  putString(key: string, value: string): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.putSync(key, value);
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }

  removeString(key: string): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.deleteSync(key);
      this.prefs.flushSync();
      return true;
    } catch (err) {
      return false;
    }
  }

  save(json: string): boolean {
    return this.putString(CIRCUIT_KEY, json);
  }

  load(): string {
    return this.getString(CIRCUIT_KEY);
  }
}
