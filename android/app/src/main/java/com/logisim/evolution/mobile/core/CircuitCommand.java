package com.logisim.evolution.mobile.core;

import java.io.Serializable;

/**
 * A reversible edit on a circuit.
 *
 * <p>Commands are serializable so that an edit history can be persisted and
 * replayed with a stable textual description of each step.
 */
public interface CircuitCommand extends Serializable {

    /**
     * Applies the edit.
     *
     * @return {@code true} when the edit was applied, {@code false} when it
     *         could not be applied
     */
    boolean execute();

    /**
     * Reverts the edit previously applied by {@link #execute()}.
     *
     * @return {@code true} when the edit was reverted, {@code false} otherwise
     */
    boolean undo();

    /**
     * Human-readable, serializable description of the edit, e.g.
     * {@code "Add AND gate at (120, 80)"}.
     *
     * @return the description, never {@code null}
     */
    String description();
}
