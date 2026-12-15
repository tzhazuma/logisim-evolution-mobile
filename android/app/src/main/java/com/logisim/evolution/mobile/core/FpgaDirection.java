package com.logisim.evolution.mobile.core;

/**
 * Signal direction used by FPGA board I/O pins and circuit ports.
 *
 * <p>Board pins are described relative to the FPGA: a button or switch pin is
 * {@link #INPUT} (it drives the FPGA), an LED or seven-segment pin is
 * {@link #OUTPUT} (the FPGA drives it), and expansion pins are
 * {@link #BIDIRECTIONAL}. Circuit ports use the same terms relative to the
 * circuit.
 */
public enum FpgaDirection {
    INPUT,
    OUTPUT,
    BIDIRECTIONAL,
    /** Direction could not be determined (for example a pin-less board component). */
    UNKNOWN;

    /** Parses {@code Input}, {@code Output}, {@code BiDir} or {@code InOut} case-insensitively. */
    public static FpgaDirection parse(String value) {
        if (value == null) {
            throw new IllegalArgumentException("direction must not be null");
        }
        return switch (value.trim().toLowerCase(java.util.Locale.ROOT)) {
            case "input", "in", "i" -> INPUT;
            case "output", "out", "o" -> OUTPUT;
            case "bidirectional", "bidir", "inout", "in_out", "io" -> BIDIRECTIONAL;
            default -> throw new IllegalArgumentException("unknown direction: " + value);
        };
    }
}
