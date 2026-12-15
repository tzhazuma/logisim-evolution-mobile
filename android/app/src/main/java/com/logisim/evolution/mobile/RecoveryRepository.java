package com.logisim.evolution.mobile;

import android.content.Context;
import android.content.SharedPreferences;

import com.logisim.evolution.mobile.core.RecoveryJournal;

/**
 * Android SharedPreferences persistence for the crash-recovery journal.
 * Writes use {@code commit()} so a draft or completion marker survives a
 * process kill immediately after an edit or {@code onPause} flush.
 */
public final class RecoveryRepository {
    private static final String PREFS_NAME = "logisim_mobile_recovery";
    private static final String KEY_JOURNAL = "journal_v1";

    private final SharedPreferences preferences;

    public RecoveryRepository(Context context) {
        preferences = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    public RecoveryJournal load() {
        return RecoveryJournal.decode(preferences.getString(KEY_JOURNAL, null));
    }

    public void recordDraft(String json, long timestamp) {
        if (json == null || json.isEmpty()) {
            return;
        }
        RecoveryJournal journal = load();
        journal.beginDraft(json, timestamp);
        persist(journal);
    }

    public String pendingDraftJson() {
        String draft = load().pendingDraft();
        if (draft == null) {
            return null;
        }
        // Validate the schema before offering recovery.
        if (CircuitJson.fromJson(draft) == null) {
            discardPending(System.currentTimeMillis());
            return null;
        }
        return draft;
    }

    public long pendingTimestamp() {
        return load().draftTimestamp();
    }

    public boolean hasPendingDraft() {
        return load().hasPendingDraft();
    }

    /** Called after a successful normal save so no crash prompt is shown. */
    public void markCompleted(long timestamp) {
        RecoveryJournal journal = load();
        journal.markCompleted(timestamp);
        persist(journal);
    }

    public void discardPending(long timestamp) {
        RecoveryJournal journal = load();
        journal.discard(timestamp);
        persist(journal);
    }

    public void clear() {
        preferences.edit().remove(KEY_JOURNAL).commit();
    }

    private void persist(RecoveryJournal journal) {
        preferences.edit().putString(KEY_JOURNAL, journal.encode()).commit();
    }
}
