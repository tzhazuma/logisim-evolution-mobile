package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Pin constraints for a board and a list of circuit ports.
 *
 * <p>Instances can be created from explicit {@link FpgaPinAssignment}s or
 * generated deterministically by {@link #autoAssign(FpgaBoard, List)}. Automatic
 * assignment walks the board's components in XML order, prefers dedicated
 * input/output pins over bidirectional pins, never reuses a physical pin and
 * never auto-assigns the board's dedicated clock pin. Direction compatibility
 * follows {@link FpgaDrc#isDirectionCompatible}.
 *
 * <p>{@link #exportText()} and {@link #exportCsv()} list every circuit port bit
 * together with the assigned board pin and the pin's board attributes (IO
 * standard, pull behavior, activity level, drive strength, component type and
 * label). This is a generic listing; vendor tool constraint syntax (XDC/QSF)
 * is outside this module.
 */
public final class FpgaConstraints {

    private final FpgaBoard board;
    private final List<FpgaPort> ports;
    private final List<FpgaPinAssignment> assignments;

    private FpgaConstraints(FpgaBoard board, List<FpgaPort> ports,
            List<FpgaPinAssignment> assignments) {
        this.board = Objects.requireNonNull(board, "board");
        Objects.requireNonNull(ports, "ports");
        Objects.requireNonNull(assignments, "assignments");
        final var portCopy = new ArrayList<FpgaPort>(ports.size());
        for (final var port : ports) {
            if (port == null) {
                throw new IllegalArgumentException("ports must not contain null");
            }
            portCopy.add(port);
        }
        final var assignmentCopy = new ArrayList<FpgaPinAssignment>(assignments.size());
        for (final var assignment : assignments) {
            if (assignment == null) {
                throw new IllegalArgumentException("assignments must not contain null");
            }
            assignmentCopy.add(assignment);
        }
        this.ports = Collections.unmodifiableList(portCopy);
        this.assignments = Collections.unmodifiableList(assignmentCopy);
    }

    /** Creates constraints from explicit assignments; validation is done by {@link #drc()}. */
    public static FpgaConstraints fromAssignments(FpgaBoard board, List<FpgaPort> ports,
            List<FpgaPinAssignment> assignments) {
        return new FpgaConstraints(board, ports, assignments);
    }

    /** Deterministically generates assignments for all ports. */
    public static FpgaConstraints autoAssign(FpgaBoard board, List<FpgaPort> ports) {
        return autoAssign(board, ports, List.of());
    }

    /**
     * Generates assignments for ports not already covered by {@code fixedAssignments}.
     * Pins used by fixed assignments are reserved and not reused by the generator.
     */
    public static FpgaConstraints autoAssign(FpgaBoard board, List<FpgaPort> ports,
            List<FpgaPinAssignment> fixedAssignments) {
        Objects.requireNonNull(board, "board");
        Objects.requireNonNull(ports, "ports");
        Objects.requireNonNull(fixedAssignments, "fixedAssignments");
        final var assignments = new ArrayList<FpgaPinAssignment>();
        final var used = new LinkedHashSet<String>();
        final var coveredPorts = new LinkedHashSet<String>();
        for (final var fixed : fixedAssignments) {
            if (fixed == null) {
                throw new IllegalArgumentException("fixedAssignments must not contain null");
            }
            assignments.add(fixed);
            coveredPorts.add(fixed.portName());
            for (final var pin : fixed.pins()) {
                used.add(FpgaBoard.normalizePin(pin));
            }
        }
        final var allPins = new ArrayList<>(board.uniquePins().values());
        final String clockKey = FpgaBoard.normalizePin(board.clock().pin());
        for (final var port : ports) {
            if (port == null) {
                throw new IllegalArgumentException("ports must not contain null");
            }
            if (coveredPorts.contains(port.name())) {
                continue;
            }
            final var exact = new ArrayList<FpgaBoard.Pin>();
            final var fallback = new ArrayList<FpgaBoard.Pin>();
            for (final var pin : allPins) {
                final String key = pin.key();
                if (used.contains(key) || key.equals(clockKey)) {
                    continue;
                }
                if (!FpgaDrc.isDirectionCompatible(port.direction(), pin.direction())) {
                    continue;
                }
                if (pin.direction() == port.direction()) {
                    exact.add(pin);
                } else {
                    fallback.add(pin);
                }
            }
            final var selected = new ArrayList<String>(port.width());
            for (final var pin : exact) {
                if (selected.size() >= port.width()) {
                    break;
                }
                selected.add(pin.name());
                used.add(pin.key());
            }
            for (final var pin : fallback) {
                if (selected.size() >= port.width()) {
                    break;
                }
                selected.add(pin.name());
                used.add(pin.key());
            }
            assignments.add(new FpgaPinAssignment(port.name(), selected));
        }
        return new FpgaConstraints(board, ports, assignments);
    }

    public FpgaBoard board() {
        return board;
    }

    public List<FpgaPort> ports() {
        return ports;
    }

    public List<FpgaPinAssignment> assignments() {
        return assignments;
    }

    /** Runs DRC over these constraints. */
    public FpgaDrc.Report drc() {
        return FpgaDrc.check(board, ports, assignments);
    }

    /** Human-readable DRC report (see {@link FpgaDrc.Report#toText()}). */
    public String report() {
        return drc().toText();
    }

    /** Board pins referenced by assignments, normalized for lookup. */
    public Set<String> usedPinKeys() {
        final var result = new LinkedHashSet<String>();
        for (final var assignment : assignments) {
            for (final var pin : assignment.pins()) {
                result.add(FpgaBoard.normalizePin(pin));
            }
        }
        return Collections.unmodifiableSet(result);
    }

    /** Readable generic constraint listing of circuit ports and board pins. */
    public String exportText() {
        final var out = new StringBuilder();
        out.append("# FPGA pin constraints\n");
        out.append("# board: ").append(board.id()).append('\n');
        out.append("# fpga: ").append(board.vendor()).append(' ').append(board.family())
                .append(' ').append(board.part()).append(' ').append(board.packageName())
                .append(' ').append(board.speedGrade()).append('\n');
        out.append("# clock: ").append(board.clock().pin()).append(" @ ")
                .append(board.clock().frequencyHz()).append(" Hz (")
                .append(board.clock().ioStandard()).append(", ")
                .append(board.clock().pullBehavior()).append(")\n");
        out.append("# format: PORT[BIT] -> BOARD_PIN [direction; io_standard; pull; activity; ")
                .append("drive; component; label]\n");
        out.append("# note: generic listing; vendor constraint syntax is not generated\n");
        final var byPort = new LinkedHashMap<String, List<String>>();
        for (final var assignment : assignments) {
            byPort.computeIfAbsent(assignment.portName(), key -> new ArrayList<>())
                    .addAll(assignment.pins());
        }
        for (final var port : ports) {
            final List<String> pins = byPort.getOrDefault(port.name(), List.of());
            for (int bit = 0; bit < port.width(); bit++) {
                final String pinName = bit < pins.size() ? pins.get(bit) : "";
                out.append(port.name()).append('[').append(bit).append("] -> ")
                        .append(pinName.isEmpty() ? "-" : pinName);
                final FpgaBoard.Pin pin = pinName.isEmpty() ? null : board.pin(pinName);
                out.append("  [").append(port.direction().name().toLowerCase(Locale.ROOT));
                if (pin != null) {
                    out.append("; ").append(orDash(pin.ioStandard()))
                            .append("; ").append(orDash(pin.pullBehavior()))
                            .append("; ").append(orDash(pin.activityLevel()))
                            .append("; ").append(orDash(pin.driveStrength()))
                            .append("; ").append(pin.componentType())
                            .append("; ").append(orDash(pin.label()));
                }
                out.append("]\n");
            }
        }
        return out.toString();
    }

    /** CSV listing of circuit port bits and board pins. */
    public String exportCsv() {
        final var out = new StringBuilder();
        out.append("port,bit,direction,width,board_pin,io_standard,pull_behavior,")
                .append("activity_level,drive_strength,component_type,component_label\n");
        final var byPort = new LinkedHashMap<String, List<String>>();
        for (final var assignment : assignments) {
            byPort.computeIfAbsent(assignment.portName(), key -> new ArrayList<>())
                    .addAll(assignment.pins());
        }
        for (final var port : ports) {
            final List<String> pins = byPort.getOrDefault(port.name(), List.of());
            for (int bit = 0; bit < port.width(); bit++) {
                final String pinName = bit < pins.size() ? pins.get(bit) : "";
                final FpgaBoard.Pin pin = pinName.isEmpty() ? null : board.pin(pinName);
                out.append(csv(port.name())).append(',')
                        .append(bit).append(',')
                        .append(port.direction().name().toLowerCase(Locale.ROOT)).append(',')
                        .append(port.width()).append(',')
                        .append(csv(pinName)).append(',')
                        .append(csv(pin == null ? "" : pin.ioStandard())).append(',')
                        .append(csv(pin == null ? "" : pin.pullBehavior())).append(',')
                        .append(csv(pin == null ? "" : pin.activityLevel())).append(',')
                        .append(csv(pin == null ? "" : pin.driveStrength())).append(',')
                        .append(csv(pin == null ? "" : pin.componentType())).append(',')
                        .append(csv(pin == null ? "" : pin.label())).append('\n');
            }
        }
        return out.toString();
    }

    private static String orDash(String value) {
        return value == null || value.isEmpty() ? "-" : value;
    }

    private static String csv(String value) {
        if (value == null) {
            return "";
        }
        if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0
                || value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) {
            return "\"" + value.replace("\"", "\"\"") + "\"";
        }
        return value;
    }

    @Override
    public String toString() {
        return "FpgaConstraints{board=" + board.id() + ", ports=" + ports.size()
                + ", assignments=" + assignments.size() + "}";
    }
}
