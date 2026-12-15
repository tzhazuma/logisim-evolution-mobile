package com.logisim.evolution.mobile.core;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Project-level merge and standalone subcircuit export for {@link CircProject}.
 *
 * <p>Subcircuit dependencies follow {@link SubcircuitExpander}: a component references a project
 * circuit when its {@code lib} attribute does not resolve to a known built-in library. All
 * dependencies of a selected circuit are collected recursively before any change is produced.
 * Missing dependencies and circular references are rejected with a clear message, and the input
 * projects are never mutated.
 *
 * <p>Merge keeps the target project's main circuit, project attributes and existing circuits. A
 * source circuit whose name already exists in the target is renamed with a deterministic numeric
 * suffix ({@code Name_2}, {@code Name_3}, ...), and every subcircuit component reference inside
 * the merged source closure is updated to the new name. Callers may request {@link
 * ConflictPolicy#ERROR} to reject name conflicts instead.
 *
 * <p>Standalone export keeps the original circuit names (the source project must not contain
 * duplicate circuit names) and sets {@code <main>} to the exported circuit. External VHDL/HDL-IP
 * dependencies are not resolved as project circuits: only circuits present as {@code <circuit>}
 * elements in the same project are collected, while HDL-IP primitive components are preserved
 * as regular components.
 */
public final class CircProjectMerger {

    private CircProjectMerger() {
    }

    /** Policy for source circuits whose names already exist in the target project. */
    public enum ConflictPolicy {
        /** Rename the incoming circuit and rewrite references inside the merged closure. */
        RENAME,
        /** Reject the merge with an explicit duplicate-name error. */
        ERROR
    }

    /** Raised when a merge or export cannot be produced safely. */
    public static final class MergeException extends IllegalArgumentException {
        public MergeException(String message) {
            super(message);
        }
    }

    /** Result of merging a source project into a target project. */
    public record MergeResult(CircProject project, List<String> mergedCircuits,
            Map<String, String> renamedCircuits, List<String> addedLibraries,
            Map<String, String> renamedLibraries) {
        public MergeResult {
            Objects.requireNonNull(project, "project");
            mergedCircuits = List.copyOf(mergedCircuits);
            renamedCircuits = Collections.unmodifiableMap(
                    new LinkedHashMap<>(renamedCircuits));
            addedLibraries = List.copyOf(addedLibraries);
            renamedLibraries = Collections.unmodifiableMap(
                    new LinkedHashMap<>(renamedLibraries));
        }
    }

    /** Result of exporting one circuit and its dependencies as a standalone project. */
    public record ExportResult(CircProject project, List<String> exportedCircuits,
            List<String> libraries) {
        public ExportResult {
            Objects.requireNonNull(project, "project");
            exportedCircuits = List.copyOf(exportedCircuits);
            libraries = List.copyOf(libraries);
        }
    }

    /** Returns the names of every circuit in {@code project}, in file order. */
    public static List<String> circuitNames(CircProject project) {
        Objects.requireNonNull(project, "project must not be null");
        final var names = new ArrayList<String>(project.circuits().size());
        for (final var circuit : project.circuits()) {
            names.add(circuit.name());
        }
        return Collections.unmodifiableList(names);
    }

    /** Merges {@code selectedCircuits} and their dependencies using the rename policy. */
    public static MergeResult merge(CircProject target, CircProject source,
            List<String> selectedCircuits) {
        return merge(target, source, selectedCircuits, ConflictPolicy.RENAME);
    }

    /**
     * Merges the selected source circuits and all recursive dependencies into {@code target}.
     *
     * @throws MergeException when a circuit is missing, circular, duplicated inside a project, or
     *     conflicts with an existing target circuit under {@link ConflictPolicy#ERROR}
     */
    public static MergeResult merge(CircProject target, CircProject source,
            List<String> selectedCircuits, ConflictPolicy policy) {
        Objects.requireNonNull(target, "target project must not be null");
        Objects.requireNonNull(source, "source project must not be null");
        Objects.requireNonNull(policy, "conflict policy must not be null");
        if (selectedCircuits == null || selectedCircuits.isEmpty()) {
            throw new MergeException("No circuits selected for merge");
        }
        requireUniqueCircuitNames(target, "target");
        requireUniqueCircuitNames(source, "source");
        requireUniqueLibraryNames(target, "target");
        requireUniqueLibraryNames(source, "source");

        final var closure = collectClosure(source, selectedCircuits, true);
        final var targetNames = new LinkedHashSet<String>();
        for (final var circuit : target.circuits()) {
            targetNames.add(circuit.name());
        }
        final var usedCircuitNames = new LinkedHashSet<>(targetNames);
        usedCircuitNames.addAll(closure);

        final var renames = new LinkedHashMap<String, String>();
        for (final var name : closure) {
            if (!targetNames.contains(name)) {
                continue;
            }
            if (policy == ConflictPolicy.ERROR) {
                throw new MergeException("Duplicate circuit name '" + name
                        + "' already exists in the target project");
            }
            int suffix = 2;
            String candidate = name + "_" + suffix;
            while (usedCircuitNames.contains(candidate)) {
                suffix++;
                candidate = name + "_" + suffix;
            }
            usedCircuitNames.add(candidate);
            renames.put(name, candidate);
        }

        final var libraryMerge = mergeLibraries(target, source);
        final var sourceTable = libraryTable(source);
        final var mergedCircuits = new ArrayList<CircProject.Circuit>();
        final var mergedNames = new ArrayList<String>();
        for (final var circuit : source.circuits()) {
            if (!closure.contains(circuit.name())) {
                continue;
            }
            final var rewritten = rewriteCircuit(circuit, renames, libraryMerge.tokenMap,
                    sourceTable);
            mergedCircuits.add(rewritten);
            mergedNames.add(rewritten.name());
        }

        final var circuits = new ArrayList<CircProject.Circuit>(
                target.circuits().size() + mergedCircuits.size());
        circuits.addAll(target.circuits());
        circuits.addAll(mergedCircuits);

        final var libraries = new ArrayList<CircProject.Library>(
                target.libraries().size() + libraryMerge.added.size());
        libraries.addAll(target.libraries());
        libraries.addAll(libraryMerge.added);

        final var parts = buildMergedParts(target, libraries.size(), circuits.size());
        final var merged = new CircProject(target.attributes(), target.mainCircuitName(),
                libraries, circuits, parts, target.mainExtraAttributes(),
                target.mainExtraChildren(), target.prologueNodes(), target.epilogueNodes());
        validateProjectGraph(merged, "merged project");
        return new MergeResult(merged, mergedNames, renames,
                libraryMerge.addedNames, libraryMerge.renamedTokens);
    }

    /**
     * Exports {@code circuitName} and every recursive subcircuit dependency as a standalone
     * project whose main circuit is {@code circuitName}.
     *
     * <p>Circuit names are preserved. A source project with duplicate circuit names, a missing
     * dependency or a circular dependency is rejected before any file is written.
     */
    public static ExportResult exportSubcircuit(CircProject project, String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        if (circuitName == null || circuitName.isEmpty()) {
            throw new MergeException("No circuit selected for export");
        }
        requireUniqueCircuitNames(project, "source");
        requireUniqueLibraryNames(project, "source");
        if (project.circuit(circuitName) == null) {
            throw new MergeException("Circuit not found for export: " + circuitName);
        }
        final var closure = collectClosure(project, List.of(circuitName), false);

        final var circuits = new ArrayList<CircProject.Circuit>();
        final var exportedNames = new ArrayList<String>();
        for (final var circuit : project.circuits()) {
            if (closure.contains(circuit.name())) {
                circuits.add(circuit);
                exportedNames.add(circuit.name());
            }
        }

        final var libraries = new ArrayList<>(project.libraries());
        final var libraryNames = new ArrayList<String>();
        for (final var library : libraries) {
            libraryNames.add(library.name());
        }

        final var parts = new ArrayList<CircProject.XmlPart>();
        for (int i = 0; i < libraries.size(); i++) {
            parts.add(CircProject.XmlPart.library(i));
        }
        parts.add(CircProject.XmlPart.main());
        for (int i = 0; i < circuits.size(); i++) {
            parts.add(CircProject.XmlPart.circuit(i));
        }
        for (final var node : project.extraChildren()) {
            parts.add(CircProject.XmlPart.xml(node));
        }

        final var standalone = new CircProject(project.attributes(), circuitName,
                libraries, circuits, parts, project.mainExtraAttributes(),
                project.mainExtraChildren(), project.prologueNodes(), project.epilogueNodes());
        validateProjectGraph(standalone, "exported subcircuit");
        return new ExportResult(standalone, exportedNames, libraryNames);
    }

    // ---------------------------------------------------------------------------------------------
    // Dependency analysis and validation

    private static LinkedHashSet<String> collectClosure(CircProject project,
            List<String> selectedCircuits, boolean mergeMode) {
        final var table = libraryTable(project);
        final var closure = new LinkedHashSet<String>();
        final var state = new HashMap<String, Integer>();
        final var stack = new ArrayList<String>();
        for (final var selected : selectedCircuits) {
            if (selected == null || selected.isEmpty() || project.circuit(selected) == null) {
                throw new MergeException("Circuit not found in "
                        + (mergeMode ? "source" : "export") + " project: " + selected);
            }
            visitDependencies(project, table, selected, state, stack, closure, mergeMode);
        }
        return closure;
    }

    private static void visitDependencies(CircProject project, Map<String, String> table,
            String name, Map<String, Integer> state, List<String> stack,
            Set<String> closure, boolean mergeMode) {
        final Integer current = state.get(name);
        if (current != null) {
            if (current == 1) {
                final var chain = new ArrayList<String>();
                final int start = stack.indexOf(name);
                if (start >= 0) {
                    chain.addAll(stack.subList(start, stack.size()));
                } else {
                    chain.add(name);
                }
                chain.add(name);
                throw new MergeException("Circular subcircuit reference: "
                        + String.join(" -> ", chain));
            }
            return;
        }
        final var circuit = project.circuit(name);
        if (circuit == null) {
            throw new MergeException("Missing circuit '" + name + "'");
        }
        state.put(name, 1);
        stack.add(name);
        for (final var component : circuit.components()) {
            if (isBuiltin(component, table)) {
                continue;
            }
            final String dependency = component.name();
            if (project.circuit(dependency) == null) {
                throw new MergeException("Missing subcircuit dependency '" + dependency
                        + "' referenced by component at " + component.location()
                        + " in circuit '" + circuit.name() + "'");
            }
            visitDependencies(project, table, dependency, state, stack, closure, mergeMode);
        }
        stack.remove(stack.size() - 1);
        state.put(name, 2);
        closure.add(name);
    }

    private static void validateProjectGraph(CircProject project, String context) {
        requireUniqueCircuitNames(project, context);
        final var table = libraryTable(project);
        final var state = new HashMap<String, Integer>();
        final var stack = new ArrayList<String>();
        for (final var circuit : project.circuits()) {
            validateCircuitDependencies(project, table, circuit, state, stack);
        }
    }

    private static void validateCircuitDependencies(CircProject project,
            Map<String, String> table, CircProject.Circuit circuit,
            Map<String, Integer> state, List<String> stack) {
        final Integer current = state.get(circuit.name());
        if (current != null) {
            if (current == 1) {
                final var chain = new ArrayList<String>();
                final int start = stack.indexOf(circuit.name());
                chain.addAll(stack.subList(Math.max(start, 0), stack.size()));
                chain.add(circuit.name());
                throw new MergeException("Circular subcircuit reference: "
                        + String.join(" -> ", chain));
            }
            return;
        }
        state.put(circuit.name(), 1);
        stack.add(circuit.name());
        for (final var component : circuit.components()) {
            if (isBuiltin(component, table)) {
                continue;
            }
            final var definition = project.circuit(component.name());
            if (definition == null) {
                throw new MergeException("Missing subcircuit dependency '" + component.name()
                        + "' referenced by component at " + component.location()
                        + " in circuit '" + circuit.name() + "'");
            }
            validateCircuitDependencies(project, table, definition, state, stack);
        }
        stack.remove(stack.size() - 1);
        state.put(circuit.name(), 2);
    }

    private static void requireUniqueCircuitNames(CircProject project, String label) {
        final var seen = new HashSet<String>();
        for (final var circuit : project.circuits()) {
            if (!seen.add(circuit.name())) {
                throw new MergeException("Duplicate circuit name '" + circuit.name()
                        + "' in " + label + " project");
            }
        }
    }

    private static void requireUniqueLibraryNames(CircProject project, String label) {
        final var seen = new HashSet<String>();
        for (final var library : project.libraries()) {
            if (!seen.add(library.name())) {
                throw new MergeException("Duplicate library name '" + library.name()
                        + "' in " + label + " project");
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Library merge and circuit rewriting

    private record LibraryMerge(List<CircProject.Library> added, List<String> addedNames,
            Map<String, String> tokenMap, Map<String, String> renamedTokens) {
    }

    private static LibraryMerge mergeLibraries(CircProject target, CircProject source) {
        final var effective = new ArrayList<>(target.libraries());
        final var used = new HashSet<String>();
        for (final var library : effective) {
            used.add(library.name());
        }
        final var added = new ArrayList<CircProject.Library>();
        final var addedNames = new ArrayList<String>();
        final var tokenMap = new LinkedHashMap<String, String>();
        final var renamedTokens = new LinkedHashMap<String, String>();

        for (final var sourceLibrary : source.libraries()) {
            final String mapped = findEquivalentLibrary(effective, sourceLibrary);
            if (mapped != null) {
                tokenMap.put(sourceLibrary.name(), mapped);
                continue;
            }
            String token = sourceLibrary.name();
            if (used.contains(token)) {
                token = nextLibraryName(used);
                renamedTokens.put(sourceLibrary.name(), token);
            }
            final var addedLibrary = new CircProject.Library(sourceLibrary.desc(), token,
                    sourceLibrary.extraAttributes(), sourceLibrary.extraChildren());
            effective.add(addedLibrary);
            added.add(addedLibrary);
            addedNames.add(token);
            used.add(token);
            tokenMap.put(sourceLibrary.name(), token);
        }
        return new LibraryMerge(added, addedNames, tokenMap, renamedTokens);
    }

    private static String findEquivalentLibrary(List<CircProject.Library> libraries,
            CircProject.Library source) {
        for (final var library : libraries) {
            if (library.desc().equals(source.desc()) && library.name().equals(source.name())) {
                return library.name();
            }
        }
        final String sourceCanonical = libraryCanonical(source);
        if (sourceCanonical == null) {
            return null;
        }
        for (final var library : libraries) {
            if (sourceCanonical.equals(libraryCanonical(library))) {
                return library.name();
            }
        }
        return null;
    }

    private static String libraryCanonical(CircProject.Library library) {
        final String fromDesc = CircProjectEditor.canonicalLibrary(library.desc());
        return fromDesc != null ? fromDesc : CircProjectEditor.canonicalLibrary(library.name());
    }

    private static String nextLibraryName(Set<String> used) {
        int max = -1;
        for (final var name : used) {
            try {
                max = Math.max(max, Integer.parseInt(name.trim()));
            } catch (NumberFormatException ignored) {
                // Custom non-numeric library ids are allowed; keep them untouched.
            }
        }
        int candidate = max + 1;
        while (used.contains(String.valueOf(candidate))) {
            candidate++;
        }
        return String.valueOf(candidate);
    }

    private static Map<String, String> libraryTable(CircProject project) {
        final var table = new LinkedHashMap<String, String>();
        for (final var library : project.libraries()) {
            final String canonical = libraryCanonical(library);
            if (canonical != null) {
                table.put(library.name(), canonical);
            }
        }
        return table;
    }

    private static boolean isBuiltin(CircProject.Component component,
            Map<String, String> table) {
        final String raw = component.lib();
        if (raw.isEmpty()) {
            return false;
        }
        if (table.containsKey(raw)) {
            return true;
        }
        return CircProjectEditor.canonicalLibrary(raw) != null;
    }

    private static CircProject.Circuit rewriteCircuit(CircProject.Circuit circuit,
            Map<String, String> renames, Map<String, String> libraryTokens,
            Map<String, String> sourceTable) {
        final String newName = renames.getOrDefault(circuit.name(), circuit.name());
        final var attributes = new LinkedHashMap<>(circuit.attributes());
        if (renames.containsKey(circuit.name())) {
            final String metadataName = attributes.get("circuit");
            if (circuit.name().equals(metadataName)) {
                attributes.put("circuit", newName);
            }
        }

        final var components = new ArrayList<CircProject.Component>(
                circuit.components().size());
        for (final var component : circuit.components()) {
            final String oldLib = component.lib();
            final String newLib = libraryTokens.getOrDefault(oldLib, oldLib);
            String newComponentName = component.name();
            if (!isBuiltin(component, sourceTable)) {
                newComponentName = renames.getOrDefault(newComponentName, newComponentName);
            }
            if (oldLib.equals(newLib) && component.name().equals(newComponentName)) {
                components.add(component);
            } else {
                components.add(new CircProject.Component(newLib, newComponentName,
                        component.location(), component.attributes(),
                        component.extraAttributes(), component.parts()));
            }
        }
        if (newName.equals(circuit.name()) && attributes.equals(circuit.attributes())
                && components.equals(circuit.components())) {
            return circuit;
        }
        return new CircProject.Circuit(newName, attributes, circuit.extraAttributes(),
                components, circuit.wires(), circuit.parts());
    }

    private static List<CircProject.XmlPart> buildMergedParts(CircProject target,
            int libraryCount, int circuitCount) {
        final var result = new ArrayList<CircProject.XmlPart>();
        final int targetLibraryCount = target.libraries().size();
        final int targetCircuitCount = target.circuits().size();
        boolean insertedLibraries = false;
        int lastLibraryPart = -1;
        for (int i = 0; i < target.parts().size(); i++) {
            if (target.parts().get(i).kind == CircProject.XmlPart.Kind.LIBRARY) {
                lastLibraryPart = i;
            }
        }
        for (int i = 0; i < target.parts().size(); i++) {
            final var part = target.parts().get(i);
            result.add(part);
            if (lastLibraryPart >= 0 && i == lastLibraryPart) {
                appendLibraryParts(result, targetLibraryCount, libraryCount);
                insertedLibraries = true;
            } else if (lastLibraryPart < 0 && !insertedLibraries
                    && (part.kind == CircProject.XmlPart.Kind.MAIN
                            || part.kind == CircProject.XmlPart.Kind.CIRCUIT)) {
                final int insertAt = result.size() - 1;
                final var newLibParts = new ArrayList<CircProject.XmlPart>();
                appendLibraryParts(newLibParts, targetLibraryCount, libraryCount);
                result.addAll(insertAt, newLibParts);
                insertedLibraries = true;
            }
        }
        if (!insertedLibraries) {
            appendLibraryParts(result, targetLibraryCount, libraryCount);
        }
        for (int i = targetCircuitCount; i < circuitCount; i++) {
            result.add(CircProject.XmlPart.circuit(i));
        }
        return result;
    }

    private static void appendLibraryParts(List<CircProject.XmlPart> parts,
            int fromIndex, int toIndex) {
        for (int i = fromIndex; i < toIndex; i++) {
            parts.add(CircProject.XmlPart.library(i));
        }
    }
}
