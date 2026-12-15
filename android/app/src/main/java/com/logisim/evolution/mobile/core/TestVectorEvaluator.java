package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * Executes a parsed {@link TestVector} against a circuit through {@link SubcircuitExpander} and
 * {@link TimedSimulation}.
 *
 * <p>Combinational rows reset the circuit before every row. Sequential rows with the same
 * {@code <set>} share state: the first row of the set resets the circuit, later rows toggle every
 * mapped clock to its next edge before applying input pins. Each row compares output pins and
 * clocks against the expected value; input columns are driven and not compared, matching upstream
 * {@code TestVectorEvaluator}.
 *
 * <p>Values containing unknown bits ({@code X}/{@code Z}) in an expected column accept any
 * computed bit at those positions (upstream {@code Value.compatible}), while {@code <FLOAT>}
 * requires the computed value to be entirely unknown and {@code <DC>} skips comparison. Unknown
 * or malformed tokens are rejected by {@link TestVector} instead of passing.
 */
public final class TestVectorEvaluator {

    /** Thrown when the vector cannot be bound to the circuit or the circuit cannot be simulated. */
    public static final class ExecutionException extends Exception {
        public ExecutionException(String message) {
            super(message);
        }

        public ExecutionException(String message, Throwable cause) {
            super(message, cause);
        }
    }

    /** One column mismatch for a test vector row. */
    public record ColumnReport(int columnIndex, String columnName, String expected,
            String computed, boolean oscillating, String message) {
    }

    /** Outcome of one test vector row. */
    public record RowResult(int rowIndex, int lineNumber, int setNumber, int seqNumber,
            boolean passed, List<ColumnReport> failures, String errorMessage) {
        public RowResult {
            failures = List.copyOf(failures);
        }
    }

    /** Total outcome of a run. */
    public record Summary(int rows, int passed, int failed, boolean canceled) {
    }

    /** Receives each row result on the calling thread as soon as it is evaluated. */
    public interface Listener {
        void onRow(RowResult result);
    }

    private enum Role {
        INPUT_PIN,
        OUTPUT_PIN,
        CLOCK
    }

    private record Binding(TestVector.Column column, Role role, String componentId,
            int width) {
    }

    private final CircProject project;
    private final String circuitName;
    private final TestVector vector;
    private CircSimulationMapper.MappingResult mapping;
    private TestVectorSimulation simulation;
    private List<Binding> bindings;
    private volatile boolean canceled;

    public TestVectorEvaluator(CircProject project, String circuitName, TestVector vector)
            throws ExecutionException {
        this.project = Objects.requireNonNull(project, "project must not be null");
        this.circuitName = circuitName;
        this.vector = Objects.requireNonNull(vector, "vector must not be null");
        resetSimulation();
    }

    /** Requests cancellation; the current {@link #run} stops after the active row. */
    public void cancel() {
        canceled = true;
    }

    public boolean isCanceled() {
        return canceled;
    }

    /**
     * Rebuilds a fresh mapping/simulation for the target circuit, resetting all component state,
     * and validates that every vector column matches a pin or clock of the same width.
     */
    public synchronized void resetSimulation() throws ExecutionException {
        final CircSimulationMapper.MappingResult fresh;
        try {
            fresh = SubcircuitExpander.expand(project, circuitName);
        } catch (RuntimeException error) {
            throw new ExecutionException("cannot map circuit: " + error.getMessage(), error);
        }
        final var resolved = resolveBindings(fresh, vector);
        final Simulator.Result initial;
        try {
            initial = new TimedSimulation(fresh).simulate().result();
        } catch (RuntimeException error) {
            throw new ExecutionException("cannot initialize simulation: " + error.getMessage(),
                    error);
        }
        this.mapping = fresh;
        this.simulation = new TestVectorSimulation(fresh, initial.values());
        this.bindings = resolved;
    }

    /** Runs every row in file order. */
    public Summary run(Listener listener) {
        var passed = 0;
        var failed = 0;
        var currentSet = -1;
        var currentSeq = 0;

        for (var rowIndex = 0; rowIndex < vector.rows().size(); rowIndex++) {
            if (canceled) {
                break;
            }
            final var row = vector.rows().get(rowIndex);
            final var shouldReset = row.seqNumber() == 0 || currentSeq == 0
                    || row.setNumber() != currentSet;
            currentSet = row.setNumber();
            currentSeq = row.seqNumber();

            final var failures = new ArrayList<ColumnReport>();
            String rowError = null;
            Simulator.Result result = null;
            try {
                if (shouldReset) {
                    resetSimulation();
                } else if (simulation.advanceToNextClockEdge(mapping.clockIds(), mapping)) {
                    simulation.propagate();
                }

                for (final var binding : bindings) {
                    if (binding.role() != Role.INPUT_PIN) {
                        continue;
                    }
                    final var cell = row.cell(columnIndexOf(binding.column()));
                    try {
                        driveInput(binding.componentId(), cell.value());
                    } catch (RuntimeException driveError) {
                        rowError = "input " + binding.column().name() + ": "
                                + driveError.getMessage();
                        break;
                    }
                }
                if (rowError == null) {
                    result = simulation.propagate();
                }
            } catch (ExecutionException resetError) {
                rowError = resetError.getMessage();
            } catch (RuntimeException simulationError) {
                rowError = "simulation failed: " + simulationError.getMessage();
            }

            if (rowError == null && result != null) {
                final var oscillating = result.oscillating();
                for (final var binding : bindings) {
                    if (binding.role() == Role.INPUT_PIN) {
                        continue;
                    }
                    final var cell = row.cell(columnIndexOf(binding.column()));
                    if (cell.isDontCare()) {
                        continue;
                    }
                    final Value computed;
                    try {
                        computed = readBinding(binding, result);
                    } catch (RuntimeException readError) {
                        failures.add(new ColumnReport(columnIndexOf(binding.column()),
                                binding.column().name(), cell.token(), "?",
                                oscillating, "read failed: " + readError.getMessage()));
                        continue;
                    }
                    final var expectedText = cell.token();
                    final var computedText = computed.toBinaryString();
                    if (oscillating) {
                        failures.add(new ColumnReport(columnIndexOf(binding.column()),
                                binding.column().name(), expectedText, "E", true,
                                "circuit is oscillating"));
                    } else if (cell.isFloating()) {
                        if (!isAllUnknown(computed)) {
                            failures.add(new ColumnReport(columnIndexOf(binding.column()),
                                    binding.column().name(), expectedText, computedText,
                                    false, "expected floating/unknown value"));
                        }
                    } else if (!compatible(cell.value(), computed)) {
                        failures.add(new ColumnReport(columnIndexOf(binding.column()),
                                binding.column().name(), expectedText, computedText,
                                false, "expected " + expectedText + ", computed "
                                        + computedText));
                    }
                }
            }

            final var rowResult = new RowResult(rowIndex, row.lineNumber(), row.setNumber(),
                    row.seqNumber(), failures.isEmpty() && rowError == null, failures, rowError);
            if (rowResult.passed()) {
                passed++;
            } else {
                failed++;
            }
            if (listener != null) {
                listener.onRow(rowResult);
            }
        }
        return new Summary(vector.rows().size(), passed, failed, canceled);
    }

    private int columnIndexOf(TestVector.Column column) {
        return vector.columns().indexOf(column);
    }

    private Value readBinding(Binding binding, Simulator.Result result) {
        if (binding.role() == Role.CLOCK) {
            final var state = mapping.clockState(binding.componentId());
            if (state == null) {
                throw new IllegalStateException("clock state missing for "
                        + binding.componentId());
            }
            return state.value();
        }
        return mapping.read(result, binding.componentId());
    }

    private static List<Binding> resolveBindings(CircSimulationMapper.MappingResult map,
            TestVector vec) throws ExecutionException {
        final var result = new ArrayList<Binding>();
        for (final var column : vec.columns()) {
            String foundId = null;
            Role foundRole = null;
            var foundWidth = 0;
            for (final var componentId : allComponentIds(map)) {
                final var info = map.info(componentId);
                if (info == null || info.label() == null
                        || !info.label().equals(column.name())) {
                    continue;
                }
                final Role role;
                final String portName;
                switch (info.kind()) {
                    case INPUT_PIN -> {
                        role = Role.INPUT_PIN;
                        portName = "out";
                    }
                    case OUTPUT_PIN -> {
                        role = Role.OUTPUT_PIN;
                        portName = "in";
                    }
                    case CLOCK -> {
                        role = Role.CLOCK;
                        portName = "out";
                    }
                    default -> {
                        continue;
                    }
                }
                foundId = componentId;
                foundRole = role;
                final var port = map.port(componentId, portName);
                foundWidth = port == null ? (role == Role.CLOCK ? 1 : column.width())
                        : port.width();
                break;
            }
            if (foundId == null) {
                throw new ExecutionException("column '" + column.name()
                        + "' does not match any input pin, output pin or clock label");
            }
            if (foundWidth != column.width()) {
                throw new ExecutionException("column '" + column.name() + "' width "
                        + column.width() + " does not match circuit width " + foundWidth);
            }
            if (foundRole == Role.CLOCK && column.width() != 1) {
                throw new ExecutionException("clock column '" + column.name()
                        + "' must have width 1");
            }
            result.add(new Binding(column, foundRole, foundId, foundWidth));
        }
        return Collections.unmodifiableList(result);
    }

    private static List<String> allComponentIds(CircSimulationMapper.MappingResult map) {
        final var ids = new ArrayList<String>(map.components().size());
        for (final var component : map.components()) {
            ids.add(component.id());
        }
        return ids;
    }


    /**
     * Drives an input pin. The mapper rejects non-fully-defined values on non-tristate pins,
     * while upstream test vectors drive unknown bits (for {@code <DC>}/{@code <FLOAT>} or
     * {@code X}/{@code Z}) into pins regardless. Known values use the public mapper API; unknown
     * values on a non-tristate pin update the pin's retained state directly.
     */
    private void driveInput(String componentId, Value value) {
        try {
            mapping.setPin(componentId, value);
            return;
        } catch (IllegalArgumentException rejected) {
            if (value.isFullyDefined() || rejected.getMessage() == null
                    || !rejected.getMessage().contains("not tristate")) {
                throw rejected;
            }
        }
        try {
            final var pinsField = CircSimulationMapper.MappingResult.class
                    .getDeclaredField("inputPins");
            pinsField.setAccessible(true);
            final var pins = (java.util.Map<?, ?>) pinsField.get(mapping);
            final var pin = pins.get(componentId);
            if (pin == null) {
                throw new IllegalStateException("input pin state missing: " + componentId);
            }
            final var valueField = pin.getClass().getDeclaredField("value");
            valueField.setAccessible(true);
            valueField.set(pin, value);
        } catch (ReflectiveOperationException reflectionError) {
            throw new IllegalStateException("cannot drive unknown value on pin " + componentId
                    + ": " + reflectionError.getMessage(), reflectionError);
        }
    }

    private static boolean isAllUnknown(Value value) {
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) != Value.Signal.UNKNOWN) {
                return false;
            }
        }
        return true;
    }

    /** Upstream {@code Value.compatible}: expected unknown bits accept any computed bit. */
    static boolean compatible(Value expected, Value computed) {
        if (expected.width() != computed.width()) {
            return false;
        }
        for (var i = 0; i < expected.width(); i++) {
            final var e = expected.get(i);
            final var c = computed.get(i);
            if (e == Value.Signal.UNKNOWN) {
                if (c == Value.Signal.ERROR) {
                    return false;
                }
                continue;
            }
            if (e != c) {
                return false;
            }
        }
        return true;
    }
}
