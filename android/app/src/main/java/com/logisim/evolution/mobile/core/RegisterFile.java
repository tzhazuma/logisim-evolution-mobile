package com.logisim.evolution.mobile.core;

import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Register file with synchronous write semantics.
 *
 * <p>Write requests are latched by {@link #write(int, Value)} and committed in
 * one batch by {@link #risingEdge()}. Until that edge, {@link #read(int)}
 * returns the previously stored value.
 */
public final class RegisterFile {

    public enum InitialValue {
        UNKNOWN,
        ZERO
    }

    public static final int MIN_ADDRESS_WIDTH = 1;
    public static final int MAX_ADDRESS_WIDTH = 20;
    public static final int MIN_DATA_WIDTH = 1;
    public static final int MAX_DATA_WIDTH = Value.MAX_WIDTH;

    private final int addressWidth;
    private final int dataWidth;
    private final int depth;
    private final Value initialValue;
    private final Value[] cells;
    private final Map<Integer, Value> pendingWrites = new LinkedHashMap<>();

    public RegisterFile(int addressWidth, int dataWidth) {
        this(addressWidth, dataWidth, InitialValue.UNKNOWN);
    }

    public RegisterFile(int addressWidth, int dataWidth, InitialValue initial) {
        if (addressWidth < MIN_ADDRESS_WIDTH || addressWidth > MAX_ADDRESS_WIDTH) {
            throw new IllegalArgumentException(
                    "addressWidth must be between " + MIN_ADDRESS_WIDTH + " and "
                            + MAX_ADDRESS_WIDTH + ": " + addressWidth);
        }
        if (dataWidth < MIN_DATA_WIDTH || dataWidth > MAX_DATA_WIDTH) {
            throw new IllegalArgumentException(
                    "dataWidth must be between " + MIN_DATA_WIDTH + " and "
                            + MAX_DATA_WIDTH + ": " + dataWidth);
        }
        if (initial == null) {
            throw new IllegalArgumentException("initial must not be null");
        }
        this.addressWidth = addressWidth;
        this.dataWidth = dataWidth;
        this.depth = 1 << addressWidth;
        this.initialValue = initial == InitialValue.ZERO
                ? Value.known(dataWidth, 0L)
                : Value.unknown(dataWidth);
        this.cells = new Value[depth];
        Arrays.fill(cells, initialValue);
    }

    public int addressWidth() {
        return addressWidth;
    }

    public int dataWidth() {
        return dataWidth;
    }

    public int depth() {
        return depth;
    }

    /**
     * Values returned by this method are immutable.
     */
    public Value read(int address) {
        if (address < 0 || address >= depth) {
            return Value.error(dataWidth);
        }
        return cells[address];
    }

    /**
     * Latches a write request. The value is validated immediately: a value
     * whose width differs from {@link #dataWidth()} is latched as an all-error
     * word. An out-of-range address is ignored.
     */
    public void write(int address, Value value) {
        if (address < 0 || address >= depth) {
            return;
        }
        pendingWrites.put(address,
                value != null && value.width() == dataWidth ? value : Value.error(dataWidth));
    }

    /**
     * Commits all latched writes at once. Later writes to the same address win.
     *
     * @return whether any write request was committed
     */
    public boolean risingEdge() {
        if (pendingWrites.isEmpty()) {
            return false;
        }
        for (final var entry : pendingWrites.entrySet()) {
            cells[entry.getKey()] = entry.getValue();
        }
        pendingWrites.clear();
        return true;
    }

    /**
     * Drops latched writes and restores every entry to the configured initial value.
     */
    public void clear() {
        pendingWrites.clear();
        Arrays.fill(cells, initialValue);
    }
}
