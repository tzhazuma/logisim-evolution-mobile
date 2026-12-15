package com.logisim.evolution.mobile.core;

import java.util.Objects;

/**
 * Tracks the dirty flag and debounces automatic saves.
 *
 * <p>Edits mark the document dirty and reset a debounce timer. When the timer
 * fires the save callback runs; the document only becomes clean when the
 * callback reports success. A failed save leaves the document dirty so the
 * next edit, explicit save, or lifecycle flush can retry it.
 */
public final class AutoSaveController {

    /** Schedules and cancels delayed save tasks on the caller's thread/looper. */
    public interface Scheduler {
        void schedule(Runnable task, long delayMillis);

        void cancel(Runnable task);
    }

    /** Performs the actual save and returns whether it succeeded. */
    public interface SaveCallback {
        boolean saveNow();
    }

    /** Receives dirty and save-result transitions for status UI. */
    public interface Listener {
        default void onDirtyChanged(boolean dirty) {
        }

        default void onSaveResult(boolean success) {
        }
    }

    private final Scheduler scheduler;
    private final SaveCallback saveCallback;
    private final long debounceMillis;
    private Listener listener;
    private boolean dirty;
    private Runnable pendingTask;

    public AutoSaveController(Scheduler scheduler, SaveCallback saveCallback, long debounceMillis) {
        this.scheduler = Objects.requireNonNull(scheduler, "scheduler");
        this.saveCallback = Objects.requireNonNull(saveCallback, "saveCallback");
        if (debounceMillis < 0) {
            throw new IllegalArgumentException("debounceMillis must be >= 0");
        }
        this.debounceMillis = debounceMillis;
    }

    public void setListener(Listener listener) {
        this.listener = listener;
    }

    public boolean isDirty() {
        return dirty;
    }

    /** Records an edit and (re)starts the debounce timer. */
    public void markEdited() {
        cancelPending();
        boolean changed = !dirty;
        dirty = true;
        if (changed && listener != null) {
            listener.onDirtyChanged(true);
        }
        pendingTask = this::runScheduledSave;
        scheduler.schedule(pendingTask, debounceMillis);
    }

    /**
     * Cancels any pending debounce and saves immediately. Used by the explicit
     * save button and {@code onPause}. The save callback is invoked even when
     * currently clean, preserving the old lifecycle write behaviour.
     */
    public boolean saveNow() {
        cancelPending();
        boolean success = saveCallback.saveNow();
        if (success) {
            setDirty(false);
        } else {
            setDirty(true);
        }
        if (listener != null) {
            listener.onSaveResult(success);
        }
        return success;
    }

    /**
     * Reports the outcome of a save started asynchronously by the callback.
     * A failure marks the document dirty again so the next edit or lifecycle
     * flush retries it; a success only notifies the listener because newer
     * edits may have arrived while the write was running.
     */
    public void onBackgroundSaveResult(boolean success) {
        if (success) {
            if (listener != null) {
                listener.onSaveResult(true);
            }
            return;
        }
        setDirty(true);
        if (listener != null) {
            listener.onSaveResult(false);
        }
    }

    /** Marks the document clean without writing (used after loading a project). */
    public void resetClean() {
        cancelPending();
        setDirty(false);
    }

    /** Drops a scheduled debounce without saving. */
    public void cancel() {
        cancelPending();
    }

    private void runScheduledSave() {
        pendingTask = null;
        if (!dirty) {
            return;
        }
        boolean success = saveCallback.saveNow();
        if (success) {
            setDirty(false);
        }
        if (listener != null) {
            listener.onSaveResult(success);
        }
    }

    private void cancelPending() {
        if (pendingTask != null) {
            scheduler.cancel(pendingTask);
            pendingTask = null;
        }
    }

    private void setDirty(boolean next) {
        if (dirty == next) {
            return;
        }
        dirty = next;
        if (listener != null) {
            listener.onDirtyChanged(next);
        }
    }
}
