package com.logisim.evolution.mobile;

import java.util.ArrayDeque;

/** Undo/redo snapshots for the editor, storing deep copies of {@link Circuit}. */
public final class CircuitHistory {

    public static final int DEFAULT_LIMIT = 100;

    private final int limit;
    private final ArrayDeque<Circuit> undoStack = new ArrayDeque<>();
    private final ArrayDeque<Circuit> redoStack = new ArrayDeque<>();

    public CircuitHistory() {
        this(DEFAULT_LIMIT);
    }

    public CircuitHistory(int limit) {
        this.limit = Math.max(1, limit);
    }

    /** Records the state before an edit. Any redo branch is discarded. */
    public void record(Circuit snapshot) {
        if (snapshot == null) {
            return;
        }
        undoStack.addLast(snapshot.copy());
        while (undoStack.size() > limit) {
            undoStack.removeFirst();
        }
        redoStack.clear();
    }

    public boolean canUndo() {
        return !undoStack.isEmpty();
    }

    public boolean canRedo() {
        return !redoStack.isEmpty();
    }

    public int undoCount() {
        return undoStack.size();
    }

    public int redoCount() {
        return redoStack.size();
    }

    /** Returns the previous state and pushes {@code current} onto the redo stack. */
    public Circuit undo(Circuit current) {
        if (undoStack.isEmpty()) {
            return null;
        }
        if (current != null) {
            redoStack.addLast(current.copy());
            while (redoStack.size() > limit) {
                redoStack.removeFirst();
            }
        }
        return undoStack.removeLast();
    }

    /** Returns the undone state and pushes {@code current} back onto the undo stack. */
    public Circuit redo(Circuit current) {
        if (redoStack.isEmpty()) {
            return null;
        }
        if (current != null) {
            undoStack.addLast(current.copy());
            while (undoStack.size() > limit) {
                undoStack.removeFirst();
            }
        }
        return redoStack.removeLast();
    }

    public void clear() {
        undoStack.clear();
        redoStack.clear();
    }
}
