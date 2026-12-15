package com.logisim.evolution.mobile.core;

import java.util.Objects;

/**
 * Circuit-level top-level port description used to generate pin constraints.
 *
 * @param name circuit port name, for example {@code A} or {@code SW}
 * @param width bit width (1 or more)
 * @param direction direction relative to the circuit
 */
public record FpgaPort(String name, int width, FpgaDirection direction) {

    public FpgaPort {
        if (name == null || name.trim().isEmpty()) {
            throw new IllegalArgumentException("port name must not be empty");
        }
        name = name.trim();
        if (width < 1) {
            throw new IllegalArgumentException("port width must be at least 1: " + width);
        }
        Objects.requireNonNull(direction, "direction");
        if (direction == FpgaDirection.UNKNOWN) {
            throw new IllegalArgumentException("port direction must be input, output or bidirectional");
        }
    }

    public static FpgaPort input(String name) {
        return input(name, 1);
    }

    public static FpgaPort input(String name, int width) {
        return new FpgaPort(name, width, FpgaDirection.INPUT);
    }

    public static FpgaPort output(String name) {
        return output(name, 1);
    }

    public static FpgaPort output(String name, int width) {
        return new FpgaPort(name, width, FpgaDirection.OUTPUT);
    }

    public static FpgaPort inout(String name) {
        return inout(name, 1);
    }

    public static FpgaPort inout(String name, int width) {
        return new FpgaPort(name, width, FpgaDirection.BIDIRECTIONAL);
    }
}
