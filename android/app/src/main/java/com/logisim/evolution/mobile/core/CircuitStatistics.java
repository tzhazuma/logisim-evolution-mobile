package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/** Read-only structural statistics for a circuit and its project. */
public final class CircuitStatistics {

    private CircuitStatistics() {
    }

    public record Stats(
            String circuitName,
            int componentCount,
            int wireCount,
            int pinCount,
            int inputPinCount,
            int outputPinCount,
            int memoryCount,
            int clockCount,
            int subcircuitCount,
            int approximateNets,
            List<String> libraryRows,
            List<String> typeRows,
            int projectCircuitCount,
            int projectComponentCount,
            int projectWireCount) {
    }

    public static Stats compute(CircProject project, String circuitName) {
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        final Map<String, String> libraryDisplay = new HashMap<>();
        for (final CircProject.Library library : project.libraries()) {
            final String desc = stripHash(library.desc());
            final String shown = desc.isEmpty() ? library.name() : desc;
            libraryDisplay.put(library.name(), shown);
            if (!desc.isEmpty()) {
                libraryDisplay.putIfAbsent(desc.toLowerCase(Locale.ROOT), desc);
            }
        }
        int pins = 0;
        int inputPins = 0;
        int outputPins = 0;
        int memory = 0;
        int clocks = 0;
        int subcircuits = 0;
        final Map<String, Integer> byLibrary = new TreeMap<>();
        final Map<String, Integer> byType = new TreeMap<>();
        for (final CircProject.Component component : circuit.components()) {
            final String name = component.name();
            final String lower = name.toLowerCase(Locale.ROOT);
            if ("Pin".equals(name)) {
                pins++;
                final String output = component.attribute("output");
                final String type = component.attribute("type");
                if ("true".equalsIgnoreCase(output) || "output".equalsIgnoreCase(type)) {
                    outputPins++;
                } else {
                    inputPins++;
                }
            }
            if (isMemoryComponent(lower)) {
                memory++;
            }
            if (lower.contains("clock")) {
                clocks++;
            }
            if (project.circuit(name) != null) {
                subcircuits++;
            }
            final String library = libraryLabel(component.lib(), libraryDisplay);
            byLibrary.merge(library, 1, Integer::sum);
            byType.merge(name, 1, Integer::sum);
        }
        final List<String> libraryRows = new ArrayList<>();
        for (final Map.Entry<String, Integer> entry : byLibrary.entrySet()) {
            libraryRows.add(entry.getKey() + ": " + entry.getValue());
        }
        final List<Map.Entry<String, Integer>> typeEntries = new ArrayList<>(byType.entrySet());
        typeEntries.sort((a, b) -> {
            final int count = Integer.compare(b.getValue(), a.getValue());
            return count != 0 ? count : a.getKey().compareTo(b.getKey());
        });
        final List<String> typeRows = new ArrayList<>();
        final int typeLimit = 8;
        for (int i = 0; i < typeEntries.size() && i < typeLimit; i++) {
            typeRows.add(typeEntries.get(i).getKey() + ": " + typeEntries.get(i).getValue());
        }
        if (typeEntries.size() > typeLimit) {
            int rest = 0;
            for (int i = typeLimit; i < typeEntries.size(); i++) {
                rest += typeEntries.get(i).getValue();
            }
            typeRows.add("... (+" + (typeEntries.size() - typeLimit) + " types, " + rest + ")");
        }
        int projectComponents = 0;
        int projectWires = 0;
        for (final CircProject.Circuit item : project.circuits()) {
            projectComponents += item.components().size();
            projectWires += item.wires().size();
        }
        return new Stats(circuit.name(), circuit.components().size(), circuit.wires().size(),
                pins, inputPins, outputPins, memory, clocks, subcircuits,
                approximateNets(circuit), libraryRows, typeRows,
                project.circuits().size(), projectComponents, projectWires);
    }

    private static boolean isMemoryComponent(String lowerName) {
        return lowerName.contains("ram") || lowerName.contains("rom")
                || lowerName.contains("register") || lowerName.contains("memory")
                || lowerName.contains("counter") || lowerName.contains("latch")
                || lowerName.contains("flip-flop") || lowerName.contains("flipflop")
                || lowerName.contains("flip flop") || lowerName.contains("shift")
                || lowerName.contains("eeprom");
    }

    private static String libraryLabel(String rawLib, Map<String, String> display) {
        if (rawLib == null || rawLib.isEmpty()) {
            return "(none)";
        }
        final String mapped = display.get(rawLib);
        if (mapped != null) {
            return mapped;
        }
        final String stripped = stripHash(rawLib);
        final String lowered = stripped.toLowerCase(Locale.ROOT);
        final String byDesc = display.get(lowered);
        return byDesc != null ? byDesc : stripped;
    }

    private static String stripHash(String raw) {
        if (raw == null) {
            return "";
        }
        String text = raw.trim();
        while (text.startsWith("#")) {
            text = text.substring(1);
        }
        return text;
    }

    /** Number of connected wire endpoint groups (ignores component pin geometry). */
    public static int approximateNets(CircProject.Circuit circuit) {
        if (circuit.wires().isEmpty()) {
            return 0;
        }
        final Map<String, Integer> pointIds = new HashMap<>();
        final List<Integer> parent = new ArrayList<>();
        for (final CircProject.Wire wire : circuit.wires()) {
            final int fromId = pointId(pointIds, parent, wire.from());
            final int toId = pointId(pointIds, parent, wire.to());
            final int a = find(parent, fromId);
            final int b = find(parent, toId);
            if (a != b) {
                parent.set(a, b);
            }
        }
        int groups = 0;
        for (int i = 0; i < parent.size(); i++) {
            if (parent.get(i) == i) {
                groups++;
            }
        }
        return groups;
    }

    private static int pointId(Map<String, Integer> pointIds, List<Integer> parent,
            CircProject.Point point) {
        final String key = point.x() + "," + point.y();
        final Integer existing = pointIds.get(key);
        if (existing != null) {
            return existing;
        }
        final int id = parent.size();
        parent.add(id);
        pointIds.put(key, id);
        return id;
    }

    private static int find(List<Integer> parent, int index) {
        int current = index;
        while (parent.get(current) != current) {
            parent.set(current, parent.get(parent.get(current)));
            current = parent.get(current);
        }
        return current;
    }
}
