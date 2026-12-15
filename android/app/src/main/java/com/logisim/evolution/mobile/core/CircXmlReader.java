package com.logisim.evolution.mobile.core;

import android.util.Xml;

import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserException;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.StringReader;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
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
 * against a fixed list, so unknown ones survive. Unknown elements, their
 * attributes, text and comments are preserved in document order.
 *
 * <p>Malformed XML, missing required attributes, invalid coordinates and DTD or
 * entity declarations are reported as {@link IOException}. The caller owns the
 * input stream.
 */
public final class CircXmlReader {

    private static final int MAX_UNKNOWN_DEPTH = 512;
    private static final String COMMENT_SENTINEL =
            "logisim-evolution-preserved-comment-9c4f2a";
    private static final String CDATA_SENTINEL =
            "logisim-evolution-preserved-cdata-9c4f2a";

    private CircXmlReader() {
    }

    /** Reads a project from {@code input}; the stream is not closed. */
    public static CircProject read(InputStream input) throws IOException {
        Objects.requireNonNull(input, "input");
        final var bytes = readAllBytes(input);
        final var document = decodeDocument(bytes);
        rejectForbiddenDeclarations(document);
        try {
            final var parser = Xml.newPullParser();
            try {
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false);
                parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
            } catch (XmlPullParserException ignored) {
                // The platform parser may not expose every feature; parsing still works.
            }
            parser.setInput(new StringReader(protectMarkup(document)));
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
        final var prologue = new ArrayList<CircProject.XmlNode>();
        while (true) {
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Missing <project> root element");
            }
            if (event == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    prologue.add(parseSentinel(parser));
                    event = parser.next();
                    continue;
                }
                break;
            }
            if (event == XmlPullParser.COMMENT) {
                prologue.add(CircProject.XmlNode.comment(parser.getText()));
            } else if (event == XmlPullParser.CDSECT) {
                prologue.add(CircProject.XmlNode.cdata(parser.getText()));
            } else if (event == XmlPullParser.TEXT && parser.getText() != null
                    && !isWhitespace(parser.getText())) {
                prologue.add(CircProject.XmlNode.text(parser.getText()));
            }
            event = parser.next();
        }
        if (!"project".equals(parser.getName())) {
            throw new IOException("Expected <project> root but found <" + parser.getName() + ">");
        }

        final var attributes = readElementAttributes(parser);
        final var libraries = new ArrayList<CircProject.Library>();
        final var circuits = new ArrayList<CircProject.Circuit>();
        final var parts = new ArrayList<CircProject.XmlPart>();
        String mainCircuitName = null;
        Map<String, String> mainExtraAttributes = Map.of();
        List<CircProject.XmlNode> mainExtraChildren = List.of();

        event = parser.next();
        while (event != XmlPullParser.END_TAG) {
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    parts.add(CircProject.XmlPart.xml(parseSentinel(parser)));
                } else {
                    switch (parser.getName()) {
                        case "circuit" -> {
                            final var circuit = parseCircuit(parser);
                            circuits.add(circuit);
                            parts.add(CircProject.XmlPart.circuit(circuits.size() - 1));
                        }
                        case "lib" -> {
                            final var name = parser.getAttributeValue(null, "name");
                            final var desc = parser.getAttributeValue(null, "desc");
                            if (name == null || name.isEmpty()) {
                                throw new IOException(
                                        "Malformed .circ: <lib> is missing the name attribute");
                            }
                            final var node = captureElement(parser, 0);
                            final var extraAttributes = new LinkedHashMap<>(node.attributes());
                            extraAttributes.remove("desc");
                            extraAttributes.remove("name");
                            final var children = new ArrayList<CircProject.XmlNode>();
                            for (final var child : node.children()) {
                                if (child.kind() != CircProject.XmlNode.Kind.TEXT
                                        || !isWhitespace(child.text())) {
                                    children.add(child);
                                }
                            }
                            libraries.add(new CircProject.Library(desc == null ? "" : desc, name,
                                    extraAttributes, children));
                            parts.add(CircProject.XmlPart.library(libraries.size() - 1));
                        }
                        case "main" -> {
                            final var node = captureElement(parser, 0);
                            mainCircuitName = emptyToNull(node.attributes().get("name"));
                            final var extras = new LinkedHashMap<>(node.attributes());
                            extras.remove("name");
                            mainExtraAttributes = extras;
                            final var children = new ArrayList<CircProject.XmlNode>();
                            for (final var child : node.children()) {
                                if (child.kind() != CircProject.XmlNode.Kind.TEXT
                                        || !isWhitespace(child.text())) {
                                    children.add(child);
                                }
                            }
                            mainExtraChildren = children;
                            parts.add(CircProject.XmlPart.main());
                        }
                        default -> parts.add(CircProject.XmlPart.xml(captureElement(parser, 0)));
                    }
                }
            } else if (event == XmlPullParser.COMMENT) {
                parts.add(CircProject.XmlPart.xml(
                        CircProject.XmlNode.comment(parser.getText())));
            } else if (event == XmlPullParser.TEXT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.text(text)));
                }
            } else if (event == XmlPullParser.CDSECT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.cdata(text)));
                }
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside <project>");
            }
            event = parser.next();
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <project>");
        }

        int trailing = parser.next();
        final var epilogue = new ArrayList<CircProject.XmlNode>();
        while (trailing != XmlPullParser.END_DOCUMENT) {
            rejectForbiddenEvent(parser, trailing);
            if (trailing == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    epilogue.add(parseSentinel(parser));
                } else {
                    throw new IOException(
                            "Unexpected element after </project>: <" + parser.getName() + ">");
                }
            } else if (trailing == XmlPullParser.COMMENT) {
                epilogue.add(CircProject.XmlNode.comment(parser.getText()));
            } else if (trailing == XmlPullParser.CDSECT) {
                epilogue.add(CircProject.XmlNode.cdata(parser.getText()));
            } else if (trailing == XmlPullParser.TEXT && parser.getText() != null
                    && !isWhitespace(parser.getText())) {
                epilogue.add(CircProject.XmlNode.text(parser.getText()));
            }
            trailing = parser.next();
        }
        return new CircProject(attributes, mainCircuitName, libraries, circuits, parts,
                mainExtraAttributes, mainExtraChildren, prologue, epilogue);
    }

    private static CircProject.Circuit parseCircuit(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var nameValue = parser.getAttributeValue(null, "name");
        if (nameValue == null || nameValue.isEmpty()) {
            throw new IOException("Malformed .circ: <circuit> is missing the name attribute");
        }
        final var name = nameValue;
        final var extraAttributes = extraAttributes(parser, "name");
        final var attributes = new LinkedHashMap<String, String>();
        final var components = new ArrayList<CircProject.Component>();
        final var wires = new ArrayList<CircProject.Wire>();
        final var parts = new ArrayList<CircProject.XmlPart>();

        int event = parser.next();
        while (event != XmlPullParser.END_TAG) {
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    parts.add(CircProject.XmlPart.xml(parseSentinel(parser)));
                } else {
                    switch (parser.getName()) {
                        case "a" -> {
                            final var key = readAttribute(attributes, parser);
                            if (key != null) {
                                parts.add(CircProject.XmlPart.attribute(key));
                            }
                        }
                        case "comp" -> {
                            final var component = parseComponent(parser, name);
                            components.add(component);
                            parts.add(CircProject.XmlPart.component(components.size() - 1));
                        }
                        case "wire" -> {
                            final var wire = parseWire(parser, name);
                            wires.add(wire);
                            parts.add(CircProject.XmlPart.wire(wires.size() - 1));
                        }
                        default -> parts.add(CircProject.XmlPart.xml(captureElement(parser, 0)));
                    }
                }
            } else if (event == XmlPullParser.COMMENT) {
                parts.add(CircProject.XmlPart.xml(
                        CircProject.XmlNode.comment(parser.getText())));
            } else if (event == XmlPullParser.TEXT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.text(text)));
                }
            } else if (event == XmlPullParser.CDSECT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.cdata(text)));
                }
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside <circuit name=\""
                        + name + "\">");
            }
            event = parser.next();
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <circuit name=\"" + name + "\">");
        }
        return new CircProject.Circuit(name, attributes, extraAttributes,
                components, wires, parts);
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
        final var extraAttributes = extraAttributes(parser, "lib", "name", "loc");

        final var attributes = new LinkedHashMap<String, String>();
        final var parts = new ArrayList<CircProject.XmlPart>();
        int event = parser.next();
        while (event != XmlPullParser.END_TAG) {
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    parts.add(CircProject.XmlPart.xml(parseSentinel(parser)));
                } else if ("a".equals(parser.getName())) {
                    final var key = readAttribute(attributes, parser);
                    if (key != null) {
                        parts.add(CircProject.XmlPart.attribute(key));
                    }
                } else {
                    parts.add(CircProject.XmlPart.xml(captureElement(parser, 0)));
                }
            } else if (event == XmlPullParser.COMMENT) {
                parts.add(CircProject.XmlPart.xml(
                        CircProject.XmlNode.comment(parser.getText())));
            } else if (event == XmlPullParser.TEXT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.text(text)));
                }
            } else if (event == XmlPullParser.CDSECT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    parts.add(CircProject.XmlPart.xml(CircProject.XmlNode.cdata(text)));
                }
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside <comp name=\""
                        + name + "\">");
            }
            event = parser.next();
        }
        if (event != XmlPullParser.END_TAG) {
            throw new IOException("Unexpected end of document inside <comp name=\"" + name + "\">");
        }
        return new CircProject.Component(lib, name, location, attributes,
                extraAttributes, parts);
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
        final var extraAttributes = extraAttributes(parser, "from", "to");
        final var extraChildren = new ArrayList<CircProject.XmlNode>();

        int event = parser.next();
        while (event != XmlPullParser.END_TAG) {
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.START_TAG) {
                extraChildren.add(captureElement(parser, 0));
            } else if (event == XmlPullParser.COMMENT) {
                extraChildren.add(CircProject.XmlNode.comment(parser.getText()));
            } else if (event == XmlPullParser.TEXT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    extraChildren.add(CircProject.XmlNode.text(text));
                }
            } else if (event == XmlPullParser.CDSECT) {
                final var text = parser.getText();
                if (text != null && !isWhitespace(text)) {
                    extraChildren.add(CircProject.XmlNode.cdata(text));
                }
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside <wire>");
            }
            event = parser.next();
        }
        return new CircProject.Wire(from, to, extraAttributes, extraChildren);
    }

    private static Map<String, String> extraAttributes(XmlPullParser parser,
            String... knownNames) {
        final var attributes = readElementAttributes(parser);
        for (final var name : knownNames) {
            attributes.remove(name);
        }
        return attributes;
    }

    private static String readAttribute(Map<String, String> attributes, XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var name = parser.getAttributeValue(null, "name");
        if (name == null || name.isEmpty()) {
            throw new IOException("Malformed .circ: <a> element is missing the name attribute");
        }
        final var value = parser.getAttributeValue(null, "val");
        final var existed = attributes.containsKey(name);
        if (value != null) {
            attributes.put(name, value);
            skipElement(parser);
        } else {
            attributes.put(name, readElementText(parser));
        }
        return existed ? null : name;
    }

    private static CircProject.XmlNode captureElement(XmlPullParser parser, int depth)
            throws IOException, XmlPullParserException {
        if (isSentinel(parser)) {
            return parseSentinel(parser);
        }
        if (depth > MAX_UNKNOWN_DEPTH) {
            throw new IOException("Malformed .circ XML: unknown element nesting is too deep");
        }
        final var name = parser.getName();
        final var attributes = readElementAttributes(parser);
        final var children = new ArrayList<CircProject.XmlNode>();
        int event = parser.next();
        while (event != XmlPullParser.END_TAG) {
            rejectForbiddenEvent(parser, event);
            switch (event) {
                case XmlPullParser.START_TAG ->
                        children.add(captureElement(parser, depth + 1));
                case XmlPullParser.TEXT ->
                        children.add(CircProject.XmlNode.text(
                                parser.getText() == null ? "" : parser.getText()));
                case XmlPullParser.CDSECT ->
                        children.add(CircProject.XmlNode.cdata(
                                parser.getText() == null ? "" : parser.getText()));
                case XmlPullParser.COMMENT ->
                        children.add(CircProject.XmlNode.comment(
                                parser.getText() == null ? "" : parser.getText()));
                case XmlPullParser.END_DOCUMENT ->
                        throw new IOException("Unexpected end of document inside <" + name + ">");
                default -> {
                }
            }
            event = parser.next();
        }
        return CircProject.XmlNode.element(name, attributes, children);
    }

    private static boolean isSentinel(XmlPullParser parser) {
        final var name = parser.getName();
        return COMMENT_SENTINEL.equals(name) || CDATA_SENTINEL.equals(name);
    }

    private static CircProject.XmlNode parseSentinel(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        final var isComment = COMMENT_SENTINEL.equals(parser.getName());
        final var data = parser.getAttributeValue(null, "data");
        skipElement(parser);
        final String text;
        try {
            text = new String(Base64.getDecoder().decode(data == null ? "" : data),
                    StandardCharsets.UTF_8);
        } catch (IllegalArgumentException exception) {
            throw new IOException("Malformed .circ XML: invalid preserved node", exception);
        }
        return isComment
                ? CircProject.XmlNode.comment(text)
                : CircProject.XmlNode.cdata(text);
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

    private static void rejectForbiddenEvent(XmlPullParser parser, int event) throws IOException {
        if (event == XmlPullParser.DOCDECL) {
            throw new IOException("DTD declarations are not allowed in .circ XML");
        }
        if (event == XmlPullParser.ENTITY_REF) {
            throw new IOException("Entity references are not allowed in .circ XML: "
                    + parser.getName());
        }
    }

    private static void skipElement(XmlPullParser parser)
            throws IOException, XmlPullParserException {
        var depth = 1;
        while (depth > 0) {
            final var event = parser.next();
            rejectForbiddenEvent(parser, event);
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
            rejectForbiddenEvent(parser, event);
            if (event == XmlPullParser.START_TAG) {
                if (isSentinel(parser)) {
                    final var node = parseSentinel(parser);
                    if (node.kind() == CircProject.XmlNode.Kind.CDATA) {
                        text.append(node.text());
                    }
                } else {
                    depth++;
                }
            } else if (event == XmlPullParser.END_TAG) {
                depth--;
            } else if (event == XmlPullParser.TEXT || event == XmlPullParser.CDSECT) {
                final var chunk = parser.getText();
                if (chunk != null) {
                    text.append(chunk);
                }
            } else if (event == XmlPullParser.END_DOCUMENT) {
                throw new IOException("Unexpected end of document inside an element");
            }
        }
        return text.toString();
    }

    private static byte[] readAllBytes(InputStream input) throws IOException {
        final var output = new ByteArrayOutputStream();
        final var buffer = new byte[8192];
        int read;
        while ((read = input.read(buffer)) >= 0) {
            if (read > 0) {
                output.write(buffer, 0, read);
            }
        }
        return output.toByteArray();
    }

    private static String decodeDocument(byte[] bytes) {
        final int length = bytes.length;
        int offset = 0;
        Charset charset = null;
        if (length >= 3 && (bytes[0] & 0xFF) == 0xEF
                && (bytes[1] & 0xFF) == 0xBB && (bytes[2] & 0xFF) == 0xBF) {
            offset = 3;
            charset = StandardCharsets.UTF_8;
        } else if (length >= 2 && (bytes[0] & 0xFF) == 0xFF && (bytes[1] & 0xFF) == 0xFE) {
            offset = 2;
            charset = StandardCharsets.UTF_16LE;
        } else if (length >= 2 && (bytes[0] & 0xFF) == 0xFE && (bytes[1] & 0xFF) == 0xFF) {
            offset = 2;
            charset = StandardCharsets.UTF_16BE;
        } else if (length >= 2 && bytes[0] == 0 && bytes[1] == '<') {
            charset = StandardCharsets.UTF_16BE;
        } else if (length >= 2 && bytes[0] == '<' && bytes[1] == 0) {
            charset = StandardCharsets.UTF_16LE;
        }
        if (charset == null) {
            final var head = new String(bytes, 0, Math.min(length, 256),
                    StandardCharsets.ISO_8859_1);
            final int marker = head.indexOf("encoding");
            if (marker >= 0) {
                final int equals = head.indexOf('=', marker + 8);
                if (equals >= 0) {
                    int start = equals + 1;
                    while (start < head.length()
                            && Character.isWhitespace(head.charAt(start))) {
                        start++;
                    }
                    if (start < head.length()
                            && (head.charAt(start) == '"' || head.charAt(start) == '\'')) {
                        final char quote = head.charAt(start);
                        final int end = head.indexOf(quote, start + 1);
                        if (end > start + 1) {
                            try {
                                charset = Charset.forName(head.substring(start + 1, end).trim());
                            } catch (RuntimeException ignored) {
                                charset = null;
                            }
                        }
                    }
                }
            }
            if (charset == null) {
                charset = StandardCharsets.UTF_8;
            }
        }
        return new String(bytes, offset, length - offset, charset);
    }

    private static void rejectForbiddenDeclarations(String text) throws IOException {
        for (int i = 0; i < text.length(); ) {
            if (text.startsWith("<!--", i)) {
                final int end = text.indexOf("-->", i + 4);
                if (end < 0) {
                    return;
                }
                i = end + 3;
            } else if (text.startsWith("<![CDATA[", i)) {
                final int end = text.indexOf("]]>", i + 9);
                if (end < 0) {
                    return;
                }
                i = end + 3;
            } else if (text.startsWith("<?", i)) {
                final int end = text.indexOf("?>", i + 2);
                if (end < 0) {
                    return;
                }
                i = end + 2;
            } else if (text.startsWith("<!DOCTYPE", i) || text.startsWith("<!ENTITY", i)) {
                throw new IOException("DTD and entity declarations are not allowed in .circ XML");
            } else {
                i++;
            }
        }
    }

    private static String protectMarkup(String source) {
        final var output = new StringBuilder(source.length() + 64);
        for (int i = 0; i < source.length(); ) {
            if (source.startsWith("<!--", i)) {
                final int end = source.indexOf("-->", i + 4);
                if (end < 0) {
                    output.append(source, i, source.length());
                    break;
                }
                appendSentinel(output, COMMENT_SENTINEL, source.substring(i + 4, end));
                i = end + 3;
            } else if (source.startsWith("<![CDATA[", i)) {
                final int end = source.indexOf("]]>", i + 9);
                if (end < 0) {
                    output.append(source, i, source.length());
                    break;
                }
                appendSentinel(output, CDATA_SENTINEL, source.substring(i + 9, end));
                i = end + 3;
            } else if (source.startsWith("<?", i)) {
                final int end = source.indexOf("?>", i + 2);
                if (end < 0) {
                    output.append(source, i, source.length());
                    break;
                }
                output.append(source, i, end + 2);
                i = end + 2;
            } else {
                output.append(source.charAt(i));
                i++;
            }
        }
        return output.toString();
    }

    private static void appendSentinel(StringBuilder output, String tag, String text) {
        output.append('<').append(tag).append(" data=\"")
                .append(Base64.getEncoder().encodeToString(text.getBytes(StandardCharsets.UTF_8)))
                .append("\"/>");
    }

    private static boolean isWhitespace(String text) {
        for (int i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (c != ' ' && c != '\t' && c != '\r' && c != '\n') {
                return false;
            }
        }
        return true;
    }

    private static String emptyToNull(String value) {
        return value == null || value.isEmpty() ? null : value;
    }
}
