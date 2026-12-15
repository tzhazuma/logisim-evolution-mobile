package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Port layouts, bus protocol, processor models and state for the eight upstream {@code SoC}
 * components: RISC-V IM simulator, Nios2s simulator, SoC bus simulator, Memory simulator,
 * Parallel I/O expander, VGA screen, DMA engine and JTAG UART.
 *
 * <p>The upstream SoC components communicate through an in-memory 32-bit transaction bus (not
 * through graphical wires), except for clock/reset/IRQ/GPIO pins. This class models that bus in
 * {@link SocBusState}/{@link Transaction}; components expose {@code attach(...)} methods that
 * register them as slaves, sniffers or masters. Platform video and serial endpoints are isolated
 * behind {@link VideoAdapter} and {@link JtagUartAdapter}; the default adapter state is
 * self-contained and deterministic.
 *
 * <p>Register maps follow upstream {@code com.cburch.logisim.soc}: memory is little-endian byte
 * addressable, PIO registers are 0x0/0x4/0x8/0xC/0x10/0x14, VGA has a 4-byte mode register at
 * {@code StartAddress} and a pixel buffer at {@code BufferAddress}, DMA registers are
 * 0x0/0x4/0x8/0xC/0x10/0x14, and JTAG UART has data/control registers at 0x0/0x4. All MMIO
 * register accesses use WORD_ACCESS unless documented otherwise.
 */
public final class SocComponents {

    private SocComponents() {
    }

    public static final String LIB_SOC = "Soc";

    public static final String RV32IM = "riscvim";
    public static final String NIOS2 = "nios2";
    public static final String SOC_BUS = "socbus";
    public static final String SOC_MEMORY = "socmemory";
    public static final String SOC_PIO = "socpio";
    public static final String SOC_VGA = "socvga";
    public static final String SOC_DMA = "socdma";
    public static final String SOC_JTAG_UART = "socjtag";

    // SocBusTransaction constants (upstream com.cburch.logisim.soc.data.SocBusTransaction)
    public static final int READ_TRANSACTION = 1;
    public static final int WRITE_TRANSACTION = 2;
    public static final int ATOMIC_TRANSACTION = 4;

    public static final int NO_ERROR = 0;
    public static final int NO_RESPONS_ERROR = 1;
    public static final int NO_SLAVES_ERROR = 2;
    public static final int MULTIPLE_SLAVES_ERROR = 3;
    public static final int NONE_ATOMIC_READ_WRITE_ERROR = 4;
    public static final int NO_SOC_BUS_CONNECTED_ERROR = 5;
    public static final int MISALIGNED_ADDRESS_ERROR = 6;
    public static final int ACCESS_TYPE_NOT_SUPPORTED_ERROR = 7;
    public static final int READ_ONLY_ACCESS_ERROR = 8;
    public static final int WRITE_ONLY_ACCESS_ERROR = 9;
    public static final int REGISTER_DOES_NOT_EXIST_ERROR = 10;

    public static final int BYTE_ACCESS = 1;
    public static final int HALF_WORD_ACCESS = 2;
    public static final int WORD_ACCESS = 3;

    public static final int PIO_DATA_REG = 0x0;
    public static final int PIO_DIR_REG = 0x4;
    public static final int PIO_IRQ_MASK_REG = 0x8;
    public static final int PIO_EDGE_CAPT_REG = 0xC;
    public static final int PIO_OUT_SET_REG = 0x10;
    public static final int PIO_OUT_CLEAR_REG = 0x14;
    public static final int PIO_REGION_SIZE = 0x18;

    public static final int VGA_MODE_160_120 = 0;
    public static final int VGA_MODE_320_240 = 1;
    public static final int VGA_MODE_640_480 = 2;
    public static final int VGA_MODE_800_600 = 3;
    public static final int VGA_MODE_1024_768 = 4;
    public static final int[] VGA_MODE_MASKS = {1, 2, 4, 8, 16};
    public static final int[][] VGA_MODE_SIZES = {
        {160, 120}, {320, 240}, {640, 480}, {800, 600}, {1024, 768}
    };
    public static final String[] VGA_MODE_NAMES = {
        "160x120", "320x240", "640x480", "800x600", "1024x768"
    };

    public static final int DMA_SRC_ADDR_REG = 0x00;
    public static final int DMA_DST_ADDR_REG = 0x04;
    public static final int DMA_LENGTH_REG = 0x08;
    public static final int DMA_CONTROL_REG = 0x0C;
    public static final int DMA_STATUS_REG = 0x10;
    public static final int DMA_BYTES_DONE_REG = 0x14;
    public static final int DMA_REGION_SIZE = 0x18;

    public static final int DMA_CTRL_START = 1 << 0;
    public static final int DMA_CTRL_IRQ_EN = 1 << 1;
    public static final int DMA_CTRL_DST_FIXED = 1 << 2;
    public static final int DMA_CTRL_SRC_FIXED = 1 << 3;
    public static final int DMA_STAT_BUSY = 1 << 0;
    public static final int DMA_STAT_DONE = 1 << 1;

    public static final int JTAG_DATA_REG = 0x0;
    public static final int JTAG_CONTROL_REG = 0x4;
    public static final int JTAG_REGION_SIZE = 8;

    /** One component port with upstream geometry offsets from the component origin. */
    public record PortDef(String name, boolean input, int width, int dx, int dy,
            boolean bidirectional) {
        public PortDef(String name, boolean input, int width, int dx, int dy) {
            this(name, input, width, dx, dy, false);
        }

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

        public boolean isBidirectional() {
            return bidirectional;
        }

        public String direction() {
            return bidirectional ? "inout" : (input ? "input" : "output");
        }

        public int x() {
            return dx;
        }

        public int y() {
            return dy;
        }
    }

    /** A created SoC component: node, port layout, normalized attributes and mutable state. */
    public static final class Definition {
        private final String componentName;
        private final String canonicalName;
        private final String id;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, String> aliases;
        private final Map<String, String> attributes;
        private final Object state;
        private final ComponentNode node;

        private Definition(String componentName, String canonicalName, String id,
                List<PortDef> ports, Map<String, String> aliases,
                Map<String, String> attributes, Object state, ComponentNode node) {
            this.componentName = componentName;
            this.canonicalName = canonicalName;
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

        public String canonicalName() {
            return canonicalName;
        }

        public String library() {
            return LIB_SOC;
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

        public Rv32imState rv32im() {
            return stateAs(Rv32imState.class);
        }

        public Nios2State nios2() {
            return stateAs(Nios2State.class);
        }

        public SocBusState socBus() {
            return stateAs(SocBusState.class);
        }

        public SocMemoryState socMemory() {
            return stateAs(SocMemoryState.class);
        }

        public PioState pio() {
            return stateAs(PioState.class);
        }

        public VgaState vga() {
            return stateAs(VgaState.class);
        }

        public DmaState dma() {
            return stateAs(DmaState.class);
        }

        public JtagUartState jtagUart() {
            return stateAs(JtagUartState.class);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Platform adapters and bus protocol

    /** Video output adapter for the VGA screen; default state is an internal RGB framebuffer. */
    public interface VideoAdapter {
        default void modeChanged(int width, int height) {
        }

        default void pixelChanged(int x, int y, int rgb) {
        }

        default void cleared() {
        }
    }

    /**
     * Serial adapter for the JTAG UART. The keyboard side may also be driven through the
     * available/dataIn pins; the adapter receives bytes transmitted to the TTY and can optionally
     * supply host keyboard bytes.
     */
    public interface JtagUartAdapter {
        default void ttyWrite(int value) {
        }

        default void clearTty() {
        }

        default void clearKeyboard() {
        }

        default int pollKeyboardByte() {
            return -1;
        }
    }

    /** One 32-bit SoC bus transaction. */
    public static final class Transaction {
        private final int type;
        private final int address;
        private final int writeData;
        private final int access;
        private final Object initiator;
        private int readData;
        private int error = NO_ERROR;
        private boolean hidden;
        private String responder;

        public Transaction(int type, int address, int value, int access, Object initiator) {
            this.type = type;
            this.address = address;
            this.writeData = value;
            this.access = access;
            this.initiator = initiator;
        }

        public int type() {
            return type;
        }

        public int address() {
            return address;
        }

        public int writeData() {
            return writeData;
        }

        public int access() {
            return access;
        }

        public Object initiator() {
            return initiator;
        }

        public int readData() {
            return readData;
        }

        public void setReadData(int value) {
            readData = value;
        }

        public int error() {
            return error;
        }

        public void setError(int value) {
            error = value;
        }

        public boolean hasError() {
            return error != NO_ERROR;
        }

        public boolean isRead() {
            return (type & READ_TRANSACTION) != 0;
        }

        public boolean isWrite() {
            return (type & WRITE_TRANSACTION) != 0;
        }

        public boolean isAtomic() {
            return (type & ATOMIC_TRANSACTION) != 0;
        }

        public boolean isHidden() {
            return hidden;
        }

        public void setHidden(boolean value) {
            hidden = value;
        }

        public String responder() {
            return responder;
        }

        public void setResponder(String value) {
            responder = value;
        }

        public String errorMessage() {
            return switch (error) {
                case NO_ERROR -> "OK";
                case NO_RESPONS_ERROR -> "No slave responds";
                case NO_SLAVES_ERROR -> "No slaves attached to SoC bus";
                case MULTIPLE_SLAVES_ERROR -> "Multiple slaves respond";
                case NONE_ATOMIC_READ_WRITE_ERROR -> "Non-atomic read/write transaction";
                case NO_SOC_BUS_CONNECTED_ERROR -> "No SoC bus connected";
                case MISALIGNED_ADDRESS_ERROR -> "Misaligned or unsupported register address";
                case ACCESS_TYPE_NOT_SUPPORTED_ERROR -> "Access type not supported";
                case READ_ONLY_ACCESS_ERROR -> "Read-only access";
                case WRITE_ONLY_ACCESS_ERROR -> "Write-only access";
                case REGISTER_DOES_NOT_EXIST_ERROR -> "Register does not exist";
                default -> "Unknown SoC bus error";
            };
        }
    }

    /** A bus slave with upstream-style address window and transaction handler. */
    public interface SocBusSlave {
        String name();

        int startAddress();

        int memorySize();

        default long endAddress() {
            return Integer.toUnsignedLong(startAddress())
                    + Integer.toUnsignedLong(memorySize());
        }

        default boolean canHandle(Transaction transaction) {
            final long address = Integer.toUnsignedLong(transaction.address());
            final long start = Integer.toUnsignedLong(startAddress());
            return address >= start && address < endAddress();
        }

        void handle(Transaction transaction);
    }

    /** A bus sniffer observes successful non-hidden transactions (used by the VGA buffer). */
    public interface SocBusSniffer {
        void sniff(Transaction transaction);
    }

    /** SoC bus state: memory-mapped slave dispatch, sniffers and the last 10000 traces. */
    public static final class SocBusState {
        public static final int MAX_TRACES = 10000;

        private final String busId;
        private final List<SocBusSlave> slaves = new ArrayList<>();
        private final List<SocBusSniffer> sniffers = new ArrayList<>();
        private final List<Transaction> traces = new ArrayList<>();
        private int resetCount;

        public SocBusState(String busId) {
            this.busId = busId == null ? "" : busId;
        }

        public String busId() {
            return busId;
        }

        public void registerSlave(SocBusSlave slave) {
            Objects.requireNonNull(slave, "slave must not be null");
            if (!slaves.contains(slave)) {
                slaves.add(slave);
            }
        }

        public void unregisterSlave(SocBusSlave slave) {
            slaves.remove(slave);
        }

        public void addSniffer(SocBusSniffer sniffer) {
            Objects.requireNonNull(sniffer, "sniffer must not be null");
            if (!sniffers.contains(sniffer)) {
                sniffers.add(sniffer);
            }
        }

        public void removeSniffer(SocBusSniffer sniffer) {
            sniffers.remove(sniffer);
        }

        public List<SocBusSlave> slaves() {
            return List.copyOf(slaves);
        }

        public List<Transaction> traces() {
            return List.copyOf(traces);
        }

        public int resetCount() {
            return resetCount;
        }

        /** Upstream Reset pin behavior: active-high reset clears the transaction trace. */
        public void reset() {
            traces.clear();
            resetCount++;
        }

        public void clear() {
            traces.clear();
        }

        public Transaction transact(Transaction transaction) {
            Objects.requireNonNull(transaction, "transaction must not be null");
            if (slaves.isEmpty()) {
                transaction.setError(NO_SLAVES_ERROR);
            } else if (transaction.isRead() && transaction.isWrite()
                    && !transaction.isAtomic()) {
                transaction.setError(NONE_ATOMIC_READ_WRITE_ERROR);
            } else {
                SocBusSlave responder = null;
                int responders = 0;
                for (final var slave : slaves) {
                    if (slave.canHandle(transaction)) {
                        responders++;
                        responder = slave;
                    }
                }
                if (responders == 0) {
                    transaction.setError(NO_RESPONS_ERROR);
                } else if (responders != 1) {
                    transaction.setError(MULTIPLE_SLAVES_ERROR);
                } else {
                    responder.handle(transaction);
                }
            }
            if (!transaction.hasError() && !transaction.isHidden()) {
                for (final var sniffer : sniffers) {
                    sniffer.sniff(transaction);
                }
            }
            if (!transaction.isHidden()) {
                if (traces.size() >= MAX_TRACES) {
                    traces.remove(0);
                }
                traces.add(transaction);
            }
            return transaction;
        }

        public Transaction read(int address, int access) {
            return transact(new Transaction(READ_TRANSACTION, address, 0, access, "bus"));
        }

        public Transaction read(int address) {
            return read(address, WORD_ACCESS);
        }

        public Transaction write(int address, int value, int access) {
            return transact(
                    new Transaction(WRITE_TRANSACTION, address, value, access, "bus"));
        }

        public Transaction write(int address, int value) {
            return write(address, value, WORD_ACCESS);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // SoC Memory (Socmem)

    /** Memory simulator: sparse word-addressed little-endian RAM mapped on a 32-bit bus. */
    public static final class SocMemoryState implements SocBusSlave {
        private final String name;
        private final int startAddress;
        private final int sizeWidth;
        private final Map<Integer, Integer> words = new HashMap<>();

        public SocMemoryState(String name, int startAddress, int sizeWidth) {
            if (sizeWidth < 10 || sizeWidth > 26) {
                throw new IllegalArgumentException("MemSize width must be 10..26: " + sizeWidth);
            }
            this.name = name;
            this.startAddress = startAddress;
            this.sizeWidth = sizeWidth;
        }

        public int sizeWidth() {
            return sizeWidth;
        }

        public int sizeBytes() {
            return 1 << sizeWidth;
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public int startAddress() {
            return startAddress;
        }

        @Override
        public int memorySize() {
            return sizeBytes();
        }

        public void clear() {
            words.clear();
        }

        public int readWord(int address) {
            return words.getOrDefault(address & ~3, 0);
        }

        public void writeWord(int address, int value) {
            words.put(address & ~3, value);
        }

        public int readByte(int address) {
            final int word = readWord(address & ~3);
            return (word >>> ((address & 3) * 8)) & 0xFF;
        }

        public void writeByte(int address, int value) {
            final int aligned = address & ~3;
            final int shift = (address & 3) * 8;
            final int old = readWord(aligned);
            writeWord(aligned, (old & ~(0xFF << shift)) | ((value & 0xFF) << shift));
        }

        public int readHalf(int address) {
            final int word = readWord(address & ~3);
            return (word >>> ((address & 2) * 8)) & 0xFFFF;
        }

        public void writeHalf(int address, int value) {
            final int aligned = address & ~3;
            final int shift = (address & 2) * 8;
            final int old = readWord(aligned);
            writeWord(aligned, (old & ~(0xFFFF << shift)) | ((value & 0xFFFF) << shift));
        }

        public void loadWords(int address, int[] data) {
            for (var i = 0; i < data.length; i++) {
                writeWord(address + i * 4, data[i]);
            }
        }

        public void attach(SocComponents.SocBusState bus) {
            if (bus != null) {
                bus.registerSlave(this);
            }
        }

        @Override
        public void handle(Transaction transaction) {
            transaction.setResponder(name);
            final int access = transaction.access();
            if (access != BYTE_ACCESS && access != HALF_WORD_ACCESS && access != WORD_ACCESS) {
                transaction.setError(ACCESS_TYPE_NOT_SUPPORTED_ERROR);
                return;
            }
            if (transaction.isRead()) {
                transaction.setReadData(switch (access) {
                    case BYTE_ACCESS -> readByte(transaction.address());
                    case HALF_WORD_ACCESS -> readHalf(transaction.address());
                    default -> readWord(transaction.address());
                });
            }
            if (transaction.isWrite()) {
                switch (access) {
                    case BYTE_ACCESS -> writeByte(transaction.address(), transaction.writeData());
                    case HALF_WORD_ACCESS -> writeHalf(transaction.address(),
                            transaction.writeData());
                    default -> writeWord(transaction.address(), transaction.writeData());
                }
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // PIO expander

    /** Parallel input/output expander with upstream MMIO registers and pin semantics. */
    public static final class PioState implements SocBusSlave {
        private final String name;
        private final int startAddress;
        private final int width;
        private final String direction;
        private final int outputResetValue;
        private final boolean outputBitManipulation;
        private final boolean syncCapture;
        private final String captureType;
        private final boolean captureBitClear;
        private final boolean genIrq;
        private final String irqType;

        private int outputRegister;
        private int captureRegister;
        private int directionRegister;
        private int interruptMask;
        private int oldInputs;
        private boolean oldInputsValid;
        private boolean oldIrq;
        private boolean oldIrqValid;
        private boolean irqAsserted;
        private int currentInputs;

        public PioState(String name, int startAddress, int width, String direction,
                int outputResetValue, boolean outputBitManipulation, boolean syncCapture,
                String captureType, boolean captureBitClear, boolean genIrq, String irqType) {
            if (width < 1 || width > 32) {
                throw new IllegalArgumentException("PIO width must be 1..32: " + width);
            }
            this.name = name;
            this.startAddress = startAddress;
            this.width = width;
            this.direction = direction;
            this.outputResetValue = outputResetValue;
            this.outputBitManipulation = outputBitManipulation;
            this.syncCapture = syncCapture;
            this.captureType = captureType;
            this.captureBitClear = captureBitClear;
            this.genIrq = genIrq && !"outputonly".equals(direction);
            this.irqType = ("edge".equals(irqType) && this.genIrq && syncCapture)
                    ? "edge" : "level";
            reset();
        }

        public int width() {
            return width;
        }

        public String direction() {
            return direction;
        }

        public boolean genIrq() {
            return genIrq;
        }

        public int outputRegister() {
            return outputRegister;
        }

        public int captureRegister() {
            return captureRegister;
        }

        public int directionRegister() {
            return directionRegister;
        }

        public int interruptMask() {
            return interruptMask;
        }

        public boolean irqAsserted() {
            return irqAsserted;
        }

        private int mask() {
            return width == 32 ? -1 : (1 << width) - 1;
        }

        public void reset() {
            outputRegister = outputResetValue & mask();
            captureRegister = 0;
            directionRegister = 0;
            oldInputs = 0;
            oldInputsValid = false;
            interruptMask = 0;
            oldIrq = false;
            oldIrqValid = false;
            irqAsserted = false;
        }

        private boolean inputIsCapturedSynchronously() {
            return syncCapture;
        }

        private void updateCaptureRegister(int newInputs) {
            if (oldInputsValid && newInputs == oldInputs) {
                return;
            }
            if (oldInputsValid && inputIsCapturedSynchronously()) {
                for (var i = 0; i < width; i++) {
                    final int oldBit = (oldInputs >>> i) & 1;
                    final int newBit = (newInputs >>> i) & 1;
                    if ("any".equals(captureType)) {
                        if (oldBit != newBit) {
                            captureRegister |= 1 << i;
                        }
                    } else if ("rising".equals(captureType)) {
                        if (oldBit == 0 && newBit == 1) {
                            captureRegister |= 1 << i;
                        }
                    } else if (oldBit == 1 && newBit == 0) {
                        captureRegister |= 1 << i;
                    }
                }
            }
            oldInputsValid = true;
            oldInputs = newInputs;
        }

        private int handleOperations(boolean reset, int inputs, boolean captureOnly) {
            if (reset) {
                reset();
            }
            currentInputs = inputs & mask();
            if (genIrq) {
                final int irqSource = "level".equals(irqType) ? inputs : captureRegister;
                final boolean isIrq = (irqSource & interruptMask) != 0;
                oldIrq = isIrq;
                oldIrqValid = true;
                irqAsserted = isIrq;
            }
            if (captureOnly) {
                return inputs;
            }
            updateCaptureRegister(inputs);
            return 0;
        }

        public void setInputBits(int inputs) {
            handleOperations(false, inputs, false);
        }

        public boolean drivesOutputPin(int bit) {
            if ("outputonly".equals(direction) || "inout".equals(direction)) {
                return true;
            }
            if ("bidir".equals(direction)) {
                return ((directionRegister >>> bit) & 1) != 0;
            }
            return false;
        }

        public boolean outputBit(int bit) {
            return ((outputRegister >>> bit) & 1) != 0;
        }

        public Map<String, Value> evaluate(Map<String, Value> inputs) {
            final boolean reset = Value.TRUE.equals(scalar(inputs.get("reset")));
            int in = 0;
            if ("inputonly".equals(direction) || "inout".equals(direction)) {
                for (var i = 0; i < width; i++) {
                    if (Value.TRUE.equals(scalar(inputs.get("in" + i)))) {
                        in |= 1 << i;
                    }
                }
            }
            if ("bidir".equals(direction)) {
                for (var i = 0; i < width; i++) {
                    if (Value.TRUE.equals(scalar(inputs.get("out" + i)))) {
                        in |= 1 << i;
                    }
                }
            }
            handleOperations(reset, in, false);
            final var out = new LinkedHashMap<String, Value>();
            if (genIrq) {
                out.put("irq", irqAsserted ? Value.TRUE : Value.FALSE);
            }
            if (!"inputonly".equals(direction)) {
                for (var i = 0; i < width; i++) {
                    if (drivesOutputPin(i)) {
                        out.put("out" + i,
                                outputBit(i) ? Value.TRUE : Value.FALSE);
                    }
                }
            }
            return out;
        }

        public void attach(SocComponents.SocBusState bus) {
            if (bus != null) {
                bus.registerSlave(this);
            }
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public int startAddress() {
            return startAddress;
        }

        @Override
        public int memorySize() {
            return PIO_REGION_SIZE;
        }

        @Override
        public void handle(Transaction transaction) {
            if (!canHandle(transaction)) {
                return;
            }
            transaction.setResponder(name);
            final long offset = Integer.toUnsignedLong(transaction.address())
                    - Integer.toUnsignedLong(startAddress);
            final int offsetInt = (int) offset;
            switch (offsetInt) {
                case PIO_DATA_REG -> {
                    if (transaction.isRead()) {
                        if ("outputonly".equals(direction)) {
                            transaction.setError(WRITE_ONLY_ACCESS_ERROR);
                        } else {
                            transaction.setReadData(
                                    handleOperations(false, currentInputs, true));
                        }
                    }
                    if (transaction.isWrite()) {
                        if ("inputonly".equals(direction)) {
                            transaction.setError(READ_ONLY_ACCESS_ERROR);
                        } else {
                            outputRegister = transaction.writeData() & mask();
                        }
                    }
                }
                case PIO_DIR_REG -> {
                    if (!"bidir".equals(direction)) {
                        transaction.setError(REGISTER_DOES_NOT_EXIST_ERROR);
                    } else if (transaction.isRead()) {
                        transaction.setReadData(directionRegister);
                    } else if (transaction.isWrite()) {
                        directionRegister = transaction.writeData() & mask();
                    }
                }
                case PIO_IRQ_MASK_REG -> {
                    if (!genIrq) {
                        transaction.setError(REGISTER_DOES_NOT_EXIST_ERROR);
                    } else if (transaction.isRead()) {
                        transaction.setReadData(interruptMask);
                    } else if (transaction.isWrite()) {
                        interruptMask = transaction.writeData() & mask();
                    }
                }
                case PIO_EDGE_CAPT_REG -> {
                    if (!syncCapture) {
                        transaction.setError(REGISTER_DOES_NOT_EXIST_ERROR);
                    } else if (transaction.isRead()) {
                        transaction.setReadData(captureRegister);
                    } else if (transaction.isWrite()) {
                        if (captureBitClear) {
                            captureRegister &= ~transaction.writeData();
                        } else {
                            captureRegister = 0;
                        }
                        captureRegister &= mask();
                    }
                }
                case PIO_OUT_SET_REG, PIO_OUT_CLEAR_REG -> {
                    if (!outputBitManipulation) {
                        transaction.setError(REGISTER_DOES_NOT_EXIST_ERROR);
                    } else if (transaction.isRead()) {
                        transaction.setError(WRITE_ONLY_ACCESS_ERROR);
                    } else if (transaction.isWrite()) {
                        if (offsetInt == PIO_OUT_SET_REG) {
                            outputRegister |= transaction.writeData();
                        } else {
                            outputRegister &= ~transaction.writeData();
                        }
                        outputRegister &= mask();
                    }
                }
                default -> transaction.setError(MISALIGNED_ADDRESS_ERROR);
            }
            if (!transaction.hasError() && "edge".equals(irqType)) {
                handleOperations(false, currentInputs, false);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // VGA screen

    /** VGA screen: word mode register at StartAddress, RGB framebuffer mapped at BufferAddress. */
    public static final class VgaState implements SocBusSlave, SocBusSniffer {
        private final String name;
        private final int startAddress;
        private final int bufferAddress;
        private final int initialMode;
        private final boolean[] softModes;
        private int width;
        private int height;
        private int[] pixels;
        private int mode;
        private boolean modeSetBySoftware;
        private VideoAdapter adapter;

        public VgaState(String name, int startAddress, int bufferAddress, int initialMode,
                boolean[] softModes) {
            if (initialMode < 0 || initialMode >= VGA_MODE_SIZES.length) {
                throw new IllegalArgumentException("Invalid VGA display mode: " + initialMode);
            }
            this.name = name;
            this.startAddress = startAddress;
            this.bufferAddress = bufferAddress;
            this.initialMode = initialMode;
            this.softModes = softModes.clone();
            this.mode = initialMode;
            this.width = VGA_MODE_SIZES[mode][0];
            this.height = VGA_MODE_SIZES[mode][1];
            this.pixels = new int[width * height];
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public int startAddress() {
            return startAddress;
        }

        @Override
        public int memorySize() {
            return 4;
        }

        public int bufferAddress() {
            return bufferAddress;
        }

        public int mode() {
            return mode;
        }

        public String modeName() {
            return VGA_MODE_NAMES[mode];
        }

        public int width() {
            return width;
        }

        public int height() {
            return height;
        }

        public int bufferSizeBytes() {
            return width * height * 4;
        }

        public int modeMask() {
            int data = 0;
            for (var i = 0; i < VGA_MODE_MASKS.length; i++) {
                if (softModes[i]) {
                    data |= VGA_MODE_MASKS[i];
                }
            }
            return data;
        }

        public boolean softModeEnabled(int modeIndex) {
            return modeIndex >= 0 && modeIndex < softModes.length && softModes[modeIndex];
        }

        public void setAdapter(VideoAdapter adapter) {
            this.adapter = adapter;
        }

        public VideoAdapter adapter() {
            return adapter;
        }

        public int pixel(int x, int y) {
            if (x < 0 || x >= width || y < 0 || y >= height) {
                return 0;
            }
            return pixels[y * width + x];
        }

        public int[] frame() {
            return pixels.clone();
        }

        public void clear() {
            Arrays.fill(pixels, 0);
            if (adapter != null) {
                adapter.cleared();
            }
        }

        private void setPixel(int x, int y, int rgb) {
            if (x < 0 || x >= width || y < 0 || y >= height) {
                return;
            }
            pixels[y * width + x] = rgb & 0xFFFFFF;
            if (adapter != null) {
                adapter.pixelChanged(x, y, rgb & 0xFFFFFF);
            }
        }

        private boolean setModeBySoftware(int requested) {
            modeSetBySoftware = true;
            if (requested >= 0 && requested < VGA_MODE_SIZES.length && requested != mode) {
                mode = requested;
                width = VGA_MODE_SIZES[mode][0];
                height = VGA_MODE_SIZES[mode][1];
                pixels = new int[width * height];
                if (adapter != null) {
                    adapter.cleared();
                    adapter.modeChanged(width, height);
                }
                return true;
            }
            return false;
        }

        public void attach(SocComponents.SocBusState bus) {
            if (bus != null) {
                bus.registerSlave(this);
                bus.addSniffer(this);
            }
        }

        /** Reloads the framebuffer by reading words from the attached bus like upstream VGA. */
        public void refreshFromBus(SocComponents.SocBusState bus) {
            if (bus == null) {
                return;
            }
            if (adapter != null) {
                adapter.cleared();
            }
            for (var index = 0; index < pixels.length; index++) {
                final var transaction = new Transaction(READ_TRANSACTION,
                        bufferAddress + index * 4, 0, WORD_ACCESS, "vgadma");
                transaction.setHidden(true);
                bus.transact(transaction);
                final int color = transaction.hasError() ? 0 : transaction.readData() & 0xFFFFFF;
                pixels[index] = color;
            }
        }

        @Override
        public void sniff(Transaction transaction) {
            if (!transaction.isWrite() || transaction.hasError()) {
                return;
            }
            final long start = Integer.toUnsignedLong(bufferAddress);
            final long end = start + (long) width * height * 4L;
            final long address = Integer.toUnsignedLong(transaction.address());
            if (address >= start && address < end) {
                final int index = (int) ((address - start) >>> 2);
                if (index >= 0 && index < pixels.length) {
                    setPixel(index % width, index / width, transaction.writeData());
                }
            }
        }

        @Override
        public void handle(Transaction transaction) {
            if (!canHandle(transaction)) {
                return;
            }
            transaction.setResponder(name);
            if (transaction.access() != WORD_ACCESS) {
                transaction.setError(ACCESS_TYPE_NOT_SUPPORTED_ERROR);
                return;
            }
            if (transaction.isRead()) {
                transaction.setReadData(modeMask());
            }
            if (transaction.isWrite()) {
                int wanted = initialMode;
                final int data = transaction.writeData();
                for (var i = 0; i < VGA_MODE_MASKS.length; i++) {
                    if (data == VGA_MODE_MASKS[i] && softModes[i]) {
                        wanted = i;
                    }
                }
                setModeBySoftware(wanted);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // DMA engine

    /** Linear memory-copy DMA engine: MMIO slave plus bus master with configurable burst. */
    public static final class DmaState implements SocBusSlave {
        private final String name;
        private final int startAddress;
        private final int burstSize;

        private int srcAddr;
        private int dstAddr;
        private int length;
        private int control;
        private boolean busy;
        private boolean done;
        private int bytesDone;
        private boolean irqAsserted;
        private Value lastClock = Value.UNKNOWN;

        private SocComponents.SocBusState controlBus;
        private SocComponents.SocBusState sourceBus;
        private SocComponents.SocBusState destBus;
        private final String controlBusId;
        private final String sourceBusId;
        private final String destBusId;

        public DmaState(String name, int startAddress, int burstSize, String controlBusId,
                String sourceBusId, String destBusId) {
            this.name = name;
            this.startAddress = startAddress;
            this.burstSize = burstSize;
            this.controlBusId = controlBusId == null ? "" : controlBusId;
            this.sourceBusId = sourceBusId == null ? "" : sourceBusId;
            this.destBusId = destBusId == null ? "" : destBusId;
            reset();
        }

        public int burstSize() {
            return burstSize;
        }

        public String controlBusId() {
            return controlBusId;
        }

        public String sourceBusId() {
            return sourceBusId;
        }

        public String destBusId() {
            return destBusId;
        }

        public int srcAddr() {
            return srcAddr;
        }

        public int dstAddr() {
            return dstAddr;
        }

        public int length() {
            return length;
        }

        public int control() {
            return control;
        }

        public int bytesDone() {
            return bytesDone;
        }

        public boolean busy() {
            return busy;
        }

        public boolean done() {
            return done;
        }

        public boolean irqAsserted() {
            return irqAsserted;
        }

        public void reset() {
            srcAddr = 0;
            dstAddr = 0;
            length = 0;
            control = 0;
            busy = false;
            done = false;
            bytesDone = 0;
            irqAsserted = false;
        }

        public void attach(SocComponents.SocBusState controlBus) {
            this.controlBus = controlBus;
            if (controlBus != null) {
                controlBus.registerSlave(this);
            }
        }

        public void attachSource(SocComponents.SocBusState bus) {
            sourceBus = bus;
        }

        public void attachDestination(SocComponents.SocBusState bus) {
            destBus = bus;
        }

        private SocComponents.SocBusState effectiveSource() {
            return sourceBus != null ? sourceBus : controlBus;
        }

        private SocComponents.SocBusState effectiveDestination() {
            return destBus != null ? destBus : controlBus;
        }

        public Map<String, Value> evaluate(Map<String, Value> inputs) {
            final Value reset = scalar(inputs.get("reset"));
            final Value clock = scalar(inputs.get("clock"));
            if (Value.TRUE.equals(reset)) {
                reset();
                lastClock = clock;
                return Map.of("irq", Value.FALSE);
            }
            if (lastClock == Value.FALSE && clock == Value.TRUE) {
                executeBurst();
            }
            lastClock = clock;
            return Map.of("irq", irqAsserted ? Value.TRUE : Value.FALSE);
        }

        public void executeBurst() {
            if (!busy || controlBus == null) {
                return;
            }
            final SocComponents.SocBusState srcBus = effectiveSource();
            final SocComponents.SocBusState dstBus = effectiveDestination();
            if (srcBus == null || dstBus == null) {
                return;
            }
            final int remaining = length - bytesDone;
            final int wordsToTransfer = Math.min(burstSize, remaining / 4);
            var wordsTransferred = 0;
            for (var i = 0; i < wordsToTransfer; i++) {
                final int offset = bytesDone + i * 4;
                final int src = (control & DMA_CTRL_SRC_FIXED) == 0
                        ? srcAddr + offset : srcAddr;
                final var read = new Transaction(READ_TRANSACTION, src, 0, WORD_ACCESS, name);
                read.setHidden(true);
                srcBus.transact(read);
                if (read.hasError()) {
                    break;
                }
                final int dst = (control & DMA_CTRL_DST_FIXED) == 0
                        ? dstAddr + offset : dstAddr;
                final var write = new Transaction(WRITE_TRANSACTION, dst, read.readData(),
                        WORD_ACCESS, name);
                dstBus.transact(write);
                if (write.hasError()) {
                    break;
                }
                wordsTransferred++;
            }
            bytesDone += wordsTransferred * 4;
            if (bytesDone >= length) {
                busy = false;
                done = true;
                if ((control & DMA_CTRL_IRQ_EN) != 0) {
                    irqAsserted = true;
                }
            }
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public int startAddress() {
            return startAddress;
        }

        @Override
        public int memorySize() {
            return DMA_REGION_SIZE;
        }

        @Override
        public void handle(Transaction transaction) {
            if (!canHandle(transaction)) {
                return;
            }
            transaction.setResponder(name);
            if (transaction.access() != WORD_ACCESS) {
                transaction.setError(ACCESS_TYPE_NOT_SUPPORTED_ERROR);
                return;
            }
            final int offset = (int) (Integer.toUnsignedLong(transaction.address())
                    - Integer.toUnsignedLong(startAddress));
            switch (offset) {
                case DMA_SRC_ADDR_REG -> {
                    if (transaction.isRead()) {
                        transaction.setReadData(srcAddr);
                    }
                    if (transaction.isWrite() && !busy) {
                        srcAddr = (transaction.writeData() >>> 2) << 2;
                    }
                }
                case DMA_DST_ADDR_REG -> {
                    if (transaction.isRead()) {
                        transaction.setReadData(dstAddr);
                    }
                    if (transaction.isWrite() && !busy) {
                        dstAddr = (transaction.writeData() >>> 2) << 2;
                    }
                }
                case DMA_LENGTH_REG -> {
                    if (transaction.isRead()) {
                        transaction.setReadData(length);
                    }
                    if (transaction.isWrite() && !busy) {
                        length = (transaction.writeData() >>> 2) << 2;
                    }
                }
                case DMA_CONTROL_REG -> {
                    if (transaction.isRead()) {
                        transaction.setReadData(control);
                    }
                    if (transaction.isWrite()) {
                        final int value = transaction.writeData();
                        control = value & (DMA_CTRL_IRQ_EN | DMA_CTRL_DST_FIXED
                                | DMA_CTRL_SRC_FIXED);
                        if ((value & DMA_CTRL_START) != 0 && !busy && length > 0) {
                            busy = true;
                            done = false;
                            bytesDone = 0;
                            irqAsserted = false;
                        }
                    }
                }
                case DMA_STATUS_REG -> {
                    if (transaction.isRead()) {
                        int status = 0;
                        if (busy) {
                            status |= DMA_STAT_BUSY;
                        }
                        if (done) {
                            status |= DMA_STAT_DONE;
                        }
                        transaction.setReadData(status);
                    }
                    if (transaction.isWrite()
                            && (transaction.writeData() & DMA_STAT_DONE) != 0) {
                        done = false;
                        irqAsserted = false;
                    }
                }
                case DMA_BYTES_DONE_REG -> {
                    if (transaction.isRead()) {
                        transaction.setReadData(bytesDone);
                    }
                    if (transaction.isWrite()) {
                        transaction.setError(READ_ONLY_ACCESS_ERROR);
                    }
                }
                default -> transaction.setError(MISALIGNED_ADDRESS_ERROR);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // JTAG UART

    /** JTAG UART: MMIO FIFO slave with keyboard/TTY pins and a platform serial adapter. */
    public static final class JtagUartState implements SocBusSlave {
        private final String name;
        private final int startAddress;
        private final int writeFifoCapacity;
        private final int writeIrqThreshold;
        private final int readFifoCapacity;
        private final int readIrqThreshold;

        private final List<Integer> writeFifo = new ArrayList<>();
        private final List<Integer> readFifo = new ArrayList<>();
        private boolean readIrqEnable;
        private boolean writeIrqEnable;
        private boolean acBit;
        private Value lastReset = Value.UNKNOWN;
        private Value lastClock = Value.UNKNOWN;
        private boolean readEnableOut;
        private boolean clearKeyboardOut;
        private boolean clearTtyOut;
        private int dataOut;
        private boolean writeOut;
        private boolean irqOut;
        private JtagUartAdapter adapter;

        public JtagUartState(String name, int startAddress, int writeFifoCapacity,
                int writeIrqThreshold, int readFifoCapacity, int readIrqThreshold) {
            this.name = name;
            this.startAddress = startAddress;
            this.writeFifoCapacity = writeFifoCapacity;
            this.writeIrqThreshold = writeIrqThreshold;
            this.readFifoCapacity = readFifoCapacity;
            this.readIrqThreshold = readIrqThreshold;
            reset();
        }

        public void setAdapter(JtagUartAdapter adapter) {
            this.adapter = adapter;
        }

        public JtagUartAdapter adapter() {
            return adapter;
        }

        public int writeFifoCapacity() {
            return writeFifoCapacity;
        }

        public int readFifoCapacity() {
            return readFifoCapacity;
        }

        public int writeFifoSize() {
            return writeFifo.size();
        }

        public int readFifoSize() {
            return readFifo.size();
        }

        public boolean writeFifoEmpty() {
            return writeFifo.isEmpty();
        }

        public boolean readFifoEmpty() {
            return readFifo.isEmpty();
        }

        public int writeIrqThreshold() {
            return writeIrqThreshold;
        }

        public int readIrqThreshold() {
            return readIrqThreshold;
        }

        public boolean irqPending() {
            return readIrqPending() || writeIrqPending();
        }

        private boolean readIrqPending() {
            if (!readIrqEnable) {
                return false;
            }
            final int emptySpaces = readFifoCapacity - readFifo.size();
            return emptySpaces <= readIrqThreshold;
        }

        private boolean writeIrqPending() {
            if (!writeIrqEnable) {
                return false;
            }
            return writeFifo.size() <= writeIrqThreshold;
        }

        public void reset() {
            writeFifo.clear();
            readFifo.clear();
            readIrqEnable = false;
            writeIrqEnable = false;
            acBit = false;
        }

        public void writeDataRegister(int value) {
            if (writeFifo.size() >= writeFifoCapacity) {
                return;
            }
            writeFifo.add(value & 0xFF);
        }

        public int readDataRegister() {
            if (readFifo.isEmpty()) {
                return 0;
            }
            int result = readFifo.remove(0) & 0xFF;
            result |= 1 << 15;
            result |= (readFifo.size() & 0xFFFF) << 16;
            return result;
        }

        public void writeControlRegister(int value) {
            readIrqEnable = (value & 1) != 0;
            writeIrqEnable = (value & 2) != 0;
            if ((value & (1 << 10)) != 0) {
                acBit = false;
            }
        }

        public int readControlRegister() {
            int result = 0;
            if (readIrqEnable) {
                result |= 1;
            }
            if (writeIrqEnable) {
                result |= 2;
            }
            if (readIrqPending()) {
                result |= 1 << 8;
            }
            if (writeIrqPending()) {
                result |= 1 << 9;
            }
            if (acBit) {
                result |= 1 << 10;
            }
            final int available = writeFifoCapacity - writeFifo.size();
            result |= (available & 0xFFFF) << 16;
            return result;
        }

        public void pushReadByte(int value) {
            if (readFifo.size() < readFifoCapacity) {
                readFifo.add(value & 0xFF);
            }
        }

        public void attach(SocComponents.SocBusState bus) {
            if (bus != null) {
                bus.registerSlave(this);
            }
        }

        private void setOutputs(boolean readEnable, boolean clearKeyboard, boolean clearTty,
                int data, boolean write, boolean irq) {
            readEnableOut = readEnable;
            clearKeyboardOut = clearKeyboard;
            clearTtyOut = clearTty;
            dataOut = data & 0x7F;
            writeOut = write;
            irqOut = irq;
        }

        public Map<String, Value> evaluate(Map<String, Value> inputs) {
            final Value reset = scalar(inputs.get("reset"));
            final Value clock = scalar(inputs.get("clock"));
            final Value available = scalar(inputs.get("available"));
            final Value dataIn = inputs.get("dataIn");
            final boolean doReset = lastReset == Value.FALSE && reset == Value.TRUE;
            final boolean endReset = lastReset == Value.UNKNOWN
                    || (lastReset == Value.TRUE && reset == Value.FALSE);
            lastReset = reset;
            if (doReset) {
                setOutputs(false, true, true, 0, false, false);
                reset();
                if (adapter != null) {
                    adapter.clearKeyboard();
                    adapter.clearTty();
                }
            }
            if (endReset) {
                setOutputs(false, false, false, 0, false, false);
            }
            if (!Value.TRUE.equals(reset)) {
                if (lastClock == Value.FALSE && clock == Value.TRUE) {
                    if (writeFifoEmpty()) {
                        writeOut = false;
                    } else {
                        final int value = writeFifo.remove(0);
                        acBit = true;
                        writeOut = true;
                        dataOut = value & 0x7F;
                        if (adapter != null) {
                            adapter.ttyWrite(value);
                        }
                    }
                    boolean pushed = false;
                    if (Value.TRUE.equals(available) && !readEnableOut) {
                        acBit = true;
                        pushReadByte((int) toLong(dataIn));
                        readEnableOut = true;
                        pushed = true;
                    }
                    if (!pushed && adapter != null && !readEnableOut) {
                        final int hostByte = adapter.pollKeyboardByte();
                        if (hostByte >= 0) {
                            acBit = true;
                            pushReadByte(hostByte);
                            readEnableOut = true;
                        } else {
                            readEnableOut = false;
                        }
                    } else if (!pushed) {
                        readEnableOut = false;
                    }
                    irqOut = irqPending();
                }
                lastClock = clock;
            } else {
                lastClock = clock;
            }
            final var out = new LinkedHashMap<String, Value>();
            out.put("readEnable", readEnableOut ? Value.TRUE : Value.FALSE);
            out.put("clearKeyboard", clearKeyboardOut ? Value.TRUE : Value.FALSE);
            out.put("dataOut", Value.known(7, dataOut));
            out.put("write", writeOut ? Value.TRUE : Value.FALSE);
            out.put("clearTty", clearTtyOut ? Value.TRUE : Value.FALSE);
            out.put("irq", irqOut ? Value.TRUE : Value.FALSE);
            return out;
        }

        @Override
        public String name() {
            return name;
        }

        @Override
        public int startAddress() {
            return startAddress;
        }

        @Override
        public int memorySize() {
            return JTAG_REGION_SIZE;
        }

        @Override
        public void handle(Transaction transaction) {
            if (!canHandle(transaction)) {
                return;
            }
            transaction.setResponder(name);
            if (transaction.access() != WORD_ACCESS) {
                transaction.setError(ACCESS_TYPE_NOT_SUPPORTED_ERROR);
                return;
            }
            final int offset = (int) (Integer.toUnsignedLong(transaction.address())
                    - Integer.toUnsignedLong(startAddress));
            if (offset == JTAG_DATA_REG) {
                if (transaction.isRead()) {
                    transaction.setReadData(readDataRegister());
                }
                if (transaction.isWrite()) {
                    writeDataRegister(transaction.writeData());
                }
            } else if (offset == JTAG_CONTROL_REG) {
                if (transaction.isRead()) {
                    transaction.setReadData(readControlRegister());
                }
                if (transaction.isWrite()) {
                    writeControlRegister(transaction.writeData());
                }
            } else {
                transaction.setError(MISALIGNED_ADDRESS_ERROR);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // RISC-V RV32IM processor

    /** RV32IM processor model executing one instruction on each rising clock edge. */
    public static final class Rv32imState {
        private final String name;
        private final int resetVector;
        private final int irqWidth;
        private final int plicBaseAddress;

        private final int[] regs = new int[32];
        private final int[] csr = new int[4096];
        private int pc;
        private int irqLines;
        private boolean externalIrqPending;
        private boolean halted;
        private String lastError;
        private int lastInstruction;
        private Value lastClock = Value.UNKNOWN;
        private SocComponents.SocBusState bus;
        private final List<String> trace = new ArrayList<>();

        public Rv32imState(String name, int resetVector, int irqWidth, int plicBaseAddress) {
            this.name = name;
            this.resetVector = resetVector;
            this.irqWidth = Math.max(0, Math.min(32, irqWidth));
            this.plicBaseAddress = plicBaseAddress;
            reset();
        }

        public int resetVector() {
            return resetVector;
        }

        public int irqWidth() {
            return irqWidth;
        }

        public int plicBaseAddress() {
            return plicBaseAddress;
        }

        public void reset() {
            Arrays.fill(regs, 0);
            Arrays.fill(csr, 0);
            csr[0x301] = 0x40001100; // misa: RV32IM
            pc = resetVector;
            halted = false;
            lastError = null;
            lastInstruction = 0;
            trace.clear();
        }

        public void syncClock(Value clock) {
            lastClock = clock == null ? Value.UNKNOWN : clock;
        }

        public void setClock(Value clock) {
            final Value current = clock == null ? Value.UNKNOWN : clock;
            if (lastClock == Value.FALSE && current == Value.TRUE) {
                executeOne();
            }
            lastClock = current;
        }

        public void attach(SocComponents.SocBusState bus) {
            this.bus = bus;
        }

        public SocComponents.SocBusState bus() {
            return bus;
        }

        public void setIrqLines(int value) {
            irqLines = value;
        }

        public int irqLines() {
            return irqLines;
        }

        public void setExternalIrqPending(boolean value) {
            externalIrqPending = value;
        }

        public boolean externalIrqPending() {
            return externalIrqPending;
        }

        public int reg(int index) {
            return index == 0 || index < 0 || index > 31 ? 0 : regs[index];
        }

        public void setReg(int index, int value) {
            if (index > 0 && index < 32) {
                regs[index] = value;
            }
        }

        public int[] registers() {
            return regs.clone();
        }

        public int pc() {
            return pc;
        }

        public void setPc(int value) {
            pc = value;
        }

        public int csr(int address) {
            return address >= 0 && address < csr.length ? csr[address] : 0;
        }

        public void setCsr(int address, int value) {
            if (address >= 0 && address < csr.length) {
                csr[address] = value;
            }
        }

        public int mstatus() {
            return csr[0x300];
        }

        public int mie() {
            return csr[0x304];
        }

        public int mtvec() {
            return csr[0x305];
        }

        public int mepc() {
            return csr[0x341];
        }

        public int mcause() {
            return csr[0x342];
        }

        public int mtval() {
            return csr[0x343];
        }

        public boolean halted() {
            return halted;
        }

        public String lastError() {
            return lastError;
        }

        public int lastInstruction() {
            return lastInstruction;
        }

        public List<String> trace() {
            return List.copyOf(trace);
        }

        private void error(String message) {
            lastError = message;
            halted = true;
        }

        private void addTrace(int address, int instruction) {
            if (trace.size() >= 1024) {
                trace.remove(0);
            }
            trace.add(String.format(Locale.ROOT, "%08X: %08X", address, instruction));
        }

        private void trap(int cause, int tval) {
            csr[0x341] = pc;
            csr[0x342] = cause;
            csr[0x343] = tval;
            final int mieBit = (csr[0x300] >>> 3) & 1;
            csr[0x300] = (csr[0x300] & ~0x88) | (mieBit << 7);
            pc = csr[0x305] & ~3;
        }

        private boolean takeInterrupt() {
            final boolean pending = externalIrqPending || irqLines != 0;
            if (pending && (csr[0x300] & 0x8) != 0 && (csr[0x304] & 0x800) != 0) {
                trap(0x8000000B, 0);
                return true;
            }
            return false;
        }

        public void step() {
            executeOne();
        }

        private void executeOne() {
            if (halted) {
                return;
            }
            if (bus == null) {
                error("No SoC bus connected");
                return;
            }
            if (takeInterrupt()) {
                // Continue at the trap handler in the same step.
            }
            final var fetch = new Transaction(READ_TRANSACTION, pc, 0, WORD_ACCESS, name);
            bus.transact(fetch);
            final int instruction = fetch.readData();
            lastInstruction = instruction;
            if (fetch.hasError()) {
                error("Instruction fetch failed: " + fetch.errorMessage());
                return;
            }
            final int oldPc = pc;
            addTrace(oldPc, instruction);
            try {
                final int nextPc = executeInstruction(instruction, oldPc);
                pc = nextPc;
            } catch (IllegalInstruction exception) {
                error(exception.getMessage());
            } catch (BusFault exception) {
                error(exception.getMessage());
            }
        }

        private static final class IllegalInstruction extends RuntimeException {
            private static final long serialVersionUID = 1L;

            IllegalInstruction(String message) {
                super(message);
            }
        }

        private static final class BusFault extends RuntimeException {
            private static final long serialVersionUID = 1L;

            BusFault(String message) {
                super(message);
            }
        }

        private int executeInstruction(int instruction, int oldPc) {
            final int opcode = instruction & 0x7F;
            final int rd = (instruction >>> 7) & 0x1F;
            final int funct3 = (instruction >>> 12) & 7;
            final int rs1 = (instruction >>> 15) & 0x1F;
            final int rs2 = (instruction >>> 20) & 0x1F;
            final int funct7 = (instruction >>> 25) & 0x7F;
            final int nextPc = oldPc + 4;
            switch (opcode) {
                case 0x37 -> { // LUI
                    writeReg(rd, instruction & 0xFFFFF000);
                    return nextPc;
                }
                case 0x17 -> { // AUIPC
                    writeReg(rd, oldPc + (instruction & 0xFFFFF000));
                    return nextPc;
                }
                case 0x6F -> { // JAL
                    final int immediate = decodeJ(instruction);
                    writeReg(rd, nextPc);
                    return oldPc + immediate;
                }
                case 0x67 -> { // JALR
                    if (funct3 != 0) {
                        throw new IllegalInstruction("Illegal JALR function");
                    }
                    final int immediate = decodeI(instruction);
                    final int target = (reg(rs1) + immediate) & ~1;
                    writeReg(rd, nextPc);
                    return target;
                }
                case 0x63 -> { // BRANCH
                    final int a = reg(rs1);
                    final int b = reg(rs2);
                    final boolean take = switch (funct3) {
                        case 0 -> a == b;
                        case 1 -> a != b;
                        case 4 -> a < b;
                        case 5 -> a >= b;
                        case 6 -> Integer.compareUnsigned(a, b) < 0;
                        case 7 -> Integer.compareUnsigned(a, b) >= 0;
                        default -> throw new IllegalInstruction("Illegal branch function");
                    };
                    return take ? oldPc + decodeB(instruction) : nextPc;
                }
                case 0x03 -> { // LOAD
                    final int address = reg(rs1) + decodeI(instruction);
                    final int access;
                    final String name;
                    switch (funct3) {
                        case 0 -> { access = BYTE_ACCESS; name = "lb"; }
                        case 1 -> { access = HALF_WORD_ACCESS; name = "lh"; }
                        case 2 -> { access = WORD_ACCESS; name = "lw"; }
                        case 4 -> { access = BYTE_ACCESS; name = "lbu"; }
                        case 5 -> { access = HALF_WORD_ACCESS; name = "lhu"; }
                        default -> throw new IllegalInstruction("Illegal load function");
                    }
                    final int data = readBus(address, access, name);
                    final int value = switch (funct3) {
                        case 0 -> (byte) data;
                        case 1 -> (short) data;
                        case 2 -> data;
                        case 4 -> data & 0xFF;
                        default -> data & 0xFFFF;
                    };
                    writeReg(rd, value);
                    return nextPc;
                }
                case 0x23 -> { // STORE
                    final int address = reg(rs1) + decodeS(instruction);
                    final int data = reg(rs2);
                    final int access;
                    final String name;
                    switch (funct3) {
                        case 0 -> { access = BYTE_ACCESS; name = "sb"; }
                        case 1 -> { access = HALF_WORD_ACCESS; name = "sh"; }
                        case 2 -> { access = WORD_ACCESS; name = "sw"; }
                        default -> throw new IllegalInstruction("Illegal store function");
                    }
                    writeBus(address, data, access, name);
                    return nextPc;
                }
                case 0x13 -> { // OP-IMM
                    final int a = reg(rs1);
                    final int immediate = decodeI(instruction);
                    final int result = switch (funct3) {
                        case 0 -> a + immediate;
                        case 1 -> {
                            if (funct7 != 0) {
                                throw new IllegalInstruction("Illegal SLLI encoding");
                            }
                            yield a << (rs2);
                        }
                        case 2 -> a < immediate ? 1 : 0;
                        case 3 -> Integer.compareUnsigned(a, immediate) < 0 ? 1 : 0;
                        case 4 -> a ^ immediate;
                        case 5 -> {
                            if (funct7 == 0) {
                                yield a >>> rs2;
                            }
                            if (funct7 == 0x20) {
                                yield a >> rs2;
                            }
                            throw new IllegalInstruction("Illegal shift encoding");
                        }
                        case 6 -> a | immediate;
                        case 7 -> a & immediate;
                        default -> throw new IllegalInstruction("Illegal OP-IMM function");
                    };
                    writeReg(rd, result);
                    return nextPc;
                }
                case 0x33 -> { // OP
                    final int a = reg(rs1);
                    final int b = reg(rs2);
                    if (funct7 == 1) {
                        writeReg(rd, executeMultiplyDivide(funct3, a, b));
                        return nextPc;
                    }
                    if (funct7 != 0 && !(funct7 == 0x20 && (funct3 == 0 || funct3 == 5))) {
                        throw new IllegalInstruction("Illegal OP encoding");
                    }
                    final int result = switch (funct3) {
                        case 0 -> funct7 == 0x20 ? a - b : a + b;
                        case 1 -> a << (b & 0x1F);
                        case 2 -> a < b ? 1 : 0;
                        case 3 -> Integer.compareUnsigned(a, b) < 0 ? 1 : 0;
                        case 4 -> a ^ b;
                        case 5 -> funct7 == 0x20 ? a >> (b & 0x1F) : a >>> (b & 0x1F);
                        case 6 -> a | b;
                        case 7 -> a & b;
                        default -> throw new IllegalInstruction("Illegal OP function");
                    };
                    writeReg(rd, result);
                    return nextPc;
                }
                case 0x0F -> { // FENCE / FENCE.I
                    return nextPc;
                }
                case 0x73 -> { // SYSTEM
                    if (funct3 == 0) {
                        if (instruction == 0x00000073) { // ECALL
                            trap(11, 0);
                            return pc;
                        }
                        if (instruction == 0x00100073) { // EBREAK
                            trap(3, 0);
                            return pc;
                        }
                        if (instruction == 0x30200073) { // MRET
                            final int mpie = (csr[0x300] >>> 7) & 1;
                            csr[0x300] = (csr[0x300] & ~0x88) | (mpie << 3) | 0x80;
                            return csr[0x341];
                        }
                        if (instruction == 0x10500073) { // WFI
                            return nextPc;
                        }
                        throw new IllegalInstruction("Illegal SYSTEM instruction");
                    }
                    return executeCsr(instruction, rd, funct3, rs1, nextPc);
                }
                default -> throw new IllegalInstruction(
                        String.format(Locale.ROOT, "Illegal instruction 0x%08X", instruction));
            }
        }

        private int executeCsr(int instruction, int rd, int funct3, int rs1, int nextPc) {
            final int address = (instruction >>> 20) & 0xFFF;
            final boolean immediate = (funct3 & 4) != 0;
            final int source = immediate ? rs1 : reg(rs1);
            final int old = csr(address);
            final int result;
            switch (funct3 & 3) {
                case 1 -> result = source; // CSRRW / CSRRWI
                case 2 -> result = old | source; // CSRRS / CSRRSI
                case 3 -> result = old & ~source; // CSRRC / CSRRCI
                default -> throw new IllegalInstruction("Illegal CSR function");
            }
            if ((funct3 & 3) == 1 || (!immediate ? rs1 != 0 : source != 0)) {
                if (address != 0xF14 && address != 0x301) {
                    csr(address, result);
                }
            }
            writeReg(rd, old);
            return nextPc;
        }

        private void csr(int address, int value) {
            if (address >= 0 && address < csr.length) {
                csr[address] = value;
            }
        }

        private int executeMultiplyDivide(int funct3, int a, int b) {
            switch (funct3) {
                case 0:
                    return a * b;
                case 1:
                    return (int) (((long) a * (long) b) >> 32);
                case 2:
                    return (int) (((long) a * (b & 0xFFFFFFFFL)) >> 32);
                case 3:
                    return (int) (((a & 0xFFFFFFFFL) * (b & 0xFFFFFFFFL)) >>> 32);
                case 4:
                    if (b == 0) {
                        return -1;
                    }
                    if (a == Integer.MIN_VALUE && b == -1) {
                        return Integer.MIN_VALUE;
                    }
                    return a / b;
                case 5:
                    if (b == 0) {
                        return -1;
                    }
                    return Integer.divideUnsigned(a, b);
                case 6:
                    if (b == 0) {
                        return a;
                    }
                    if (a == Integer.MIN_VALUE && b == -1) {
                        return 0;
                    }
                    return a % b;
                case 7:
                    if (b == 0) {
                        return a;
                    }
                    return Integer.remainderUnsigned(a, b);
                default:
                    throw new IllegalInstruction("Illegal M-extension function");
            }
        }

        private void writeReg(int index, int value) {
            if (index > 0 && index < 32) {
                regs[index] = value;
            }
        }

        private int readBus(int address, int access, String op) {
            if (bus == null) {
                throw new BusFault("No SoC bus connected");
            }
            final var transaction = new Transaction(READ_TRANSACTION, address, 0, access, name);
            bus.transact(transaction);
            if (transaction.hasError()) {
                throw new BusFault(op + " at 0x" + Integer.toHexString(address) + " failed: "
                        + transaction.errorMessage());
            }
            return transaction.readData();
        }

        private void writeBus(int address, int value, int access, String op) {
            if (bus == null) {
                throw new BusFault("No SoC bus connected");
            }
            final var transaction = new Transaction(WRITE_TRANSACTION, address, value, access, name);
            bus.transact(transaction);
            if (transaction.hasError()) {
                throw new BusFault(op + " at 0x" + Integer.toHexString(address) + " failed: "
                        + transaction.errorMessage());
            }
        }

        private static int signExtend(int value, int bits) {
            final int shift = 32 - bits;
            return (value << shift) >> shift;
        }

        private static int decodeI(int instruction) {
            return signExtend(instruction >>> 20, 12);
        }

        private static int decodeS(int instruction) {
            final int value = ((instruction >>> 25) << 5) | ((instruction >>> 7) & 0x1F);
            return signExtend(value, 12);
        }

        private static int decodeB(int instruction) {
            final int value = (((instruction >>> 31) & 1) << 12)
                    | (((instruction >>> 7) & 1) << 11)
                    | (((instruction >>> 25) & 0x3F) << 5)
                    | (((instruction >>> 8) & 0xF) << 1);
            return signExtend(value, 13);
        }

        private static int decodeJ(int instruction) {
            final int value = (((instruction >>> 31) & 1) << 20)
                    | (((instruction >>> 12) & 0xFF) << 12)
                    | (((instruction >>> 20) & 1) << 11)
                    | (((instruction >>> 21) & 0x3FF) << 1);
            return signExtend(value, 21);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Nios2s processor

    /** Nios2s processor model with base instructions and the custom-instruction pin interface. */
    public static final class Nios2State {
        public static final int PIN_CLOCK = 0;
        public static final int PIN_RESET = 1;
        public static final int PIN_DATAA = 2;
        public static final int PIN_DATAB = 3;
        public static final int PIN_START = 4;
        public static final int PIN_N = 5;
        public static final int PIN_A = 6;
        public static final int PIN_READRA = 7;
        public static final int PIN_B = 8;
        public static final int PIN_READRB = 9;
        public static final int PIN_C = 10;
        public static final int PIN_WRITERC = 11;
        public static final int PIN_RESULT = 12;
        public static final int PIN_DONE = 13;
        public static final int PIN_IRQ_START = 14;

        private static final int STATUS_RSIE = 1 << 23;
        private static final int STATUS_PIE = 1;
        public static final String[] REGISTER_NAMES = {
            "zero", "at", "r2", "r3", "r4", "r5", "r6", "r7",
            "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
            "r16", "r17", "r18", "r19", "r20", "r21", "r22", "r23",
            "et", "bt", "gp", "sp", "fp", "ea", "sstat", "ra"
        };

        private final String name;
        private final int resetVector;
        private final int exceptionVector;
        private final int breakVector;
        private final int irqWidth;

        private final int[] regs = new int[32];
        private int pc;
        private int status;
        private int estatus;
        private int bstatus;
        private int ienable;
        private int ipending;
        private boolean halted;
        private String lastError;
        private int lastInstruction;
        private Value lastClock = Value.UNKNOWN;
        private SocComponents.SocBusState bus;
        private final List<String> trace = new ArrayList<>();

        private boolean waitingCustom;
        private int customN;
        private int customDataA;
        private int customDataB;
        private int customA;
        private int customB;
        private int customC;
        private boolean customReadRa;
        private boolean customReadRb;
        private boolean customWriteRc;
        private boolean customStart;
        private Value customDoneInput = Value.UNKNOWN;
        private Value customResultInput = Value.UNKNOWN;

        public Nios2State(String name, int resetVector, int exceptionVector, int breakVector,
                int irqWidth) {
            this.name = name;
            this.resetVector = resetVector;
            this.exceptionVector = exceptionVector;
            this.breakVector = breakVector;
            this.irqWidth = Math.max(0, Math.min(32, irqWidth));
            reset();
        }

        public int resetVector() {
            return resetVector;
        }

        public int exceptionVector() {
            return exceptionVector;
        }

        public int breakVector() {
            return breakVector;
        }

        public int irqWidth() {
            return irqWidth;
        }

        public void reset() {
            Arrays.fill(regs, 0);
            pc = resetVector;
            status = STATUS_RSIE;
            estatus = 0;
            bstatus = 0;
            ienable = 0;
            ipending = 0;
            halted = false;
            lastError = null;
            lastInstruction = 0;
            waitingCustom = false;
            customStart = false;
            customDataA = 0;
            customDataB = 0;
            customN = 0;
            customA = 0;
            customB = 0;
            customC = 0;
            customReadRa = false;
            customReadRb = false;
            customWriteRc = false;
            trace.clear();
        }

        public void syncClock(Value clock) {
            lastClock = clock == null ? Value.UNKNOWN : clock;
        }

        public void setClock(Value clock) {
            final Value current = clock == null ? Value.UNKNOWN : clock;
            if (lastClock == Value.FALSE && current == Value.TRUE) {
                executeOne();
            }
            lastClock = current;
        }

        public void attach(SocComponents.SocBusState bus) {
            this.bus = bus;
        }

        public SocComponents.SocBusState bus() {
            return bus;
        }

        public void setCustomInputs(Value done, Value result) {
            customDoneInput = done == null ? Value.UNKNOWN : done;
            customResultInput = result == null ? Value.UNKNOWN : result;
        }

        public void setIrqLines(int value) {
            ipending = value;
        }

        public int reg(int index) {
            return index == 0 || index < 0 || index > 31 ? 0 : regs[index];
        }

        public void setReg(int index, int value) {
            if (index > 0 && index < 32) {
                regs[index] = value;
            }
        }

        public int[] registers() {
            return regs.clone();
        }

        public int pc() {
            return pc;
        }

        public void setPc(int value) {
            pc = value;
        }

        public int status() {
            return status;
        }

        public int estatus() {
            return estatus;
        }

        public int bstatus() {
            return bstatus;
        }

        public int ienable() {
            return ienable;
        }

        public int ipending() {
            return ipending;
        }

        public int controlRegister(int index) {
            return switch (index) {
                case 0 -> status;
                case 1 -> estatus;
                case 2 -> bstatus;
                case 3 -> ienable;
                case 4 -> ipending;
                default -> 0;
            };
        }

        public void setControlRegister(int index, int value) {
            switch (index) {
                case 0 -> status = (value & STATUS_PIE) | STATUS_RSIE;
                case 1 -> estatus = value;
                case 2 -> bstatus = value;
                case 3 -> ienable = value;
                default -> {
                }
            }
        }

        public boolean halted() {
            return halted;
        }

        public String lastError() {
            return lastError;
        }

        public int lastInstruction() {
            return lastInstruction;
        }

        public List<String> trace() {
            return List.copyOf(trace);
        }

        public boolean waitingCustom() {
            return waitingCustom;
        }

        public int customDataA() {
            return customDataA;
        }

        public int customDataB() {
            return customDataB;
        }

        public int customN() {
            return customN;
        }

        public int customA() {
            return customA;
        }

        public int customB() {
            return customB;
        }

        public int customC() {
            return customC;
        }

        public boolean customReadRa() {
            return customReadRa;
        }

        public boolean customReadRb() {
            return customReadRb;
        }

        public boolean customWriteRc() {
            return customWriteRc;
        }

        public boolean customStart() {
            return customStart;
        }

        private void error(String message) {
            lastError = message;
            halted = true;
        }

        private void addTrace(int address, int instruction) {
            if (trace.size() >= 1024) {
                trace.remove(0);
            }
            trace.add(String.format(Locale.ROOT, "%08X: %08X", address, instruction));
        }

        private void writeReg(int index, int value) {
            if (index > 0 && index < 32) {
                regs[index] = value;
            }
        }

        public void step() {
            executeOne();
        }

        private void executeOne() {
            if (halted) {
                return;
            }
            if (bus == null) {
                error("No SoC bus connected");
                return;
            }
            if (waitingCustom) {
                customStart = false;
                if (Value.TRUE.equals(customDoneInput)) {
                    waitingCustom = false;
                    if (!customWriteRc) {
                        final int result = customResultInput != null
                                && customResultInput.isFullyDefined()
                                ? (int) toLong(customResultInput) : 0;
                        writeReg(customC, result);
                    }
                } else if (Value.FALSE.equals(customDoneInput)) {
                    return;
                } else {
                    error("Custom instruction DONE pin is undefined");
                    return;
                }
            }
            if ((status & STATUS_PIE) != 0 && (ienable & ipending) != 0) {
                writeReg(29, pc);
                estatus = status;
                status &= ~STATUS_PIE;
                pc = exceptionVector;
            }
            final var fetch = new Transaction(READ_TRANSACTION, pc, 0, WORD_ACCESS, name);
            bus.transact(fetch);
            final int instruction = fetch.readData();
            lastInstruction = instruction;
            if (fetch.hasError()) {
                error("Instruction fetch failed: " + fetch.errorMessage());
                return;
            }
            final int oldPc = pc;
            addTrace(oldPc, instruction);
            try {
                final int nextPc = executeInstruction(instruction, oldPc);
                pc = nextPc;
            } catch (IllegalInstruction exception) {
                error(exception.getMessage());
            } catch (BusFault exception) {
                error(exception.getMessage());
            }
        }

        private static final class IllegalInstruction extends RuntimeException {
            private static final long serialVersionUID = 1L;

            IllegalInstruction(String message) {
                super(message);
            }
        }

        private static final class BusFault extends RuntimeException {
            private static final long serialVersionUID = 1L;

            BusFault(String message) {
                super(message);
            }
        }

        private int executeInstruction(int instruction, int oldPc) {
            final int opcode = instruction & 0x3F;
            final int regA = (instruction >>> 27) & 0x1F;
            final int regB = (instruction >>> 22) & 0x1F;
            final int regC = (instruction >>> 17) & 0x1F;
            final int imm16 = (instruction >>> 6) & 0xFFFF;
            final int simm16 = (short) imm16;
            final int nextPc = oldPc + 4;
            switch (opcode) {
                case 0x00 -> { // CALL
                    final int imm26 = (instruction >>> 6) & 0x03FFFFFF;
                    writeReg(31, nextPc);
                    return imm26 << 2;
                }
                case 0x01 -> { // JMPI
                    final int imm26 = (instruction >>> 6) & 0x03FFFFFF;
                    return imm26 << 2;
                }
                case 0x06 -> { // BR
                    return nextPc + simm16;
                }
                case 0x0E -> { // BGE
                    return reg(regA) >= reg(regB) ? nextPc + simm16 : nextPc;
                }
                case 0x2E -> { // BGEU
                    return Integer.compareUnsigned(reg(regA), reg(regB)) >= 0
                            ? nextPc + simm16 : nextPc;
                }
                case 0x16 -> { // BLT
                    return reg(regA) < reg(regB) ? nextPc + simm16 : nextPc;
                }
                case 0x36 -> { // BLTU
                    return Integer.compareUnsigned(reg(regA), reg(regB)) < 0
                            ? nextPc + simm16 : nextPc;
                }
                case 0x26 -> { // BEQ
                    return reg(regA) == reg(regB) ? nextPc + simm16 : nextPc;
                }
                case 0x1E -> { // BNE
                    return reg(regA) != reg(regB) ? nextPc + simm16 : nextPc;
                }
                case 0x04 -> { // ADDI
                    writeReg(regB, reg(regA) + simm16);
                    return nextPc;
                }
                case 0x0C -> { // ANDI
                    writeReg(regB, reg(regA) & imm16);
                    return nextPc;
                }
                case 0x14 -> { // ORI
                    writeReg(regB, reg(regA) | imm16);
                    return nextPc;
                }
                case 0x1C -> { // XORI
                    writeReg(regB, reg(regA) ^ imm16);
                    return nextPc;
                }
                case 0x2C -> { // ANDHI
                    writeReg(regB, reg(regA) & (imm16 << 16));
                    return nextPc;
                }
                case 0x34 -> { // ORHI
                    writeReg(regB, reg(regA) | (imm16 << 16));
                    return nextPc;
                }
                case 0x3C -> { // XORHI
                    writeReg(regB, reg(regA) ^ (imm16 << 16));
                    return nextPc;
                }
                case 0x24 -> { // MULI (low 32 bits)
                    writeReg(regB, reg(regA) * simm16);
                    return nextPc;
                }
                case 0x17, 0x0F, 0x0B, 0x07, 0x03,
                        0x37, 0x2F, 0x2B, 0x27, 0x23 -> { // loads
                    return executeLoad(opcode, regA, regB, simm16, nextPc);
                }
                case 0x15, 0x0D, 0x05, 0x35, 0x2D, 0x25 -> { // stores
                    executeStore(opcode, regA, regB, simm16);
                    return nextPc;
                }
                case 0x20 -> { // CMPEQI
                    writeReg(regB, reg(regA) == simm16 ? 1 : 0);
                    return nextPc;
                }
                case 0x18 -> { // CMPNEI
                    writeReg(regB, reg(regA) != simm16 ? 1 : 0);
                    return nextPc;
                }
                case 0x08 -> { // CMPGEI
                    writeReg(regB, reg(regA) >= simm16 ? 1 : 0);
                    return nextPc;
                }
                case 0x28 -> { // CMPGEUI
                    writeReg(regB, Integer.compareUnsigned(reg(regA), imm16) >= 0 ? 1 : 0);
                    return nextPc;
                }
                case 0x10 -> { // CMPLTI
                    writeReg(regB, reg(regA) < simm16 ? 1 : 0);
                    return nextPc;
                }
                case 0x30 -> { // CMPLTUI
                    writeReg(regB, Integer.compareUnsigned(reg(regA), imm16) < 0 ? 1 : 0);
                    return nextPc;
                }
                case 0x3B, 0x1B, 0x33, 0x13 -> { // FLUSHD/FLUSHDA/INITD/INITDA
                    return nextPc;
                }
                case 0x32 -> { // CUSTOM
                    return executeCustom(instruction, regA, regB, regC, nextPc);
                }
                case 0x3A -> { // R-type
                    return executeRType(instruction, regA, regB, regC, oldPc, nextPc);
                }
                default -> throw new IllegalInstruction(
                        String.format(Locale.ROOT, "Illegal Nios2 instruction 0x%08X",
                                instruction));
            }
        }

        private int executeLoad(int opcode, int baseReg, int destReg, int offset, int nextPc) {
            final boolean io = switch (opcode) {
                case 0x37, 0x2F, 0x2B, 0x27, 0x23 -> true;
                default -> false;
            };
            final int access;
            final int kind;
            switch (opcode) {
                case 0x17, 0x37 -> { access = WORD_ACCESS; kind = 2; }
                case 0x0F, 0x2F -> { access = HALF_WORD_ACCESS; kind = 1; }
                case 0x0B, 0x2B -> { access = HALF_WORD_ACCESS; kind = 3; }
                case 0x07, 0x27 -> { access = BYTE_ACCESS; kind = 0; }
                default -> { access = BYTE_ACCESS; kind = 4; }
            }
            final int address = reg(baseReg) + offset;
            final var transaction = new Transaction(READ_TRANSACTION, address, 0, access, name);
            if (bus == null) {
                throw new BusFault("No SoC bus connected");
            }
            bus.transact(transaction);
            if (transaction.hasError()) {
                throw new BusFault((io ? "ldio" : "ld") + " at 0x"
                        + Integer.toHexString(address) + " failed: "
                        + transaction.errorMessage());
            }
            final int raw = transaction.readData();
            final int value = switch (kind) {
                case 0 -> (byte) raw;
                case 1 -> (short) raw;
                case 2 -> raw;
                case 3 -> raw & 0xFFFF;
                default -> raw & 0xFF;
            };
            writeReg(destReg, value);
            return nextPc;
        }

        private void executeStore(int opcode, int baseReg, int srcReg, int offset) {
            final int access;
            switch (opcode) {
                case 0x15, 0x35 -> access = WORD_ACCESS;
                case 0x0D, 0x2D -> access = HALF_WORD_ACCESS;
                default -> access = BYTE_ACCESS;
            }
            final int address = reg(baseReg) + offset;
            if (bus == null) {
                throw new BusFault("No SoC bus connected");
            }
            final var transaction = new Transaction(WRITE_TRANSACTION, address,
                    reg(srcReg), access, name);
            bus.transact(transaction);
            if (transaction.hasError()) {
                throw new BusFault("st at 0x" + Integer.toHexString(address) + " failed: "
                        + transaction.errorMessage());
            }
        }

        private int executeCustom(int instruction, int regA, int regB, int regC, int nextPc) {
            final int opx = (instruction >>> 6) & 0x7FF;
            customN = opx & 0xFF;
            customWriteRc = (opx & (1 << 8)) != 0;
            customReadRb = (opx & (1 << 9)) != 0;
            customReadRa = (opx & (1 << 10)) != 0;
            customA = regA;
            customB = regB;
            customC = regC;
            customDataA = reg(regA);
            customDataB = reg(regB);
            customStart = true;
            waitingCustom = true;
            return nextPc;
        }

        private int executeRType(int instruction, int ra, int rb, int rc, int oldPc,
                int nextPc) {
            final int opxCode = (instruction >>> 11) & 0x3F;
            final int opxImm = (instruction >>> 6) & 0x1F;
            final int valueA = reg(ra);
            final int valueB = reg(rb);
            switch (opxCode) {
                case 0x0E -> { writeReg(rc, valueA & valueB); return nextPc; }
                case 0x16 -> { writeReg(rc, valueA | valueB); return nextPc; }
                case 0x1E -> { writeReg(rc, valueA ^ valueB); return nextPc; }
                case 0x06 -> { writeReg(rc, ~(valueA | valueB)); return nextPc; }
                case 0x31 -> { writeReg(rc, valueA + valueB); return nextPc; }
                case 0x39 -> { writeReg(rc, valueA - valueB); return nextPc; }
                case 0x27 -> { writeReg(rc, valueA * valueB); return nextPc; }
                case 0x25 -> {
                    writeReg(rc, valueB == 0 ? 0 : valueA / valueB);
                    return nextPc;
                }
                case 0x24 -> {
                    writeReg(rc, valueB == 0 ? 0 : Integer.divideUnsigned(valueA, valueB));
                    return nextPc;
                }
                case 0x1F -> {
                    writeReg(rc, (int) (((long) valueA * (long) valueB) >> 32));
                    return nextPc;
                }
                case 0x07 -> {
                    writeReg(rc, (int) (((valueA & 0xFFFFFFFFL)
                            * (valueB & 0xFFFFFFFFL)) >>> 32));
                    return nextPc;
                }
                case 0x17 -> {
                    writeReg(rc, (int) (((long) valueA * (valueB & 0xFFFFFFFFL)) >> 32));
                    return nextPc;
                }
                case 0x03 -> {
                    writeReg(rc, rol(valueA, valueB & 0x1F));
                    return nextPc;
                }
                case 0x0B -> {
                    writeReg(rc, rol(valueA, (32 - (valueB & 0x1F)) & 0x1F));
                    return nextPc;
                }
                case 0x13 -> { writeReg(rc, valueA << (valueB & 0x1F)); return nextPc; }
                case 0x3B -> { writeReg(rc, valueA >> (valueB & 0x1F)); return nextPc; }
                case 0x1B -> { writeReg(rc, valueA >>> (valueB & 0x1F)); return nextPc; }
                case 0x02 -> { writeReg(rc, rol(valueA, opxImm & 0x1F)); return nextPc; }
                case 0x12 -> { writeReg(rc, valueA << (opxImm & 0x1F)); return nextPc; }
                case 0x3A -> { writeReg(rc, valueA >> (opxImm & 0x1F)); return nextPc; }
                case 0x1A -> { writeReg(rc, valueA >>> (opxImm & 0x1F)); return nextPc; }
                case 0x20 -> { writeReg(rc, valueA == valueB ? 1 : 0); return nextPc; }
                case 0x18 -> { writeReg(rc, valueA != valueB ? 1 : 0); return nextPc; }
                case 0x08 -> { writeReg(rc, valueA >= valueB ? 1 : 0); return nextPc; }
                case 0x28 -> {
                    writeReg(rc, Integer.compareUnsigned(valueA, valueB) >= 0 ? 1 : 0);
                    return nextPc;
                }
                case 0x10 -> { writeReg(rc, valueA < valueB ? 1 : 0); return nextPc; }
                case 0x30 -> {
                    writeReg(rc, Integer.compareUnsigned(valueA, valueB) < 0 ? 1 : 0);
                    return nextPc;
                }
                case 0x1D -> { // CALLR
                    writeReg(31, nextPc);
                    return valueA;
                }
                case 0x05 -> { // RET
                    return reg(31);
                }
                case 0x0D -> { // JMP
                    return valueA;
                }
                case 0x2D -> { // TRAP
                    writeReg(29, nextPc);
                    estatus = status;
                    status &= ~STATUS_PIE;
                    return exceptionVector;
                }
                case 0x01 -> { // ERET
                    status = estatus;
                    return reg(29);
                }
                case 0x34 -> { // BREAK
                    bstatus = status;
                    status &= ~STATUS_PIE;
                    writeReg(30, nextPc);
                    return breakVector;
                }
                case 0x09 -> { // BRET
                    status = bstatus;
                    return reg(30);
                }
                case 0x26 -> { // RDCTL
                    writeReg(rc, controlRegister(opxImm));
                    return nextPc;
                }
                case 0x2E -> { // WRCTL
                    setControlRegister(opxImm, valueA);
                    return nextPc;
                }
                case 0x04, 0x29, 0x0C, 0x36 -> {
                    return nextPc; // FLUSHP, INITI, FLUSHI, SYNC
                }
                default -> throw new IllegalInstruction(
                        String.format(Locale.ROOT, "Illegal Nios2 R-type 0x%02X", opxCode));
            }
        }

        private static int rol(int value, int amount) {
            if (amount == 0) {
                return value;
            }
            return (value << amount) | (value >>> (32 - amount));
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Factory

    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        switch (canonicalName(componentName)) {
            case RV32IM:
                return createRv32im(id, attrs);
            case NIOS2:
                return createNios2(id, attrs);
            case SOC_BUS:
                return createSocBus(id, attrs);
            case SOC_MEMORY:
                return createSocMemory(id, attrs);
            case SOC_PIO:
                return createPio(id, attrs);
            case SOC_VGA:
                return createVga(id, attrs);
            case SOC_DMA:
                return createDma(id, attrs);
            case SOC_JTAG_UART:
                return createJtagUart(id, attrs);
            default:
                throw new IllegalArgumentException("Unsupported SoC component: " + componentName);
        }
    }

    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    private static String canonicalName(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        final var key = builder.toString();
        return switch (key) {
            case "riscvims", "riscvimsimulator", "rv32im", "rv32imsimulator",
                    "rv32imriscv", "riscvim" -> RV32IM;
            case "nios2s", "nios2ssimulator", "nios2", "nios2simulator" -> NIOS2;
            case "socbussimulator", "socbus" -> SOC_BUS;
            case "memorysimulator", "socmemory", "socmem" -> SOC_MEMORY;
            case "parallelinputoutputexpander", "parallelinputoutput",
                    "parallelioexpander", "socpio", "pio" -> SOC_PIO;
            case "vgascreen", "socvga", "vga" -> SOC_VGA;
            case "dmaengine", "socdma", "dma" -> SOC_DMA;
            case "jtag", "jtaguart", "socjtag", "socjtaguart" -> SOC_JTAG_UART;
            default -> key;
        };
    }

    private static Definition createRv32im(String id, Map<String, String> attrs) {
        final int resetVector = parseInt(attrs, "resetvector", 0, true);
        final int irqWidth = parseInt(attrs, "irqwidth", 0, false);
        if (irqWidth < 0 || irqWidth > 32) {
            throw new IllegalArgumentException("irqWidth must be 0..32: " + irqWidth);
        }
        final int plicBase = parseInt(attrs, "plicbaseaddress", 0x0C000000, true);
        final var state = new Rv32imState(id, resetVector, irqWidth, plicBase);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("Reset", true, 1, 0, 610));
        ports.add(new PortDef("Clock", true, 1, 0, 630));
        aliases.put("reset", "Reset");
        aliases.put("clock", "Clock");
        aliases.put("clk", "Clock");
        for (var i = 0; i < irqWidth; i++) {
            final var name = "IRQ" + i;
            ports.add(new PortDef(name, true, 1, 0, 10 + i * 10));
            aliases.put("irq" + i, name);
        }
        return makeDefinition(id, "Risc V IM simulator", RV32IM, ports, aliases, attrs, state,
                inputs -> {
                    var irqs = 0;
                    for (var i = 0; i < irqWidth; i++) {
                        if (Value.TRUE.equals(scalar(inputs.get("IRQ" + i)))) {
                            irqs |= 1 << i;
                        }
                    }
                    state.setIrqLines(irqs);
                    final var reset = scalar(inputs.get("Reset"));
                    final var clock = scalar(inputs.get("Clock"));
                    if (Value.TRUE.equals(reset)) {
                        state.reset();
                        state.syncClock(clock);
                    } else {
                        state.setClock(clock);
                    }
                    return Map.of();
                });
    }

    private static Definition createNios2(String id, Map<String, String> attrs) {
        final int resetVector = parseInt(attrs, "resetvector", 0, true);
        final int exceptionVector = parseInt(attrs, "exceptionvector", 0x14, true);
        final int breakVector = parseInt(attrs, "breakvector", 0x30, true);
        final int irqWidth = parseInt(attrs, "irqwidth", 0, false);
        if (irqWidth < 0 || irqWidth > 32) {
            throw new IllegalArgumentException("irqWidth must be 0..32: " + irqWidth);
        }
        final var state = new Nios2State(id, resetVector, exceptionVector, breakVector, irqWidth);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("clock", true, 1, 0, 640));
        ports.add(new PortDef("reset", true, 1, 0, 620));
        ports.add(new PortDef("dataa", false, 32, 30, 0));
        ports.add(new PortDef("datab", false, 32, 80, 0));
        ports.add(new PortDef("start", false, 1, 130, 0));
        ports.add(new PortDef("n", false, 8, 180, 0));
        ports.add(new PortDef("a", false, 5, 230, 0));
        ports.add(new PortDef("readra", false, 1, 280, 0));
        ports.add(new PortDef("b", false, 5, 330, 0));
        ports.add(new PortDef("readrb", false, 1, 380, 0));
        ports.add(new PortDef("c", false, 5, 430, 0));
        ports.add(new PortDef("writerc", false, 1, 480, 0));
        ports.add(new PortDef("result", true, 32, 610, 0));
        ports.add(new PortDef("done", true, 1, 560, 0));
        aliases.put("clk", "clock");
        aliases.put("DATAA", "dataa");
        aliases.put("DATAB", "datab");
        aliases.put("START", "start");
        aliases.put("RESULT", "result");
        aliases.put("DONE", "done");
        for (var i = 0; i < irqWidth; i++) {
            final var name = "IRQ" + i;
            ports.add(new PortDef(name, true, 1, 0, 40 + i * 10));
            aliases.put("irq" + i, name);
        }
        return makeDefinition(id, "Nios2s simulator", NIOS2, ports, aliases, attrs, state,
                inputs -> {
                    var irqs = 0;
                    for (var i = 0; i < irqWidth; i++) {
                        if (Value.TRUE.equals(scalar(inputs.get("IRQ" + i)))) {
                            irqs |= 1 << i;
                        }
                    }
                    state.setCustomInputs(inputs.get("done"), inputs.get("result"));
                    final var reset = scalar(inputs.get("reset"));
                    final var clock = scalar(inputs.get("clock"));
                    if (Value.TRUE.equals(reset)) {
                        state.reset();
                        state.setIrqLines(irqs);
                        state.syncClock(clock);
                    } else {
                        state.setIrqLines(irqs);
                        state.setClock(clock);
                    }
                    final var out = new LinkedHashMap<String, Value>();
                    out.put("dataa", Value.known(32, state.customDataA()));
                    out.put("datab", Value.known(32, state.customDataB()));
                    out.put("start", state.customStart() ? Value.TRUE : Value.FALSE);
                    out.put("n", Value.known(8, state.customN()));
                    out.put("a", Value.known(5, state.customA()));
                    out.put("readra", state.customReadRa() ? Value.TRUE : Value.FALSE);
                    out.put("b", Value.known(5, state.customB()));
                    out.put("readrb", state.customReadRb() ? Value.TRUE : Value.FALSE);
                    out.put("c", Value.known(5, state.customC()));
                    out.put("writerc", state.customWriteRc() ? Value.TRUE : Value.FALSE);
                    return out;
                });
    }

    private static Definition createSocBus(String id, Map<String, String> attrs) {
        final String busId = attr(attrs, "busid",
                attr(attrs, "socbusidentifier", id));
        final var state = new SocBusState(busId);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("Reset", true, 1, 0, 10));
        aliases.put("reset", "Reset");
        return makeDefinition(id, "SoC bus simulator", SOC_BUS, ports, aliases, attrs, state,
                inputs -> {
                    if (Value.TRUE.equals(scalar(inputs.get("Reset")))) {
                        state.reset();
                    }
                    return Map.of();
                });
    }

    private static Definition createSocMemory(String id, Map<String, String> attrs) {
        final int startAddress = parseInt(attrs, "startaddress", 0, true);
        final int sizeWidth = parseInt(attrs, "memsize", 10, false);
        final var state = new SocMemoryState(id, startAddress, sizeWidth);
        return makeDefinition(id, "Memory simulator", SOC_MEMORY, List.of(), Map.of(), attrs,
                state, inputs -> Map.of());
    }

    private static Definition createPio(String id, Map<String, String> attrs) {
        final int startAddress = parseInt(attrs, "startaddress", 0, true);
        final int width = parseInt(attrs, "width", 1, false);
        final String direction = parseChoice(attrs, "direction", "inputonly",
                "inputonly", "outputonly", "inout", "bidir");
        final int outputReset = parseInt(attrs, "outputresetvalue", 0, true);
        final boolean outputBit = parseBool(attrs, "outputbitsetclear", false);
        final boolean syncCapture = parseBool(attrs, "inputssynccapt", false);
        final String captureType = parseChoice(attrs, "capturetype", "rising",
                "rising", "falling", "any");
        final boolean captureBit = parseBool(attrs, "inputscaptbit", false);
        final boolean genIrqAttr = parseBool(attrs, "genirq", false);
        final String irqType = parseChoice(attrs, "irqtype", "level", "level", "edge");
        final var state = new PioState(id, startAddress, width, direction, outputReset,
                outputBit, syncCapture, captureType, captureBit, genIrqAttr, irqType);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("reset", true, 1, 0, 110));
        aliases.put("Reset", "reset");
        if (genIrqAttr) {
            ports.add(new PortDef("irq", false, 1, 20, 0));
            aliases.put("IRQ", "irq");
        }
        if ("inputonly".equals(direction) || "inout".equals(direction)) {
            for (var b = 0; b < width; b++) {
                final var name = "in" + b;
                ports.add(new PortDef(name, true, 1, 370 - b * 10, 120));
                aliases.put("input" + b, name);
                aliases.put("inpin" + b, name);
            }
        }
        if ("outputonly".equals(direction) || "inout".equals(direction)
                || "bidir".equals(direction)) {
            final boolean bidir = "bidir".equals(direction);
            for (var b = 0; b < width; b++) {
                final var name = "out" + b;
                ports.add(new PortDef(name, false, 1, 370 - b * 10, 0, bidir));
                aliases.put("output" + b, name);
                aliases.put("bidir" + b, name);
                aliases.put("pin" + b, name);
            }
        }
        return makeDefinition(id, "Parallel input/output expander", SOC_PIO, ports, aliases,
                attrs, state, inputs -> {
                    final var out = state.evaluate(inputs);
                    return out;
                });
    }

    private static Definition createVga(String id, Map<String, String> attrs) {
        final int startAddress = parseInt(attrs, "startaddress", 0, true);
        final int bufferAddress = parseInt(attrs, "bufferaddress", 0, true);
        final String modeName = attr(attrs, "displaymode", "160x120");
        final int mode = vgaModeIndex(modeName);
        final boolean[] soft = {
            parseBool(attrs, "soft160x120", true),
            parseBool(attrs, "soft320x240", true),
            parseBool(attrs, "soft640x480", true),
            parseBool(attrs, "soft800x600", false),
            parseBool(attrs, "soft1024x768", false)
        };
        final var state = new VgaState(id, startAddress, bufferAddress, mode, soft);
        return makeDefinition(id, "VGA screen", SOC_VGA, List.of(), Map.of(), attrs, state,
                inputs -> Map.of());
    }

    private static Definition createDma(String id, Map<String, String> attrs) {
        final int startAddress = parseInt(attrs, "startaddress", 0, true);
        final int burstSize = parseBurstSize(attr(attrs, "burstsize", "16"));
        final String controlBusId = attr(attrs, "busid",
                attr(attrs, "socbusselect", ""));
        final String srcBusId = attr(attrs, "dmasrcbus", "");
        final String dstBusId = attr(attrs, "dmadstbus", "");
        final var state = new DmaState(id, startAddress, burstSize, controlBusId, srcBusId,
                dstBusId);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("reset", true, 1, 0, 100));
        ports.add(new PortDef("clock", true, 1, 0, 110));
        ports.add(new PortDef("irq", false, 1, 320, 100));
        aliases.put("Reset", "reset");
        aliases.put("Clock", "clock");
        aliases.put("IRQ", "irq");
        return makeDefinition(id, "DMA engine", SOC_DMA, ports, aliases, attrs, state,
                state::evaluate);
    }

    private static Definition createJtagUart(String id, Map<String, String> attrs) {
        final int startAddress = parseInt(attrs, "startaddress", 0, true);
        final int writeSize = parseFifoSize(attr(attrs, "writefifosize", "64"));
        final int writeThreshold = parseInt(attrs, "writethreshold", 8, false);
        final int readSize = parseFifoSize(attr(attrs, "readfifosize", "64"));
        final int readThreshold = parseInt(attrs, "readthreshold", 8, false);
        final var state = new JtagUartState(id, startAddress, writeSize, writeThreshold,
                readSize, readThreshold);
        final var ports = new ArrayList<PortDef>();
        final var aliases = new LinkedHashMap<String, String>();
        ports.add(new PortDef("clock", true, 1, 0, 50));
        ports.add(new PortDef("reset", true, 1, 0, 30));
        ports.add(new PortDef("irq", false, 1, 300, 50));
        ports.add(new PortDef("readEnable", false, 1, 10, 0));
        ports.add(new PortDef("clearKeyboard", false, 1, 20, 0));
        ports.add(new PortDef("available", true, 1, 130, 0));
        ports.add(new PortDef("dataIn", true, 7, 140, 0));
        ports.add(new PortDef("dataOut", false, 7, 160, 0));
        ports.add(new PortDef("write", false, 1, 180, 0));
        ports.add(new PortDef("clearTty", false, 1, 190, 0));
        aliases.put("clk", "clock");
        aliases.put("Reset", "reset");
        aliases.put("IRQ", "irq");
        aliases.put("keyboardReadEnable", "readEnable");
        aliases.put("clearKeyb", "clearKeyboard");
        aliases.put("keybAvailable", "available");
        aliases.put("keybData", "dataIn");
        aliases.put("ttyData", "dataOut");
        aliases.put("ttyWrite", "write");
        aliases.put("clearTTY", "clearTty");
        return makeDefinition(id, "JTAG UART", SOC_JTAG_UART, ports, aliases, attrs, state,
                state::evaluate);
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers

    private static Definition makeDefinition(String id, String componentName, String canonical,
            List<PortDef> ports, Map<String, String> aliases, Map<String, String> attrs,
            Object state, ComponentNode.Evaluator evaluator) {
        final var inputs = new ArrayList<String>();
        final var outputs = new ArrayList<String>();
        for (final var port : ports) {
            if (port.input() || port.bidirectional()) {
                inputs.add(port.name());
            }
            if (port.output() || port.bidirectional()) {
                outputs.add(port.name());
            }
        }
        final var node = new ComponentNode(id, inputs, outputs, evaluator);
        return new Definition(componentName, canonical, id, ports, aliases, attrs, state, node);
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

    private static String attr(Map<String, String> attrs, String key, String defaultValue) {
        final var value = attrs.get(key);
        return value == null || value.isEmpty() ? defaultValue : value;
    }

    private static int parseInt(Map<String, String> attrs, String key, int defaultValue,
            boolean hexAllowed) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        try {
            final var text = raw.trim();
            if (hexAllowed && (text.startsWith("0x") || text.startsWith("0X"))) {
                return (int) Long.parseLong(text.substring(2), 16);
            }
            return (int) Long.parseLong(text);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid integer for " + key + ": " + raw,
                    exception);
        }
    }

    private static boolean parseBool(Map<String, String> attrs, String key,
            boolean defaultValue) {
        final var raw = attrs.get(key);
        if (raw == null || raw.isEmpty()) {
            return defaultValue;
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "true", "1", "yes", "on" -> true;
            case "false", "0", "no", "off" -> false;
            default -> throw new IllegalArgumentException("Invalid boolean for " + key + ": "
                    + raw);
        };
    }

    private static String parseChoice(Map<String, String> attrs, String key,
            String defaultValue, String... allowed) {
        final var raw = attr(attrs, key, defaultValue).trim().toLowerCase(Locale.ROOT);
        for (final var option : allowed) {
            if (option.equals(raw)) {
                return option;
            }
        }
        throw new IllegalArgumentException("Invalid value for " + key + ": " + raw);
    }

    private static int vgaModeIndex(String raw) {
        final var mode = raw.trim().toLowerCase(Locale.ROOT);
        for (var i = 0; i < VGA_MODE_NAMES.length; i++) {
            if (VGA_MODE_NAMES[i].equals(mode)) {
                return i;
            }
        }
        return switch (mode) {
            case "0" -> 0;
            case "1" -> 1;
            case "2" -> 2;
            case "3" -> 3;
            case "4" -> 4;
            default -> throw new IllegalArgumentException("Invalid VGA display mode: " + raw);
        };
    }

    private static int parseBurstSize(String raw) {
        final int requested;
        try {
            requested = Integer.parseInt(raw.trim());
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid DMA burst size: " + raw, exception);
        }
        final int[] options = {1, 2, 4, 8, 16, 32, 64, 128, 256};
        for (final var option : options) {
            if (option >= requested && requested > 0) {
                return option;
            }
        }
        return 256;
    }

    private static int parseFifoSize(String raw) {
        final var text = raw.trim().toLowerCase(Locale.ROOT);
        try {
            if (text.endsWith("kb")) {
                return Math.multiplyExact(Integer.parseInt(text.substring(0, text.length() - 2)),
                        1024);
            }
            if (text.endsWith("k")) {
                return Math.multiplyExact(Integer.parseInt(text.substring(0, text.length() - 1)),
                        1024);
            }
            final int value = Integer.parseInt(text);
            for (final var allowed : new int[] {8, 16, 32, 64, 128, 256, 512, 1024, 2048,
                    4096, 8192, 16384, 32768}) {
                if (allowed == value) {
                    return value;
                }
            }
        } catch (NumberFormatException | ArithmeticException ignored) {
            // Fall through to the error below.
        }
        throw new IllegalArgumentException("Invalid JTAG UART FIFO size: " + raw);
    }

    private static Value scalar(Value value) {
        if (value == null || value.width() == 0) {
            return Value.UNKNOWN;
        }
        if (value.width() == 1) {
            return value;
        }
        return switch (value.get(0)) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    private static long toLong(Value value) {
        if (value == null) {
            return 0L;
        }
        var result = 0L;
        for (var i = 0; i < value.width() && i < 64; i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }
}
