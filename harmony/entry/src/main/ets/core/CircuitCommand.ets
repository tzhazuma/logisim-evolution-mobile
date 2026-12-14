/**
 * Logisim Mobile - a reversible circuit edit.
 *
 * Commands report success from execute() and undo(); CircuitHistory uses
 * those results to decide whether a command belongs on the undo stack.
 * Implementations should make both operations idempotent when practical so
 * a failed undo can be retried without corrupting the model.
 */

export interface CircuitCommand {
  /** Applies the edit; returns false when the command could not be applied. */
  execute(): boolean;

  /** Reverts the edit; returns false when the command could not be reverted. */
  undo(): boolean;

  /** Human-readable label, suitable for menu entries and logs. */
  readonly description: string;
}
