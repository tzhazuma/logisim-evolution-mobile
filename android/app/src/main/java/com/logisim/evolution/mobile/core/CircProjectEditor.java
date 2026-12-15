package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Immutable structural edits on a {@link CircProject}.
 *
 * <p>Every operation returns a new project and leaves the input untouched. Other circuits,
 * libraries, unknown XML parts and read/write metadata are carried over by reference or copy.
 * Components are addressed by their index in the selected circuit.
 */
public final class CircProjectEditor {

    private CircProjectEditor() {
    }

    /** Default facing used by upstream components that omit the {@code facing} attribute. */
    public static String effectiveFacing(CircProject.Component component) {
        Objects.requireNonNull(component, "component");
        final String facing = component.attribute("facing");
        if (facing != null && !facing.isBlank()) {
            return facing.trim().toLowerCase(Locale.ROOT);
        }
        return switch (component.name()) {
            case "Power" -> "north";
            case "Ground", "Pull Resistor" -> "south";
            case "Tunnel" -> "west";
            default -> "east";
        };
    }

    /** Cycles the effective facing clockwise: east -> south -> west -> north -> east. */
    public static String nextFacing(String facing) {
        final String current = facing == null ? "east" : facing.trim().toLowerCase(Locale.ROOT);
        return switch (current) {
            case "east" -> "south";
            case "south" -> "west";
            case "west" -> "north";
            case "north" -> "east";
            default -> "east";
        };
    }

    /** Rotates the selected component clockwise by updating its {@code facing} attribute. */
    public static CircProject rotateComponent(CircProject project, String circuitName, int index) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Component component = requireComponent(circuit, index);
        return updateAttribute(project, circuitName, index, "facing",
                nextFacing(effectiveFacing(component)));
    }

    /** Appends a component to the circuit. */
    public static CircProject addComponent(CircProject project, String circuitName,
            String library, String name, int x, int y, Map<String, String> attributes) {
        Objects.requireNonNull(project, "project must not be null");
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        if (name == null || name.isEmpty()) {
            throw new IllegalArgumentException("component name must not be empty");
        }
        final String canonical = canonicalLibrary(library);
        if (canonical == null) {
            throw new IllegalArgumentException("unknown library: " + library);
        }
        final Map<String, String> attrs = new LinkedHashMap<>();
        if (attributes != null) {
            for (final var entry : attributes.entrySet()) {
                if (entry.getKey() != null && entry.getValue() != null) {
                    attrs.put(entry.getKey(), entry.getValue());
                }
            }
        }

        CircProject updatedLibraries = project;
        final String libToken = ensureLibrary(project, canonical);
        if (libToken == null) {
            // No library declarations exist: use the canonical name directly.
            final var components = new ArrayList<>(circuit.components());
            components.add(new CircProject.Component(canonical, name,
                    new CircProject.Point(x, y), attrs));
            final var parts = new ArrayList<>(circuit.parts());
            insertComponentPart(parts, components.size() - 1);
            return replaceCircuit(project, circuitName, rebuildCircuit(circuit, components, parts));
        }
        updatedLibraries = withLibraryIfMissing(project, canonical, libToken);
        final var components = new ArrayList<>(circuit.components());
        components.add(new CircProject.Component(libToken, name,
                new CircProject.Point(x, y), attrs));
        final var parts = new ArrayList<>(circuit.parts());
        insertComponentPart(parts, components.size() - 1);
        return replaceCircuit(updatedLibraries, circuitName,
                rebuildCircuit(circuit, components, parts));
    }

    /** Removes the component at {@code index}; unrelated wires and other circuits stay intact. */
    public static CircProject deleteComponent(CircProject project, String circuitName, int index) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        requireComponent(circuit, index);
        final var components = new ArrayList<>(circuit.components());
        components.remove(index);
        final var parts = new ArrayList<CircProject.XmlPart>();
        for (final var part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.COMPONENT) {
                if (part.index == index) {
                    continue;
                }
                if (part.index > index) {
                    parts.add(CircProject.XmlPart.component(part.index - 1));
                    continue;
                }
            }
            parts.add(part);
        }
        return replaceCircuit(project, circuitName, rebuildCircuit(circuit, components, parts));
    }

    /** Moves the component at {@code index} to a new canvas location. */
    public static CircProject moveComponent(CircProject project, String circuitName,
            int index, int x, int y) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Component old = requireComponent(circuit, index);
        if (old.x() == x && old.y() == y) {
            return project;
        }
        final var moved = new CircProject.Component(old.lib(), old.name(),
                new CircProject.Point(x, y), old.attributes(), old.extraAttributes(), old.parts());
        final var components = new ArrayList<>(circuit.components());
        components.set(index, moved);
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, components, new ArrayList<>(circuit.parts())));
    }

    /** Sets or removes one attribute, preserving unknown child nodes and extra attributes. */
    public static CircProject updateAttribute(CircProject project, String circuitName,
            int index, String attributeName, String value) {
        final Map<String, String> updates = new LinkedHashMap<>();
        updates.put(Objects.requireNonNull(attributeName, "attribute name"), value);
        return updateAttributes(project, circuitName, index, updates);
    }

    /** Applies several attribute updates atomically; a {@code null} value removes the attribute. */
    public static CircProject updateAttributes(CircProject project, String circuitName,
            int index, Map<String, String> updates) {
        Objects.requireNonNull(updates, "updates must not be null");
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Component old = requireComponent(circuit, index);

        final var attrs = new LinkedHashMap<>(old.attributes());
        for (final var entry : updates.entrySet()) {
            if (entry.getKey() == null) {
                continue;
            }
            if (entry.getValue() == null) {
                attrs.remove(entry.getKey());
            } else {
                attrs.put(entry.getKey(), entry.getValue());
            }
        }
        if (attrs.equals(old.attributes())) {
            return project;
        }

        final var parts = new ArrayList<CircProject.XmlPart>();
        final var emitted = new java.util.HashSet<String>();
        for (final var part : old.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.ATTRIBUTE) {
                if (attrs.containsKey(part.key)) {
                    parts.add(CircProject.XmlPart.attribute(part.key));
                    emitted.add(part.key);
                }
            } else {
                parts.add(part);
            }
        }
        for (final var key : attrs.keySet()) {
            if (!emitted.contains(key)) {
                parts.add(CircProject.XmlPart.attribute(key));
            }
        }
        final var updated = new CircProject.Component(old.lib(), old.name(), old.location(),
                attrs, old.extraAttributes(), parts);
        final var components = new ArrayList<>(circuit.components());
        components.set(index, updated);
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, components, new ArrayList<>(circuit.parts())));
    }

    // ---------------------------------------------------------------------------------------------
    // Wire editing. All operations return a new project and leave the input untouched.

    /** Appends an orthogonal, non-zero length wire segment to the circuit. */
    public static CircProject addWire(CircProject project, String circuitName,
            CircProject.Point from, CircProject.Point to) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Wire wire = WireEdit.createWire(from, to);
        final var wires = new ArrayList<>(circuit.wires());
        wires.add(wire);
        final var parts = new ArrayList<>(circuit.parts());
        insertWirePart(parts, wires.size() - 1);
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires, parts));
    }

    /** Removes the wire at {@code index}, keeping later wire indices and XML order consistent. */
    public static CircProject deleteWire(CircProject project, String circuitName, int index) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        requireWire(circuit, index);
        final var wires = new ArrayList<>(circuit.wires());
        wires.remove(index);
        final var parts = new ArrayList<CircProject.XmlPart>();
        for (final var part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.WIRE) {
                if (part.index == index) {
                    continue;
                }
                if (part.index > index) {
                    parts.add(CircProject.XmlPart.wire(part.index - 1));
                    continue;
                }
            }
            parts.add(part);
        }
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires, parts));
    }

    /**
     * Splits the wire at {@code index} at an interior point into two collinear segments.
     * Both resulting segments inherit the original wire's extra attributes and children.
     */
    public static CircProject splitWire(CircProject project, String circuitName,
            int index, CircProject.Point point) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Wire wire = requireWire(circuit, index);
        WireEdit.requireValidPoint(point, "point");
        if (!WireEdit.isStrictlyInside(wire, point)) {
            throw new IllegalArgumentException("point must lie strictly inside wire " + index
                    + ": " + WireEdit.formatPoint(point));
        }
        final CircProject.Wire first =
                WireEdit.copyWireWithEndpoints(wire, wire.from(), point);
        final CircProject.Wire second =
                WireEdit.copyWireWithEndpoints(wire, point, wire.to());
        final var wires = new ArrayList<>(circuit.wires());
        wires.set(index, first);
        wires.add(index + 1, second);
        final var parts = new ArrayList<CircProject.XmlPart>();
        for (final var part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.WIRE) {
                if (part.index == index) {
                    parts.add(CircProject.XmlPart.wire(index));
                    parts.add(CircProject.XmlPart.wire(index + 1));
                    continue;
                }
                if (part.index > index) {
                    parts.add(CircProject.XmlPart.wire(part.index + 1));
                    continue;
                }
            }
            parts.add(part);
        }
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires, parts));
    }

    /** Adds a bend point on a wire; equivalent to splitting the wire at that interior point. */
    public static CircProject addBendPoint(CircProject project, String circuitName,
            int index, CircProject.Point point) {
        return splitWire(project, circuitName, index, point);
    }

    /**
     * Repeatedly merges untouched collinear segments that touch at a single endpoint.
     * Overlapping segments and wires carrying extra metadata are left for diagnostics.
     */
    public static CircProject simplifyCollinear(CircProject project, String circuitName) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final var wires = new ArrayList<>(circuit.wires());
        List<CircProject.XmlPart> parts = new ArrayList<>(circuit.parts());
        boolean changed = false;
        while (true) {
            boolean merged = false;
            outer:
            for (int i = 0; i < wires.size(); i++) {
                for (int j = i + 1; j < wires.size(); j++) {
                    final CircProject.Wire result =
                            WireEdit.mergeCollinear(wires.get(i), wires.get(j));
                    if (result == null) {
                        continue;
                    }
                    wires.set(i, result);
                    wires.remove(j);
                    parts = removeWirePart(parts, j);
                    changed = true;
                    merged = true;
                    break outer;
                }
            }
            if (!merged) {
                break;
            }
        }
        if (!changed) {
            return project;
        }
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires, parts));
    }

    /** Alias for {@link #simplifyCollinear(CircProject, String)}. */
    public static CircProject mergeCollinearWires(CircProject project, String circuitName) {
        return simplifyCollinear(project, circuitName);
    }

    /**
     * Moves one endpoint of the wire at {@code index} to {@code newPoint}. The resulting segment
     * must remain orthogonal and non-zero length; other wires are untouched.
     */
    public static CircProject moveWireEndpoint(CircProject project, String circuitName,
            int index, boolean moveFrom, CircProject.Point newPoint) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final CircProject.Wire old = requireWire(circuit, index);
        WireEdit.requireValidPoint(newPoint, "point");
        final CircProject.Point oldFrom = old.from();
        final CircProject.Point oldTo = old.to();
        final CircProject.Point current = moveFrom ? oldFrom : oldTo;
        if (WireEdit.pointEquals(current, newPoint)) {
            return project;
        }
        final CircProject.Wire replacement = moveFrom
                ? WireEdit.copyWireWithEndpoints(old, newPoint, oldTo)
                : WireEdit.copyWireWithEndpoints(old, oldFrom, newPoint);
        final var wires = new ArrayList<>(circuit.wires());
        wires.set(index, replacement);
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires,
                        new ArrayList<>(circuit.parts())));
    }

    /** Convenience wrapper for moving the {@code from} endpoint of a wire. */
    public static CircProject moveWireFrom(CircProject project, String circuitName,
            int index, CircProject.Point newPoint) {
        return moveWireEndpoint(project, circuitName, index, true, newPoint);
    }

    /** Convenience wrapper for moving the {@code to} endpoint of a wire. */
    public static CircProject moveWireTo(CircProject project, String circuitName,
            int index, CircProject.Point newPoint) {
        return moveWireEndpoint(project, circuitName, index, false, newPoint);
    }

    /**
     * Moves every wire endpoint at {@code from} to {@code to} as one atomic edit. The operation
     * throws when any affected segment would become non-orthogonal, zero-length or invalid, and
     * leaves the project untouched in that case.
     */
    public static CircProject moveWireVertex(CircProject project, String circuitName,
            CircProject.Point from, CircProject.Point to) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        WireEdit.requireValidPoint(from, "from");
        WireEdit.requireValidPoint(to, "to");
        if (WireEdit.pointEquals(from, to)) {
            return project;
        }
        final var wires = new ArrayList<>(circuit.wires());
        final CircProject.Point[] newFroms = new CircProject.Point[wires.size()];
        final CircProject.Point[] newTos = new CircProject.Point[wires.size()];
        boolean affected = false;
        for (int i = 0; i < wires.size(); i++) {
            final CircProject.Wire wire = wires.get(i);
            if (wire == null) {
                continue;
            }
            final boolean fromMatches = WireEdit.pointEquals(wire.from(), from);
            final boolean toMatches = WireEdit.pointEquals(wire.to(), from);
            if (!fromMatches && !toMatches) {
                continue;
            }
            affected = true;
            final CircProject.Point nextFrom = fromMatches ? to : wire.from();
            final CircProject.Point nextTo = toMatches ? to : wire.to();
            if (!WireEdit.isOrthogonal(nextFrom, nextTo)
                    || WireEdit.isZeroLength(nextFrom, nextTo)) {
                throw new IllegalArgumentException("cannot move wire vertex "
                        + WireEdit.formatPoint(from) + " to " + WireEdit.formatPoint(to)
                        + ": wire " + i + " would not be a valid orthogonal segment");
            }
            newFroms[i] = nextFrom;
            newTos[i] = nextTo;
        }
        if (!affected) {
            return project;
        }
        for (int i = 0; i < wires.size(); i++) {
            if (newFroms[i] != null) {
                wires.set(i, WireEdit.copyWireWithEndpoints(wires.get(i),
                        newFroms[i], newTos[i]));
            }
        }
        return replaceCircuit(project, circuitName,
                rebuildCircuit(circuit, circuit.components(), wires,
                        new ArrayList<>(circuit.parts())));
    }

    /** Reports duplicate, overlapping, degenerate and wire-net conflict diagnostics. */
    public static List<WireEdit.WireIssue> diagnoseWires(CircProject project,
            String circuitName) {
        return WireEdit.diagnoseWires(requireCircuit(project, circuitName));
    }

    // ---------------------------------------------------------------------------------------------

    private static CircProject.Circuit requireCircuit(CircProject project, String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        return circuit;
    }

    private static CircProject.Component requireComponent(CircProject.Circuit circuit, int index) {
        if (index < 0 || index >= circuit.components().size()) {
            throw new IllegalArgumentException("component index out of range: " + index);
        }
        return circuit.components().get(index);
    }

    private static CircProject.Wire requireWire(CircProject.Circuit circuit, int index) {
        if (index < 0 || index >= circuit.wires().size()) {
            throw new IllegalArgumentException("wire index out of range: " + index);
        }
        return circuit.wires().get(index);
    }

    private static CircProject.Circuit rebuildCircuit(CircProject.Circuit circuit,
            List<CircProject.Component> components, List<CircProject.XmlPart> parts) {
        return rebuildCircuit(circuit, components, circuit.wires(), parts);
    }

    private static CircProject.Circuit rebuildCircuit(CircProject.Circuit circuit,
            List<CircProject.Component> components, List<CircProject.Wire> wires,
            List<CircProject.XmlPart> parts) {
        return new CircProject.Circuit(circuit.name(), circuit.attributes(),
                circuit.extraAttributes(), components, wires, parts);
    }

    private static void insertWirePart(List<CircProject.XmlPart> parts, int index) {
        int lastWire = -1;
        int lastComponent = -1;
        for (int i = 0; i < parts.size(); i++) {
            final var part = parts.get(i);
            if (part.kind == CircProject.XmlPart.Kind.WIRE) {
                lastWire = i;
            } else if (part.kind == CircProject.XmlPart.Kind.COMPONENT) {
                lastComponent = i;
            }
        }
        final int insertAt;
        if (lastWire >= 0) {
            insertAt = lastWire + 1;
        } else if (lastComponent >= 0) {
            insertAt = lastComponent + 1;
        } else {
            insertAt = parts.size();
        }
        parts.add(insertAt, CircProject.XmlPart.wire(index));
    }

    private static List<CircProject.XmlPart> removeWirePart(
            List<CircProject.XmlPart> parts, int index) {
        final var result = new ArrayList<CircProject.XmlPart>();
        for (final var part : parts) {
            if (part.kind == CircProject.XmlPart.Kind.WIRE) {
                if (part.index == index) {
                    continue;
                }
                if (part.index > index) {
                    result.add(CircProject.XmlPart.wire(part.index - 1));
                    continue;
                }
            }
            result.add(part);
        }
        return result;
    }

    private static void insertComponentPart(List<CircProject.XmlPart> parts, int index) {
        int lastComponent = -1;
        int firstWire = -1;
        for (int i = 0; i < parts.size(); i++) {
            final var part = parts.get(i);
            if (part.kind == CircProject.XmlPart.Kind.COMPONENT) {
                lastComponent = i;
            } else if (part.kind == CircProject.XmlPart.Kind.WIRE && firstWire < 0) {
                firstWire = i;
            }
        }
        final int insertAt;
        if (lastComponent >= 0) {
            insertAt = lastComponent + 1;
        } else if (firstWire >= 0) {
            insertAt = firstWire;
        } else {
            insertAt = parts.size();
        }
        parts.add(insertAt, CircProject.XmlPart.component(index));
    }

    private static CircProject replaceCircuit(CircProject project, String circuitName,
            CircProject.Circuit replacement) {
        final var circuits = new ArrayList<CircProject.Circuit>(project.circuits().size());
        for (final var existing : project.circuits()) {
            circuits.add(existing.name().equals(circuitName) ? replacement : existing);
        }
        return new CircProject(project.attributes(), project.mainCircuitName(),
                project.libraries(), circuits, project.parts(), project.mainExtraAttributes(),
                project.mainExtraChildren(), project.prologueNodes(), project.epilogueNodes());
    }

    /** Returns the library token to write on {@code lib="..."}, creating one when needed. */
    private static String ensureLibrary(CircProject project, String canonical) {
        if (project.libraries().isEmpty()) {
            return null;
        }
        final String existing = findLibraryToken(project, canonical);
        return existing == null ? nextLibraryName(project) : existing;
    }

    private static CircProject withLibraryIfMissing(CircProject project, String canonical,
            String token) {
        final String existing = findLibraryToken(project, canonical);
        if (existing != null) {
            return project;
        }
        final var libraries = new ArrayList<>(project.libraries());
        libraries.add(new CircProject.Library("#" + canonical, token));
        final var parts = new ArrayList<>(project.parts());
        int insertAt = -1;
        for (int i = 0; i < parts.size(); i++) {
            final var kind = parts.get(i).kind;
            if (kind == CircProject.XmlPart.Kind.LIBRARY) {
                insertAt = i + 1;
            } else if (kind == CircProject.XmlPart.Kind.MAIN
                    || kind == CircProject.XmlPart.Kind.CIRCUIT) {
                if (insertAt < 0) {
                    insertAt = i;
                }
                break;
            }
        }
        if (insertAt < 0) {
            insertAt = parts.size();
        }
        parts.add(insertAt, CircProject.XmlPart.library(libraries.size() - 1));
        return new CircProject(project.attributes(), project.mainCircuitName(),
                libraries, project.circuits(), parts, project.mainExtraAttributes(),
                project.mainExtraChildren(), project.prologueNodes(), project.epilogueNodes());
    }

    private static String findLibraryToken(CircProject project, String canonical) {
        for (final var library : project.libraries()) {
            final String desc = canonicalLibrary(library.desc());
            if (canonical.equals(desc) || canonical.equals(canonicalLibrary(library.name()))) {
                return library.name();
            }
        }
        return null;
    }

    private static String nextLibraryName(CircProject project) {
        int max = -1;
        final var used = new java.util.HashSet<String>();
        for (final var library : project.libraries()) {
            used.add(library.name());
            try {
                max = Math.max(max, Integer.parseInt(library.name().trim()));
            } catch (NumberFormatException ignored) {
                // Non-numeric upstream library ids are allowed; keep them untouched.
            }
        }
        int candidate = max + 1;
        while (used.contains(String.valueOf(candidate))) {
            candidate++;
        }
        return String.valueOf(candidate);
    }

    /** Maps upstream library descriptions and short names to the canonical library name. */
    public static String canonicalLibrary(String raw) {
        if (raw == null) {
            return null;
        }
        String name = raw.trim();
        if (name.startsWith("#")) {
            name = name.substring(1);
        }
        name = name.toLowerCase(Locale.ROOT);
        return switch (name) {
            case "wiring" -> "Wiring";
            case "gates" -> "Gates";
            case "plexers" -> "Plexers";
            case "arithmetic" -> "Arithmetic";
            case "fparithmetic", "floatingpoint" -> "FPArithmetic";
            case "memory" -> "Memory";
            case "i/o" -> "I/O";
            case "input/output-extra" -> "Input/Output-Extra";
            case "ttl" -> "TTL";
            case "bfh-praktika", "bfhpraktika", "bfh" -> "BFH-Praktika";
            case "soc", "systemonachip", "system-on-a-chip" -> "Soc";
            case "hdl-ip", "hdlip", "hdl" -> "HDL-IP";
            case "tcl" -> "TCL";
            case "base" -> "Base";
            default -> null;
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Input pin state preservation across edits.

    /** Saved value of one input pin, keyed by its circuit index and component identity. */
    public record PinSnapshot(int componentIndex, String lib, String name, String label,
            int width, Value value) {
    }

    /** Outcome of restoring input pin values into a freshly expanded mapping. */
    public record PinRestoreResult(int restored, int failed) {
        public boolean hasFailures() {
            return failed > 0;
        }
    }

    /** Captures every input pin value from the current mapping. */
    public static List<PinSnapshot> captureInputPins(CircProject.Circuit circuit,
            CircSimulationMapper.MappingResult mapping) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        Objects.requireNonNull(mapping, "mapping must not be null");
        final var result = new ArrayList<PinSnapshot>();
        for (int i = 0; i < circuit.components().size(); i++) {
            final String id = "c" + i;
            final var info = mapping.info(id);
            if (info == null || info.kind() != CircSimulationMapper.Kind.INPUT_PIN) {
                continue;
            }
            final Value value = mapping.pinValue(id);
            final var component = circuit.components().get(i);
            result.add(new PinSnapshot(i, component.lib(), component.name(),
                    component.attribute("label"), value.width(), value));
        }
        return result;
    }

    /**
     * Restores captured input pin values into {@code mapping}, matching pins first by original
     * component index/type and then by circuit order for shifted indices.
     */
    public static PinRestoreResult restoreInputPins(CircProject.Circuit circuit,
            CircSimulationMapper.MappingResult mapping, List<PinSnapshot> snapshots) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        Objects.requireNonNull(mapping, "mapping must not be null");
        if (snapshots == null || snapshots.isEmpty()) {
            return new PinRestoreResult(0, 0);
        }
        final var newPins = new ArrayList<NewPin>();
        for (int i = 0; i < circuit.components().size(); i++) {
            final String id = "c" + i;
            final var info = mapping.info(id);
            if (info == null || info.kind() != CircSimulationMapper.Kind.INPUT_PIN) {
                continue;
            }
            final var component = circuit.components().get(i);
            newPins.add(new NewPin(i, newPinId(i), component.lib(), component.name(),
                    component.attribute("label"), mapping.pinValue(newPinId(i)).width()));
        }

        final boolean[] oldUsed = new boolean[snapshots.size()];
        final boolean[] newUsed = new boolean[newPins.size()];
        final var matches = new ArrayList<int[]>();

        // Pass 1: same index and same component type (covers move/property edits/additions).
        for (int ni = 0; ni < newPins.size(); ni++) {
            final NewPin pin = newPins.get(ni);
            for (int oi = 0; oi < snapshots.size(); oi++) {
                if (oldUsed[oi]) {
                    continue;
                }
                final PinSnapshot snapshot = snapshots.get(oi);
                if (snapshot.componentIndex() == pin.index
                        && snapshot.lib().equals(pin.lib)
                        && snapshot.name().equals(pin.name)) {
                    oldUsed[oi] = true;
                    newUsed[ni] = true;
                    matches.add(new int[] {oi, ni});
                    break;
                }
            }
        }

        // Pass 2: shifted indices, matching exact type and label in circuit order.
        for (int ni = 0; ni < newPins.size(); ni++) {
            if (newUsed[ni]) {
                continue;
            }
            final NewPin pin = newPins.get(ni);
            for (int oi = 0; oi < snapshots.size(); oi++) {
                if (oldUsed[oi]) {
                    continue;
                }
                final PinSnapshot snapshot = snapshots.get(oi);
                if (snapshot.lib().equals(pin.lib)
                        && snapshot.name().equals(pin.name)
                        && Objects.equals(snapshot.label(), pin.label)) {
                    oldUsed[oi] = true;
                    newUsed[ni] = true;
                    matches.add(new int[] {oi, ni});
                    break;
                }
            }
        }

        // Pass 3: shifted indices after a label edit, matching type in circuit order.
        for (int ni = 0; ni < newPins.size(); ni++) {
            if (newUsed[ni]) {
                continue;
            }
            final NewPin pin = newPins.get(ni);
            for (int oi = 0; oi < snapshots.size(); oi++) {
                if (oldUsed[oi]) {
                    continue;
                }
                final PinSnapshot snapshot = snapshots.get(oi);
                if (snapshot.lib().equals(pin.lib) && snapshot.name().equals(pin.name)) {
                    oldUsed[oi] = true;
                    newUsed[ni] = true;
                    matches.add(new int[] {oi, ni});
                    break;
                }
            }
        }

        int restored = 0;
        int failed = 0;
        for (final int[] match : matches) {
            final PinSnapshot snapshot = snapshots.get(match[0]);
            final NewPin pin = newPins.get(match[1]);
            if (snapshot.width() != pin.width) {
                failed++;
                continue;
            }
            try {
                mapping.setPin(pin.id, snapshot.value());
                restored++;
            } catch (RuntimeException exception) {
                failed++;
            }
        }
        return new PinRestoreResult(restored, failed);
    }

    private static String newPinId(int index) {
        return "c" + index;
    }

    private record NewPin(int index, String id, String lib, String name, String label, int width) {
    }
}
