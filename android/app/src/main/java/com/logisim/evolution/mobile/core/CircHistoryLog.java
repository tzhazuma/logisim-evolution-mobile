package com.logisim.evolution.mobile.core;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.List;

/**
 * Action labels kept in parallel with {@link CircEditHistory}'s undo/redo
 * stacks. The owner calls {@link #record(String)}, {@link #undo()} and
 * {@link #redo()} alongside the corresponding history operation.
 */
public final class CircHistoryLog {

    public static final int MAX_ENTRIES = CircEditHistory.MAX_ENTRIES;

    private final Deque<String> undoLabels = new ArrayDeque<>();
    private final Deque<String> redoLabels = new ArrayDeque<>();

    public void record(String label) {
        undoLabels.push(label == null || label.isEmpty() ? "编辑" : label);
        trim(undoLabels);
        redoLabels.clear();
    }

    public void undo() {
        if (!undoLabels.isEmpty()) {
            redoLabels.push(undoLabels.pop());
            trim(redoLabels);
        }
    }

    public void redo() {
        if (!redoLabels.isEmpty()) {
            undoLabels.push(redoLabels.pop());
            trim(undoLabels);
        }
    }

    public void clear() {
        undoLabels.clear();
        redoLabels.clear();
    }

    /** Labels newest first. */
    public List<String> undoLabels() {
        return new ArrayList<>(undoLabels);
    }

    /** Labels newest first. */
    public List<String> redoLabels() {
        return new ArrayList<>(redoLabels);
    }

    private static void trim(Deque<String> stack) {
        while (stack.size() > MAX_ENTRIES) {
            stack.removeLast();
        }
    }
}
