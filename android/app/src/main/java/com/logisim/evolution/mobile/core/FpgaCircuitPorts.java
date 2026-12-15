package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Extracts top-level circuit port descriptions from a mapped or parsed circuit.
 *
 * <p>Two entry points are supported:
 * <ul>
 *   <li>{@link #fromProject(CircProject)} and {@link #fromCircuit(CircProject.Circuit,
 *       List)} read {@code Wiring/Pin} components from a {@code .circ} project (the main
 *       circuit unless a circuit name is supplied);
 *   <li>{@link #fromMapping(CircSimulationMapper.MappingResult)} reads the same pins from a
 *       {@link CircSimulationMapper} mapping result.
 * </ul>
 *
 * <p>Pin width comes from the {@code width} attribute (default 1). A pin with
 * {@code output=true} is an {@link FpgaDirection#OUTPUT} port, a pin with
 * {@code tristate=true} is {@link FpgaDirection#BIDIRECTIONAL}, otherwise it is
 * an {@link FpgaDirection#INPUT} port. Unlabeled pins are rejected with an
 * {@link IllegalArgumentException} because pin constraints need a port name.
 */
public final class FpgaCircuitPorts {

    private FpgaCircuitPorts() {
    }

    /** Reads top-level ports from the project's main circuit. */
    public static List<FpgaPort> fromProject(CircProject project) {
        if (project == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        final String main = project.mainCircuitName();
        final CircProject.Circuit circuit = main != null && !main.isEmpty()
                ? project.circuit(main)
                : (project.circuits().isEmpty() ? null : project.circuits().get(0));
        if (circuit == null) {
            throw new IllegalArgumentException("project has no main circuit");
        }
        return fromCircuit(circuit, project.libraries());
    }

    /** Reads top-level ports from a named circuit, or the main circuit when {@code null}. */
    public static List<FpgaPort> fromProject(CircProject project, String circuitName) {
        if (project == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        final CircProject.Circuit circuit = circuitName == null
                ? project.circuit(project.mainCircuitName()) : project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("unknown circuit: " + circuitName);
        }
        return fromCircuit(circuit, project.libraries());
    }

    /** Reads top-level ports from a circuit using the project's library declarations. */
    public static List<FpgaPort> fromCircuit(CircProject.Circuit circuit,
            List<CircProject.Library> libraries) {
        if (circuit == null) {
            throw new IllegalArgumentException("circuit must not be null");
        }
        final var result = new ArrayList<FpgaPort>();
        for (final var component : circuit.components()) {
            if (!"Pin".equals(component.name())) {
                continue;
            }
            if (!isWiring(component, libraries == null ? List.of() : libraries)) {
                continue;
            }
            final String label = component.attribute("label");
            if (label == null || label.trim().isEmpty()) {
                throw new IllegalArgumentException("Pin component at " + component.location()
                        + " has no label; circuit ports need a name");
            }
            final int width = parseWidth(component.attribute("width"), component.location().toString());
            final FpgaDirection direction;
            if (isTrue(component.attribute("tristate"))) {
                direction = FpgaDirection.BIDIRECTIONAL;
            } else if (isTrue(component.attribute("output"))) {
                direction = FpgaDirection.OUTPUT;
            } else {
                direction = FpgaDirection.INPUT;
            }
            result.add(new FpgaPort(label.trim(), width, direction));
        }
        return result;
    }

    /** Reads top-level input and output pins from an already mapped circuit. */
    public static List<FpgaPort> fromMapping(CircSimulationMapper.MappingResult mapping) {
        if (mapping == null) {
            throw new IllegalArgumentException("mapping must not be null");
        }
        final var result = new ArrayList<FpgaPort>();
        addMappingPins(mapping, mapping.inputPinIds(), FpgaDirection.INPUT, result);
        addMappingPins(mapping, mapping.outputPinIds(), FpgaDirection.OUTPUT, result);
        return result;
    }

    private static void addMappingPins(CircSimulationMapper.MappingResult mapping,
            List<String> ids, FpgaDirection direction, List<FpgaPort> result) {
        for (final var id : ids) {
            final var info = mapping.info(id);
            if (info == null) {
                continue;
            }
            final String label = info.label() == null ? "" : info.label().trim();
            final String name = label.isEmpty() ? id : label;
            final var placements = mapping.ports(id);
            if (placements.isEmpty()) {
                throw new IllegalArgumentException(
                        "mapped pin " + id + " has no port placement to determine width");
            }
            final int width = placements.get(0).width();
            result.add(new FpgaPort(name, width, direction));
        }
    }

    private static boolean isWiring(CircProject.Component component,
            List<CircProject.Library> libraries) {
        final String lib = component.lib();
        if (lib.isEmpty()) {
            return true;
        }
        final String normalized = lib.trim().toLowerCase(Locale.ROOT);
        if (normalized.equals("wiring") || normalized.equals("#wiring")) {
            return true;
        }
        for (final var library : libraries) {
            if (library.name().equals(lib)) {
                final String desc = library.desc() == null
                        ? "" : library.desc().toLowerCase(Locale.ROOT);
                return desc.contains("wiring");
            }
        }
        return false;
    }

    private static int parseWidth(String value, String location) {
        if (value == null || value.isBlank()) {
            return 1;
        }
        try {
            final int width = Integer.parseInt(value.trim());
            if (width < 1) {
                throw new IllegalArgumentException(
                        "Pin at " + location + " has invalid width " + width);
            }
            return width;
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException(
                    "Pin at " + location + " has invalid width '" + value + "'", exception);
        }
    }

    private static boolean isTrue(String value) {
        return value != null && "true".equalsIgnoreCase(value.trim());
    }
}
