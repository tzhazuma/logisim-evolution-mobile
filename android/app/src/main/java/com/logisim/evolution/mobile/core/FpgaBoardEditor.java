package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Editable draft model, validation, deterministic XML serialization and
 * catalog saving for Logisim-evolution FPGA board resources.
 *
 * <p>All operations are in-memory and return diagnostics instead of silently
 * mutating invalid state. Serialization emits the upstream board XML schema
 * accepted by {@link FpgaBoard} / {@link FpgaBoardCatalog}.
 */
public final class FpgaBoardEditor {

    public static final List<String> IO_STANDARDS = List.of(
            "Default", "LVCMOS12", "LVCMOS15", "LVCMOS18", "LVCMOS25", "LVCMOS33", "LVTTL");
    public static final List<String> PULL_BEHAVIORS = List.of(
            "Float", "Pull Up", "Pull Down");
    public static final List<String> ACTIVITY_LEVELS = List.of(
            "Active low", "Active high");
    public static final List<String> DRIVE_STRENGTHS = List.of(
            "Default", "2 mA", "4 mA", "8 mA", "16 mA", "24 mA");
    public static final List<String> COMPONENT_TYPES = List.of(
            "Led", "Button", "Pin", "SevenSegment", "SevenSegmentNoDp",
            "SevenSegmentScanning", "DIPSwitch", "RgbLed", "LedArray", "PortIo",
            "LocalBus");

    /** Pin direction as used by the upstream pin-set attributes. */
    public enum Direction {
        INPUT("input"), OUTPUT("output"), BIDIRECTIONAL("bidir");

        private final String xmlName;

        Direction(String xmlName) {
            this.xmlName = xmlName;
        }

        public String xmlName() {
            return xmlName;
        }

        /** Parses {@code input}/{@code output}/{@code bidir}; returns null when unknown. */
        public static Direction fromString(String value) {
            if (value == null) {
                return null;
            }
            return switch (value.trim().toLowerCase(Locale.ROOT)) {
                case "input" -> INPUT;
                case "output" -> OUTPUT;
                case "bidir", "bidirectional", "inout" -> BIDIRECTIONAL;
                default -> null;
            };
        }
    }

    /** One validation or editing diagnostic. */
    public static final class Diagnostic {
        private final String code;
        private final String path;
        private final String message;

        public Diagnostic(String code, String path, String message) {
            this.code = code == null ? "" : code;
            this.path = path == null ? "" : path;
            this.message = message == null ? "" : message;
        }

        public String code() {
            return code;
        }

        public String path() {
            return path;
        }

        public String message() {
            return message;
        }

        @Override
        public String toString() {
            return code + (path.isEmpty() ? "" : " at " + path) + ": " + message;
        }
    }

    /** Thrown when serialization/saving is attempted on an invalid draft. */
    public static final class EditorException extends Exception {
        private final List<Diagnostic> diagnostics;

        public EditorException(List<Diagnostic> diagnostics) {
            super(formatDiagnostics(diagnostics));
            this.diagnostics = Collections.unmodifiableList(new ArrayList<>(diagnostics));
        }

        public List<Diagnostic> diagnostics() {
            return diagnostics;
        }
    }

    private static String formatDiagnostics(List<Diagnostic> diagnostics) {
        final var text = new StringBuilder("FPGA board draft is invalid:");
        for (final var diagnostic : diagnostics) {
            text.append("\n  ").append(diagnostic);
        }
        return text.toString();
    }

    /** Mutable editable pin of a board IO component. */
    public static final class DraftPin {
        public String name;
        public Direction direction;
        public String ioStandard;
        public String pullBehavior;
        public String activityLevel;
        public String driveStrength;
        public String label;
        public String componentLabel;
        public String busName;

        public DraftPin(String name, Direction direction) {
            this(name, direction, "Default", "Default", "", "Default");
        }

        public DraftPin(String name, Direction direction, String ioStandard,
                String pullBehavior, String activityLevel, String driveStrength) {
            this.name = name == null ? "" : name.trim();
            this.direction = direction;
            this.ioStandard = blankToDefault(ioStandard, "Default");
            this.pullBehavior = blankToDefault(pullBehavior, "Default");
            this.activityLevel = activityLevel == null ? "" : activityLevel.trim();
            this.driveStrength = blankToDefault(driveStrength, "Default");
            this.label = "";
            this.componentLabel = "";
            this.busName = "";
        }

        public DraftPin copy() {
            final var copy = new DraftPin(name, direction, ioStandard, pullBehavior,
                    activityLevel, driveStrength);
            copy.label = label;
            copy.componentLabel = componentLabel;
            copy.busName = busName;
            return copy;
        }
    }

    /** Mutable editable board IO component (button, LED, expansion header, ...). */
    public static final class DraftComponent {
        public String tag;
        public String label;
        public int x;
        public int y;
        public int width = 8;
        public int height = 8;
        public final Map<String, String> attributes = new LinkedHashMap<>();
        public final List<DraftPin> pins = new ArrayList<>();

        public DraftComponent(String tag, String label) {
            this.tag = tag == null ? "" : tag.trim();
            this.label = label == null ? "" : label.trim();
        }

        /** Component direction derived from its pins. */
        public String direction() {
            boolean hasInput = false;
            boolean hasOutput = false;
            boolean hasBidir = false;
            for (final var pin : pins) {
                if (pin.direction == null) {
                    continue;
                }
                switch (pin.direction) {
                    case INPUT -> hasInput = true;
                    case OUTPUT -> hasOutput = true;
                    case BIDIRECTIONAL -> hasBidir = true;
                }
            }
            if (pins.isEmpty()) {
                return "unknown";
            }
            if (hasBidir) {
                return "bidir";
            }
            if (hasInput && !hasOutput) {
                return "input";
            }
            if (hasOutput && !hasInput) {
                return "output";
            }
            return "mixed";
        }
    }

    /** Mutable editable board draft. */
    public static final class DraftBoard {
        public String id = "";
        public String name = "";
        public String vendor = "";
        public String family = "";
        public String part = "";
        public String packageName = "";
        public String speedGrade = "";
        public String temperature = "";
        public String flashName = "";
        public int jtagPosition = 1;
        public int flashPosition = 2;
        public boolean usbTmc = false;
        public String clockPin = "";
        public long clockFrequencyHz = 100_000_000L;
        public String clockIoStandard = "LVCMOS33";
        public String clockPullBehavior = "Float";
        /** Board-level default IO standard applied to new components/pins. */
        public String defaultIoStandard = "LVCMOS33";
        /** Board-level pull behavior ({@code <UnusedPins PullBehavior>}). */
        public String unusedPinsPullBehavior = "Float";
        public final List<DraftComponent> components = new ArrayList<>();
    }

    private final DraftBoard board;

    public FpgaBoardEditor(DraftBoard board) {
        this.board = Objects.requireNonNull(board, "board");
    }

    public DraftBoard board() {
        return board;
    }

    /** Converts an existing parsed board into an editable draft. */
    public static DraftBoard draftFromBoard(FpgaBoard source) {
        Objects.requireNonNull(source, "source");
        final var draft = new DraftBoard();
        draft.id = source.id();
        draft.name = source.name();
        draft.vendor = source.vendor();
        draft.family = source.family();
        draft.part = source.part();
        draft.packageName = source.packageName();
        draft.speedGrade = source.speedGrade();
        draft.flashName = source.flashName();
        draft.jtagPosition = source.jtagPosition();
        draft.flashPosition = source.flashPosition();
        draft.usbTmc = source.usbTmc();
        draft.clockPin = source.clock().pin();
        draft.clockFrequencyHz = source.clock().frequencyHz();
        draft.clockIoStandard = source.clock().ioStandard();
        draft.clockPullBehavior = source.clock().pullBehavior();
        draft.unusedPinsPullBehavior = source.unusedPinsPullBehavior();
        draft.defaultIoStandard = source.clock().ioStandard();
        draft.temperature = "";
        final String temp = source.fpgaRawAttributes().get("Temperature");
        if (temp != null) {
            draft.temperature = temp.trim();
        }
        for (final var component : source.components()) {
            final var draftComponent = new DraftComponent(component.rawType(), component.label());
            final var rect = parseRect(component.attributes().get("Rect_x_y_w_h"));
            if (rect != null) {
                draftComponent.x = rect[0];
                draftComponent.y = rect[1];
                draftComponent.width = rect[2];
                draftComponent.height = rect[3];
            }
            for (final var entry : component.attributes().entrySet()) {
                draftComponent.attributes.put(entry.getKey(), entry.getValue());
            }
            for (final var pin : component.pins()) {
                final var draftPin = new DraftPin(pin.name(), fromDirection(pin.direction()),
                        pin.ioStandard() == null ? "Default" : pin.ioStandard(),
                        pin.pullBehavior() == null ? "Default" : pin.pullBehavior(),
                        pin.activityLevel() == null ? "" : pin.activityLevel(),
                        pin.driveStrength() == null ? "Default" : pin.driveStrength());
                final String componentLabel = component.label() == null ? "" : component.label();
                draftPin.label = componentLabel;
                draftPin.componentLabel = componentLabel;
                draftPin.busName = componentLabel;
                draftComponent.pins.add(draftPin);
            }
            draft.components.add(draftComponent);
        }
        return draft;
    }

    public static FpgaBoardEditor forBoard(FpgaBoard source) {
        return new FpgaBoardEditor(draftFromBoard(source));
    }

    public static FpgaBoardEditor create(DraftBoard draft) {
        return new FpgaBoardEditor(draft);
    }

    private static Direction fromDirection(FpgaDirection direction) {
        if (direction == null) {
            return Direction.BIDIRECTIONAL;
        }
        return switch (direction) {
            case INPUT -> Direction.INPUT;
            case OUTPUT -> Direction.OUTPUT;
            case BIDIRECTIONAL -> Direction.BIDIRECTIONAL;
            default -> Direction.BIDIRECTIONAL;
        };
    }

    private static FpgaDirection toDirection(Direction direction) {
        if (direction == null) {
            return FpgaDirection.BIDIRECTIONAL;
        }
        return switch (direction) {
            case INPUT -> FpgaDirection.INPUT;
            case OUTPUT -> FpgaDirection.OUTPUT;
            case BIDIRECTIONAL -> FpgaDirection.BIDIRECTIONAL;
        };
    }

    private static String blankToDefault(String value, String fallback) {
        return value == null || value.isBlank() ? fallback : value.trim();
    }

    private static Integer[] parseRect(String value) {
        if (value == null) {
            return null;
        }
        final var parts = value.split(",");
        if (parts.length != 4) {
            return null;
        }
        try {
            return new Integer[] {
                Integer.parseInt(parts[0].trim()), Integer.parseInt(parts[1].trim()),
                Integer.parseInt(parts[2].trim()), Integer.parseInt(parts[3].trim())
            };
        } catch (NumberFormatException exception) {
            return null;
        }
    }

    private static String normalizePin(String name) {
        return name == null ? "" : name.trim().toUpperCase(Locale.ROOT);
    }

    private static String canonicalType(String tag) {
        if (tag == null) {
            return null;
        }
        for (final var type : COMPONENT_TYPES) {
            if (type.equalsIgnoreCase(tag.trim())) {
                return type;
            }
        }
        return null;
    }

    private static boolean isKnown(List<String> values, String value) {
        return value != null && values.contains(value);
    }

    /** Pin pull behavior accepts {@code Default} as the sentinel for an omitted attribute. */
    private static boolean isKnownPinPull(String value) {
        return "Default".equals(value) || isKnown(PULL_BEHAVIORS, value);
    }

    /** Finds the first pin occurrence by name (case-insensitive). */
    public DraftPin findPin(String pinName) {
        final String wanted = normalizePin(pinName);
        if (wanted.isEmpty()) {
            return null;
        }
        for (final var component : board.components) {
            for (final var pin : component.pins) {
                if (normalizePin(pin.name).equals(wanted)) {
                    return pin;
                }
            }
        }
        return null;
    }

    /** Finds the component index carrying the pin, or -1. */
    public int componentIndexOfPin(String pinName) {
        final String wanted = normalizePin(pinName);
        for (int i = 0; i < board.components.size(); i++) {
            for (final var pin : board.components.get(i).pins) {
                if (normalizePin(pin.name).equals(wanted)) {
                    return i;
                }
            }
        }
        return -1;
    }

    public int findComponentIndex(String label) {
        if (label == null) {
            return -1;
        }
        for (int i = 0; i < board.components.size(); i++) {
            if (label.equals(board.components.get(i).label)) {
                return i;
            }
        }
        return -1;
    }

    private DraftPin locatePin(int componentIndex, String pinName, String pathPrefix) {
        // Locator helper returning null after leaving diagnostics to callers.
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return null;
        }
        final String wanted = normalizePin(pinName);
        for (final var pin : board.components.get(componentIndex).pins) {
            if (normalizePin(pin.name).equals(wanted)) {
                return pin;
            }
        }
        return null;
    }

    private static Diagnostic error(String code, String path, String message) {
        return new Diagnostic(code, path, message);
    }

    private Diagnostic validatePinShape(DraftPin pin, String path) {
        if (pin.name == null || pin.name.trim().isEmpty()) {
            return error("EMPTY_PIN_NAME", path, "pin name must not be empty");
        }
        if (pin.direction == null) {
            return error("UNKNOWN_DIRECTION", path, "pin '" + pin.name + "' has no direction");
        }
        if (!isKnown(IO_STANDARDS, pin.ioStandard)) {
            return error("UNKNOWN_IO_STANDARD", path,
                    "pin '" + pin.name + "' has unknown IO standard '" + pin.ioStandard + "'");
        }
        if (!isKnownPinPull(pin.pullBehavior)) {
            return error("UNKNOWN_PULL_BEHAVIOR", path,
                    "pin '" + pin.name + "' has unknown pull behavior '" + pin.pullBehavior + "'");
        }
        if (pin.activityLevel != null && !pin.activityLevel.isEmpty()
                && !isKnown(ACTIVITY_LEVELS, pin.activityLevel)) {
            return error("UNKNOWN_ACTIVITY_LEVEL", path,
                    "pin '" + pin.name + "' has unknown activity level '" + pin.activityLevel + "'");
        }
        if (!isKnown(DRIVE_STRENGTHS, pin.driveStrength)) {
            return error("UNKNOWN_DRIVE_STRENGTH", path,
                    "pin '" + pin.name + "' has unknown drive strength '" + pin.driveStrength + "'");
        }
        return null;
    }

    private void syncPinMetadata(DraftComponent component, DraftPin pin) {
        if (pin.componentLabel == null || pin.componentLabel.isEmpty()) {
            pin.componentLabel = component.label;
        }
        if (pin.busName == null || pin.busName.isEmpty()) {
            pin.busName = component.label;
        }
        if (pin.label == null || pin.label.isEmpty()) {
            pin.label = component.label;
        }
    }

    /** Appends a new component. Its tag must be a known upstream component type. */
    public Diagnostic addComponent(DraftComponent component) {
        if (component == null) {
            return error("INVALID_COMPONENT", "components", "component must not be null");
        }
        if (canonicalType(component.tag) == null) {
            return error("UNKNOWN_COMPONENT_TYPE", "components[" + board.components.size() + "]",
                    "unknown IO component type '" + component.tag + "'");
        }
        if (component.width < 1 || component.height < 1
                || component.x < 0 || component.y < 0) {
            return error("INVALID_COMPONENT_RECT", "components[" + board.components.size() + "]",
                    "component rectangle must satisfy x,y >= 0 and w,h >= 1");
        }
        board.components.add(component);
        for (final var pin : component.pins) {
            syncPinMetadata(component, pin);
        }
        return null;
    }

    /** Convenience: creates an empty component at the next free position. */
    public Diagnostic addComponent(String tag, String label) {
        final var component = new DraftComponent(tag, label);
        component.x = 0;
        component.y = 0;
        component.width = 8;
        component.height = 8;
        return addComponent(component);
    }

    /** Removes a component; removal of the last remaining component is rejected. */
    public Diagnostic removeComponent(int componentIndex) {
        final String path = "components[" + componentIndex + "]";
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        if (board.components.size() <= 1) {
            return error("NO_COMPONENTS", path, "board must keep at least one IO component");
        }
        board.components.remove(componentIndex);
        return null;
    }

    /** Renames a component and updates pin component/bus/label metadata. */
    public Diagnostic renameComponent(int componentIndex, String newLabel) {
        final String path = "components[" + componentIndex + "]";
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        final var component = board.components.get(componentIndex);
        final String oldLabel = component.label;
        final String next = newLabel == null ? "" : newLabel.trim();
        component.label = next;
        for (final var pin : component.pins) {
            if (pin.componentLabel == null || pin.componentLabel.isEmpty()
                    || pin.componentLabel.equals(oldLabel)) {
                pin.componentLabel = next;
            }
            if (pin.busName == null || pin.busName.isEmpty() || pin.busName.equals(oldLabel)) {
                pin.busName = next;
            }
            if (pin.label == null || pin.label.isEmpty() || pin.label.equals(oldLabel)) {
                pin.label = next;
            }
        }
        return null;
    }

    /** Adds a pin to a component after checking name/direction/settings/duplicates. */
    public Diagnostic addPin(int componentIndex, DraftPin pin) {
        final String path = "components[" + componentIndex + "].pins";
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        if (pin == null) {
            return error("INVALID_PIN", path, "pin must not be null");
        }
        pin.name = pin.name == null ? "" : pin.name.trim();
        final Diagnostic shape = validatePinShape(pin, path);
        if (shape != null) {
            return shape;
        }
        final String key = normalizePin(pin.name);
        for (final var component : board.components) {
            for (final var existing : component.pins) {
                if (normalizePin(existing.name).equals(key)) {
                    return error("DUPLICATE_PIN_NAME", path,
                            "pin '" + pin.name + "' already exists on the board");
                }
            }
        }
        final var component = board.components.get(componentIndex);
        syncPinMetadata(component, pin);
        component.pins.add(pin);
        return null;
    }

    /** Adds a pin using the board's default IO standard/pull and component label. */
    public Diagnostic addPin(int componentIndex, String pinName, Direction direction) {
        final var pin = new DraftPin(pinName, direction, board.defaultIoStandard,
                board.unusedPinsPullBehavior, "", "Default");
        return addPin(componentIndex, pin);
    }

    /** Removes the first pin occurrence with the given name. */
    public Diagnostic removePin(String pinName) {
        final int index = componentIndexOfPin(pinName);
        if (index < 0) {
            return error("PIN_NOT_FOUND", "pins", "pin '" + pinName + "' was not found");
        }
        return removePin(index, pinName);
    }

    /** Removes a pin from a specific component. */
    public Diagnostic removePin(int componentIndex, String pinName) {
        final String path = "components[" + componentIndex + "].pins";
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        final var pin = locatePin(componentIndex, pinName, path);
        if (pin == null) {
            return error("PIN_NOT_FOUND", path, "pin '" + pinName + "' was not found");
        }
        board.components.get(componentIndex).pins.remove(pin);
        return null;
    }

    /** Renames the first pin occurrence and keeps the clock pin reference in sync. */
    public Diagnostic renamePin(String oldName, String newName) {
        final var pin = findPin(oldName);
        if (pin == null) {
            return error("PIN_NOT_FOUND", "pins", "pin '" + oldName + "' was not found");
        }
        final String next = newName == null ? "" : newName.trim();
        if (next.isEmpty()) {
            return error("EMPTY_PIN_NAME", "pins", "new pin name must not be empty");
        }
        final String key = normalizePin(next);
        final String oldKey = normalizePin(pin.name);
        for (final var component : board.components) {
            for (final var existing : component.pins) {
                if (existing != pin && normalizePin(existing.name).equals(key)) {
                    return error("DUPLICATE_PIN_NAME", "pins",
                            "pin '" + next + "' already exists on the board");
                }
            }
        }
        pin.name = next;
        if (normalizePin(board.clockPin).equals(oldKey)) {
            board.clockPin = next;
        }
        return null;
    }

    private Diagnostic editPin(String pinName, String pathPrefix, String expectedCode,
            java.util.function.Consumer<DraftPin> mutation) {
        final var pin = findPin(pinName);
        if (pin == null) {
            return error("PIN_NOT_FOUND", "pins", "pin '" + pinName + "' was not found");
        }
        final var candidate = pin.copy();
        mutation.accept(candidate);
        final Diagnostic shape = validatePinShape(candidate, "pins." + pin.name);
        if (shape != null) {
            return shape;
        }
        mutation.accept(pin);
        return null;
    }

    public Diagnostic setPinDirection(String pinName, Direction direction) {
        if (direction == null) {
            return error("UNKNOWN_DIRECTION", "pins", "direction must not be null");
        }
        return editPin(pinName, "pins", "UNKNOWN_DIRECTION",
                pin -> pin.direction = direction);
    }

    public Diagnostic setPinIoStandard(String pinName, String ioStandard) {
        if (!isKnown(IO_STANDARDS, ioStandard)) {
            return error("UNKNOWN_IO_STANDARD", "pins",
                    "unknown IO standard '" + ioStandard + "'");
        }
        return editPin(pinName, "pins", "UNKNOWN_IO_STANDARD",
                pin -> pin.ioStandard = ioStandard);
    }

    public Diagnostic setPinPullBehavior(String pinName, String pullBehavior) {
        if (!isKnown(PULL_BEHAVIORS, pullBehavior)) {
            return error("UNKNOWN_PULL_BEHAVIOR", "pins",
                    "unknown pull behavior '" + pullBehavior + "'");
        }
        return editPin(pinName, "pins", "UNKNOWN_PULL_BEHAVIOR",
                pin -> pin.pullBehavior = pullBehavior);
    }

    public Diagnostic setPinActivityLevel(String pinName, String activityLevel) {
        final String value = activityLevel == null ? "" : activityLevel.trim();
        if (!value.isEmpty() && !isKnown(ACTIVITY_LEVELS, value)) {
            return error("UNKNOWN_ACTIVITY_LEVEL", "pins",
                    "unknown activity level '" + activityLevel + "'");
        }
        return editPin(pinName, "pins", "UNKNOWN_ACTIVITY_LEVEL",
                pin -> pin.activityLevel = value);
    }

    public Diagnostic setPinDriveStrength(String pinName, String driveStrength) {
        if (!isKnown(DRIVE_STRENGTHS, driveStrength)) {
            return error("UNKNOWN_DRIVE_STRENGTH", "pins",
                    "unknown drive strength '" + driveStrength + "'");
        }
        return editPin(pinName, "pins", "UNKNOWN_DRIVE_STRENGTH",
                pin -> pin.driveStrength = driveStrength);
    }

    /**
     * Atomically adds a list of pins to a component. Any invalid or duplicate
     * name rejects the whole batch and no pin is added.
     */
    public Diagnostic bulkAddPins(int componentIndex, List<String> pinNames,
            Direction direction) {
        return bulkAddPins(componentIndex, pinNames, direction, board.defaultIoStandard,
                board.unusedPinsPullBehavior);
    }

    public Diagnostic bulkAddPins(int componentIndex, List<String> pinNames,
            Direction direction, String ioStandard, String pullBehavior) {
        final String path = "components[" + componentIndex + "].pins";
        if (componentIndex < 0 || componentIndex >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        if (pinNames == null || pinNames.isEmpty()) {
            return error("EMPTY_PIN_LIST", path, "pin name list must not be empty");
        }
        final var seen = new java.util.LinkedHashSet<String>();
        final var accepted = new ArrayList<String>();
        for (final var rawName : pinNames) {
            final String name = rawName == null ? "" : rawName.trim();
            if (name.isEmpty()) {
                return error("EMPTY_PIN_NAME", path, "pin name list contains an empty name");
            }
            final String key = normalizePin(name);
            if (!seen.add(key)) {
                return error("DUPLICATE_PIN_NAME", path,
                        "pin '" + name + "' is listed more than once");
            }
            for (final var component : board.components) {
                for (final var existing : component.pins) {
                    if (normalizePin(existing.name).equals(key)) {
                        return error("DUPLICATE_PIN_NAME", path,
                                "pin '" + name + "' already exists on the board");
                    }
                }
            }
            accepted.add(name);
        }
        final var template = new DraftPin("x", direction, ioStandard, pullBehavior, "", "Default");
        final Diagnostic shape = validatePinShape(template, path);
        if (shape != null) {
            return shape;
        }
        final var component = board.components.get(componentIndex);
        for (final var name : accepted) {
            final var pin = new DraftPin(name, direction, ioStandard, pullBehavior, "", "Default");
            syncPinMetadata(component, pin);
            component.pins.add(pin);
        }
        return null;
    }

    /** Moves a pin to another component after duplicate checks. */
    public Diagnostic movePin(int fromComponent, String pinName, int toComponent) {
        final String path = "components[" + fromComponent + "].pins";
        if (fromComponent < 0 || fromComponent >= board.components.size()
                || toComponent < 0 || toComponent >= board.components.size()) {
            return error("INVALID_COMPONENT_INDEX", path, "component index out of range");
        }
        final var source = board.components.get(fromComponent);
        final var target = board.components.get(toComponent);
        final var pin = locatePin(fromComponent, pinName, path);
        if (pin == null) {
            return error("PIN_NOT_FOUND", path, "pin '" + pinName + "' was not found");
        }
        if (fromComponent == toComponent) {
            return null;
        }
        final String key = normalizePin(pin.name);
        for (final var existing : target.pins) {
            if (normalizePin(existing.name).equals(key)) {
                return error("DUPLICATE_PIN_NAME", "components[" + toComponent + "].pins",
                        "target component already has pin '" + pin.name + "'");
            }
        }
        source.pins.remove(pin);
        final String oldSourceLabel = source.label;
        if (pin.componentLabel == null || pin.componentLabel.isEmpty()
                || pin.componentLabel.equals(oldSourceLabel)) {
            pin.componentLabel = target.label;
        }
        if (pin.busName == null || pin.busName.isEmpty() || pin.busName.equals(oldSourceLabel)) {
            pin.busName = target.label;
        }
        if (pin.label == null || pin.label.isEmpty() || pin.label.equals(oldSourceLabel)) {
            pin.label = target.label;
        }
        target.pins.add(pin);
        return null;
    }

    /** Sets the FPGA clock pin; the pin must exist and be an input. */
    public Diagnostic setClockPin(String pinName) {
        final var pin = findPin(pinName);
        if (pin == null) {
            return error("UNKNOWN_CLOCK_PIN", "clock.pin",
                    "clock pin '" + pinName + "' does not exist on the board");
        }
        if (pin.direction != Direction.INPUT) {
            return error("CLOCK_PIN_NOT_INPUT", "clock.pin",
                    "clock pin '" + pin.name + "' must have direction input, found "
                            + (pin.direction == null ? "none" : pin.direction.xmlName()));
        }
        board.clockPin = pin.name;
        return null;
    }

    /** Validates the complete draft and returns every diagnostic found. */
    public List<Diagnostic> validateAll() {
        final var diagnostics = new ArrayList<Diagnostic>();
        final String id = board.id == null ? "" : board.id.trim();
        if (id.isEmpty() || !id.matches("[A-Za-z0-9._-]+")) {
            diagnostics.add(error("INVALID_BOARD_ID", "id",
                    "board id '" + board.id + "' must be non-empty and match [A-Za-z0-9._-]+"));
        }
        final String name = board.name == null ? "" : board.name.trim();
        if (name.isEmpty() || !name.matches("[A-Za-z_][A-Za-z0-9._-]*")) {
            diagnostics.add(error("INVALID_BOARD_NAME", "name",
                    "board name '" + board.name + "' must be a valid XML element name"));
        }
        checkRequired(diagnostics, board.vendor, "fpga.vendor", "Vendor");
        checkRequired(diagnostics, board.family, "fpga.family", "Family");
        checkRequired(diagnostics, board.part, "fpga.part", "Part");
        checkRequired(diagnostics, board.packageName, "fpga.package", "Package");
        checkRequired(diagnostics, board.speedGrade, "fpga.speed", "Speedgrade");
        if (board.clockFrequencyHz < 0) {
            diagnostics.add(error("INVALID_CLOCK_FREQUENCY", "clock.frequencyHz",
                    "clock frequency must be non-negative"));
        }
        if (!isKnown(IO_STANDARDS, board.clockIoStandard)) {
            diagnostics.add(error("UNKNOWN_IO_STANDARD", "clock.ioStandard",
                    "unknown clock IO standard '" + board.clockIoStandard + "'"));
        }
        if (!isKnown(PULL_BEHAVIORS, board.clockPullBehavior)) {
            diagnostics.add(error("UNKNOWN_PULL_BEHAVIOR", "clock.pullBehavior",
                    "unknown clock pull behavior '" + board.clockPullBehavior + "'"));
        }
        if (!isKnown(PULL_BEHAVIORS, board.unusedPinsPullBehavior)) {
            diagnostics.add(error("UNKNOWN_PULL_BEHAVIOR", "unusedPins.pullBehavior",
                    "unknown board pull behavior '" + board.unusedPinsPullBehavior + "'"));
        }
        if (!isKnown(IO_STANDARDS, board.defaultIoStandard)) {
            diagnostics.add(error("UNKNOWN_IO_STANDARD", "defaultIoStandard",
                    "unknown board default IO standard '" + board.defaultIoStandard + "'"));
        }

        final String clockKey = normalizePin(board.clockPin);
        DraftPin clockOwner = null;
        if (clockKey.isEmpty()) {
            diagnostics.add(error("UNKNOWN_CLOCK_PIN", "clock.pin",
                    "clock pin must not be empty"));
        }
        if (board.components.isEmpty()) {
            diagnostics.add(error("NO_COMPONENTS", "components",
                    "board must contain at least one IO component"));
        }
        final var seenPins = new LinkedHashMap<String, String>();
        for (int c = 0; c < board.components.size(); c++) {
            final var component = board.components.get(c);
            final String componentPath = "components[" + c + "]";
            final String canonical = canonicalType(component.tag);
            if (canonical == null) {
                diagnostics.add(error("UNKNOWN_COMPONENT_TYPE", componentPath + ".tag",
                        "unknown IO component type '" + component.tag + "'"));
            }
            if (component.x < 0 || component.y < 0 || component.width < 1
                    || component.height < 1) {
                diagnostics.add(error("INVALID_COMPONENT_RECT", componentPath + ".rect",
                        "component rectangle must satisfy x,y >= 0 and w,h >= 1"));
            }
            if (component.pins.isEmpty() && "Pin".equals(canonical)) {
                diagnostics.add(error("COMPONENT_HAS_NO_PINS", componentPath + ".pins",
                        "<" + component.tag + "> component must declare at least one pin"));
            }
            boolean first = true;
            String refStd = null;
            String refPull = null;
            String refActivity = null;
            String refDrive = null;
            for (int p = 0; p < component.pins.size(); p++) {
                final var pin = component.pins.get(p);
                final String pinPath = componentPath + ".pins[" + p + "]";
                final Diagnostic shape = validatePinShape(pin, pinPath);
                if (shape != null) {
                    diagnostics.add(shape);
                    continue;
                }
                final String key = normalizePin(pin.name);
                if (clockKey.equals(key)) {
                    clockOwner = pin;
                }
                if (seenPins.containsKey(key)) {
                    diagnostics.add(error("DUPLICATE_PIN_NAME", pinPath,
                            "pin '" + pin.name + "' duplicates pin at " + seenPins.get(key)));
                } else {
                    seenPins.put(key, pinPath);
                }
                if (first) {
                    refStd = pin.ioStandard;
                    refPull = pin.pullBehavior;
                    refActivity = pin.activityLevel == null ? "" : pin.activityLevel;
                    refDrive = pin.driveStrength;
                    first = false;
                } else if (!Objects.equals(refStd, pin.ioStandard)
                        || !Objects.equals(refPull, pin.pullBehavior)
                        || !Objects.equals(refActivity,
                                pin.activityLevel == null ? "" : pin.activityLevel)
                        || !Objects.equals(refDrive, pin.driveStrength)) {
                    diagnostics.add(error("INCOMPATIBLE_PIN_SETTINGS", pinPath,
                            "component <" + component.tag
                                    + "> has pins with differing IO standard/pull/activity/drive "
                                    + "settings; upstream board XML stores these per component"));
                }
            }
        }
        if (!clockKey.isEmpty() && clockOwner == null) {
            diagnostics.add(error("UNKNOWN_CLOCK_PIN", "clock.pin",
                    "clock pin '" + board.clockPin + "' does not exist on the board"));
        } else if (clockOwner != null && clockOwner.direction != Direction.INPUT) {
            diagnostics.add(error("CLOCK_PIN_NOT_INPUT", "clock.pin",
                    "clock pin '" + clockOwner.name + "' must have direction input, found "
                            + (clockOwner.direction == null ? "none"
                                    : clockOwner.direction.xmlName())));
        }
        return diagnostics;
    }

    private static void checkRequired(List<Diagnostic> diagnostics, String value,
            String path, String field) {
        if (value == null || value.trim().isEmpty()) {
            diagnostics.add(error("MISSING_FPGA_FIELD", path,
                    "FPGAInformation " + field + " must not be empty"));
        }
    }

    /** True when validation reports no errors. */
    public boolean isValid() {
        return validateAll().isEmpty();
    }

    /** Serializes the draft to deterministic upstream board XML. */
    public String serializeXml() throws EditorException {
        final var diagnostics = validateAll();
        if (!diagnostics.isEmpty()) {
            throw new EditorException(diagnostics);
        }
        final var xml = new StringBuilder();
        xml.append("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n");
        xml.append('<').append(board.name).append(">\n");
        xml.append("   <BoardInformation>\n");
        xml.append("      <ClockInformation FPGApin=\"")
                .append(escape(board.clockPin)).append("\" Frequency=\"")
                .append(board.clockFrequencyHz).append("\" IOStandard=\"")
                .append(escape(board.clockIoStandard)).append("\" PullBehavior=\"")
                .append(escape(board.clockPullBehavior)).append("\"/>\n");
        xml.append("      <FPGAInformation");
        appendAttribute(xml, "Family", board.family);
        appendAttribute(xml, "FlashName", board.flashName == null ? "" : board.flashName);
        appendAttribute(xml, "FlashPos", Integer.toString(board.flashPosition));
        appendAttribute(xml, "JTAGPos", Integer.toString(board.jtagPosition));
        appendAttribute(xml, "Package", board.packageName);
        appendAttribute(xml, "Part", board.part);
        appendAttribute(xml, "Speedgrade", board.speedGrade);
        if (board.temperature != null && !board.temperature.trim().isEmpty()) {
            appendAttribute(xml, "Temperature", board.temperature.trim());
        }
        appendAttribute(xml, "USBTMC", Boolean.toString(board.usbTmc));
        appendAttribute(xml, "Vendor", board.vendor);
        xml.append("/>\n");
        xml.append("      <UnusedPins PullBehavior=\"")
                .append(escape(board.unusedPinsPullBehavior)).append("\"/>\n");
        xml.append("   </BoardInformation>\n");
        xml.append("   <IOComponents>\n");
        for (final var component : board.components) {
            writeComponent(xml, component);
        }
        xml.append("   </IOComponents>\n");
        xml.append("</").append(board.name).append(">\n");
        return xml.toString();
    }

    private static final List<String> KNOWN_COMPONENT_ATTRIBUTES = List.of(
            "Rect_x_y_w_h", "InputPinSet", "OutputPinSet", "BiDirPinSet",
            "FPGAPinName", "NrOfPins", "Label", "FPGAPinIOStandard",
            "FPGAPinPullBehavior", "ActivityLevel", "FPGAPinDriveStrength");

    private static boolean isKnownComponentAttribute(String name) {
        return KNOWN_COMPONENT_ATTRIBUTES.contains(name) || name.startsWith("FPGAPin_");
    }

    private static void writeComponent(StringBuilder xml, DraftComponent component) {
        final var attrs = new LinkedHashMap<String, String>();
        final var extraKeys = new ArrayList<String>(component.attributes.keySet());
        Collections.sort(extraKeys);
        for (final var key : extraKeys) {
            if (!isKnownComponentAttribute(key)) {
                attrs.put(key, component.attributes.get(key));
            }
        }
        if (component.label != null && !component.label.isEmpty()) {
            attrs.put("Label", component.label);
        }
        final boolean hasPins = !component.pins.isEmpty();
        if (hasPins) {
            final var first = component.pins.get(0);
            if (first.ioStandard != null && !first.ioStandard.isEmpty()
                    && !"Default".equals(first.ioStandard)) {
                attrs.put("FPGAPinIOStandard", first.ioStandard);
            }
            if (first.pullBehavior != null && !first.pullBehavior.isEmpty()
                    && !"Default".equals(first.pullBehavior)) {
                attrs.put("FPGAPinPullBehavior", first.pullBehavior);
            }
            if (first.activityLevel != null && !first.activityLevel.isEmpty()) {
                attrs.put("ActivityLevel", first.activityLevel);
            }
            if (first.driveStrength != null && !first.driveStrength.isEmpty()
                    && !"Default".equals(first.driveStrength)) {
                attrs.put("FPGAPinDriveStrength", first.driveStrength);
            }
        } else {
            copyIfPresent(component, attrs, "FPGAPinIOStandard");
            copyIfPresent(component, attrs, "FPGAPinPullBehavior");
            copyIfPresent(component, attrs, "ActivityLevel");
            copyIfPresent(component, attrs, "FPGAPinDriveStrength");
        }
        appendPinSet(attrs, "InputPinSet", component, Direction.INPUT);
        appendPinSet(attrs, "OutputPinSet", component, Direction.OUTPUT);
        appendPinSet(attrs, "BiDirPinSet", component, Direction.BIDIRECTIONAL);
        attrs.put("Rect_x_y_w_h", component.x + "," + component.y + ","
                + component.width + "," + component.height);
        xml.append("      <").append(canonicalType(component.tag));
        for (final var entry : attrs.entrySet()) {
            appendAttribute(xml, entry.getKey(), entry.getValue());
        }
        xml.append("/>\n");
    }

    private static void copyIfPresent(DraftComponent component,
            Map<String, String> attrs, String key) {
        final String value = component.attributes.get(key);
        if (value != null && !value.isEmpty()) {
            attrs.put(key, value);
        }
    }

    private static void appendPinSet(Map<String, String> attrs, String attribute,
            DraftComponent component, Direction direction) {
        final var names = new ArrayList<String>();
        for (final var pin : component.pins) {
            if (pin.direction == direction) {
                names.add(pin.name);
            }
        }
        if (!names.isEmpty()) {
            attrs.put(attribute, String.join(",", names));
        }
    }

    private static void appendAttribute(StringBuilder xml, String name, String value) {
        xml.append(' ').append(name).append("=\"").append(escape(value)).append('"');
    }

    private static String escape(String value) {
        if (value == null) {
            return "";
        }
        final var out = new StringBuilder(value.length());
        for (int i = 0; i < value.length(); i++) {
            final char ch = value.charAt(i);
            switch (ch) {
                case '&' -> out.append("&amp;");
                case '<' -> out.append("&lt;");
                case '>' -> out.append("&gt;");
                case '"' -> out.append("&quot;");
                case '\'' -> out.append("&apos;");
                default -> out.append(ch);
            }
        }
        return out.toString();
    }

    /** Parses serialized XML back through the existing upstream parser. */
    public FpgaBoard toBoard(String sourceName) throws EditorException {
        final String xml = serializeXml();
        final String source = sourceName == null || sourceName.isBlank()
                ? board.id + ".xml" : sourceName;
        try {
            return FpgaBoard.parseXml(xml, source, board.id);
        } catch (FpgaBoard.FpgaParseException exception) {
            throw new EditorException(List.of(error("SERIALIZATION_REJECTED",
                    source, exception.getMessage())));
        }
    }

    /** Result of catalog saving: JSON text plus per-board XML keyed by board id. */
    public static final class CatalogSaveResult {
        private final String catalogJson;
        private final Map<String, String> xmlFiles;
        private final List<FpgaBoard> boards;

        CatalogSaveResult(String catalogJson, Map<String, String> xmlFiles,
                List<FpgaBoard> boards) {
            this.catalogJson = catalogJson;
            this.xmlFiles = Collections.unmodifiableMap(new LinkedHashMap<>(xmlFiles));
            this.boards = Collections.unmodifiableList(new ArrayList<>(boards));
        }

        public String catalogJson() {
            return catalogJson;
        }

        /** Map of {@code boards/<id>.xml} to serialized XML text. */
        public Map<String, String> xmlFiles() {
            return xmlFiles;
        }

        public List<FpgaBoard> boards() {
            return boards;
        }
    }

    /** Saves a full set of drafts to catalog JSON and per-board XML in memory. */
    public static CatalogSaveResult saveDrafts(List<DraftBoard> drafts)
            throws EditorException {
        Objects.requireNonNull(drafts, "drafts");
        if (drafts.isEmpty()) {
            throw new EditorException(List.of(error("NO_BOARDS", "boards",
                    "at least one board draft is required")));
        }
        final var ordered = new ArrayList<>(drafts);
        ordered.sort(Comparator.comparing(draft -> draft.id == null ? "" : draft.id));
        final var errors = new ArrayList<Diagnostic>();
        final var seen = new java.util.HashSet<String>();
        for (final var draft : ordered) {
            if (draft == null) {
                errors.add(error("INVALID_BOARD", "boards", "null board draft"));
                continue;
            }
            if (!seen.add(draft.id)) {
                errors.add(error("DUPLICATE_BOARD_ID", "boards." + draft.id,
                        "duplicate board id '" + draft.id + "'"));
            }
        }
        if (!errors.isEmpty()) {
            throw new EditorException(errors);
        }
        final var boards = new ArrayList<FpgaBoard>();
        final var xmlFiles = new LinkedHashMap<String, String>();
        for (final var draft : ordered) {
            final var editor = new FpgaBoardEditor(draft);
            final String xml = editor.serializeXml();
            final String path = "boards/" + draft.id + ".xml";
            final FpgaBoard parsed;
            try {
                parsed = editor.toBoard(path);
            } catch (EditorException exception) {
                errors.addAll(exception.diagnostics());
                continue;
            }
            boards.add(parsed);
            xmlFiles.put(path, xml);
        }
        if (!errors.isEmpty()) {
            throw new EditorException(errors);
        }
        return new CatalogSaveResult(buildCatalogJson(boards), xmlFiles, boards);
    }

    /**
     * Merges modified drafts into existing parsed boards and returns updated
     * catalog JSON plus XML for every board, without touching the filesystem.
     */
    public static CatalogSaveResult saveCatalog(List<FpgaBoard> existingBoards,
            List<DraftBoard> modifiedBoards) throws EditorException {
        Objects.requireNonNull(existingBoards, "existingBoards");
        Objects.requireNonNull(modifiedBoards, "modifiedBoards");
        final var byId = new LinkedHashMap<String, DraftBoard>();
        for (final var existing : existingBoards) {
            byId.put(existing.id(), draftFromBoard(existing));
        }
        for (final var draft : modifiedBoards) {
            if (draft == null) {
                throw new EditorException(List.of(error("INVALID_BOARD", "boards",
                        "null board draft")));
            }
            byId.put(draft.id, draft);
        }
        return saveDrafts(new ArrayList<>(byId.values()));
    }

    /** Builds deterministic catalog JSON compatible with shared/board-catalog.json. */
    public static String buildCatalogJson(List<FpgaBoard> boards) {
        final var sorted = new ArrayList<>(boards);
        sorted.sort(Comparator.comparing(FpgaBoard::id));
        int totalComponents = 0;
        int totalPins = 0;
        for (final var board : sorted) {
            totalComponents += board.componentCount();
            totalPins += board.totalPins();
        }
        final var json = new StringBuilder();
        json.append("{\n");
        json.append("  \"format\": \"logisim-board-catalog\",\n");
        json.append("  \"version\": 1,\n");
        json.append("  \"stats\": {\n");
        json.append("    \"boardCount\": ").append(sorted.size()).append(",\n");
        json.append("    \"totalIoComponents\": ").append(totalComponents).append(",\n");
        json.append("    \"totalIoPins\": ").append(totalPins).append("\n");
        json.append("  },\n");
        json.append("  \"boards\": [\n");
        for (int i = 0; i < sorted.size(); i++) {
            final var board = sorted.get(i);
            json.append("    {\n");
            json.append("      \"id\": ").append(jsonString(board.id())).append(",\n");
            json.append("      \"name\": ").append(jsonString(board.name())).append(",\n");
            json.append("      \"description\": ")
                    .append(jsonString(descriptionOf(board))).append(",\n");
            json.append("      \"descriptionSource\": \"derived-from-fpga-and-clock\",\n");
            json.append("      \"sourcePath\": ")
                    .append(jsonString("src/main/resources/resources/logisim/boards/"
                            + board.id() + ".xml")).append(",\n");
            json.append("      \"sourceRoot\": \"logisim-evolution\",\n");
            json.append("      \"rawfilePath\": ")
                    .append(jsonString("boards/" + board.id() + ".xml")).append(",\n");
            json.append("      \"fpga\": {\n");
            json.append("        \"family\": ").append(jsonString(board.family())).append(",\n");
            json.append("        \"part\": ").append(jsonString(board.part())).append(",\n");
            json.append("        \"package\": ").append(jsonString(board.packageName()))
                    .append(",\n");
            json.append("        \"speedGrade\": ").append(jsonString(board.speedGrade()))
                    .append(",\n");
            json.append("        \"vendor\": ").append(jsonString(board.vendor())).append(",\n");
            json.append("        \"flashName\": ").append(jsonString(board.flashName()))
                    .append(",\n");
            json.append("        \"flashPosition\": ").append(board.flashPosition()).append(",\n");
            json.append("        \"jtagPosition\": ").append(board.jtagPosition()).append(",\n");
            json.append("        \"usbTmc\": ").append(board.usbTmc()).append("\n");
            json.append("      },\n");
            json.append("      \"clock\": {\n");
            json.append("        \"pin\": ").append(jsonString(board.clock().pin())).append(",\n");
            json.append("        \"frequencyHz\": ").append(board.clock().frequencyHz())
                    .append(",\n");
            json.append("        \"frequencyMHz\": ")
                    .append(formatMHz(board.clock().frequencyHz())).append(",\n");
            json.append("        \"ioStandard\": ")
                    .append(jsonString(board.clock().ioStandard())).append(",\n");
            json.append("        \"pullBehavior\": ")
                    .append(jsonString(board.clock().pullBehavior())).append("\n");
            json.append("      },\n");
            json.append("      \"ioResources\": {\n");
            json.append("        \"totalPins\": ").append(board.totalPins()).append(",\n");
            json.append("        \"uniquePins\": ").append(board.uniquePinCount()).append(",\n");
            json.append("        \"componentCount\": ").append(board.componentCount())
                    .append(",\n");
            json.append("        \"componentTypeCounts\": {");
            final var counts = new LinkedHashMap<String, Integer>();
            for (final var component : board.components()) {
                counts.merge(component.rawType(), 1, Integer::sum);
            }
            appendCountMap(json, counts);
            json.append("},\n");
            json.append("        \"pinDirectionTotals\": {");
            int inputs = 0;
            int outputs = 0;
            int bidirs = 0;
            for (final var component : board.components()) {
                for (final var pin : component.pins()) {
                    switch (pin.direction()) {
                        case INPUT -> inputs++;
                        case OUTPUT -> outputs++;
                        case BIDIRECTIONAL -> bidirs++;
                        default -> {
                        }
                    }
                }
            }
            json.append("\"bidir\": ").append(bidirs)
                    .append(", \"input\": ").append(inputs)
                    .append(", \"output\": ").append(outputs)
                    .append(", \"unknown\": 0},\n");
            json.append("        \"ioStandards\": [");
            boolean first = true;
            for (final var standard : board.ioStandards()) {
                if (!first) {
                    json.append(", ");
                }
                json.append(jsonString(standard));
                first = false;
            }
            json.append("],\n");
            json.append("        \"unusedPinsPullBehavior\": ")
                    .append(jsonString(board.unusedPinsPullBehavior())).append("\n");
            json.append("      }\n");
            json.append("    }").append(i + 1 < sorted.size() ? "," : "").append("\n");
        }
        json.append("  ]\n");
        json.append("}\n");
        return json.toString();
    }

    private static void appendCountMap(StringBuilder json, Map<String, Integer> counts) {
        final var keys = new ArrayList<>(counts.keySet());
        Collections.sort(keys);
        for (int i = 0; i < keys.size(); i++) {
            if (i > 0) {
                json.append(", ");
            }
            json.append(jsonString(keys.get(i))).append(": ").append(counts.get(keys.get(i)));
        }
    }

    private static String descriptionOf(FpgaBoard board) {
        return board.name() + " - " + board.family() + " " + board.part() + ", "
                + board.packageName() + " package, speed grade " + board.speedGrade()
                + ", " + formatMHz(board.clock().frequencyHz()) + " MHz clock";
    }

    private static String formatMHz(long frequencyHz) {
        if (frequencyHz % 1_000_000L == 0) {
            return Long.toString(frequencyHz / 1_000_000L) + ".0";
        }
        return Double.toString(frequencyHz / 1_000_000.0);
    }

    private static String jsonString(String value) {
        final var out = new StringBuilder("\"");
        for (int i = 0; i < value.length(); i++) {
            final char ch = value.charAt(i);
            switch (ch) {
                case '"' -> out.append("\\\"");
                case '\\' -> out.append("\\\\");
                case '\n' -> out.append("\\n");
                case '\r' -> out.append("\\r");
                case '\t' -> out.append("\\t");
                default -> {
                    if (ch < 0x20) {
                        out.append(String.format("\\u%04x", (int) ch));
                    } else {
                        out.append(ch);
                    }
                }
            }
        }
        return out.append('"').toString();
    }

    /** Parses serialized XML back to a board and sets its direction model. */
    static FpgaDirection directionOf(Direction direction) {
        return toDirection(direction);
    }
}
