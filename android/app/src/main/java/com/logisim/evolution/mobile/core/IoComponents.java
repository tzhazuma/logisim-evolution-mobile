package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Component nodes, port layouts and state for the basic digital I/O components of the upstream
 * {@code std/io} and {@code std/io/extra} libraries.
 *
 * <p>Supported component names (canonical upstream ids, with common aliases accepted):
 * {@code Button}, {@code DipSwitch}, {@code Joystick}, {@code Keyboard}, {@code LED},
 * {@code LedBar}, {@code RGBLED}, {@code 7-Segment Display}, {@code Hex Digit Display},
 * {@code Switch}, {@code Buzzer}, {@code Slider}, {@code TwoWaySwitch} and {@code TWOPINLED}.
 * RGB Video, Telnet, TTY, SoC and the remaining board/system I/O devices are intentionally out of
 * scope.
 *
 * <p>{@link #create(String, String, Map)} returns a {@link Definition} containing a ready
 * {@link ComponentNode}, a list of {@link PortDef} entries with port names, directions, widths and
 * port offsets relative to the component origin, and a component-specific mutable state object.
 * Interactive devices (button, dip switch, joystick, keyboard, switch, slider, two-way switch)
 * expose readable/writable state through the state object obtained from {@link
 * Definition#state()}; the display/audio devices expose their observed output state through the
 * same mechanism.
 *
 * <p>Stateful nodes follow the upstream evaluation semantics: values are four-state
 * {@link Value}s, outputs not driven by a definite level stay {@code UNKNOWN}/{@code ERROR}, and
 * display devices strictly compare single-bit inputs with {@code TRUE} where upstream does.
 */
public final class IoComponents {

    private IoComponents() {
    }

    /** Upstream library id for the base I/O library. */
    public static final String LIB_IO = "I/O";
    /** Upstream library id for the extra I/O library. */
    public static final String LIB_IO_EXTRA = "Input/Output-Extra";

    /** Segment indices shared by 7-segment and hex digit displays. */
    public static final int SEGMENT_A = 0;
    public static final int SEGMENT_B = 1;
    public static final int SEGMENT_C = 2;
    public static final int SEGMENT_D = 3;
    public static final int SEGMENT_E = 4;
    public static final int SEGMENT_F = 5;
    public static final int SEGMENT_G = 6;
    public static final int SEGMENT_DP = 7;

    public static final int TWOPIN_OFF = 0;
    public static final int TWOPIN_FORWARD = 1;
    public static final int TWOPIN_REVERSE = 2;

    public enum Facing {
        EAST, NORTH, WEST, SOUTH
    }

    /**
     * One port of a component.
     *
     * @param name port name (matches the corresponding {@link ComponentNode} input/output name)
     * @param input {@code true} for a sink/input port, {@code false} for a driver/output port
     * @param width bit width
     * @param dx x offset from the component origin, matching upstream port coordinates
     * @param dy y offset from the component origin, matching upstream port coordinates
     */
    public record PortDef(String name, boolean input, int width, int dx, int dy) {
        public PortDef {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException("invalid port width: " + width);
            }
        }

        public boolean output() {
            return !input;
        }

        public boolean isInput() {
            return input;
        }

        public boolean isOutput() {
            return !input;
        }

        public String direction() {
            return input ? "input" : "output";
        }

        public int x() {
            return dx;
        }

        public int y() {
            return dy;
        }
    }

    /** A created I/O component: node, ports, metadata and mutable state. */
    public static final class Definition {
        private final String componentName;
        private final String library;
        private final String id;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, String> aliases;
        private final Map<String, String> attributes;
        private final Object state;
        private final ComponentNode node;

        private Definition(String componentName, String library, String id,
                List<PortDef> ports, Map<String, String> aliases,
                Map<String, String> attributes, Object state, ComponentNode node) {
            this.componentName = componentName;
            this.library = library;
            this.id = id;
            this.ports = List.copyOf(ports);
            final var byName = new LinkedHashMap<String, PortDef>();
            for (final var port : this.ports) {
                byName.put(port.name(), port);
            }
            this.portsByName = Map.copyOf(byName);
            this.aliases = Map.copyOf(aliases);
            this.attributes = Map.copyOf(attributes);
            this.state = state;
            this.node = node;
        }

        /** Canonical upstream component name. */
        public String componentName() {
            return componentName;
        }

        /** Upstream library id, {@link #LIB_IO} or {@link #LIB_IO_EXTRA}. */
        public String library() {
            return library;
        }

        public String id() {
            return id;
        }

        public ComponentNode node() {
            return node;
        }

        public List<PortDef> ports() {
            return ports;
        }

        public PortDef port(String name) {
            if (name == null) {
                return null;
            }
            var port = portsByName.get(name);
            if (port == null) {
                final var primary = aliases.get(name);
                if (primary != null) {
                    port = portsByName.get(primary);
                }
            }
            return port;
        }

        /** Normalized attributes (keys lower-cased, values converted to trimmed strings). */
        public Map<String, String> attributes() {
            return attributes;
        }

        /** Component-specific state object ({@link ButtonState}, etc.). */
        public Object state() {
            return state;
        }

        public <T> T stateAs(Class<T> type) {
            Objects.requireNonNull(type, "type must not be null");
            return type.isInstance(state) ? type.cast(state) : null;
        }

        public ButtonState button() {
            return stateAs(ButtonState.class);
        }

        public DipSwitchState dipSwitch() {
            return stateAs(DipSwitchState.class);
        }

        public JoystickState joystick() {
            return stateAs(JoystickState.class);
        }

        public KeyboardState keyboard() {
            return stateAs(KeyboardState.class);
        }

        public LedState led() {
            return stateAs(LedState.class);
        }

        public LedBarState ledBar() {
            return stateAs(LedBarState.class);
        }

        public RgbLedState rgbLed() {
            return stateAs(RgbLedState.class);
        }

        public SevenSegmentState sevenSegment() {
            return stateAs(SevenSegmentState.class);
        }

        public HexDigitState hexDigit() {
            return stateAs(HexDigitState.class);
        }

        public SwitchState switchState() {
            return stateAs(SwitchState.class);
        }

        public BuzzerState buzzer() {
            return stateAs(BuzzerState.class);
        }

        public SliderState slider() {
            return stateAs(SliderState.class);
        }

        public TwoWaySwitchState twoWaySwitch() {
            return stateAs(TwoWaySwitchState.class);
        }

        public TwoPinLedState twoPinLed() {
            return stateAs(TwoPinLedState.class);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Public factory

    /**
     * Creates an I/O component definition.
     *
     * @param componentName upstream component name (for example {@code "Button"},
     *     {@code "DipSwitch"}, {@code "LED"}, {@code "RGBLED"}, {@code "TwopinLED"})
     * @param id component id passed to the {@link ComponentNode}
     * @param attributes component attributes keyed by upstream attribute name; keys are matched
     *     case-insensitively, missing attributes use upstream defaults
     * @throws IllegalArgumentException for an unsupported component or invalid attribute value
     */
    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        switch (normalizeComponentName(componentName)) {
            case "button":
                return createButton(id, attrs);
            case "dipswitch":
                return createDipSwitch(id, attrs);
            case "joystick":
                return createJoystick(id, attrs);
            case "keyboard":
                return createKeyboard(id, attrs);
            case "led":
                return createLed(id, attrs);
            case "ledbar":
                return createLedBar(id, attrs);
            case "rgbled":
                return createRgbLed(id, attrs);
            case "7segmentdisplay":
                return createSevenSegment(id, attrs);
            case "hexdigitdisplay":
                return createHexDigit(id, attrs);
            case "switch":
                return createSwitch(id, attrs);
            case "buzzer":
                return createBuzzer(id, attrs);
            case "slider":
                return createSlider(id, attrs);
            case "twowayswitch":
                return createTwoWaySwitch(id, attrs);
            case "twopinled":
                return createTwoPinLed(id, attrs);
            default:
                throw new IllegalArgumentException(
                        "Unsupported I/O component: " + componentName);
        }
    }

    /** Convenience overload using all default attributes. */
    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    private static String normalizeComponentName(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        final var key = builder.toString();
        return switch (key) {
            case "sevensegment", "sevensegmentdisplay", "7seg", "7segdisplay" ->
                    "7segmentdisplay";
            case "hexdigit", "hexdisplay" -> "hexdigitdisplay";
            case "rgb" -> "rgbled";
            case "2pinled", "twopin" -> "twopinled";
            default -> key;
        };
    }

    private static Map<String, String> normalizeAttributes(Map<String, ?> raw) {
        final var result = new LinkedHashMap<String, String>();
        if (raw == null) {
            return result;
        }
        for (final var entry : raw.entrySet()) {
            if (entry.getKey() == null || entry.getValue() == null) {
                continue;
            }
            final var key = entry.getKey().trim().toLowerCase(Locale.ROOT);
            if (key.isEmpty()) {
                continue;
            }
            result.put(key, String.valueOf(entry.getValue()).trim());
        }
        return result;
    }

    // ---------------------------------------------------------------------------------------------
    // State classes

    /** Button state: normally open (active high) by default, closed when pressed. */
    public static final class ButtonState {
        private final boolean pressActive;
        private boolean pressed;

        ButtonState(boolean pressActive) {
            this.pressActive = pressActive;
        }

        public boolean pressActive() {
            return pressActive;
        }

        public void press() {
            pressed = true;
        }

        public void release() {
            pressed = false;
        }

        public void setPressed(boolean pressed) {
            this.pressed = pressed;
        }

        public boolean isPressed() {
            return pressed;
        }

        /** Current output value: TRUE/FALSE according to the press attribute. */
        public Value value() {
            if (pressActive) {
                return pressed ? Value.TRUE : Value.FALSE;
            }
            return pressed ? Value.FALSE : Value.TRUE;
        }

        public Value output() {
            return value();
        }

        public boolean isHigh() {
            return value() == Value.TRUE;
        }
    }

    /** DIP switch positions, one output bit per switch. */
    public static final class DipSwitchState {
        private final int width;
        private final int mask;
        private int value;

        DipSwitchState(int width, int value) {
            this.width = width;
            this.mask = width >= 32 ? -1 : (1 << width) - 1;
            this.value = value & this.mask;
        }

        public int width() {
            return width;
        }

        public int getValue() {
            return value;
        }

        public int value() {
            return value;
        }

        public void setValue(int newValue) {
            this.value = newValue & mask;
        }

        public boolean getBit(int bit) {
            return ((value >>> bit) & 1) != 0;
        }

        public boolean isBitSet(int bit) {
            return getBit(bit);
        }

        public void setBit(int bit, boolean on) {
            if (bit < 0 || bit >= width) {
                throw new IllegalArgumentException(
                        "bit " + bit + " out of range for width " + width);
            }
            if (on) {
                value |= (1 << bit);
            } else {
                value &= ~(1 << bit);
            }
            value &= mask;
        }

        public void toggleBit(int bit) {
            setBit(bit, !getBit(bit));
        }

        public Value bitValue(int bit) {
            return getBit(bit) ? Value.TRUE : Value.FALSE;
        }
    }

    /** Joystick raw position (-14..14) and digitized X/Y outputs. */
    public static final class JoystickState {
        private final int bits;
        private int rawX;
        private int rawY;

        JoystickState(int bits) {
            this.bits = bits;
        }

        public int bits() {
            return bits;
        }

        public void setPosition(int rawX, int rawY) {
            this.rawX = clampRaw(rawX);
            this.rawY = clampRaw(rawY);
        }

        public void setX(int rawX) {
            this.rawX = clampRaw(rawX);
        }

        public void setY(int rawY) {
            this.rawY = clampRaw(rawY);
        }

        public void release() {
            setPosition(0, 0);
        }

        private static int clampRaw(int v) {
            return Math.max(-14, Math.min(14, v));
        }

        public int getX() {
            return rawX;
        }

        public int getY() {
            return rawY;
        }

        private int coordinate(int raw) {
            final int steps = (1 << bits) - 1;
            int out = (raw + 14) * steps / 29 + 1;
            if (bits > 4 && out >= steps / 2) {
                out++;
            }
            return out;
        }

        public int outputX() {
            return coordinate(rawX);
        }

        public int outputY() {
            return coordinate(rawY);
        }

        public int getOutputX() {
            return outputX();
        }

        public int getOutputY() {
            return outputY();
        }
    }

    /** Keyboard FIFO buffer and clock/edge state. */
    public static final class KeyboardState {
        private final int capacity;
        private final boolean falling;
        private char[] buffer;
        private int length;
        private int cursor;
        private Value lastClock = Value.UNKNOWN;

        KeyboardState(int capacity, boolean falling) {
            this.capacity = capacity;
            this.buffer = new char[capacity];
            this.falling = falling;
        }

        public int capacity() {
            return capacity;
        }

        public boolean fallingEdge() {
            return falling;
        }

        public boolean insert(char c) {
            if (length >= buffer.length) {
                return false;
            }
            if (cursor > length) {
                cursor = length;
            }
            if (cursor < length) {
                System.arraycopy(buffer, cursor, buffer, cursor + 1, length - cursor);
            }
            buffer[cursor] = c;
            cursor++;
            length++;
            return true;
        }

        public int type(String text) {
            if (text == null) {
                return 0;
            }
            int count = 0;
            for (var i = 0; i < text.length(); i++) {
                if (insert(text.charAt(i))) {
                    count++;
                }
            }
            return count;
        }

        public boolean press(char c) {
            return insert(c);
        }

        public void clear() {
            length = 0;
            cursor = 0;
        }

        public int length() {
            return length;
        }

        public int size() {
            return length;
        }

        public char getChar(int index) {
            return index >= 0 && index < length ? buffer[index] : '\0';
        }

        public char peekChar() {
            return getChar(0);
        }

        public char dequeue() {
            if (length == 0) {
                return '\0';
            }
            final char c = buffer[0];
            if (length > 1) {
                System.arraycopy(buffer, 1, buffer, 0, length - 1);
            }
            length--;
            if (cursor > 0) {
                cursor--;
            }
            return c;
        }

        public boolean isAvailable() {
            return length > 0;
        }

        public boolean available() {
            return isAvailable();
        }

        public String bufferString() {
            final var builder = new StringBuilder(length);
            for (var i = 0; i < length; i++) {
                final char c = buffer[i];
                builder.append(Character.isISOControl(c) ? ' ' : c);
            }
            return builder.toString();
        }

        public Value lastClock() {
            return lastClock;
        }

        public void resetClock() {
            lastClock = Value.UNKNOWN;
        }
    }

    /** LED observed input state. */
    public static final class LedState {
        private final boolean activeOnHigh;
        private Value value = Value.FALSE;

        LedState(boolean activeOnHigh) {
            this.activeOnHigh = activeOnHigh;
        }

        public boolean activeOnHigh() {
            return activeOnHigh;
        }

        /** Last propagated input value (four-state). */
        public Value value() {
            return value;
        }

        public Value lastValue() {
            return value;
        }

        public boolean isLit() {
            return activeOnHigh ? value.equals(Value.TRUE) : value.equals(Value.FALSE);
        }

        public boolean isOn() {
            return isLit();
        }
    }

    /** LED bar / dot-matrix grid state. Row 0 is the top row, column 0 the left column. */
    public static final class LedBarState {
        private int rows;
        private int cols;
        private Value[] grid;
        private long[] persistTo;
        private long tick;
        private long lastTick;
        private String inputType;
        private int height;
        private boolean selectBottomLeft;

        LedBarState(int vRows, int vCols, String inputType, int height,
                boolean selectBottomLeft) {
            this.inputType = inputType;
            this.height = height;
            this.selectBottomLeft = selectBottomLeft;
            resize(vRows, vCols, 0);
        }

        private void resize(int newRows, int newCols, long curClock) {
            if (rows == newRows && cols == newCols) {
                return;
            }
            rows = newRows;
            cols = newCols;
            grid = new Value[rows * cols];
            persistTo = new long[rows * cols];
            for (var i = 0; i < grid.length; i++) {
                grid[i] = Value.UNKNOWN;
                persistTo[i] = curClock - 1;
            }
        }

        public int rows() {
            return rows;
        }

        public int cols() {
            return cols;
        }

        public String inputType() {
            return inputType;
        }

        public int height() {
            return height;
        }

        public boolean selectBottomLeft() {
            return selectBottomLeft;
        }

        /** Effective cell value, including the persistence window. */
        public Value cell(int row, int col) {
            checkCell(row, col);
            final int index = row * cols + col;
            var ret = grid[index];
            if (ret.equals(Value.FALSE) && persistTo[index] - lastTick >= 0) {
                ret = Value.TRUE;
            }
            return ret;
        }

        /** Raw stored cell value before persistence is applied. */
        public Value rawCell(int row, int col) {
            checkCell(row, col);
            return grid[row * cols + col];
        }

        public boolean lit(int row, int col) {
            return cell(row, col).equals(Value.TRUE);
        }

        public boolean isLit(int row, int col) {
            return lit(row, col);
        }

        private void checkCell(int row, int col) {
            if (row < 0 || row >= rows || col < 0 || col >= cols) {
                throw new IndexOutOfBoundsException(
                        "cell (" + row + "," + col + ") outside " + rows + "x" + cols);
            }
        }

        private static Value single(Value.Signal signal) {
            return switch (signal) {
                case FALSE -> Value.FALSE;
                case TRUE -> Value.TRUE;
                case UNKNOWN -> Value.UNKNOWN;
                case ERROR -> Value.ERROR;
            };
        }

        private void markTrue(int index, boolean wasTrue, long persist) {
            if (wasTrue) {
                persistTo[index] = persist - 1;
            }
        }

        private void setColumn(int index, Value vector, long persist) {
            for (var i = 0; i < rows; i++) {
                final int row = rows - 1 - i;
                final int indexInGrid = row * cols + index;
                final Value.Signal signal = i < vector.width() ? vector.get(i)
                        : Value.Signal.UNKNOWN;
                final var val = single(signal);
                final boolean wasTrue = grid[indexInGrid].equals(Value.TRUE);
                markTrue(indexInGrid, wasTrue, persist);
                grid[indexInGrid] = val;
                if (val.equals(Value.TRUE)) {
                    persistTo[indexInGrid] = persist;
                }
            }
        }

        private void setRow(int index, Value vector, long persist) {
            for (var i = 0; i < cols; i++) {
                final int col = cols - 1 - i;
                final int indexInGrid = index * cols + col;
                final Value.Signal signal = i < vector.width() ? vector.get(i)
                        : Value.Signal.UNKNOWN;
                final var val = single(signal);
                final boolean wasTrue = grid[indexInGrid].equals(Value.TRUE);
                markTrue(indexInGrid, wasTrue, persist);
                grid[indexInGrid] = val;
                if (val.equals(Value.TRUE)) {
                    persistTo[indexInGrid] = persist;
                }
            }
        }

        private void setSelect(Value rowVector, Value colVector, long persist) {
            var gridloc = 0;
            for (var i = rows - 1; i >= 0; i--) {
                final Value.Signal rowSignal = i < rowVector.width() ? rowVector.get(i)
                        : Value.Signal.UNKNOWN;
                if (rowSignal == Value.Signal.TRUE) {
                    for (var j = cols - 1; j >= 0; j--, gridloc++) {
                        final int colBit = cols - 1 - j;
                        final Value.Signal colSignal = colBit < colVector.width()
                                ? colVector.get(colBit) : Value.Signal.UNKNOWN;
                        final var val = single(colSignal);
                        final boolean wasTrue = grid[gridloc].equals(Value.TRUE);
                        markTrue(gridloc, wasTrue, persist);
                        grid[gridloc] = val;
                        if (val.equals(Value.TRUE)) {
                            persistTo[gridloc] = persist;
                        }
                    }
                } else {
                    final var whole = rowSignal == Value.Signal.FALSE
                            ? Value.FALSE : Value.ERROR;
                    for (var j = cols - 1; j >= 0; j--, gridloc++) {
                        final boolean wasTrue = grid[gridloc].equals(Value.TRUE);
                        markTrue(gridloc, wasTrue, persist);
                        grid[gridloc] = whole;
                    }
                }
            }
        }

        void evaluate(Map<String, Value> inputs, int persistAttr) {
            tick++;
            final long persist = tick + persistAttr;
            if (inputType.equals("column")) {
                for (var i = 0; i < cols; i++) {
                    final var vector = inputs.get("col" + i);
                    setColumn(i, vector == null ? Value.unknown(rows) : vector, persist);
                }
            } else if (inputType.equals("row")) {
                for (var i = 0; i < rows; i++) {
                    final var vector = inputs.get("row" + i);
                    setRow(i, vector == null ? Value.unknown(cols) : vector, persist);
                }
            } else {
                final var col = inputs.get("col");
                final var row = inputs.get("row");
                setSelect(row == null ? Value.unknown(rows) : row,
                        col == null ? Value.unknown(cols) : col, persist);
            }
            lastTick = tick;
        }
    }

    /** RGB LED observed channel state. */
    public static final class RgbLedState {
        private final boolean activeOnHigh;
        private int rawMask;

        RgbLedState(boolean activeOnHigh) {
            this.activeOnHigh = activeOnHigh;
        }

        public boolean activeOnHigh() {
            return activeOnHigh;
        }

        /** Summary of the propagated inputs: bit 0 red, bit 1 green, bit 2 blue. */
        public int rgbMask() {
            return rawMask;
        }

        public int rgb() {
            return rawMask;
        }

        public boolean red() {
            return (rawMask & 1) != 0;
        }

        public boolean green() {
            return (rawMask & 2) != 0;
        }

        public boolean blue() {
            return (rawMask & 4) != 0;
        }

        private int litMask() {
            return activeOnHigh ? rawMask : (~rawMask) & 7;
        }

        /** Effective lit mask after the active-high/active-low attribute is applied. */
        public int colorMask() {
            return litMask();
        }

        public boolean litRed() {
            return (litMask() & 1) != 0;
        }

        public boolean litGreen() {
            return (litMask() & 2) != 0;
        }

        public boolean litBlue() {
            return (litMask() & 4) != 0;
        }

        public boolean isLit() {
            return litMask() != 0;
        }
    }

    /** 7-segment display observed segment state. */
    public static final class SevenSegmentState {
        private final boolean activeOnHigh;
        private final boolean decimalPoint;
        private int rawMask;

        SevenSegmentState(boolean activeOnHigh, boolean decimalPoint) {
            this.activeOnHigh = activeOnHigh;
            this.decimalPoint = decimalPoint;
        }

        public boolean activeOnHigh() {
            return activeOnHigh;
        }

        public boolean hasDecimalPoint() {
            return decimalPoint;
        }

        /** Raw driven segments (bit i set when input bit i is exactly TRUE). */
        public int segments() {
            return rawMask;
        }

        public int segmentMask() {
            return rawMask;
        }

        public boolean segment(int index) {
            return index >= 0 && index < 8 && ((rawMask >>> index) & 1) != 0;
        }

        public boolean decimalPoint() {
            return decimalPoint && segment(SEGMENT_DP);
        }

        private int mask() {
            return decimalPoint ? 0xFF : 0x7F;
        }

        /** Effective lit segment mask after polarity is applied. */
        public int litMask() {
            return activeOnHigh ? rawMask : (~rawMask) & mask();
        }

        public boolean litSegment(int index) {
            return index >= 0 && index < 8 && ((litMask() >>> index) & 1) != 0;
        }

        public boolean isLit() {
            return litMask() != 0;
        }
    }

    /** Hex digit display observed segment state. */
    public static final class HexDigitState {
        private final boolean decimalPoint;
        private Value input = Value.unknown(4);
        private int rawMask;

        HexDigitState(boolean decimalPoint) {
            this.decimalPoint = decimalPoint;
        }

        public boolean hasDecimalPoint() {
            return decimalPoint;
        }

        public Value input() {
            return input;
        }

        /** Numeric hex value 0..15, or -1 when the input is not fully defined. */
        public int value() {
            final long v = valueToLongSigned(input);
            return v < 0 ? -1 : (int) (v & 0xF);
        }

        public int digit() {
            return value();
        }

        /** Raw segments in shared 7-segment bit order (bit 7 = decimal point). */
        public int segments() {
            return rawMask;
        }

        public int segmentMask() {
            return rawMask;
        }

        public boolean segment(int index) {
            return index >= 0 && index < 8 && ((rawMask >>> index) & 1) != 0;
        }

        public boolean decimalPoint() {
            return decimalPoint && segment(SEGMENT_DP);
        }

        public boolean isLit() {
            return rawMask != 0;
        }
    }

    /** Two-terminal switch state; open outputs all-unknown, closed passes the input. */
    public static final class SwitchState {
        private final int width;
        private boolean closed;

        SwitchState(int width) {
            this.width = width;
        }

        public int width() {
            return width;
        }

        public void setClosed(boolean closed) {
            this.closed = closed;
        }

        public void close() {
            closed = true;
        }

        public void open() {
            closed = false;
        }

        public void toggle() {
            closed = !closed;
        }

        public boolean isClosed() {
            return closed;
        }

        public boolean isOpen() {
            return !closed;
        }
    }

    /** Buzzer observed audio configuration from the last propagation. */
    public static final class BuzzerState {
        private final int volumeWidth;
        private final boolean decaHertz;
        private final String waveform;
        private final int channels;
        private final int smoothLevel;
        private final int smoothWidth;
        private boolean audioEnabled;
        private int frequencyHz;
        private int dutyCycle = 128;
        private double volume = 0.5;
        private long rawFrequency = -1;

        BuzzerState(int volumeWidth, boolean decaHertz, String waveform, int channels,
                int smoothLevel, int smoothWidth) {
            this.volumeWidth = volumeWidth;
            this.decaHertz = decaHertz;
            this.waveform = waveform;
            this.channels = channels;
            this.smoothLevel = smoothLevel;
            this.smoothWidth = smoothWidth;
        }

        public boolean isAudioEnabled() {
            return audioEnabled;
        }

        public boolean isOn() {
            return audioEnabled;
        }

        public int frequencyHz() {
            return frequencyHz;
        }

        /** Frequency before applying the dHz unit division, or -1 when unknown. */
        public long rawFrequency() {
            return rawFrequency;
        }

        public String waveform() {
            return waveform;
        }

        public int channels() {
            return channels;
        }

        public int dutyCycle() {
            return dutyCycle;
        }

        /** Scaled volume as computed by upstream (0..32767, or 0.5 when unknown). */
        public double volume() {
            return volume;
        }

        public int volumeWidth() {
            return volumeWidth;
        }

        public boolean decaHertz() {
            return decaHertz;
        }

        public int smoothLevel() {
            return smoothLevel;
        }

        public int smoothWidth() {
            return smoothWidth;
        }
    }

    /** Slider position/latch state. */
    public static final class SliderState {
        private final int maxPosition = 255;
        private int nrOfBits;
        private int sliderPosition;
        private boolean rightToLeft;

        SliderState(int bits, boolean rightToLeft) {
            this.nrOfBits = bits;
            this.rightToLeft = rightToLeft;
            this.sliderPosition = rightToLeft ? maxPosition : 0;
        }

        public int getSliderPosition() {
            return sliderPosition;
        }

        public void setSliderPosition(int position) {
            sliderPosition = Math.max(0, Math.min(position, maxPosition));
        }

        public int getCurrentBitWidth() {
            return nrOfBits;
        }

        public void setCurrentBitWidth(int width) {
            if (width < 0 || width > 8 || width == nrOfBits) {
                return;
            }
            nrOfBits = width;
        }

        public boolean isRightToLeft() {
            return rightToLeft;
        }

        public void setDirection(boolean rightToLeft) {
            if (this.rightToLeft != rightToLeft) {
                this.rightToLeft = rightToLeft;
                sliderPosition = maxPosition - sliderPosition;
            }
        }

        /** Digitized output value as produced by upstream {@code getCurrentValue()}. */
        public int getCurrentValue() {
            final int complete = rightToLeft ? maxPosition - sliderPosition : sliderPosition;
            return complete >> (8 - nrOfBits);
        }

        public int getValue() {
            return getCurrentValue();
        }

        /** Sets the slider to produce the given digitized output value (0..2^bits-1). */
        public void setValue(int value) {
            final int maxValue = (1 << nrOfBits) - 1;
            final int clamped = Math.max(0, Math.min(value, maxValue));
            final int complete = clamped << (8 - nrOfBits);
            sliderPosition = rightToLeft ? maxPosition - complete : complete;
        }
    }

    /** Two-way switch selector state. */
    public static final class TwoWaySwitchState {
        private boolean toggled;

        TwoWaySwitchState() {
        }

        public void setToggled(boolean toggled) {
            this.toggled = toggled;
        }

        public void setActive(boolean active) {
            this.toggled = active;
        }

        public void toggle() {
            toggled = !toggled;
        }

        public boolean isToggled() {
            return toggled;
        }

        public boolean isActive() {
            return toggled;
        }
    }

    /** Two-pin LED observed direction/polarity state. */
    public static final class TwoPinLedState {
        private final boolean bipolar;
        private int state = TWOPIN_OFF;
        private Value anode = Value.UNKNOWN;
        private Value cathode = Value.UNKNOWN;

        TwoPinLedState(boolean bipolar) {
            this.bipolar = bipolar;
        }

        public boolean bipolar() {
            return bipolar;
        }

        public int state() {
            return state;
        }

        public int getState() {
            return state;
        }

        public Value anode() {
            return anode;
        }

        public Value cathode() {
            return cathode;
        }

        public boolean isOff() {
            return state == TWOPIN_OFF;
        }

        public boolean isForward() {
            return state == TWOPIN_FORWARD;
        }

        public boolean isReverse() {
            return state == TWOPIN_REVERSE;
        }

        /** Upstream logger semantics: TRUE whenever the LED is not off. */
        public boolean isLit() {
            return state != TWOPIN_OFF;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Factories

    private static Definition createButton(String id, Map<String, String> attrs) {
        final var press = attr(attrs, "press", "active").toLowerCase(Locale.ROOT);
        final boolean pressActive;
        if (press.equals("active")) {
            pressActive = true;
        } else if (press.equals("passive")) {
            pressActive = false;
        } else {
            throw new IllegalArgumentException("Invalid Button press attribute: " + press);
        }
        final var state = new ButtonState(pressActive);
        final var ports = List.of(new PortDef("out", false, 1, 0, 0));
        return makeDefinition(id, "Button", LIB_IO, ports, attrs, Map.of(), state,
                inputs -> Map.of("out", state.value()));
    }

    private static Definition createDipSwitch(String id, Map<String, String> attrs) {
        final int n = parseIntAttr(attrs, "number", 8, 1, 32);
        final var facing = parseFacing(attrs, "facing", Facing.NORTH);
        final var reset = attr(attrs, "resetbehavior", "open").toLowerCase(Locale.ROOT);
        final int mask = n >= 32 ? -1 : (1 << n) - 1;
        final int saved = parseHexInt(attrs.get("positions"), 0);
        final int initial;
        switch (reset) {
            case "closed" -> initial = mask;
            case "last" -> initial = saved & mask;
            case "open" -> initial = 0;
            default -> throw new IllegalArgumentException(
                    "Invalid DipSwitch resetbehavior: " + reset);
        }
        int cx = 0;
        int cy = 0;
        int dx = 0;
        int dy = 0;
        if (facing == Facing.WEST) {
            dy = -10;
        } else if (facing == Facing.EAST) {
            dy = 10;
        } else if (facing == Facing.SOUTH) {
            cx = -10 * (n + 1);
            dx = 10;
        } else {
            dx = 10;
        }
        final var ports = new ArrayList<PortDef>(n);
        final var aliases = new LinkedHashMap<String, String>();
        for (var i = 0; i < n; i++) {
            final var name = "out" + i;
            ports.add(new PortDef(name, false, 1,
                    cx + (i + 1) * dx, cy + (i + 1) * dy));
            aliases.put("sw" + i, name);
            aliases.put("bit" + i, name);
        }
        final var state = new DipSwitchState(n, initial);
        return makeDefinition(id, "DipSwitch", LIB_IO, ports, attrs, aliases, state, inputs -> {
            final var result = new LinkedHashMap<String, Value>(n);
            for (var i = 0; i < n; i++) {
                result.put("out" + i, state.bitValue(i));
            }
            return result;
        });
    }

    private static Definition createJoystick(String id, Map<String, String> attrs) {
        final int bits = parseIntAttr(attrs, "bits", 4, 2, 5);
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        final int x0;
        final int y0;
        final int x1;
        final int y1;
        if (facing == Facing.NORTH) {
            x0 = -20;
            y0 = -10;
            x1 = -10;
            y1 = -10;
        } else if (facing == Facing.SOUTH) {
            x0 = -20;
            y0 = 20;
            x1 = -10;
            y1 = 20;
        } else if (facing == Facing.WEST) {
            x0 = -30;
            y0 = 0;
            x1 = -30;
            y1 = 10;
        } else {
            x0 = 0;
            y0 = 0;
            x1 = 0;
            y1 = 10;
        }
        final var ports = List.of(
                new PortDef("x", false, bits, x0, y0),
                new PortDef("y", false, bits, x1, y1));
        final var aliases = Map.of("out0", "x", "out1", "y");
        final var state = new JoystickState(bits);
        return makeDefinition(id, "Joystick", LIB_IO, ports, attrs, aliases, state,
                inputs -> Map.of(
                        "x", Value.known(bits, state.outputX()),
                        "y", Value.known(bits, state.outputY())));
    }

    private static Definition createKeyboard(String id, Map<String, String> attrs) {
        final int buflen = parseIntAttr(attrs, "buflen", 32, 1, 256);
        final var trigger = attr(attrs, "trigger", "rising").toLowerCase(Locale.ROOT);
        final boolean falling = trigger.equals("falling");
        final var state = new KeyboardState(buflen, falling);
        final var ports = List.of(
                new PortDef("clr", true, 1, 20, 10),
                new PortDef("ck", true, 1, 0, 0),
                new PortDef("re", true, 1, 10, 10),
                new PortDef("avl", false, 1, 130, 10),
                new PortDef("out", false, 7, 140, 10));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("clk", "ck");
        aliases.put("clock", "ck");
        aliases.put("clear", "clr");
        aliases.put("enable", "re");
        aliases.put("available", "avl");
        aliases.put("data", "out");
        return makeDefinition(id, "Keyboard", LIB_IO, ports, attrs, aliases, state, inputs -> {
            final var clear = inputs.get("clr");
            final var clock = inputs.get("ck");
            final var enable = inputs.get("re");
            final var previous = state.lastClock;
            state.lastClock = clock == null ? Value.UNKNOWN : clock;
            if (isBit(clear, Value.Signal.TRUE)) {
                state.clear();
            } else if (!isBit(enable, Value.Signal.FALSE)) {
                final boolean go = falling
                        ? isBit(previous, Value.Signal.TRUE)
                                && isBit(clock, Value.Signal.FALSE)
                        : isBit(previous, Value.Signal.FALSE)
                                && isBit(clock, Value.Signal.TRUE);
                if (go) {
                    state.dequeue();
                }
            }
            final char c = state.getChar(0);
            return Map.of(
                    "out", Value.known(7, c & 0x7F),
                    "avl", c != '\0' ? Value.TRUE : Value.FALSE);
        });
    }

    private static Definition createLed(String id, Map<String, String> attrs) {
        final boolean active = parseBoolAttr(attrs, "active", true);
        final var state = new LedState(active);
        final var ports = List.of(new PortDef("in", true, 1, 0, 0));
        return makeDefinition(id, "LED", LIB_IO, ports, attrs, Map.of(), state, inputs -> {
            final var value = inputs.get("in");
            state.value = value == null ? Value.UNKNOWN : fitInput(value, 1);
            return Map.of();
        });
    }

    private static Definition createLedBar(String id, Map<String, String> attrs) {
        final var rawInput = attr(attrs, "inputtype", "column").toLowerCase(Locale.ROOT);
        final String inputType;
        switch (rawInput) {
            case "column", "separated" -> inputType = "column";
            case "row", "onewire", "one_wire" -> inputType = "row";
            case "select" -> inputType = "select";
            default -> throw new IllegalArgumentException(
                    "Invalid LedBar inputtype: " + rawInput);
        }
        final int cols = parseIntAttr(attrs, "matrixcols", 8, 1, Value.MAX_WIDTH);
        final int rows = parseIntAttr(attrs, "matrixrows", 1, 1, Value.MAX_WIDTH);
        final int height = parseIntAttr(attrs, "height", 3, 1, 8);
        final int persist = parseNonNegativeInt(attrs, "persist", 0);
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        final var sellocRaw = attr(attrs, "selloc", "bl").toLowerCase(Locale.ROOT);
        final boolean selectBottomLeft;
        if (sellocRaw.equals("bl") || sellocRaw.equals("bottomleft")
                || sellocRaw.equals("bottom-left")) {
            selectBottomLeft = true;
        } else if (sellocRaw.equals("tr") || sellocRaw.equals("topright")
                || sellocRaw.equals("top-right")) {
            selectBottomLeft = false;
        } else {
            throw new IllegalArgumentException("Invalid LedBar selloc: " + sellocRaw);
        }

        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        if (inputType.equals("column")) {
            final int y = selectBottomLeft ? 0 : rows * -10 * height;
            for (var i = 0; i < cols; i++) {
                final var p = rotateEastOffset(10 * i, y, facing);
                final var name = "col" + i;
                ports.add(new PortDef(name, true, rows, p[0], p[1]));
                aliases.put("in" + i, name);
                aliases.put("seg" + i, name);
            }
        } else if (inputType.equals("row")) {
            final int x = selectBottomLeft ? 0 : cols * 10;
            for (var i = 0; i < rows; i++) {
                final var p = rotateEastOffset(x, 10 * i, facing);
                final var name = "row" + i;
                ports.add(new PortDef(name, true, cols, p[0], p[1]));
                aliases.put("in" + i, name);
            }
        } else {
            if (rows <= 1) {
                final var c = rotateEastOffset(0, 0, facing);
                final var r = rotateEastOffset(10 * cols, 0, facing);
                ports.add(new PortDef("col", true, cols, c[0], c[1]));
                ports.add(new PortDef("row", true, rows, r[0], r[1]));
            } else {
                final int x = selectBottomLeft ? 0 : cols * 10;
                final var c = rotateEastOffset(x, 0, facing);
                final var r = rotateEastOffset(x, 10, facing);
                ports.add(new PortDef("col", true, cols, c[0], c[1]));
                ports.add(new PortDef("row", true, rows, r[0], r[1]));
            }
            aliases.put("in0", "col");
            aliases.put("in1", "row");
        }
        final var state = new LedBarState(rows, cols, inputType, height, selectBottomLeft);
        return makeDefinition(id, "LedBar", LIB_IO, ports, attrs, aliases, state, inputs -> {
            state.evaluate(inputs, persist);
            return Map.of();
        });
    }

    private static Definition createRgbLed(String id, Map<String, String> attrs) {
        final boolean active = parseBoolAttr(attrs, "active", true);
        final var facing = parseFacing(attrs, "facing", Facing.WEST);
        int cx = 0;
        int cy = 0;
        int dx = 0;
        int dy = 0;
        if (facing == Facing.NORTH) {
            cy = 10;
            dx = 10;
        } else if (facing == Facing.EAST) {
            cx = -10;
            dy = 10;
        } else if (facing == Facing.SOUTH) {
            cy = -10;
            dx = -10;
        } else {
            cx = 10;
            dy = -10;
        }
        final var ports = List.of(
                new PortDef("red", true, 1, 0, 0),
                new PortDef("green", true, 1, cx + dx, cy + dy),
                new PortDef("blue", true, 1, cx - dx, cy - dy));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("r", "red");
        aliases.put("g", "green");
        aliases.put("b", "blue");
        aliases.put("in0", "red");
        aliases.put("in1", "green");
        aliases.put("in2", "blue");
        final var state = new RgbLedState(active);
        return makeDefinition(id, "RGBLED", LIB_IO, ports, attrs, aliases, state, inputs -> {
            var summary = 0;
            if (isBit(inputs.get("red"), Value.Signal.TRUE)) {
                summary |= 1;
            }
            if (isBit(inputs.get("green"), Value.Signal.TRUE)) {
                summary |= 2;
            }
            if (isBit(inputs.get("blue"), Value.Signal.TRUE)) {
                summary |= 4;
            }
            state.rawMask = summary;
            return Map.of();
        });
    }

    private static Definition createSevenSegment(String id, Map<String, String> attrs) {
        final boolean dp = parseBoolAttr(attrs, "decimalpoint", true);
        final boolean active = parseBoolAttr(attrs, "active", true);
        final var inputRaw = attr(attrs, "input", "separate").toLowerCase(Locale.ROOT);
        final boolean bus;
        if (inputRaw.equals("separate")) {
            bus = false;
        } else if (inputRaw.equals("bus")) {
            bus = true;
        } else {
            throw new IllegalArgumentException("Invalid 7-segment input mode: " + inputRaw);
        }
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        final var names = new String[] {"a", "b", "c", "d", "e", "f", "g", "dp"};
        if (bus) {
            final var side = parseFacing(attrs, "busside", Facing.WEST);
            final int ox = -5;
            final int oy = 0;
            final int width = 40;
            final int height = 60;
            final int middle = (int) (Math.ceil((ox + width / 2.0) / 20.0) * 10);
            int px;
            int py;
            switch (side) {
                case NORTH -> {
                    px = middle;
                    py = oy;
                }
                case SOUTH -> {
                    px = middle;
                    py = oy + height;
                }
                case EAST -> {
                    final double cells = (ox + width) / 10.0;
                    px = (int) Math.ceil(cells) * 10;
                    py = oy + height / 2;
                }
                default -> {
                    final double cells = ox / 10.0;
                    px = (int) Math.floor(cells) * 10;
                    py = oy + height / 2;
                }
            }
            ports.add(new PortDef("in", true, dp ? 8 : 7, px, py));
            aliases.put("bus", "in");
            aliases.put("segments", "in");
        } else {
            final int[] xs = {20, 30, 20, 10, 0, 10, 0, 30};
            final int[] ys = {0, 0, 60, 60, 60, 0, 0, 60};
            for (var i = 0; i < 7; i++) {
                ports.add(new PortDef(names[i], true, 1, xs[i], ys[i]));
                aliases.put("segment_" + names[i].toUpperCase(Locale.ROOT), names[i]);
            }
            if (dp) {
                ports.add(new PortDef("dp", true, 1, 30, 60));
                aliases.put("decimalpoint", "dp");
            }
        }
        final var state = new SevenSegmentState(active, dp);
        return makeDefinition(id, "7-Segment Display", LIB_IO, ports, attrs, aliases, state,
                inputs -> {
                    final int width = dp ? 8 : 7;
                    var summary = 0;
                    if (bus) {
                        final var value = inputs.get("in");
                        for (var i = 0; i < width; i++) {
                            final var bit = value != null && i < value.width()
                                    ? value.get(i) : Value.Signal.UNKNOWN;
                            if (bit == Value.Signal.TRUE) {
                                summary |= 1 << i;
                            }
                        }
                    } else {
                        for (var i = 0; i < 7; i++) {
                            if (isBit(inputs.get(names[i]), Value.Signal.TRUE)) {
                                summary |= 1 << i;
                            }
                        }
                        if (dp && isBit(inputs.get("dp"), Value.Signal.TRUE)) {
                            summary |= 1 << SEGMENT_DP;
                        }
                    }
                    state.rawMask = summary;
                    return Map.of();
                });
    }

    private static Definition createHexDigit(String id, Map<String, String> attrs) {
        final boolean dp = parseBoolAttr(attrs, "decimalpoint", true);
        final var ports = new ArrayList<PortDef>();
        ports.add(new PortDef("hex", true, 4, 0, 0));
        if (dp) {
            ports.add(new PortDef("dp", true, 1, 20, 0));
        }
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("in", "hex");
        aliases.put("in0", "hex");
        aliases.put("digit", "hex");
        aliases.put("decimalpoint", "dp");
        final var state = new HexDigitState(dp);
        return makeDefinition(id, "Hex Digit Display", LIB_IO, ports, attrs, aliases, state,
                inputs -> {
                    final var hexIn = inputs.get("hex");
                    final var fitted = hexIn == null ? Value.unknown(4) : fitInput(hexIn, 4);
                    state.input = fitted;
                    final long raw = valueToLongSigned(fitted);
                    final int value = raw < 0 ? -1 : (int) (raw & 0xF);
                    final int segs = getSegs(value);
                    var summary = 0;
                    if ((segs & SEG_C_MASK) != 0) {
                        summary |= 1 << SEGMENT_C;
                    }
                    if ((segs & SEG_B_MASK) != 0) {
                        summary |= 1 << SEGMENT_B;
                    }
                    if ((segs & SEG_D_MASK) != 0) {
                        summary |= 1 << SEGMENT_D;
                    }
                    if ((segs & SEG_G_MASK) != 0) {
                        summary |= 1 << SEGMENT_G;
                    }
                    if ((segs & SEG_A_MASK) != 0) {
                        summary |= 1 << SEGMENT_A;
                    }
                    if ((segs & SEG_E_MASK) != 0) {
                        summary |= 1 << SEGMENT_E;
                    }
                    if ((segs & SEG_F_MASK) != 0) {
                        summary |= 1 << SEGMENT_F;
                    }
                    if (dp) {
                        final var dpVal = inputs.get("dp");
                        if (dpVal != null && valueToLongSigned(dpVal) == 1) {
                            summary |= 1 << SEGMENT_DP;
                        }
                    }
                    state.rawMask = summary;
                    return Map.of();
                });
    }

    private static Definition createSwitch(String id, Map<String, String> attrs) {
        final int width = parseIntAttr(attrs, "width", 1, 1, Value.MAX_WIDTH);
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        final int ix;
        final int iy;
        switch (facing) {
            case EAST -> {
                ix = -20;
                iy = 0;
            }
            case WEST -> {
                ix = 20;
                iy = 0;
            }
            case NORTH -> {
                ix = 0;
                iy = 20;
            }
            default -> {
                ix = 0;
                iy = -20;
            }
        }
        final var ports = List.of(
                new PortDef("in", true, width, ix, iy),
                new PortDef("out", false, width, 0, 0));
        final var aliases = Map.of("in0", "in");
        final var state = new SwitchState(width);
        return makeDefinition(id, "Switch", LIB_IO_EXTRA, ports, attrs, aliases, state, inputs -> {
            if (!state.isClosed()) {
                return Map.of("out", Value.unknown(width));
            }
            return Map.of("out", fitInput(inputs.get("in"), width));
        });
    }

    private static Definition createBuzzer(String id, Map<String, String> attrs) {
        final var facing = parseFacing(attrs, "facing", Facing.WEST);
        final var selectLocRaw = attr(attrs, "selectloc", "bl").toLowerCase(Locale.ROOT);
        final boolean selectTopRight;
        if (selectLocRaw.equals("bl") || selectLocRaw.equals("bottomleft")
                || selectLocRaw.equals("bottom-left")) {
            selectTopRight = false;
        } else if (selectLocRaw.equals("tr") || selectLocRaw.equals("topright")
                || selectLocRaw.equals("top-right")) {
            selectTopRight = true;
        } else {
            throw new IllegalArgumentException("Invalid Buzzer selectloc: " + selectLocRaw);
        }
        final int volWidth = parseIntAttr(attrs, "vol_width", 7, 1, Value.MAX_WIDTH);
        final var freqMeasure = attr(attrs, "freq_measure", "Hz");
        final boolean decaHertz = freqMeasure.equalsIgnoreCase("dHz");
        if (!decaHertz && !freqMeasure.equalsIgnoreCase("Hz")) {
            throw new IllegalArgumentException("Invalid Buzzer freq_measure: " + freqMeasure);
        }
        final var waveRaw = attr(attrs, "waveform", "Sine");
        final String waveform;
        switch (waveRaw.toLowerCase(Locale.ROOT)) {
            case "sine" -> waveform = "Sine";
            case "square" -> waveform = "Square";
            case "triangle" -> waveform = "Triangle";
            case "sawtooth" -> waveform = "Sawtooth";
            case "noise" -> waveform = "Noise";
            default -> throw new IllegalArgumentException("Invalid Buzzer waveform: " + waveRaw);
        }
        final var channelRaw = attr(attrs, "channel", "3").toLowerCase(Locale.ROOT);
        final int channels;
        switch (channelRaw) {
            case "3", "both" -> channels = 3;
            case "1", "left" -> channels = 1;
            case "2", "right" -> channels = 2;
            default -> throw new IllegalArgumentException("Invalid Buzzer channel: " + channelRaw);
        }
        final int smoothLevel = parseIntAttr(attrs, "smooth_level", 2, 0, 10);
        final int smoothWidth = parseIntAttr(attrs, "smooth_width", 2, 1, 10);

        final int freqX;
        final int freqY;
        final int volX;
        final int volY;
        if (facing == Facing.EAST || facing == Facing.WEST) {
            freqX = 0;
            freqY = -10;
            volX = 0;
            volY = 10;
        } else {
            freqX = -10;
            freqY = 0;
            volX = 10;
            volY = 0;
        }
        int xPw = 20;
        int yPw = 20;
        if (facing == Facing.NORTH || facing == Facing.SOUTH) {
            if (selectTopRight) {
                xPw *= -1;
            }
            if (facing == Facing.SOUTH) {
                yPw *= -1;
            }
        } else {
            if (facing == Facing.EAST) {
                xPw *= -1;
            }
            if (selectTopRight) {
                yPw *= -1;
            }
        }
        final var ports = List.of(
                new PortDef("freq", true, 14, freqX, freqY),
                new PortDef("vol", true, volWidth, volX, volY),
                new PortDef("enable", true, 1, 0, 0),
                new PortDef("pw", true, 8, xPw, yPw));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("frequency", "freq");
        aliases.put("volume", "vol");
        aliases.put("en", "enable");
        aliases.put("duty", "pw");
        aliases.put("in0", "freq");
        aliases.put("in1", "vol");
        aliases.put("in2", "enable");
        aliases.put("in3", "pw");
        final var state = new BuzzerState(volWidth, decaHertz, waveform, channels,
                smoothLevel, smoothWidth);
        return makeDefinition(id, "Buzzer", LIB_IO_EXTRA, ports, attrs, aliases, state,
                inputs -> {
                    final var enable = inputs.get("enable");
                    state.audioEnabled = isBit(enable, Value.Signal.TRUE);
                    final var freqValue = inputs.get("freq");
                    final long rawFreq = valueToLongSigned(freqValue);
                    state.rawFrequency = rawFreq;
                    if (rawFreq >= 0) {
                        int hz = (int) rawFreq;
                        if (decaHertz) {
                            hz /= 10;
                        }
                        state.frequencyHz = hz;
                    } else {
                        state.frequencyHz = 440;
                    }
                    final var pwValue = inputs.get("pw");
                    if (pwValue != null && pwValue.isFullyDefined()) {
                        state.dutyCycle = (int) valueToLongSigned(pwValue);
                    } else {
                        state.dutyCycle = 128;
                    }
                    final var volValue = inputs.get("vol");
                    if (volValue != null && volValue.isFullyDefined()) {
                        final long vol = valueToLongSigned(volValue);
                        state.volume = ((vol & 0xffffffffL) * 32767L)
                                / (Math.pow(2, volWidth) - 1);
                    } else {
                        state.volume = 0.5;
                    }
                    return Map.of();
                });
    }

    private static Definition createSlider(String id, Map<String, String> attrs) {
        final int width = parseIntAttr(attrs, "width", 8, 1, 8);
        final var dirRaw = attr(attrs, "direction", "left_to_right").toLowerCase(Locale.ROOT);
        final boolean rightToLeft;
        switch (dirRaw) {
            case "left_to_right", "ltr", "lefttoright" -> rightToLeft = false;
            case "right_to_left", "rtl", "righttoleft" -> rightToLeft = true;
            default -> throw new IllegalArgumentException("Invalid Slider direction: " + dirRaw);
        }
        final var ports = List.of(new PortDef("out", false, width, 0, 0));
        final var state = new SliderState(width, rightToLeft);
        return makeDefinition(id, "Slider", LIB_IO_EXTRA, ports, attrs, Map.of(), state,
                inputs -> {
                    state.setDirection(rightToLeft);
                    state.setCurrentBitWidth(width);
                    return Map.of("out", Value.known(width, state.getCurrentValue()));
                });
    }

    private static Definition createTwoWaySwitch(String id, Map<String, String> attrs) {
        final int width = parseIntAttr(attrs, "width", 1, 1, Value.MAX_WIDTH);
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        final var modeRaw = attr(attrs, "mode", "1in2out").toLowerCase(Locale.ROOT);
        final boolean oneInTwoOut;
        if (modeRaw.equals("1in2out")) {
            oneInTwoOut = true;
        } else if (modeRaw.equals("2in1out")) {
            oneInTwoOut = false;
        } else {
            throw new IllegalArgumentException("Invalid TwoWaySwitch mode: " + modeRaw);
        }
        final int commonX = oneInTwoOut ? -20 : 20;
        final int pairX = oneInTwoOut ? 20 : -20;
        final int p0x;
        final int p0y;
        final int p1x;
        final int p1y;
        final int p2x;
        final int p2y;
        switch (facing) {
            case EAST -> {
                p0x = commonX;
                p0y = 0;
                p1x = pairX;
                p1y = -10;
                p2x = pairX;
                p2y = 10;
            }
            case WEST -> {
                p0x = -commonX;
                p0y = 0;
                p1x = -pairX;
                p1y = -10;
                p2x = -pairX;
                p2y = 10;
            }
            case SOUTH -> {
                p0x = 0;
                p0y = -commonX;
                p1x = -10;
                p1y = -pairX;
                p2x = 10;
                p2y = -pairX;
            }
            default -> {
                p0x = 0;
                p0y = commonX;
                p1x = -10;
                p1y = pairX;
                p2x = 10;
                p2y = pairX;
            }
        }
        final List<PortDef> ports;
        final Map<String, String> aliases;
        if (oneInTwoOut) {
            ports = List.of(
                    new PortDef("in", true, width, p0x, p0y),
                    new PortDef("out0", false, width, p1x, p1y),
                    new PortDef("out1", false, width, p2x, p2y));
            aliases = Map.of("common", "in", "pair1", "out0", "pair2", "out1");
        } else {
            ports = List.of(
                    new PortDef("out", false, width, p0x, p0y),
                    new PortDef("in0", true, width, p1x, p1y),
                    new PortDef("in1", true, width, p2x, p2y));
            aliases = Map.of("common", "out", "pair1", "in0", "pair2", "in1");
        }
        final var state = new TwoWaySwitchState();
        return makeDefinition(id, "TwoWaySwitch", LIB_IO_EXTRA, ports, attrs, aliases, state,
                inputs -> {
                    if (oneInTwoOut) {
                        final var in = fitInput(inputs.get("in"), width);
                        final var unknown = Value.unknown(width);
                        final boolean toSecond = state.isToggled();
                        return Map.of(
                                "out0", toSecond ? unknown : in,
                                "out1", toSecond ? in : unknown);
                    }
                    final var selected = state.isToggled()
                            ? inputs.get("in1") : inputs.get("in0");
                    return Map.of("out", fitInput(selected, width));
                });
    }

    private static Definition createTwoPinLed(String id, Map<String, String> attrs) {
        final var facing = parseFacing(attrs, "facing", Facing.WEST);
        final boolean bipolar = parseBoolAttr(attrs, "bipolar", false);
        final int ax;
        final int ay;
        final int kx;
        final int ky;
        switch (facing) {
            case WEST -> {
                ax = -10;
                ay = 0;
                kx = 10;
                ky = 0;
            }
            case EAST -> {
                ax = 10;
                ay = 0;
                kx = -10;
                ky = 0;
            }
            case NORTH -> {
                ax = 0;
                ay = 10;
                kx = 0;
                ky = -10;
            }
            default -> {
                ax = 0;
                ay = -10;
                kx = 0;
                ky = 10;
            }
        }
        final var ports = List.of(
                new PortDef("anode", true, 1, ax, ay),
                new PortDef("cathode", true, 1, kx, ky));
        final var aliases = Map.of("a", "anode", "k", "cathode");
        final var state = new TwoPinLedState(bipolar);
        return makeDefinition(id, "TWOPINLED", LIB_IO_EXTRA, ports, attrs, aliases, state,
                inputs -> {
                    final var anode = inputs.get("anode");
                    final var cathode = inputs.get("cathode");
                    state.anode = anode == null ? Value.UNKNOWN : fitInput(anode, 1);
                    state.cathode = cathode == null ? Value.UNKNOWN : fitInput(cathode, 1);
                    final boolean forward = isBit(state.anode, Value.Signal.TRUE)
                            && isBit(state.cathode, Value.Signal.FALSE);
                    final boolean reverse = isBit(state.anode, Value.Signal.FALSE)
                            && isBit(state.cathode, Value.Signal.TRUE);
                    state.state = bipolar && reverse ? TWOPIN_REVERSE
                            : forward ? TWOPIN_FORWARD : TWOPIN_OFF;
                    return Map.of();
                });
    }

    // ---------------------------------------------------------------------------------------------
    // Hex digit segment table (mirrors upstream HexDigit.getSegs and mask constants)

    public static final int SEG_A_MASK = 0x0010000;
    public static final int SEG_B_MASK = 0x0000010;
    public static final int SEG_C_MASK = 0x0000001;
    public static final int SEG_D_MASK = 0x0000100;
    public static final int SEG_E_MASK = 0x0100000;
    public static final int SEG_F_MASK = 0x1000000;
    public static final int SEG_G_MASK = 0x0001000;

    /** Returns the upstream {@code 0xFEAGDBC} segment pattern for a hex value or -1/other. */
    public static int getSegs(int value) {
        switch (value) {
            case 0: return 0x1110111;
            case 1: return 0x0000011;
            case 2: return 0x0111110;
            case 3: return 0x0011111;
            case 4: return 0x1001011;
            case 5: return 0x1011101;
            case 6: return 0x1111101;
            case 7: return 0x0010011;
            case 8: return 0x1111111;
            case 9: return 0x1011011;
            case 10: return 0x1111011;
            case 11: return 0x1101101;
            case 12: return 0x1110100;
            case 13: return 0x0101111;
            case 14: return 0x1111100;
            case 15: return 0x1111000;
            case -1: return 0; // upstream NO_DATA_DISPLAY == BLANK
            default: return SEG_A_MASK | SEG_D_MASK | SEG_G_MASK;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers

    private static Definition makeDefinition(String id, String componentName, String library,
            List<PortDef> ports, Map<String, String> attrs, Map<String, String> aliases,
            Object state, ComponentNode.Evaluator evaluator) {
        final var inputs = new ArrayList<String>();
        final var outputs = new ArrayList<String>();
        for (final var port : ports) {
            if (port.input()) {
                inputs.add(port.name());
            } else {
                outputs.add(port.name());
            }
        }
        final var node = new ComponentNode(id, inputs, outputs, evaluator);
        return new Definition(componentName, library, id, ports, aliases, attrs, state, node);
    }

    private static String attr(Map<String, String> attrs, String key, String defaultValue) {
        final var value = attrs.get(key);
        return value == null || value.isEmpty() ? defaultValue : value;
    }

    private static int parseIntAttr(Map<String, String> attrs, String key, int defaultValue,
            int min, int max) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        final int value;
        try {
            value = Integer.parseInt(raw.trim());
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException(
                    "Invalid integer for " + key + ": " + raw, exception);
        }
        if (value < min || value > max) {
            throw new IllegalArgumentException(
                    "Attribute " + key + "=" + value + " out of range " + min + ".." + max);
        }
        return value;
    }

    private static int parseNonNegativeInt(Map<String, String> attrs, String key,
            int defaultValue) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        try {
            final long value = Long.parseLong(raw.trim());
            if (value < 0 || value > Integer.MAX_VALUE) {
                throw new IllegalArgumentException(
                        "Attribute " + key + " out of range: " + raw);
            }
            return (int) value;
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid integer for " + key + ": " + raw,
                    exception);
        }
    }

    private static int parseHexInt(String raw, int defaultValue) {
        if (raw == null || raw.trim().isEmpty()) {
            return defaultValue;
        }
        var text = raw.trim().toLowerCase(Locale.ROOT);
        var negative = false;
        if (text.startsWith("-") || text.startsWith("+")) {
            negative = text.startsWith("-");
            text = text.substring(1);
        }
        try {
            final long parsed;
            if (text.startsWith("0x")) {
                parsed = Long.parseUnsignedLong(text.substring(2), 16);
            } else if (text.startsWith("0b")) {
                parsed = Long.parseUnsignedLong(text.substring(2), 2);
            } else if (text.startsWith("0") && text.length() > 1) {
                parsed = Long.parseUnsignedLong(text.substring(1), 8);
            } else {
                parsed = Long.parseUnsignedLong(text, 10);
            }
            final long signed = negative ? -parsed : parsed;
            return (int) signed;
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid integer value: " + raw, exception);
        }
    }

    private static boolean parseBoolAttr(Map<String, String> attrs, String key,
            boolean defaultValue) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "true", "1", "yes" -> {
                return true;
            }
            case "false", "0", "no" -> {
                return false;
            }
            default -> throw new IllegalArgumentException(
                    "Invalid boolean for " + key + ": " + raw);
        }
    }

    private static Facing parseFacing(Map<String, String> attrs, String key,
            Facing defaultValue) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "east" -> Facing.EAST;
            case "north" -> Facing.NORTH;
            case "west" -> Facing.WEST;
            case "south" -> Facing.SOUTH;
            default -> throw new IllegalArgumentException("Invalid facing: " + raw);
        };
    }

    private static int[] rotateEastOffset(int dx, int dy, Facing facing) {
        return switch (facing) {
            case EAST -> new int[] {dx, dy};
            case NORTH -> new int[] {dy, -dx};
            case WEST -> new int[] {-dx, -dy};
            case SOUTH -> new int[] {-dy, dx};
        };
    }

    private static boolean isBit(Value value, Value.Signal signal) {
        return value != null && value.width() == 1 && value.get(0) == signal;
    }

    private static Value fitInput(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width && i < value.width(); i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    /** Mirrors upstream {@code Value.toLongValue()}: -1 when unknown or error bits exist. */
    private static long valueToLongSigned(Value value) {
        if (value == null || !value.isFullyDefined()) {
            return -1L;
        }
        var result = 0L;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }
}
