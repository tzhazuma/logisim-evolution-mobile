package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Design-rule checks for FPGA pin constraints against a loaded board.
 *
 * <p>Checks are derived only from upstream data that actually exists:
 * <ul>
 *   <li>port width matches the number of assigned board pins;
 *   <li>every declared port has a non-empty constraint;
 *   <li>assigned board pins exist on the board;
 *   <li>the same board pin is not assigned twice, neither within one port nor across ports;
 *   <li>board pin direction is compatible with the port direction (input port to board
 *       input/bidirectional pin, output port to board output/bidirectional pin,
 *       bidirectional port to bidirectional pin, matching {@code tryInputMap}/
 *       {@code tryOutputMap}/{@code tryIOMap} in upstream
 *       {@code FpgaIoInformationContainer});
 *   <li>assignments to the board's dedicated clock pin are reported as a warning.
 * </ul>
 *
 * <p>Upstream has no differential-pair metadata or rule in the board XML,
 * {@code IoStandards} or {@code BoardReaderClass}; therefore differential DRC
 * is not invented here and the report states that explicitly.
 */
public final class FpgaDrc {

    /** DRC finding severity. */
    public enum Severity {
        ERROR,
        WARNING
    }

    /** Machine-readable DRC finding kinds. */
    public enum Code {
        DUPLICATE_PORT,
        UNKNOWN_PORT,
        DUPLICATE_ASSIGNMENT,
        INVALID_BOARD_PIN,
        DUPLICATE_PIN,
        PIN_CONFLICT,
        WIDTH_MISMATCH,
        MISSING_CONSTRAINT,
        DIRECTION_MISMATCH,
        CLOCK_PIN_CONFLICT
    }

    /** One DRC finding. */
    public record Violation(Severity severity, Code code, String portName, String pinName,
            String message) {
        @Override
        public String toString() {
            return "[" + severity + "] " + code
                    + (portName == null ? "" : " port=" + portName)
                    + (pinName == null ? "" : " pin=" + pinName)
                    + ": " + message;
        }
    }

    /** Result of {@link FpgaDrc#check}, with a readable text rendering. */
    public static final class Report {
        private final FpgaBoard board;
        private final List<FpgaPort> ports;
        private final List<FpgaPinAssignment> assignments;
        private final List<Violation> violations;

        Report(FpgaBoard board, List<FpgaPort> ports, List<FpgaPinAssignment> assignments,
                List<Violation> violations) {
            this.board = board;
            this.ports = Collections.unmodifiableList(new ArrayList<>(ports));
            this.assignments = Collections.unmodifiableList(new ArrayList<>(assignments));
            this.violations = Collections.unmodifiableList(new ArrayList<>(violations));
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

        public List<Violation> violations() {
            return violations;
        }

        public List<Violation> errors() {
            final var result = new ArrayList<Violation>();
            for (final var violation : violations) {
                if (violation.severity() == Severity.ERROR) {
                    result.add(violation);
                }
            }
            return result;
        }

        public List<Violation> warnings() {
            final var result = new ArrayList<Violation>();
            for (final var violation : violations) {
                if (violation.severity() == Severity.WARNING) {
                    result.add(violation);
                }
            }
            return result;
        }

        public boolean hasErrors() {
            for (final var violation : violations) {
                if (violation.severity() == Severity.ERROR) {
                    return true;
                }
            }
            return false;
        }

        public boolean hasWarnings() {
            for (final var violation : violations) {
                if (violation.severity() == Severity.WARNING) {
                    return true;
                }
            }
            return false;
        }

        /** True when there are no errors and no warnings. */
        public boolean isClean() {
            return violations.isEmpty();
        }

        /** True when there are no error-level findings (warnings allowed). */
        public boolean isValid() {
            return !hasErrors();
        }

        /** False: upstream has no explicit differential-pair rules to check against. */
        public boolean differentialRulesAvailable() {
            return false;
        }

        /** Human-readable report including board summary, port assignment table and findings. */
        public String toText() {
            final var out = new StringBuilder();
            out.append("FPGA DRC report\n");
            out.append("Board: ").append(board.id());
            if (!board.id().equals(board.name())) {
                out.append(" (").append(board.name()).append(')');
            }
            out.append('\n');
            out.append("FPGA: ").append(board.vendor()).append(' ').append(board.family())
                    .append(' ').append(board.part()).append(", package ")
                    .append(board.packageName()).append(", speed ")
                    .append(board.speedGrade()).append('\n');
            out.append("Clock: ").append(board.clock().pin()).append(" @ ")
                    .append(board.clock().frequencyHz()).append(" Hz, IOStandard=")
                    .append(board.clock().ioStandard()).append(", PullBehavior=")
                    .append(board.clock().pullBehavior()).append('\n');
            out.append("Board resources: ").append(board.componentCount())
                    .append(" component(s), ").append(board.totalPins())
                    .append(" pin occurrence(s), ").append(board.uniquePinCount())
                    .append(" unique pin(s), IO standards=")
                    .append(board.ioStandards().isEmpty() ? "(none declared)"
                            : String.join(", ", board.ioStandards()))
                    .append('\n');
            out.append("Ports: ").append(ports.size()).append(", assignments: ")
                    .append(assignments.size()).append(", errors: ").append(errors().size())
                    .append(", warnings: ").append(warnings().size()).append('\n');
            out.append("Differential signals: upstream board XML/IoStandards has no explicit ")
                    .append("differential-pair rule; differential DRC is not performed.\n");
            if (!ports.isEmpty()) {
                out.append("\nPort assignments (bit 0 first):\n");
                final var byPort = new LinkedHashMap<String, List<String>>();
                for (final var assignment : assignments) {
                    byPort.computeIfAbsent(assignment.portName(), key -> new ArrayList<>())
                            .addAll(assignment.pins());
                }
                for (final var port : ports) {
                    final List<String> pins = byPort.get(port.name());
                    out.append("  ").append(port.name()).append(" [").append(port.width())
                            .append(" bit, ").append(port.direction().name()
                                    .toLowerCase(Locale.ROOT)).append("] -> ")
                            .append(pins == null || pins.isEmpty()
                                    ? "(unassigned)" : String.join(", ", pins))
                            .append('\n');
                }
            }
            out.append('\n');
            if (violations.isEmpty()) {
                out.append("OK: no DRC violations.\n");
            } else {
                out.append("Findings:\n");
                for (final var violation : violations) {
                    out.append("  ").append(violation).append('\n');
                }
            }
            return out.toString();
        }

        @Override
        public String toString() {
            return "FpgaDrc.Report{board=" + board.id() + ", violations=" + violations.size() + "}";
        }
    }

    private FpgaDrc() {
    }

    /** Runs all DRC checks and returns a report. */
    public static Report check(FpgaBoard board, List<FpgaPort> ports,
            List<FpgaPinAssignment> assignments) {
        Objects.requireNonNull(board, "board");
        Objects.requireNonNull(ports, "ports");
        Objects.requireNonNull(assignments, "assignments");

        final var violations = new ArrayList<Violation>();
        final var portByName = new LinkedHashMap<String, FpgaPort>();
        for (final var port : ports) {
            if (port == null) {
                throw new IllegalArgumentException("ports must not contain null");
            }
            if (portByName.containsKey(port.name())) {
                violations.add(new Violation(Severity.ERROR, Code.DUPLICATE_PORT, port.name(),
                        null, "port '" + port.name() + "' is declared more than once"));
            } else {
                portByName.put(port.name(), port);
            }
        }

        final var assignmentCounts = new LinkedHashMap<String, Integer>();
        for (final var assignment : assignments) {
            if (assignment == null) {
                throw new IllegalArgumentException("assignments must not contain null");
            }
            assignmentCounts.merge(assignment.portName(), 1, Integer::sum);
        }
        final var reportedDuplicateAssignments = new LinkedHashMap<String, Boolean>();
        final var pinOwner = new LinkedHashMap<String, String>();
        final var clockKey = FpgaBoard.normalizePin(board.clock().pin());

        for (final var assignment : assignments) {
            final String portName = assignment.portName();
            final FpgaPort port = portByName.get(portName);
            if (reportDuplicateAssignment(assignment, assignmentCounts, reportedDuplicateAssignments,
                    violations)) {
                // The duplicate assignment error is reported once per duplicated port.
            }
            if (port == null) {
                violations.add(new Violation(Severity.ERROR, Code.UNKNOWN_PORT, portName, null,
                        "assignment references unknown circuit port '" + portName + "'"));
            } else {
                if (assignment.pins().isEmpty()) {
                    violations.add(new Violation(Severity.ERROR, Code.MISSING_CONSTRAINT, portName,
                            null, "port '" + portName + "' (" + port.width()
                                    + " bit) has an empty pin assignment"));
                } else if (assignment.pins().size() != port.width()) {
                    violations.add(new Violation(Severity.ERROR, Code.WIDTH_MISMATCH, portName,
                            null, "port '" + portName + "' expects width " + port.width()
                                    + " but assignment lists " + assignment.pins().size()
                                    + " board pin(s)"));
                }
            }

            final var seenInThisPort = new LinkedHashMap<String, Boolean>();
            for (final var rawPin : assignment.pins()) {
                final String pinName = rawPin == null ? "" : rawPin.trim();
                if (pinName.isEmpty()) {
                    violations.add(new Violation(Severity.ERROR, Code.INVALID_BOARD_PIN, portName,
                            pinName, "assignment contains an empty board pin name"));
                    continue;
                }
                final String key = FpgaBoard.normalizePin(pinName);
                final FpgaBoard.Pin pin = board.pin(pinName);
                if (pin == null) {
                    violations.add(new Violation(Severity.ERROR, Code.INVALID_BOARD_PIN, portName,
                            pinName, "board '" + board.id() + "' has no pin '" + pinName + "'"));
                }
                if (seenInThisPort.put(key, Boolean.TRUE) != null) {
                    violations.add(new Violation(Severity.ERROR, Code.DUPLICATE_PIN, portName,
                            pinName, "board pin '" + pinName + "' is listed more than once for "
                                    + "port '" + portName + "'"));
                } else {
                    final String previousOwner = pinOwner.putIfAbsent(key, portName);
                    if (previousOwner != null && !previousOwner.equals(portName)) {
                        violations.add(new Violation(Severity.ERROR, Code.PIN_CONFLICT, portName,
                                pinName, "board pin '" + pinName + "' is assigned to both port '"
                                        + previousOwner + "' and port '" + portName + "'"));
                    }
                }
                if (port != null && pin != null && !isDirectionCompatible(port.direction(),
                        pin.direction())) {
                    violations.add(new Violation(Severity.ERROR, Code.DIRECTION_MISMATCH, portName,
                            pinName, "port '" + portName + "' is "
                                    + directionText(port.direction()) + " but board pin '"
                                    + pinName + "' on " + pin.componentType()
                                    + (pin.label() == null ? "" : " '" + pin.label() + "'")
                                    + " is " + directionText(pin.direction())));
                }
                if (key.equals(clockKey)) {
                    violations.add(new Violation(Severity.WARNING, Code.CLOCK_PIN_CONFLICT,
                            portName, pinName, "board pin '" + pinName
                                    + "' is the dedicated clock input of board '"
                                    + board.id() + "'"));
                }
            }
        }

        for (final var port : portByName.values()) {
            if (!assignmentCounts.containsKey(port.name())) {
                violations.add(new Violation(Severity.ERROR, Code.MISSING_CONSTRAINT, port.name(),
                        null, "port '" + port.name() + "' (" + port.width() + " bit, "
                                + directionText(port.direction()) + ") has no pin constraint"));
            }
        }

        return new Report(board, ports, assignments, violations);
    }

    private static boolean reportDuplicateAssignment(FpgaPinAssignment assignment,
            Map<String, Integer> counts, Map<String, Boolean> reported,
            List<Violation> violations) {
        final String portName = assignment.portName();
        if (counts.getOrDefault(portName, 0) > 1
                && reported.putIfAbsent(portName, Boolean.TRUE) == null) {
            violations.add(new Violation(Severity.ERROR, Code.DUPLICATE_ASSIGNMENT, portName,
                    null, "port '" + portName + "' has " + counts.get(portName)
                            + " assignment entries"));
            return true;
        }
        return false;
    }

    /** Whether a circuit port direction can be mapped to a board pin direction. */
    public static boolean isDirectionCompatible(FpgaDirection portDirection,
            FpgaDirection boardPinDirection) {
        if (portDirection == null || boardPinDirection == null) {
            return false;
        }
        return switch (portDirection) {
            case INPUT -> boardPinDirection == FpgaDirection.INPUT
                    || boardPinDirection == FpgaDirection.BIDIRECTIONAL;
            case OUTPUT -> boardPinDirection == FpgaDirection.OUTPUT
                    || boardPinDirection == FpgaDirection.BIDIRECTIONAL;
            case BIDIRECTIONAL -> boardPinDirection == FpgaDirection.BIDIRECTIONAL;
            case UNKNOWN -> false;
        };
    }

    private static String directionText(FpgaDirection direction) {
        return switch (direction) {
            case INPUT -> "input";
            case OUTPUT -> "output";
            case BIDIRECTIONAL -> "bidirectional";
            case UNKNOWN -> "unknown";
        };
    }
}
