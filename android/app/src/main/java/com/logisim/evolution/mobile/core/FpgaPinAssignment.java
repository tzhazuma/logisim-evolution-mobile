package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * Assignment of one circuit port to an ordered list of board pins.
 *
 * <p>The list order follows port bits 0..width-1 (LSB first), matching the
 * upstream FPGA pin map order. The pin list is kept exactly as supplied
 * (including duplicates) so that {@link FpgaDrc} can report duplicate and
 * conflicting assignments instead of silently dropping them.
 */
public final class FpgaPinAssignment {

    private final String portName;
    private final List<String> pins;

    public FpgaPinAssignment(String portName, List<String> pins) {
        if (portName == null || portName.trim().isEmpty()) {
            throw new IllegalArgumentException("port name must not be empty");
        }
        Objects.requireNonNull(pins, "pins");
        final var copy = new ArrayList<String>(pins.size());
        for (final var pin : pins) {
            if (pin == null) {
                throw new IllegalArgumentException("pin list must not contain null");
            }
            copy.add(pin.trim());
        }
        this.portName = portName.trim();
        this.pins = Collections.unmodifiableList(copy);
    }

    public FpgaPinAssignment(String portName, String... pins) {
        this(portName, Arrays.asList(Objects.requireNonNull(pins, "pins")));
    }

    public static FpgaPinAssignment of(String portName, List<String> pins) {
        return new FpgaPinAssignment(portName, pins);
    }

    public String portName() {
        return portName;
    }

    /** Assigned board pin names, bit 0 first. */
    public List<String> pins() {
        return pins;
    }

    public int size() {
        return pins.size();
    }

    @Override
    public String toString() {
        return "FpgaPinAssignment{port=" + portName + ", pins=" + pins + "}";
    }
}
