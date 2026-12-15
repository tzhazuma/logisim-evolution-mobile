package com.logisim.evolution.mobile.core;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.TreeMap;

/**
 * Circuit appearance and bounded custom-appearance overrides for a .circ circuit.
 *
 * <p>The upstream circuit attribute {@code appearance} is read and written with
 * the values {@code classic} and {@code evolution}; an absent attribute means
 * {@code classic}. Overrides are stored as deterministic circuit attributes:
 * {@code appearance-label} for the symbol label and {@code appearance-pins} for
 * pin display label / position overrides encoded as
 * {@code index:position:percentEncodedLabel;...}. Other circuits, unknown XML
 * children and attribute order are preserved.
 */
public final class CircuitAppearance {

    public static final String ATTR_APPEARANCE = "appearance";
    public static final String ATTR_LABEL = "appearance-label";
    public static final String ATTR_PINS = "appearance-pins";
    public static final String MODE_CLASSIC = "classic";
    public static final String MODE_EVOLUTION = "evolution";
    public static final String[] POSITIONS = {"auto", "north", "south", "east", "west"};

    private CircuitAppearance() {
    }

    /** One editable pin override row. */
    public static final class PinEntry {
        public final int index;
        public final String name;
        public final String defaultLabel;
        public final String labelOverride;
        public final String position;

        PinEntry(int index, String name, String defaultLabel, String labelOverride,
                String position) {
            this.index = index;
            this.name = name;
            this.defaultLabel = defaultLabel == null ? "" : defaultLabel;
            this.labelOverride = labelOverride == null ? "" : labelOverride;
            this.position = position == null ? "auto" : position;
        }

        public String effectiveLabel() {
            return labelOverride.isEmpty() ? defaultLabel : labelOverride;
        }
    }

    /** Decoded appearance view for one circuit. */
    public static final class State {
        public final String mode;
        public final String rawMode;
        public final boolean modeExplicit;
        public final String symbolLabel;
        public final List<PinEntry> pins;
        public final boolean hasCustomAppearXml;
        public final boolean hasOverrides;

        State(String mode, String rawMode, boolean modeExplicit, String symbolLabel,
                List<PinEntry> pins, boolean hasCustomAppearXml, boolean hasOverrides) {
            this.mode = mode;
            this.rawMode = rawMode;
            this.modeExplicit = modeExplicit;
            this.symbolLabel = symbolLabel;
            this.pins = Collections.unmodifiableList(pins);
            this.hasCustomAppearXml = hasCustomAppearXml;
            this.hasOverrides = hasOverrides;
        }

        public PinEntry pin(int index) {
            for (final var pin : pins) {
                if (pin.index == index) {
                    return pin;
                }
            }
            return null;
        }
    }

    public static String effectiveMode(CircProject.Circuit circuit) {
        Objects.requireNonNull(circuit, "circuit");
        final String raw = circuit.attribute(ATTR_APPEARANCE);
        if (raw == null || raw.trim().isEmpty()) {
            return MODE_CLASSIC;
        }
        final String value = raw.trim().toLowerCase(java.util.Locale.ROOT);
        if (MODE_EVOLUTION.equals(value) || "logisim_evolution".equals(value)) {
            return MODE_EVOLUTION;
        }
        if ("custom".equals(value)) {
            return "custom";
        }
        return MODE_CLASSIC;
    }

    public static State read(CircProject.Circuit circuit) {
        Objects.requireNonNull(circuit, "circuit");
        final String raw = circuit.attribute(ATTR_APPEARANCE);
        final boolean explicit = raw != null && !raw.trim().isEmpty();
        final String mode = effectiveMode(circuit);
        final String symbolLabel = circuit.attribute(ATTR_LABEL) == null
                ? "" : circuit.attribute(ATTR_LABEL);
        final Map<Integer, String[]> decoded = decodePins(circuit.attribute(ATTR_PINS));
        final var pins = new ArrayList<PinEntry>();
        final var components = circuit.components();
        for (int i = 0; i < components.size(); i++) {
            final var component = components.get(i);
            if (!"Pin".equals(component.name())) {
                continue;
            }
            final String defaultLabel = component.attribute("label") == null
                    ? "" : component.attribute("label");
            final String[] override = decoded.get(i);
            pins.add(new PinEntry(i, component.name(), defaultLabel,
                    override == null ? "" : override[1],
                    override == null ? "auto" : override[0]));
        }
        boolean hasAppear = false;
        for (final var node : circuit.extraChildren()) {
            if (node.kind() == CircProject.XmlNode.Kind.ELEMENT
                    && "appear".equals(node.name())) {
                hasAppear = true;
                break;
            }
        }
        final boolean hasOverrides = (circuit.attribute(ATTR_LABEL) != null
                && !circuit.attribute(ATTR_LABEL).isEmpty())
                || !decoded.isEmpty();
        return new State(mode, raw == null ? "" : raw, explicit, symbolLabel, pins,
                hasAppear, hasOverrides);
    }

    /** Returns a project with the circuit {@code appearance} attribute set. */
    public static CircProject withMode(CircProject project, String circuitName, String mode) {
        final String normalized = MODE_CLASSIC.equalsIgnoreCase(mode == null ? "" : mode.trim())
                ? MODE_CLASSIC : MODE_EVOLUTION;
        final var updates = new LinkedHashMap<String, String>();
        updates.put(ATTR_APPEARANCE, normalized);
        return updateCircuitAttributes(project, circuitName, updates, List.of());
    }

    /**
     * Replaces the circuit's appearance overrides. Entries with empty label and
     * position {@code auto} are dropped, blank symbol labels remove the label
     * override, giving deterministic XML and stable double writes.
     */
    public static CircProject withOverrides(CircProject project, String circuitName,
            String symbolLabel, Map<Integer, String> pinLabels,
            Map<Integer, String> pinPositions) {
        final var updates = new LinkedHashMap<String, String>();
        final String label = symbolLabel == null ? "" : symbolLabel.trim();
        updates.put(ATTR_LABEL, label);
        final String pins = encodePins(pinLabels, pinPositions);
        updates.put(ATTR_PINS, pins);
        final var removeWhenBlank = new ArrayList<String>();
        if (label.isEmpty()) {
            removeWhenBlank.add(ATTR_LABEL);
        }
        if (pins.isEmpty()) {
            removeWhenBlank.add(ATTR_PINS);
        }
        return updateCircuitAttributes(project, circuitName, updates, removeWhenBlank);
    }

    /** Removes appearance overrides and restores the default appearance. */
    public static CircProject reset(CircProject project, String circuitName) {
        final var updates = new LinkedHashMap<String, String>();
        return updateCircuitAttributes(project, circuitName, updates,
                List.of(ATTR_APPEARANCE, ATTR_LABEL, ATTR_PINS));
    }

    /** Read-only text preview of the symbol outline and pin placement. */
    public static List<String> previewLines(CircProject.Circuit circuit) {
        final State state = read(circuit);
        final var lines = new ArrayList<String>();
        final String title = state.symbolLabel.isEmpty() ? circuit.name() : state.symbolLabel;
        lines.add("模拟符号预览（只读）");
        lines.add("+" + repeat("-", Math.max(8, title.length() + 4)) + "+");
        lines.add("|  " + title + "  |");
        lines.add("+" + repeat("-", Math.max(8, title.length() + 4)) + "+");
        lines.add("模式：" + state.mode + (state.modeExplicit ? "" : "（缺省）"));
        if (state.pins.isEmpty()) {
            lines.add("（当前电路没有 Pin 引脚）");
            return lines;
        }
        for (final var pin : state.pins) {
            final String pos = "auto".equals(pin.position) ? defaultSide(circuit, pin.index) : pin.position;
            lines.add(pos.toUpperCase(java.util.Locale.ROOT) + " [" + pin.index + "] " + pin.effectiveLabel());
        }
        return lines;
    }

    private static String defaultSide(CircProject.Circuit circuit, int index) {
        final var component = circuit.components().get(index);
        final String facing = component.attribute("facing");
        if (facing == null || facing.isEmpty()) {
            return "east";
        }
        return facing;
    }

    private static String repeat(String text, int count) {
        final var builder = new StringBuilder();
        for (int i = 0; i < count; i++) {
            builder.append(text);
        }
        return builder.toString();
    }

    private static Map<Integer, String[]> decodePins(String raw) {
        final var result = new LinkedHashMap<Integer, String[]>();
        if (raw == null || raw.trim().isEmpty()) {
            return result;
        }
        for (final String entry : raw.split(";")) {
            if (entry.isEmpty()) {
                continue;
            }
            final String[] parts = entry.split(":", 3);
            if (parts.length != 3) {
                continue;
            }
            try {
                final int index = Integer.parseInt(parts[0]);
                final String pos = normalizePosition(parts[1]);
                final String label = percentDecode(parts[2]);
                result.put(index, new String[] {pos, label});
            } catch (RuntimeException ignored) {
                // Ignore malformed override entries instead of failing the document.
            }
        }
        return result;
    }

    private static String encodePins(Map<Integer, String> pinLabels,
            Map<Integer, String> pinPositions) {
        final var labels = pinLabels == null ? Map.<Integer, String>of() : pinLabels;
        final var positions = pinPositions == null ? Map.<Integer, String>of() : pinPositions;
        final var indices = new TreeMap<Integer, Integer>();
        for (final Integer key : labels.keySet()) {
            indices.put(key, key);
        }
        for (final Integer key : positions.keySet()) {
            indices.put(key, key);
        }
        final var out = new StringBuilder();
        for (final Integer index : indices.keySet()) {
            final String label = labels.get(index) == null ? "" : labels.get(index).trim();
            final String pos = normalizePosition(positions.get(index));
            if (label.isEmpty() && "auto".equals(pos)) {
                continue;
            }
            if (out.length() > 0) {
                out.append(';');
            }
            out.append(index).append(':').append(pos).append(':')
                    .append(percentEncode(label));
        }
        return out.toString();
    }

    private static String normalizePosition(String raw) {
        if (raw == null) {
            return "auto";
        }
        final String value = raw.trim().toLowerCase(java.util.Locale.ROOT);
        for (final String allowed : POSITIONS) {
            if (allowed.equals(value)) {
                return allowed;
            }
        }
        return "auto";
    }

    private static String percentEncode(String value) {
        final var out = new StringBuilder();
        for (final byte b : value.getBytes(StandardCharsets.UTF_8)) {
            final int c = b & 0xff;
            if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
                    || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') {
                out.append((char) c);
            } else {
                out.append('%');
                out.append(Character.toUpperCase(Character.forDigit((c >> 4) & 0xf, 16)));
                out.append(Character.toUpperCase(Character.forDigit(c & 0xf, 16)));
            }
        }
        return out.toString();
    }

    private static String percentDecode(String value) {
        final var bytes = new ByteArrayOutputStream();
        for (int i = 0; i < value.length(); i++) {
            final char c = value.charAt(i);
            if (c == '%' && i + 2 < value.length()) {
                final int hi = Character.digit(value.charAt(i + 1), 16);
                final int lo = Character.digit(value.charAt(i + 2), 16);
                if (hi >= 0 && lo >= 0) {
                    bytes.write((hi << 4) | lo);
                    i += 2;
                    continue;
                }
            }
            final byte[] chunk = String.valueOf(c).getBytes(StandardCharsets.UTF_8);
            bytes.write(chunk, 0, chunk.length);
        }
        return new String(bytes.toByteArray(), StandardCharsets.UTF_8);
    }

    private static CircProject updateCircuitAttributes(CircProject project, String circuitName,
            Map<String, String> updates, List<String> removals) {
        Objects.requireNonNull(project, "project");
        Objects.requireNonNull(circuitName, "circuitName");
        final var circuits = new ArrayList<CircProject.Circuit>();
        boolean found = false;
        for (final var circuit : project.circuits()) {
            if (!circuit.name().equals(circuitName)) {
                circuits.add(circuit);
                continue;
            }
            found = true;
            circuits.add(rewriteCircuit(circuit, updates, removals));
        }
        if (!found) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        return new CircProject(project.attributes(), project.mainCircuitName(),
                project.libraries(), circuits, project.parts(),
                project.mainExtraAttributes(), project.mainExtraChildren(),
                project.prologueNodes(), project.epilogueNodes());
    }

    private static CircProject.Circuit rewriteCircuit(CircProject.Circuit circuit,
            Map<String, String> updates, List<String> removals) {
        final var attributes = new LinkedHashMap<>(circuit.attributes());
        for (final String key : removals) {
            attributes.remove(key);
        }
        for (final var entry : updates.entrySet()) {
            attributes.put(entry.getKey(), entry.getValue());
        }
        final var parts = new ArrayList<CircProject.XmlPart>();
        final var present = new java.util.HashSet<String>();
        for (final var part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.ATTRIBUTE) {
                if (attributes.containsKey(part.key) && present.add(part.key)) {
                    parts.add(part);
                }
            } else {
                parts.add(part);
            }
        }
        for (final var key : attributes.keySet()) {
            if (present.add(key)) {
                parts.add(CircProject.XmlPart.attribute(key));
            }
        }
        return new CircProject.Circuit(circuit.name(), attributes,
                circuit.extraAttributes(), circuit.components(), circuit.wires(), parts);
    }
}
