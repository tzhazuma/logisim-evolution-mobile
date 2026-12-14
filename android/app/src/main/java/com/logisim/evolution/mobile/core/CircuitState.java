package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Simulation state of one circuit instance: its pending {@link EventQueue}, current net values,
 * and child circuit states.
 *
 * <p>Values are addressed by net id. Each state keeps the width of every net it owns so that
 * {@link #reset()} can restore every net to {@code Value.unknown(width)}. Net values, event
 * queues, and children are per-state; stepping and resetting a state only touches that state,
 * while {@link #reset()} also resets children recursively.
 *
 * <p>Dotted paths resolve a net inside a nested state, for example {@code "alu.adder.net.3"}:
 * every segment but the last names a child, an optional literal {@code net}/{@code nets} may
 * precede the final segment, and the last segment is the numeric net id.
 */
public final class CircuitState {

    private final CircuitState parent;
    private final String name;
    private final EventQueue queue;
    private final Map<Integer, Integer> netWidths;
    private final Map<Integer, Value> netValues;
    private final Map<String, CircuitState> children;

    /**
     * Creates a root state with a fresh event queue.
     *
     * @param name display name of this state
     * @param netWidths width of every net owned by this state, keyed by net id
     */
    public CircuitState(String name, Map<Integer, Integer> netWidths) {
        this(name, null, new EventQueue(), netWidths);
    }

    /**
     * Creates a state attached to {@code parent} with a fresh event queue.
     *
     * @param name display name of this state
     * @param parent enclosing state, or {@code null} for a root state
     * @param netWidths width of every net owned by this state, keyed by net id
     */
    public CircuitState(String name, CircuitState parent, Map<Integer, Integer> netWidths) {
        this(name, parent, new EventQueue(), netWidths);
    }

    /**
     * Creates a state with an explicit event queue.
     *
     * @param name display name of this state
     * @param parent enclosing state, or {@code null} for a root state
     * @param queue event queue backing this state
     * @param netWidths width of every net owned by this state, keyed by net id
     */
    public CircuitState(
            String name, CircuitState parent, EventQueue queue, Map<Integer, Integer> netWidths) {
        if (name == null || name.isEmpty()) {
            throw new IllegalArgumentException("name must not be empty");
        }
        Objects.requireNonNull(queue, "queue must not be null");
        Objects.requireNonNull(netWidths, "netWidths must not be null");

        final var widths = new LinkedHashMap<Integer, Integer>();
        for (final var entry : netWidths.entrySet()) {
            final var netId = entry.getKey();
            final var width = entry.getValue();
            if (netId == null || width == null) {
                throw new IllegalArgumentException("netWidths must not contain nulls");
            }
            if (netId < 0) {
                throw new IllegalArgumentException("netId must be non-negative: " + netId);
            }
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "width of net " + netId + " must be between 1 and "
                                + Value.MAX_WIDTH + ": " + width);
            }
            widths.put(netId, width);
        }

        this.name = name;
        this.parent = parent;
        this.queue = queue;
        this.netWidths = Collections.unmodifiableMap(widths);
        this.netValues = new LinkedHashMap<>();
        this.children = new LinkedHashMap<>();
        resetValues();
    }

    public String name() {
        return name;
    }

    /** Returns the enclosing state, or {@code null} when this is a root state. */
    public CircuitState parent() {
        return parent;
    }

    public EventQueue queue() {
        return queue;
    }

    /** Read-only view of the net id to width mapping owned by this state. */
    public Map<Integer, Integer> netWidths() {
        return netWidths;
    }

    /** Read-only view of this state's current net values. */
    public Map<Integer, Value> netValues() {
        return Collections.unmodifiableMap(netValues);
    }

    /** Read-only view of this state's children, keyed by child name. */
    public Map<String, CircuitState> children() {
        return Collections.unmodifiableMap(children);
    }

    /** Returns the width of {@code netId}, or throws when the net is not owned here. */
    public int netWidth(int netId) {
        final var width = netWidths.get(netId);
        if (width == null) {
            throw new IllegalArgumentException("unknown net id: " + netId);
        }
        return width;
    }

    /** Returns the current local value of {@code netId}, or {@code null} if it has none. */
    public Value getLocal(int netId) {
        return netValues.get(netId);
    }

    /** Returns the current width-restored local value of {@code netId}. */
    public Value localValue(int netId) {
        final var width = netWidth(netId);
        final var value = netValues.get(netId);
        return value != null ? value : Value.unknown(width);
    }

    /**
     * Sets the local value of {@code netId}.
     *
     * @return the previous value, or {@code null} if the net had none
     * @throws IllegalArgumentException if the net is unknown here or the width does not match
     */
    public Value setLocal(int netId, Value value) {
        final var width = netWidth(netId);
        Objects.requireNonNull(value, "value must not be null");
        if (value.width() != width) {
            throw new IllegalArgumentException(
                    "value width " + value.width() + " does not match net " + netId
                            + " width " + width);
        }
        return netValues.put(netId, value);
    }

    /** Returns the child with {@code childName}, creating it when absent. */
    public CircuitState child(String childName, Map<Integer, Integer> childNetWidths) {
        Objects.requireNonNull(childName, "childName must not be null");
        final var existing = children.get(childName);
        if (existing != null) {
            return existing;
        }
        final var child = new CircuitState(childName, this, queue, childNetWidths);
        children.put(childName, child);
        return child;
    }

    /** Returns the existing child with {@code childName}, or {@code null}. */
    public CircuitState getChild(String childName) {
        return children.get(childName);
    }

    /**
     * Reads a net value through a dotted path, for example {@code "alu.adder.net.3"}.
     *
     * @throws IllegalArgumentException if any child segment or the net id cannot be resolved
     */
    public Value getByPath(String path) {
        if (path == null || path.isEmpty()) {
            throw new IllegalArgumentException("path must not be empty");
        }
        final var segments = path.split("\\.", -1);
        var state = this;
        var index = 0;
        while (index < segments.length - 1) {
            final var segment = segments[index];
            if (segment.isEmpty()) {
                throw new IllegalArgumentException("empty path segment in: " + path);
            }
            if (isNetMarker(segment) && index + 1 == segments.length - 1) {
                index++;
                break;
            }
            final var child = state.children.get(segment);
            if (child == null) {
                throw new IllegalArgumentException(
                        "unknown state '" + segment + "' in path: " + path);
            }
            state = child;
            index++;
        }
        if (index >= segments.length) {
            throw new IllegalArgumentException("path has no net id: " + path);
        }
        final var last = segments[segments.length - 1];
        if (last.isEmpty() || isNetMarker(last)) {
            throw new IllegalArgumentException("path has no net id: " + path);
        }
        final int netId;
        try {
            netId = Integer.parseInt(last);
        } catch (NumberFormatException malformed) {
            throw new IllegalArgumentException(
                    "net id must be numeric in path: " + path, malformed);
        }
        return state.localValue(netId);
    }

    /** Alias of {@link #getByPath(String)}. */
    public Value resolve(String path) {
        return getByPath(path);
    }

    /**
     * Drains every event scheduled for the earliest pending time, applies their net values to
     * this state, and returns the ids of nets whose values actually changed.
     *
     * @throws IllegalArgumentException if an event targets an unknown net or has a wrong width
     */
    public List<Integer> step() {
        final var batch = queue.drainBatch();
        if (batch.isEmpty()) {
            return List.of();
        }
        final var changed = new LinkedHashSet<Integer>();
        for (final var event : batch) {
            final var netId = event.netId();
            final var width = netWidth(netId);
            final var value = event.value();
            if (value.width() != width) {
                throw new IllegalArgumentException(
                        "event value width " + value.width() + " does not match net " + netId
                                + " width " + width);
            }
            final var previous = netValues.put(netId, value);
            if (!value.equals(previous)) {
                changed.add(netId);
            }
        }
        return Collections.unmodifiableList(new ArrayList<>(changed));
    }

    /** Clears pending events and restores every net here and in all children to unknown. */
    public void reset() {
        queue.clear();
        resetValues();
        for (final var child : children.values()) {
            child.reset();
        }
    }

    private void resetValues() {
        netValues.clear();
        for (final var entry : netWidths.entrySet()) {
            netValues.put(entry.getKey(), Value.unknown(entry.getValue()));
        }
    }

    private static boolean isNetMarker(String segment) {
        return "net".equals(segment) || "nets".equals(segment);
    }

    @Override
    public String toString() {
        return "CircuitState{name=" + name
                + ", nets=" + netValues.size()
                + ", children=" + children.keySet()
                + ", queueTime=" + queue.time()
                + ", pending=" + queue.size() + "}";
    }
}
