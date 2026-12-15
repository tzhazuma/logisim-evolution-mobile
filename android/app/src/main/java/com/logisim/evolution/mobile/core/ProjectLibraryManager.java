package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/** Safe project-level operations for {@code <lib>} declarations and {@code <main>}. */
public final class ProjectLibraryManager {

    public record LibraryInfo(String name, String desc, int references) {
        public boolean unused() {
            return references == 0;
        }
    }

    private static final List<String> CANONICAL_LIBRARIES = List.of(
            "Wiring", "Gates", "Plexers", "Arithmetic", "FPArithmetic", "Memory", "I/O",
            "Input/Output-Extra", "TTL", "BFH-Praktika", "Soc", "HDL-IP", "TCL");

    private ProjectLibraryManager() {
    }

    public static List<String> canonicalLibraries() {
        return CANONICAL_LIBRARIES;
    }

    public static List<LibraryInfo> list(CircProject project) {
        final List<LibraryInfo> result = new ArrayList<>();
        if (project == null) {
            return result;
        }
        for (final CircProject.Library library : project.libraries()) {
            result.add(new LibraryInfo(library.name(), library.desc(),
                    referenceCount(project, library.name())));
        }
        return result;
    }

    public static int referenceCount(CircProject project, String libraryName) {
        if (project == null || libraryName == null) {
            return 0;
        }
        int count = 0;
        for (final CircProject.Circuit circuit : project.circuits()) {
            for (final CircProject.Component component : circuit.components()) {
                if (component.hasLibrary() && component.lib().equals(libraryName)) {
                    count++;
                }
            }
        }
        return count;
    }

    public static String nextLibraryId(CircProject project) {
        int max = -1;
        final Set<String> used = new LinkedHashSet<>();
        if (project != null) {
            for (final CircProject.Library library : project.libraries()) {
                used.add(library.name());
                try {
                    max = Math.max(max, Integer.parseInt(library.name().trim()));
                } catch (NumberFormatException ignored) {
                    // Non-numeric ids are valid upstream; leave them untouched.
                }
            }
        }
        int candidate = max + 1;
        while (used.contains(String.valueOf(candidate))) {
            candidate++;
        }
        return String.valueOf(candidate);
    }

    /** Adds one canonical library with a freshly generated numeric id. */
    public static CircProject addLibrary(CircProject project, String canonical)
            throws IllegalArgumentException {
        if (project == null) {
            throw new IllegalArgumentException("没有可编辑的工程");
        }
        final String normalized = normalizeCanonical(canonical);
        if (normalized == null) {
            throw new IllegalArgumentException("未知库：" + canonical);
        }
        for (final CircProject.Library library : project.libraries()) {
            if (normalized.equals(CircProjectEditor.canonicalLibrary(library.desc()))
                    || normalized.equals(CircProjectEditor.canonicalLibrary(library.name()))) {
                throw new IllegalArgumentException("库已存在：#" + normalized
                        + "（id=" + library.name() + "）");
            }
        }
        final String id = nextLibraryId(project);
        final List<CircProject.Library> libraries = new ArrayList<>(project.libraries());
        libraries.add(new CircProject.Library("#" + normalized, id));
        final List<CircProject.XmlPart> parts = new ArrayList<>(project.parts());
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
        return rebuild(project, project.mainCircuitName(), libraries, parts);
    }

    /** Removes a library only when no component references its id. */
    public static CircProject removeLibrary(CircProject project, String libraryName)
            throws IllegalArgumentException {
        if (project == null) {
            throw new IllegalArgumentException("没有可编辑的工程");
        }
        int index = -1;
        final List<CircProject.Library> libraries = new ArrayList<>(project.libraries());
        for (int i = 0; i < libraries.size(); i++) {
            if (libraries.get(i).name().equals(libraryName)) {
                index = i;
                break;
            }
        }
        if (index < 0) {
            throw new IllegalArgumentException("未找到库：" + libraryName);
        }
        final int refs = referenceCount(project, libraryName);
        if (refs > 0) {
            throw new IllegalArgumentException("库 " + libraryName + " 仍被 " + refs
                    + " 个组件引用，不能删除");
        }
        libraries.remove(index);
        final List<CircProject.XmlPart> parts = new ArrayList<>();
        for (final CircProject.XmlPart part : project.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.LIBRARY) {
                if (part.index == index) {
                    continue;
                }
                if (part.index > index) {
                    parts.add(CircProject.XmlPart.library(part.index - 1));
                    continue;
                }
            }
            parts.add(part);
        }
        return rebuild(project, project.mainCircuitName(), libraries, parts);
    }

    public static CircProject setMainCircuit(CircProject project, String circuitName)
            throws IllegalArgumentException {
        if (project == null) {
            throw new IllegalArgumentException("没有可编辑的工程");
        }
        if (project.circuit(circuitName) == null) {
            throw new IllegalArgumentException("电路不存在：" + circuitName);
        }
        if (circuitName.equals(project.mainCircuitName())) {
            return project;
        }
        final List<CircProject.XmlPart> parts = new ArrayList<>();
        boolean replaced = false;
        int firstCircuit = -1;
        for (int i = 0; i < project.parts().size(); i++) {
            final CircProject.XmlPart part = project.parts().get(i);
            if (part.kind == CircProject.XmlPart.Kind.MAIN) {
                parts.add(CircProject.XmlPart.main());
                replaced = true;
            } else {
                if (part.kind == CircProject.XmlPart.Kind.CIRCUIT && firstCircuit < 0) {
                    firstCircuit = parts.size();
                }
                parts.add(part);
            }
        }
        if (!replaced) {
            int insertAt = firstCircuit >= 0 ? firstCircuit : parts.size();
            for (int i = 0; i < parts.size(); i++) {
                if (parts.get(i).kind == CircProject.XmlPart.Kind.LIBRARY) {
                    insertAt = i + 1;
                }
            }
            parts.add(insertAt, CircProject.XmlPart.main());
        }
        return rebuild(project, circuitName, project.libraries(), parts);
    }

    private static CircProject rebuild(CircProject project, String mainCircuit,
            List<CircProject.Library> libraries, List<CircProject.XmlPart> parts) {
        return new CircProject(project.attributes(), mainCircuit, libraries,
                project.circuits(), parts, project.mainExtraAttributes(),
                project.mainExtraChildren(), project.prologueNodes(),
                project.epilogueNodes());
    }

    private static String normalizeCanonical(String raw) {
        if (raw == null) {
            return null;
        }
        final String canonical = CircProjectEditor.canonicalLibrary(raw);
        if (canonical != null) {
            return canonical;
        }
        for (final String candidate : CANONICAL_LIBRARIES) {
            if (candidate.equalsIgnoreCase(raw.trim())) {
                return candidate;
            }
        }
        return null;
    }
}
