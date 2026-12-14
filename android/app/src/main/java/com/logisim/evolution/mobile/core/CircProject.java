package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Immutable view of a Logisim-evolution project file ({@code .circ}).
 *
 * <p>Components are kept with their library name, tool name and full generic
 * attribute map, so libraries and tools that the mobile build does not know
 * about are preserved instead of being dropped. Coordinates use the Logisim
 * canvas units, and wires are stored as orthogonal segments exactly as they
 * appear in the XML.
 */
public final class CircProject {

    /** A point on the Logisim canvas. */
    public record Point(int x, int y) {
    }

    /** A library declaration from the {@code <lib>} element. */
    public record Library(String desc, String name) {
    }

    private final Map<String, String> attributes;
    private final String mainCircuitName;
    private final List<Library> libraries;
    private final List<Circuit> circuits;

    CircProject(Map<String, String> attributes, String mainCircuitName, List<Circuit> circuits) {
        this(attributes, mainCircuitName, List.of(), circuits);
    }

    CircProject(Map<String, String> attributes, String mainCircuitName,
            List<Library> libraries, List<Circuit> circuits) {
        this.attributes = copyAttributes(attributes);
        this.mainCircuitName = mainCircuitName;
        this.libraries = copyList(libraries, "libraries");
        this.circuits = copyList(circuits, "circuits");
    }

    /** Attributes of the {@code <project>} element, for example {@code source}. */
    public Map<String, String> attributes() {
        return attributes;
    }

    /** Contents of {@code <main name="..."/>}, or {@code null} when absent. */
    public String mainCircuitName() {
        return mainCircuitName;
    }

    public List<Library> libraries() {
        return libraries;
    }

    public List<Circuit> circuits() {
        return circuits;
    }

    /** Returns the first circuit with the given name, or {@code null}. */
    public Circuit circuit(String name) {
        if (name == null) {
            return null;
        }
        for (final var circuit : circuits) {
            if (circuit.name().equals(name)) {
                return circuit;
            }
        }
        return null;
    }

    @Override
    public String toString() {
        return "CircProject{main=" + mainCircuitName + ", circuits=" + circuits.size() + "}";
    }

    /** One {@code <circuit>} element. */
    public static final class Circuit {
        private final String name;
        private final Map<String, String> attributes;
        private final List<Component> components;
        private final List<Wire> wires;

        Circuit(String name, Map<String, String> attributes,
                List<Component> components, List<Wire> wires) {
            if (name == null || name.isEmpty()) {
                throw new IllegalArgumentException("name must not be empty");
            }
            this.name = name;
            this.attributes = copyAttributes(attributes);
            this.components = copyList(components, "components");
            this.wires = copyList(wires, "wires");
        }

        public String name() {
            return name;
        }

        /** Attributes declared by the circuit's {@code <a>} children. */
        public Map<String, String> attributes() {
            return attributes;
        }

        public String attribute(String name) {
            return name == null ? null : attributes.get(name);
        }

        public List<Component> components() {
            return components;
        }

        public List<Wire> wires() {
            return wires;
        }

        @Override
        public String toString() {
            return "Circuit{name=" + name + ", components=" + components.size()
                    + ", wires=" + wires.size() + "}";
        }
    }

    /** One {@code <comp lib=".." name=".." loc="..">} element. */
    public static final class Component {
        private final String lib;
        private final String name;
        private final Point location;
        private final Map<String, String> attributes;

        Component(String lib, String name, Point location, Map<String, String> attributes) {
            if (name == null || name.isEmpty()) {
                throw new IllegalArgumentException("name must not be empty");
            }
            this.lib = lib == null ? "" : lib;
            this.name = name;
            this.location = Objects.requireNonNull(location, "location");
            this.attributes = copyAttributes(attributes);
        }

        /** Library name as written in the file, or {@code ""} when absent. */
        public String lib() {
            return lib;
        }

        public boolean hasLibrary() {
            return !lib.isEmpty();
        }

        public String name() {
            return name;
        }

        /** Centre coordinate of the component on the canvas. */
        public Point location() {
            return location;
        }

        public int x() {
            return location.x();
        }

        public int y() {
            return location.y();
        }

        public Map<String, String> attributes() {
            return attributes;
        }

        public String attribute(String name) {
            return name == null ? null : attributes.get(name);
        }

        @Override
        public String toString() {
            return "Component{lib=" + lib + ", name=" + name + ", loc=" + location + "}";
        }
    }

    /** One orthogonal {@code <wire from="(x,y)" to="(x,y)"/> segment. */
    public static final class Wire {
        private final Point from;
        private final Point to;

        Wire(Point from, Point to) {
            this.from = Objects.requireNonNull(from, "from");
            this.to = Objects.requireNonNull(to, "to");
            if (from.x() != to.x() && from.y() != to.y()) {
                throw new IllegalArgumentException("wire must be orthogonal: " + from + " -> " + to);
            }
        }

        public Point from() {
            return from;
        }

        public Point to() {
            return to;
        }

        public boolean horizontal() {
            return from.y() == to.y();
        }

        public boolean vertical() {
            return from.x() == to.x();
        }

        public int length() {
            return Math.abs(to.x() - from.x()) + Math.abs(to.y() - from.y());
        }

        @Override
        public String toString() {
            return "Wire{" + from + " -> " + to + "}";
        }
    }

    static Map<String, String> copyAttributes(Map<String, String> attributes) {
        Objects.requireNonNull(attributes, "attributes");
        final var copy = new LinkedHashMap<String, String>();
        for (final var entry : attributes.entrySet()) {
            final var key = Objects.requireNonNull(entry.getKey(), "attribute name");
            final var value = Objects.requireNonNull(entry.getValue(), "attribute value");
            copy.put(key, value);
        }
        return Collections.unmodifiableMap(copy);
    }

    private static <T> List<T> copyList(List<T> items, String name) {
        Objects.requireNonNull(items, name);
        final var copy = new ArrayList<T>(items.size());
        for (final var item : items) {
            copy.add(Objects.requireNonNull(item, name + " entry"));
        }
        return Collections.unmodifiableList(copy);
    }
}
