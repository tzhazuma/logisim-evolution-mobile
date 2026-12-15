import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const WORKFLOW_PREFS_NAME: string = 'logisim_workflow_preferences';
const FAVORITES_KEY: string = 'favorite_components';

/** Stable key for one catalog component (library + component name). */
export function componentFavoriteKey(library: string, name: string): string {
  return library + '|' + name;
}

/** Harmony Preferences-backed store for favorite component names. */
export class ComponentFavoritesStore {
  private prefs: preferences.Preferences | null = null;
  private keys: string[] = [];

  open(context: common.Context | undefined): void {
    if (context === undefined || this.prefs !== null) {
      return;
    }
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: WORKFLOW_PREFS_NAME });
    } catch (err) {
      this.prefs = null;
      return;
    }
    this.keys = this.readKeys();
  }

  isOpen(): boolean {
    return this.prefs !== null;
  }

  allKeys(): string[] {
    return this.keys.slice();
  }

  isFavorite(library: string, name: string): boolean {
    return this.keys.indexOf(componentFavoriteKey(library, name)) >= 0;
  }

  /** Toggles the favorite state and returns the new state. */
  toggle(library: string, name: string): boolean {
    const entry: string = componentFavoriteKey(library, name);
    const index: number = this.keys.indexOf(entry);
    let added: boolean = false;
    if (index >= 0) {
      this.keys.splice(index, 1);
    } else {
      this.keys.push(entry);
      added = true;
    }
    this.persist();
    return added;
  }

  private readKeys(): string[] {
    const result: string[] = [];
    const prefs: preferences.Preferences | null = this.prefs;
    if (prefs === null) {
      return result;
    }
    try {
      const raw: preferences.ValueType = prefs.getSync(FAVORITES_KEY, '');
      if (typeof raw !== 'string' || raw.length === 0) {
        return result;
      }
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return result;
      }
      const list: Object[] = parsed as Object[];
      for (let i: number = 0; i < list.length; i++) {
        if (typeof list[i] === 'string') {
          result.push(list[i] as string);
        }
      }
    } catch (err) {
      return result;
    }
    return result;
  }

  private persist(): void {
    const prefs: preferences.Preferences | null = this.prefs;
    if (prefs === null) {
      return;
    }
    try {
      prefs.putSync(FAVORITES_KEY, JSON.stringify(this.keys));
      prefs.flushSync();
    } catch (err) {
      // Keep the in-memory favorites when persistence is unavailable.
    }
  }
}
