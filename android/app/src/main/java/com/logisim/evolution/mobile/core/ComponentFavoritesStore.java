package com.logisim.evolution.mobile.core;

import android.content.Context;
import android.content.SharedPreferences;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/** SharedPreferences-backed favorite component names (library + component). */
public final class ComponentFavoritesStore {

    private static final String PREFS_NAME = "logisim_workflow_prefs";
    private static final String KEY_FAVORITES = "favorite_components";

    private final SharedPreferences preferences;

    public ComponentFavoritesStore(Context context) {
        this.preferences = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    /** Stable key for one catalog component. */
    public static String key(String library, String name) {
        return (library == null ? "" : library) + "|" + (name == null ? "" : name);
    }

    public boolean isFavorite(String library, String name) {
        return favorites().contains(key(library, name));
    }

    /** Toggles the favorite state and returns the new state. */
    public boolean toggle(String library, String name) {
        final Set<String> next = new LinkedHashSet<>(favorites());
        final String entry = key(library, name);
        final boolean added;
        if (next.remove(entry)) {
            added = false;
        } else {
            next.add(entry);
            added = true;
        }
        preferences.edit().putStringSet(KEY_FAVORITES, next).apply();
        return added;
    }

    public List<String> favorites() {
        final Set<String> stored = preferences.getStringSet(KEY_FAVORITES, null);
        if (stored == null || stored.isEmpty()) {
            return Collections.emptyList();
        }
        return Collections.unmodifiableList(new ArrayList<>(stored));
    }
}
