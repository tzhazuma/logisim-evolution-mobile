package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Editable snapshot of one circuit: its display name, {@link ComponentNode}s, and {@link Net}s.
 *
 * <p>The document enforces referential integrity. Every net endpoint must name a component that
 * is present, drivers must address output ports, and sinks must address input ports. A component
 * that is still referenced by a net cannot be removed; remove the connected nets first. Component
 * ids and net ids are unique within a document.
 *
 * <p>{@link #copy()} returns an independent snapshot. Components and nets are immutable, so the
 * snapshot shares them and copies only the document's own indexes.
 */
public final class CircuitDocument {

    /** Position of a component on the canvas, in Logisim canvas units. */
    public record Position(int x, int y) {
    }

    private final String name;
    private final Map<String, ComponentNode> components = new LinkedHashMap<>();
    private final Map<Integer, Net> nets = new LinkedHashMap<>();
    private final Map<String, Position> positions = new LinkedHashMap<>();

    /**
     * Creates an empty document.
     *
     * @throws IllegalArgumentException if the name is null or blank
     */
    public CircuitDocument(String name) {
        if (name == null || name.isBlank()) {
            throw new IllegalArgumentException("name must not be blank");
        }
        this.name = name;
    }

    private CircuitDocument(CircuitDocument source) {
        this.name = source.name;
        this.components.putAll(source.components);
        this.nets.putAll(source.nets);
        this.positions.putAll(source.positions);
    }

    public String name() {
        return name;
    }

    /** Components in insertion order. */
    public List<ComponentNode> components() {
        return Collections.unmodifiableList(new ArrayList<>(components.values()));
    }

    /** Nets in insertion order. */
    public List<Net> nets() {
        return Collections.unmodifiableList(new ArrayList<>(nets.values()));
    }

    /** Component positions keyed by component id. */
    public Map<String, Position> positions() {
        return Collections.unmodifiableMap(new LinkedHashMap<>(positions));
    }

    /** Returns the component with {@code id}, or {@code null}. */
    public ComponentNode component(String id) {
        return id == null ? null : components.get(id);
    }

    /** Returns the net with {@code id}, or {@code null}. */
    public Net net(int id) {
        return nets.get(id);
    }

    /** Returns the position of the component with {@code id}, or {@code null}. */
    public Position position(String id) {
        return id == null ? null : positions.get(id);
    }

    public boolean containsComponent(String id) {
        return id != null && components.containsKey(id);
    }

    public boolean containsNet(int id) {
        return nets.containsKey(id);
    }

    /**
     * Adds a component at the given canvas position.
     *
     * @throws IllegalArgumentException if the component is null or its id is already present
     */
    public void addComponent(ComponentNode component, int x, int y) {
        Objects.requireNonNull(component, "component must not be null");
        final var id = component.id();
        if (components.containsKey(id)) {
            throw new IllegalArgumentException("duplicate component id: " + id);
        }
        components.put(id, component);
        positions.put(id, new Position(x, y));
    }

    /**
     * Removes a component and its recorded position.
     *
     * @return the removed component, or {@code null} when no such component exists
     * @throws IllegalArgumentException if the component is still referenced by a net
     */
    public ComponentNode removeComponent(String id) {
        if (id == null || !components.containsKey(id)) {
            return null;
        }
        for (final var net : nets.values()) {
            if (touches(net, id)) {
                throw new IllegalArgumentException(
                        "component " + id + " is still connected by net " + net.id());
            }
        }
        positions.remove(id);
        return components.remove(id);
    }

    /**
     * Moves a component to the given canvas position.
     *
     * @return {@code true} when the component exists and its position was updated
     */
    public boolean moveComponent(String id, int x, int y) {
        if (id == null || !components.containsKey(id)) {
            return false;
        }
        positions.put(id, new Position(x, y));
        return true;
    }

    /**
     * Adds a net. Every endpoint must reference an existing component and a port of the correct
     * direction.
     *
     * @throws IllegalArgumentException if the net is null, its id is already present, or an
     *     endpoint is invalid
     */
    public void addNet(Net net) {
        Objects.requireNonNull(net, "net must not be null");
        if (nets.containsKey(net.id())) {
            throw new IllegalArgumentException("duplicate net id: " + net.id());
        }
        for (final var driver : net.drivers()) {
            requireEndpoint(driver, true);
        }
        for (final var sink : net.sinks()) {
            requireEndpoint(sink, false);
        }
        nets.put(net.id(), net);
    }

    private void requireEndpoint(Net.Endpoint endpoint, boolean driver) {
        final var component = components.get(endpoint.componentId());
        if (component == null) {
            throw new IllegalArgumentException(
                    "net endpoint references unknown component: " + endpoint.componentId());
        }
        final var portName = driver
                ? component.outputName(endpoint.portId())
                : component.inputName(endpoint.portId());
        if (portName == null) {
            throw new IllegalArgumentException(
                    "component " + component.id() + " has no "
                            + (driver ? "output" : "input") + " port " + endpoint.portId());
        }
    }

    /**
     * Removes a net.
     *
     * @return the removed net, or {@code null} when no such net exists
     */
    public Net removeNet(int id) {
        return nets.remove(id);
    }

    /** Nets whose drivers or sinks reference {@code componentId}, in insertion order. */
    public List<Net> netsFor(String componentId) {
        if (componentId == null) {
            return List.of();
        }
        final var found = new ArrayList<Net>();
        for (final var net : nets.values()) {
            if (touches(net, componentId)) {
                found.add(net);
            }
        }
        return Collections.unmodifiableList(found);
    }

    private static boolean touches(Net net, String componentId) {
        for (final var driver : net.drivers()) {
            if (driver.componentId().equals(componentId)) {
                return true;
            }
        }
        for (final var sink : net.sinks()) {
            if (sink.componentId().equals(componentId)) {
                return true;
            }
        }
        return false;
    }

    /** Returns an independent snapshot of this document. */
    public CircuitDocument copy() {
        return new CircuitDocument(this);
    }

    @Override
    public String toString() {
        return "CircuitDocument{name=" + name
                + ", components=" + components.size()
                + ", nets=" + nets.size() + "}";
    }
}
