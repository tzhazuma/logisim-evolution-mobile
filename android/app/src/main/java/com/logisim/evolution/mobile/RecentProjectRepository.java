package com.logisim.evolution.mobile;

import android.content.Context;
import android.content.SharedPreferences;

import com.logisim.evolution.mobile.core.RecentProjectStore;

import java.util.List;

/** SharedPreferences persistence for {@link RecentProjectStore}. */
public final class RecentProjectRepository {
    private static final String PREFS_NAME = "logisim_mobile_recent";
    private static final String KEY_RECENT = "recent_v1";

    private final SharedPreferences preferences;

    public RecentProjectRepository(Context context) {
        preferences = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    /**
     * Loads and normalises the list: duplicate ids/URIs and entries beyond the
     * limit from older or partially written preferences are dropped while the
     * newest-first order is preserved.
     */
    public RecentProjectStore load() {
        RecentProjectStore decoded = RecentProjectStore.decode(
                preferences.getString(KEY_RECENT, null),
                RecentProjectStore.DEFAULT_LIMIT);
        RecentProjectStore normalized = new RecentProjectStore(RecentProjectStore.DEFAULT_LIMIT);
        List<RecentProjectStore.Entry> entries = decoded.entries();
        for (int i = entries.size() - 1; i >= 0; i--) {
            RecentProjectStore.Entry entry = entries.get(i);
            normalized.record(entry.id(), entry.kind(), entry.title(),
                    entry.uri(), entry.lastOpenedAt());
        }
        return normalized;
    }

    public void save(RecentProjectStore store) {
        preferences.edit().putString(KEY_RECENT, store.encode()).commit();
    }

    public RecentProjectStore.Entry record(String id, String kind, String title,
            String uri, long timestamp) {
        RecentProjectStore store = load();
        RecentProjectStore.Entry entry = store.record(id, kind, title, uri, timestamp);
        save(store);
        return entry;
    }

    public boolean touch(String id, String title, long timestamp) {
        RecentProjectStore store = load();
        boolean changed = store.touch(id, title, timestamp);
        if (changed) {
            save(store);
        }
        return changed;
    }

    public boolean remove(String id) {
        RecentProjectStore store = load();
        boolean removed = store.remove(id);
        if (removed) {
            save(store);
        }
        return removed;
    }
}
