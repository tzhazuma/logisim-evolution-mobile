package com.logisim.evolution.mobile.core;

import java.util.ArrayDeque;
import java.util.Deque;

/**
 * Bounded undo/redo history of {@link CircuitCommand}s.
 *
 * <p>The oldest entries are dropped once the history exceeds its capacity.
 * Failed commands are never recorded.
 */
public final class CircuitHistory {

    public static final int DEFAULT_MAX_SIZE = 100;

    private final Deque<CircuitCommand> undoStack = new ArrayDeque<>();
    private final Deque<CircuitCommand> redoStack = new ArrayDeque<>();
    private final int maxSize;

    public CircuitHistory() {
        this(DEFAULT_MAX_SIZE);
    }

    public CircuitHistory(int maxSize) {
        if (maxSize < 1) {
            throw new IllegalArgumentException("maxSize must be positive: " + maxSize);
        }
        this.maxSize = maxSize;
    }

    /**
     * Executes {@code command}, records it for undo and discards the redo stack.
     *
     * @return {@code true} when the command was applied and recorded
     */
    public boolean execute(CircuitCommand command) {
        if (command == null) {
            throw new IllegalArgumentException("command must not be null");
        }
        if (!apply(() -> command.execute())) {
            return false;
        }
        undoStack.push(command);
        redoStack.clear();
        while (undoStack.size() > maxSize) {
            undoStack.removeLast();
        }
        return true;
    }

    /**
     * Undoes the most recent command.
     *
     * @return {@code true} when a command was undone
     */
    public boolean undo() {
        final var command = undoStack.peek();
        if (command == null) {
            return false;
        }
        if (!apply(command::undo)) {
            return false;
        }
        undoStack.pop();
        redoStack.push(command);
        return true;
    }

    /**
     * Redoes the most recently undone command.
     *
     * @return {@code true} when a command was redone
     */
    public boolean redo() {
        final var command = redoStack.peek();
        if (command == null) {
            return false;
        }
        if (!apply(command::execute)) {
            return false;
        }
        redoStack.pop();
        undoStack.push(command);
        return true;
    }

    public boolean canUndo() {
        return !undoStack.isEmpty();
    }

    public boolean canRedo() {
        return !redoStack.isEmpty();
    }

    /** Clears both undo and redo stacks. */
    public void clear() {
        undoStack.clear();
        redoStack.clear();
    }

    /** Number of commands available for undo. */
    public int size() {
        return undoStack.size();
    }

    /** Number of commands available for redo. */
    public int redoSize() {
        return redoStack.size();
    }

    public int maxSize() {
        return maxSize;
    }

    /** Description of the command that {@link #undo()} would revert, or {@code null}. */
    public String nextUndoDescription() {
        final var command = undoStack.peek();
        return command == null ? null : command.description();
    }

    /** Description of the command that {@link #redo()} would reapply, or {@code null}. */
    public String nextRedoDescription() {
        final var command = redoStack.peek();
        return command == null ? null : command.description();
    }

    private static boolean apply(Edit edit) {
        try {
            return edit.run();
        } catch (RuntimeException e) {
            return false;
        }
    }

    @FunctionalInterface
    private interface Edit {
        boolean run();
    }
}
