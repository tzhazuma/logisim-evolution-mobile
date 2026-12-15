package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Builds the hierarchical circuit/subcircuit dependency tree of a project. */
public final class CircuitTree {

    public record Node(String name, int depth, boolean main, boolean current, boolean cycle) {
    }

    private CircuitTree() {
    }

    /**
     * Flattens the project circuit hierarchy starting at the main circuit. Circuits not
     * reachable from main are appended as extra roots so every circuit remains selectable.
     */
    public static List<Node> flatten(CircProject project, String currentCircuit) {
        final List<Node> out = new ArrayList<>();
        if (project == null || project.circuits().isEmpty()) {
            return out;
        }
        final String mainName = resolveMainName(project);
        final Map<String, List<String>> deps = dependencies(project);
        final Set<String> visited = new HashSet<>();
        final List<String> stack = new ArrayList<>();
        if (mainName != null) {
            emit(mainName, mainName, 0, currentCircuit, out, deps, stack, visited);
        }
        for (final CircProject.Circuit circuit : project.circuits()) {
            if (!visited.contains(circuit.name())) {
                emit(mainName, circuit.name(), 0, currentCircuit, out, deps, stack, visited);
            }
        }
        return out;
    }

    private static void emit(String mainName, String name, int depth, String currentCircuit,
            List<Node> out, Map<String, List<String>> deps, List<String> stack,
            Set<String> visited) {
        final boolean main = name.equals(mainName);
        final boolean current = name.equals(currentCircuit);
        if (stack.contains(name)) {
            out.add(new Node(name, depth, main, current, true));
            return;
        }
        if (!visited.add(name)) {
            return;
        }
        out.add(new Node(name, depth, main, current, false));
        stack.add(name);
        for (final String child : deps.getOrDefault(name, List.of())) {
            emit(mainName, child, depth + 1, currentCircuit, out, deps, stack, visited);
        }
        stack.remove(stack.size() - 1);
    }

    /** Direct subcircuit dependencies of each circuit, in first-appearance order. */
    private static Map<String, List<String>> dependencies(CircProject project) {
        final Map<String, String> libraryTable = libraryTable(project);
        final Map<String, List<String>> result = new LinkedHashMap<>();
        for (final CircProject.Circuit circuit : project.circuits()) {
            final Set<String> children = new LinkedHashSet<>();
            for (final CircProject.Component component : circuit.components()) {
                if (project.circuit(component.name()) == null) {
                    continue;
                }
                if (isBuiltin(component, libraryTable)) {
                    continue;
                }
                children.add(component.name());
            }
            result.put(circuit.name(), new ArrayList<>(children));
        }
        return result;
    }

    private static Map<String, String> libraryTable(CircProject project) {
        final Map<String, String> table = new LinkedHashMap<>();
        for (final CircProject.Library library : project.libraries()) {
            final String canonical = CircProjectEditor.canonicalLibrary(library.desc());
            if (canonical != null) {
                table.put(library.name(), canonical);
            } else {
                final String fromName = CircProjectEditor.canonicalLibrary(library.name());
                if (fromName != null) {
                    table.put(library.name(), fromName);
                }
            }
        }
        return table;
    }

    private static boolean isBuiltin(CircProject.Component component,
            Map<String, String> libraryTable) {
        return libraryTable.containsKey(component.lib());
    }

    private static String resolveMainName(CircProject project) {
        final String main = project.mainCircuitName();
        if (main != null && project.circuit(main) != null) {
            return main;
        }
        return project.circuits().isEmpty() ? null : project.circuits().get(0).name();
    }
}
