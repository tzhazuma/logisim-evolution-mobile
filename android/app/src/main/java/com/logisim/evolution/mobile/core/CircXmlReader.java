package com.logisim.evolution.mobile.core;

import android.util.Xml;

import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserException;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Reads Logisim-evolution project files ({@code .circ}) with the platform
 * {@link XmlPullParser}.
 *
 * <p>The reader keeps the structure of the upstream format: every
 * {@code <circuit>}, every {@code <comp lib=".." name=".." loc="..">} with its
 * generic {@code <a name=".." val=".."/>} attributes, and every orthogonal
 * {@code <wire from=".." to=".."/>}. Libraries and tools are never resolved
 * against a fixed list, so unknown ones survive.
 *
 * <p>Malformed XML, missing required attributes and invalid coordinates are
 * reported as {@link IOException}. The caller owns the input stream.
 */
public final class CircXmlReader {

    private CircXmlReader() {
    }

    /** Reads a project from {@code input}; the stream is not closed. */
    public static CircProject read(InputStream input) throws IOException {
        Objects.requireNonNull(input, "input");
        try {
            final var parser = Xml.newPullParser();
            try {
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false);
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
            } catch (XmlPullParserException ignored) {
                // The platform parser may not expose every feature; parsing still works.
            }
            parser.setInput(input, null);
            return parseProject(parser);
        } catch (XmlPullParserException exception) {
            throw new IOException("Malformed .circ XML: " + exception.getMessage(), exception);
        }
    }

    /** Reads a project from an XML document held in memory. */
    public static CircProject read(String xml) throws IOException {
        Objects.requireNonNull(xml, "xml");
        var document = xml;
        if (!document.isEmpty() && document.charAt(0) == '\uFEFF') {
            document = document.substring(1);
        }
        try (InputStream input = new ByteArrayInputStream(
                document.getBytes(StandardCharsets.UTF_8))) {
            return read(input);
        }
    }

    private static CircProject parseProject(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        int event = parser.getEventType();
        while (event != XmlPullParser.START_TAG && event != XmlPullParser.END_DOCUMENT) {
            event = parser.next();
        }
        if (event != XmlPullParser.START_TAG) {
            throw new IOException("Missing <project> root element");
        }
        if (!"project".equals(parser.getName())) {
            throw new IOException("Expected <project> root but found <" + parser.getName() + ">");
        }

        final var attributes = readElementAttributes(parser);
        final var libraries = new ArrayList<CircProject.Library>();
        final var circuits = new ArrayList<CircProject.Circuit>();
        String mainCircuitName = null;

        event = nextTag(parser);
        while (event == XmlPullParser.START_TAG) {
            final var tag = parser.getName();
            switch (tag) {
                case "circuit" -> circuits.add(parseCircuit(parser));
                case "lib" -> {
                    final var name = parser.getAttributeValue(null, "name");
                    final var desc = parser.getAttributeValue(null, "desc");
                    if (name == null || name.isEmpty()) {
                        throw new IOException("Malformed .circ: <lib> is missing the name attribute");
                    }
                    libraries.add(new CircProject.Library(desc == null ? "" : desc, name));
                    skipElement(parser);
                }
                case "main" -> {
                    mainCircuitName = emptyToNull(parser.getAttributeValue(null, "name"));
                    skipElement(parser);
                }
                default -> skipElement(parser);
            }
            event = nextTag(parser);
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <project>");
        }

        int trailing = parser.next();
        while (trailing != XmlPullParser.END_DOCUMENT) {
            if (trailing == XmlPullParser.START_TAG) {
                throw new IOException(
                        "Unexpected element after </project>: <" + parser.getName() + ">");
            }
            trailing = parser.next();
        }
        return new CircProject(attributes, mainCircuitName, libraries, circuits);
    }

    private static CircProject.Circuit parseCircuit(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var nameValue = parser.getAttributeValue(null, "name");
        if (nameValue == null || nameValue.isEmpty()) {
            throw new IOException("Malformed .circ: <circuit> is missing the name attribute");
        }
        final var name = nameValue;
        final var attributes = new LinkedHashMap<String, String>();
        final var components = new ArrayList<CircProject.Component>();
        final var wires = new ArrayList<CircProject.Wire>();

        int event = nextTag(parser);
        while (event == XmlPullParser.START_TAG) {
            final var tag = parser.getName();
            switch (tag) {
                case "a" -> readAttribute(attributes, parser);
                case "comp" -> components.add(parseComponent(parser, name));
                case "wire" -> wires.add(parseWire(parser, name));
                default -> skipElement(parser);
            }
            event = nextTag(parser);
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <circuit name=\"" + name + "\">");
        }
        return new CircProject.Circuit(name, attributes, components, wires);
    }

    private static CircProject.Component parseComponent(XmlPullParser parser, String circuitName)
            throws IOException, XmlPullParserException {
        final var nameValue = parser.getAttributeValue(null, "name");
        if (nameValue == null || nameValue.isEmpty()) {
            throw new IOException("Malformed .circ: <comp> in circuit \"" + circuitName
                    + "\" is missing the name attribute");
        }
        final var name = nameValue;
        final var libValue = parser.getAttributeValue(null, "lib");
        final var lib = libValue == null ? "" : libValue.trim();
        final var locationValue = parser.getAttributeValue(null, "loc");
        if (locationValue == null) {
            throw new IOException("Malformed .circ: <comp name=\"" + name
                    + "\"> in circuit \"" + circuitName + "\" is missing the loc attribute");
        }
        final var location = parsePoint(locationValue, "comp \"" + name + "\"");

        final var attributes = new LinkedHashMap<String, String>();
        int event = nextTag(parser);
        while (event == XmlPullParser.START_TAG) {
            if ("a".equals(parser.getName())) {
                readAttribute(attributes, parser);
            } else {
                skipElement(parser);
            }
            event = nextTag(parser);
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <comp name=\"" + name + "\">");
        }
        return new CircProject.Component(lib, name, location, attributes);
    }

    private static CircProject.Wire parseWire(XmlPullParser parser, String circuitName)
            throws IOException, XmlPullParserException {
        final var fromValue = parser.getAttributeValue(null, "from");
        final var toValue = parser.getAttributeValue(null, "to");
        if (fromValue == null || toValue == null) {
            throw new IOException("Malformed .circ: <wire> in circuit \"" + circuitName
                    + "\" is missing the from or to attribute");
        }
        final var from = parsePoint(fromValue, "wire from");
        final var to = parsePoint(toValue, "wire to");
        if (from.x() != to.x() && from.y() != to.y()) {
            throw new IOException("Malformed .circ: wire in circuit \"" + circuitName
                    + "\" is not orthogonal: " + fromValue + " -> " + toValue);
        }
        skipElement(parser);
        return new CircProject.Wire(from, to);
    }

    private static void readAttribute(Map<String, String> attributes, XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var name = parser.getAttributeValue(null, "name");
        if (name == null || name.isEmpty()) {
            throw new IOException("Malformed .circ: <a> element is missing the name attribute");
        }
        final var value = parser.getAttributeValue(null, "val");
        if (value != null) {
            attributes.put(name, value);
            skipElement(parser);
        } else {
            attributes.put(name, readElementText(parser));
        }
    }

    private static CircProject.Point parsePoint(String raw, String context) throws IOException {
        final var text = raw.trim();
        if (text.length() < 3 || text.charAt(0) != '('
                || text.charAt(text.length() - 1) != ')') {
            throw new IOException("Malformed .circ: invalid point for " + context + ": " + raw);
        }
        final var inner = text.substring(1, text.length() - 1);
        final var comma = inner.indexOf(',');
        if (comma < 0 || inner.indexOf(',', comma + 1) >= 0) {
            throw new IOException("Malformed .circ: invalid point for " + context + ": " + raw);
        }
        try {
            final var x = Integer.parseInt(inner.substring(0, comma).trim());
            final var y = Integer.parseInt(inner.substring(comma + 1).trim());
            return new CircProject.Point(x, y);
        } catch (NumberFormatException exception) {
            throw new IOException(
                    "Malformed .circ: invalid point for " + context + ": " + raw, exception);
        }
    }

    private static Map<String, String> readElementAttributes(XmlPullParser parser) {
        final var attributes = new LinkedHashMap<String, String>();
        for (var i = 0; i < parser.getAttributeCount(); i++) {
            attributes.put(parser.getAttributeName(i), parser.getAttributeValue(i));
        }
        return attributes;
    }

    private static int nextTag(XmlPullParser parser) throws IOException, XmlPullParserException {
        int event = parser.next();
        while (event != XmlPullParser.START_TAG
                && event != XmlPullParser.END_TAG
                && event != XmlPullParser.END_DOCUMENT) {
            event = parser.next();
        }
        return event;
    }

    private static void skipElement(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        var depth = 1;
        while (depth > 0) {
            final var event = parser.next();
            if (event == XmlPullParser.START_TAG) {
                depth++;
            } else if (event == XmlPullParser.END_TAG) {
                depth--;
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside an element");
            }
        }
    }

    private static String readElementText(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var text = new StringBuilder();
        var depth = 1;
        while (depth > 0) {
            final var event = parser.next();
            switch (event) {
                case XmlPullParser.START_TAG -> depth++;
                case XmlPullParser.END_TAG -> depth--;
                case XmlPullParser.TEXT, XmlPullParser.CDSECT, XmlPullParser.ENTITY_REF -> {
                    final var chunk = parser.getText();
                    if (chunk != null) {
                        text.append(chunk);
                    }
                }
                case XmlPullParser.END_DOCUMENT ->
                        throw new IOException("Unexpected end of document inside an element");
                default -> {
                }
            }
        }
        return text.toString();
    }

    private static String emptyToNull(String value) {
        return value == null || value.isEmpty() ? null : value;
    }
}
