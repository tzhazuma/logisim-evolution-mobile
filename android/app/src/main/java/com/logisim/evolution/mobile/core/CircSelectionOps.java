package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.TreeMap;

/**
 * Multi-selection editing operations for the {@code .circ} editor core.
 *
 * <p>All transforms are immutable: they return a new {@link CircProject} (or a result
 * record carrying it) and leave the input untouched. Component geometry in the
 * {@code .circ} model is the component centre ({@link CircProject.Point}), so the
 * selection bounding box is the box of those centres and alignment snaps the
 * centre coordinate. Coordinates are snapped deterministically to a grid
 * (default {@value #DEFAULT_GRID}, the Logisim 10-unit grid); pass a different
 * grid such as 100 when a coarser grid is wanted, or {@code 0} to disable
 * snapping for alignment/distribution.
 *
 * <p>Every index list is normalized first: duplicates are removed, indices are
 * sorted ascending, and out-of-range indices throw {@link IllegalArgumentException}.
 * UI summaries use the lenient {@link #sanitizeSelection(int, int[])} instead.
 */
public final class CircSelectionOps {

    /** Default Logisim canvas grid. */
    public static final int DEFAULT_GRID = 10;

    private static final int MAX_ATTRIBUTE_DIMENSION = 64;

    private CircSelectionOps() {
    }

    // ---------------------------------------------------------------------------------------------
    // Data types.

    /** Alignment mode for {@link #alignSelection}. */
    public enum AlignMode {
        LEFT, RIGHT, TOP, BOTTOM, CENTER_H, CENTER_V
    }

    /** Distribution axis for {@link #distributeSelection}. */
    public enum DistributeAxis {
        HORIZONTAL, VERTICAL
    }

    /** Bounding box of the selected component centres. */
    public record SelectionBounds(int minX, int minY, int maxX, int maxY) {
        public int width() {
            return maxX - minX;
        }

        public int height() {
            return maxY - minY;
        }

        /** Deterministic centre (rounds toward negative infinity for odd spans). */
        public int centerX() {
            return Math.floorDiv(minX + maxX, 2);
        }

        public int centerY() {
            return Math.floorDiv(minY + maxY, 2);
        }
    }

    /** Selection overview for the UI: count, bounds (nullable when empty) and component-kind counts. */
    public record SelectionSummary(int count, SelectionBounds bounds, Map<String, Integer> kinds) {
        public boolean isEmpty() {
            return count == 0;
        }
    }

    /** One attribute value change on one selected component. */
    public record AttributeChange(int componentIndex, String attribute,
            String oldValue, String newValue) {
    }

    /** Report returned by batch attribute edits. */
    public record ChangeReport(int totalSelected, int changedComponents,
            int unchangedComponents, int skippedComponents, List<AttributeChange> changes) {
        public boolean hasChanges() {
            return changedComponents > 0;
        }
    }

    /** Optional batch attribute edits applied to every selected component. Null/blank fields are ignored. */
    public record BatchEditOptions(String facing, String labelPrefix, String width, String inputs) {
        public static BatchEditOptions none() {
            return new BatchEditOptions(null, null, null, null);
        }

        public static BatchEditOptions facing(String facing) {
            return new BatchEditOptions(facing, null, null, null);
        }

        public static BatchEditOptions labelPrefix(String labelPrefix) {
            return new BatchEditOptions(null, labelPrefix, null, null);
        }

        public static BatchEditOptions dimensions(String width, String inputs) {
            return new BatchEditOptions(null, null, width, inputs);
        }
    }

    /** Result of a geometric transform (align/distribute/move). */
    public record TransformResult(CircProject project, int movedComponents) {
    }

    /** Result of a batch attribute edit. */
    public record EditResult(CircProject project, ChangeReport report) {
    }

    // ---------------------------------------------------------------------------------------------
    // Selection normalization and inspection.

    /**
     * Deduplicates and sorts {@code indices}, throwing when any index is out of range.
     *
     * @throws IllegalArgumentException when {@code indices} is null, {@code componentCount} is
     *         negative, or an index is outside {@code [0, componentCount)}
     */
    public static int[] normalizeSelection(int componentCount, int[] indices) {
        if (componentCount < 0) {
            throw new IllegalArgumentException("component count must not be negative: " + componentCount);
        }
        if (indices == null) {
            throw new IllegalArgumentException("selection indices must not be null");
        }
        final boolean[] seen = new boolean[componentCount];
        for (final int index : indices) {
            if (index < 0 || index >= componentCount) {
                throw new IllegalArgumentException("component index out of range: " + index
                        + " (component count " + componentCount + ")");
            }
            seen[index] = true;
        }
        final int[] result = new int[countTrue(seen)];
        int cursor = 0;
        for (int i = 0; i < seen.length; i++) {
            if (seen[i]) {
                result[cursor++] = i;
            }
        }
        return result;
    }

    /**
     * Lenient normalization for UI paths: null yields an empty array, out-of-range and
     * duplicate indices are dropped, and the result is sorted ascending.
     */
    public static int[] sanitizeSelection(int componentCount, int[] indices) {
        if (indices == null || componentCount <= 0) {
            return new int[0];
        }
        final boolean[] seen = new boolean[componentCount];
        for (final int index : indices) {
            if (index >= 0 && index < componentCount) {
                seen[index] = true;
            }
        }
        final int[] result = new int[countTrue(seen)];
        int cursor = 0;
        for (int i = 0; i < seen.length; i++) {
            if (seen[i]) {
                result[cursor++] = i;
            }
        }
        return result;
    }

    /** Bounding box of the selected components, or {@code null} when nothing is selected. */
    public static SelectionBounds selectionBounds(CircProject.Circuit circuit, int[] indices) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        final int[] normalized = sanitizeSelection(circuit.components().size(), indices);
        if (normalized.length == 0) {
            return null;
        }
        int minX = Integer.MAX_VALUE;
        int minY = Integer.MAX_VALUE;
        int maxX = Integer.MIN_VALUE;
        int maxY = Integer.MIN_VALUE;
        for (final int index : normalized) {
            final CircProject.Point point = circuit.components().get(index).location();
            minX = Math.min(minX, point.x());
            minY = Math.min(minY, point.y());
            maxX = Math.max(maxX, point.x());
            maxY = Math.max(maxY, point.y());
        }
        return new SelectionBounds(minX, minY, maxX, maxY);
    }

    /**
     * UI summary: selected count, bounds (null when empty) and component-kind counts keyed by
     * component {@code name} in sorted order. Out-of-range indices are ignored.
     */
    public static SelectionSummary selectionSummary(CircProject.Circuit circuit, int[] indices) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        final int[] normalized = sanitizeSelection(circuit.components().size(), indices);
        final Map<String, Integer> kinds = new TreeMap<>();
        for (final int index : normalized) {
            final String name = circuit.components().get(index).name();
            kinds.merge(name, 1, Integer::sum);
        }
        return new SelectionSummary(normalized.length,
                selectionBounds(circuit, normalized), java.util.Collections.unmodifiableMap(
                        new LinkedHashMap<>(kinds)));
    }

    // ---------------------------------------------------------------------------------------------
    // Alignment and distribution.

    /** Aligns the selection on the default grid. */
    public static TransformResult alignSelection(CircProject project, String circuitName,
            int[] indices, AlignMode mode) {
        return alignSelection(project, circuitName, indices, mode, DEFAULT_GRID);
    }

    /**
     * Aligns selected component centres to the selection bounds edge/centre on the requested
     * axis. The target is snapped to {@code grid} (0 disables snapping) and applied to every
     * selected component; the perpendicular coordinate is preserved.
     */
    public static TransformResult alignSelection(CircProject project, String circuitName,
            int[] indices, AlignMode mode, int grid) {
        Objects.requireNonNull(mode, "align mode must not be null");
        validateGrid(grid);
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        if (normalized.length == 0) {
            return new TransformResult(project, 0);
        }
        final SelectionBounds bounds = selectionBounds(circuit, normalized);
        CircProject current = project;
        int moved = 0;
        switch (mode) {
            case LEFT -> {
                final int targetX = snap(bounds.minX(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.x() != targetX) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, targetX, c.y());
                        moved++;
                    }
                }
            }
            case RIGHT -> {
                final int targetX = snap(bounds.maxX(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.x() != targetX) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, targetX, c.y());
                        moved++;
                    }
                }
            }
            case TOP -> {
                final int targetY = snap(bounds.minY(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.y() != targetY) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, c.x(), targetY);
                        moved++;
                    }
                }
            }
            case BOTTOM -> {
                final int targetY = snap(bounds.maxY(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.y() != targetY) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, c.x(), targetY);
                        moved++;
                    }
                }
            }
            case CENTER_H -> {
                final int targetX = snap(bounds.centerX(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.x() != targetX) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, targetX, c.y());
                        moved++;
                    }
                }
            }
            case CENTER_V -> {
                final int targetY = snap(bounds.centerY(), grid);
                for (final int index : normalized) {
                    final CircProject.Component c = requireComponent(circuit, index);
                    if (c.y() != targetY) {
                        current = CircProjectEditor.moveComponent(current, circuitName, index, c.x(), targetY);
                        moved++;
                    }
                }
            }
            default -> throw new IllegalArgumentException("unsupported align mode: " + mode);
        }
        return new TransformResult(current, moved);
    }

    /** Distributes the selection with equal spacing on the default grid. */
    public static TransformResult distributeSelection(CircProject project, String circuitName,
            int[] indices, DistributeAxis axis) {
        return distributeSelection(project, circuitName, indices, axis, DEFAULT_GRID);
    }

    /**
     * Distributes selected components so the sorted positions along {@code axis} have equal
     * spacing between the first and last positions, which stay anchored. With fewer than
     * three components there is nothing to distribute; the project is returned unchanged.
     * Intermediate coordinates are rounded deterministically and snapped to {@code grid}
     * (0 disables snapping). The perpendicular coordinate is preserved.
     */
    public static TransformResult distributeSelection(CircProject project, String circuitName,
            int[] indices, DistributeAxis axis, int grid) {
        Objects.requireNonNull(axis, "distribute axis must not be null");
        validateGrid(grid);
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        if (normalized.length < 3) {
            return new TransformResult(project, 0);
        }
        final boolean horizontal = axis == DistributeAxis.HORIZONTAL;
        final List<Integer> order = new ArrayList<>(normalized.length);
        for (final int index : normalized) {
            order.add(index);
        }
        order.sort((left, right) -> {
            final CircProject.Component a = circuit.components().get(left);
            final CircProject.Component b = circuit.components().get(right);
            final int primary = horizontal ? Integer.compare(a.x(), b.x()) : Integer.compare(a.y(), b.y());
            if (primary != 0) {
                return primary;
            }
            return Integer.compare(left, right);
        });
        final CircProject.Component first = circuit.components().get(order.get(0));
        final CircProject.Component last = circuit.components().get(order.get(order.size() - 1));
        final int start = horizontal ? first.x() : first.y();
        final int end = horizontal ? last.x() : last.y();
        final long span = (long) end - (long) start;
        final long steps = order.size() - 1;
        final int lastIndex = order.size() - 1;
        CircProject current = project;
        int moved = 0;
        for (int position = 1; position < lastIndex; position++) {
            final int index = order.get(position);
            final CircProject.Component c = requireComponent(circuit, index);
            final int raw = (int) (start + roundDiv((long) position * span, steps));
            final int target = snap(raw, grid);
            if (horizontal) {
                if (c.x() != target) {
                    current = CircProjectEditor.moveComponent(current, circuitName, index, target, c.y());
                    moved++;
                }
            } else {
                if (c.y() != target) {
                    current = CircProjectEditor.moveComponent(current, circuitName, index, c.x(), target);
                    moved++;
                }
            }
        }
        return new TransformResult(current, moved);
    }

    // ---------------------------------------------------------------------------------------------
    // Batch operations.

    /**
     * Applies facing/label-prefix/width/inputs edits to every selected component as one
     * logical edit and returns the change report. Facing and label prefix apply to all
     * selected components; {@code width} and {@code inputs} are only applied to components
     * that already declare that attribute ("where valid").
     *
     * @throws IllegalArgumentException for an invalid facing value or dimension outside 1..64,
     *         or an out-of-range selection index
     */
    public static EditResult batchEditSelection(CircProject project, String circuitName,
            int[] indices, BatchEditOptions options) {
        Objects.requireNonNull(project, "project must not be null");
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        final BatchEditOptions opts = options == null ? BatchEditOptions.none() : options;

        final String facing = opts.facing() == null ? null : validateFacing(opts.facing());
        final String width = opts.width() == null || opts.width().isBlank()
                ? null : validateDimension(opts.width(), "width");
        final String inputs = opts.inputs() == null || opts.inputs().isBlank()
                ? null : validateDimension(opts.inputs(), "inputs");
        final String labelPrefix = opts.labelPrefix();

        CircProject current = project;
        final List<AttributeChange> changes = new ArrayList<>();
        int changedComponents = 0;
        int unchangedComponents = 0;
        int skippedComponents = 0;

        for (final int index : normalized) {
            final CircProject.Component component = requireComponent(circuit, index);
            final Map<String, String> updates = new LinkedHashMap<>();
            boolean changed = false;
            boolean skipped = false;

            if (facing != null) {
                final String old = component.attributes().get("facing");
                if (!facing.equals(old)) {
                    updates.put("facing", facing);
                    changes.add(new AttributeChange(index, "facing", old, facing));
                    changed = true;
                }
            }
            if (labelPrefix != null) {
                final String old = component.attributes().get("label");
                final String next = labelPrefix + (old == null ? "" : old);
                if (!(old == null && next.isEmpty()) && !next.equals(old)) {
                    updates.put("label", next);
                    changes.add(new AttributeChange(index, "label", old, next));
                    changed = true;
                }
            }
            if (width != null) {
                if (component.attributes().containsKey("width")) {
                    final String old = component.attributes().get("width");
                    if (!width.equals(old)) {
                        updates.put("width", width);
                        changes.add(new AttributeChange(index, "width", old, width));
                        changed = true;
                    }
                } else {
                    skipped = true;
                }
            }
            if (inputs != null) {
                if (component.attributes().containsKey("inputs")) {
                    final String old = component.attributes().get("inputs");
                    if (!inputs.equals(old)) {
                        updates.put("inputs", inputs);
                        changes.add(new AttributeChange(index, "inputs", old, inputs));
                        changed = true;
                    }
                } else {
                    skipped = true;
                }
            }

            if (!updates.isEmpty()) {
                current = CircProjectEditor.updateAttributes(current, circuitName, index, updates);
            }
            if (changed) {
                changedComponents++;
            } else if (skipped) {
                skippedComponents++;
            } else {
                unchangedComponents++;
            }
        }
        final ChangeReport report = new ChangeReport(normalized.length, changedComponents,
                unchangedComponents, skippedComponents,
                java.util.Collections.unmodifiableList(new ArrayList<>(changes)));
        return new EditResult(current, report);
    }

    /**
     * Deletes all selected components. Indices are normalized and removed from highest to
     * lowest so earlier indices stay valid; wires and other circuits are untouched.
     */
    public static CircProject deleteSelection(CircProject project, String circuitName,
            int[] indices) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        CircProject current = project;
        for (int i = normalized.length - 1; i >= 0; i--) {
            current = CircProjectEditor.deleteComponent(current, circuitName, normalized[i]);
        }
        return current;
    }

    /** Rotates every selected component clockwise (east -> south -> west -> north -> east). */
    public static CircProject rotateSelection(CircProject project, String circuitName,
            int[] indices) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        CircProject current = project;
        for (final int index : normalized) {
            current = CircProjectEditor.rotateComponent(current, circuitName, index);
        }
        return current;
    }

    /** Translates every selected component by ({@code dx}, {@code dy}) preserving relative layout. */
    public static TransformResult moveSelection(CircProject project, String circuitName,
            int[] indices, int dx, int dy) {
        final CircProject.Circuit circuit = requireCircuit(project, circuitName);
        final int[] normalized = normalizeSelection(circuit.components().size(), indices);
        CircProject current = project;
        int moved = 0;
        if (dx == 0 && dy == 0) {
            return new TransformResult(project, 0);
        }
        for (final int index : normalized) {
            final CircProject.Component c = requireComponent(circuit, index);
            final long nx = (long) c.x() + dx;
            final long ny = (long) c.y() + dy;
            if (nx < Integer.MIN_VALUE || nx > Integer.MAX_VALUE
                    || ny < Integer.MIN_VALUE || ny > Integer.MAX_VALUE) {
                throw new IllegalArgumentException("move overflows canvas coordinates");
            }
            current = CircProjectEditor.moveComponent(current, circuitName, index, (int) nx, (int) ny);
            moved++;
        }
        return new TransformResult(current, moved);
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers.

    private static CircProject.Circuit requireCircuit(CircProject project, String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        return circuit;
    }

    private static CircProject.Component requireComponent(CircProject.Circuit circuit, int index) {
        return circuit.components().get(index);
    }

    private static int countTrue(boolean[] values) {
        int count = 0;
        for (final boolean value : values) {
            if (value) {
                count++;
            }
        }
        return count;
    }

    private static void validateGrid(int grid) {
        if (grid < 0) {
            throw new IllegalArgumentException("grid must not be negative: " + grid);
        }
    }

    /** Rounds {@code value} to the nearest multiple of {@code grid}; grid 0 returns value. */
    private static int snap(int value, int grid) {
        if (grid == 0) {
            return value;
        }
        return Math.floorDiv(value + grid / 2, grid) * grid;
    }

    /** Deterministic round-half-up division for a possibly negative numerator. */
    private static long roundDiv(long numerator, long denominator) {
        return Math.floorDiv(2L * numerator + denominator, 2L * denominator);
    }

    private static String validateFacing(String raw) {
        final String value = raw.trim().toLowerCase(Locale.ROOT);
        return switch (value) {
            case "east", "south", "west", "north" -> value;
            default -> throw new IllegalArgumentException(
                    "facing must be east, south, west or north, found \"" + raw + "\"");
        };
    }

    private static String validateDimension(String raw, String label) {
        final String text = raw.trim();
        if (!text.matches("\\d+")) {
            throw new IllegalArgumentException(label + " must be an integer 1.."
                    + MAX_ATTRIBUTE_DIMENSION + ", found \"" + raw + "\"");
        }
        final int value;
        try {
            value = Integer.parseInt(text);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException(label + " must be an integer 1.."
                    + MAX_ATTRIBUTE_DIMENSION + ", found \"" + raw + "\"");
        }
        if (value < 1 || value > MAX_ATTRIBUTE_DIMENSION) {
            throw new IllegalArgumentException(label + " must be in 1.."
                    + MAX_ATTRIBUTE_DIMENSION + ", found \"" + raw + "\"");
        }
        return String.valueOf(value);
    }
}
