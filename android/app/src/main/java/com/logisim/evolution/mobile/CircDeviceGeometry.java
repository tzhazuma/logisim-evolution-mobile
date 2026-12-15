package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.AdvancedIoComponents;
import com.logisim.evolution.mobile.core.ArithmeticComponents;
import com.logisim.evolution.mobile.core.FloatingPointComponents;
import com.logisim.evolution.mobile.core.HdlTclComponents;
import com.logisim.evolution.mobile.core.IoComponents;
import com.logisim.evolution.mobile.core.MemoryComponents;
import com.logisim.evolution.mobile.core.PlexerComponents;
import com.logisim.evolution.mobile.core.SocComponents;
import com.logisim.evolution.mobile.core.TtlCombinationalComponents;
import com.logisim.evolution.mobile.core.TtlSequentialComponents;
import com.logisim.evolution.mobile.core.WiringStateComponents;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Canvas geometry for device families: port anchor offsets, facing transforms and body bounds.
 * Port offsets mirror the upstream factories (and CircSimulationMapper) so wire endpoints,
 * hit testing and drawn port stubs agree.
 */
public final class CircDeviceGeometry {

    public static final class Port {
        public final double dx;
        public final double dy;
        public final int width;
        public final boolean output;
        public final boolean clock;
        public final String label;

        Port(double dx, double dy, int width, boolean output, boolean clock, String label) {
            this.dx = dx;
            this.dy = dy;
            this.width = width;
            this.output = output;
            this.clock = clock;
            this.label = label == null ? "" : label;
        }
    }

    public static final class Geometry {
        public final String family;
        public final String facing;
        public final double bodyMinX;
        public final double bodyMaxX;
        public final double bodyMinY;
        public final double bodyMaxY;
        public final double left;
        public final double top;
        public final double right;
        public final double bottom;
        public final List<Port> ports;
        public final String shapeText;
        public final String valueText;
        public final int inputs;
        public final int size;
        public final boolean negateOutput;
        public final boolean outputPin;
        public final boolean inout;

        Geometry(String family, String facing, double bodyMinX, double bodyMaxX,
                double bodyMinY, double bodyMaxY, List<Port> ports, String shapeText,
                String valueText, int inputs, int size, boolean negateOutput,
                boolean outputPin, boolean inout) {
            this.family = family;
            this.facing = facing;
            this.bodyMinX = bodyMinX;
            this.bodyMaxX = bodyMaxX;
            this.bodyMinY = bodyMinY;
            this.bodyMaxY = bodyMaxY;
            this.ports = Collections.unmodifiableList(new ArrayList<>(ports));
            this.shapeText = shapeText == null ? "" : shapeText;
            this.valueText = valueText == null ? "" : valueText;
            this.inputs = inputs;
            this.size = size;
            this.negateOutput = negateOutput;
            this.outputPin = outputPin;
            this.inout = inout;
            // World-aligned AABB around the rotated body and all port anchor offsets.
            double l = Double.MAX_VALUE;
            double t = Double.MAX_VALUE;
            double r = -Double.MAX_VALUE;
            double b = -Double.MAX_VALUE;
            final double[][] corners = {
                    {bodyMinX, bodyMinY}, {bodyMaxX, bodyMinY},
                    {bodyMaxX, bodyMaxY}, {bodyMinX, bodyMaxY}};
            for (final double[] c : corners) {
                final double[] p = rotate(c[0], c[1], facing);
                l = Math.min(l, p[0]);
                r = Math.max(r, p[0]);
                t = Math.min(t, p[1]);
                b = Math.max(b, p[1]);
            }
            for (final Port port : this.ports) {
                l = Math.min(l, port.dx);
                r = Math.max(r, port.dx);
                t = Math.min(t, port.dy);
                b = Math.max(b, port.dy);
            }
            this.left = l;
            this.top = t;
            this.right = r;
            this.bottom = b;
        }
    }

    private static final int CACHE_LIMIT = 512;
    private static final Map<String, Geometry> CACHE = new LinkedHashMap<String, Geometry>(64,
            0.75f, true) {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, Geometry> eldest) {
            return size() > CACHE_LIMIT;
        }
    };

    private CircDeviceGeometry() {
    }

    public static Geometry forComponent(String name, Map<String, String> attributes,
            String facingOverride, boolean outputPinOverride) {
        final String compName = name == null ? "" : name;
        final String key = compName + "\u0001" + (facingOverride == null ? "" : facingOverride)
                + "\u0001" + outputPinOverride + "\u0001" + attrsKey(attributes);
        Geometry cached;
        synchronized (CACHE) {
            cached = CACHE.get(key);
        }
        if (cached != null) {
            return cached;
        }
        final Geometry geo = build(compName, attributes == null ? Map.of() : attributes,
                facingOverride, outputPinOverride);
        synchronized (CACHE) {
            CACHE.put(key, geo);
        }
        return geo;
    }

    private static String attrsKey(Map<String, String> attributes) {
        if (attributes == null || attributes.isEmpty()) {
            return "";
        }
        final StringBuilder sb = new StringBuilder();
        for (final var e : attributes.entrySet()) {
            final String k = e.getKey();
            // Skip bulky memory contents; they do not affect geometry.
            if ("contents".equalsIgnoreCase(k) || "table".equalsIgnoreCase(k)) {
                continue;
            }
            sb.append(k).append('=').append(e.getValue()).append(';');
        }
        return sb.toString();
    }

    private static Geometry build(String name, Map<String, String> attrs,
            String facingOverride, boolean outputPinOverride) {
        final String key = alnumLower(name);
        final String facing = normalizeFacing(facingOverride != null ? facingOverride
                : attr(attrs, "facing", defaultFacing(key)));
        final List<Port> ports = new ArrayList<>();
        switch (key) {
            case "pin":
                return buildPin(facing, attrs, outputPinOverride);
            case "probe":
                return buildProbe(attrs);
            case "notgate":
                return buildNot(facing, attrs);
            case "buffer":
                return buildBuffer(facing, attrs, false);
            case "controlledbuffer":
                return buildBuffer(facing, attrs, true);
            case "controlledinverter":
                return buildControlledInverter(facing, attrs);
            case "andgate":
                return buildGate(familyGate("and", name), facing, attrs, 0, false, false);
            case "nandgate":
                return buildGate(familyGate("and", name), facing, attrs, 0, true, false);
            case "orgate":
                return buildGate(familyGate("or", name), facing, attrs, 0, false, false);
            case "norgate":
                return buildGate(familyGate("or", name), facing, attrs, 0, true, false);
            case "xorgate":
                return buildGate("gate:xor", facing, attrs, 10, false, true);
            case "xnorgate":
                return buildGate("gate:xor", facing, attrs, 20, true, true);
            case "oddparity":
                return buildGate("gate:xor", facing, attrs, 10, false, false);
            case "evenparity":
                return buildGate("gate:xor", facing, attrs, 20, true, false);
            case "multiplexer":
                return buildMux(facing, attrs, false);
            case "demultiplexer":
                return buildMux(facing, attrs, true);
            case "decoder":
                return buildDecoder(facing, attrs);
            case "priorityencoder":
            case "bitselector":
                return buildExtendedPlexer(name, facing, attrs);
            case "adder":
                return buildAdder(facing, attrs, false);
            case "subtractor":
                return buildAdder(facing, attrs, true);
            case "multiplier":
            case "divider":
            case "negator":
            case "exponentiator":
            case "squareroot":
            case "absolute":
            case "comparator":
            case "minimumandmaximum":
            case "shifter":
            case "bitadder":
            case "bitfinder":
                return buildArithmetic(name, attrs);
            case "dflipflop":
            case "tflipflop":
            case "jkflipflop":
            case "srflipflop":
            case "register":
            case "counter":
            case "shiftregister":
            case "randomgenerator":
            case "ram":
            case "rom":
            case "dualportram":
                return buildMemory(name, attrs);
            case "splitter":
                return buildSplitter(facing, attrs);
            case "power":
                return buildPower(facing);
            case "ground":
                return buildGround(facing);
            case "constant":
                return buildConstant(facing, attrs);
            case "tunnel":
                return buildTunnel(facing, attrs);
            case "clock":
            case "por":
            case "poweronreset":
            case "transistor":
            case "transmissiongate":
            case "donotconnect":
            case "noconnect":
            case "donotconnectcomponent":
                return buildWiringState(name, facing, attrs);
            case "pullresistor":
                return simple("pull", facing, -10, 10, -10, 10,
                        List.of(new Port(0, 0, 1, false, false, "")), "", attr(attrs, "label", ""));
            case "bitextender":
                return buildBitExtender(facing, attrs);
            case "led":
            case "ledbar":
            case "rgbled":
            case "twopinled":
            case "2pinled":
            case "button":
            case "dipswitch":
            case "joystick":
            case "keyboard":
            case "7segmentdisplay":
            case "sevensegment":
            case "sevensegmentdisplay":
            case "hexdigitdisplay":
            case "hexdigit":
            case "switch":
            case "buzzer":
            case "slider":
            case "twowayswitch":
                return buildIo(name, attrs);
            default: {
                final Geometry extended = buildExtended(name, key, facing, attrs);
                return extended != null ? extended : buildFallback(facing, attrs);
            }
        }
    }

    private static String familyGate(String base, String name) {
        return "gate:" + base;
    }

    private static String defaultFacing(String key) {
        if ("pin".equals(key) || "constant".equals(key) || key.startsWith("gate")
                || key.endsWith("gate") || "buffer".equals(key) || "multiplexer".equals(key)
                || "demultiplexer".equals(key) || "decoder".equals(key)
                || "splitter".equals(key) || "adder".equals(key) || "subtractor".equals(key)
                || "bitextender".equals(key)) {
            return "east";
        }
        return "east";
    }

    private static String normalizeFacing(String raw) {
        final String v = raw == null ? "east" : raw.trim().toLowerCase(Locale.ROOT);
        return switch (v) {
            case "west", "north", "south" -> v;
            default -> "east";
        };
    }

    static double[] rotate(double x, double y, String facing) {
        return switch (facing) {
            case "west" -> new double[] {-x, -y};
            case "north" -> new double[] {y, -x};
            case "south" -> new double[] {-y, x};
            default -> new double[] {x, y};
        };
    }

    private static String rawAttr(Map<String, String> attrs, String name) {
        final String direct = attrs.get(name);
        if (direct != null) {
            return direct;
        }
        for (final Map.Entry<String, String> entry : attrs.entrySet()) {
            if (entry.getKey() != null && entry.getKey().equalsIgnoreCase(name)) {
                return entry.getValue();
            }
        }
        return null;
    }

    private static String attr(Map<String, String> attrs, String name, String fallback) {
        final String direct = rawAttr(attrs, name);
        return direct == null ? fallback : direct;
    }

    private static int intAttr(Map<String, String> attrs, String name, int fallback) {
        final String raw = rawAttr(attrs, name);
        if (raw == null) {
            return fallback;
        }
        try {
            return Integer.parseInt(raw.trim());
        } catch (NumberFormatException ignored) {
            return fallback;
        }
    }

    private static boolean boolAttr(Map<String, String> attrs, String name, boolean fallback) {
        final String raw = rawAttr(attrs, name);
        if (raw == null) {
            return fallback;
        }
        final String v = raw.trim().toLowerCase(Locale.ROOT);
        if (v.equals("true") || v.equals("1") || v.equals("yes")) {
            return true;
        }
        if (v.equals("false") || v.equals("0") || v.equals("no")) {
            return false;
        }
        return fallback;
    }

    static String alnumLower(String raw) {
        if (raw == null) {
            return "";
        }
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                sb.append(Character.toLowerCase(c));
            }
        }
        return sb.toString();
    }

    private static int parseSize(String raw, int fallback, int narrow, int wide) {
        if (raw == null) {
            return fallback;
        }
        final String v = raw.trim().toLowerCase(Locale.ROOT);
        switch (v) {
            case "narrow" -> {
                return narrow;
            }
            case "wide" -> {
                return wide;
            }
            case "normal" -> {
                return fallback;
            }
            default -> {
                try {
                    final int n = Integer.parseInt(v);
                    return n > 0 ? n : fallback;
                } catch (NumberFormatException ignored) {
                    return fallback;
                }
            }
        }
    }

    private static Geometry simple(String family, String facing, double minX, double maxX,
            double minY, double maxY, List<Port> ports, String shapeText, String valueText) {
        return new Geometry(family, facing, minX, maxX, minY, maxY, ports, shapeText, valueText,
                0, 0, false, false, false);
    }

    // ----- Wiring basic components -------------------------------------------------------------

    private static Geometry buildPin(String facing, Map<String, String> attrs,
            boolean outputPinOverride) {
        final double halfW;
        final double halfH;
        if ("west".equals(facing) || "east".equals(facing)) {
            halfW = 44;
            halfH = 20;
        } else {
            halfW = 20;
            halfH = 44;
        }
        final boolean output = outputPinOverride || boolAttr(attrs, "output", false)
                || "output".equalsIgnoreCase(attr(attrs, "type", "input"));
        final double minX;
        final double maxX;
        final double minY;
        final double maxY;
        switch (facing) {
            case "west" -> {
                minX = 0;
                maxX = 44;
                minY = -20;
                maxY = 20;
            }
            case "north" -> {
                minX = -20;
                maxX = 20;
                minY = 0;
                maxY = 44;
            }
            case "south" -> {
                minX = -20;
                maxX = 20;
                minY = -44;
                maxY = 0;
            }
            default -> {
                minX = -44;
                maxX = 0;
                minY = -20;
                maxY = 20;
            }
        }
        return new Geometry("pin", facing, minX, maxX, minY, maxY,
                List.of(new Port(0, 0, intAttr(attrs, "width", 1), output, false, "")),
                attr(attrs, "label", ""), attr(attrs, "label", ""),
                0, 0, false, output, false);
    }

    private static Geometry buildProbe(Map<String, String> attrs) {
        return new Geometry("probe", "east", 10, 42, -16, 16,
                List.of(new Port(0, 0, intAttr(attrs, "width", 1), false, false, "")),
                attr(attrs, "label", ""), attr(attrs, "label", ""),
                0, 0, false, false, false);
    }

    // ----- Gates (port formulas mirror upstream AbstractGate.getInputOffset) -------------------

    private static int[] gateInputOffset(String facing, int inputs, int size, int axisLength,
            int index, boolean negated) {
        final int skipStart;
        final int skipDist;
        final int skipLowerEven;
        if (inputs <= 3) {
            if (size < 40) {
                skipStart = -5;
                skipDist = 10;
                skipLowerEven = 10;
            } else if (size < 60 || inputs <= 2) {
                skipStart = -10;
                skipDist = 20;
                skipLowerEven = 20;
            } else {
                skipStart = -15;
                skipDist = 30;
                skipLowerEven = 30;
            }
        } else if (inputs == 4 && size >= 60) {
            skipStart = -5;
            skipDist = 20;
            skipLowerEven = 0;
        } else {
            skipStart = -5;
            skipDist = 10;
            skipLowerEven = 10;
        }
        int dy;
        if ((inputs & 1) == 1) {
            dy = skipStart * (inputs - 1) + skipDist * index;
        } else {
            dy = skipStart * inputs + skipDist * index;
            if (index >= inputs / 2) {
                dy += skipLowerEven;
            }
            if (inputs == 4 && size >= 60) {
                dy -= 10;
            }
        }
        final int dx = axisLength + (negated ? 10 : 0);
        return switch (facing) {
            case "north" -> new int[] {dy, dx};
            case "south" -> new int[] {dy, -dx};
            case "west" -> new int[] {dx, dy};
            default -> new int[] {-dx, dy};
        };
    }

    private static Geometry buildNot(String facing, Map<String, String> attrs) {
        final int size = parseSize(attrs.get("size"), 30, 20, 30);
        final int dx = size == 20 ? 20 : 30;
        final double[] in = translate(facing, 0, 0, dx);
        final int width = intAttr(attrs, "width", 1);
        final List<Port> ports = List.of(
                new Port(0, 0, width, true, false, "out"),
                new Port(in[0], in[1], width, false, false, "in"));
        final double halfH = Math.max(16, size * 0.55);
        return new Geometry("gate:not", facing, -size, 0, -halfH, halfH, ports,
                attr(attrs, "label", ""), "", 1, size, true, false, false);
    }

    private static Geometry buildBuffer(String facing, Map<String, String> attrs,
            boolean controlled) {
        final int width = intAttr(attrs, "width", 1);
        final double[] in = translate(facing, 0, 0, -20);
        final List<Port> ports = new ArrayList<>();
        ports.add(new Port(0, 0, width, true, false, "out"));
        ports.add(new Port(in[0], in[1], width, false, false, "in"));
        if (controlled) {
            final boolean left = "left".equalsIgnoreCase(attr(attrs, "control", "right").trim());
            final double[] ctrl = translate(reverseFacing(facing), 0, 0, 10,
                    left ? 10 : -10);
            ports.add(new Port(ctrl[0], ctrl[1], 1, false, false, "ctrl"));
        }
        final boolean inv = false;
        return new Geometry(controlled ? "gate:controlledbuffer" : "gate:buffer", facing,
                -20, 0, -18, 18, ports, attr(attrs, "label", ""), "",
                1, 20, inv, false, false);
    }

    private static Geometry buildControlledInverter(String facing, Map<String, String> attrs) {
        final int size = parseSize(attrs.get("size"), 30, 20, 30);
        final int d = size == 20 ? 0 : 10;
        final int width = intAttr(attrs, "width", 1);
        final boolean left = "left".equalsIgnoreCase(attr(attrs, "control", "right").trim());
        final String reverse = reverseFacing(facing);
        final double[] in = translate(reverse, 0, 0, 20 + d);
        final double[] ctrl = translate(reverse, 0, 0, 10 + d, left ? 10 : -10);
        final List<Port> ports = List.of(
                new Port(0, 0, width, true, false, "out"),
                new Port(in[0], in[1], width, false, false, "in"),
                new Port(ctrl[0], ctrl[1], 1, false, false, "ctrl"));
        return new Geometry("gate:inverter", facing, -size, 0, -18, 18, ports,
                attr(attrs, "label", ""), "", 1, size, true, false, false);
    }

    private static Geometry buildGate(String family, String facing, Map<String, String> attrs,
            int bonus, boolean negateOutput, boolean xorShape) {
        final int inputs = Math.max(2, Math.min(64, intAttr(attrs, "inputs", 2)));
        final int size = parseSize(attrs.get("size"), 50, 30, 70);
        final int negateOutputWidth = negateOutput ? 10 : 0;
        final int axisLength = size + bonus + negateOutputWidth;
        final int width = intAttr(attrs, "width", 1);
        final List<Port> ports = new ArrayList<>();
        ports.add(new Port(0, 0, width, true, false, "out"));
        int maxAbsY = size / 2;
        for (int i = 0; i < inputs; i++) {
            final boolean neg = boolAttr(attrs, "negate" + i, false);
            final int[] off = gateInputOffset(facing, inputs, size, axisLength, i, neg);
            ports.add(new Port(off[0], off[1], width, false, false, "in" + i));
            maxAbsY = Math.max(maxAbsY, Math.abs(off[1]));
        }
        final double bodyMin = -axisLength - (negateOutput ? 0 : 0);
        final double halfH = Math.max(size / 2.0, maxAbsY - 4);
        final String symbol = negateOutput ? (xorShape ? "XNOR" : family.endsWith("and")
                ? "NAND" : "NOR") : (xorShape ? "XOR" : family.endsWith("and") ? "AND" : "OR");
        return new Geometry(family, facing, bodyMin, 0, -halfH, halfH, ports,
                attr(attrs, "label", ""), symbol, inputs, size, negateOutput, false, false);
    }

    private static double[] translate(String facing, double x, double y, double dist) {
        return switch (facing) {
            case "west" -> new double[] {x - dist, y};
            case "north" -> new double[] {x, y - dist};
            case "south" -> new double[] {x, y + dist};
            default -> new double[] {x + dist, y};
        };
    }

    private static double[] translate(String facing, double x, double y, double dist,
            double right) {
        return switch (facing) {
            case "west" -> new double[] {x - dist, y - right};
            case "north" -> new double[] {x + right, y - dist};
            case "south" -> new double[] {x - right, y + dist};
            default -> new double[] {x + dist, y + right};
        };
    }

    private static String reverseFacing(String facing) {
        return switch (facing) {
            case "west" -> "east";
            case "north" -> "south";
            case "south" -> "north";
            default -> "west";
        };
    }

    // ----- Plexers -----------------------------------------------------------------------------

    private static Geometry buildMux(String facing, Map<String, String> attrs,
            boolean demux) {
        final int dataWidth = intAttr(attrs, "width", 1);
        final int selectBits = Math.max(1, intAttr(attrs, "select", 1));
        final int count = 1 << selectBits;
        final boolean bottomLeft = "bl".equalsIgnoreCase(attr(attrs, "selloc", "bl").trim())
                || "bottomleft".equalsIgnoreCase(attr(attrs, "selloc", "bl").trim());
        final boolean wide = parseSize(attrs.get("size"), 40, 20, 40) >= 40;
        final boolean enable = boolAttr(attrs, "enable", false);
        final int selMult = bottomLeft ? 1 : -1;
        final List<Port> ports = new ArrayList<>();
        int bodyW;
        int bodyH;
        if (!demux) {
            final int inputs = count;
            int dx;
            int ddx;
            int dy;
            int ddy;
            int[] sel;
            if (inputs == 2) {
                final int w = wide ? 30 : 20;
                final int s = wide ? 20 : 10;
                switch (facing) {
                    case "west" -> {
                        ports.add(new Port(w, -10, dataWidth, false, false, "in0"));
                        ports.add(new Port(w, 10, dataWidth, false, false, "in1"));
                        sel = new int[] {s, selMult * 20};
                    }
                    case "north" -> {
                        ports.add(new Port(-10, w, dataWidth, false, false, "in0"));
                        ports.add(new Port(10, w, dataWidth, false, false, "in1"));
                        sel = new int[] {selMult * -20, s};
                    }
                    case "south" -> {
                        ports.add(new Port(-10, -w, dataWidth, false, false, "in0"));
                        ports.add(new Port(10, -w, dataWidth, false, false, "in1"));
                        sel = new int[] {selMult * -20, -s};
                    }
                    default -> {
                        ports.add(new Port(-w, -10, dataWidth, false, false, "in0"));
                        ports.add(new Port(-w, 10, dataWidth, false, false, "in1"));
                        sel = new int[] {-s, selMult * 20};
                    }
                }
            } else {
                final int w = wide ? 40 : 20;
                final int s = wide ? 20 : 10;
                dx = -(inputs / 2) * 10;
                ddx = 10;
                dy = -(inputs / 2) * 10;
                ddy = 10;
                sel = new int[] {0, 0};
                switch (facing) {
                    case "west" -> {
                        dx = w;
                        ddx = 0;
                        sel = new int[] {s, selMult * (dy + 10 * inputs)};
                    }
                    case "north" -> {
                        dy = w;
                        ddy = 0;
                        sel = new int[] {selMult * dx, s};
                    }
                    case "south" -> {
                        dy = -w;
                        ddy = 0;
                        sel = new int[] {selMult * dx, -s};
                    }
                    default -> {
                        dx = -w;
                        ddx = 0;
                        sel = new int[] {-s, selMult * (dy + 10 * inputs)};
                    }
                }
                for (int i = 0; i < inputs; i++) {
                    ports.add(new Port(dx, dy, dataWidth, false, false, "in" + i));
                    dx += ddx;
                    dy += ddy;
                }
            }
            if (!wide && facing != "north" && facing != "south" && bottomLeft && inputs > 2) {
                sel[0] -= 10;
            } else if (!wide && (facing == "north" || facing == "south") && !bottomLeft
                    && inputs > 2) {
                sel[1] -= 10;
            }
            ports.add(new Port(sel[0], sel[1], selectBits, false, false, "sel"));
            if (enable) {
                final double[] en = translate(facing, sel[0], sel[1], 10);
                ports.add(new Port(en[0], en[1], 1, false, false, "en"));
            }
            ports.add(new Port(0, 0, dataWidth, true, false, "out"));
            bodyW = Math.max(30, wide ? 30 : 20);
            bodyH = Math.max(40, inputs * 10 + 10);
        } else {
            final int outputs = count;
            int dx;
            int ddx;
            int dy;
            int ddy;
            int[] sel;
            if (outputs == 2) {
                switch (facing) {
                    case "west" -> {
                        ports.add(new Port(-30, -10, dataWidth, true, false, "out0"));
                        ports.add(new Port(-30, 10, dataWidth, true, false, "out1"));
                        sel = new int[] {-20, selMult * 20};
                    }
                    case "north" -> {
                        ports.add(new Port(-10, -30, dataWidth, true, false, "out0"));
                        ports.add(new Port(10, -30, dataWidth, true, false, "out1"));
                        sel = new int[] {selMult * -20, -20};
                    }
                    case "south" -> {
                        ports.add(new Port(-10, 30, dataWidth, true, false, "out0"));
                        ports.add(new Port(10, 30, dataWidth, true, false, "out1"));
                        sel = new int[] {selMult * -20, 20};
                    }
                    default -> {
                        ports.add(new Port(30, -10, dataWidth, true, false, "out0"));
                        ports.add(new Port(30, 10, dataWidth, true, false, "out1"));
                        sel = new int[] {20, selMult * 20};
                    }
                }
            } else {
                dx = -(outputs / 2) * 10;
                ddx = 10;
                dy = dx;
                ddy = 10;
                sel = new int[] {0, 0};
                switch (facing) {
                    case "west" -> {
                        dx = -40;
                        ddx = 0;
                        sel = new int[] {-20, selMult * (dy + 10 * outputs)};
                    }
                    case "north" -> {
                        dy = -40;
                        ddy = 0;
                        sel = new int[] {selMult * dx, -20};
                    }
                    case "south" -> {
                        dy = 40;
                        ddy = 0;
                        sel = new int[] {selMult * dx, 20};
                    }
                    default -> {
                        dx = 40;
                        ddx = 0;
                        sel = new int[] {20, selMult * (dy + 10 * outputs)};
                    }
                }
                for (int i = 0; i < outputs; i++) {
                    ports.add(new Port(dx, dy, dataWidth, true, false, "out" + i));
                    dx += ddx;
                    dy += ddy;
                }
            }
            ports.add(new Port(sel[0], sel[1], selectBits, false, false, "sel"));
            if (enable) {
                final double[] en = translate(facing, sel[0], sel[1], -10);
                ports.add(new Port(en[0], en[1], 1, false, false, "en"));
            }
            ports.add(new Port(0, 0, dataWidth, false, false, "in0"));
            bodyW = 30;
            bodyH = Math.max(40, outputs * 10 + 10);
        }
        return new Geometry(demux ? "plexer:demux" : "plexer:mux", facing,
                -bodyW, 0, -bodyH / 2.0, bodyH / 2.0, ports,
                attr(attrs, "label", ""), demux ? "DMX" : "MUX",
                count, selectBits, false, false, false);
    }

    private static Geometry buildDecoder(String facing, Map<String, String> attrs) {
        final int selectBits = Math.max(1, intAttr(attrs, "select", 1));
        final int outputs = 1 << selectBits;
        final boolean bottomLeft = "bl".equalsIgnoreCase(attr(attrs, "selloc", "bl").trim());
        final boolean enable = boolAttr(attrs, "enable", true);
        final List<Port> ports = new ArrayList<>();
        int dx;
        int ddx;
        int dy;
        int ddy;
        if (outputs == 2) {
            if (facing.equals("north") || facing.equals("south")) {
                final int y = facing.equals("north") ? -10 : 10;
                final int x0 = bottomLeft ? 10 : -30;
                ports.add(new Port(x0, y, 1, true, false, "out0"));
                ports.add(new Port(x0 + 20, y, 1, true, false, "out1"));
            } else {
                final int x = facing.equals("west") ? -10 : 10;
                final int y0 = bottomLeft ? -30 : 10;
                ports.add(new Port(x, y0, 1, true, false, "out0"));
                ports.add(new Port(x, y0 + 20, 1, true, false, "out1"));
            }
        } else if (facing.equals("north") || facing.equals("south")) {
            dy = facing.equals("north") ? -20 : 20;
            ddy = 0;
            dx = bottomLeft ? 0 : -10 * outputs;
            ddx = 10;
            for (int i = 0; i < outputs; i++) {
                ports.add(new Port(dx, dy, 1, true, false, "out" + i));
                dx += ddx;
            }
        } else {
            dx = facing.equals("west") ? -20 : 20;
            ddx = 0;
            dy = bottomLeft ? -10 * outputs : 0;
            ddy = 10;
            for (int i = 0; i < outputs; i++) {
                ports.add(new Port(dx, dy, 1, true, false, "out" + i));
                dy += ddy;
            }
        }
        ports.add(new Port(0, 0, selectBits, false, false, "sel"));
        if (enable) {
            final double[] en = translate(facing, 0, 0, -10);
            ports.add(new Port(en[0], en[1], 1, false, false, "en"));
        }
        final int bodyW = facing.equals("north") || facing.equals("south")
                ? Math.max(40, outputs * 10 + 10) : 30;
        final int bodyH = facing.equals("north") || facing.equals("south")
                ? 40 : Math.max(40, outputs * 10 + 10);
        return new Geometry("plexer:decoder", facing, -bodyW, 0, -bodyH / 2.0, bodyH / 2.0,
                ports, attr(attrs, "label", ""), "DEC " + selectBits, outputs, selectBits,
                false, false, false);
    }

    private static Geometry buildExtendedPlexer(String name, String facing,
            Map<String, String> attrs) {
        try {
            final PlexerComponents.Definition def;
            if (name.toLowerCase(Locale.ROOT).contains("priority")) {
                final int select = Math.max(1, Math.min(5, intAttr(attrs, "select", 3)));
                final boolean disabledZero = !"z".equalsIgnoreCase(attr(attrs, "disabled", "0"));
                def = PlexerComponents.create(name, "g", 1, select, true, !disabledZero,
                        disabledZero);
            } else {
                final int width = Math.max(1, intAttr(attrs, "width", 8));
                final int group = Math.max(1, intAttr(attrs, "group", 1));
                def = PlexerComponents.create(name, "g", width, group, false, false, true);
            }
            final List<Port> ports = new ArrayList<>();
            int maxX = 20;
            int maxY = 20;
            for (final PlexerComponents.Port p : def.ports()) {
                final double[] r = rotatePlexerOffset(facing, p.dx(), p.dy());
                ports.add(new Port(r[0], r[1], p.width(),
                        p.direction() == PlexerComponents.Direction.OUTPUT, false, p.name()));
                maxX = Math.max(maxX, Math.abs((int) r[0]) + 10);
                maxY = Math.max(maxY, Math.abs((int) r[1]) + 10);
            }
            return new Geometry("plexer:ext", facing, -maxX, 0, -maxY / 2.0, maxY / 2.0,
                    ports, attr(attrs, "label", ""), shortName(name), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static double[] rotatePlexerOffset(String facing, double dx, double dy) {
        return switch (facing) {
            case "west" -> new double[] {-dx, -dy};
            case "north" -> new double[] {dy, -dx};
            case "south" -> new double[] {dy, dx};
            default -> new double[] {dx, dy};
        };
    }

    // ----- Arithmetic --------------------------------------------------------------------------

    private static Geometry buildAdder(String facing, Map<String, String> attrs, boolean sub) {
        final int width = intAttr(attrs, "width", 8);
        final List<Port> ports = List.of(
                new Port(-40, -10, width, false, false, "in0"),
                new Port(-40, 10, width, false, false, "in1"),
                new Port(-20, -20, 1, false, false, sub ? "bin" : "cin"),
                new Port(0, 0, width, true, false, "out"),
                new Port(-20, 20, 1, true, false, sub ? "bout" : "cout"));
        return new Geometry("arith", facing, -40, 0, -20, 20, ports,
                attr(attrs, "label", ""), sub ? "−" : "+", 2, width, false, false, false);
    }

    private static Geometry buildArithmetic(String name, Map<String, String> attrs) {
        final int width = Math.max(1, intAttr(attrs, "width", 8));
        try {
            final String mode = nullIfBlank(attrs.get("mode"));
            final Integer inputs = attrs.containsKey("inputs")
                    ? intAttr(attrs, "inputs", 0) : null;
            final String shift = nullIfBlank(attrs.get("shift"));
            final String type = nullIfBlank(attrs.get("type"));
            final ArithmeticComponents.Definition def =
                    ArithmeticComponents.create(name, "g", width, mode, inputs, shift, type);
            final List<Port> ports = new ArrayList<>();
            for (final ArithmeticComponents.Port p : def.ports()) {
                ports.add(new Port(p.dx(), p.dy(), p.width(), p.output(), false, p.name()));
            }
            final double[] body = bodyFromPorts(ports, 40, 30);
            final String symbol = arithmeticSymbol(name);
            return new Geometry("arith", "east", -body[0], 0, -body[1] / 2.0, body[1] / 2.0,
                    ports, attr(attrs, "label", ""), symbol, 0, width, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback("east", attrs);
        }
    }

    private static String arithmeticSymbol(String name) {
        return switch (alnumLower(name)) {
            case "multiplier" -> "×";
            case "divider" -> "÷";
            case "negator" -> "−";
            case "exponentiator" -> "x^y";
            case "squareroot" -> "√";
            case "absolute" -> "|x|";
            case "comparator" -> "<?>";
            case "minimumandmaximum" -> "min/max";
            case "shifter" -> "shift";
            case "bitadder" -> "bits+";
            case "bitfinder" -> "find";
            default -> "";
        };
    }

    private static String nullIfBlank(String raw) {
        if (raw == null) {
            return null;
        }
        final String t = raw.trim();
        return t.isEmpty() ? null : t;
    }

    // ----- Memory ------------------------------------------------------------------------------

    private static Geometry buildMemory(String name, Map<String, String> attrs) {
        try {
            final MemoryComponents.Definition def =
                    MemoryComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final MemoryComponents.PortDef p : def.ports()) {
                final boolean out;
                if (p.direction() == MemoryComponents.Direction.OUTPUT) {
                    out = true;
                } else if (p.direction() == MemoryComponents.Direction.INOUT) {
                    out = true;
                } else {
                    out = false;
                }
                final boolean clock = p.name().toLowerCase(Locale.ROOT).contains("clk")
                        || p.name().toLowerCase(Locale.ROOT).contains("clock");
                ports.add(new Port(p.dx(), p.dy(), p.width(), out, clock, p.name()));
            }
            final double[] body = bodyFromPorts(ports, 40, 40);
            final String family;
            if (name.endsWith("Flip-Flop")) {
                family = "ff";
            } else if ("Register".equals(name)) {
                family = "register";
            } else if ("Counter".equals(name)) {
                family = "counter";
            } else if ("Shift Register".equals(name)) {
                family = "shiftreg";
            } else if ("RAM".equals(name) || "ROM".equals(name) || "Dual Port RAM".equals(name)) {
                family = "memory";
            } else {
                family = "memory";
            }
            return new Geometry(family, attr(attrs, "facing", "east"),
                    -body[0], 0, -body[1] / 2.0, body[1] / 2.0, ports,
                    attr(attrs, "label", ""), name, 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(attr(attrs, "facing", "east"), attrs);
        }
    }

    private static double[] bodyFromPorts(List<Port> ports, double minW, double minH) {
        double minX = Double.MAX_VALUE;
        double maxX = -Double.MAX_VALUE;
        double minY = Double.MAX_VALUE;
        double maxY = -Double.MAX_VALUE;
        for (final Port p : ports) {
            minX = Math.min(minX, p.dx);
            maxX = Math.max(maxX, p.dx);
            minY = Math.min(minY, p.dy);
            maxY = Math.max(maxY, p.dy);
        }
        if (ports.isEmpty()) {
            return new double[] {minW, minH};
        }
        final double w = Math.max(minW, maxX - minX + 20);
        final double h = Math.max(minH, maxY - minY + 20);
        return new double[] {w, h};
    }

    // ----- Wiring extras -----------------------------------------------------------------------

    private static Geometry buildSplitter(String facing, Map<String, String> attrs) {
        final int fanout = Math.max(1, intAttr(attrs, "fanout", 2));
        final int incoming = Math.max(1, intAttr(attrs, "incoming", 2));
        final int spacing = Math.max(1, intAttr(attrs, "spacing", 1));
        final String appearRaw = attr(attrs, "appear", "left").trim().toLowerCase(Locale.ROOT);
        final int justify = switch (appearRaw) {
            case "left" -> -1;
            case "right" -> 1;
            default -> 0;
        };
        final int gap = spacing * 10;
        final int width = 20;
        int dxEnd0;
        int dyEnd0;
        int ddxEnd;
        int ddyEnd;
        if (facing.equals("north") || facing.equals("south")) {
            final int m = facing.equals("north") ? 1 : -1;
            dxEnd0 = justify == 0
                    ? gap * ((fanout + 1) / 2 - 1)
                    : m * justify < 0 ? -10 : (10 + gap * (fanout - 1));
            dyEnd0 = -m * width;
            ddxEnd = -gap;
            ddyEnd = 0;
        } else {
            final int m = facing.equals("west") ? -1 : 1;
            dxEnd0 = m * width;
            dyEnd0 = justify == 0
                    ? -gap * (fanout / 2)
                    : m * justify > 0 ? 10 : -(10 + gap * (fanout - 1));
            ddxEnd = 0;
            ddyEnd = gap;
        }
        final List<Port> ports = new ArrayList<>();
        ports.add(new Port(0, 0, incoming, false, false, "combined"));
        for (int end = 1; end <= fanout; end++) {
            final int ex = dxEnd0 + (end - 1) * ddxEnd;
            final int ey = dyEnd0 + (end - 1) * ddyEnd;
            ports.add(new Port(ex, ey, Math.max(1, incoming / fanout), true, false, "e" + end));
        }
        final double[] body = bodyFromPorts(ports, 30, 30);
        return new Geometry("splitter", facing, -body[0] / 2.0, body[0] / 2.0,
                -body[1] / 2.0, body[1] / 2.0, ports, attr(attrs, "label", ""),
                incoming + ">" + fanout, fanout, incoming, false, false, false);
    }

    private static Geometry buildPower(String facing) {
        final List<Port> ports = List.of(new Port(0, 0, 1, true, false, ""));
        return new Geometry("power", facing, -10, 10, -14, 10, ports, "", "1", 0, 0,
                false, false, false);
    }

    private static Geometry buildGround(String facing) {
        final List<Port> ports = List.of(new Port(0, 0, 1, false, false, ""));
        return new Geometry("ground", facing, -12, 12, 0, 20, ports, "", "0", 0, 0,
                false, false, false);
    }

    private static Geometry buildConstant(String facing, Map<String, String> attrs) {
        final String value = attr(attrs, "value", "0x0");
        final int width = intAttr(attrs, "width", 1);
        final List<Port> ports = List.of(new Port(0, 0, width, true, false, ""));
        return new Geometry("constant", facing, -30, 0, -15, 15, ports,
                attr(attrs, "label", ""), value, 0, width, false, false, false);
    }

    private static Geometry buildTunnel(String facing, Map<String, String> attrs) {
        final String label = attr(attrs, "label", "T");
        final List<Port> ports = List.of(new Port(0, 0, 1, false, false, ""));
        return new Geometry("tunnel", facing, -8, 8, -8, 8, ports, label, label, 0, 0,
                false, false, false);
    }

    private static Geometry buildWiringState(String name, String facing,
            Map<String, String> attrs) {
        try {
            final WiringStateComponents.Definition def =
                    WiringStateComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final WiringStateComponents.PortDef p : def.ports()) {
                final boolean out = p.direction() == WiringStateComponents.PortDirection.OUTPUT;
                ports.add(new Port(p.dx(), p.dy(), p.width(), out,
                        name.toLowerCase(Locale.ROOT).contains("clock"), p.name()));
            }
            final double[] body = bodyFromPorts(ports, 30, 30);
            final String family = alnumLower(name).contains("clock") ? "clock"
                    : alnumLower(name).contains("trans") ? "transistor" : "wiring";
            return new Geometry(family, facing, -body[0], body[0], -body[1] / 2.0,
                    body[1] / 2.0, ports, attr(attrs, "label", ""), shortName(name), 0, 0,
                    false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static Geometry buildBitExtender(String facing, Map<String, String> attrs) {
        final int inWidth = intAttr(attrs, "in_width", 8);
        final int outWidth = intAttr(attrs, "out_width", 16);
        final List<Port> ports = new ArrayList<>();
        ports.add(new Port(0, 0, outWidth, true, false, "out"));
        ports.add(new Port(-40, 0, inWidth, false, false, "in"));
        if ("input".equalsIgnoreCase(attr(attrs, "type", "sign"))) {
            ports.add(new Port(-20, -20, 1, false, false, "ext"));
        }
        return new Geometry("box", facing, -40, 0, -20, 20, ports,
                attr(attrs, "label", ""), "sext", 0, 0, false, false, false);
    }

    private static Geometry buildIo(String name, Map<String, String> attrs) {
        try {
            final IoComponents.Definition def =
                    IoComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final IoComponents.PortDef p : def.ports()) {
                ports.add(new Port(p.dx(), p.dy(), p.width(), !p.input(), false, p.name()));
            }
            final String k = alnumLower(name);
            final String family;
            if (k.contains("7segment") || k.contains("sevensegment")) {
                family = "sevenseg";
            } else if (k.contains("hexdigit") || k.contains("hexdisplay")) {
                family = "hexdigit";
            } else if (k.contains("led")) {
                family = "led";
            } else if (k.contains("buzzer")) {
                family = "buzzer";
            } else if (k.contains("slider")) {
                family = "slider";
            } else if (k.contains("button") || k.contains("switch")) {
                family = "switch";
            } else {
                family = "io";
            }
            final double[] body = switch (family) {
                case "sevenseg" -> new double[] {60, 90};
                case "hexdigit" -> new double[] {70, 90};
                case "led" -> new double[] {24, 30};
                case "switch" -> new double[] {40, 50};
                case "buzzer" -> new double[] {36, 36};
                case "slider" -> new double[] {60, 24};
                default -> bodyFromPorts(ports, 40, 40);
            };
            return new Geometry(family, attr(attrs, "facing", "east"),
                    -body[0] / 2.0, body[0] / 2.0, -body[1] / 2.0, body[1] / 2.0, ports,
                    attr(attrs, "label", ""), shortName(name), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(attr(attrs, "facing", "east"), attrs);
        }
    }

    private static String shortName(String raw) {
        return raw == null ? "" : raw.replace(" Gate", "").replace("Display", "");
    }

    // ----- TTL / FP arithmetic / SoC / HDL-TCL / advanced I/O / BFH ---------------------------

    private static final java.util.Set<String> SOC_KEYS = java.util.Set.of(
            "riscvims", "riscvimsimulator", "rv32im", "rv32imsimulator", "rv32imriscv", "riscvim",
            "nios2s", "nios2ssimulator", "nios2", "nios2simulator", "socbussimulator",
            "socbus", "memorysimulator", "socmemory", "socmem",
            "parallelinputoutputexpander", "parallelinputoutput", "parallelioexpander",
            "socpio", "pio", "vgascreen", "socvga", "vga", "dmaengine", "socdma", "dma",
            "jtag", "jtaguart", "socjtag", "socjtaguart");

    private static final java.util.Set<String> HDL_KEYS = java.util.Set.of(
            "vhdlentity", "vhdlentitycomponent", "vhdentity", "vhdl",
            "blif", "blifcomponent", "blifcircuit", "blifcircuitcomponent",
            "tclconsolereds", "tclredsconsole", "tclreds", "redsconsole",
            "tclgeneric", "tclgenericcomponent");

    private static final java.util.Set<String> ADVANCED_IO_KEYS = java.util.Set.of(
            "binarytobcd", "bintobcd", "binarytobcdconverter", "binarytobcdconversion",
            "bcdtosevensegment", "bcdtosevensegmentdisplay", "bcdto7segmentdecoder",
            "bcdto7segment", "bcdtosevenseg", "ledmatrix", "dotmatrix", "tty", "terminal",
            "portio", "porti/o", "reptarlocalbus", "reptarlb", "localbus", "telnet",
            "realtimeclock", "rtc", "matrixkeypad", "keypad", "rgbvideo", "video",
            "pla", "plarom", "plaroman", "digitaloscilloscope", "oscilloscope",
            "digitalscope", "ne555", "555");

    private static final java.util.Set<String> BFH_KEYS = java.util.Set.of(
            "binarytobcd", "bintobcd", "binarytobcdconverter", "binarytobcdconversion",
            "bcdtosevensegment", "bcdtosevensegmentdisplay", "bcdto7segmentdecoder",
            "bcdto7segment", "bcdtosevenseg");

    private static Geometry buildExtended(String name, String key, String facing,
            Map<String, String> attrs) {
        if (isTtlKey(key)) {
            return buildTtl(name, facing, attrs);
        }
        if (isFloatingPointKey(key)) {
            return buildFloatingPoint(name, facing, attrs);
        }
        if (SOC_KEYS.contains(key)) {
            return buildSoc(name, facing, attrs);
        }
        if (HDL_KEYS.contains(key)) {
            return buildHdlTcl(name, key, facing, attrs);
        }
        if (ADVANCED_IO_KEYS.contains(key)) {
            return buildAdvancedIo(name, key, facing, attrs);
        }
        return null;
    }

    private static boolean isTtlKey(String key) {
        return key.startsWith("74") || key.startsWith("ttl");
    }

    private static boolean isFloatingPointKey(String key) {
        return key.startsWith("floatingpoint") || "integertofloatingpoint".equals(key)
                || "floatingpointtointeger".equals(key);
    }

    private static String ttlDisplayName(String name) {
        String text = name == null ? "" : name.trim();
        if (text.length() > 3 && text.regionMatches(true, 0, "ttl", 0, 3)) {
            text = text.substring(3).trim();
        }
        if (text.toLowerCase(Locale.ROOT).startsWith("74ls")) {
            text = "74" + text.substring(4);
        }
        return text;
    }

    private static Geometry buildTtl(String name, String facing, Map<String, String> attrs) {
        try {
            final List<Port> ports = new ArrayList<>();
            TtlCombinationalComponents.Definition comb = null;
            try {
                comb = TtlCombinationalComponents.create(name, "g",
                        new LinkedHashMap<String, Object>(attrs));
            } catch (RuntimeException ignored) {
                comb = null;
            }
            if (comb != null) {
                for (final TtlCombinationalComponents.Port p : comb.ports()) {
                    ports.add(new Port(p.dx(), p.dy(), p.width(), p.output(), false, p.name()));
                }
            } else {
                final TtlSequentialComponents.Definition seq =
                        TtlSequentialComponents.create(name, "g",
                                new LinkedHashMap<String, Object>(attrs));
                for (final TtlSequentialComponents.PortDef p : seq.ports()) {
                    ports.add(new Port(p.dx(), p.dy(), p.width(), p.output(), false, p.name()));
                }
            }
            double maxX = 0;
            double minY = -30;
            double maxY = 30;
            for (final Port p : ports) {
                maxX = Math.max(maxX, p.dx);
                minY = Math.min(minY, p.dy);
                maxY = Math.max(maxY, p.dy);
            }
            final double width = Math.max(60, maxX + 10);
            return new Geometry("ttl", facing, 0, width, minY, maxY, ports,
                    attr(attrs, "label", ""), ttlDisplayName(name), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static Geometry buildFloatingPoint(String name, String facing,
            Map<String, String> attrs) {
        try {
            final FloatingPointComponents.Definition def =
                    FloatingPointComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final FloatingPointComponents.PortDef p : def.ports()) {
                ports.add(new Port(p.dx(), p.dy(), p.width(), p.output(), false, p.name()));
            }
            final double[] b = bodyBounds(ports, 50, 50);
            return new Geometry("fp", facing, b[0], b[1], b[2], b[3], ports,
                    attr(attrs, "label", ""), fpSymbol(name), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static String fpSymbol(String name) {
        final String key = alnumLower(name);
        return switch (key) {
            case "floatingpointconstant" -> "FC";
            case "floatingpointadder" -> "FADD";
            case "floatingpointsubtractor" -> "FSUB";
            case "floatingpointmultiplier" -> "FMUL";
            case "floatingpointdivider" -> "FDIV";
            case "floatingpointnegator" -> "FNEG";
            case "floatingpointexponentiator" -> "FEXP";
            case "floatingpointlogarithm" -> "FLOG";
            case "floatingpointsquareroot" -> "FSQRT";
            case "floatingpointabsolute" -> "FABS";
            case "floatingpointcomparator" -> "FCMP";
            case "floatingpointminimumandmaximum" -> "FMNMX";
            case "floatingpointround" -> "FROUND";
            case "floatingpointtrigonometry" -> "FTRIG";
            case "floatingpointclassificator" -> "FCLASS";
            case "floatingpointconverter" -> "FCONV";
            case "floatingpointtointeger" -> "FP>INT";
            case "integertofloatingpoint" -> "INT>FP";
            default -> "FP";
        };
    }

    private static Geometry buildSoc(String name, String facing, Map<String, String> attrs) {
        try {
            final SocComponents.Definition def =
                    SocComponents.create(name, "g", new LinkedHashMap<String, Object>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final SocComponents.PortDef p : def.ports()) {
                final String lower = p.name().toLowerCase(Locale.ROOT);
                final boolean clock = lower.contains("clock") || lower.contains("clk");
                ports.add(new Port(p.dx(), p.dy(), p.width(), !p.input(), clock, p.name()));
            }
            final double[] b = bodyBounds(ports, 80, 60);
            return new Geometry("soc", facing, b[0], b[1], b[2], b[3], ports,
                    attr(attrs, "label", ""), socSymbol(name), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static String socSymbol(String name) {
        final String key = alnumLower(name);
        if (key.contains("rv32") || key.contains("riscv") || key.contains("risc")) {
            return "RV32IM";
        }
        if (key.contains("nios")) {
            return "NIOS2";
        }
        if (key.contains("bus")) {
            return "SOC BUS";
        }
        if (key.contains("memory") || key.contains("mem")) {
            return "SOC MEM";
        }
        if (key.contains("pio") || key.contains("parallel")) {
            return "SOC PIO";
        }
        if (key.contains("vga")) {
            return "SOC VGA";
        }
        if (key.contains("dma")) {
            return "SOC DMA";
        }
        if (key.contains("jtag")) {
            return "JTAG UART";
        }
        return "SOC";
    }

    private static Geometry buildHdlTcl(String name, String key, String facing,
            Map<String, String> attrs) {
        try {
            final HdlTclComponents.Definition def =
                    HdlTclComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final HdlTclComponents.PortDef p : def.ports()) {
                final String lower = p.name().toLowerCase(Locale.ROOT);
                final boolean clock = lower.contains("clock") || lower.contains("clk")
                        || lower.contains("horloge");
                ports.add(new Port(p.dx(), p.dy(), p.width(), !p.input(), clock, p.name()));
            }
            double maxX = 140;
            double maxY = 40;
            for (final Port p : ports) {
                maxX = Math.max(maxX, p.dx);
                maxY = Math.max(maxY, p.dy);
            }
            final boolean tcl = key.contains("tcl");
            final String glyph;
            if (tcl) {
                glyph = key.contains("generic") ? "TCL GEN" : "TCL REDS";
            } else if (key.contains("blif")) {
                glyph = "BLIF";
            } else {
                glyph = "VHDL";
            }
            return new Geometry(tcl ? "tcl" : "hdl", facing, 0, maxX, 0, maxY, ports,
                    attr(attrs, "label", ""), glyph, 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static String canonicalAdvancedIoKey(String key) {
        return switch (key) {
            case "binarytobcd", "bintobcd", "binarytobcdconverter",
                    "binarytobcdconversion" -> "binarytobcd";
            case "bcdtosevensegment", "bcdtosevensegmentdisplay", "bcdto7segmentdecoder",
                    "bcdto7segment", "bcdtosevenseg" -> "bcdtosevensegment";
            case "ledmatrix", "dotmatrix" -> "ledmatrix";
            case "tty", "terminal" -> "tty";
            case "portio", "porti/o" -> "portio";
            case "reptarlocalbus", "reptarlb", "localbus" -> "reptarlocalbus";
            case "telnet" -> "telnet";
            case "realtimeclock", "rtc" -> "realtimeclock";
            case "matrixkeypad", "keypad" -> "matrixkeypad";
            case "rgbvideo", "video" -> "rgbvideo";
            case "pla", "plarom", "plaroman" -> "pla";
            case "digitaloscilloscope", "oscilloscope", "digitalscope" ->
                    "digitaloscilloscope";
            case "ne555", "555" -> "ne555";
            default -> key;
        };
    }

    private static Geometry buildAdvancedIo(String name, String key, String facing,
            Map<String, String> attrs) {
        try {
            final AdvancedIoComponents.Definition def =
                    AdvancedIoComponents.create(name, "g", new LinkedHashMap<>(attrs));
            final List<Port> ports = new ArrayList<>();
            for (final AdvancedIoComponents.PortDef p : def.ports()) {
                final String lower = p.name().toLowerCase(Locale.ROOT);
                final boolean clock = lower.contains("clock") || lower.contains("clk");
                ports.add(new Port(p.dx(), p.dy(), p.width(), !p.input(), clock, p.name()));
            }
            final String canon = canonicalAdvancedIoKey(key);
            final boolean bfh = BFH_KEYS.contains(key);
            final double[] b = bodyBounds(ports, bfh ? 80 : 50, bfh ? 80 : 40);
            return new Geometry(bfh ? "bfh" : "advio", facing, b[0], b[1], b[2], b[3], ports,
                    attr(attrs, "label", ""), advancedIoLabel(canon), 0, 0, false, false, false);
        } catch (RuntimeException ignored) {
            return buildFallback(facing, attrs);
        }
    }

    private static String advancedIoLabel(String canon) {
        return switch (canon) {
            case "binarytobcd" -> "BIN>BCD";
            case "bcdtosevensegment" -> "BCD>7SEG";
            case "ledmatrix" -> "LED MATRIX";
            case "tty" -> "TTY";
            case "portio" -> "PORT I/O";
            case "reptarlocalbus" -> "LOCAL BUS";
            case "telnet" -> "TELNET";
            case "realtimeclock" -> "RTC";
            case "matrixkeypad" -> "KEYPAD";
            case "rgbvideo" -> "RGB VIDEO";
            case "pla" -> "PLA";
            case "digitaloscilloscope" -> "SCOPE";
            case "ne555" -> "NE555";
            default -> "I/O";
        };
    }

    private static double[] bodyBounds(List<Port> ports, double minW, double minH) {
        if (ports.isEmpty()) {
            return new double[] {-minW / 2.0, minW / 2.0, -minH / 2.0, minH / 2.0};
        }
        double minX = Double.MAX_VALUE;
        double maxX = -Double.MAX_VALUE;
        double minY = Double.MAX_VALUE;
        double maxY = -Double.MAX_VALUE;
        for (final Port p : ports) {
            minX = Math.min(minX, p.dx);
            maxX = Math.max(maxX, p.dx);
            minY = Math.min(minY, p.dy);
            maxY = Math.max(maxY, p.dy);
        }
        minX -= 10;
        maxX += 10;
        minY -= 10;
        maxY += 10;
        if (maxX - minX < minW) {
            final double mid = (minX + maxX) / 2.0;
            minX = mid - minW / 2.0;
            maxX = mid + minW / 2.0;
        }
        if (maxY - minY < minH) {
            final double mid = (minY + maxY) / 2.0;
            minY = mid - minH / 2.0;
            maxY = mid + minH / 2.0;
        }
        return new double[] {minX, maxX, minY, maxY};
    }

    private static Geometry buildFallback(String facing, Map<String, String> attrs) {
        final int size = parseSize(attrs.get("size"), 50, 30, 70);
        final double halfH = Math.max(20, size * 0.5);
        return new Geometry("box", facing, -size, 0, -halfH, halfH,
                List.of(new Port(0, 0, intAttr(attrs, "width", 1), true, false, "")),
                attr(attrs, "label", ""), "", 0, size, false, false, false);
    }
}
