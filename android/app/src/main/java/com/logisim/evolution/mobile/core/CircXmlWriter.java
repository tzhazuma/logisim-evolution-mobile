package com.logisim.evolution.mobile.core;

import java.io.BufferedWriter;
import java.io.IOException;
import java.io.OutputStream;
import java.io.OutputStreamWriter;
import java.io.StringWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.Objects;

/**
 * Writes a {@link CircProject} back to the upstream Logisim-evolution
 * {@code .circ} XML format.
 *
 * <p>The writer mirrors {@link CircXmlReader}: every circuit, component and
 * wire is emitted with its generic attribute map, so libraries and tools the
 * mobile build does not know about round-trip unchanged. Attribute values that
 * contain a line break are written as element text instead of a {@code val}
 * attribute, matching the upstream convention.
 *
 * <p>Malformed input such as a {@code null} project is reported as
 * {@link IllegalArgumentException}; stream failures surface as
 * {@link IOException}. The caller owns the output stream.
 */
public final class CircXmlWriter {

    private static final String INDENT = "  ";

    private CircXmlWriter() {
    }

    /** Serialises {@code project} to an XML document held in memory. */
    public static String write(CircProject project) {
        final var output = new StringWriter();
        try {
            writeProject(project, output);
        } catch (IOException exception) {
            throw new IllegalStateException("StringWriter failed", exception);
        }
        return output.toString();
    }

    /** Writes {@code project} to {@code output} as UTF-8; the stream is not closed. */
    public static void write(CircProject project, OutputStream output) throws IOException {
        Objects.requireNonNull(output, "output");
        final var writer = new BufferedWriter(
                new OutputStreamWriter(output, StandardCharsets.UTF_8));
        writeProject(project, writer);
        writer.flush();
    }

    private static void writeProject(CircProject project, Writer out) throws IOException {
        Objects.requireNonNull(project, "project");

        out.write("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>");
        out.write("\n");
        out.write("<project");
        writeAttributes(project.attributes(), out);
        out.write(">\n");

        for (final var library : project.libraries()) {
            out.write(INDENT);
            out.write("<lib desc=\"");
            out.write(escapeAttribute(library.desc()));
            out.write("\" name=\"");
            out.write(escapeAttribute(library.name()));
            out.write("\"/>\n");
        }

        final var main = project.mainCircuitName();
        if (main != null && !main.isEmpty()) {
            out.write(INDENT);
            out.write("<main name=\"");
            out.write(escapeAttribute(main));
            out.write("\"/>\n");
        }

        for (final var circuit : project.circuits()) {
            writeCircuit(circuit, out);
        }

        out.write("</project>\n");
    }

    private static void writeCircuit(CircProject.Circuit circuit, Writer out) throws IOException {
        out.write(INDENT);
        out.write("<circuit name=\"");
        out.write(escapeAttribute(circuit.name()));
        out.write("\">\n");

        writeAttributeElements(circuit.attributes(), out, INDENT + INDENT);

        for (final var component : circuit.components()) {
            writeComponent(component, out);
        }
        for (final var wire : circuit.wires()) {
            writeWire(wire, out);
        }

        out.write(INDENT);
        out.write("</circuit>\n");
    }

    private static void writeComponent(CircProject.Component component, Writer out)
            throws IOException {
        out.write(INDENT);
        out.write(INDENT);
        out.write("<comp");
        if (component.hasLibrary()) {
            out.write(" lib=\"");
            out.write(escapeAttribute(component.lib()));
            out.write("\"");
        }
        out.write(" name=\"");
        out.write(escapeAttribute(component.name()));
        out.write("\" loc=\"");
        out.write(formatPoint(component.location()));
        out.write("\"");

        final var attributes = component.attributes();
        if (attributes.isEmpty()) {
            out.write("/>\n");
            return;
        }
        out.write(">\n");
        writeAttributeElements(attributes, out, INDENT + INDENT + INDENT);
        out.write(INDENT);
        out.write(INDENT);
        out.write("</comp>\n");
    }

    private static void writeWire(CircProject.Wire wire, Writer out) throws IOException {
        out.write(INDENT);
        out.write(INDENT);
        out.write("<wire from=\"");
        out.write(formatPoint(wire.from()));
        out.write("\" to=\"");
        out.write(formatPoint(wire.to()));
        out.write("\"/>\n");
    }

    private static void writeAttributeElements(Map<String, String> attributes, Writer out,
            String indent) throws IOException {
        for (final var entry : attributes.entrySet()) {
            final var name = entry.getKey();
            final var value = entry.getValue();
            out.write(indent);
            out.write("<a name=\"");
            out.write(escapeAttribute(name));
            out.write("\"");
            if (needsElementText(value)) {
                out.write(">");
                out.write(escapeText(value));
                out.write("</a>\n");
            } else {
                out.write(" val=\"");
                out.write(escapeAttribute(value));
                out.write("\"/>\n");
            }
        }
    }

    private static void writeAttributes(Map<String, String> attributes, Writer out)
            throws IOException {
        for (final var entry : attributes.entrySet()) {
            out.write(" ");
            out.write(entry.getKey());
            out.write("=\"");
            out.write(escapeAttribute(entry.getValue()));
            out.write("\"");
        }
    }

    private static boolean needsElementText(String value) {
        return value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0;
    }

    private static String formatPoint(CircProject.Point point) {
        return "(" + point.x() + "," + point.y() + ")";
    }

    /** Escapes a value for use between double quotes in an attribute. */
    private static String escapeAttribute(String value) {
        return escape(value, true);
    }

    /** Escapes a value for use as element text. */
    private static String escapeText(String value) {
        return escape(value, false);
    }

    private static String escape(String value, boolean attribute) {
        final var escaped = new StringBuilder(value.length() + 16);
        for (int i = 0; i < value.length(); i++) {
            final char c = value.charAt(i);
            switch (c) {
                case '&' -> escaped.append("&amp;");
                case '<' -> escaped.append("&lt;");
                case '>' -> escaped.append("&gt;");
                case '"' -> escaped.append("&quot;");
                case '\'' -> escaped.append("&apos;");
                case '\r' -> escaped.append("&#13;");
                case '\n' -> escaped.append(attribute ? "&#10;" : "\n");
                case '\t' -> escaped.append(attribute ? "&#9;" : "\t");
                default -> {
                    if (isXmlChar(c)) {
                        escaped.append(c);
                    }
                }
            }
        }
        return escaped.toString();
    }

    private static boolean isXmlChar(char c) {
        return c == 0x9 || c == 0xA || c == 0xD
                || (c >= 0x20 && c <= 0xD7FF)
                || (c >= 0xE000 && c <= 0xFFFD);
    }
}
