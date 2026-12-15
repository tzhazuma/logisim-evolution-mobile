package com.logisim.evolution.mobile.core.helpers;

import com.logisim.evolution.mobile.core.CircProject;

import java.util.Locale;
import java.util.Map;

/**
 * Generates a print-friendly SVG 1.1 document from a parsed {@link CircProject.Circuit}.
 *
 * <p>The generator walks the same circuit model as the on-screen renderer: wires,
 * component bodies, labels and optional runtime values. Output uses a white
 * background and dark strokes so it prints cleanly and stays editable in vector
 * tools.
 */
public final class SvgCircuitExporter {

    private static final double PADDING = 24.0;
    private static final String BACKGROUND = "#ffffff";
    private static final String WIRE_COLOR = "#334155";
    private static final String BODY_FILL = "#f1f5f9";
    private static final String BODY_STROKE = "#334155";
    private static final String PIN_INPUT_FILL = "#dcfce7";
    private static final String PIN_OUTPUT_FILL = "#dbeafe";
    private static final String PIN_INPUT_STROKE = "#15803d";
    private static final String PIN_OUTPUT_STROKE = "#1d4ed8";
    private static final String TEXT_COLOR = "#0f172a";

    private SvgCircuitExporter() {
    }

    /** Returns a complete SVG 1.1 document for the circuit without runtime values. */
    public static String export(CircProject.Circuit circuit) {
        return export(circuit, null);
    }

    /**
     * Returns a complete SVG 1.1 document for the circuit.
     *
     * @param values optional component-index to display-value mapping (for example
     *               the current pin/output value); may be {@code null}
     */
    public static String export(CircProject.Circuit circuit, Map<Integer, String> values) {
        if (circuit == null) {
            throw new IllegalArgumentException("circuit is null");
        }
        Box bounds = contentBounds(circuit);
        double offsetX = bounds.minX - PADDING;
        double offsetY = bounds.minY - PADDING;
        int width = Math.max(1, (int) Math.ceil(bounds.maxX - bounds.minX + PADDING * 2));
        int height = Math.max(1, (int) Math.ceil(bounds.maxY - bounds.minY + PADDING * 2));

        StringBuilder svg = new StringBuilder(4096);
        svg.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
        svg.append("<svg xmlns=\"http://www.w3.org/2000/svg\" version=\"1.1\"");
        svg.append(" width=\"").append(width).append("\" height=\"").append(height).append("\"");
        svg.append(" viewBox=\"0 0 ").append(width).append(' ').append(height).append("\">\n");
        svg.append("  <title>").append(escapeXml(circuit.name())).append("</title>\n");
        svg.append("  <desc>Logisim circuit diagram exported as SVG</desc>\n");
        svg.append("  <rect x=\"0\" y=\"0\" width=\"").append(width).append("\" height=\"")
                .append(height).append("\" fill=\"").append(BACKGROUND).append("\"/>\n");

        svg.append("  <g id=\"wires\" fill=\"none\" stroke=\"").append(WIRE_COLOR)
                .append("\" stroke-width=\"2\" stroke-linecap=\"round\">\n");
        for (CircProject.Wire wire : circuit.wires()) {
            svg.append("    <line x1=\"").append(num(wire.from().x() - offsetX))
                    .append("\" y1=\"").append(num(wire.from().y() - offsetY))
                    .append("\" x2=\"").append(num(wire.to().x() - offsetX))
                    .append("\" y2=\"").append(num(wire.to().y() - offsetY)).append("\"/>\n");
        }
        svg.append("  </g>\n");

        svg.append("  <g id=\"components\" font-family=\"sans-serif\" text-anchor=\"middle\">\n");
        for (int i = 0; i < circuit.components().size(); i++) {
            CircProject.Component component = circuit.components().get(i);
            String value = values == null ? null : values.get(i);
            appendComponent(svg, i, component, value, offsetX, offsetY);
        }
        svg.append("  </g>\n");
        svg.append("</svg>\n");
        return svg.toString();
    }

    private static void appendComponent(StringBuilder svg, int index,
            CircProject.Component component, String value, double offsetX, double offsetY) {
        String name = component.name();
        double x = component.x() - offsetX;
        double y = component.y() - offsetY;

        svg.append("    <g id=\"component-").append(index).append("\">\n");
        svg.append("      <title>").append(escapeXml(name)).append("</title>\n");

        if ("Probe".equals(name)) {
            double cx = x + 26.0;
            String label = firstNonEmpty(component.attribute("label"), name);
            String shown = value == null || value.isEmpty() ? label : value;
            svg.append("      <circle cx=\"").append(num(cx)).append("\" cy=\"").append(num(y))
                    .append("\" r=\"16\" fill=\"").append(BODY_FILL).append("\" stroke=\"")
                    .append(BODY_STROKE).append("\" stroke-width=\"2\"/>\n");
            appendText(svg, shown, cx, y + 4.0, 12, true, TEXT_COLOR);
            if (label != null && !label.isEmpty() && !label.equals(shown)) {
                appendText(svg, label, cx, y + 30.0, 11, false, TEXT_COLOR);
            }
            svg.append("    </g>\n");
            return;
        }

        boolean pin = "Pin".equals(name);
        boolean outputPin = pin && Boolean.parseBoolean(component.attribute("output"));
        Box box = componentBox(component, component.x(), component.y());
        double boxX = box.minX - offsetX;
        double boxY = box.minY - offsetY;
        double boxW = box.maxX - box.minX;
        double boxH = box.maxY - box.minY;
        String fill;
        String stroke;
        if (pin) {
            fill = outputPin ? PIN_OUTPUT_FILL : PIN_INPUT_FILL;
            stroke = outputPin ? PIN_OUTPUT_STROKE : PIN_INPUT_STROKE;
        } else {
            fill = BODY_FILL;
            stroke = BODY_STROKE;
        }
        svg.append("      <rect x=\"").append(num(boxX)).append("\" y=\"").append(num(boxY))
                .append("\" width=\"").append(num(boxW)).append("\" height=\"")
                .append(num(boxH)).append("\" rx=\"5\" ry=\"5\" fill=\"").append(fill)
                .append("\" stroke=\"").append(stroke).append("\" stroke-width=\"2\"/>\n");

        String label = firstNonEmpty(component.attribute("label"),
                pin ? "Pin" : name.replace(" Gate", ""));
        String shown = value == null || value.isEmpty() ? label : label + "=" + value;
        double centerX = boxX + boxW / 2.0;
        double centerY = boxY + boxH / 2.0;
        appendText(svg, shown, centerX, centerY + 4.0, pin ? 12 : 10, true, TEXT_COLOR);

        if (pin) {
            String direction = outputPin ? "out" : "in";
            appendText(svg, direction, centerX, boxY + boxH + 11.0, 9, false, stroke);
        }

        svg.append("      <circle cx=\"").append(num(x)).append("\" cy=\"").append(num(y))
                .append("\" r=\"3\" fill=\"").append(TEXT_COLOR).append("\"/>\n");
        svg.append("    </g>\n");
    }

    private static void appendText(StringBuilder svg, String text, double x, double y,
            double fontSize, boolean bold, String color) {
        if (text == null || text.isEmpty()) {
            return;
        }
        svg.append("      <text x=\"").append(num(x)).append("\" y=\"").append(num(y))
                .append("\" font-size=\"").append(num(fontSize)).append("\" fill=\"")
                .append(color).append("\"");
        if (bold) {
            svg.append(" font-weight=\"bold\"");
        }
        svg.append('>').append(escapeXml(text)).append("</text>\n");
    }

    private static Box contentBounds(CircProject.Circuit circuit) {
        Box bounds = new Box();
        bounds.minX = Double.MAX_VALUE;
        bounds.minY = Double.MAX_VALUE;
        bounds.maxX = -Double.MAX_VALUE;
        bounds.maxY = -Double.MAX_VALUE;
        for (CircProject.Component component : circuit.components()) {
            Box box = componentBox(component, component.x(), component.y());
            bounds.include(box.minX, box.minY);
            bounds.include(box.maxX, box.maxY);
        }
        for (CircProject.Wire wire : circuit.wires()) {
            bounds.include(wire.from().x(), wire.from().y());
            bounds.include(wire.to().x(), wire.to().y());
        }
        if (bounds.minX > bounds.maxX || bounds.minY > bounds.maxY) {
            return new Box(0, 0, 100, 60);
        }
        return bounds;
    }

    private static Box componentBox(CircProject.Component component, int pointX, int pointY) {
        String name = component.name();
        if ("Probe".equals(name)) {
            return new Box(pointX + 6.0, pointY - 20.0, pointX + 50.0, pointY + 34.0);
        }
        boolean pin = "Pin".equals(name);
        double halfWidth = pin ? 30.0 : 40.0;
        double halfHeight = pin ? 15.0 : 25.0;
        double centerX = pointX;
        double centerY = pointY;
        String facing = component.attribute("facing");
        if (facing == null || "east".equals(facing)) {
            centerX -= halfWidth;
        } else if ("west".equals(facing)) {
            centerX += halfWidth;
        } else if ("south".equals(facing)) {
            centerY -= halfHeight;
        } else if ("north".equals(facing)) {
            centerY += halfHeight;
        }
        return new Box(centerX - halfWidth, centerY - halfHeight,
                centerX + halfWidth, centerY + halfHeight);
    }

    private static String firstNonEmpty(String value, String fallback) {
        return value == null || value.isEmpty() ? fallback : value;
    }

    private static String num(double value) {
        if (Math.abs(value) < 0.0005) {
            return "0";
        }
        String text = String.format(Locale.US, "%.2f", value);
        if (text.indexOf('.') >= 0) {
            int end = text.length();
            while (end > 0 && text.charAt(end - 1) == '0') {
                end--;
            }
            if (end > 0 && text.charAt(end - 1) == '.') {
                end--;
            }
            text = text.substring(0, end);
        }
        return "-0".equals(text) ? "0" : text;
    }

    static String escapeXml(String text) {
        if (text == null) {
            return "";
        }
        StringBuilder out = new StringBuilder(text.length() + 16);
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            switch (c) {
                case '&' -> out.append("&amp;");
                case '<' -> out.append("&lt;");
                case '>' -> out.append("&gt;");
                case '"' -> out.append("&quot;");
                case '\'' -> out.append("&apos;");
                default -> out.append(c);
            }
        }
        return out.toString();
    }

    private static final class Box {
        double minX;
        double minY;
        double maxX;
        double maxY;

        Box() {
        }

        Box(double minX, double minY, double maxX, double maxY) {
            this.minX = minX;
            this.minY = minY;
            this.maxX = maxX;
            this.maxY = maxY;
        }

        void include(double x, double y) {
            minX = Math.min(minX, x);
            minY = Math.min(minY, y);
            maxX = Math.max(maxX, x);
            maxY = Math.max(maxY, y);
        }
    }
}
