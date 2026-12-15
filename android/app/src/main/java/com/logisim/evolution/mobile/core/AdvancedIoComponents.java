package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Port layouts, state objects and evaluators for the remaining upstream {@code std/bfh},
 * {@code std/io} and {@code std/io/extra} components.
 *
 * <p>Supported components: Binary to BCD, BCD to seven segment, LED Matrix, TTY, Port I/O,
 * Reptar Local Bus, Telnet, Real-Time Clock, Matrix Keypad, RGB Video, PLA (extra), Digital
 * oscilloscope and NE555. Platform facilities (wall clock, nanosecond timer, Telnet socket, video
 * frame sink and Reptar board bus) are isolated behind the adapter interfaces in this file; the
 * default nodes are self-contained and deterministic apart from the documented wall-clock/timer
 * defaults.
 */
public final class AdvancedIoComponents {

    private AdvancedIoComponents() {
    }

    public static final String LIB_BFH = "BFH-Praktika";
    public static final String LIB_IO = "I/O";
    public static final String LIB_IO_EXTRA = "Input/Output-Extra";

    public static final int SEGMENT_A = 0;
    public static final int SEGMENT_B = 1;
    public static final int SEGMENT_C = 2;
    public static final int SEGMENT_D = 3;
    public static final int SEGMENT_E = 4;
    public static final int SEGMENT_F = 5;
    public static final int SEGMENT_G = 6;

    public enum Facing {
        EAST, NORTH, WEST, SOUTH
    }

    /** One component port, with upstream geometry offsets from the component origin. */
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

    /** A created component: node, port layout, normalized attributes and mutable state. */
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

        public String componentName() {
            return componentName;
        }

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

        public Map<String, String> attributes() {
            return attributes;
        }

        public Object state() {
            return state;
        }

        public <T> T stateAs(Class<T> type) {
            Objects.requireNonNull(type, "type must not be null");
            return type.isInstance(state) ? type.cast(state) : null;
        }

        public BinToBcdState binToBcd() {
            return stateAs(BinToBcdState.class);
        }

        public BcdToSevenSegmentState bcdToSevenSegment() {
            return stateAs(BcdToSevenSegmentState.class);
        }

        public LedMatrixState ledMatrix() {
            return stateAs(LedMatrixState.class);
        }

        public TtyState tty() {
            return stateAs(TtyState.class);
        }

        public PortIoState portIo() {
            return stateAs(PortIoState.class);
        }

        public ReptarLocalBusState reptarLocalBus() {
            return stateAs(ReptarLocalBusState.class);
        }

        public TelnetState telnet() {
            return stateAs(TelnetState.class);
        }

        public RealTimeClockState realTimeClock() {
            return stateAs(RealTimeClockState.class);
        }

        public MatrixKeypadState matrixKeypad() {
            return stateAs(MatrixKeypadState.class);
        }

        public RgbVideoState rgbVideo() {
            return stateAs(RgbVideoState.class);
        }

        public PlaState pla() {
            return stateAs(PlaState.class);
        }

        public DigitalOscilloscopeState oscilloscope() {
            return stateAs(DigitalOscilloscopeState.class);
        }

        public Ne555State ne555() {
            return stateAs(Ne555State.class);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Platform adapter interfaces

    /** Wall-clock source for the Real-Time Clock; override for deterministic tests. */
    @FunctionalInterface
    public interface ClockSource {
        long currentTimeMillis();
    }

    /** Monotonic nanosecond source for NE555; {@code running} mirrors simulator auto-propagation. */
    public interface TimeSource {
        long nanoTime();

        default boolean running() {
            return true;
        }
    }

    /** Optional Telnet transport endpoint (socket or in-memory test peer). */
    public interface TelnetEndpoint {
        void send(int value);

        default void close() {
        }
    }

    /** Optional RGB Video frame observer (renderer / surface adapter). */
    public interface VideoSink {
        void pixelChanged(int x, int y, int rgb);

        void cleared();
    }

    /** Board adapter for the Reptar Local Bus; the upstream simulator itself does not implement it. */
    public interface ReptarLocalBusAdapter {
        Map<String, Value> evaluate(Map<String, Value> inputs);
    }

    // ---------------------------------------------------------------------------------------------
    // Public factory

    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        switch (normalizeComponentName(componentName)) {
            case "binarytobcd":
                return createBinToBcd(id, attrs);
            case "bcdtosevensegment":
                return createBcdToSevenSegment(id, attrs);
            case "ledmatrix":
                return createLedMatrix(id, attrs);
            case "tty":
                return createTty(id, attrs);
            case "portio":
                return createPortIo(id, attrs);
            case "reptarlocalbus":
                return createReptarLocalBus(id, attrs);
            case "telnet":
                return createTelnet(id, attrs);
            case "realtimeclock":
                return createRealTimeClock(id, attrs);
            case "matrixkeypad":
                return createMatrixKeypad(id, attrs);
            case "rgbvideo":
                return createRgbVideo(id, attrs);
            case "pla":
                return createPla(id, attrs);
            case "digitaloscilloscope":
                return createDigitalOscilloscope(id, attrs);
            case "ne555":
                return createNe555(id, attrs);
            default:
                throw new IllegalArgumentException(
                        "Unsupported advanced I/O component: " + componentName);
        }
    }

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
            case "binarytobcd", "bintobcd", "binarytobcdconverter",
                    "binarytobcdconversion" -> "binarytobcd";
            case "bcdtosevensegment", "bcdtosevensegmentdisplay",
                    "bcdto7segmentdecoder", "bcdto7segment", "bcdtosevenseg" ->
                    "bcdtosevensegment";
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
    // BFH components

    /** Binary to BCD converter observed state. */
    public static final class BinToBcdState {
        private final int bitWidth;
        private final int digitCount;
        private Value input = Value.unknown(9);
        private int[] digits;

        BinToBcdState(int bitWidth) {
            this.bitWidth = bitWidth;
            this.digitCount = (int) (Math.log10(1 << bitWidth) + 1.0);
            this.digits = new int[digitCount];
        }

        public int bitWidth() {
            return bitWidth;
        }

        public int digitCount() {
            return digitCount;
        }

        public Value input() {
            return input;
        }

        /** Decimal value or -1 when the input has non-binary bits. */
        public int value() {
            if (!input.isFullyDefined()) {
                return -1;
            }
            return (int) valueToLongUnsigned(input);
        }

        /** Digit for decimal weight {@code Math.pow(10, index)} (index 0 = units). */
        public int digit(int index) {
            return index >= 0 && index < digits.length ? digits[index] : 0;
        }

        public int[] digits() {
            return digits.clone();
        }

        public String decimalString() {
            final var b = new StringBuilder();
            for (var i = digits.length - 1; i >= 0; i--) {
                b.append(digits[i]);
            }
            return b.toString();
        }
    }

    private static Definition createBinToBcd(String id, Map<String, String> attrs) {
        final int bits = parseIntAttr(attrs, "binvalue",
                parseIntAttr(attrs, "width", 9, 4, 13), 4, 13);
        final var state = new BinToBcdState(bits);
        final int count = state.digitCount();
        final var ports = new ArrayList<PortDef>();
        ports.add(new PortDef("binValue", true, bits, -30, 0));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("bin", "binValue");
        aliases.put("in", "binValue");
        aliases.put("input", "binValue");
        final var outputNames = new ArrayList<String>();
        for (var i = count; i > 0; i--) {
            final int factor = (int) Math.pow(10.0, i - 1);
            final var name = "bcd" + factor;
            outputNames.add(name);
            ports.add(new PortDef(name, false, 4, (count - i) * 60, -20));
            aliases.put("out" + (i - 1), name);
            aliases.put("digit" + (i - 1), name);
            aliases.put("d" + (i - 1), name);
        }
        return makeDefinition(id, "Binary to BCD", LIB_BFH, ports, aliases, attrs, state,
                inputs -> {
                    final var raw = inputs.get("binValue");
                    final var in = fitInput(raw, bits);
                    state.input = in;
                    int binValue = in.isFullyDefined() ? (int) valueToLongUnsigned(in) : -1;
                    final var out = new LinkedHashMap<String, Value>();
                    final var digits = new int[count];
                    for (var i = count; i > 0; i--) {
                        final int factor = (int) Math.pow(10.0, i - 1);
                        final int number = binValue / factor;
                        digits[i - 1] = number & 0xF;
                        out.put("bcd" + factor, Value.known(4, number));
                        binValue -= number * factor;
                    }
                    state.digits = digits;
                    return out;
                });
    }

    /** BCD to seven segment decoder observed state. */
    public static final class BcdToSevenSegmentState {
        private Value input = Value.unknown(4);
        private int segments;
        private boolean defined;

        public Value input() {
            return input;
        }

        public boolean isDefined() {
            return defined;
        }

        /** Active segment mask (bit 0=A ... bit 6=G), or -1 when all outputs are unknown. */
        public int segments() {
            return defined ? segments : -1;
        }

        public boolean segment(int index) {
            final var p = portValue(index);
            return p != null && p.equals(Value.TRUE);
        }

        public Value portValue(int index) {
            if (!defined) {
                return Value.UNKNOWN;
            }
            return ((segments >>> index) & 1) != 0 ? Value.TRUE : Value.FALSE;
        }

        public int digit() {
            if (!defined) {
                return -1;
            }
            return (int) valueToLongUnsigned(input) & 0xF;
        }
    }

    private static final int[] BCD_SEGMENTS = {
        0b0111111, 0b0000110, 0b1011011, 0b1001111, 0b1100110,
        0b1101101, 0b1111101, 0b0000111, 0b1111111, 0b1101111
    };

    private static Definition createBcdToSevenSegment(String id, Map<String, String> attrs) {
        final var names = new String[] {"a", "b", "c", "d", "e", "f", "g"};
        final int[] xs = {20, 30, 20, 10, 0, 10, 0};
        final int[] ys = {0, 0, 60, 60, 60, 0, 0};
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        for (var i = 0; i < 7; i++) {
            ports.add(new PortDef(names[i], false, 1, xs[i], ys[i]));
            aliases.put("segment_" + names[i].toUpperCase(Locale.ROOT), names[i]);
            aliases.put("seg_" + names[i], names[i]);
            aliases.put("out" + i, names[i]);
        }
        ports.add(new PortDef("bcd", true, 4, 10, 80));
        aliases.put("in", "bcd");
        aliases.put("input", "bcd");
        aliases.put("value", "bcd");
        final var state = new BcdToSevenSegmentState();
        return makeDefinition(id, "BCD to seven segment", LIB_BFH, ports, aliases, attrs, state,
                inputs -> {
                    final var in = fitInput(inputs.get("bcd"), 4);
                    state.input = in;
                    final int value = in.isFullyDefined()
                            ? (int) valueToLongUnsigned(in) : -1;
                    final int mask;
                    if (value >= 0 && value <= 9) {
                        mask = BCD_SEGMENTS[value];
                        state.segments = mask;
                        state.defined = true;
                    } else {
                        mask = 0;
                        state.segments = 0;
                        state.defined = false;
                    }
                    final var out = new LinkedHashMap<String, Value>();
                    for (var i = 0; i < 7; i++) {
                        out.put(names[i], state.defined
                                ? (((mask >>> i) & 1) != 0 ? Value.TRUE : Value.FALSE)
                                : Value.UNKNOWN);
                    }
                    return out;
                });
    }

    // ---------------------------------------------------------------------------------------------
    // LED Matrix (DotMatrix)

    /** LED dot-matrix state compatible with the upstream column/row/select input modes. */
    public static final class LedMatrixState {
        private int rows;
        private int cols;
        private Value[] grid;
        private long[] persistTo;
        private long currentTick;
        private final String inputType;
        private final int height;
        private final boolean selectBottomLeft;

        LedMatrixState(int rows, int cols, String inputType, int height,
                boolean selectBottomLeft) {
            this.inputType = inputType;
            this.height = height;
            this.selectBottomLeft = selectBottomLeft;
            resize(rows, cols);
        }

        private void resize(int newRows, int newCols) {
            if (rows == newRows && cols == newCols) {
                return;
            }
            rows = newRows;
            cols = newCols;
            grid = new Value[rows * cols];
            persistTo = new long[rows * cols];
            for (var i = 0; i < grid.length; i++) {
                grid[i] = Value.UNKNOWN;
                persistTo[i] = currentTick - 1;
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

        public Value cell(int row, int col) {
            checkCell(row, col);
            final int index = row * cols + col;
            var ret = grid[index];
            if (ret.equals(Value.FALSE) && persistTo[index] - currentTick >= 0) {
                ret = Value.TRUE;
            }
            return ret;
        }

        public Value rawCell(int row, int col) {
            checkCell(row, col);
            return grid[row * cols + col];
        }

        public boolean lit(int row, int col) {
            return cell(row, col).equals(Value.TRUE);
        }

        private void checkCell(int row, int col) {
            if (row < 0 || row >= rows || col < 0 || col >= cols) {
                throw new IndexOutOfBoundsException(
                        "cell (" + row + "," + col + ") outside " + rows + "x" + cols);
            }
        }

        private void setCell(int index, Value val, long persist) {
            if (grid[index].equals(Value.TRUE)) {
                persistTo[index] = persist - 1;
            }
            grid[index] = val;
            if (val.equals(Value.TRUE)) {
                persistTo[index] = persist;
            }
        }

        private static Value signalValue(Value.Signal signal) {
            return switch (signal) {
                case FALSE -> Value.FALSE;
                case TRUE -> Value.TRUE;
                case UNKNOWN -> Value.UNKNOWN;
                case ERROR -> Value.ERROR;
            };
        }

        private Value bitOf(Value vector, int index) {
            if (vector == null || index >= vector.width()) {
                return Value.UNKNOWN;
            }
            return signalValue(vector.get(index));
        }

        void evaluate(Map<String, Value> inputs, int persistAttr) {
            currentTick++;
            final long persist = currentTick + persistAttr;
            if (inputType.equals("column")) {
                for (var i = 0; i < cols; i++) {
                    final var vector = inputs.get("col" + i);
                    for (var b = 0; b < rows; b++) {
                        final int row = rows - 1 - b;
                        setCell(row * cols + i, bitOf(vector, b), persist);
                    }
                }
            } else if (inputType.equals("row")) {
                for (var i = 0; i < rows; i++) {
                    final var vector = inputs.get("row" + i);
                    for (var b = 0; b < cols; b++) {
                        final int col = cols - 1 - b;
                        setCell(i * cols + col, bitOf(vector, b), persist);
                    }
                }
            } else {
                final var colVector = inputs.get("col");
                final var rowVector = inputs.get("row");
                var gridloc = 0;
                for (var i = rows - 1; i >= 0; i--) {
                    final var rowSignal = rowVector != null && i < rowVector.width()
                            ? rowVector.get(i) : Value.Signal.UNKNOWN;
                    if (rowSignal == Value.Signal.TRUE) {
                        for (var j = cols - 1; j >= 0; j--, gridloc++) {
                            final int colBit = cols - 1 - j;
                            final var val = bitOf(colVector, colBit);
                            setCell(gridloc, val, persist);
                        }
                    } else {
                        final var whole = rowSignal == Value.Signal.FALSE
                                ? Value.FALSE : Value.ERROR;
                        for (var j = cols - 1; j >= 0; j--, gridloc++) {
                            setCell(gridloc, whole, persist);
                        }
                    }
                }
            }
        }
    }

    private static Definition createLedMatrix(String id, Map<String, String> attrs) {
        final var rawInput = attr(attrs, "inputtype", "column").toLowerCase(Locale.ROOT);
        final String inputType;
        switch (rawInput) {
            case "column", "separated" -> inputType = "column";
            case "row", "onewire", "one_wire" -> inputType = "row";
            case "select" -> inputType = "select";
            default -> throw new IllegalArgumentException(
                    "Invalid LED Matrix inputtype: " + rawInput);
        }
        final int cols = parseIntAttr(attrs, "matrixcols", 5, 1, Value.MAX_WIDTH);
        final int rows = parseIntAttr(attrs, "matrixrows", 7, 1, Value.MAX_WIDTH);
        final int persist = parseNonNegativeInt(attrs, "persist", 0);
        final var sellocRaw = attr(attrs, "selectloc", "bl").toLowerCase(Locale.ROOT);
        final boolean selectBottomLeft;
        switch (sellocRaw) {
            case "bl", "bottomleft", "bottom-left" -> selectBottomLeft = true;
            case "tr", "topright", "top-right" -> selectBottomLeft = false;
            default -> throw new IllegalArgumentException(
                    "Invalid LED Matrix selectloc: " + sellocRaw);
        }
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        if (inputType.equals("column")) {
            final int y = selectBottomLeft ? 0 : rows * -10;
            for (var i = 0; i < cols; i++) {
                final var name = "col" + i;
                ports.add(new PortDef(name, true, rows, 10 * i, y));
                aliases.put("in" + i, name);
                aliases.put("seg" + i, name);
            }
        } else if (inputType.equals("row")) {
            final int x = selectBottomLeft ? 0 : cols * 10;
            for (var i = 0; i < rows; i++) {
                final var name = "row" + i;
                ports.add(new PortDef(name, true, cols, x, 10 * i));
                aliases.put("in" + i, name);
            }
        } else {
            final int x = selectBottomLeft ? 0 : cols * 10;
            if (rows <= 1) {
                ports.add(new PortDef("col", true, cols, 0, 0));
                ports.add(new PortDef("row", true, rows, 10 * cols, 0));
            } else {
                ports.add(new PortDef("col", true, cols, x, 0));
                ports.add(new PortDef("row", true, rows, x, 10));
            }
            aliases.put("in0", "col");
            aliases.put("in1", "row");
        }
        final var state = new LedMatrixState(rows, cols, inputType, 1, selectBottomLeft);
        return makeDefinition(id, "LED Matrix", LIB_IO, ports, aliases, attrs, state, inputs -> {
            state.evaluate(inputs, persist);
            return Map.of();
        });
    }

    // ---------------------------------------------------------------------------------------------
    // TTY

    /** TTY character grid and cursor state. */
    public static final class TtyState {
        private final int rows;
        private final int cols;
        private String[] rowData;
        private final StringBuilder lastRow = new StringBuilder();
        private int row;
        private Value lastClock = Value.UNKNOWN;
        private boolean sendStdout;
        private final StringBuilder history = new StringBuilder();
        private java.util.function.Consumer<Character> characterSink;

        TtyState(int rows, int cols) {
            this.rows = rows;
            this.cols = cols;
            this.rowData = new String[rows - 1];
            clear();
        }

        public int rows() {
            return rows;
        }

        public int cols() {
            return cols;
        }

        public int cursorRow() {
            return row;
        }

        public int cursorColumn() {
            return lastRow.length();
        }

        public String rowString(int index) {
            if (index < 0 || index >= rows) {
                return "";
            }
            if (index < row) {
                return rowData[index];
            }
            if (index == row) {
                return lastRow.toString();
            }
            return "";
        }

        public String screen() {
            final var b = new StringBuilder();
            for (var i = 0; i < rows; i++) {
                if (i > 0) {
                    b.append('\n');
                }
                b.append(rowString(i));
            }
            return b.toString();
        }

        public List<String> lines() {
            final var list = new ArrayList<String>(rows);
            for (var i = 0; i < rows; i++) {
                list.add(rowString(i));
            }
            return List.copyOf(list);
        }

        /** All characters accepted since construction / last clear, including controls. */
        public String history() {
            return history.toString();
        }

        public boolean sendToStdout() {
            return sendStdout;
        }

        public void setSendStdout(boolean sendStdout) {
            this.sendStdout = sendStdout;
        }

        public void setCharacterSink(java.util.function.Consumer<Character> sink) {
            this.characterSink = sink;
        }

        public void add(char c) {
            history.append(c);
            if (characterSink != null) {
                characterSink.accept(c);
            }
            final int lastLength = lastRow.length();
            switch (c) {
                case 12 -> {
                    row = 0;
                    lastRow.setLength(0);
                    Arrays.fill(rowData, "");
                }
                case '\b' -> {
                    if (lastLength > 0) {
                        lastRow.delete(lastLength - 1, lastLength);
                    }
                }
                case '\n', '\r' -> commit();
                default -> {
                    if (!Character.isISOControl(c)) {
                        if (lastLength == cols) {
                            commit();
                        }
                        lastRow.append(c);
                    }
                }
            }
        }

        public void clear() {
            Arrays.fill(rowData, "");
            lastRow.setLength(0);
            row = 0;
        }

        private void commit() {
            if (row >= rowData.length) {
                if (rowData.length > 1) {
                    System.arraycopy(rowData, 1, rowData, 0, rowData.length - 1);
                }
                if (rowData.length > 0) {
                    rowData[row - 1] = lastRow.toString();
                }
            } else {
                rowData[row] = lastRow.toString();
                row++;
            }
            lastRow.setLength(0);
        }

        Value lastClock() {
            return lastClock;
        }

        void setLastClock(Value clock) {
            lastClock = clock;
        }
    }

    private static Definition createTty(String id, Map<String, String> attrs) {
        final int rows = parseIntAttr(attrs, "rows", 8, 1, 48);
        final int cols = parseIntAttr(attrs, "cols", 32, 1, 120);
        final boolean falling = parseEdgeTrigger(attrs, false);
        final var ports = List.of(
                new PortDef("ck", true, 1, 0, 0),
                new PortDef("in", true, 7, 0, -10),
                new PortDef("clr", true, 1, 20, 10),
                new PortDef("we", true, 1, 10, 10));
        final var aliases = Map.of(
                "clock", "ck", "clk", "ck",
                "clear", "clr",
                "write", "we", "enable", "we",
                "input", "in", "data", "in");
        final var state = new TtyState(rows, cols);
        return makeDefinition(id, "TTY", LIB_IO, ports, aliases, attrs, state, inputs -> {
            final var clear = inputs.get("clr");
            final var clock = inputs.get("ck");
            final var enable = inputs.get("we");
            final var in = inputs.get("in");
            final var lastClock = state.lastClock();
            state.setLastClock(clock == null ? Value.UNKNOWN : fitInput(clock, 1));
            if (Value.TRUE.equals(clear)) {
                state.clear();
            } else if (!Value.FALSE.equals(enable)) {
                final boolean go = falling
                        ? Value.TRUE.equals(lastClock) && Value.FALSE.equals(clock)
                        : Value.FALSE.equals(lastClock) && Value.TRUE.equals(clock);
                if (go) {
                    final var fitted = fitInput(in, 7);
                    final char ch = fitted.isFullyDefined()
                            ? (char) valueToLongUnsigned(fitted) : '?';
                    state.add(ch);
                }
            }
            return Map.of();
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Port I/O

    /** Port I/O pin state, including poked input values and per-pin output enables. */
    public static final class PortIoState {
        private final int size;
        private final String direction;
        private final Value[] inputState;
        private final Value[] pokeState;
        private final Value[] enableState;

        PortIoState(int size, String direction) {
            this.size = size;
            this.direction = direction;
            inputState = new Value[size];
            pokeState = new Value[size];
            enableState = new Value[size];
            for (var i = 0; i < size; i++) {
                inputState[i] = Value.UNKNOWN;
                pokeState[i] = Value.UNKNOWN;
                enableState[i] = Value.FALSE;
            }
        }

        public int size() {
            return size;
        }

        public String direction() {
            return direction;
        }

        public void togglePoke(int pin) {
            if (pin < 0 || pin >= size) {
                return;
            }
            final var v = pokeState[pin];
            if (v.equals(Value.UNKNOWN)) {
                pokeState[pin] = Value.FALSE;
            } else if (v.equals(Value.FALSE)) {
                pokeState[pin] = Value.TRUE;
            } else {
                pokeState[pin] = Value.UNKNOWN;
            }
        }

        public void setPoke(int pin, Value value) {
            if (pin >= 0 && pin < size) {
                pokeState[pin] = fitInput(value, 1);
            }
        }

        public Value pokeValue(int pin) {
            return pin >= 0 && pin < size ? pokeState[pin] : Value.ERROR;
        }

        public Value inputValue(int pin) {
            return pin >= 0 && pin < size ? inputState[pin] : Value.ERROR;
        }

        public Value enableValue(int pin) {
            return pin >= 0 && pin < size ? enableState[pin] : Value.ERROR;
        }

        public Value pinValue(int pin) {
            if (pin < 0 || pin >= size) {
                return Value.ERROR;
            }
            if (direction.equals("onlyOutput")) {
                return inputState[pin];
            }
            if (direction.equals("onlyInput")) {
                return pokeState[pin];
            }
            final var inputValue = inputState[pin];
            final var pokeValue = pokeState[pin];
            final var enableValue = enableState[pin];
            final var resultValue =
                    (pokeValue.equals(Value.UNKNOWN) || pokeValue.equals(inputValue))
                            ? inputValue : Value.ERROR;
            if (enableValue.equals(Value.UNKNOWN)) {
                return Value.ERROR;
            }
            return enableValue.equals(Value.TRUE) ? resultValue : pokeValue;
        }

        void setInput(int pin, Value value) {
            if (pin >= 0 && pin < size) {
                inputState[pin] = fitInput(value, 1);
            }
        }

        void setEnable(int pin, Value value) {
            if (pin >= 0 && pin < size) {
                enableState[pin] = fitInput(value, 1);
            }
        }
    }

    private static Definition createPortIo(String id, Map<String, String> attrs) {
        final int size = parseIntAttr(attrs, "number", 8, 1, Value.MAX_WIDTH);
        final var dirRaw = attr(attrs, "direction", "IOSingleEnable").toLowerCase(Locale.ROOT);
        final String direction;
        switch (dirRaw) {
            case "onlyinput", "input", "in" -> direction = "onlyInput";
            case "onlyoutput", "output", "out" -> direction = "onlyOutput";
            case "iosingleenable", "inoutse", "single", "inout" -> direction = "IOSingleEnable";
            case "iomultienable", "inoutme", "multi", "multiple" -> direction = "IOMultiEnable";
            default -> throw new IllegalArgumentException("Invalid Port I/O direction: " + dirRaw);
        }
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        int dx = 0;
        int dy = 0;
        switch (facing) {
            case NORTH -> dy = -10;
            case SOUTH -> dy = 10;
            case WEST -> dx = -10;
            default -> dx = 10;
        }
        int x = 0;
        int y = 0;
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        if (direction.equals("onlyInput") || direction.equals("onlyOutput")) {
            x += dx;
            y += dy;
        }
        final boolean chunks = size > Value.MAX_WIDTH;
        if (direction.equals("IOSingleEnable")) {
            ports.add(new PortDef(chunks ? "en0" : "enable", true, 1, x - dy, y + dx));
            if (!chunks) {
                aliases.put("oe", "enable");
                aliases.put("outEnable", "enable");
                aliases.put("inOutEnable", "enable");
            }
            x += dx;
            y += dy;
        }
        var remaining = size;
        var index = 0;
        var chunk = 0;
        while (remaining > 0) {
            final int width = Math.min(remaining, Value.MAX_WIDTH);
            if (direction.equals("IOMultiEnable")) {
                final var name = "en" + chunk;
                ports.add(new PortDef(name, true, width, x - dy, y + dx));
                aliases.put("enable" + chunk, name);
                aliases.put("oe" + chunk, name);
                x += dx;
                y += dy;
            }
            if (direction.equals("onlyOutput") || direction.equals("IOSingleEnable")
                    || direction.equals("IOMultiEnable")) {
                final var name = chunk == 0 && !chunks && direction.equals("onlyOutput")
                        ? "out" : "out" + chunk;
                ports.add(new PortDef(name, true, width, x, y));
                aliases.put("output" + chunk, name);
                aliases.put("drive" + chunk, name);
                if (direction.equals("onlyOutput") && !chunks) {
                    aliases.put("out0", "out");
                }
                x += dx;
                y += dy;
            }
            index += Value.MAX_WIDTH;
            remaining -= width;
            chunk++;
        }
        remaining = size;
        chunk = 0;
        while (remaining > 0) {
            final int width = Math.min(remaining, Value.MAX_WIDTH);
            if (direction.equals("onlyInput") || direction.equals("IOSingleEnable")
                    || direction.equals("IOMultiEnable")) {
                final var name = chunk == 0 && !chunks ? "in" : "in" + chunk;
                ports.add(new PortDef(name, false, width, x, y));
                aliases.put("input" + chunk, name);
                if (chunk == 0 && !chunks) {
                    aliases.put("in0", "in");
                }
                x += dx;
                y += dy;
            }
            remaining -= width;
            chunk++;
        }
        final var state = new PortIoState(size, direction);
        return makeDefinition(id, "Port I/O", LIB_IO, ports, aliases, attrs, state, inputs -> {
            final var out = new LinkedHashMap<String, Value>();
            var remainingPins = size;
            var pinBase = 0;
            var chunkIndex = 0;
            final boolean multi = direction.equals("IOMultiEnable");
            final boolean single = direction.equals("IOSingleEnable");
            final boolean outputOnly = direction.equals("onlyOutput");
            final boolean inputOnly = direction.equals("onlyInput");
            if (!inputOnly) {
                Value singleEnable = Value.FALSE;
                if (single) {
                    final var en = inputs.get(chunks ? "en0" : "enable");
                    singleEnable = fitInput(en, 1);
                }
                Value multiEnable = null;
                while (remainingPins > 0) {
                    final int width = Math.min(remainingPins, Value.MAX_WIDTH);
                    if (multi) {
                        multiEnable = fitInput(inputs.get("en" + chunkIndex), width);
                    }
                    final var name = outputOnly && !chunks ? "out" : "out" + chunkIndex;
                    final var drive = fitInput(inputs.get(name), width);
                    for (var bit = 0; bit < width; bit++) {
                        final int pin = pinBase + bit;
                        if (!outputOnly) {
                            if (multi) {
                                state.setEnable(pin, singleValue(multiEnable, bit));
                            } else if (single) {
                                state.setEnable(pin, singleEnable);
                            } else {
                                state.setEnable(pin, Value.TRUE);
                            }
                        }
                        state.setInput(pin, singleValue(drive, bit));
                    }
                    pinBase += width;
                    remainingPins -= width;
                    chunkIndex++;
                }
            }
            if (!outputOnly) {
                remainingPins = size;
                pinBase = 0;
                chunkIndex = 0;
                while (remainingPins > 0) {
                    final int width = Math.min(remainingPins, Value.MAX_WIDTH);
                    var bus = Value.unknown(width);
                    for (var bit = 0; bit < width; bit++) {
                        bus = bus.set(bit, state.pinValue(pinBase + bit));
                    }
                    final var name = chunkIndex == 0 && !chunks ? "in" : "in" + chunkIndex;
                    out.put(name, bus);
                    pinBase += width;
                    remainingPins -= width;
                    chunkIndex++;
                }
            }
            return out;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Reptar Local Bus

    /** State and board adapter hook for Reptar Local Bus. */
    public static final class ReptarLocalBusState {
        private ReptarLocalBusAdapter adapter;
        private Map<String, Value> lastInputs = Map.of();
        private Map<String, Value> lastOutputs = Map.of();

        public ReptarLocalBusAdapter adapter() {
            return adapter;
        }

        public void setAdapter(ReptarLocalBusAdapter adapter) {
            this.adapter = adapter;
        }

        public Map<String, Value> lastInputs() {
            return lastInputs;
        }

        public Map<String, Value> lastOutputs() {
            return lastOutputs;
        }
    }

    private static Definition createReptarLocalBus(String id, Map<String, String> attrs) {
        final var ports = List.of(
                new PortDef("SP6_LB_nCS3_o", false, 1, 0, 0),
                new PortDef("SP6_LB_nADV_ALE_o", false, 1, 0, 10),
                new PortDef("SP6_LB_RE_nOE_o", false, 1, 0, 20),
                new PortDef("SP6_LB_nWE_o", false, 1, 0, 30),
                new PortDef("SP6_LB_WAIT3_i", true, 1, 0, 40),
                new PortDef("Addr_Data_LB_o", false, 16, 0, 50),
                new PortDef("Addr_Data_LB_i", true, 16, 0, 60),
                new PortDef("Addr_Data_LB_tris_i", true, 1, 0, 70),
                new PortDef("Addr_LB_o", false, 9, 0, 80),
                new PortDef("IRQ_i", true, 1, 0, 90));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("SP6_LB_nCS3_i", "SP6_LB_nCS3_o");
        aliases.put("SP6_LB_nADV_ALE_i", "SP6_LB_nADV_ALE_o");
        aliases.put("SP6_LB_RE_nOE_i", "SP6_LB_RE_nOE_o");
        aliases.put("SP6_LB_nWE_i", "SP6_LB_nWE_o");
        aliases.put("SP6_LB_WAIT_3_I", "SP6_LB_WAIT3_i");
        aliases.put("IRQ_o", "IRQ_i");
        final var state = new ReptarLocalBusState();
        return makeDefinition(id, "Reptar Local Bus", LIB_IO, ports, aliases, attrs, state,
                inputs -> {
                    state.lastInputs = Map.copyOf(inputs);
                    final var adapter = state.adapter;
                    if (adapter == null) {
                        throw new UnsupportedOperationException(
                                "Reptar Local Bus simulation requires a ReptarLocalBusAdapter");
                    }
                    final var result = adapter.evaluate(inputs);
                    state.lastOutputs = result == null ? Map.of() : Map.copyOf(result);
                    return state.lastOutputs;
                });
    }

    // ---------------------------------------------------------------------------------------------
    // Telnet

    /** Telnet byte buffer, clock edge state and transport endpoint isolation. */
    public static final class TelnetState {
        private int bufferSize;
        private byte[] data;
        private int inBuffer;
        private int newest;
        private int oldest;
        private Value lastClock = Value.UNKNOWN;
        private boolean telnetMode;
        private int port;
        private TelnetEndpoint endpoint;
        private final List<Integer> sent = new ArrayList<>();

        TelnetState(int bufferSize, int port, boolean telnetMode) {
            this.port = port;
            this.telnetMode = telnetMode;
            setBufferSize(bufferSize);
        }

        public int bufferSize() {
            return bufferSize;
        }

        public void setBufferSize(int size) {
            if (size < 1) {
                throw new IllegalArgumentException("buffer size must be positive: " + size);
            }
            if (data == null || size != bufferSize) {
                bufferSize = size;
                data = new byte[size];
                inBuffer = 0;
                newest = 0;
                oldest = 0;
            }
        }

        public synchronized void receive(int value) {
            final byte b = (byte) value;
            if (inBuffer < bufferSize) {
                data[newest] = b;
                newest = inc(newest);
                inBuffer++;
            }
        }

        public void feed(String text) {
            if (text == null) {
                return;
            }
            for (var i = 0; i < text.length(); i++) {
                receive(text.charAt(i) & 0xFF);
            }
        }

        public synchronized int peek() {
            return inBuffer > 0 ? data[oldest] & 0xFF : -1;
        }

        public synchronized void deleteOldest() {
            if (inBuffer > 0) {
                oldest = inc(oldest);
                inBuffer--;
            }
        }

        public synchronized void deleteAll() {
            oldest = 0;
            newest = 0;
            inBuffer = 0;
        }

        public synchronized boolean available() {
            return inBuffer > 0;
        }

        public int size() {
            return inBuffer;
        }

        public boolean telnetMode() {
            return telnetMode;
        }

        public int port() {
            return port;
        }

        public TelnetEndpoint endpoint() {
            return endpoint;
        }

        public void setEndpoint(TelnetEndpoint endpoint) {
            this.endpoint = endpoint;
        }

        public List<Integer> sentBytes() {
            return List.copyOf(sent);
        }

        public void send(int value) {
            final int b = value & 0xFF;
            sent.add(b);
            if (endpoint != null) {
                endpoint.send(b);
            }
        }

        private int inc(int n) {
            n++;
            if (n >= bufferSize) {
                n = 0;
            }
            return n;
        }

        Value lastClock() {
            return lastClock;
        }

        void setLastClock(Value clock) {
            lastClock = clock;
        }
    }

    private static Definition createTelnet(String id, Map<String, String> attrs) {
        final int port = parseIntAttr(attrs, "port", 8000, 1, 65535);
        final int buffer = parseIntAttr(attrs, "buflen", 1024, 1, 16 * 1024 * 1024);
        final boolean telnetMode = parseBoolAttr(attrs, "telnetmode", false);
        final boolean falling = parseEdgeTrigger(attrs, false);
        final var ports = List.of(
                new PortDef("in", true, 8, -30, 10),
                new PortDef("clk", true, 1, -30, 20),
                new PortDef("wr", true, 1, -30, 30),
                new PortDef("out", false, 8, 10, 10),
                new PortDef("av", false, 1, 10, 20),
                new PortDef("rd", true, 1, 10, 30));
        final var aliases = Map.of(
                "input", "in", "data", "in",
                "clock", "clk",
                "write", "wr", "read", "rd",
                "avail", "av", "available", "av");
        final var state = new TelnetState(buffer, port, telnetMode);
        return makeDefinition(id, "Telnet", LIB_IO, ports, aliases, attrs, state, inputs -> {
            state.telnetMode = telnetMode;
            final var clock = fitInput(inputs.get("clk"), 1);
            final var write = inputs.get("wr");
            final var read = inputs.get("rd");
            final var in = fitInput(inputs.get("in"), 8);
            final var lastClock = state.lastClock();
            state.setLastClock(clock);
            final boolean go = falling
                    ? Value.TRUE.equals(lastClock) && Value.FALSE.equals(clock)
                    : Value.FALSE.equals(lastClock) && Value.TRUE.equals(clock);
            final var out = new LinkedHashMap<String, Value>();
            out.put("av", state.available() ? Value.TRUE : Value.FALSE);
            if (Value.TRUE.equals(read)) {
                out.put("out", Value.known(8, state.peek() & 0xFF));
            } else {
                out.put("out", Value.unknown(8));
            }
            if (go) {
                if (Value.TRUE.equals(write)) {
                    state.send(in.isFullyDefined() ? (int) valueToLongUnsigned(in) : 0xFF);
                }
                if (Value.TRUE.equals(read)) {
                    state.deleteOldest();
                }
            }
            return out;
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Real-Time Clock

    /** Real-Time Clock 64-bit epoch output, with injectable wall-clock source. */
    public static final class RealTimeClockState {
        private final boolean epochSeconds;
        private final String size;
        private ClockSource clockSource = System::currentTimeMillis;
        private Value value = Value.known(64, 0L);
        private long lastEpochMillis;

        RealTimeClockState(boolean epochSeconds, String size) {
            this.epochSeconds = epochSeconds;
            this.size = size;
        }

        public boolean epochSeconds() {
            return epochSeconds;
        }

        public String timeType() {
            return epochSeconds ? "epochSeconds" : "epochMilliseconds";
        }

        public String size() {
            return size;
        }

        public ClockSource clockSource() {
            return clockSource;
        }

        public void setClockSource(ClockSource clockSource) {
            this.clockSource = Objects.requireNonNull(clockSource,
                    "clockSource must not be null");
        }

        public Value value() {
            return value;
        }

        public long epochMillis() {
            return lastEpochMillis;
        }

        long read() {
            final long millis = clockSource.currentTimeMillis();
            lastEpochMillis = millis;
            final long out = epochSeconds ? Math.floorDiv(millis, 1000L) : millis;
            value = Value.known(64, out);
            return out;
        }
    }

    private static Definition createRealTimeClock(String id, Map<String, String> attrs) {
        final var typeRaw = attr(attrs, "timetype", "epochMilliseconds")
                .toLowerCase(Locale.ROOT);
        final boolean epochSeconds;
        switch (typeRaw) {
            case "epochmilliseconds", "milliseconds", "millis", "ms", "1" ->
                    epochSeconds = false;
            case "epochseconds", "seconds", "second", "s", "2" -> epochSeconds = true;
            default -> throw new IllegalArgumentException(
                    "Invalid Real-Time Clock timeType: " + typeRaw);
        }
        final var sizeRaw = attr(attrs, "porsize", "medium").toLowerCase(Locale.ROOT);
        final String size;
        switch (sizeRaw) {
            case "medium", "1" -> size = "medium";
            case "narrow", "2" -> size = "narrow";
            default -> throw new IllegalArgumentException(
                    "Invalid Real-Time Clock porsize: " + sizeRaw);
        }
        final var facing = parseFacing(attrs, "facing", Facing.EAST);
        final var ports = List.of(new PortDef("time", false, 64, 0, 0));
        final var aliases = Map.of("out", "time", "output", "time");
        final var state = new RealTimeClockState(epochSeconds, size);
        return makeDefinition(id, "Real-Time Clock", LIB_IO, ports, aliases, attrs, state,
                inputs -> Map.of("time", Value.known(64, state.read())));
    }

    // ---------------------------------------------------------------------------------------------
    // Matrix Keypad

    /** Matrix Keypad 4x4 pressed-key state. */
    public static final class MatrixKeypadState {
        private final boolean[][] pressed = new boolean[4][4];
        private final boolean pmod;
        private final String size;

        MatrixKeypadState(boolean pmod, String size) {
            this.pmod = pmod;
            this.size = size;
        }

        public boolean isPmodMode() {
            return pmod;
        }

        public String size() {
            return size;
        }

        public void press(int row, int col) {
            checkKey(row, col);
            pressed[row][col] = true;
        }

        public void release(int row, int col) {
            checkKey(row, col);
            pressed[row][col] = false;
        }

        public void setPressed(int row, int col, boolean down) {
            if (down) {
                press(row, col);
            } else {
                release(row, col);
            }
        }

        public void releaseAll() {
            for (final var row : pressed) {
                Arrays.fill(row, false);
            }
        }

        public boolean isPressed(int row, int col) {
            return row >= 0 && row < 4 && col >= 0 && col < 4 && pressed[row][col];
        }

        public boolean anyPressed() {
            for (var r = 0; r < 4; r++) {
                for (var c = 0; c < 4; c++) {
                    if (pressed[r][c]) {
                        return true;
                    }
                }
            }
            return false;
        }

        public boolean[][] snapshot() {
            final var copy = new boolean[4][4];
            for (var r = 0; r < 4; r++) {
                copy[r] = pressed[r].clone();
            }
            return copy;
        }

        private static void checkKey(int row, int col) {
            if (row < 0 || row >= 4 || col < 0 || col >= 4) {
                throw new IllegalArgumentException("key out of range: " + row + "," + col);
            }
        }
    }

    private static final String[] KEYPAD_LABELS_RAW = {
        "1", "2", "3", "A", "4", "5", "6", "B",
        "7", "8", "9", "C", "*", "0", "#", "D"
    };
    private static final String[] KEYPAD_LABELS_PMOD = {
        "1", "2", "3", "A", "4", "5", "6", "B",
        "7", "8", "9", "C", "0", "F", "E", "D"
    };

    private static Definition createMatrixKeypad(String id, Map<String, String> attrs) {
        final var modeRaw = attr(attrs, "mode", "raw").toLowerCase(Locale.ROOT);
        final boolean pmod;
        switch (modeRaw) {
            case "raw" -> pmod = false;
            case "pmod_kypd", "pmodkypd", "pmod" -> pmod = true;
            default -> throw new IllegalArgumentException(
                    "Invalid Matrix Keypad mode: " + modeRaw);
        }
        final var sizeRaw = attr(attrs, "size", "normal").toLowerCase(Locale.ROOT);
        final String size;
        switch (sizeRaw) {
            case "normal" -> size = "normal";
            case "large" -> size = "large";
            default -> throw new IllegalArgumentException(
                    "Invalid Matrix Keypad size: " + sizeRaw);
        }
        final boolean large = size.equals("large");
        final int topLeft = large ? -60 : -30;
        final int edgePos = large ? 60 : 30;
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        for (var row = 0; row < 4; row++) {
            final var name = "row" + (row + 1);
            ports.add(new PortDef(name, true, 1, topLeft + (row + 1) * 10, edgePos));
            aliases.put("row" + row, name);
            aliases.put("r" + (row + 1), name);
        }
        for (var col = 0; col < 4; col++) {
            final var name = "col" + (col + 1);
            ports.add(new PortDef(name, false, 1, edgePos, topLeft + (col + 1) * 10));
            aliases.put("col" + col, name);
            aliases.put("c" + (col + 1), name);
        }
        final var state = new MatrixKeypadState(pmod, size);
        return makeDefinition(id, "Matrix Keypad", LIB_IO, ports, aliases, attrs, state,
                inputs -> {
                    final var out = new LinkedHashMap<String, Value>();
                    final var rows = new Value[4];
                    for (var r = 0; r < 4; r++) {
                        rows[r] = fitInput(inputs.get("row" + (r + 1)), 1);
                    }
                    for (var col = 0; col < 4; col++) {
                        var columnValue = pmod ? Value.TRUE : Value.UNKNOWN;
                        for (var row = 0; row < 4; row++) {
                            if (!state.pressed[row][col]) {
                                continue;
                            }
                            final var rowValue = rows[row];
                            if (!pmod) {
                                if (columnValue.equals(Value.UNKNOWN)) {
                                    columnValue = rowValue;
                                } else if (!rowValue.equals(Value.UNKNOWN)
                                        && !columnValue.equals(rowValue)) {
                                    columnValue = Value.ERROR;
                                }
                            } else {
                                if (rowValue.equals(Value.FALSE)) {
                                    if (columnValue.equals(Value.TRUE)) {
                                        columnValue = Value.FALSE;
                                    } else if (!columnValue.equals(Value.FALSE)) {
                                        columnValue = Value.ERROR;
                                    }
                                } else if (rowValue.equals(Value.ERROR)) {
                                    columnValue = Value.ERROR;
                                } else if (rowValue.equals(Value.TRUE)
                                        && columnValue.equals(Value.FALSE)) {
                                    columnValue = Value.ERROR;
                                }
                            }
                        }
                        out.put("col" + (col + 1), columnValue);
                    }
                    return out;
                });
    }

    // ---------------------------------------------------------------------------------------------
    // RGB Video

    /** RGB Video frame buffer, color model and optional frame sink. */
    public static final class RgbVideoState {
        private final int width;
        private final int height;
        private final String colorModel;
        private final int bitsPerPixel;
        private final int[] pixels;
        private final boolean blinkCursor;
        private final boolean syncReset;
        private Value lastClock;
        private int lastX;
        private int lastY;
        private int color;
        private VideoSink sink;

        RgbVideoState(int width, int height, String colorModel, int bitsPerPixel,
                boolean blinkCursor, boolean syncReset) {
            this.width = width;
            this.height = height;
            this.colorModel = colorModel;
            this.bitsPerPixel = bitsPerPixel;
            this.blinkCursor = blinkCursor;
            this.syncReset = syncReset;
            this.pixels = new int[width * height];
            Arrays.fill(pixels, 0);
        }

        public int width() {
            return width;
        }

        public int height() {
            return height;
        }

        public String colorModel() {
            return colorModel;
        }

        public int bitsPerPixel() {
            return bitsPerPixel;
        }

        public boolean blinkCursor() {
            return blinkCursor;
        }

        public boolean syncReset() {
            return syncReset;
        }

        public int lastX() {
            return lastX;
        }

        public int lastY() {
            return lastY;
        }

        public int lastColor() {
            return color;
        }

        public int rgb(int x, int y) {
            if (x < 0 || x >= width || y < 0 || y >= height) {
                return 0;
            }
            return pixels[y * width + x];
        }

        public int[] frame() {
            return pixels.clone();
        }

        public void setSink(VideoSink sink) {
            this.sink = sink;
        }

        public VideoSink sink() {
            return sink;
        }

        public void clear() {
            Arrays.fill(pixels, 0);
            if (sink != null) {
                sink.cleared();
            }
        }

        public int convertColor(int raw) {
            return colorToRgb(colorModel, raw);
        }

        boolean tick(Value clk) {
            final boolean rising = lastClock == null
                    || (Value.FALSE.equals(lastClock) && Value.TRUE.equals(clk));
            lastClock = clk;
            return rising;
        }

        void writePixel(int x, int y, int rawColor) {
            if (x < 0 || x >= width || y < 0 || y >= height) {
                return;
            }
            final int rgb = colorToRgb(colorModel, rawColor);
            pixels[y * width + x] = rgb;
            if (sink != null) {
                sink.pixelChanged(x, y, rgb);
            }
        }
    }

    private static final int[][] XTERM16 = {
        {0x000000, 0x800000, 0x008000, 0x808000, 0x000080, 0x800080, 0x008080, 0xc0c0c0,
            0x808080, 0xff0000, 0x00ff00, 0xffff00, 0x0000ff, 0xff00ff, 0x00ffff, 0xffffff}
    };

    /** Converts an upstream RGB Video pixel code to 24-bit RGB. */
    public static int colorToRgb(String model, int raw) {
        final var m = model == null ? "rgb" : model;
        switch (m) {
            case "rgb111":
                return ((raw & 4) != 0 ? 0xFF0000 : 0)
                        | ((raw & 2) != 0 ? 0x00FF00 : 0)
                        | ((raw & 1) != 0 ? 0x0000FF : 0);
            case "rgb444": {
                final int v = raw & 0xFFF;
                return (((v >> 8) & 0xF) * 17 << 16)
                        | (((v >> 4) & 0xF) * 17 << 8)
                        | ((v & 0xF) * 17);
            }
            case "rgb555": {
                final int v = raw & 0x7FFF;
                return ((((v >> 10) & 31) * 255 / 31) << 16)
                        | ((((v >> 5) & 31) * 255 / 31) << 8)
                        | ((v & 31) * 255 / 31);
            }
            case "rgb565": {
                final int v = raw & 0xFFFF;
                return ((((v >> 11) & 31) * 255 / 31) << 16)
                        | ((((v >> 5) & 63) * 255 / 63) << 8)
                        | ((v & 31) * 255 / 31);
            }
            case "gray4": {
                final int g = (raw & 0xF) * 0x11;
                return (g << 16) | (g << 8) | g;
            }
            case "xterm16":
                return XTERM16[0][raw & 0xF];
            case "xterm256":
                return xterm256Color(raw & 0xFF);
            case "atari":
                return atariColor(raw & 0x7F);
            case "vga256":
                return vga256Color(raw & 0xFF);
            case "rgb":
            default:
                return raw & 0xFFFFFF;
        }
    }

    private static int xterm256Color(int index) {
        if (index < 16) {
            return XTERM16[0][index];
        }
        if (index < 232) {
            final int i = index - 16;
            final int r = i / 36;
            final int g = (i / 6) % 6;
            final int b = i % 6;
            final int[] levels = {0, 95, 135, 175, 215, 255};
            return (levels[r] << 16) | (levels[g] << 8) | levels[b];
        }
        final int gray = 8 + (index - 232) * 10;
        return (gray << 16) | (gray << 8) | gray;
    }

    private static int atariColor(int index) {
        final int hue = index / 8;
        final int lum = index % 8;
        final int[] levels = {0x00, 0x35, 0x5a, 0x81, 0x9c, 0xc3, 0xe8, 0xff};
        final int[] baseR = {0x00, 0x0a, 0x37, 0x5f, 0x7a, 0xa1, 0xc5, 0xed};
        if (hue == 0) {
            final int v = baseR[lum];
            return (v << 16) | (v << 8) | v;
        }
        final int[][] hueBase = {
            {0x00, 0x00, 0x00}, {0x35, 0x21, 0x00}, {0x5a, 0x45, 0x00},
            {0x81, 0x6c, 0x00}, {0x9c, 0x87, 0x00}, {0xc3, 0xaf, 0x01},
            {0xe8, 0xd3, 0x26}, {0xff, 0xfa, 0x4d}
        };
        final var h = hue % 16;
        final int r = (hueBase[h % 8][0] + h * 17) & 0xFF;
        final int g = (hueBase[h % 8][1] + h * 9) & 0xFF;
        final int b = (hueBase[h % 8][2] + h * 11) & 0xFF;
        final int factor = levels[lum];
        return ((r * factor / 255) << 16) | ((g * factor / 255) << 8) | (b * factor / 255);
    }

    private static int vga256Color(int index) {
        if (index < 16) {
            final int[] cga = {0x000000, 0x0000aa, 0x00aa00, 0x00aaaa, 0xaa0000, 0xaa00aa,
                0xaa5500, 0xaaaaaa, 0x555555, 0x5555ff, 0x55ff55, 0x55ffff, 0xff5555,
                0xff55ff, 0xffff55, 0xffffff};
            return cga[index];
        }
        if (index < 32) {
            final int i = index - 16;
            final int[] levels = {0x00, 0x14, 0x20, 0x2c, 0x38, 0x45, 0x51, 0x61, 0x71,
                0x82, 0x92, 0xa2, 0xb6, 0xcb, 0xe3, 0xff};
            final int v = levels[i];
            return (v << 16) | (v << 8) | v;
        }
        final int i = index - 32;
        final int sector = i / 24;
        final int shade = i % 24;
        final double angle = shade / 24.0;
        final double[] centers = {240.0 / 360.0, 180.0 / 360.0, 120.0 / 360.0,
            60.0 / 360.0, 0.0, 300.0 / 360.0};
        final double hue = centers[sector % 6];
        final int intensity = shade >= 16 ? 0x40 + (shade - 16) * 16 : 0x40 + shade * 16;
        final double c = Math.min(1.0, intensity / 255.0);
        final double x = c * (1 - Math.abs((hue * 6) % 2 - 1));
        double r = 0;
        double g = 0;
        double b = 0;
        final int h6 = (int) (hue * 6);
        switch (h6 % 6) {
            case 0 -> {
                r = c;
                g = x;
            }
            case 1 -> {
                r = x;
                g = c;
            }
            case 2 -> {
                g = c;
                b = x;
            }
            case 3 -> {
                g = x;
                b = c;
            }
            case 4 -> {
                r = x;
                b = c;
            }
            default -> {
                r = c;
                b = x;
            }
        }
        final double m = c - c;
        return (clampByte((int) ((r + m) * 255)) << 16)
                | (clampByte((int) ((g + m) * 255)) << 8)
                | clampByte((int) ((b + m) * 255));
    }

    private static int clampByte(int v) {
        return Math.max(0, Math.min(255, v));
    }

    private static Definition createRgbVideo(String id, Map<String, String> attrs) {
        int width = parseIntAttr(attrs, "width", 128, 2, 4096);
        int height = parseIntAttr(attrs, "height", 128, 2, 4096);
        final var res = attr(attrs, "resolution", "");
        if (!res.isEmpty() && !res.equalsIgnoreCase("custom")) {
            final var parts = res.toLowerCase(Locale.ROOT).split("x");
            if (parts.length == 2) {
                width = parseRange(parts[0].trim(), "resolution width", 2, 4096);
                height = parseRange(parts[1].trim(), "resolution height", 2, 4096);
            }
        }
        width = parseIntAttr(attrs, "width", width, 2, 4096);
        height = parseIntAttr(attrs, "height", height, 2, 4096);
        final int scale = parseIntAttr(attrs, "scale", 2, 1, 8);
        final var cursorRaw = attr(attrs, "cursor", "Blinking Dot");
        final boolean blink = !cursorRaw.equalsIgnoreCase("No Cursor")
                && !cursorRaw.equalsIgnoreCase("no") && !cursorRaw.equalsIgnoreCase("false");
        final var resetRaw = attr(attrs, "reset", "Asynchronous");
        final var resetNorm = resetRaw.trim().toLowerCase(Locale.ROOT);
        final boolean syncReset = resetNorm.equals("sync") || resetNorm.equals("synchronous")
                || resetNorm.equals("2");
        final var colorRaw = attr(attrs, "color", "888 RGB (24 bit)");
        final String model = parseColorModel(colorRaw);
        final int bpp = switch (model) {
            case "rgb" -> 24;
            case "rgb555" -> 15;
            case "rgb565" -> 16;
            case "rgb444" -> 12;
            case "rgb111" -> 3;
            case "atari" -> 7;
            case "xterm16", "gray4" -> 4;
            case "xterm256", "vga256" -> 8;
            default -> 24;
        };
        final int xs = 32 - Integer.numberOfLeadingZeros(width - 1);
        final int ys = 32 - Integer.numberOfLeadingZeros(height - 1);
        final var ports = List.of(
                new PortDef("rst", true, 1, 0, 0),
                new PortDef("clk", true, 1, 10, 0),
                new PortDef("we", true, 1, 20, 0),
                new PortDef("x", true, xs, 40, 0),
                new PortDef("y", true, ys, 50, 0),
                new PortDef("data", true, bpp, 60, 0));
        final var aliases = Map.of(
                "reset", "rst", "clock", "clk", "write", "we", "enable", "we",
                "color", "data", "pixel", "data", "addr_x", "x", "addr_y", "y");
        final var state = new RgbVideoState(width, height, model, bpp, blink, syncReset);
        return makeDefinition(id, "RGB Video", LIB_IO, ports, aliases, attrs, state, inputs -> {
            final var xVal = inputs.get("x");
            final var yVal = inputs.get("y");
            final var colorVal = inputs.get("data");
            final int x = (int) valueToLongSigned(xVal);
            final int y = (int) valueToLongSigned(yVal);
            final int color = (int) valueToLongSigned(colorVal);
            state.lastX = x;
            state.lastY = y;
            state.color = color;
            final var clk = fitInput(inputs.get("clk"), 1);
            final var we = inputs.get("we");
            final var rst = inputs.get("rst");
            if (state.tick(clk) && Value.TRUE.equals(we)) {
                state.writePixel(x, y, color);
                if (syncReset && Value.TRUE.equals(rst)) {
                    state.clear();
                }
            }
            if (!syncReset && Value.TRUE.equals(rst)) {
                state.clear();
            }
            return Map.of();
        });
    }

    private static String parseColorModel(String raw) {
        final var s = raw.toLowerCase(Locale.ROOT);
        if (s.contains("555")) {
            return "rgb555";
        }
        if (s.contains("565")) {
            return "rgb565";
        }
        if (s.contains("444")) {
            return "rgb444";
        }
        if (s.contains("111") || s.contains("8-color") || s.contains("3 bit")
                || s.contains("3bit")) {
            return "rgb111";
        }
        if (s.contains("atari")) {
            return "atari";
        }
        if (s.contains("xterm16") || s.contains("xterm 16")) {
            return "xterm16";
        }
        if (s.contains("xterm256") || s.contains("xterm 256")) {
            return "xterm256";
        }
        if (s.contains("gray") || s.contains("grey")) {
            return "gray4";
        }
        if (s.contains("vga")) {
            return "vga256";
        }
        return "rgb";
    }

    // ---------------------------------------------------------------------------------------------
    // Extra PLA (PlaRom)

    /** PLA/PLA-ROM matrix and propagation state. */
    public static final class PlaState {
        private final int inputs;
        private final int outputs;
        private final int andTerms;
        private final boolean selectHigh;
        private final boolean[][] inputAnd;
        private final boolean[][] andOutput;
        private final Value[] inputValue;
        private final Value[] andValue;
        private final Value[] outputValue;
        private String savedData;
        private Value[] lastOutputBits = new Value[0];

        PlaState(int inputs, int outputs, int andTerms, boolean selectHigh, String contents) {
            this.inputs = inputs;
            this.outputs = outputs;
            this.andTerms = andTerms;
            this.selectHigh = selectHigh;
            inputAnd = new boolean[andTerms][inputs * 2];
            andOutput = new boolean[andTerms][outputs];
            inputValue = new Value[inputs];
            andValue = new Value[andTerms];
            outputValue = new Value[outputs];
            Arrays.fill(inputValue, Value.UNKNOWN);
            decode(contents);
        }

        public int inputs() {
            return inputs;
        }

        public int outputs() {
            return outputs;
        }

        public int andTerms() {
            return andTerms;
        }

        public boolean selectHigh() {
            return selectHigh;
        }

        public String savedData() {
            return savedData;
        }

        public boolean inputAnd(int row, int column) {
            return inputAnd[row][column];
        }

        public boolean andOutput(int row, int column) {
            return andOutput[row][column];
        }

        public void setInputAnd(int row, int column, boolean value) {
            inputAnd[row][column] = value;
            recompute();
        }

        public void setAndOutput(int row, int column, boolean value) {
            andOutput[row][column] = value;
            recompute();
        }

        public void clearMatrix() {
            for (final var row : inputAnd) {
                Arrays.fill(row, false);
            }
            for (final var row : andOutput) {
                Arrays.fill(row, false);
            }
            savedData = "";
            recompute();
        }

        public void decode(String contents) {
            for (final var row : inputAnd) {
                Arrays.fill(row, false);
            }
            for (final var row : andOutput) {
                Arrays.fill(row, false);
            }
            savedData = contents == null ? "" : contents;
            if (savedData.isEmpty()) {
                recompute();
                return;
            }
            final var tokens = savedData.trim().split("\\s+");
            var node = 0;
            for (final var token : tokens) {
                if (token.isEmpty()) {
                    continue;
                }
                final var star = token.indexOf('*');
                if (star >= 0) {
                    final int value = Integer.parseInt(token.substring(0, star).trim());
                    final int count = Integer.parseInt(token.substring(star + 1).trim());
                    for (var j = 0; j < count; j++) {
                        writeData(value, node++);
                    }
                } else {
                    writeData(Integer.parseInt(token), node++);
                }
            }
            recompute();
        }

        private void writeData(int value, int node) {
            final int inputCells = inputs * andTerms;
            if (node < inputCells) {
                final int row = node / inputs;
                final int column = node - row * inputs;
                if (row >= andTerms || column >= inputs) {
                    return;
                }
                if (value == 1) {
                    inputAnd[row][column * 2] = true;
                    inputAnd[row][column * 2 + 1] = false;
                } else if (value == 2) {
                    inputAnd[row][column * 2] = false;
                    inputAnd[row][column * 2 + 1] = true;
                } else if (value == 0) {
                    inputAnd[row][column * 2] = false;
                    inputAnd[row][column * 2 + 1] = false;
                }
            } else if (node < inputCells + outputs * andTerms) {
                final int local = node - inputCells;
                final int row = local / outputs;
                final int column = local - row * outputs;
                if (row < andTerms && column < outputs && value == 1) {
                    andOutput[row][column] = true;
                }
            }
        }

        private void recompute() {
            for (var i = 0; i < andTerms; i++) {
                andValue[i] = Value.TRUE;
                boolean hasDot = false;
                for (var j = 0; j < inputs * 2; j++) {
                    if (!inputAnd[i][j]) {
                        continue;
                    }
                    hasDot = true;
                    final var in = inputValue[j / 2];
                    if (j % 2 == 0) {
                        if (!in.isFullyDefined()) {
                            andValue[i] = Value.ERROR;
                        } else if (in.equals(Value.TRUE)) {
                            andValue[i] = Value.FALSE;
                            break;
                        }
                    } else {
                        if (!in.isFullyDefined()) {
                            andValue[i] = Value.ERROR;
                        } else if (in.equals(Value.FALSE)) {
                            andValue[i] = Value.FALSE;
                            break;
                        }
                    }
                }
                if (!hasDot) {
                    andValue[i] = Value.ERROR;
                }
            }
            for (var i = 0; i < outputs; i++) {
                outputValue[i] = Value.FALSE;
                boolean hasDot = false;
                for (var j = 0; j < andTerms; j++) {
                    if (andOutput[j][i]) {
                        outputValue[i] = outputValue[i].or(andValue[j]);
                        hasDot = true;
                    }
                }
                if (!hasDot) {
                    outputValue[i] = Value.ERROR;
                }
            }
        }

        void propagate(Value inputBus, Value cs) {
            final var fittedIn = fitInput(inputBus, inputs);
            for (var i = 0; i < inputs; i++) {
                inputValue[i] = singleValue(fittedIn, inputs - 1 - i);
            }
            recompute();
            final boolean inactive = (Value.FALSE.equals(cs) && selectHigh)
                    || (Value.TRUE.equals(cs) && !selectHigh);
            if (inactive) {
                lastOutputBits = new Value[outputs];
                Arrays.fill(lastOutputBits, Value.UNKNOWN);
            } else {
                lastOutputBits = new Value[outputs];
                for (var i = 0; i < outputs; i++) {
                    lastOutputBits[i] = singleValue(outputValue[outputs - 1 - i], 0);
                }
            }
        }

        Value outputValue(int index) {
            return index >= 0 && index < lastOutputBits.length
                    ? lastOutputBits[index] : Value.UNKNOWN;
        }
    }

    private static Definition createPla(String id, Map<String, String> attrs) {
        final int inputs = parseIntAttr(attrs, "inputs", 4, 1, 32);
        final int outputs = parseIntAttr(attrs, "outputs", 4, 1, 32);
        final int andTerms = parseIntAttr(attrs, "and", 4, 1, 32);
        final var selection = attr(attrs, "select",
                attr(attrs, "selection", "low")).toLowerCase(Locale.ROOT);
        final boolean selectHigh;
        switch (selection) {
            case "high", "1" -> selectHigh = true;
            case "low", "0" -> selectHigh = false;
            default -> throw new IllegalArgumentException("Invalid PLA Select: " + selection);
        }
        final var contents = attrs.getOrDefault("contents", "");
        final var state = new PlaState(inputs, outputs, andTerms, selectHigh, contents);
        final var ports = List.of(
                new PortDef("in", true, inputs, 0, 0),
                new PortDef("cs", true, 1, 30, 30),
                new PortDef("out", false, outputs, 60, 0));
        final var aliases = Map.of(
                "input", "in", "data", "in",
                "select", "cs", "chipSelect", "cs",
                "output", "out");
        return makeDefinition(id, "PLA", LIB_IO_EXTRA, ports, aliases, attrs, state, inputsMap -> {
            state.propagate(inputsMap.get("in"), fitInput(inputsMap.get("cs"), 1));
            var bus = Value.unknown(outputs);
            for (var i = 0; i < outputs; i++) {
                bus = bus.set(i, state.outputValue(i));
            }
            return Map.of("out", bus);
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Digital oscilloscope

    /** Digital oscilloscope waveform state (channels x samples). */
    public static final class DigitalOscilloscopeState {
        private final int dataInputs;
        private final int channels;
        private final int length;
        private Boolean[][] diagram;
        private long usedCell = -1;
        private Value lastClock = Value.UNKNOWN;
        private boolean moveBack;
        private int clockNumber;

        DigitalOscilloscopeState(int dataInputs, int nState) {
            this.dataInputs = dataInputs;
            this.channels = dataInputs + 1;
            this.length = nState * 2;
            diagram = new Boolean[channels][length];
            clockNumber = length / 2;
            clear();
        }

        public int dataInputs() {
            return dataInputs;
        }

        public int channels() {
            return channels;
        }

        public int length() {
            return length;
        }

        public Boolean state(int channel, int sample) {
            if (channel < 0 || channel >= channels || sample < 0 || sample >= length) {
                return null;
            }
            return diagram[channel][sample];
        }

        public int usedCell() {
            return (int) usedCell;
        }

        public boolean moveBack() {
            return moveBack;
        }

        public int clockNumber() {
            return clockNumber;
        }

        public void clear() {
            for (final var row : diagram) {
                Arrays.fill(row, null);
            }
            moveBack = false;
            usedCell = -1;
            lastClock = Value.UNKNOWN;
            clockNumber = length / 2;
        }

        private void moveback() {
            if (length >= 1) {
                for (var i = 0; i < channels; i++) {
                    System.arraycopy(diagram[i], 1, diagram[i], 0, length - 1);
                    diagram[i][length - 1] = null;
                }
            }
        }

        void propagate(Value clock, Value enable, Value clear, Value[] data) {
            if (!clock.equals(Value.UNKNOWN) && !Value.TRUE.equals(clear)
                    && !Value.FALSE.equals(enable)) {
                final var last = lastClock;
                lastClock = clock;
                if (!last.equals(Value.UNKNOWN)) {
                    if (!last.equals(clock)) {
                        if (usedCell < length - 1) {
                            usedCell++;
                        }
                        if (moveBack) {
                            moveback();
                            if (Value.TRUE.equals(clock)) {
                                clockNumber = clockNumber < 100 ? clockNumber + 1 : 1;
                            }
                        }
                        if (usedCell == length - 1) {
                            moveBack = true;
                        }
                        for (var i = 0; i < channels; i++) {
                            diagram[i][(int) usedCell] = boolState(valueAt(data, i));
                        }
                    } else if (usedCell != -1) {
                        for (var i = 1; i < channels; i++) {
                            diagram[i][(int) usedCell] = boolState(valueAt(data, i));
                        }
                    }
                }
            } else if (Value.TRUE.equals(clear)) {
                clear();
            }
        }

        private static Value valueAt(Value[] data, int index) {
            if (index < 0) {
                return Value.UNKNOWN;
            }
            final int dataIndex = index;
            return dataIndex >= 0 && dataIndex < data.length
                    ? data[dataIndex] : Value.UNKNOWN;
        }

        private static Boolean boolState(Value value) {
            if (Value.TRUE.equals(value)) {
                return Boolean.TRUE;
            }
            if (Value.FALSE.equals(value)) {
                return Boolean.FALSE;
            }
            return null;
        }
    }

    private static Definition createDigitalOscilloscope(String id, Map<String, String> attrs) {
        final int dataInputs = parseIntAttr(attrs, "inputs", 3, 1, 32);
        final int nState = parseIntAttr(attrs, "nstate", 10, 4, 35);
        final var frontRaw = attr(attrs, "frontlines", "rising").toLowerCase(Locale.ROOT);
        if (!List.of("no", "rising", "falling", "both").contains(frontRaw)) {
            throw new IllegalArgumentException(
                    "Invalid Digital oscilloscope frontlines: " + frontRaw);
        }
        parseBoolAttr(attrs, "showclock", true);
        final int border = 10;
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("clk", true, 1, 0, 0));
        aliases.put("clock", "clk");
        for (var i = 1; i <= dataInputs; i++) {
            final var name = "in" + i;
            ports.add(new PortDef(name, true, 1, 0, 30 * i));
            aliases.put("input" + i, name);
            aliases.put("in" + (i - 1), name);
        }
        ports.add(new PortDef("en", true, 1, 20, 30 * dataInputs + 2 * border));
        ports.add(new PortDef("clr", true, 1, 30, 30 * dataInputs + 2 * border));
        aliases.put("enable", "en");
        aliases.put("clear", "clr");
        final var state = new DigitalOscilloscopeState(dataInputs, nState);
        return makeDefinition(id, "Digital oscilloscope", LIB_IO_EXTRA, ports, aliases, attrs,
                state, inputs -> {
                    final var clock = fitInput(inputs.get("clk"), 1);
                    final var enable = inputs.get("en");
                    final var clear = inputs.get("clr");
                    final var data = new Value[dataInputs + 1];
                    data[0] = clock;
                    for (var i = 1; i <= dataInputs; i++) {
                        data[i] = fitInput(inputs.get("in" + i), 1);
                    }
                    state.propagate(clock, enable, clear, data);
                    return Map.of();
                });
    }

    // ---------------------------------------------------------------------------------------------
    // NE555

    /** NE555 analog capacitor/timer state with injectable nanosecond clock for determinism. */
    public static final class Ne555State {
        private final boolean monostable;
        private final int r1Ohm;
        private final int c1Microfarad;
        private TimeSource timeSource = new TimeSource() {
            @Override
            public long nanoTime() {
                return System.nanoTime();
            }
        };
        private double capVoltage;
        private double vccVoltage = 5.0;
        private boolean output = true;
        private boolean discharge = true;
        private boolean running;
        private boolean waiting;
        private double activeElapsedSec;
        private long lastUpdateNanos;

        Ne555State(boolean monostable, int r1Ohm, int c1Microfarad) {
            this.monostable = monostable;
            this.r1Ohm = r1Ohm;
            this.c1Microfarad = c1Microfarad;
            this.lastUpdateNanos = System.nanoTime();
        }

        public boolean monostable() {
            return monostable;
        }

        public int r1Ohm() {
            return r1Ohm;
        }

        public int c1Microfarad() {
            return c1Microfarad;
        }

        public double resistanceOhm() {
            return r1Ohm;
        }

        public double capacitanceFarad() {
            return c1Microfarad * 1e-6;
        }

        public TimeSource timeSource() {
            return timeSource;
        }

        public void setTimeSource(TimeSource source) {
            this.timeSource = Objects.requireNonNull(source, "timeSource must not be null");
            this.lastUpdateNanos = source.nanoTime();
        }

        public double capVoltage() {
            return capVoltage;
        }

        public double vccVoltage() {
            return vccVoltage;
        }

        public boolean output() {
            return output;
        }

        public boolean discharge() {
            return discharge;
        }

        public boolean running() {
            return running;
        }

        public boolean waiting() {
            return waiting;
        }

        public double activeElapsedSec() {
            return activeElapsedSec;
        }

        public double periodSeconds() {
            if (!monostable) {
                return 0.693 * (1000.0 + 2.0 * r1Ohm) * capacitanceFarad();
            }
            return 1.1 * r1Ohm * capacitanceFarad();
        }

        public double frequencyHz() {
            return monostable ? 0.0 : (periodSeconds() > 0 ? 1.0 / periodSeconds() : 0.0);
        }

        long beginPropagation() {
            final long now = timeSource.nanoTime();
            final boolean active = timeSource.running();
            final double dt = active ? Math.min((now - lastUpdateNanos) / 1e9, 0.1) : 0.0;
            lastUpdateNanos = now;
            return active ? Math.round(dt * 1e9) : -1L;
        }

        void apply(boolean trigLow, double dt) {
            final double upper = vccVoltage * 2.0 / 3.0;
            if (!monostable) {
                final double lower = vccVoltage / 3.0;
                final double r2Fixed = 1000.0;
                if (!running && !waiting) {
                    capVoltage = lower;
                    output = true;
                    discharge = false;
                    running = true;
                }
                if (output && !discharge) {
                    updateCap(dt, vccVoltage, r2Fixed + r1Ohm);
                    if (capVoltage >= upper) {
                        output = false;
                        discharge = true;
                    }
                } else if (!output && discharge) {
                    updateCap(dt, 0.0, r1Ohm);
                    if (capVoltage <= lower) {
                        output = true;
                        discharge = false;
                    }
                }
            } else {
                final double resistance = resistanceOhm();
                final double capacitance = capacitanceFarad();
                if (!running && !waiting) {
                    output = false;
                    discharge = true;
                    capVoltage = 0.0;
                    if (trigLow) {
                        running = true;
                        output = true;
                        discharge = false;
                        activeElapsedSec = 0.0;
                    }
                } else if (running) {
                    output = true;
                    discharge = false;
                    final double pulseWidth = 1.1 * resistance * capacitance;
                    activeElapsedSec += dt;
                    final double timeConstant = resistance * capacitance;
                    if (timeConstant > 1e-18) {
                        final double fraction = 1.0 - Math.exp(-dt / timeConstant);
                        capVoltage += (vccVoltage - capVoltage) * fraction;
                    } else {
                        capVoltage = vccVoltage;
                    }
                    if (capVoltage >= upper || activeElapsedSec >= pulseWidth) {
                        output = false;
                        discharge = true;
                        running = false;
                        waiting = true;
                    }
                } else if (waiting) {
                    output = false;
                    discharge = true;
                    updateCap(dt, 0.0, 1000.0);
                    if (!trigLow && capVoltage < 0.1) {
                        waiting = false;
                    }
                }
            }
        }

        private void updateCap(double dt, double target, double resistance) {
            if (resistance > 0) {
                final double tau = resistance * capacitanceFarad();
                if (tau > 1e-18) {
                    final double fraction = Math.min(1.0 - Math.exp(-dt / tau), 1.0 - 1e-6);
                    capVoltage += (target - capVoltage) * fraction;
                } else {
                    capVoltage = target;
                }
            }
        }
    }

    private static Definition createNe555(String id, Map<String, String> attrs) {
        final var modeRaw = attr(attrs, "mode", "astable").toLowerCase(Locale.ROOT);
        final boolean monostable;
        switch (modeRaw) {
            case "astable" -> monostable = false;
            case "monostable" -> monostable = true;
            default -> throw new IllegalArgumentException("Invalid NE555 mode: " + modeRaw);
        }
        final int r1 = parseIntAttr(attrs, "r1", 71660, 1000, 10_000_000);
        final int c1 = parseIntAttr(attrs, "c1", 10, 10, 1000);
        final var state = new Ne555State(monostable, r1, c1);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("out", false, 1, 80, 0));
        aliases.put("output", "out");
        if (monostable) {
            ports.add(new PortDef("trig", true, 1, -80, 10));
            aliases.put("trigger", "trig");
        }
        return makeDefinition(id, "NE555", LIB_IO_EXTRA, ports, aliases, attrs, state, inputs -> {
            final long encoded = state.beginPropagation();
            final double dt = encoded < 0 ? 0.0 : encoded / 1e9;
            final boolean trigLow = monostable
                    && Value.FALSE.equals(inputs.get("trig"));
            state.apply(trigLow, dt);
            return Map.of("out", state.output ? Value.TRUE : Value.FALSE);
        });
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers

    private static Definition makeDefinition(String id, String componentName, String library,
            List<PortDef> ports, Map<String, String> aliases, Map<String, String> attrs,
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
        return parseRange(raw, key, min, max);
    }

    private static int parseRange(String raw, String key, int min, int max) {
        final int value;
        try {
            value = Integer.parseInt(raw.trim());
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid integer for " + key + ": " + raw,
                    exception);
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
                throw new IllegalArgumentException("Attribute " + key + " out of range: " + raw);
            }
            return (int) value;
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid integer for " + key + ": " + raw,
                    exception);
        }
    }

    private static boolean parseBoolAttr(Map<String, String> attrs, String key,
            boolean defaultValue) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "true", "1", "yes", "on" -> {
                return true;
            }
            case "false", "0", "no", "off" -> {
                return false;
            }
            default -> throw new IllegalArgumentException(
                    "Invalid boolean for " + key + ": " + raw);
        }
    }

    private static boolean parseEdgeTrigger(Map<String, String> attrs, boolean defaultFalling) {
        final var raw = attr(attrs, "trigger",
                attr(attrs, "edgetrigger",
                        attr(attrs, "edge", defaultFalling ? "falling" : "rising")))
                .toLowerCase(Locale.ROOT);
        switch (raw) {
            case "rising", "rise", "posedge", "positive", "up" -> {
                return false;
            }
            case "falling", "fall", "negedge", "negative", "down" -> {
                return true;
            }
            default -> throw new IllegalArgumentException("Invalid edge trigger: " + raw);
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

    private static Value singleValue(Value bus, int bit) {
        if (bus == null || bit < 0 || bit >= bus.width()) {
            return Value.UNKNOWN;
        }
        return switch (bus.get(bit)) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    private static long valueToLongUnsigned(Value value) {
        if (value == null) {
            return 0L;
        }
        var result = 0L;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }

    private static long valueToLongSigned(Value value) {
        if (value == null || !value.isFullyDefined()) {
            return -1L;
        }
        return valueToLongUnsigned(value);
    }
}
