package com.logisim.evolution.mobile.core;

import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Objects;

/**
 * Undo/redo history for immutable {@link CircProject} snapshots.
 *
 * <p>At most {@value #MAX_ENTRIES} undo steps are retained. Recording a new state clears the redo
 * branch. {@link #reset(CircProject)} clears both branches and starts a new editing session.
 */
public final class CircEditHistory {

    /** Maximum number of undo snapshots kept in history. */
    public static final int MAX_ENTRIES = 100;

    private final Deque<CircProject> undo = new ArrayDeque<>();
    private final Deque<CircProject> redo = new ArrayDeque<>();
    private CircProject current;

    public CircEditHistory(CircProject initial) {
        reset(initial);
    }

    /** Clears history and makes {@code project} the current state. */
    public void reset(CircProject project) {
        Objects.requireNonNull(project, "project must not be null");
        undo.clear();
        redo.clear();
        current = project;
    }

    public CircProject current() {
        return current;
    }

    /** Records a new edited state; any redo branch is discarded. */
    public void record(CircProject next) {
        Objects.requireNonNull(next, "project must not be null");
        if (current != null && current != next) {
            undo.push(current);
            while (undo.size() > MAX_ENTRIES) {
                undo.removeLast();
            }
        }
        redo.clear();
        current = next;
    }

    public boolean canUndo() {
        return !undo.isEmpty();
    }

    public boolean canRedo() {
        return !redo.isEmpty();
    }

    public CircProject peekUndo() {
        return undo.peek();
    }

    public CircProject peekRedo() {
        return redo.peek();
    }

    public CircProject undo() {
        if (undo.isEmpty()) {
            return current;
        }
        if (current != null) {
            redo.push(current);
            while (redo.size() > MAX_ENTRIES) {
                redo.removeLast();
            }
        }
        current = undo.pop();
        return current;
    }

    public CircProject redo() {
        if (redo.isEmpty()) {
            return current;
        }
        if (current != null) {
            undo.push(current);
            while (undo.size() > MAX_ENTRIES) {
                undo.removeLast();
            }
        }
        current = redo.pop();
        return current;
    }

    public int undoDepth() {
        return undo.size();
    }

    public int redoDepth() {
        return redo.size();
    }
}
