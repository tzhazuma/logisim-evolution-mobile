import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const STORE_NAME: string = 'logisim_mobile';
const CIRCUIT_KEY: string = 'circuit';

/**
 * Thin wrapper over preferences: persists the circuit JSON string (same
 * logisim-mobile v1 format stored in shared/circuit-schema.json).
 */
export class CircuitStore {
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

  save(json: string): boolean {
    if (this.prefs === null) {
      return false;
    }
    try {
      this.prefs.putSync(CIRCUIT_KEY, json);
      this.prefs.flush();
      return true;
    } catch (err) {
      return false;
    }
  }

  load(): string {
    if (this.prefs === null) {
      return '';
    }
    try {
      const value = this.prefs.getSync(CIRCUIT_KEY, '');
      if (typeof value === 'string') {
        return value;
      }
    } catch (err) {
      return '';
    }
    return '';
  }
}
