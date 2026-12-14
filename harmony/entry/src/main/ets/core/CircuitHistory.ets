/**
 * Logisim Mobile - undo/redo history for circuit edits.
 *
 * Commands that fail execute() or undo() are not retained, so the stacks
 * only ever hold commands known to have been applied or reverted. The undo
 * stack is bounded; when the limit is exceeded the oldest entry is dropped.
 */

import { CircuitCommand } from './CircuitCommand';

export const DEFAULT_HISTORY_LIMIT: number = 100;

export class CircuitHistory {
  private readonly limit: number;
  private readonly undoStack: CircuitCommand[] = [];
  private readonly redoStack: CircuitCommand[] = [];

  constructor(limit: number = DEFAULT_HISTORY_LIMIT) {
    if (!Number.isInteger(limit) || limit <= 0) {
      throw new Error('CircuitHistory limit must be a positive integer');
    }
    this.limit = limit;
  }

  /** Runs the command, then records it and drops the redo branch. */
  execute(command: CircuitCommand): boolean {
    if (!this.run(() => command.execute())) {
      return false;
    }
    this.undoStack.push(command);
    if (this.undoStack.length > this.limit) {
      this.undoStack.shift();
    }
    this.redoStack.length = 0;
    return true;
  }

  /** Reverts the most recent command; false when there is nothing to undo. */
  undo(): boolean {
    if (this.undoStack.length === 0) {
      return false;
    }
    const command: CircuitCommand = this.undoStack[this.undoStack.length - 1];
    if (!this.run(() => command.undo())) {
      return false;
    }
    this.undoStack.pop();
    this.redoStack.push(command);
    return true;
  }

  /** Reapplies the most recently undone command. */
  redo(): boolean {
    if (this.redoStack.length === 0) {
      return false;
    }
    const command: CircuitCommand = this.redoStack[this.redoStack.length - 1];
    if (!this.run(() => command.execute())) {
      return false;
    }
    this.redoStack.pop();
    this.undoStack.push(command);
    return true;
  }

  private run(action: () => boolean): boolean {
    try {
      return action();
    } catch (error) {
      return false;
    }
  }

  canUndo(): boolean {
    return this.undoStack.length > 0;
  }

  canRedo(): boolean {
    return this.redoStack.length > 0;
  }

  clear(): void {
    this.undoStack.length = 0;
    this.redoStack.length = 0;
  }

  /** Number of commands currently on the undo stack. */
  size(): number {
    return this.undoStack.length;
  }
}
