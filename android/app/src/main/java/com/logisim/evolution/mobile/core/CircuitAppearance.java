package com.logisim.evolution.mobile.core;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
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

    /**
     * Removes appearance overrides, custom {@code <appear>} shapes and restores
     * the default appearance.
     */
    public static CircProject reset(CircProject project, String circuitName) {
        final var updates = new LinkedHashMap<String, String>();
        return rewriteAppearanceNode(project, circuitName, null, updates,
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

    /* ---------------------------------------------------------------- */
    /* Custom graphical symbol appearance (<appear> shapes)              */
    /* ---------------------------------------------------------------- */

    /** Shape tags supported for editing, matching upstream SvgReader tags. */
    public static final String[] SHAPE_KINDS = {
        "rect", "ellipse", "line", "polyline", "polygon", "text", "circ-anchor", "circ-port",
        "path", "curve", "image"
    };

    public static final String SHAPE_UNKNOWN = "unknown";
    public static final int MAX_COORD = 100000;
    public static final int MAX_PATH_LENGTH = 4096;
    public static final int MAX_HREF_LENGTH = 2000000;

    /** One editable custom appearance shape, mirroring an upstream appear child. */
    public static final class Shape {
        public String kind;
        public int x;
        public int y;
        public int width = 60;
        public int height = 40;
        public int cornerRadius = -1;
        public int cx;
        public int cy;
        public int rx = 30;
        public int ry = 20;
        public int x1;
        public int y1;
        public int x2 = 60;
        public int y2;
        public String points = "0,0 60,0 30,40";
        public String text = "";
        public String stroke = "#000000";
        public String fill = "#ffffff";
        public int strokeWidth = 1;
        public String fontFamily = "SansSerif";
        public int fontSize = 12;
        public String fontStyle = "plain";
        public String fontWeight = "plain";
        public String textAnchor = "start";
        public String facing = "east";
        public String dir = "in";
        public String pin = "0,0";
        public String path = "M0,0 Q40,30 80,0";
        public int controlX = 40;
        public int controlY = 30;
        public String href = "";
        public String hrefAttribute = "href";
        public String scale = "";
        public Map<String, String> extraAttributes = new LinkedHashMap<>();
        public boolean unknown;
        public String unknownTag = "";
        /** Original node kept untouched for unsupported appear children. */
        public CircProject.XmlNode sourceNode;

        public Shape(String kind) {
            this.kind = kind == null ? "rect" : kind;
        }

        public Shape copy() {
            final Shape out = new Shape(kind);
            out.x = x;
            out.y = y;
            out.width = width;
            out.height = height;
            out.cornerRadius = cornerRadius;
            out.cx = cx;
            out.cy = cy;
            out.rx = rx;
            out.ry = ry;
            out.x1 = x1;
            out.y1 = y1;
            out.x2 = x2;
            out.y2 = y2;
            out.points = points;
            out.text = text;
            out.stroke = stroke;
            out.fill = fill;
            out.strokeWidth = strokeWidth;
            out.fontFamily = fontFamily;
            out.fontSize = fontSize;
            out.fontStyle = fontStyle;
            out.fontWeight = fontWeight;
            out.textAnchor = textAnchor;
            out.facing = facing;
            out.dir = dir;
            out.pin = pin;
            out.path = path;
            out.controlX = controlX;
            out.controlY = controlY;
            out.href = href;
            out.hrefAttribute = hrefAttribute;
            out.scale = scale;
            out.extraAttributes = new LinkedHashMap<>(extraAttributes);
            out.unknown = unknown;
            out.unknownTag = unknownTag;
            out.sourceNode = sourceNode;
            return out;
        }

        public String summary() {
            if (unknown) {
                return "保留原始节点 <" + unknownTag + ">";
            }
            switch (kind) {
                case "rect":
                    return "矩形 (" + x + "," + y + ") " + width + "×" + height;
                case "ellipse":
                    return "椭圆 c(" + cx + "," + cy + ") r(" + rx + "," + ry + ")";
                case "line":
                    return "直线 (" + x1 + "," + y1 + ")-(" + x2 + "," + y2 + ")";
                case "polyline":
                    return "折线 " + points;
                case "polygon":
                    return "多边形 " + points;
                case "text":
                    return "文本 \"" + text + "\" (" + x + "," + y + ")";
                case "circ-anchor":
                    return "锚点 (" + x + "," + y + ") " + facing;
                case "circ-port":
                    return "端口 (" + x + "," + y + ") " + dir + " pin=" + pin;
                case "path":
                    return "路径 " + (path.length() > 32 ? path.substring(0, 32) + "…" : path);
                case "curve":
                    return "曲线 (" + x1 + "," + y1 + ") c(" + controlX + "," + controlY
                            + ") (" + x2 + "," + y2 + ")";
                case "image":
                    return "图片 (" + x + "," + y + ") " + width + "×" + height + " "
                            + (href.isEmpty() ? "（未设置源）" : sourceLabel(href));
                default:
                    return kind;
            }
        }

        /** Returns null when valid, otherwise a user-facing error message. */
        public String validate() {
            if (unknown) {
                if (sourceNode == null) {
                    return "不支持的图形节点缺少原始 XML";
                }
                return null;
            }
            if (kind == null) {
                return "未知图形类型";
            }
            switch (kind) {
                case "rect":
                    if (width <= 0 || height <= 0 || width > MAX_COORD || height > MAX_COORD) {
                        return "宽高必须在 1.." + MAX_COORD + " 之间";
                    }
                    if (cornerRadius < -1 || cornerRadius > MAX_COORD) {
                        return "圆角半径必须在 0.." + MAX_COORD + " 之间（-1 表示无圆角）";
                    }
                    if (x < -MAX_COORD || x > MAX_COORD || y < -MAX_COORD || y > MAX_COORD) {
                        return "坐标超出范围";
                    }
                    return validatePaint(true);
                case "ellipse":
                    if (rx <= 0 || ry <= 0 || rx > MAX_COORD || ry > MAX_COORD) {
                        return "椭圆半径必须为正数";
                    }
                    if (cx < -MAX_COORD || cx > MAX_COORD || cy < -MAX_COORD || cy > MAX_COORD) {
                        return "坐标超出范围";
                    }
                    return validatePaint(true);
                case "line":
                    if (outOfRange(x1) || outOfRange(y1) || outOfRange(x2) || outOfRange(y2)) {
                        return "坐标超出范围";
                    }
                    return validateStroke();
                case "polyline":
                case "polygon": {
                    final String pointError = validatePoints(points, "polygon".equals(kind) ? 3 : 2);
                    if (pointError != null) {
                        return pointError;
                    }
                    return validatePaint(true);
                }
                case "text":
                    if (outOfRange(x) || outOfRange(y)) {
                        return "坐标超出范围";
                    }
                    if (text == null || text.length() > 200) {
                        return "文本长度不能超过 200";
                    }
                    if (fontSize < 1 || fontSize > 500) {
                        return "字号必须在 1..500 之间";
                    }
                    if (fontFamily == null || fontFamily.trim().isEmpty()
                            || fontFamily.length() > 64) {
                        return "字体名不能为空且不超过 64 字符";
                    }
                    if (!"plain".equals(fontStyle) && !"italic".equals(fontStyle)) {
                        return "字形只能是 plain 或 italic";
                    }
                    if (!"plain".equals(fontWeight) && !"bold".equals(fontWeight)) {
                        return "粗细只能是 plain 或 bold";
                    }
                    if (!"start".equals(textAnchor) && !"middle".equals(textAnchor)
                            && !"end".equals(textAnchor)) {
                        return "对齐只能是 start/middle/end";
                    }
                    return validateColor(fill, "填充色");
                case "circ-anchor":
                    if (outOfRange(x) || outOfRange(y)) {
                        return "坐标超出范围";
                    }
                    if (!"east".equals(facing) && !"south".equals(facing)
                            && !"west".equals(facing) && !"north".equals(facing)) {
                        return "朝向只能是 east/south/west/north";
                    }
                    return null;
                case "circ-port":
                    if (outOfRange(x) || outOfRange(y)) {
                        return "坐标超出范围";
                    }
                    if (!"in".equals(dir) && !"out".equals(dir)) {
                        return "端口方向只能是 in 或 out";
                    }
                    if (pin == null || !pin.matches("-?\\d+,-?\\d+")) {
                        return "引脚坐标格式应为 x,y";
                    }
                    return null;
                case "path": {
                    final String pathError = validatePathData(path);
                    if (pathError != null) {
                        return pathError;
                    }
                    return validatePaint(true);
                }
                case "curve":
                    if (outOfRange(x1) || outOfRange(y1) || outOfRange(x2) || outOfRange(y2)
                            || outOfRange(controlX) || outOfRange(controlY)) {
                        return "坐标超出范围";
                    }
                    return validatePaint(true);
                case "image":
                    if (outOfRange(x) || outOfRange(y)) {
                        return "坐标超出范围";
                    }
                    if (width <= 0 || height <= 0 || width > MAX_COORD || height > MAX_COORD) {
                        return "宽高必须在 1.." + MAX_COORD + " 之间";
                    }
                    if (href == null || href.length() > MAX_HREF_LENGTH) {
                        return "图片地址过长（最多 " + MAX_HREF_LENGTH + " 字符）";
                    }
                    for (int i = 0; i < href.length(); i++) {
                        final char c = href.charAt(i);
                        if (c < 0x20 || c == 0x7f) {
                            return "图片地址不能包含控制字符";
                        }
                    }
                    if (scale == null || scale.length() > 32) {
                        return "缩放参数过长";
                    }
                    return null;
                default:
                    return "未知图形类型：" + kind;
            }
        }

        private String validateStroke() {
            final String colorError = validateColor(stroke, "描边色");
            if (colorError != null) {
                return colorError;
            }
            if (strokeWidth < 0 || strokeWidth > 1000) {
                return "线宽必须在 0..1000 之间";
            }
            return null;
        }

        private String validatePaint(boolean fillAllowed) {
            final String strokeError = validateStroke();
            if (strokeError != null) {
                return strokeError;
            }
            if (fillAllowed) {
                return validateColor(fill, "填充色");
            }
            return null;
        }

        private String validateColor(String value, String label) {
            if (value == null) {
                return label + "不能为空";
            }
            if ("none".equals(value)) {
                return null;
            }
            if (!value.matches("#[0-9a-fA-F]{6}")) {
                return label + "格式应为 #RRGGBB 或 none";
            }
            return null;
        }

        private String validatePoints(String raw, int minPoints) {
            if (raw == null) {
                return "顶点列表不能为空";
            }
            final String trimmed = raw.trim();
            if (trimmed.isEmpty()) {
                return "顶点列表不能为空";
            }
            final String[] tokens = trimmed.split("[ ,\\n\\r\\t]+");
            if (tokens.length % 2 != 0) {
                return "顶点坐标必须成对出现 x,y";
            }
            if (tokens.length / 2 < minPoints) {
                return "至少需要 " + minPoints + " 个顶点";
            }
            for (final String token : tokens) {
                try {
                    final int value = Integer.parseInt(token);
                    if (outOfRange(value)) {
                        return "顶点坐标超出范围";
                    }
                } catch (NumberFormatException error) {
                    return "顶点坐标必须为整数：" + token;
                }
            }
            return null;
        }

        private boolean outOfRange(int value) {
            return value < -MAX_COORD || value > MAX_COORD;
        }

        private static String validatePathData(String raw) {
            if (raw == null) {
                return "路径 d 不能为空";
            }
            final String trimmed = raw.trim();
            if (trimmed.isEmpty()) {
                return "路径 d 不能为空";
            }
            if (trimmed.length() > MAX_PATH_LENGTH) {
                return "路径 d 过长（最多 " + MAX_PATH_LENGTH + " 字符）";
            }
            if (!trimmed.matches("[MmLlHhVvQqCcSsTtZz0-9eE+\\-.,\\s]+")) {
                return "路径 d 含不支持的字符";
            }
            final char first = trimmed.charAt(0);
            if (first != 'M' && first != 'm') {
                return "路径 d 必须以 M 或 m 开头";
            }
            if (!trimmed.matches(".*\\d.*")) {
                return "路径 d 缺少坐标";
            }
            return null;
        }

        private static String sourceLabel(String source) {
            final String trimmed = source.trim();
            if (trimmed.startsWith("data:")) {
                return "data:";
            }
            final int slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
            final String name = slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
            return name.length() > 28 ? name.substring(0, 28) + "…" : name;
        }
    }

    /** Decoded custom appearance shapes for a circuit. */
    public static final class ShapesState {
        public final List<Shape> shapes;
        public final boolean hasAppear;
        public final int unsupportedCount;

        ShapesState(List<Shape> shapes, boolean hasAppear, int unsupportedCount) {
            this.shapes = Collections.unmodifiableList(shapes);
            this.hasAppear = hasAppear;
            this.unsupportedCount = unsupportedCount;
        }
    }

    /** Creates a valid shape with sensible defaults for the given tag. */
    public static Shape defaultShape(String kind) {
        final Shape shape = new Shape(kind);
        switch (shape.kind) {
            case "rect":
                shape.x = 0;
                shape.y = 0;
                shape.width = 80;
                shape.height = 60;
                shape.stroke = "#000000";
                shape.fill = "#ffffff";
                break;
            case "ellipse":
                shape.cx = 40;
                shape.cy = 30;
                shape.rx = 40;
                shape.ry = 30;
                break;
            case "line":
                shape.x1 = 0;
                shape.y1 = 0;
                shape.x2 = 80;
                shape.y2 = 0;
                break;
            case "polyline":
                shape.points = "0,0 40,30 80,0";
                shape.stroke = "#000000";
                shape.fill = "none";
                break;
            case "polygon":
                shape.points = "0,0 80,0 40,60";
                shape.stroke = "#000000";
                shape.fill = "#ffffff";
                break;
            case "text":
                shape.x = 10;
                shape.y = 30;
                shape.text = "Label";
                shape.fill = "#000000";
                break;
            case "circ-anchor":
                shape.x = 40;
                shape.y = 30;
                shape.facing = "east";
                break;
            case "circ-port":
                shape.x = 0;
                shape.y = 0;
                shape.dir = "in";
                shape.pin = "0,0";
                break;
            case "path":
                shape.path = "M0,0 Q40,30 80,0";
                shape.stroke = "#000000";
                shape.fill = "none";
                break;
            case "curve":
                shape.x1 = 0;
                shape.y1 = 0;
                shape.controlX = 40;
                shape.controlY = 30;
                shape.x2 = 80;
                shape.y2 = 0;
                shape.stroke = "#000000";
                shape.fill = "none";
                break;
            case "image":
                shape.x = 0;
                shape.y = 0;
                shape.width = 60;
                shape.height = 60;
                shape.href = "";
                shape.scale = "fit";
                break;
            default:
                break;
        }
        return shape;
    }

    /** Parses custom shapes from the circuit's first {@code <appear>} element. */
    public static ShapesState readShapes(CircProject.Circuit circuit) {
        Objects.requireNonNull(circuit, "circuit");
        final var shapes = new ArrayList<Shape>();
        boolean hasAppear = false;
        int unsupported = 0;
        for (final var node : circuit.extraChildren()) {
            if (node.kind() != CircProject.XmlNode.Kind.ELEMENT
                    || !"appear".equals(node.name())) {
                continue;
            }
            hasAppear = true;
            for (final var child : node.children()) {
                if (child.kind() == CircProject.XmlNode.Kind.TEXT) {
                    if (child.text() != null && child.text().trim().isEmpty()) {
                        continue;
                    }
                }
                if (child.kind() != CircProject.XmlNode.Kind.ELEMENT) {
                    final Shape preserved = new Shape(SHAPE_UNKNOWN);
                    preserved.unknown = true;
                    preserved.unknownTag = child.kind() == CircProject.XmlNode.Kind.COMMENT
                            ? "#comment" : "#" + child.kind().name().toLowerCase(
                                    java.util.Locale.ROOT);
                    preserved.sourceNode = child;
                    shapes.add(preserved);
                    unsupported++;
                    continue;
                }
                final Shape parsed = parseShapeNode(child);
                if (parsed.unknown) {
                    unsupported++;
                }
                shapes.add(parsed);
            }
            break;
        }
        return new ShapesState(shapes, hasAppear, unsupported);
    }

    /** Returns the preserve-able raw XML text of a shape (for previews/diagnostics). */
    public static String describeRawNode(CircProject.XmlNode node) {
        if (node == null) {
            return "";
        }
        final var out = new StringBuilder();
        appendRawNode(node, out);
        return out.toString();
    }

    private static void appendRawNode(CircProject.XmlNode node, StringBuilder out) {
        switch (node.kind()) {
            case ELEMENT -> {
                out.append('<').append(node.name());
                for (final var entry : node.attributes().entrySet()) {
                    out.append(' ').append(entry.getKey()).append("=\"")
                            .append(escapeAttr(entry.getValue())).append('"');
                }
                if (node.children().isEmpty()) {
                    out.append("/>");
                    return;
                }
                out.append('>');
                for (final var child : node.children()) {
                    appendRawNode(child, out);
                }
                out.append("</").append(node.name()).append('>');
            }
            case TEXT -> out.append(escapeText(node.text()));
            case COMMENT -> out.append("<!--").append(node.text()).append("-->");
            case CDATA -> out.append("<![CDATA[").append(node.text()).append("]]>");
        }
    }

    private static String escapeAttr(String value) {
        return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\"", "&quot;").replace("'", "&apos;");
    }

    private static String escapeText(String value) {
        return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;");
    }

    private static Shape parseShapeNode(CircProject.XmlNode node) {
        final String tag = node.name();
        final Shape shape = new Shape(tag);
        final Map<String, String> attrs = node.attributes();
        final Set<String> consumed = new HashSet<>();
        try {
            switch (tag) {
                case "rect":
                    shape.x = requireInt(attrs, consumed, "x");
                    shape.y = requireInt(attrs, consumed, "y");
                    shape.width = requireInt(attrs, consumed, "width");
                    shape.height = requireInt(attrs, consumed, "height");
                    shape.cornerRadius = optionalInt(attrs, consumed, "rx", -1);
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "ellipse":
                    shape.cx = requireInt(attrs, consumed, "cx");
                    shape.cy = requireInt(attrs, consumed, "cy");
                    shape.rx = requireInt(attrs, consumed, "rx");
                    shape.ry = requireInt(attrs, consumed, "ry");
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "line":
                    shape.x1 = requireInt(attrs, consumed, "x1");
                    shape.y1 = requireInt(attrs, consumed, "y1");
                    shape.x2 = requireInt(attrs, consumed, "x2");
                    shape.y2 = requireInt(attrs, consumed, "y2");
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "polyline":
                case "polygon":
                    if (!attrs.containsKey("points")) {
                        throw new IllegalArgumentException("missing points");
                    }
                    consumed.add("points");
                    shape.points = attrs.get("points");
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "text":
                    shape.x = requireInt(attrs, consumed, "x");
                    shape.y = requireInt(attrs, consumed, "y");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    consumed.add("stroke");
                    consumed.add("stroke-width");
                    consumed.add("stroke-opacity");
                    consumed.add("fill-opacity");
                    shape.fontFamily = optionalString(attrs, consumed, "font-family", "SansSerif");
                    shape.fontSize = optionalInt(attrs, consumed, "font-size", 12);
                    shape.fontStyle = optionalString(attrs, consumed, "font-style", "plain");
                    shape.fontWeight = optionalString(attrs, consumed, "font-weight", "plain");
                    shape.textAnchor = optionalString(attrs, consumed, "text-anchor", "start");
                    final var text = new StringBuilder();
                    for (final var child : node.children()) {
                        if (child.kind() == CircProject.XmlNode.Kind.TEXT
                                || child.kind() == CircProject.XmlNode.Kind.CDATA) {
                            text.append(child.text());
                        }
                    }
                    shape.text = text.toString();
                    break;
                case "circ-anchor":
                case "circ-origin":
                    consumed.add("width");
                    consumed.add("height");
                    if (attrs.containsKey("width") && attrs.containsKey("height")) {
                        final int px = requireInt(attrs, consumed, "x");
                        final int py = requireInt(attrs, consumed, "y");
                        final int w = requireInt(attrs, consumed, "width");
                        final int h = requireInt(attrs, consumed, "height");
                        shape.x = (int) Math.round(px + w / 2.0);
                        shape.y = (int) Math.round(py + h / 2.0);
                    } else {
                        shape.x = requireInt(attrs, consumed, "x");
                        shape.y = requireInt(attrs, consumed, "y");
                    }
                    shape.facing = optionalString(attrs, consumed, "facing", "east");
                    shape.kind = "circ-anchor";
                    break;
                case "circ-port":
                    consumed.add("width");
                    consumed.add("height");
                    if (attrs.containsKey("width") && attrs.containsKey("height")) {
                        final int px = requireInt(attrs, consumed, "x");
                        final int py = requireInt(attrs, consumed, "y");
                        final int w = requireInt(attrs, consumed, "width");
                        final int h = requireInt(attrs, consumed, "height");
                        shape.x = (int) Math.round(px + w / 2.0);
                        shape.y = (int) Math.round(py + h / 2.0);
                    } else {
                        shape.x = requireInt(attrs, consumed, "x");
                        shape.y = requireInt(attrs, consumed, "y");
                    }
                    shape.dir = optionalString(attrs, consumed, "dir", "in");
                    if (!attrs.containsKey("pin")) {
                        throw new IllegalArgumentException("missing pin");
                    }
                    consumed.add("pin");
                    shape.pin = attrs.get("pin");
                    break;
                case "path":
                    if (!attrs.containsKey("d")) {
                        throw new IllegalArgumentException("missing d");
                    }
                    consumed.add("d");
                    shape.path = attrs.get("d");
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "curve":
                    shape.x1 = requireInt(attrs, consumed, "x1");
                    shape.y1 = requireInt(attrs, consumed, "y1");
                    shape.x2 = requireInt(attrs, consumed, "x2");
                    shape.y2 = requireInt(attrs, consumed, "y2");
                    if (attrs.containsKey("cx") && attrs.containsKey("cy")) {
                        shape.controlX = requireInt(attrs, consumed, "cx");
                        shape.controlY = requireInt(attrs, consumed, "cy");
                    } else if (attrs.containsKey("controlX")
                            && attrs.containsKey("controlY")) {
                        shape.controlX = requireInt(attrs, consumed, "controlX");
                        shape.controlY = requireInt(attrs, consumed, "controlY");
                    } else if (attrs.containsKey("control-x")
                            && attrs.containsKey("control-y")) {
                        shape.controlX = requireInt(attrs, consumed, "control-x");
                        shape.controlY = requireInt(attrs, consumed, "control-y");
                    } else {
                        throw new IllegalArgumentException("missing control point");
                    }
                    shape.stroke = readColor(attrs, consumed, "stroke", "none");
                    shape.fill = readColor(attrs, consumed, "fill", "#000000");
                    shape.strokeWidth = optionalInt(attrs, consumed, "stroke-width", 1);
                    break;
                case "image":
                    shape.x = requireInt(attrs, consumed, "x");
                    shape.y = requireInt(attrs, consumed, "y");
                    shape.width = requireInt(attrs, consumed, "width");
                    shape.height = requireInt(attrs, consumed, "height");
                    shape.scale = optionalString(attrs, consumed, "scale", "");
                    if (attrs.containsKey("href")) {
                        consumed.add("href");
                        shape.hrefAttribute = "href";
                        shape.href = attrs.get("href");
                    } else if (attrs.containsKey("xlink:href")) {
                        consumed.add("xlink:href");
                        shape.hrefAttribute = "xlink:href";
                        shape.href = attrs.get("xlink:href");
                    } else {
                        shape.hrefAttribute = "href";
                        shape.href = "";
                    }
                    break;
                default:
                    return unknownShape(node);
            }
            for (final var entry : attrs.entrySet()) {
                if (!consumed.contains(entry.getKey())) {
                    shape.extraAttributes.put(entry.getKey(), entry.getValue());
                }
            }
            final String error = shape.validate();
            if (error != null) {
                return unknownShape(node);
            }
            return shape;
        } catch (RuntimeException error) {
            return unknownShape(node);
        }
    }

    private static Shape unknownShape(CircProject.XmlNode node) {
        final Shape shape = new Shape(SHAPE_UNKNOWN);
        shape.unknown = true;
        shape.unknownTag = node.name() == null ? "" : node.name();
        shape.sourceNode = node;
        return shape;
    }

    private static int requireInt(Map<String, String> attrs, Set<String> consumed, String key) {
        if (!attrs.containsKey(key)) {
            throw new IllegalArgumentException("missing " + key);
        }
        consumed.add(key);
        return Integer.parseInt(attrs.get(key).trim());
    }

    private static int optionalInt(Map<String, String> attrs, Set<String> consumed, String key,
            int fallback) {
        if (!attrs.containsKey(key)) {
            return fallback;
        }
        consumed.add(key);
        final String raw = attrs.get(key).trim();
        if (raw.isEmpty()) {
            return fallback;
        }
        return Integer.parseInt(raw);
    }

    private static String optionalString(Map<String, String> attrs, Set<String> consumed,
            String key, String fallback) {
        if (!attrs.containsKey(key)) {
            return fallback;
        }
        consumed.add(key);
        final String raw = attrs.get(key);
        return raw == null || raw.isEmpty() ? fallback : raw;
    }

    private static String readColor(Map<String, String> attrs, Set<String> consumed, String key,
            String fallback) {
        if (!attrs.containsKey(key)) {
            return fallback;
        }
        consumed.add(key);
        final String raw = attrs.get(key).trim();
        if (raw.isEmpty()) {
            return fallback;
        }
        return "none".equalsIgnoreCase(raw) ? "none" : raw;
    }

    /**
     * Replaces the circuit's custom appearance shapes. An empty list removes the
     * {@code <appear>} element. Existing appear attributes and unsupported child
     * nodes are preserved; unknown attributes on supported shapes are kept.
     */
    public static CircProject withShapes(CircProject project, String circuitName,
            List<Shape> shapes) {
        Objects.requireNonNull(project, "project");
        Objects.requireNonNull(circuitName, "circuitName");
        Objects.requireNonNull(shapes, "shapes");
        final var circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        final var appearAttrs = new LinkedHashMap<String, String>();
        for (final var node : circuit.extraChildren()) {
            if (node.kind() == CircProject.XmlNode.Kind.ELEMENT
                    && "appear".equals(node.name())) {
                appearAttrs.putAll(node.attributes());
                break;
            }
        }
        CircProject.XmlNode appearNode = null;
        if (!shapes.isEmpty()) {
            final var children = new ArrayList<CircProject.XmlNode>();
            int index = 0;
            for (final Shape shape : shapes) {
                Objects.requireNonNull(shape, "shape");
                final String error = shape.validate();
                if (error != null) {
                    throw new IllegalArgumentException(
                            "shape " + (index + 1) + ": " + error);
                }
                children.add(serializeShape(shape));
                index++;
            }
            appearNode = CircProject.XmlNode.element("appear", appearAttrs, children);
        }
        return rewriteAppearanceNode(project, circuitName, appearNode,
                new LinkedHashMap<>(), List.of());
    }

    private static CircProject.XmlNode serializeShape(Shape shape) {
        if (shape.unknown) {
            if (shape.sourceNode == null) {
                throw new IllegalArgumentException("unknown shape missing source node");
            }
            return shape.sourceNode;
        }
        final var attrs = new LinkedHashMap<String, String>();
        switch (shape.kind) {
            case "rect":
                attrs.put("x", String.valueOf(shape.x));
                attrs.put("y", String.valueOf(shape.y));
                attrs.put("width", String.valueOf(shape.width));
                attrs.put("height", String.valueOf(shape.height));
                if (shape.cornerRadius >= 0) {
                    attrs.put("rx", String.valueOf(shape.cornerRadius));
                }
                putPaint(attrs, shape);
                break;
            case "ellipse":
                attrs.put("cx", String.valueOf(shape.cx));
                attrs.put("cy", String.valueOf(shape.cy));
                attrs.put("rx", String.valueOf(shape.rx));
                attrs.put("ry", String.valueOf(shape.ry));
                putPaint(attrs, shape);
                break;
            case "line":
                attrs.put("x1", String.valueOf(shape.x1));
                attrs.put("y1", String.valueOf(shape.y1));
                attrs.put("x2", String.valueOf(shape.x2));
                attrs.put("y2", String.valueOf(shape.y2));
                putPaint(attrs, shape);
                break;
            case "polyline":
            case "polygon":
                attrs.put("points", shape.points);
                putPaint(attrs, shape);
                break;
            case "text":
                attrs.put("x", String.valueOf(shape.x));
                attrs.put("y", String.valueOf(shape.y));
                attrs.put("fill", shape.fill);
                attrs.put("font-family", shape.fontFamily);
                attrs.put("font-size", String.valueOf(shape.fontSize));
                attrs.put("font-style", shape.fontStyle);
                attrs.put("font-weight", shape.fontWeight);
                attrs.put("text-anchor", shape.textAnchor);
                break;
            case "circ-anchor":
                attrs.put("x", String.valueOf(shape.x));
                attrs.put("y", String.valueOf(shape.y));
                attrs.put("facing", shape.facing);
                break;
            case "circ-port":
                attrs.put("x", String.valueOf(shape.x));
                attrs.put("y", String.valueOf(shape.y));
                attrs.put("dir", shape.dir);
                attrs.put("pin", shape.pin);
                break;
            case "path":
                attrs.put("d", shape.path);
                putPaint(attrs, shape);
                break;
            case "curve": {
                final String d = "M" + shape.x1 + "," + shape.y1 + " Q"
                        + shape.controlX + "," + shape.controlY + " " + shape.x2 + "," + shape.y2;
                attrs.put("d", d);
                putPaint(attrs, shape);
                return CircProject.XmlNode.element("path", withExtra(attrs, shape), List.of());
            }
            case "image":
                attrs.put("x", String.valueOf(shape.x));
                attrs.put("y", String.valueOf(shape.y));
                attrs.put("width", String.valueOf(shape.width));
                attrs.put("height", String.valueOf(shape.height));
                if (!shape.href.isEmpty()) {
                    final String key = shape.hrefAttribute == null || shape.hrefAttribute.isEmpty()
                            ? "href" : shape.hrefAttribute;
                    attrs.put(key, shape.href);
                }
                if (!shape.scale.isEmpty()) {
                    attrs.put("scale", shape.scale);
                }
                break;
            default:
                throw new IllegalArgumentException("unsupported shape kind: " + shape.kind);
        }
        for (final var entry : shape.extraAttributes.entrySet()) {
            if (!attrs.containsKey(entry.getKey())) {
                attrs.put(entry.getKey(), entry.getValue());
            }
        }
        final var children = new ArrayList<CircProject.XmlNode>();
        if ("text".equals(shape.kind) && !shape.text.isEmpty()) {
            children.add(CircProject.XmlNode.text(shape.text));
        }
        return CircProject.XmlNode.element(shape.kind, attrs, children);
    }

    private static Map<String, String> withExtra(Map<String, String> attrs, Shape shape) {
        for (final var entry : shape.extraAttributes.entrySet()) {
            if (!attrs.containsKey(entry.getKey())) {
                attrs.put(entry.getKey(), entry.getValue());
            }
        }
        return attrs;
    }

    private static void putPaint(Map<String, String> attrs, Shape shape) {
        attrs.put("stroke", shape.stroke);
        attrs.put("fill", shape.fill);
        if (shape.strokeWidth != 1) {
            attrs.put("stroke-width", String.valueOf(shape.strokeWidth));
        }
    }

    private static CircProject rewriteAppearanceNode(CircProject project, String circuitName,
            CircProject.XmlNode replacement, Map<String, String> updates,
            List<String> removals) {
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
            circuits.add(rewriteCircuitWithAppear(circuit, replacement, updates, removals));
        }
        if (!found) {
            throw new IllegalArgumentException("circuit not found: " + circuitName);
        }
        return new CircProject(project.attributes(), project.mainCircuitName(),
                project.libraries(), circuits, project.parts(),
                project.mainExtraAttributes(), project.mainExtraChildren(),
                project.prologueNodes(), project.epilogueNodes());
    }

    private static CircProject.Circuit rewriteCircuitWithAppear(CircProject.Circuit circuit,
            CircProject.XmlNode replacement, Map<String, String> updates, List<String> removals) {
        final var attributes = new LinkedHashMap<>(circuit.attributes());
        for (final String key : removals) {
            attributes.remove(key);
        }
        for (final var entry : updates.entrySet()) {
            attributes.put(entry.getKey(), entry.getValue());
        }
        final var parts = new ArrayList<CircProject.XmlPart>();
        final var present = new HashSet<String>();
        boolean replaced = false;
        for (final var part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.XML && part.node != null
                    && part.node.kind() == CircProject.XmlNode.Kind.ELEMENT
                    && "appear".equals(part.node.name())) {
                if (replacement != null && !replaced) {
                    parts.add(CircProject.XmlPart.xml(replacement));
                    replaced = true;
                }
                continue;
            }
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
        if (replacement != null && !replaced) {
            int insertAt = 0;
            for (int i = 0; i < parts.size(); i++) {
                if (parts.get(i).kind == CircProject.XmlPart.Kind.ATTRIBUTE) {
                    insertAt = i + 1;
                }
            }
            parts.add(insertAt, CircProject.XmlPart.xml(replacement));
        }
        return new CircProject.Circuit(circuit.name(), attributes,
                circuit.extraAttributes(), circuit.components(), circuit.wires(), parts);
    }
}
