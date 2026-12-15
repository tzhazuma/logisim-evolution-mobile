package com.logisim.evolution.mobile.core;

import java.io.UnsupportedEncodingException;
import java.net.URLDecoder;
import java.net.URLEncoder;

/**
 * Persistent crash-recovery state.
 *
 * <p>An edit writes a temporary draft and marks the session as pending. A
 * successful normal save (including an immediate {@code onPause} flush) marks
 * the session completed and clears the draft. If the process dies before that
 * completion mark, the next launch sees an unfinished draft and can prompt the
 * user to restore or discard it.
 *
 * <p>Stored as four URL-encoded lines so the class stays free of Android and
 * JSON dependencies and can be unit-checked on a plain JVM.
 */
public final class RecoveryJournal {

    private static final String HEADER = "recovery-v1";

    private boolean sessionPending;
    private long draftTimestamp;
    private long completedTimestamp;
    private String draft = "";

    public boolean hasPendingDraft() {
        return sessionPending && draft != null && !draft.isEmpty();
    }

    public String pendingDraft() {
        return hasPendingDraft() ? draft : null;
    }

    public long draftTimestamp() {
        return draftTimestamp;
    }

    public long completedTimestamp() {
        return completedTimestamp;
    }

    /** Records a crash snapshot for the current editing session. */
    public void beginDraft(String payload, long timestamp) {
        if (payload == null || payload.isEmpty()) {
            return;
        }
        draft = payload;
        draftTimestamp = timestamp;
        sessionPending = true;
    }

    /** Records a normal completion (successful save) and clears the draft. */
    public void markCompleted(long timestamp) {
        draft = "";
        draftTimestamp = 0L;
        sessionPending = false;
        completedTimestamp = timestamp;
    }

    /** Discards an unfinished draft after the user declines recovery. */
    public void discard(long timestamp) {
        markCompleted(timestamp);
    }

    public String encode() {
        return HEADER + "\n"
                + (sessionPending ? "1" : "0") + "\n"
                + draftTimestamp + "\n"
                + completedTimestamp + "\n"
                + encodeField(draft);
    }

    /** Returns an empty journal when the payload is missing or malformed. */
    public static RecoveryJournal decode(String encoded) {
        RecoveryJournal journal = new RecoveryJournal();
        if (encoded == null || encoded.isEmpty()) {
            return journal;
        }
        String[] parts = encoded.split("\n", -1);
        if (parts.length != 5 || !HEADER.equals(parts[0])) {
            return journal;
        }
        try {
            boolean pending = "1".equals(parts[1]);
            long draftAt = Long.parseLong(parts[2]);
            long completedAt = Long.parseLong(parts[3]);
            String payload = decodeField(parts[4]);
            if (pending && (payload == null || payload.isEmpty())) {
                return journal;
            }
            journal.sessionPending = pending;
            journal.draftTimestamp = draftAt;
            journal.completedTimestamp = completedAt;
            journal.draft = payload == null ? "" : payload;
        } catch (IllegalArgumentException error) {
            return new RecoveryJournal();
        }
        return journal;
    }

    private static String encodeField(String value) {
        if (value == null) {
            return "";
        }
        try {
            return URLEncoder.encode(value, "UTF-8");
        } catch (UnsupportedEncodingException error) {
            throw new IllegalStateException(error);
        }
    }

    private static String decodeField(String value) {
        try {
            return URLDecoder.decode(value == null ? "" : value, "UTF-8");
        } catch (UnsupportedEncodingException error) {
            throw new IllegalStateException(error);
        }
    }
}
