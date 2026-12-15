package com.logisim.evolution.mobile.core;

import java.io.UnsupportedEncodingException;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * Pure recent-project list shared by the legacy editor and {@code .circ} pages.
 *
 * <p>Entries are ordered newest first, de-duplicated by id or non-empty URI,
 * and capped at a configurable limit. Serialisation is URL-encoded lines so no
 * Android or JSON dependency is needed; malformed lines are skipped on decode.
 */
public final class RecentProjectStore {

    public static final int DEFAULT_LIMIT = 8;
    public static final String KIND_LEGACY = "legacy";
    public static final String KIND_URI = "uri";

    /** One recent entry. URI entries store the persisted content URI string. */
    public static final class Entry {
        private final String id;
        private final String kind;
        private final String title;
        private final String uri;
        private final long lastOpenedAt;

        public Entry(String id, String kind, String title, String uri, long lastOpenedAt) {
            this.id = Objects.requireNonNull(id, "id");
            this.kind = Objects.requireNonNull(kind, "kind");
            this.title = title == null || title.isEmpty() ? "未命名项目" : title;
            this.uri = uri == null ? "" : uri;
            this.lastOpenedAt = lastOpenedAt;
        }

        public String id() {
            return id;
        }

        public String kind() {
            return kind;
        }

        public String title() {
            return title;
        }

        public String uri() {
            return uri;
        }

        public long lastOpenedAt() {
            return lastOpenedAt;
        }

        public boolean isUriProject() {
            return KIND_URI.equals(kind);
        }
    }

    private final int limit;
    private final List<Entry> entries = new ArrayList<>();

    public RecentProjectStore() {
        this(DEFAULT_LIMIT);
    }

    public RecentProjectStore(int limit) {
        if (limit < 1) {
            throw new IllegalArgumentException("limit must be >= 1");
        }
        this.limit = limit;
    }

    public int limit() {
        return limit;
    }

    public List<Entry> entries() {
        return Collections.unmodifiableList(entries);
    }

    public int size() {
        return entries.size();
    }

    public Entry find(String id) {
        if (id == null) {
            return null;
        }
        for (Entry entry : entries) {
            if (entry.id().equals(id)) {
                return entry;
            }
        }
        return null;
    }

    /**
     * Inserts or refreshes an entry at the front. Entries matching the same id
     * or the same non-empty URI are replaced so the list never duplicates.
     */
    public Entry record(String id, String kind, String title, String uri, long timestamp) {
        if (id == null || id.trim().isEmpty() || kind == null || kind.trim().isEmpty()) {
            return null;
        }
        String normalizedUri = uri == null ? "" : uri.trim();
        entries.removeIf(existing -> existing.id().equals(id)
                || (!normalizedUri.isEmpty() && normalizedUri.equals(existing.uri())));
        Entry entry = new Entry(id.trim(), kind.trim(), title, normalizedUri, timestamp);
        entries.add(0, entry);
        while (entries.size() > limit) {
            entries.remove(entries.size() - 1);
        }
        return entry;
    }

    /** Updates the timestamp (and title when provided) and moves to the front. */
    public boolean touch(String id, String title, long timestamp) {
        Entry existing = find(id);
        if (existing == null) {
            return false;
        }
        entries.remove(existing);
        entries.add(0, new Entry(existing.id(), existing.kind(),
                title == null || title.isEmpty() ? existing.title() : title,
                existing.uri(), timestamp));
        return true;
    }

    public boolean remove(String id) {
        if (id == null) {
            return false;
        }
        return entries.removeIf(entry -> entry.id().equals(id));
    }

    /** Removes every entry for which {@code predicate} is true; returns count. */
    public int removeIf(java.util.function.Predicate<Entry> predicate) {
        Objects.requireNonNull(predicate, "predicate");
        int before = entries.size();
        entries.removeIf(predicate);
        return before - entries.size();
    }

    public void clear() {
        entries.clear();
    }

    public String encode() {
        StringBuilder out = new StringBuilder();
        out.append("recent-v1");
        for (Entry entry : entries) {
            out.append('\n')
                    .append(encodeField(entry.id())).append('\t')
                    .append(encodeField(entry.kind())).append('\t')
                    .append(encodeField(entry.title())).append('\t')
                    .append(encodeField(entry.uri())).append('\t')
                    .append(entry.lastOpenedAt());
        }
        return out.toString();
    }

    public static RecentProjectStore decode(String encoded) {
        return decode(encoded, DEFAULT_LIMIT);
    }

    public static RecentProjectStore decode(String encoded, int limit) {
        RecentProjectStore store = new RecentProjectStore(limit);
        if (encoded == null || encoded.isEmpty()) {
            return store;
        }
        String[] lines = encoded.split("\n", -1);
        if (lines.length == 0 || !"recent-v1".equals(lines[0])) {
            return store;
        }
        for (int i = 1; i < lines.length && store.size() < limit; i++) {
            String line = lines[i];
            if (line.isEmpty()) {
                continue;
            }
            String[] fields = line.split("\t", -1);
            if (fields.length != 5) {
                continue;
            }
            try {
                String id = decodeField(fields[0]);
                String kind = decodeField(fields[1]);
                String title = decodeField(fields[2]);
                String uri = decodeField(fields[3]);
                long timestamp = Long.parseLong(fields[4]);
                if (id.trim().isEmpty() || kind.trim().isEmpty()) {
                    continue;
                }
                if (KIND_URI.equals(kind) && uri.trim().isEmpty()) {
                    continue;
                }
                store.entries.add(new Entry(id, kind, title, uri, timestamp));
            } catch (IllegalArgumentException error) {
                // Skip malformed entries rather than losing the whole list.
            }
        }
        return store;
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
