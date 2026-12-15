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
 *
 * <p>Unknown project, circuit, component and wire children (for example
 * {@code <toolbar>} and {@code <options>}) are kept as an ordered node tree so
 * a read/write round trip does not discard them, their attributes, their text
 * or comments inside them.
 */
public final class CircProject {

    /** A point on the Logisim canvas. */
    public record Point(int x, int y) {
    }

    /** A library declaration from the {@code <lib>} element. */
    public static final class Library {
        private final String desc;
        private final String name;
        private final Map<String, String> extraAttributes;
        private final List<XmlNode> extraChildren;

        public Library(String desc, String name) {
            this(desc, name, Map.of(), List.of());
        }

        Library(String desc, String name, Map<String, String> extraAttributes,
                List<XmlNode> extraChildren) {
            this.desc = desc == null ? "" : desc;
            this.name = Objects.requireNonNull(name, "name");
            this.extraAttributes = copyAttributes(
                    extraAttributes == null ? Map.of() : extraAttributes);
            this.extraChildren = copyList(
                    extraChildren == null ? List.of() : extraChildren, "extraChildren");
        }

        public String desc() {
            return desc;
        }

        public String name() {
            return name;
        }

        public Map<String, String> extraAttributes() {
            return extraAttributes;
        }

        public List<XmlNode> extraChildren() {
            return extraChildren;
        }

        @Override
        public boolean equals(Object other) {
            return other instanceof Library library && desc.equals(library.desc)
                    && name.equals(library.name)
                    && extraAttributes.equals(library.extraAttributes)
                    && extraChildren.equals(library.extraChildren);
        }

        @Override
        public int hashCode() {
            return Objects.hash(desc, name, extraAttributes, extraChildren);
        }

        @Override
        public String toString() {
            return "Library{desc=" + desc + ", name=" + name + "}";
        }
    }

    private final Map<String, String> attributes;
    private final String mainCircuitName;
    private final List<Library> libraries;
    private final List<Circuit> circuits;
    private final List<XmlPart> parts;
    private final Map<String, String> mainExtraAttributes;
    private final List<XmlNode> mainExtraChildren;
    private final List<XmlNode> prologueNodes;
    private final List<XmlNode> epilogueNodes;

    CircProject(Map<String, String> attributes, String mainCircuitName, List<Circuit> circuits) {
        this(attributes, mainCircuitName, List.of(), circuits);
    }

    CircProject(Map<String, String> attributes, String mainCircuitName,
            List<Library> libraries, List<Circuit> circuits) {
        this(attributes, mainCircuitName, libraries, circuits, null);
    }

    CircProject(Map<String, String> attributes, String mainCircuitName,
            List<Library> libraries, List<Circuit> circuits, List<XmlPart> parts) {
        this(attributes, mainCircuitName, libraries, circuits, parts, Map.of(), List.of());
    }

    CircProject(Map<String, String> attributes, String mainCircuitName,
            List<Library> libraries, List<Circuit> circuits, List<XmlPart> parts,
            Map<String, String> mainExtraAttributes, List<XmlNode> mainExtraChildren) {
        this(attributes, mainCircuitName, libraries, circuits, parts, mainExtraAttributes,
                mainExtraChildren, List.of(), List.of());
    }

    CircProject(Map<String, String> attributes, String mainCircuitName,
            List<Library> libraries, List<Circuit> circuits, List<XmlPart> parts,
            Map<String, String> mainExtraAttributes, List<XmlNode> mainExtraChildren,
            List<XmlNode> prologueNodes, List<XmlNode> epilogueNodes) {
        this.attributes = copyAttributes(attributes);
        this.mainCircuitName = mainCircuitName;
        this.libraries = copyList(libraries, "libraries");
        this.circuits = copyList(circuits, "circuits");
        this.parts = parts == null
                ? defaultProjectParts(this.mainCircuitName, this.libraries.size(), this.circuits.size())
                : copyList(parts, "parts");
        this.mainExtraAttributes = copyAttributes(
                mainExtraAttributes == null ? Map.of() : mainExtraAttributes);
        this.mainExtraChildren = copyList(
                mainExtraChildren == null ? List.of() : mainExtraChildren, "mainExtraChildren");
        this.prologueNodes = copyList(
                prologueNodes == null ? List.of() : prologueNodes, "prologueNodes");
        this.epilogueNodes = copyList(
                epilogueNodes == null ? List.of() : epilogueNodes, "epilogueNodes");
    }

    private static List<XmlPart> defaultProjectParts(String mainCircuitName,
            int libraryCount, int circuitCount) {
        final var order = new ArrayList<XmlPart>(libraryCount + circuitCount + 1);
        for (int i = 0; i < libraryCount; i++) {
            order.add(XmlPart.library(i));
        }
        if (mainCircuitName != null && !mainCircuitName.isEmpty()) {
            order.add(XmlPart.main());
        }
        for (int i = 0; i < circuitCount; i++) {
            order.add(XmlPart.circuit(i));
        }
        return order;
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

    public Map<String, String> mainExtraAttributes() {
        return mainExtraAttributes;
    }

    public List<XmlNode> mainExtraChildren() {
        return mainExtraChildren;
    }

    public List<XmlNode> prologueNodes() {
        return prologueNodes;
    }

    public List<XmlNode> epilogueNodes() {
        return epilogueNodes;
    }

    /** Unknown or comment child nodes of {@code <project>}, in document order. */
    public List<XmlNode> extraChildren() {
        final var result = new ArrayList<XmlNode>();
        for (final var part : parts) {
            if (part.kind == XmlPart.Kind.XML) {
                result.add(part.node);
            }
        }
        return Collections.unmodifiableList(result);
    }

    List<XmlPart> parts() {
        return parts;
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
        private final Map<String, String> extraAttributes;
        private final List<Component> components;
        private final List<Wire> wires;
        private final List<XmlPart> parts;

        Circuit(String name, Map<String, String> attributes,
                List<Component> components, List<Wire> wires) {
            this(name, attributes, Map.of(), components, wires, null);
        }

        Circuit(String name, Map<String, String> attributes,
                Map<String, String> extraAttributes, List<Component> components,
                List<Wire> wires, List<XmlPart> parts) {
            if (name == null || name.isEmpty()) {
                throw new IllegalArgumentException("name must not be empty");
            }
            this.name = name;
            this.attributes = copyAttributes(attributes);
            this.extraAttributes = copyAttributes(
                    extraAttributes == null ? Map.of() : extraAttributes);
            this.components = copyList(components, "components");
            this.wires = copyList(wires, "wires");
            if (parts == null) {
                final var order = new ArrayList<XmlPart>();
                for (final var key : this.attributes.keySet()) {
                    order.add(XmlPart.attribute(key));
                }
                for (int i = 0; i < this.components.size(); i++) {
                    order.add(XmlPart.component(i));
                }
                for (int i = 0; i < this.wires.size(); i++) {
                    order.add(XmlPart.wire(i));
                }
                this.parts = Collections.unmodifiableList(order);
            } else {
                this.parts = copyList(parts, "parts");
            }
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

        /** Additional attributes written on the {@code <circuit>} tag. */
        public Map<String, String> extraAttributes() {
            return extraAttributes;
        }

        public List<Component> components() {
            return components;
        }

        public List<Wire> wires() {
            return wires;
        }

        /** Unknown or comment child nodes of {@code <circuit>}, in document order. */
        public List<XmlNode> extraChildren() {
            final var result = new ArrayList<XmlNode>();
            for (final var part : parts) {
                if (part.kind == XmlPart.Kind.XML) {
                    result.add(part.node);
                }
            }
            return Collections.unmodifiableList(result);
        }

        List<XmlPart> parts() {
            return parts;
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
        private final Map<String, String> extraAttributes;
        private final List<XmlPart> parts;

        Component(String lib, String name, Point location, Map<String, String> attributes) {
            this(lib, name, location, attributes, Map.of(), null);
        }

        Component(String lib, String name, Point location, Map<String, String> attributes,
                Map<String, String> extraAttributes, List<XmlPart> parts) {
            if (name == null || name.isEmpty()) {
                throw new IllegalArgumentException("name must not be empty");
            }
            this.lib = lib == null ? "" : lib;
            this.name = name;
            this.location = Objects.requireNonNull(location, "location");
            this.attributes = copyAttributes(attributes);
            this.extraAttributes = copyAttributes(
                    extraAttributes == null ? Map.of() : extraAttributes);
            if (parts == null) {
                final var order = new ArrayList<XmlPart>();
                for (final var key : this.attributes.keySet()) {
                    order.add(XmlPart.attribute(key));
                }
                this.parts = Collections.unmodifiableList(order);
            } else {
                this.parts = copyList(parts, "parts");
            }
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

        /** Additional attributes written on the {@code <comp>} tag. */
        public Map<String, String> extraAttributes() {
            return extraAttributes;
        }

        /** Unknown or comment child nodes of {@code <comp>}, in document order. */
        public List<XmlNode> extraChildren() {
            final var result = new ArrayList<XmlNode>();
            for (final var part : parts) {
                if (part.kind == XmlPart.Kind.XML) {
                    result.add(part.node);
                }
            }
            return Collections.unmodifiableList(result);
        }

        List<XmlPart> parts() {
            return parts;
        }

        @Override
        public String toString() {
            return "Component{lib=" + lib + ", name=" + name + ", loc=" + location + "}";
        }
    }

    /** One orthogonal {@code <wire from="(x,y)" to="(x,y)"/>} segment. */
    public static final class Wire {
        private final Point from;
        private final Point to;
        private final Map<String, String> extraAttributes;
        private final List<XmlNode> extraChildren;

        Wire(Point from, Point to) {
            this(from, to, Map.of(), List.of());
        }

        Wire(Point from, Point to, Map<String, String> extraAttributes,
                List<XmlNode> extraChildren) {
            this.from = Objects.requireNonNull(from, "from");
            this.to = Objects.requireNonNull(to, "to");
            if (from.x() != to.x() && from.y() != to.y()) {
                throw new IllegalArgumentException("wire must be orthogonal: " + from + " -> " + to);
            }
            this.extraAttributes = copyAttributes(
                    extraAttributes == null ? Map.of() : extraAttributes);
            this.extraChildren = copyList(
                    extraChildren == null ? List.of() : extraChildren, "extraChildren");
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

        /** Additional attributes written on the {@code <wire>} tag. */
        public Map<String, String> extraAttributes() {
            return extraAttributes;
        }

        /** Unknown or comment child nodes of {@code <wire>}, in document order. */
        public List<XmlNode> extraChildren() {
            return extraChildren;
        }

        @Override
        public String toString() {
            return "Wire{" + from + " -> " + to + "}";
        }
    }

    /** Node preserved from an unknown part of the XML document. */
    public static final class XmlNode {
        public enum Kind { ELEMENT, TEXT, COMMENT, CDATA }

        private final Kind kind;
        private final String name;
        private final Map<String, String> attributes;
        private final List<XmlNode> children;
        private final String text;

        private XmlNode(Kind kind, String name, Map<String, String> attributes,
                List<XmlNode> children, String text) {
            this.kind = Objects.requireNonNull(kind, "kind");
            this.name = name;
            this.attributes = copyAttributes(attributes == null ? Map.of() : attributes);
            this.children = copyList(children == null ? List.of() : children, "children");
            this.text = text;
        }

        static XmlNode element(String name, Map<String, String> attributes,
                List<XmlNode> children) {
            return new XmlNode(Kind.ELEMENT, Objects.requireNonNull(name, "name"),
                    attributes, children, null);
        }

        static XmlNode text(String text) {
            return new XmlNode(Kind.TEXT, null, null, null,
                    Objects.requireNonNull(text, "text"));
        }

        static XmlNode cdata(String text) {
            return new XmlNode(Kind.CDATA, null, null, null,
                    Objects.requireNonNull(text, "text"));
        }

        static XmlNode comment(String text) {
            return new XmlNode(Kind.COMMENT, null, null, null,
                    Objects.requireNonNull(text, "text"));
        }

        public Kind kind() {
            return kind;
        }

        /** Element name, or {@code null} for text, CDATA and comment nodes. */
        public String name() {
            return name;
        }

        /** Ordered attributes of an element node. */
        public Map<String, String> attributes() {
            return attributes;
        }

        public List<XmlNode> children() {
            return children;
        }

        /** Text content for text, CDATA and comment nodes; {@code null} for elements. */
        public String text() {
            return text;
        }
    }

    /** One ordered child item of a project, circuit or component. */
    static final class XmlPart {
        enum Kind { LIBRARY, MAIN, CIRCUIT, ATTRIBUTE, COMPONENT, WIRE, XML }

        final Kind kind;
        final String key;
        final int index;
        final XmlNode node;

        private XmlPart(Kind kind, String key, int index, XmlNode node) {
            this.kind = kind;
            this.key = key;
            this.index = index;
            this.node = node;
        }

        static XmlPart library(int index) {
            return new XmlPart(Kind.LIBRARY, null, index, null);
        }

        static XmlPart main() {
            return new XmlPart(Kind.MAIN, null, -1, null);
        }

        static XmlPart circuit(int index) {
            return new XmlPart(Kind.CIRCUIT, null, index, null);
        }

        static XmlPart attribute(String key) {
            return new XmlPart(Kind.ATTRIBUTE, Objects.requireNonNull(key, "key"), -1, null);
        }

        static XmlPart component(int index) {
            return new XmlPart(Kind.COMPONENT, null, index, null);
        }

        static XmlPart wire(int index) {
            return new XmlPart(Kind.WIRE, null, index, null);
        }

        static XmlPart xml(XmlNode node) {
            return new XmlPart(Kind.XML, null, -1, Objects.requireNonNull(node, "node"));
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
