package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.TreeSet;

/**
 * Component Z-order edits: moves the selected components to the end (front)
 * or start (back) of {@code circuit.components()}.
 *
 * <p>The XML part list is remapped so that component parts keep their slots
 * among unknown XML nodes while the component data referenced by those slots
 * follows the new order; a reader therefore sees the new order on round-trip.
 */
public final class CircZOrder {

    private CircZOrder() {
    }

    /** Result of a Z-order edit; {@code selectedIndices} track the moved components. */
    public record Result(CircProject project, int[] selectedIndices, boolean changed) {
    }

    public static Result bringToFront(CircProject project, String circuitName, int[] indices) {
        return reorder(project, circuitName, indices, true);
    }

    public static Result sendToBack(CircProject project, String circuitName, int[] indices) {
        return reorder(project, circuitName, indices, false);
    }

    private static Result reorder(CircProject project, String circuitName, int[] indices,
            boolean front) {
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        final int n = circuit.components().size();
        final TreeSet<Integer> selectedSet = new TreeSet<>();
        if (indices != null) {
            for (final int index : indices) {
                if (index >= 0 && index < n) {
                    selectedSet.add(index);
                }
            }
        }
        if (selectedSet.isEmpty()) {
            return new Result(project, new int[0], false);
        }
        final List<Integer> selected = new ArrayList<>(selectedSet);
        final List<Integer> unselected = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            if (!selectedSet.contains(i)) {
                unselected.add(i);
            }
        }
        final List<Integer> order = new ArrayList<>(n);
        if (front) {
            order.addAll(unselected);
            order.addAll(selected);
        } else {
            order.addAll(selected);
            order.addAll(unselected);
        }
        boolean identity = true;
        for (int i = 0; i < n; i++) {
            if (order.get(i) != i) {
                identity = false;
                break;
            }
        }
        final int m = selected.size();
        final int[] selectedNew;
        if (identity) {
            selectedNew = new int[m];
            for (int i = 0; i < m; i++) {
                selectedNew[i] = selected.get(i);
            }
            return new Result(project, selectedNew, false);
        }
        final int[] oldToNew = new int[n];
        final List<CircProject.Component> components = new ArrayList<>(n);
        for (int newIndex = 0; newIndex < n; newIndex++) {
            final int oldIndex = order.get(newIndex);
            oldToNew[oldIndex] = newIndex;
            components.add(circuit.components().get(oldIndex));
        }
        selectedNew = new int[m];
        for (int i = 0; i < m; i++) {
            selectedNew[i] = oldToNew[selected.get(i)];
        }
        final List<CircProject.XmlPart> parts = remapComponentParts(circuit.parts(), n);
        final CircProject.Circuit replacement = new CircProject.Circuit(
                circuit.name(), circuit.attributes(), circuit.extraAttributes(),
                components, circuit.wires(), parts);
        final List<CircProject.Circuit> circuits =
                new ArrayList<>(project.circuits().size());
        for (final CircProject.Circuit existing : project.circuits()) {
            circuits.add(existing.name().equals(circuitName) ? replacement : existing);
        }
        final CircProject updated = new CircProject(project.attributes(),
                project.mainCircuitName(), project.libraries(), circuits, project.parts(),
                project.mainExtraAttributes(), project.mainExtraChildren(),
                project.prologueNodes(), project.epilogueNodes());
        return new Result(updated, selectedNew, true);
    }

    private static List<CircProject.XmlPart> remapComponentParts(
            List<CircProject.XmlPart> parts, int componentCount) {
        final List<CircProject.XmlPart> result = new ArrayList<>(parts.size());
        int slot = 0;
        for (final CircProject.XmlPart part : parts) {
            if (part.kind == CircProject.XmlPart.Kind.COMPONENT) {
                if (slot < componentCount) {
                    result.add(CircProject.XmlPart.component(slot++));
                }
            } else {
                result.add(part);
            }
        }
        while (slot < componentCount) {
            result.add(CircProject.XmlPart.component(slot++));
        }
        return result;
    }
}
