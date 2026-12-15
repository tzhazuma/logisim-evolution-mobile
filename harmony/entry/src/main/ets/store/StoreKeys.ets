export const STORE_NAME: string = 'logisim_mobile';
export const CIRCUIT_KEY: string = 'circuit';
export const RECOVERY_SNAPSHOT_KEY: string = 'recovery_snapshot';
export const RECOVERY_COMPLETED_KEY: string = 'recovery_completed';
export const RECENT_PROJECTS_KEY: string = 'recent_projects';

/** Synchronous string key/value backend; preferences implements this in the app. */
export interface KeyValueBackend {
  getString(key: string): string;
  putString(key: string, value: string): boolean;
  removeString(key: string): boolean;
}
