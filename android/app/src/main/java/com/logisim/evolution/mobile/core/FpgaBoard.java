package com.logisim.evolution.mobile.core;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;
import org.xml.sax.SAXException;

/**
 * Parsed upstream Logisim-evolution FPGA board description ({@code boards/*.xml}).
 *
 * <p>The model follows {@code com.cburch.logisim.fpga.file.BoardReaderClass} and
 * {@code FpgaIoInformationContainer}: the root element name is the board name;
 * {@code BoardInformation} holds the clock, FPGA part and unused-pin behavior;
 * and {@code IOComponents} (plus the legacy {@code PinsInformation},
 * {@code ButtonsInformation} and {@code LEDsInformation} sections) holds the
 * board I/O components and their FPGA pins.
 *
 * <p>Board XML has no separate connector element upstream. Connector/header
 * names such as {@code P1}, {@code JP1}, {@code GPIO0} or {@code VGA_RED} are
 * carried by the {@code Label} attribute of a {@code PortIo} or
 * {@code LocalBus} component, so the model exposes {@link Component#label()}
 * and {@link #labeledComponents()} instead of inventing board hardware.
 *
 * <p>Components whose type is unknown, whose rectangle is invalid or whose
 * {@code <Pin>} has no FPGA pin are skipped with an explicit warning, matching
 * the upstream reader treating them as unknown/unusable. Structural errors
 * (malformed XML, missing {@code BoardInformation}, missing clock/FPGA
 * parameters) throw {@link FpgaParseException} with the source name and a
 * readable reason.
 */
public final class FpgaBoard {

    /** Thrown when a board XML file cannot be parsed or is structurally incomplete. */
    public static final class FpgaParseException extends Exception {
        private final String sourceName;

        public FpgaParseException(String sourceName, String message) {
            super((sourceName == null || sourceName.isEmpty() ? "" : sourceName + ": ") + message);
            this.sourceName = sourceName == null ? "" : sourceName;
        }

        public FpgaParseException(String sourceName, String message, Throwable cause) {
            super((sourceName == null || sourceName.isEmpty() ? "" : sourceName + ": ") + message,
                    cause);
            this.sourceName = sourceName == null ? "" : sourceName;
        }

        public String sourceName() {
            return sourceName;
        }
    }

    /** FPGA clock definition from {@code <ClockInformation>}. */
    public record Clock(String pin, long frequencyHz, String ioStandard, String pullBehavior,
            Map<String, String> rawAttributes) {
        public Clock {
            rawAttributes = rawAttributes == null
                    ? Map.of() : Collections.unmodifiableMap(new LinkedHashMap<>(rawAttributes));
        }

        public double frequencyMHz() {
            return frequencyHz / 1_000_000.0;
        }
    }

    /** One physical board component and the FPGA pins it uses. */
    public static final class Component {
        private final int index;
        private final String type;
        private final String rawType;
        private final FpgaDirection direction;
        private final String label;
        private final List<Pin> pins;
        private final Map<String, String> attributes;

        Component(int index, String type, String rawType, FpgaDirection direction, String label,
                List<Pin> pins, Map<String, String> attributes) {
            this.index = index;
            this.type = type;
            this.rawType = rawType;
            this.direction = direction;
            this.label = label;
            this.pins = Collections.unmodifiableList(new ArrayList<>(pins));
            this.attributes = Collections.unmodifiableMap(new LinkedHashMap<>(attributes));
        }

        /** 0-based component order in the XML. */
        public int index() {
            return index;
        }

        /** Canonical upstream component type, for example {@code Led}, {@code Button}, {@code PortIo}. */
        public String type() {
            return type;
        }

        /** Type exactly as written in the XML, for example {@code LED} or {@code PortIO}. */
        public String rawType() {
            return rawType;
        }

        public FpgaDirection direction() {
            return direction;
        }

        /** {@code Label} attribute, or {@code null} when the component is unlabeled. */
        public String label() {
            return label;
        }

        public List<Pin> pins() {
            return pins;
        }

        public Map<String, String> attributes() {
            return attributes;
        }

        public String attribute(String name) {
            return name == null ? null : attributes.get(name);
        }

        /** True for multi-pin expansion/header components ({@code PortIo}, {@code LocalBus}). */
        public boolean isExpansionConnector() {
            return "PortIo".equals(type) || "LocalBus".equals(type);
        }
    }

    /** One FPGA pin occurrence on a board component. */
    public record Pin(String name, FpgaDirection direction, int componentIndex,
            int pinIndex, String componentType, String label, String ioStandard,
            String pullBehavior, String activityLevel, String driveStrength) {

        public Pin {
            name = name == null ? "" : name.trim();
            componentType = componentType == null ? "" : componentType;
            label = label == null || label.isBlank() ? null : label.trim();
            ioStandard = ioStandard == null || ioStandard.isBlank() ? null : ioStandard.trim();
            pullBehavior = pullBehavior == null || pullBehavior.isBlank()
                    ? null : pullBehavior.trim();
            activityLevel = activityLevel == null || activityLevel.isBlank()
                    ? null : activityLevel.trim();
            driveStrength = driveStrength == null || driveStrength.isBlank()
                    ? null : driveStrength.trim();
        }

        /** Normalized lookup key (trimmed, upper case). */
        public String key() {
            return normalizePin(name);
        }
    }

    private final String id;
    private final String name;
    private final String sourceName;
    private final String vendor;
    private final String family;
    private final String part;
    private final String packageName;
    private final String speedGrade;
    private final String flashName;
    private final int jtagPosition;
    private final int flashPosition;
    private final boolean usbTmc;
    private final Clock clock;
    private final String unusedPinsPullBehavior;
    private final Map<String, String> fpgaRawAttributes;
    private final List<Component> components;
    private final List<Pin> pins;
    private final Map<String, Pin> uniquePins;
    private final Set<String> ioStandards;
    private final List<String> warnings;

    private FpgaBoard(Builder builder) {
        this.id = builder.id;
        this.name = builder.name;
        this.sourceName = builder.sourceName;
        this.vendor = builder.vendor;
        this.family = builder.family;
        this.part = builder.part;
        this.packageName = builder.packageName;
        this.speedGrade = builder.speedGrade;
        this.flashName = builder.flashName;
        this.jtagPosition = builder.jtagPosition;
        this.flashPosition = builder.flashPosition;
        this.usbTmc = builder.usbTmc;
        this.clock = builder.clock;
        this.unusedPinsPullBehavior = builder.unusedPinsPullBehavior;
        this.fpgaRawAttributes = Collections.unmodifiableMap(
                new LinkedHashMap<>(builder.fpgaRawAttributes));
        this.components = Collections.unmodifiableList(new ArrayList<>(builder.components));
        final var allPins = new ArrayList<Pin>();
        final var unique = new LinkedHashMap<String, Pin>();
        final var standards = new LinkedHashSet<String>();
        for (final var component : this.components) {
            for (final var pin : component.pins()) {
                allPins.add(pin);
                unique.putIfAbsent(pin.key(), pin);
                if (pin.ioStandard() != null) {
                    standards.add(pin.ioStandard());
                }
            }
        }
        this.pins = Collections.unmodifiableList(allPins);
        this.uniquePins = Collections.unmodifiableMap(unique);
        this.ioStandards = Collections.unmodifiableSet(standards);
        this.warnings = Collections.unmodifiableList(new ArrayList<>(builder.warnings));
    }

    /** Normalizes a board pin name for case-insensitive lookup. */
    public static String normalizePin(String pin) {
        return pin == null ? "" : pin.trim().toUpperCase(Locale.ROOT);
    }

    /** Parses a board XML file. The board id is derived from the file name. */
    public static FpgaBoard parseFile(Path file) throws IOException, FpgaParseException {
        Objects.requireNonNull(file, "file");
        try (InputStream input = Files.newInputStream(file)) {
            return parse(input, file.getFileName().toString(),
                    stripExtension(file.getFileName().toString()));
        }
    }

    /** Parses board XML text; the board id defaults to the root element name. */
    public static FpgaBoard parseXml(String xml) throws FpgaParseException {
        return parseXml(xml, null, null);
    }

    /** Parses board XML text with an explicit source name and board id. */
    public static FpgaBoard parseXml(String xml, String sourceName, String boardId)
            throws FpgaParseException {
        Objects.requireNonNull(xml, "xml");
        final var text = !xml.isEmpty() && xml.charAt(0) == '\uFEFF' ? xml.substring(1) : xml;
        try (InputStream input = new ByteArrayInputStream(text.getBytes(StandardCharsets.UTF_8))) {
            return parse(input, sourceName, boardId);
        } catch (IOException exception) {
            throw new FpgaParseException(sourceName, "I/O error reading board XML", exception);
        }
    }

    /** Parses board XML from a stream. The stream is not closed. */
    public static FpgaBoard parse(InputStream input, String sourceName, String boardId)
            throws IOException, FpgaParseException {
        Objects.requireNonNull(input, "input");
        final Document document;
        try {
            document = newDocumentBuilder().parse(input);
        } catch (ParserConfigurationException exception) {
            throw new FpgaParseException(sourceName,
                    "cannot create hardened XML parser: " + exception.getMessage(), exception);
        } catch (SAXException exception) {
            throw new FpgaParseException(sourceName,
                    "malformed board XML: " + exception.getMessage(), exception);
        }
        final Element root = document.getDocumentElement();
        if (root == null) {
            throw new FpgaParseException(sourceName, "missing board root element");
        }
        final String rootName = root.getTagName();
        final Builder builder = new Builder();
        builder.name = rootName;
        builder.id = boardId != null && !boardId.isBlank() ? boardId : rootName;
        builder.sourceName = sourceName == null ? builder.id : sourceName;

        final List<Element> boardInfo = childElements(root, "BoardInformation");
        if (boardInfo.size() != 1) {
            throw new FpgaParseException(sourceName,
                    "expected exactly one <BoardInformation> element, found " + boardInfo.size());
        }
        parseBoardInformation(boardInfo.get(0), builder, sourceName);

        final var componentElements = new ArrayList<Element>();
        for (final var section : List.of("IOComponents", "PinsInformation",
                "ButtonsInformation", "LEDsInformation")) {
            final var sections = childElements(root, section);
            for (final var element : sections) {
                for (final var child : childElementList(element)) {
                    componentElements.add(child);
                }
            }
        }
        int componentIndex = 0;
        for (final var element : componentElements) {
            final var component = parseComponent(element, componentIndex, builder, sourceName);
            if (component != null) {
                builder.components.add(component);
                componentIndex++;
            }
        }
        return new FpgaBoard(builder);
    }

    private static DocumentBuilder newDocumentBuilder() throws ParserConfigurationException {
        final var factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(false);
        factory.setValidating(false);
        try {
            factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
            factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
            factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
            factory.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd",
                    false);
            factory.setXIncludeAware(false);
            factory.setExpandEntityReferences(false);
        } catch (ParserConfigurationException exception) {
            throw new ParserConfigurationException(
                    "XML parser does not support the required hardening features: "
                            + exception.getMessage());
        }
        final DocumentBuilder builder = factory.newDocumentBuilder();
        builder.setEntityResolver((publicId, systemId) -> {
            throw new SAXException("external entities are not allowed in board XML");
        });
        builder.setErrorHandler(new org.xml.sax.ErrorHandler() {
            @Override
            public void warning(org.xml.sax.SAXParseException exception) {
                // Non-fatal parser warnings do not invalidate the board.
            }

            @Override
            public void error(org.xml.sax.SAXParseException exception) throws SAXException {
                throw exception;
            }

            @Override
            public void fatalError(org.xml.sax.SAXParseException exception)
                    throws SAXException {
                throw exception;
            }
        });
        return builder;
    }

    private static void parseBoardInformation(Element boardInfo, Builder builder,
            String sourceName) throws FpgaParseException {
        final List<Element> clocks = childElements(boardInfo, "ClockInformation");
        if (clocks.size() != 1) {
            throw new FpgaParseException(sourceName,
                    "expected exactly one <ClockInformation> element, found " + clocks.size());
        }
        final var clockAttributes = attributesOf(clocks.get(0));
        final String clockPin = trimmed(clockAttributes.get("FPGApin"));
        if (clockPin == null || clockPin.isEmpty()) {
            throw new FpgaParseException(sourceName,
                    "<ClockInformation> is missing the FPGApin attribute");
        }
        final String frequencyText = trimmed(clockAttributes.get("Frequency"));
        if (frequencyText == null || frequencyText.isEmpty()) {
            throw new FpgaParseException(sourceName,
                    "<ClockInformation> is missing the Frequency attribute");
        }
        final long frequency;
        try {
            frequency = Long.parseLong(frequencyText);
        } catch (NumberFormatException exception) {
            throw new FpgaParseException(sourceName,
                    "<ClockInformation> has invalid Frequency '" + frequencyText + "'", exception);
        }
        if (frequency < 0) {
            throw new FpgaParseException(sourceName,
                    "<ClockInformation> has negative Frequency " + frequency);
        }
        final String clockPull = requireAttribute(sourceName, "<ClockInformation>",
                clockAttributes, "PullBehavior");
        final String clockStandard = requireAttribute(sourceName, "<ClockInformation>",
                clockAttributes, "IOStandard");
        builder.clock = new Clock(clockPin, frequency, clockStandard, clockPull, clockAttributes);

        final List<Element> fpgaElements = childElements(boardInfo, "FPGAInformation");
        if (fpgaElements.size() != 1) {
            throw new FpgaParseException(sourceName,
                    "expected exactly one <FPGAInformation> element, found " + fpgaElements.size());
        }
        final var fpga = attributesOf(fpgaElements.get(0));
        builder.fpgaRawAttributes.putAll(fpga);
        builder.vendor = requireAttribute(sourceName, "<FPGAInformation>", fpga, "Vendor");
        builder.part = requireAttribute(sourceName, "<FPGAInformation>", fpga, "Part");
        builder.family = requireAttribute(sourceName, "<FPGAInformation>", fpga, "Family");
        builder.packageName = requireAttribute(sourceName, "<FPGAInformation>", fpga, "Package");
        builder.speedGrade = requireAttribute(sourceName, "<FPGAInformation>", fpga,
                "Speedgrade");
        final String usbText = trimmed(fpga.get("USBTMC"));
        builder.usbTmc = usbText != null && Boolean.parseBoolean(usbText);
        builder.jtagPosition = parseOptionalInt(fpga.get("JTAGPos"), 1);
        builder.flashPosition = parseOptionalInt(fpga.get("FlashPos"), 2);
        final String flash = trimmed(fpga.get("FlashName"));
        builder.flashName = flash == null ? "" : flash;

        final List<Element> unused = childElements(boardInfo, "UnusedPins");
        if (unused.size() != 1) {
            throw new FpgaParseException(sourceName,
                    "expected exactly one <UnusedPins> element, found " + unused.size());
        }
        builder.unusedPinsPullBehavior = requireAttribute(sourceName, "<UnusedPins>",
                attributesOf(unused.get(0)), "PullBehavior");
    }

    private static Component parseComponent(Element element, int componentIndex, Builder builder,
            String sourceName) {
        final String rawType = element.getTagName();
        final String type = canonicalType(rawType);
        if (type == null) {
            builder.warnings.add("skipped component <" + rawType
                    + ">: unknown upstream I/O component type");
            return null;
        }
        final var attributes = attributesOf(element);
        final Integer[] rect = parseRectangle(attributes.get("Rect_x_y_w_h"));
        if (rect == null) {
            builder.warnings.add("skipped component <" + rawType + "> at index "
                    + componentIndex + ": missing or invalid Rect_x_y_w_h");
            return null;
        }
        final String label = trimmed(attributes.get("Label"));
        final String ioStandard = trimmed(attributes.get("FPGAPinIOStandard"));
        final String pull = trimmed(attributes.get("FPGAPinPullBehavior"));
        final String activity = trimmed(attributes.get("ActivityLevel"));
        final String drive = trimmed(attributes.get("FPGAPinDriveStrength"));

        final var pinEntries = new ArrayList<PinEntry>();
        addPinSet(attributes.get("InputPinSet"), FpgaDirection.INPUT, pinEntries);
        addPinSet(attributes.get("OutputPinSet"), FpgaDirection.OUTPUT, pinEntries);
        addPinSet(attributes.get("BiDirPinSet"), FpgaDirection.BIDIRECTIONAL, pinEntries);
        if (pinEntries.isEmpty()) {
            final String single = trimmed(attributes.get("FPGAPinName"));
            if (single != null && !single.isEmpty()) {
                pinEntries.add(new PinEntry(single, defaultSingleDirection(type)));
            } else {
                final var indexed = new ArrayList<IndexedPin>();
                for (final var entry : attributes.entrySet()) {
                    if (entry.getKey().startsWith("FPGAPin_")) {
                        final String suffix = entry.getKey().substring("FPGAPin_".length());
                        try {
                            final int order = Integer.parseInt(suffix);
                            final String pinName = trimmed(entry.getValue());
                            if (pinName != null && !pinName.isEmpty()) {
                                indexed.add(new IndexedPin(order, pinName));
                            }
                        } catch (NumberFormatException ignored) {
                            builder.warnings.add("ignored invalid pin attribute "
                                    + entry.getKey() + " on <" + rawType + ">");
                        }
                    }
                }
                indexed.sort(java.util.Comparator.comparingInt(IndexedPin::order));
                final var defaults = defaultDirections(type);
                for (int i = 0; i < indexed.size(); i++) {
                    final FpgaDirection direction = i < defaults.size()
                            ? defaults.get(i) : FpgaDirection.BIDIRECTIONAL;
                    pinEntries.add(new PinEntry(indexed.get(i).name, direction));
                }
            }
        }

        if (pinEntries.isEmpty()) {
            if ("Pin".equals(type)) {
                builder.warnings.add("skipped <Pin> component at index " + componentIndex
                        + ": no FPGA pin assigned");
                return null;
            }
            builder.warnings.add("component <" + rawType + "> at index " + componentIndex
                    + " has no FPGA pins");
        }

        final var pins = new ArrayList<Pin>();
        for (int i = 0; i < pinEntries.size(); i++) {
            final var entry = pinEntries.get(i);
            final String pinName = entry.name.trim();
            if (pinName.isEmpty()) {
                builder.warnings.add("skipped empty pin on component <" + rawType + ">");
                continue;
            }
            pins.add(new Pin(pinName, entry.direction, componentIndex, i, type, label,
                    ioStandard, pull, activity, drive));
        }
        final FpgaDirection direction = componentDirection(pins);
        return new Component(componentIndex, type, rawType, direction, label, pins, attributes);
    }

    private record PinEntry(String name, FpgaDirection direction) {
    }

    private record IndexedPin(int order, String name) {
    }

    private static void addPinSet(String value, FpgaDirection direction,
            List<PinEntry> entries) {
        if (value == null || value.isBlank()) {
            return;
        }
        for (final var token : value.split(",", -1)) {
            final String pin = token.trim();
            if (!pin.isEmpty()) {
                entries.add(new PinEntry(pin, direction));
            }
        }
    }

    private static FpgaDirection componentDirection(List<Pin> pins) {
        if (pins.isEmpty()) {
            return FpgaDirection.UNKNOWN;
        }
        boolean hasInput = false;
        boolean hasOutput = false;
        boolean hasBidir = false;
        for (final var pin : pins) {
            switch (pin.direction()) {
                case INPUT -> hasInput = true;
                case OUTPUT -> hasOutput = true;
                case BIDIRECTIONAL -> hasBidir = true;
            }
        }
        if (hasBidir) {
            return FpgaDirection.BIDIRECTIONAL;
        }
        if (hasInput && !hasOutput) {
            return FpgaDirection.INPUT;
        }
        if (hasOutput && !hasInput) {
            return FpgaDirection.OUTPUT;
        }
        return FpgaDirection.BIDIRECTIONAL;
    }

    private static String canonicalType(String rawType) {
        if (rawType == null) {
            return null;
        }
        final String lower = rawType.toLowerCase(Locale.ROOT);
        return switch (lower) {
            case "led" -> "Led";
            case "button" -> "Button";
            case "pin" -> "Pin";
            case "sevensegment" -> "SevenSegment";
            case "sevensegmentnodp" -> "SevenSegmentNoDp";
            case "sevensegmentscanning" -> "SevenSegmentScanning";
            case "dipswitch" -> "DIPSwitch";
            case "rgbled" -> "RgbLed";
            case "ledarray" -> "LedArray";
            case "portio" -> "PortIo";
            case "localbus" -> "LocalBus";
            default -> null;
        };
    }

    private static FpgaDirection defaultSingleDirection(String type) {
        final var defaults = defaultDirections(type);
        return defaults.isEmpty() ? FpgaDirection.BIDIRECTIONAL : defaults.get(0);
    }

    private static List<FpgaDirection> defaultDirections(String type) {
        final var result = new ArrayList<FpgaDirection>();
        final int input = switch (type) {
            case "Button" -> 1;
            case "DIPSwitch" -> 8;
            case "LocalBus" -> 13;
            default -> 0;
        };
        final int output = switch (type) {
            case "Led" -> 1;
            case "SevenSegment" -> 8;
            case "SevenSegmentNoDp" -> 7;
            case "RgbLed" -> 3;
            case "LocalBus" -> 2;
            case "LedArray" -> 16;
            case "SevenSegmentScanning" -> 9;
            default -> 0;
        };
        final int bidir = switch (type) {
            case "PortIo" -> 8;
            case "LocalBus" -> 16;
            case "Pin" -> 1;
            default -> 0;
        };
        for (int i = 0; i < input; i++) {
            result.add(FpgaDirection.INPUT);
        }
        for (int i = 0; i < output; i++) {
            result.add(FpgaDirection.OUTPUT);
        }
        for (int i = 0; i < bidir; i++) {
            result.add(FpgaDirection.BIDIRECTIONAL);
        }
        return result;
    }

    private static Integer[] parseRectangle(String value) {
        if (value == null) {
            return null;
        }
        final var parts = value.split(",");
        if (parts.length != 4) {
            return null;
        }
        try {
            final int x = Integer.parseInt(parts[0].trim());
            final int y = Integer.parseInt(parts[1].trim());
            final int width = Integer.parseInt(parts[2].trim());
            final int height = Integer.parseInt(parts[3].trim());
            if (x < 0 || y < 0 || width < 1 || height < 1) {
                return null;
            }
            return new Integer[] {x, y, width, height};
        } catch (NumberFormatException exception) {
            return null;
        }
    }

    private static String requireAttribute(String sourceName, String elementName,
            Map<String, String> attributes, String name) throws FpgaParseException {
        final String value = trimmed(attributes.get(name));
        if (value == null || value.isEmpty()) {
            throw new FpgaParseException(sourceName,
                    elementName + " is missing the " + name + " attribute");
        }
        return value;
    }

    private static int parseOptionalInt(String value, int fallback) {
        final String text = trimmed(value);
        if (text == null || text.isEmpty()) {
            return fallback;
        }
        try {
            return Integer.parseInt(text);
        } catch (NumberFormatException exception) {
            return fallback;
        }
    }

    private static String trimmed(String value) {
        return value == null ? null : value.trim();
    }

    private static String stripExtension(String fileName) {
        if (fileName == null) {
            return null;
        }
        final int dot = fileName.lastIndexOf('.');
        return dot > 0 ? fileName.substring(0, dot) : fileName;
    }

    private static Map<String, String> attributesOf(Element element) {
        final var result = new LinkedHashMap<String, String>();
        final var attributes = element.getAttributes();
        for (int i = 0; i < attributes.getLength(); i++) {
            final Node attribute = attributes.item(i);
            result.put(attribute.getNodeName(), attribute.getNodeValue());
        }
        return result;
    }

    private static List<Element> childElements(Element parent, String tagName) {
        final var result = new ArrayList<Element>();
        final NodeList children = parent.getChildNodes();
        for (int i = 0; i < children.getLength(); i++) {
            final Node child = children.item(i);
            if (child.getNodeType() == Node.ELEMENT_NODE
                    && child.getNodeName().equals(tagName)) {
                result.add((Element) child);
            }
        }
        return result;
    }

    private static List<Element> childElementList(Element parent) {
        final var result = new ArrayList<Element>();
        final NodeList children = parent.getChildNodes();
        for (int i = 0; i < children.getLength(); i++) {
            final Node child = children.item(i);
            if (child.getNodeType() == Node.ELEMENT_NODE) {
                result.add((Element) child);
            }
        }
        return result;
    }

    private static final class Builder {
        String id;
        String name;
        String sourceName;
        String vendor;
        String family;
        String part;
        String packageName;
        String speedGrade;
        String flashName = "";
        int jtagPosition = 1;
        int flashPosition = 2;
        boolean usbTmc;
        Clock clock;
        String unusedPinsPullBehavior;
        final Map<String, String> fpgaRawAttributes = new LinkedHashMap<>();
        final List<Component> components = new ArrayList<>();
        final List<String> warnings = new ArrayList<>();
    }

    /** Board id used by the catalog (file stem, for example {@code DE0_CV}). */
    public String id() {
        return id;
    }

    /** Board name from the root XML element (for example {@code DE0-CV}). */
    public String name() {
        return name;
    }

    public String sourceName() {
        return sourceName;
    }

    public String vendor() {
        return vendor;
    }

    public String family() {
        return family;
    }

    public String part() {
        return part;
    }

    public String packageName() {
        return packageName;
    }

    public String speedGrade() {
        return speedGrade;
    }

    public String flashName() {
        return flashName;
    }

    public int jtagPosition() {
        return jtagPosition;
    }

    public int flashPosition() {
        return flashPosition;
    }

    public boolean usbTmc() {
        return usbTmc;
    }

    public Clock clock() {
        return clock;
    }

    public String unusedPinsPullBehavior() {
        return unusedPinsPullBehavior;
    }

    public Map<String, String> fpgaRawAttributes() {
        return Collections.unmodifiableMap(fpgaRawAttributes);
    }

    public List<Component> components() {
        return components;
    }

    /** All pin occurrences in component order (duplicates across components retained). */
    public List<Pin> pins() {
        return pins;
    }

    /** Distinct physical board pins keyed by normalized pin name. */
    public Map<String, Pin> uniquePins() {
        return uniquePins;
    }

    /** IO standards declared on board components, in first-seen order. */
    public Set<String> ioStandards() {
        return ioStandards;
    }

    /** Non-fatal issues found while loading the board (for example skipped components). */
    public List<String> warnings() {
        return warnings;
    }

    public int totalPins() {
        return pins.size();
    }

    public int uniquePinCount() {
        return uniquePins.size();
    }

    public int componentCount() {
        return components.size();
    }

    /** Finds a board pin by name (case-insensitive, surrounding whitespace ignored). */
    public Pin pin(String pinName) {
        return uniquePins.get(normalizePin(pinName));
    }

    public boolean hasPin(String pinName) {
        return pin(pinName) != null;
    }

    /** Components carrying the given {@code Label}, in document order. */
    public List<Component> labeledComponents(String label) {
        if (label == null) {
            return List.of();
        }
        final var result = new ArrayList<Component>();
        for (final var component : components) {
            if (label.equals(component.label())) {
                result.add(component);
            }
        }
        return result;
    }

    /** All components with a non-empty {@code Label}, in document order. */
    public List<Component> labeledComponents() {
        final var result = new ArrayList<Component>();
        for (final var component : components) {
            if (component.label() != null) {
                result.add(component);
            }
        }
        return result;
    }

    /** Expansion/header components ({@code PortIo}, {@code LocalBus}). */
    public List<Component> expansionConnectors() {
        final var result = new ArrayList<Component>();
        for (final var component : components) {
            if (component.isExpansionConnector()) {
                result.add(component);
            }
        }
        return result;
    }

    @Override
    public String toString() {
        return "FpgaBoard{id=" + id + ", vendor=" + vendor + ", part=" + part
                + ", components=" + componentCount() + ", pins=" + totalPins() + "}";
    }
}
