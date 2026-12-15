package com.logisim.evolution.mobile.core;

import com.logisim.evolution.mobile.Circuit;
import com.logisim.evolution.mobile.CircuitComponent;
import com.logisim.evolution.mobile.ComponentType;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/** Converts the original single-bit mobile JSON model into a native .circ project. */
public final class LegacyCircMigrator {

    private LegacyCircMigrator() {
    }

    public static CircProject toProject(Circuit legacy) {
        Objects.requireNonNull(legacy, "legacy");
        final var components = new ArrayList<CircProject.Component>();
        final var wires = new ArrayList<CircProject.Wire>();
        final var mapped = new HashMap<CircuitComponent, CircProject.Component>();
        final var outputs = new HashMap<CircuitComponent, CircProject.Point>();
        final var lanes = new HashMap<CircuitComponent, Integer>();

        for (var component : legacy.components) {
            final var converted = convertComponent(component);
            components.add(converted);
            mapped.put(component, converted);
            outputs.put(component, converted.location());
        }

        int minimumOutputX = Integer.MAX_VALUE;
        int maximumOutputX = Integer.MIN_VALUE;
        for (var component : legacy.components) {
            minimumOutputX = Math.min(minimumOutputX, outputs.get(component).x());
            maximumOutputX = Math.max(maximumOutputX, outputs.get(component).x());
        }
        int inputLaneCount = 0;
        int driverLaneCount = 0;
        for (var component : legacy.components) {
            if (component.type == ComponentType.INPUT) {
                inputLaneCount++;
                lanes.put(component, minimumOutputX - 20 * inputLaneCount);
            } else {
                driverLaneCount++;
                lanes.put(component, maximumOutputX + 20 * driverLaneCount);
            }
        }

        for (var connection : legacy.connections) {
            final var source = legacy.findComponent(connection.from);
            final var target = legacy.findComponent(connection.to);
            if (source == null || target == null) {
                throw new IllegalArgumentException("Connection references a missing component: "
                        + connection.from + " -> " + connection.to);
            }
            final var from = outputs.get(source);
            final var to = inputPoint(mapped.get(target), connection.input);
            addOrthogonalWire(wires, from, to, lanes.get(source));
        }

        final var circuit = new CircProject.Circuit("main", Map.of("circuit", legacy.name),
                components, wires);
        final var attributes = new LinkedHashMap<String, String>();
        attributes.put("source", "4.1.0");
        attributes.put("version", "1.0");
        final var libraries = List.of(
                new CircProject.Library("#Wiring", "0"),
                new CircProject.Library("#Gates", "1"));
        return new CircProject(attributes, "main", libraries, List.of(circuit));
    }

    private static CircProject.Component convertComponent(CircuitComponent component) {
        final var attributes = new LinkedHashMap<String, String>();
        if (component.label != null && !component.label.isEmpty()) {
            attributes.put("label", component.label);
        }
        final int x;
        final int y;
        final String library;
        final String name;
        if (component.type == ComponentType.INPUT || component.type == ComponentType.OUTPUT) {
            x = component.type == ComponentType.INPUT
                    ? round(component.x + component.width()) : round(component.x);
            y = round(component.centerY());
            library = "0";
            name = "Pin";
            attributes.put("facing", component.type == ComponentType.INPUT ? "east" : "west");
            attributes.put("width", "1");
            if (component.type == ComponentType.OUTPUT) {
                attributes.put("type", "output");
            } else if (component.value) {
                attributes.put("initial", "0x1");
            }
        } else {
            x = round(component.x + component.width());
            y = round(component.centerY());
            library = "1";
            name = switch (component.type) {
                case AND -> "AND Gate";
                case OR -> "OR Gate";
                case XOR -> "XOR Gate";
                case NOT -> "NOT Gate";
                case NAND -> "NAND Gate";
                case NOR -> "NOR Gate";
                default -> throw new IllegalArgumentException("Unsupported component " + component.type);
            };
            attributes.put("facing", "east");
            attributes.put("width", "1");
            attributes.put("size", component.type == ComponentType.NOT ? "30" : "50");
            if (component.type != ComponentType.NOT) {
                attributes.put("inputs", "2");
            }
        }
        return new CircProject.Component(library, name, new CircProject.Point(x, y), attributes);
    }

    private static CircProject.Point inputPoint(CircProject.Component component, int input) {
        if ("Pin".equals(component.name())) {
            if (input != 0) {
                throw new IllegalArgumentException("Pin only has input 0: " + input);
            }
            return component.location();
        }
        if (input < 0 || input > 1) {
            throw new IllegalArgumentException("Legacy gate only has inputs 0 and 1: " + input);
        }
        final int dx = "NOT Gate".equals(component.name()) ? -30
                : "XOR Gate".equals(component.name()) ? -60 : -50;
        final int dy = "NOT Gate".equals(component.name()) ? 0 : input == 0 ? -20 : 20;
        return new CircProject.Point(component.x() + dx, component.y() + dy);
    }

    private static void addOrthogonalWire(List<CircProject.Wire> wires,
            CircProject.Point from, CircProject.Point to, int laneX) {
        final var middleFrom = new CircProject.Point(laneX, from.y());
        final var middleTo = new CircProject.Point(laneX, to.y());
        addSegment(wires, from, middleFrom);
        addSegment(wires, middleFrom, middleTo);
        addSegment(wires, middleTo, to);
    }

    private static void addSegment(List<CircProject.Wire> wires,
            CircProject.Point from, CircProject.Point to) {
        if (!from.equals(to)) {
            wires.add(new CircProject.Wire(from, to));
        }
    }

    private static int round(double value) {
        return (int) Math.round(value);
    }
}
