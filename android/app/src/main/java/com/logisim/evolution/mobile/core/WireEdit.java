package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Geometry, validation and diagnostics helpers for orthogonal wire segments.
 *
 * <p>All methods are deterministic: invalid points or segments throw
 * {@link IllegalArgumentException} and diagnostics are reported in wire index,
 * then pair index, then terminal order.
 */
public final class WireEdit {

    /** Categories reported by {@link #diagnoseWires(CircProject.Circuit)}. */
    public enum WireIssueKind {
        INVALID_WIRE,
        ZERO_LENGTH_WIRE,
        NON_ORTHOGONAL_WIRE,
        DUPLICATE_WIRE,
        OVERLAPPING_WIRES,
        NET_CONFLICT
    }

    /**
     * One diagnostic entry. {@code secondWire} is {@code -1} for single-wire and net issues;
     * {@code firstWire} is {@code -1} when a net issue only involves coincident components.
     */
    public record WireIssue(WireIssueKind kind, int firstWire, int secondWire, String message) {
    }

    private static final int TERMINAL_CONSTANT = 0;
    private static final int TERMINAL_TUNNEL = 1;

    private WireEdit() {
    }

    // ---------------------------------------------------------------------------------------------
    // Geometry and validation

    public static void requireValidPoint(CircProject.Point point, String label) {
        if (point == null) {
            throw new IllegalArgumentException(label + " must not be null");
        }
    }

    /** Validates an orthogonal, non-zero length wire segment. */
    public static void validateSegment(CircProject.Point from, CircProject.Point to) {
        requireValidPoint(from, "from");
        requireValidPoint(to, "to");
        if (!isOrthogonal(from, to)) {
            throw new IllegalArgumentException("wire must be orthogonal: "
                    + formatPoint(from) + " -> " + formatPoint(to));
        }
        if (isZeroLength(from, to)) {
            throw new IllegalArgumentException("wire must have non-zero length: "
                    + formatPoint(from));
        }
    }

    public static boolean pointEquals(CircProject.Point a, CircProject.Point b) {
        return a != null && b != null && a.x() == b.x() && a.y() == b.y();
    }

    public static boolean isOrthogonal(CircProject.Point from, CircProject.Point to) {
        return from != null && to != null && (from.x() == to.x() || from.y() == to.y());
    }

    public static boolean isZeroLength(CircProject.Point from, CircProject.Point to) {
        return from != null && to != null && from.x() == to.x() && from.y() == to.y();
    }

    public static boolean containsPoint(CircProject.Wire wire, CircProject.Point point) {
        if (wire == null || point == null) {
            return false;
        }
        final CircProject.Point from = wire.from();
        final CircProject.Point to = wire.to();
        if (wire.horizontal()) {
            if (point.y() != from.y()) {
                return false;
            }
            final int min = Math.min(from.x(), to.x());
            final int max = Math.max(from.x(), to.x());
            return point.x() >= min && point.x() <= max;
        }
        if (wire.vertical()) {
            if (point.x() != from.x()) {
                return false;
            }
            final int min = Math.min(from.y(), to.y());
            final int max = Math.max(from.y(), to.y());
            return point.y() >= min && point.y() <= max;
        }
        return false;
    }

    /** True when {@code point} lies on the wire and is different from both endpoints. */
    public static boolean isStrictlyInside(CircProject.Wire wire, CircProject.Point point) {
        if (wire == null || point == null) {
            return false;
        }
        if (!isOrthogonal(wire.from(), wire.to()) || isZeroLength(wire.from(), wire.to())) {
            return false;
        }
        return containsPoint(wire, point)
                && !pointEquals(point, wire.from())
                && !pointEquals(point, wire.to());
    }

    /** Length of the positive collinear overlap between two segments, or {@code 0}. */
    public static int collinearOverlapLength(CircProject.Wire a, CircProject.Wire b) {
        if (a == null || b == null) {
            return 0;
        }
        if (a.horizontal() && b.horizontal()) {
            if (a.from().y() != b.from().y()) {
                return 0;
            }
            final int a0 = Math.min(a.from().x(), a.to().x());
            final int a1 = Math.max(a.from().x(), a.to().x());
            final int b0 = Math.min(b.from().x(), b.to().x());
            final int b1 = Math.max(b.from().x(), b.to().x());
            return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
        }
        if (a.vertical() && b.vertical()) {
            if (a.from().x() != b.from().x()) {
                return 0;
            }
            final int a0 = Math.min(a.from().y(), a.to().y());
            final int a1 = Math.max(a.from().y(), a.to().y());
            final int b0 = Math.min(b.from().y(), b.to().y());
            final int b1 = Math.max(b.from().y(), b.to().y());
            return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
        }
        return 0;
    }

    /** True when both wires cover the same unordered endpoint pair. */
    public static boolean isDuplicate(CircProject.Wire a, CircProject.Wire b) {
        if (a == null || b == null) {
            return false;
        }
        return (pointEquals(a.from(), b.from()) && pointEquals(a.to(), b.to()))
                || (pointEquals(a.from(), b.to()) && pointEquals(a.to(), b.from()));
    }

    /** True when two non-duplicate wires share a positive-length collinear overlap. */
    public static boolean isOverlap(CircProject.Wire a, CircProject.Wire b) {
        return collinearOverlapLength(a, b) > 0 && !isDuplicate(a, b);
    }

    /** Wire connectivity used by Logisim-evolution: collinear overlap, T-junction, shared end. */
    public static boolean areConnected(CircProject.Wire a, CircProject.Wire b) {
        if (a == null || b == null) {
            return false;
        }
        if (collinearOverlapLength(a, b) > 0) {
            return true;
        }
        return containsPoint(a, b.from()) || containsPoint(a, b.to())
                || containsPoint(b, a.from()) || containsPoint(b, a.to());
    }

    public static boolean hasExtraMetadata(CircProject.Wire wire) {
        return wire != null
                && (!wire.extraAttributes().isEmpty() || !wire.extraChildren().isEmpty());
    }

    public static CircProject.Wire createWire(CircProject.Point from, CircProject.Point to) {
        validateSegment(from, to);
        return new CircProject.Wire(from, to);
    }

    public static CircProject.Wire copyWireWithEndpoints(CircProject.Wire wire,
            CircProject.Point from, CircProject.Point to) {
        Objects.requireNonNull(wire, "wire must not be null");
        validateSegment(from, to);
        return new CircProject.Wire(from, to, wire.extraAttributes(), wire.extraChildren());
    }

    /**
     * Merges two untouched collinear segments that touch at exactly one endpoint.
     * Returns {@code null} when the pair is not mergeable (overlap, metadata, different line).
     * The merged segment is canonical: smaller coordinate to larger coordinate.
     */
    public static CircProject.Wire mergeCollinear(CircProject.Wire first,
            CircProject.Wire second) {
        if (first == null || second == null || hasExtraMetadata(first)
                || hasExtraMetadata(second)) {
            return null;
        }
        if (isZeroLength(first.from(), first.to())
                || isZeroLength(second.from(), second.to())
                || !isOrthogonal(first.from(), first.to())
                || !isOrthogonal(second.from(), second.to())) {
            return null;
        }
        if (first.horizontal() && second.horizontal()) {
            if (first.from().y() != second.from().y()) {
                return null;
            }
            final int y = first.from().y();
            final int a0 = Math.min(first.from().x(), first.to().x());
            final int a1 = Math.max(first.from().x(), first.to().x());
            final int b0 = Math.min(second.from().x(), second.to().x());
            final int b1 = Math.max(second.from().x(), second.to().x());
            if (a1 != b0 && b1 != a0) {
                return null;
            }
            return new CircProject.Wire(new CircProject.Point(Math.min(a0, b0), y),
                    new CircProject.Point(Math.max(a1, b1), y));
        }
        if (first.vertical() && second.vertical()) {
            if (first.from().x() != second.from().x()) {
                return null;
            }
            final int x = first.from().x();
            final int a0 = Math.min(first.from().y(), first.to().y());
            final int a1 = Math.max(first.from().y(), first.to().y());
            final int b0 = Math.min(second.from().y(), second.to().y());
            final int b1 = Math.max(second.from().y(), second.to().y());
            if (a1 != b0 && b1 != a0) {
                return null;
            }
            return new CircProject.Wire(new CircProject.Point(x, Math.min(a0, b0)),
                    new CircProject.Point(x, Math.max(a1, b1)));
        }
        return null;
    }

    public static String formatPoint(CircProject.Point point) {
        return "(" + point.x() + "," + point.y() + ")";
    }

    // ---------------------------------------------------------------------------------------------
    // Diagnostics

    /** Runs geometry, duplicate/overlap and wire-net conflict diagnostics. */
    public static List<WireIssue> diagnoseWires(CircProject.Circuit circuit) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        final List<CircProject.Wire> wires = circuit.wires();
        final List<WireIssue> issues = new ArrayList<>();

        for (int i = 0; i < wires.size(); i++) {
            final CircProject.Wire wire = wires.get(i);
            if (wire == null) {
                issues.add(new WireIssue(WireIssueKind.INVALID_WIRE, i, -1,
                        "wire " + i + " is missing"));
                continue;
            }
            if (isZeroLength(wire.from(), wire.to())) {
                issues.add(new WireIssue(WireIssueKind.ZERO_LENGTH_WIRE, i, -1,
                        "wire " + i + " has zero length at "
                                + formatPoint(wire.from())));
            } else if (!isOrthogonal(wire.from(), wire.to())) {
                issues.add(new WireIssue(WireIssueKind.NON_ORTHOGONAL_WIRE, i, -1,
                        "wire " + i + " is not orthogonal: "
                                + formatPoint(wire.from()) + " -> " + formatPoint(wire.to())));
            }
        }

        for (int i = 0; i < wires.size(); i++) {
            final CircProject.Wire a = wires.get(i);
            if (!isValidSegment(a)) {
                continue;
            }
            for (int j = i + 1; j < wires.size(); j++) {
                final CircProject.Wire b = wires.get(j);
                if (!isValidSegment(b)) {
                    continue;
                }
                if (isDuplicate(a, b)) {
                    issues.add(new WireIssue(WireIssueKind.DUPLICATE_WIRE, i, j,
                            "wires " + i + " and " + j + " are duplicates: "
                                    + formatPoint(a.from()) + " -> " + formatPoint(a.to())));
                } else if (collinearOverlapLength(a, b) > 0) {
                    issues.add(new WireIssue(WireIssueKind.OVERLAPPING_WIRES, i, j,
                            "wires " + i + " and " + j + " overlap: "
                                    + formatPoint(a.from()) + " -> " + formatPoint(a.to())
                                    + " and " + formatPoint(b.from()) + " -> "
                                    + formatPoint(b.to())));
                }
            }
        }

        issues.addAll(diagnoseNetConflicts(circuit));
        return Collections.unmodifiableList(issues);
    }

    private static boolean isValidSegment(CircProject.Wire wire) {
        return wire != null && !isZeroLength(wire.from(), wire.to())
                && isOrthogonal(wire.from(), wire.to());
    }

    private static final class Terminal {
        final int kind;
        final int componentIndex;
        final int x;
        final int y;
        final String descriptor;
        final String label;
        final String tunnelLabel;
        final int width;

        Terminal(int kind, int componentIndex, int x, int y, String descriptor, String label,
                String tunnelLabel, int width) {
            this.kind = kind;
            this.componentIndex = componentIndex;
            this.x = x;
            this.y = y;
            this.descriptor = descriptor;
            this.label = label;
            this.tunnelLabel = tunnelLabel;
            this.width = width;
        }
    }

    private static final class Group {
        final List<Terminal> terminals = new ArrayList<>();
        int minWire = Integer.MAX_VALUE;
    }

    private static List<WireIssue> diagnoseNetConflicts(CircProject.Circuit circuit) {
        final List<CircProject.Wire> wires = circuit.wires();
        final List<Terminal> terminals = collectTerminals(circuit);
        if (terminals.isEmpty()) {
            return List.of();
        }
        final int wireCount = wires.size();
        final Dsu dsu = new Dsu(wireCount + terminals.size());
        for (int i = 0; i < wireCount; i++) {
            final CircProject.Wire a = wires.get(i);
            if (a == null) {
                continue;
            }
            for (int j = i + 1; j < wireCount; j++) {
                final CircProject.Wire b = wires.get(j);
                if (b != null && areConnected(a, b)) {
                    dsu.union(i, j);
                }
            }
        }
        for (int t = 0; t < terminals.size(); t++) {
            final Terminal terminal = terminals.get(t);
            for (int w = 0; w < wireCount; w++) {
                final CircProject.Wire wire = wires.get(w);
                if (wire != null && containsPoint(wire, new CircProject.Point(terminal.x, terminal.y))) {
                    dsu.union(w, wireCount + t);
                }
            }
        }
        for (int a = 0; a < terminals.size(); a++) {
            final Terminal first = terminals.get(a);
            for (int b = a + 1; b < terminals.size(); b++) {
                final Terminal second = terminals.get(b);
                if (first.x == second.x && first.y == second.y) {
                    dsu.union(wireCount + a, wireCount + b);
                }
                if (first.kind == TERMINAL_TUNNEL && second.kind == TERMINAL_TUNNEL
                        && first.tunnelLabel.equals(second.tunnelLabel)) {
                    dsu.union(wireCount + a, wireCount + b);
                }
            }
        }

        final Map<Integer, Group> groups = new LinkedHashMap<>();
        for (int w = 0; w < wireCount; w++) {
            final int root = dsu.find(w);
            final Group group = groups.computeIfAbsent(root, ignored -> new Group());
            if (w < group.minWire) {
                group.minWire = w;
            }
        }
        for (int t = 0; t < terminals.size(); t++) {
            final int root = dsu.find(wireCount + t);
            final Group group = groups.computeIfAbsent(root, ignored -> new Group());
            group.terminals.add(terminals.get(t));
        }

        final List<WireIssue> issues = new ArrayList<>();
        for (final Group group : groups.values()) {
            if (group.terminals.isEmpty()) {
                continue;
            }
            final int firstWire = group.minWire == Integer.MAX_VALUE ? -1 : group.minWire;
            final Map<String, String> constantLabels = new LinkedHashMap<>();
            final Map<String, Integer> tunnelWidths = new LinkedHashMap<>();
            final List<String> tunnelLabels = new ArrayList<>();
            for (final Terminal terminal : group.terminals) {
                if (terminal.kind == TERMINAL_CONSTANT) {
                    if (!constantLabels.containsKey(terminal.descriptor)) {
                        constantLabels.put(terminal.descriptor, terminal.label);
                    }
                } else if (terminal.kind == TERMINAL_TUNNEL) {
                    if (!tunnelWidths.containsKey(terminal.tunnelLabel)) {
                        tunnelWidths.put(terminal.tunnelLabel, Integer.valueOf(terminal.width));
                        tunnelLabels.add(terminal.tunnelLabel);
                    } else if (tunnelWidths.get(terminal.tunnelLabel).intValue() != terminal.width) {
                        final int oldWidth = tunnelWidths.get(terminal.tunnelLabel).intValue();
                        final String message = "net conflict: tunnel label '" + terminal.tunnelLabel
                                + "' has conflicting widths " + Math.min(oldWidth, terminal.width)
                                + " and " + Math.max(oldWidth, terminal.width);
                        issues.add(new WireIssue(WireIssueKind.NET_CONFLICT, firstWire, -1, message));
                        tunnelWidths.put(terminal.tunnelLabel,
                                Integer.valueOf(Math.max(oldWidth, terminal.width)));
                    }
                }
            }
            if (constantLabels.size() > 1) {
                final List<String> labels = new ArrayList<>(constantLabels.values());
                Collections.sort(labels);
                issues.add(new WireIssue(WireIssueKind.NET_CONFLICT, firstWire, -1,
                        "net conflict: conflicting constant drivers: " + String.join(", ", labels)));
            }
            if (tunnelLabels.size() > 1) {
                Collections.sort(tunnelLabels);
                final List<String> quoted = new ArrayList<>(tunnelLabels.size());
                for (final String label : tunnelLabels) {
                    quoted.add("'" + label + "'");
                }
                issues.add(new WireIssue(WireIssueKind.NET_CONFLICT, firstWire, -1,
                        "net conflict: electrical short between tunnel labels: "
                                + String.join(", ", quoted)));
            }
        }
        return issues;
    }

    private static List<Terminal> collectTerminals(CircProject.Circuit circuit) {
        final List<Terminal> result = new ArrayList<>();
        for (int i = 0; i < circuit.components().size(); i++) {
            final CircProject.Component component = circuit.components().get(i);
            if (component == null) {
                continue;
            }
            final String name = component.name();
            final int x = component.x();
            final int y = component.y();
            if ("Power".equals(name) || "Ground".equals(name) || "Constant".equals(name)) {
                final int width = parseWidth(component.attribute("width"));
                final String descriptor;
                final String label;
                if ("Power".equals(name)) {
                    descriptor = width + ":" + allOnes(width);
                    label = "Power(width=" + width + ")";
                } else if ("Ground".equals(name)) {
                    descriptor = width + ":" + allZeros(width);
                    label = "Ground(width=" + width + ")";
                } else {
                    final String raw = component.attribute("value");
                    final String bits = constantBits(raw, width);
                    if (bits == null) {
                        final String normalized = raw == null ? ""
                                : raw.trim().toLowerCase(Locale.ROOT);
                        descriptor = width + ":raw:" + normalized;
                        label = "Constant(value=" + normalized + ",width=" + width + ")";
                    } else {
                        descriptor = width + ":" + bits;
                        label = "Constant(value=" + (raw == null ? "all-ones" : raw.trim())
                                + ",width=" + width + ")";
                    }
                }
                result.add(new Terminal(TERMINAL_CONSTANT, i, x, y, descriptor, label, null, width));
            } else if ("Tunnel".equals(name)) {
                final String raw = component.attribute("label");
                final String label = raw == null ? "" : raw.trim();
                if (!label.isEmpty()) {
                    final int width = parseWidth(component.attribute("width"));
                    result.add(new Terminal(TERMINAL_TUNNEL, i, x, y, null, null, label, width));
                }
            }
        }
        return result;
    }

    private static int parseWidth(String raw) {
        if (raw == null) {
            return 1;
        }
        try {
            final int value = Integer.parseInt(raw.trim());
            return value >= 1 && value <= 64 ? value : 1;
        } catch (NumberFormatException exception) {
            return 1;
        }
    }

    private static String allZeros(int width) {
        final char[] chars = new char[width];
        Arrays.fill(chars, '0');
        return new String(chars);
    }

    private static String allOnes(int width) {
        final char[] chars = new char[width];
        Arrays.fill(chars, '1');
        return new String(chars);
    }

    /** Returns MSB-to-LSB bit text, or {@code null} when the value text is invalid. */
    private static String constantBits(String raw, int width) {
        if (raw == null || raw.isBlank()) {
            return allOnes(width);
        }
        String text = raw.trim();
        boolean negative = false;
        if (text.startsWith("+") || text.startsWith("-")) {
            negative = text.startsWith("-");
            text = text.substring(1);
        }
        int radix = 10;
        final String lower = text.toLowerCase(Locale.ROOT);
        if (lower.startsWith("0x")) {
            radix = 16;
            text = text.substring(2);
        } else if (lower.startsWith("0b")) {
            radix = 2;
            text = text.substring(2);
        } else if (lower.startsWith("0o")) {
            radix = 8;
            text = text.substring(2);
        } else if (text.length() > 1 && text.startsWith("0")) {
            radix = 8;
            text = text.substring(1);
        }
        if (text.isEmpty()) {
            return null;
        }
        final boolean[] bits = new boolean[width];
        for (int i = 0; i < text.length(); i++) {
            final int digit = digitValue(text.charAt(i));
            if (digit < 0 || digit >= radix) {
                return null;
            }
            int carry = digit;
            for (int b = 0; b < width; b++) {
                final int value = (bits[b] ? 1 : 0) * radix + carry;
                bits[b] = (value & 1) == 1;
                carry = value >> 1;
            }
        }
        if (negative) {
            for (int b = 0; b < width; b++) {
                bits[b] = !bits[b];
            }
            int carry = 1;
            for (int b = 0; b < width && carry != 0; b++) {
                final int value = (bits[b] ? 1 : 0) + carry;
                bits[b] = (value & 1) == 1;
                carry = value >> 1;
            }
        }
        final StringBuilder builder = new StringBuilder(width);
        for (int b = width - 1; b >= 0; b--) {
            builder.append(bits[b] ? '1' : '0');
        }
        return builder.toString();
    }

    private static int digitValue(char c) {
        if (c >= '0' && c <= '9') {
            return c - '0';
        }
        if (c >= 'a' && c <= 'f') {
            return c - 'a' + 10;
        }
        if (c >= 'A' && c <= 'F') {
            return c - 'A' + 10;
        }
        return -1;
    }

    private static final class Dsu {
        private final int[] parent;
        private final int[] rank;

        Dsu(int size) {
            parent = new int[size];
            rank = new int[size];
            for (int i = 0; i < size; i++) {
                parent[i] = i;
            }
        }

        int find(int value) {
            int root = value;
            while (parent[root] != root) {
                root = parent[root];
            }
            int current = value;
            while (parent[current] != current) {
                final int next = parent[current];
                parent[current] = root;
                current = next;
            }
            return root;
        }

        void union(int a, int b) {
            final int ra = find(a);
            final int rb = find(b);
            if (ra == rb) {
                return;
            }
            if (rank[ra] < rank[rb]) {
                parent[ra] = rb;
            } else if (rank[ra] > rank[rb]) {
                parent[rb] = ra;
            } else {
                parent[rb] = ra;
                rank[ra]++;
            }
        }
    }
}
