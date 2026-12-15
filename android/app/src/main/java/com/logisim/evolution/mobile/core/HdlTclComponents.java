package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.SortedSet;
import java.util.TreeMap;
import java.util.TreeSet;

/**
 * Embeddable models for the upstream {@code HDL-IP} and {@code TCL} libraries:
 * VHDL Entity, BLIF Component, TCL REDS console and TCL generic.
 *
 * <p>The component attributes, port naming/order/widths, pin coordinates, clock handling and
 * content serialization follow upstream {@code com.cburch.logisim.std.hdl} and
 * {@code com.cburch.logisim.std.tcl}. VHDL and BLIF content is parsed by small bounded parsers
 * (no regular-expression backtracking, size and width limits) and evaluated locally with
 * four-state {@link Value}s. VHDL supports entity declarations and a combinational concurrent
 * assignment subset; BLIF supports the standard combinational subset
 * ({@code .model/.inputs/.outputs/.names/.end}) through {@link BlifModel}, with comments,
 * continuation lines and four-state {@code .names} covers. Sequential and hierarchical BLIF
 * commands are rejected explicitly.
 *
 * <p>TCL components never start a {@code tclsh} subprocess, never read script files implicitly and
 * never execute system commands. Instead, an explicit {@link TclService} adapter can bridge to an
 * external/remote Tcl engine, an inline {@code script} attribute can be evaluated by the bounded
 * {@link TclExecutionService} backed by {@link TclInterpreter}, or the legacy
 * {@link TclRestrictedInterpreter} command subset remains available through
 * {@link TclState#runRestricted(String)}. The controlled execution service injects component
 * inputs/outputs as Tcl variables, applies command/recursion/output budgets, records a bounded
 * history ring and reports errors through {@link TclExecutionResult} and {@code lastError()}
 * instead of throwing from simulation evaluation.
 */
public final class HdlTclComponents {

    public static final String LIB_HDL_IP = "HDL-IP";
    public static final String LIB_TCL = "TCL";

    public static final String COMPONENT_VHDL_ENTITY = "VHDL Entity";
    public static final String COMPONENT_BLIF = "BLIF Component";
    public static final String COMPONENT_TCL_REDS = "TCL REDS console";
    public static final String COMPONENT_TCL_GENERIC = "TCL generic";

    /** Upstream tool ids from {@code VhdlEntityComponent._ID} and friends. */
    public static final String ID_VHDL_ENTITY = "VHDL Entity";
    public static final String ID_BLIF_COMPONENT = "BLIFCircuit";
    public static final String ID_TCL_REDS = "TclConsoleReds";
    public static final String ID_TCL_GENERIC = "TclGeneric";

    /** Upstream {@code GenericInterfaceComponent} / {@code TclComponent} geometry. */
    public static final int COMPONENT_WIDTH = 140;
    public static final int COMPONENT_HEIGHT = 40;
    public static final int PORT_GAP = 10;

    public static final int MAX_CONTENT_CHARS = 1_000_000;

    /** Safe budgets applied to component-driven Tcl controlled execution. */
    public static final int TCL_EXEC_MAX_COMMANDS = 1000;
    public static final int TCL_EXEC_MAX_RECURSION_DEPTH = 32;
    public static final int TCL_EXEC_MAX_OUTPUT_CHARS = 16384;
    public static final int TCL_EXEC_MAX_SCRIPT_CHARS = 65536;
    public static final int TCL_EXEC_HISTORY_LIMIT = 32;

    private static final List<String> VHDL_GAPS = List.of(
            "VHDL: full language semantics (processes, sequential statements, component "
                    + "instantiation, generate, functions/procedures, custom types, "
                    + "arithmetic/comparison expressions) are not embedded",
            "VHDL: external simulator binding (Questa/ModelSim tcl server and socket exchange) "
                    + "is exposed only as an obvious unsupported feature, not a live service");

    private static final List<String> BLIF_GAPS = List.of(
            "BLIF: only the standard combinational subset "
                    + "(.model/.inputs/.outputs/.names/.end) is supported; .latch, "
                    + ".subckt/.gate/.conn, blackboxes and other commands are rejected",
            "BLIF: each .names node has one output; multiple outputs use multiple .names nodes, "
                    + "uncovered rows and undriven outputs default to 0, missing inputs and "
                    + "undriven intermediate nets are UNKNOWN, and explicit X rows output UNKNOWN");

    private static final List<String> TCL_GAPS = List.of(
            "TCL: the upstream tclsh wrapper subprocess, generated socket client and implicit "
                    + "filePath script loading are not executed on mobile",
            "TCL: arbitrary Tcl commands are not run; use TclService or the restricted "
                    + "side-effect-free command subset (set/get/examine/force/puts/expr/incr/"
                    + "if/list/llength/lindex/run)");

    private HdlTclComponents() {
    }

    // ---------------------------------------------------------------------------------------------
    // Public model types

    public enum Direction {
        INPUT,
        OUTPUT,
        INOUT
    }

    /** One component port with upstream geometry offsets from the component origin. */
    public static final class PortDef {
        private final String name;
        private final Direction direction;
        private final int width;
        private final int dx;
        private final int dy;

        public PortDef(String name, boolean input, int width, int dx, int dy) {
            this(name, input ? Direction.INPUT : Direction.OUTPUT, width, dx, dy);
        }

        public PortDef(String name, Direction direction, int width, int dx, int dy) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            Objects.requireNonNull(direction, "direction must not be null");
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "port width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
            }
            this.name = name;
            this.direction = direction;
            this.width = width;
            this.dx = dx;
            this.dy = dy;
        }

        public String name() {
            return name;
        }

        public Direction directionKind() {
            return direction;
        }

        public String direction() {
            return switch (direction) {
                case INPUT -> "input";
                case OUTPUT -> "output";
                case INOUT -> "inout";
            };
        }

        public boolean input() {
            return direction != Direction.OUTPUT;
        }

        public boolean output() {
            return direction != Direction.INPUT;
        }

        public boolean isInput() {
            return direction == Direction.INPUT;
        }

        public boolean isOutput() {
            return direction == Direction.OUTPUT;
        }

        public boolean isInout() {
            return direction == Direction.INOUT;
        }

        public int width() {
            return width;
        }

        public int dx() {
            return dx;
        }

        public int dy() {
            return dy;
        }

        public int x() {
            return dx;
        }

        public int y() {
            return dy;
        }

        @Override
        public boolean equals(Object other) {
            if (!(other instanceof PortDef port)) {
                return false;
            }
            return name.equals(port.name) && direction == port.direction
                    && width == port.width && dx == port.dx && dy == port.dy;
        }

        @Override
        public int hashCode() {
            return Objects.hash(name, direction, width, dx, dy);
        }

        @Override
        public String toString() {
            return "PortDef[" + name + ", " + direction().toLowerCase(Locale.ROOT)
                    + ", width=" + width + ", (" + dx + "," + dy + ")]";
        }
    }

    /** Result of a temporary parse/behaviour self-check. */
    public static final class SelfCheckResult {
        private final boolean passed;
        private final List<String> checks;
        private final List<String> failures;
        private final List<String> uncovered;

        SelfCheckResult(boolean passed, List<String> checks, List<String> failures,
                List<String> uncovered) {
            this.passed = passed;
            this.checks = List.copyOf(checks);
            this.failures = List.copyOf(failures);
            this.uncovered = List.copyOf(uncovered);
        }

        public boolean passed() {
            return passed;
        }

        public boolean ok() {
            return passed;
        }

        public List<String> checks() {
            return checks;
        }

        public List<String> covered() {
            return checks;
        }

        public List<String> failures() {
            return failures;
        }

        public List<String> errors() {
            return failures;
        }

        public List<String> uncovered() {
            return uncovered;
        }

        @Override
        public String toString() {
            return "SelfCheckResult{passed=" + passed + ", checks=" + checks.size()
                    + ", failures=" + failures + ", uncovered=" + uncovered + "}";
        }
    }

    /** Result of one restricted Tcl command or script execution. */
    public static final class TclResult {
        private final boolean ok;
        private final String value;
        private final String error;
        private final List<String> log;

        TclResult(boolean ok, String value, String error, List<String> log) {
            this.ok = ok;
            this.value = value == null ? "" : value;
            this.error = error;
            this.log = List.copyOf(log);
        }

        public boolean ok() {
            return ok;
        }

        public String value() {
            return value;
        }

        public String error() {
            return error;
        }

        public List<String> log() {
            return log;
        }

        @Override
        public String toString() {
            return ok ? "TclResult{ok, value=" + value + "}" : "TclResult{error=" + error + "}";
        }
    }

    /**
     * Immutable result of one controlled Tcl script execution. Successful results carry the
     * script's last value, captured {@code puts} output, executed command count and the component
     * output port values published from Tcl variables. Failed results carry a deterministic error
     * message (never an exception from the simulator) and retain the previous output values.
     */
    public static final class TclExecutionResult {
        private final boolean ok;
        private final String value;
        private final String output;
        private final String error;
        private final int commandsExecuted;
        private final Map<String, Value> outputs;
        private final String scriptPreview;
        private final boolean truncated;

        TclExecutionResult(boolean ok, String value, String output, String error,
                int commandsExecuted, Map<String, Value> outputs, String scriptPreview,
                boolean truncated) {
            this.ok = ok;
            this.value = value == null ? "" : value;
            this.output = output == null ? "" : output;
            this.error = error == null ? "" : error;
            this.commandsExecuted = commandsExecuted;
            this.outputs = Collections.unmodifiableMap(new LinkedHashMap<>(
                    outputs == null ? Map.of() : outputs));
            this.scriptPreview = scriptPreview == null ? "" : scriptPreview;
            this.truncated = truncated;
        }

        static TclExecutionResult failure(String error, String script) {
            final var text = script == null ? "" : script;
            return new TclExecutionResult(false, "", "", error, 0, Map.of(),
                    clipStatic(text, 160), false);
        }

        public boolean ok() {
            return ok;
        }

        public boolean success() {
            return ok;
        }

        public String value() {
            return value;
        }

        /** Alias of {@link #value()} matching {@link TclInterpreter.TclResult#result}. */
        public String result() {
            return value;
        }

        public String output() {
            return output;
        }

        public String error() {
            return error;
        }

        public int commandsExecuted() {
            return commandsExecuted;
        }

        /** Output port values after this execution (or the retained values on failure). */
        public Map<String, Value> outputs() {
            return outputs;
        }

        /** First 160 characters of the executed script, for bounded diagnostics/history. */
        public String scriptPreview() {
            return scriptPreview;
        }

        /** True when the script, value, output or error was clipped to the configured limit. */
        public boolean truncated() {
            return truncated;
        }

        TclExecutionResult withOutputs(Map<String, Value> published) {
            return new TclExecutionResult(ok, value, output, error, commandsExecuted,
                    published, scriptPreview, truncated);
        }

        @Override
        public String toString() {
            return ok
                    ? "TclExecutionResult{ok, value=" + value + ", outputs=" + outputs.keySet()
                            + ", commands=" + commandsExecuted + "}"
                    : "TclExecutionResult{error=" + error + ", commands=" + commandsExecuted
                            + "}";
        }
    }

    /**
     * Bounded, side-effect-free controlled execution service for TCL components. Wraps
     * {@link TclInterpreter} with safe command, recursion and output budgets, a script length
     * limit, a bounded result history ring and deterministic error capture. Interpreter variables
     * and procedures persist across {@link #execute(String)} calls on the same service.
     */
    public static final class TclExecutionService {
        private final TclInterpreter interpreter;
        private final int maxCommands;
        private final int maxOutputChars;
        private final int maxScriptChars;
        private final int historyLimit;
        private final java.util.Deque<TclExecutionResult> history = new java.util.ArrayDeque<>();

        public TclExecutionService() {
            this(TCL_EXEC_MAX_COMMANDS, TCL_EXEC_MAX_RECURSION_DEPTH,
                    TCL_EXEC_MAX_OUTPUT_CHARS, TCL_EXEC_HISTORY_LIMIT);
        }

        public TclExecutionService(int maxCommands, int maxRecursionDepth, int maxOutputChars) {
            this(maxCommands, maxRecursionDepth, maxOutputChars, TCL_EXEC_HISTORY_LIMIT);
        }

        public TclExecutionService(int maxCommands, int maxRecursionDepth, int maxOutputChars,
                int historyLimit) {
            if (maxCommands < 1) {
                throw new IllegalArgumentException("maxCommands must be >= 1");
            }
            if (maxRecursionDepth < 1) {
                throw new IllegalArgumentException("maxRecursionDepth must be >= 1");
            }
            if (maxOutputChars < 1) {
                throw new IllegalArgumentException("maxOutputChars must be >= 1");
            }
            if (historyLimit < 1) {
                throw new IllegalArgumentException("historyLimit must be >= 1");
            }
            this.maxCommands = maxCommands;
            this.maxOutputChars = maxOutputChars;
            this.maxScriptChars = TCL_EXEC_MAX_SCRIPT_CHARS;
            this.historyLimit = historyLimit;
            this.interpreter = new TclInterpreter(new TclInterpreter.TclOptions()
                    .setMaxCommands(maxCommands)
                    .setMaxRecursionDepth(maxRecursionDepth)
                    .setMaxOutputChars(maxOutputChars));
        }

        public int maxCommands() {
            return maxCommands;
        }

        public int maxOutputChars() {
            return maxOutputChars;
        }

        public int maxScriptChars() {
            return maxScriptChars;
        }

        public int historyLimit() {
            return historyLimit;
        }

        public void setVariable(String name, String value) {
            if (name != null && !name.isEmpty()) {
                interpreter.setVariable(name, value == null ? "" : value);
            }
        }

        public String getVariable(String name) {
            return interpreter.getVariable(name);
        }

        public boolean hasVariable(String name) {
            return interpreter.hasVariable(name);
        }

        public TclExecutionResult execute(String script) {
            final var text = script == null ? "" : script;
            final var preview = clipStatic(text, 160);
            if (text.length() > maxScriptChars) {
                final var error = "script length exceeds " + maxScriptChars + " characters";
                final var tooLong = new TclExecutionResult(false, "", "", error, 0, Map.of(),
                        preview, true);
                record(tooLong);
                return tooLong;
            }
            final TclInterpreter.TclResult raw;
            try {
                raw = interpreter.eval(text);
            } catch (RuntimeException exception) {
                final var detail = exception.getMessage() == null
                        ? exception.toString() : exception.getMessage();
                final var failed = new TclExecutionResult(false, "", "", clipStatic(
                        "tcl execution failed: " + detail, maxOutputChars), 0, Map.of(), preview,
                        false);
                record(failed);
                return failed;
            }
            final var valueClipped = raw.result.length() > maxOutputChars;
            final var outputClipped = raw.output.length() > maxOutputChars;
            final var errorClipped = raw.error.length() > maxOutputChars;
            final var result = new TclExecutionResult(raw.success,
                    clipStatic(raw.result, maxOutputChars),
                    clipStatic(raw.output, maxOutputChars),
                    clipStatic(raw.error, maxOutputChars),
                    raw.commandsExecuted, Map.of(), preview,
                    valueClipped || outputClipped || errorClipped);
            record(result);
            return result;
        }

        public List<TclExecutionResult> history() {
            return List.copyOf(history);
        }

        public TclExecutionResult lastResult() {
            return history.peekLast();
        }

        public void clearHistory() {
            history.clear();
        }

        private void record(TclExecutionResult result) {
            while (history.size() >= historyLimit) {
                history.removeFirst();
            }
            history.addLast(result);
        }
    }

    private static String clipStatic(String text, int max) {
        if (text == null) {
            return "";
        }
        if (max < 1 || text.length() <= max) {
            return text;
        }
        return text.substring(0, max) + "...[truncated]";
    }

    /** Exchange passed to an injected Tcl service on each evaluated tick. */
    public record TclExchange(List<PortDef> ports, Map<String, Value> inputs,
            List<String> outputNames, String contentFile, String interfaceContent,
            String script, long evaluation, long tick, boolean newTick) {
        public TclExchange {
            ports = List.copyOf(ports);
            inputs = Collections.unmodifiableMap(new LinkedHashMap<>(inputs));
            outputNames = List.copyOf(outputNames);
        }
    }

    /**
     * Explicit external-service interface for the TCL components. Implementations may bridge to
     * a remote interpreter, an embedded engine, or a mobile-side script host; they are handed the
     * fitted four-state input values and must return output port values by port name. Returning a
     * missing port leaves its previous value (or UNKNOWN initially).
     */
    @FunctionalInterface
    public interface TclService {
        Map<String, Value> evaluate(TclExchange exchange);

        default void close() {
        }
    }

    /** State/parse result and combinational evaluator of a VHDL Entity. */
    public static final class VhdlEntityState {
        private final String content;
        private final String entityName;
        private final String libraries;
        private final String architecture;
        private final String label;
        private final List<PortDef> ports;
        private final Map<String, VhdlSignal> signals;
        private final List<VhdlAssignment> assignments;
        private final String parseError;
        private final List<String> uncovered;
        private Map<String, Value> lastOutputs = Map.of();
        private boolean settleWarning;

        VhdlEntityState(String content, String entityName, String libraries, String architecture,
                String label, List<PortDef> ports, Map<String, VhdlSignal> signals,
                List<VhdlAssignment> assignments, String parseError, List<String> uncovered) {
            this.content = content;
            this.entityName = entityName == null ? "" : entityName;
            this.libraries = libraries == null ? "" : libraries;
            this.architecture = architecture == null ? "" : architecture;
            this.label = label == null ? "" : label;
            this.ports = List.copyOf(ports);
            this.signals = Collections.unmodifiableMap(new LinkedHashMap<>(signals));
            this.assignments = List.copyOf(assignments);
            this.parseError = parseError;
            this.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
        }

        public String content() {
            return content;
        }

        public String name() {
            return entityName;
        }

        public String entityName() {
            return entityName;
        }

        public String libraries() {
            return libraries;
        }

        public String architecture() {
            return architecture;
        }

        public List<PortDef> ports() {
            return ports;
        }

        public String parseError() {
            return parseError;
        }

        public List<String> uncovered() {
            return uncovered;
        }

        public Map<String, Value> lastOutputs() {
            return lastOutputs;
        }

        public boolean hadSettleWarning() {
            return settleWarning;
        }

        /** Upstream {@code VhdlEntityComponent.getHDLName}: lower-case entity name. */
        public String hdlName() {
            return entityName.toLowerCase(Locale.ROOT);
        }

        /** Upstream {@code getHDLTopName}: entity name plus optional lower-case label suffix. */
        public String hdlTopName() {
            final var l = entityName.toLowerCase(Locale.ROOT);
            return label.isBlank() ? l : l + "_" + label.toLowerCase(Locale.ROOT);
        }

        Map<String, Value> evaluate(Map<String, Value> inputs) {
            final var env = new LinkedHashMap<String, Value>();
            for (final var entry : signals.entrySet()) {
                env.put(entry.getKey(), Value.unknown(entry.getValue().width));
            }
            for (final var port : ports) {
                if (!port.input()) {
                    continue;
                }
                final var sig = signals.get(port.name().toLowerCase(Locale.ROOT));
                if (sig == null) {
                    continue;
                }
                final var raw = inputs == null ? null : inputs.get(port.name());
                env.put(sig.name, fitValue(raw, sig.width));
            }
            final int maxIterations = Math.min(512,
                    Math.max(16, assignments.size() * 4 + signals.size() * 2));
            boolean settled = assignments.isEmpty();
            for (var iteration = 0; iteration < maxIterations; iteration++) {
                boolean changed = false;
                for (final var assignment : assignments) {
                    final var target = signals.get(assignment.target.name);
                    if (target == null) {
                        continue;
                    }
                    Value rhs;
                    try {
                        rhs = assignment.expression.eval(env);
                    } catch (RuntimeException exception) {
                        continue;
                    }
                    if (assignment.condition != null) {
                        Value cond;
                        try {
                            cond = assignment.condition.eval(env);
                        } catch (RuntimeException exception) {
                            cond = Value.UNKNOWN;
                        }
                        if (!truthy(cond)) {
                            continue;
                        }
                    }
                    final var current = env.getOrDefault(target.name,
                            Value.unknown(target.width));
                    final var updated = applyTarget(current, target, assignment.target,
                            rhs, env, target);
                    if (!updated.equals(current)) {
                        env.put(target.name, updated);
                        changed = true;
                    }
                }
                if (!changed) {
                    settled = true;
                    break;
                }
            }
            if (!settled) {
                settleWarning = true;
            }
            final var outputs = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (!port.output()) {
                    continue;
                }
                final var sig = signals.get(port.name().toLowerCase(Locale.ROOT));
                outputs.put(port.name(), sig == null ? Value.unknown(port.width)
                        : fitValue(env.get(sig.name), sig.width));
            }
            lastOutputs = Collections.unmodifiableMap(outputs);
            return new LinkedHashMap<>(outputs);
        }

        private Value applyTarget(Value current, VhdlSignal target, VhdlTarget ref,
                Value rhs, Map<String, Value> env, VhdlSignal sig) {
            if (ref.kind == VhdlTargetKind.WHOLE) {
                return fitValue(rhs, target.width);
            }
            if (ref.kind == VhdlTargetKind.BIT) {
                final int bit = offsetOf(sig, ref.high);
                if (bit < 0 || bit >= target.width) {
                    return current;
                }
                return current.set(bit, bitValue(fitValue(rhs, 1), 0));
            }
            if (ref.kind == VhdlTargetKind.SLICE) {
                final int width = ref.high - ref.low + 1;
                if (width < 1) {
                    return current;
                }
                final var fitted = fitValue(rhs, width);
                var result = current;
                for (var i = 0; i < width; i++) {
                    final int idx = ref.downto ? ref.low + i : ref.low + i;
                    final int bit = offsetOf(sig, idx);
                    if (bit < 0 || bit >= target.width) {
                        continue;
                    }
                    result = result.set(bit, fitted.get(i));
                }
                return result;
            }
            return current;
        }

        private static int offsetOf(VhdlSignal sig, int index) {
            if (sig.downto) {
                return index - sig.lsb;
            }
            return sig.lsb - index;
        }

        private static Value.Signal bitValue(Value value, int index) {
            return value.get(index);
        }
    }

    enum VhdlTargetKind {
        WHOLE,
        BIT,
        SLICE
    }

    static final class VhdlTarget {
        String name;
        VhdlTargetKind kind = VhdlTargetKind.WHOLE;
        int high;
        int low;
        boolean downto = true;

        VhdlTarget(String name) {
            this.name = name;
        }
    }

    static final class VhdlSignal {
        final String name;
        final int width;
        final int msb;
        final int lsb;
        final boolean downto;
        final Direction direction;

        VhdlSignal(String name, int width, int msb, int lsb, boolean downto,
                Direction direction) {
            this.name = name.toLowerCase(Locale.ROOT);
            this.width = width;
            this.msb = msb;
            this.lsb = lsb;
            this.downto = downto;
            this.direction = direction;
        }
    }

    static final class VhdlAssignment {
        final VhdlTarget target;
        final VhdlExpr expression;
        final VhdlExpr condition;

        VhdlAssignment(VhdlTarget target, VhdlExpr expression, VhdlExpr condition) {
            this.target = target;
            this.expression = expression;
            this.condition = condition;
        }
    }

    /** State/parse result and evaluator of a BLIF Component. */
    public static final class BlifCircuitState {
        private final String content;
        private final String modelName;
        private final List<PortDef> ports;
        private final List<PortDef> inputs;
        private final List<PortDef> outputs;
        private final String parseError;
        private final List<String> uncovered;
        private final BlifModel model;
        private final Set<String> symbolTable;
        private Map<String, Value> lastOutputs = Map.of();

        BlifCircuitState(String content, String modelName, List<PortDef> ports,
                List<PortDef> inputs, List<PortDef> outputs, String parseError,
                List<String> uncovered, BlifModel model) {
            this.content = content;
            this.modelName = modelName == null ? "" : modelName;
            this.ports = List.copyOf(ports);
            this.inputs = List.copyOf(inputs);
            this.outputs = List.copyOf(outputs);
            this.parseError = parseError;
            this.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
            this.model = model;
            this.symbolTable = model == null
                    ? Set.of() : Collections.unmodifiableSet(model.signalNames());
        }

        public String content() {
            return content;
        }

        public String name() {
            return modelName;
        }

        public String modelName() {
            return modelName;
        }

        public List<PortDef> ports() {
            return ports;
        }

        public List<PortDef> inputs() {
            return inputs;
        }

        public List<PortDef> outputs() {
            return outputs;
        }

        public String parseError() {
            return parseError;
        }

        public List<String> uncovered() {
            return uncovered;
        }

        public boolean hasSequentialCells() {
            return false;
        }

        /** Combinational BLIF has no sequential state, so reset is a no-op. */
        public void reset() {
        }

        public Set<String> symbols() {
            return symbolTable;
        }

        public BlifModel model() {
            return model;
        }

        /** Deterministic BLIF text for this component (or its original content if invalid). */
        public String toBlif() {
            if (model == null || model.parseError() != null) {
                return content;
            }
            return model.toBlif();
        }

        public String generate() {
            return toBlif();
        }

        public Map<String, Value> lastOutputs() {
            return lastOutputs;
        }

        Map<String, Value> evaluate(Map<String, Value> in) {
            final var result = new LinkedHashMap<String, Value>();
            if (model == null || model.parseError() != null) {
                for (final var port : outputs) {
                    result.put(port.name(), Value.unknown(port.width));
                }
                lastOutputs = Collections.unmodifiableMap(result);
                return new LinkedHashMap<>(result);
            }
            final var signals = new LinkedHashMap<String, Value.Signal>();
            for (final var port : inputs) {
                final var value = fitValue(in == null ? null : in.get(port.name()), port.width);
                for (var bit = 0; bit < port.width; bit++) {
                    final var pin = port.width == 1 ? port.name() : port.name() + "[" + bit + "]";
                    signals.put(pin, value.get(bit));
                }
            }
            final var evaluated = model.evaluateSignals(signals);
            for (final var port : outputs) {
                var out = Value.unknown(port.width);
                for (var bit = 0; bit < port.width; bit++) {
                    final var pin = port.width == 1 ? port.name() : port.name() + "[" + bit + "]";
                    final var signal = evaluated.getOrDefault(pin, Value.Signal.FALSE);
                    out = out.set(bit, signal);
                }
                result.put(port.name(), out);
            }
            lastOutputs = Collections.unmodifiableMap(result);
            return new LinkedHashMap<>(result);
        }
    }

    /** State and evaluator of a TCL REDS console or a TCL generic component. */
    public static final class TclState {
        private final String componentName;
        private final String contentFile;
        private final String interfaceContent;
        private final String script;
        private final List<PortDef> ports;
        private final String parseError;
        private final List<String> uncovered;
        private final TclRestrictedInterpreter interpreter;
        private final TclExecutionService controlledExecutor;
        private TclService service;
        private Value previousClock = Value.UNKNOWN;
        private long evaluations;
        private long ticks;
        private Map<String, Value> lastInputs = Map.of();
        private Map<String, Value> lastOutputs;
        private String lastError = "";
        private final boolean hasClockPort;

        TclState(String componentName, String contentFile, String interfaceContent, String script,
                List<PortDef> ports, String parseError, List<String> uncovered,
                TclService service) {
            this.componentName = componentName;
            this.contentFile = contentFile == null ? "" : contentFile;
            this.interfaceContent = interfaceContent == null ? "" : interfaceContent;
            this.script = script == null ? "" : script;
            this.ports = List.copyOf(ports);
            this.parseError = parseError;
            this.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
            this.service = service;
            this.interpreter = new TclRestrictedInterpreter();
            this.controlledExecutor = new TclExecutionService();
            this.hasClockPort = ports.stream().anyMatch(p -> p.name().equals("sysclk_i"));
            final var outputs = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (port.output()) {
                    outputs.put(port.name(), Value.unknown(port.width));
                }
            }
            this.lastOutputs = Collections.unmodifiableMap(outputs);
        }

        public String componentName() {
            return componentName;
        }

        public String contentFile() {
            return contentFile;
        }

        public String interfaceContent() {
            return interfaceContent;
        }

        public String script() {
            return script;
        }

        public List<PortDef> ports() {
            return ports;
        }

        public String parseError() {
            return parseError;
        }

        public List<String> uncovered() {
            return uncovered;
        }

        public boolean hasClockPort() {
            return hasClockPort;
        }

        public Value previousClock() {
            return previousClock;
        }

        public long evaluations() {
            return evaluations;
        }

        public long ticks() {
            return ticks;
        }

        public Map<String, Value> lastInputs() {
            return lastInputs;
        }

        public Map<String, Value> lastOutputs() {
            return lastOutputs;
        }

        public String lastError() {
            return lastError;
        }

        public TclService service() {
            return service;
        }

        public void setService(TclService service) {
            this.service = service;
        }

        public TclRestrictedInterpreter interpreter() {
            return interpreter;
        }

        /** Executes a command through the restricted in-process interpreter only. */
        public TclResult runRestricted(String command) {
            return interpreter.execute(command);
        }

        /**
         * Bounded controlled execution service backed by {@link TclInterpreter}. Exposed so
         * callers can set/get persistent variables, configure/inspect the bounded history ring or
         * invoke {@link TclExecutionService#execute(String)} directly.
         */
        public TclExecutionService executionService() {
            return controlledExecutor;
        }

        public List<TclExecutionResult> executionHistory() {
            return controlledExecutor.history();
        }

        public TclExecutionResult lastExecution() {
            return controlledExecutor.lastResult();
        }

        public void setExecutionVariable(String name, String value) {
            controlledExecutor.setVariable(name, value);
        }

        public String getExecutionVariable(String name) {
            return controlledExecutor.getVariable(name);
        }

        public boolean hasExecutionVariable(String name) {
            return controlledExecutor.hasVariable(name);
        }

        /**
         * Executes a script line/script through the bounded {@link TclInterpreter} using the
         * current input values. Input ports are injected as Tcl variables using their binary,
         * four-state port strings; output port variables are published back to the component
         * outputs on success. Errors are reported in the returned result and in
         * {@link #lastError()} without throwing.
         */
        public TclExecutionResult executeScript(String script) {
            return executeScriptInternal(script, null);
        }

        /** Alias of {@link #executeScript(String)} for REDS console line execution. */
        public TclExecutionResult executeLine(String line) {
            return executeScriptInternal(line, null);
        }

        /**
         * Same as {@link #executeScript(String)} but injects the supplied port input values
         * (missing input ports become UNKNOWN) instead of the last evaluated inputs.
         */
        public TclExecutionResult executeScript(String script, Map<String, Value> inputs) {
            return executeScriptInternal(script, inputs);
        }

        private TclExecutionResult executeScriptInternal(String scriptText,
                Map<String, Value> suppliedInputs) {
            final var currentOutputs = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (port.output()) {
                    currentOutputs.put(port.name(), lastOutputs.getOrDefault(port.name(),
                            Value.unknown(port.width())));
                }
            }
            for (final var port : ports) {
                if (port.isInput()) {
                    Value raw;
                    if (suppliedInputs != null && suppliedInputs.containsKey(port.name())) {
                        raw = suppliedInputs.get(port.name());
                    } else if (suppliedInputs == null && lastInputs.containsKey(port.name())) {
                        raw = lastInputs.get(port.name());
                    } else {
                        raw = Value.unknown(port.width());
                    }
                    final var binary = fitValue(raw, port.width()).toBinaryString();
                    controlledExecutor.setVariable(port.name(), binary);
                    interpreter.variables().put(port.name(), binary);
                }
            }
            for (final var entry : currentOutputs.entrySet()) {
                final var binary = entry.getValue().toBinaryString();
                controlledExecutor.setVariable(entry.getKey(), binary);
                interpreter.variables().put(entry.getKey(), binary);
            }
            final var result = controlledExecutor.execute(scriptText);
            if (!result.ok()) {
                lastError = result.error();
                return result.withOutputs(currentOutputs);
            }
            lastError = "";
            final var published = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (port.output()) {
                    final var raw = controlledExecutor.getVariable(port.name());
                    interpreter.variables().put(port.name(), raw);
                    published.put(port.name(), parseLogicString(raw, port.width()));
                }
            }
            lastOutputs = Collections.unmodifiableMap(published);
            return result.withOutputs(published);
        }

        Map<String, Value> evaluate(Map<String, Value> inputs) {
            final var fitted = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (port.input()) {
                    fitted.put(port.name(),
                            fitValue(inputs == null ? null : inputs.get(port.name()), port.width));
                }
            }
            lastInputs = Collections.unmodifiableMap(new LinkedHashMap<>(fitted));
            evaluations++;
            boolean newTick;
            if (hasClockPort) {
                final var current = fitValue(fitted.get("sysclk_i"), 1);
                newTick = !current.equals(previousClock);
                previousClock = current;
            } else {
                newTick = true;
            }
            if (!newTick) {
                return new LinkedHashMap<>(lastOutputs);
            }
            ticks++;
            final var outputs = new LinkedHashMap<String, Value>();
            for (final var port : ports) {
                if (port.output()) {
                    outputs.put(port.name(), lastOutputs.getOrDefault(port.name(),
                            Value.unknown(port.width)));
                }
            }
            if (service != null) {
                final var exchange = new TclExchange(ports, fitted, outputNames(),
                        contentFile, interfaceContent, script, evaluations, ticks, true);
                try {
                    final var supplied = service.evaluate(exchange);
                    lastError = "";
                    if (supplied != null) {
                        for (final var port : ports) {
                            if (!port.output()) {
                                continue;
                            }
                            if (supplied.containsKey(port.name())) {
                                outputs.put(port.name(),
                                        fitValue(supplied.get(port.name()), port.width));
                            }
                        }
                    }
                } catch (RuntimeException exception) {
                    lastError = String.valueOf(exception.getMessage());
                }
            } else if (!script.isBlank()) {
                final var result = executeScriptInternal(script, fitted);
                if (result.ok()) {
                    outputs.clear();
                    outputs.putAll(lastOutputs);
                }
            } else {
                for (final var port : ports) {
                    if (port.output()) {
                        outputs.put(port.name(), Value.unknown(port.width));
                    }
                }
            }
            lastOutputs = Collections.unmodifiableMap(outputs);
            return new LinkedHashMap<>(outputs);
        }

        private List<String> outputNames() {
            final var names = new ArrayList<String>();
            for (final var port : ports) {
                if (port.output()) {
                    names.add(port.name());
                }
            }
            return names;
        }
    }

    /** A created component: node, port layout, normalized attributes, state and gap report. */
    public static final class Definition {
        private final String componentName;
        private final String library;
        private final String id;
        private final ComponentNode node;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, PortDef> portsByLowerName;
        private final Map<String, String> attributes;
        private final String content;
        private final String name;
        private final Object state;
        private final List<String> uncovered;

        Definition(String componentName, String library, String id, List<PortDef> ports,
                Map<String, String> attributes, String content, String name, Object state,
                List<String> uncovered) {
            this.componentName = componentName;
            this.library = library;
            this.id = id;
            this.ports = List.copyOf(ports);
            this.attributes = Collections.unmodifiableMap(
                    new LinkedHashMap<>(attributes == null ? Map.of() : attributes));
            this.content = content == null ? "" : content;
            this.name = name == null ? "" : name;
            this.state = state;
            final var byName = new LinkedHashMap<String, PortDef>();
            final var byLower = new LinkedHashMap<String, PortDef>();
            final var inputs = new ArrayList<String>();
            final var outputs = new ArrayList<String>();
            for (final var port : this.ports) {
                byName.put(port.name(), port);
                byLower.putIfAbsent(port.name().toLowerCase(Locale.ROOT), port);
                if (port.input()) {
                    inputs.add(port.name());
                }
                if (port.output()) {
                    outputs.add(port.name());
                }
            }
            this.portsByName = Map.copyOf(byName);
            this.portsByLowerName = Map.copyOf(byLower);
            this.node = new ComponentNode(id, inputs, outputs, inputsMap -> {
                if (state instanceof VhdlEntityState vhdl) {
                    return vhdl.evaluate(inputsMap);
                }
                if (state instanceof BlifCircuitState blif) {
                    return blif.evaluate(inputsMap);
                }
                if (state instanceof TclState tcl) {
                    return tcl.evaluate(inputsMap);
                }
                return Map.of();
            });
            final var allUncovered = new ArrayList<String>();
            allUncovered.addAll(BLIF_GAPS_OR_VHDL_GAPS(componentName, library));
            if (uncovered != null) {
                allUncovered.addAll(uncovered);
            }
            if (state instanceof VhdlEntityState vhdl) {
                allUncovered.addAll(vhdl.uncovered());
            } else if (state instanceof BlifCircuitState blif) {
                allUncovered.addAll(blif.uncovered());
            } else if (state instanceof TclState tcl) {
                allUncovered.addAll(tcl.uncovered());
            }
            this.uncovered = List.copyOf(new LinkedHashSet<>(allUncovered));
        }

        private static List<String> BLIF_GAPS_OR_VHDL_GAPS(String componentName, String library) {
            if (LIB_HDL_IP.equals(library)) {
                return COMPONENT_BLIF.equals(componentName) ? BLIF_GAPS : VHDL_GAPS;
            }
            return TCL_GAPS;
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
            final var exact = portsByName.get(name);
            if (exact != null) {
                return exact;
            }
            return portsByLowerName.get(name.toLowerCase(Locale.ROOT));
        }

        /** Normalized effective component attributes, including serialized content. */
        public Map<String, String> attributes() {
            return attributes;
        }

        /** Attributes that upstream writes to project files (simName is transient). */
        public Map<String, String> savedAttributes() {
            final var copy = new LinkedHashMap<>(attributes);
            if (COMPONENT_VHDL_ENTITY.equals(componentName)) {
                copy.remove("simname");
            }
            return Collections.unmodifiableMap(copy);
        }

        public String content() {
            return content;
        }

        public String name() {
            return name;
        }

        public Object state() {
            return state;
        }

        public <T> T stateAs(Class<T> type) {
            Objects.requireNonNull(type, "type must not be null");
            return type.isInstance(state) ? type.cast(state) : null;
        }

        public VhdlEntityState vhdl() {
            return stateAs(VhdlEntityState.class);
        }

        public BlifCircuitState blif() {
            return stateAs(BlifCircuitState.class);
        }

        public TclState tcl() {
            return stateAs(TclState.class);
        }

        public boolean isTcl() {
            return state instanceof TclState;
        }

        /**
         * Executes a script through the bounded Tcl controlled execution service using the
         * component's current input values, publishing output port variables on success.
         * Non-TCL components return a deterministic failed result instead of throwing.
         */
        public TclExecutionResult executeTcl(String script) {
            final TclState tcl = stateAs(TclState.class);
            if (tcl == null) {
                return TclExecutionResult.failure(
                        "component is not a TCL component: " + componentName, script);
            }
            return tcl.executeScript(script);
        }

        /** Overload injecting explicit input port values into the Tcl variables. */
        public TclExecutionResult executeTcl(String script, Map<String, Value> inputs) {
            final TclState tcl = stateAs(TclState.class);
            if (tcl == null) {
                return TclExecutionResult.failure(
                        "component is not a TCL component: " + componentName, script);
            }
            return tcl.executeScript(script, inputs);
        }

        /** Controlled execution service of a TCL component, or null for other components. */
        public TclExecutionService tclExecutionService() {
            final TclState tcl = stateAs(TclState.class);
            return tcl == null ? null : tcl.executionService();
        }

        public void setTclVariable(String name, String value) {
            final TclState tcl = stateAs(TclState.class);
            if (tcl != null) {
                tcl.setExecutionVariable(name, value);
            }
        }

        public String getTclVariable(String name) {
            final TclState tcl = stateAs(TclState.class);
            return tcl == null ? "" : tcl.getExecutionVariable(name);
        }

        public List<String> uncovered() {
            return uncovered;
        }

        /** Runs a temporary structural/parse self-check against this created definition. */
        public SelfCheckResult selfCheck() {
            final var checks = new ArrayList<String>();
            final var failures = new ArrayList<String>();
            try {
                final var expectedInputs = new ArrayList<String>();
                final var expectedOutputs = new ArrayList<String>();
                for (final var port : ports) {
                    if (port.input()) {
                        expectedInputs.add(port.name());
                    }
                    if (port.output()) {
                        expectedOutputs.add(port.name());
                    }
                }
                if (!expectedInputs.equals(node.inputs())
                        || !expectedOutputs.equals(node.outputs())) {
                    failures.add("node port lists do not match ports");
                } else {
                    checks.add("node ports match port definitions");
                }
                final var probeInputs = new LinkedHashMap<String, Value>();
                for (final var port : ports) {
                    if (port.input()) {
                        probeInputs.put(port.name(), Value.unknown(port.width));
                    }
                }
                final var result = node.evaluate(probeInputs);
                var okOutputs = true;
                for (final var port : ports) {
                    if (!port.output()) {
                        continue;
                    }
                    final var value = result.get(port.name());
                    if (value == null || value.width() != port.width) {
                        okOutputs = false;
                        failures.add("output " + port.name() + " missing or wrong width");
                    }
                }
                if (okOutputs) {
                    checks.add("temporary evaluate returns all output port widths");
                }
                if (state instanceof VhdlEntityState vhdl && vhdl.parseError() != null) {
                    failures.add("VHDL parse error: " + vhdl.parseError());
                }
                if (state instanceof BlifCircuitState blif && blif.parseError() != null) {
                    failures.add("BLIF parse error: " + blif.parseError());
                }
                if (state instanceof TclState tcl && tcl.parseError() != null) {
                    failures.add("TCL interface parse error: " + tcl.parseError());
                }
            } catch (RuntimeException exception) {
                failures.add("self-check exception: " + exception.getMessage());
            }
            return new SelfCheckResult(failures.isEmpty(), checks, failures, uncovered);
        }

        @Override
        public String toString() {
            return "Definition{componentName=" + componentName + ", id=" + id
                    + ", ports=" + ports.size() + ", node=" + node + "}";
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Factories

    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    /**
     * Creates one of the four HDL-IP/TCL components.
     *
     * @param componentName upstream component name, e.g. {@code "VHDL Entity"}
     * @param id stable component id
     * @param attributes component attributes keyed like upstream ({@code Content}, {@code Label},
     *     {@code Label Font}, {@code Label Visibility}, {@code filePath}, {@code content}), plus
     *     the mobile-only {@code script} and {@code service} attributes for TCL components
     * @throws IllegalArgumentException for an unknown component, invalid id or invalid attribute
     */
    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        final var compact = compact(componentName);
        return switch (compact) {
            case "vhdlentity", "vhdlentitycomponent", "vhdentity", "vhdl" ->
                    createVhdlEntity(id, attrs, attributes);
            case "blif", "blifcomponent", "blifcircuit", "blifcircuitcomponent" ->
                    createBlif(id, attrs, attributes);
            case "tclconsolereds", "tclredsconsole", "tclreds", "redsconsole" ->
                    createTclReds(id, attrs, attributes);
            case "tclgeneric", "tclgenericcomponent" ->
                    createTclGeneric(id, attrs, attributes);
            default -> throw new IllegalArgumentException(
                    "Unsupported HDL/TCL component: " + componentName);
        };
    }

    // ---------------------------------------------------------------------------------------------
    // VHDL Entity

    private static Definition createVhdlEntity(String id, Map<String, String> attrs,
            Map<String, ?> rawAttributes) {
        final var content = attrs.getOrDefault("content",
                attrs.getOrDefault("vhdlcontent", attrs.getOrDefault("source", VHDL_TEMPLATE)));
        final var label = attrs.getOrDefault("label", "");
        final var parsed = VhdlParser.parse(content, label);
        final var state = new VhdlEntityState(content, parsed.entityName, parsed.libraries,
                parsed.architecture, label, parsed.ports, parsed.signals, parsed.assignments,
                parsed.parseError, parsed.uncovered);
        final var serialized = new LinkedHashMap<String, String>(attrs);
        serialized.put("content", content);
        serialized.put("label", label);
        if (!serialized.containsKey("simname")) {
            serialized.put("simname", "");
        }
        final var uncovered = new ArrayList<String>();
        if (parsed.parseError != null) {
            uncovered.add("VHDL parse error: " + parsed.parseError);
        }
        uncovered.addAll(parsed.uncovered);
        return new Definition(COMPONENT_VHDL_ENTITY, LIB_HDL_IP, id, parsed.ports, serialized,
                content, parsed.entityName, state, uncovered);
    }

    private static final String VHDL_TEMPLATE = """
            --------------------------------------------------------------------------------
            -- HEIG-VD, institute REDS, 1400 Yverdon-les-Bains
            -- Project :
            -- File    :
            -- Autor   :
            -- Date    :
            --
            --------------------------------------------------------------------------------
            -- Description :
            --
            --------------------------------------------------------------------------------

            library ieee;
              use ieee.std_logic_1164.all;
              --use ieee.numeric_std.all;

            entity VHDL_Component is
              port(
              ------------------------------------------------------------------------------
              --Insert input ports below
                horloge_i  : in  std_logic;                    -- input bit example
                val_i      : in  std_logic_vector(3 downto 0); -- input vector example
              ------------------------------------------------------------------------------
              --Insert output ports below
                max_o      : out std_logic;                    -- output bit example
                cpt_o      : out std_logic_vector(3 downto 0)  -- output vector example
                );
            end VHDL_Component;

            --------------------------------------------------------------------------------
            --Complete your VHDL description below
            architecture type_architecture of VHDL_Component is


            begin


            end type_architecture;
            """;

    static final class VhdlParseResult {
        String entityName = "";
        String libraries = "";
        String architecture = "";
        String parseError;
        List<PortDef> ports = List.of();
        Map<String, VhdlSignal> signals = Map.of();
        List<VhdlAssignment> assignments = List.of();
        List<String> uncovered = List.of();
    }

    private static final class VhdlParser {
        private static final class Fatal extends Exception {
            Fatal(String message) {
                super(message);
            }
        }

        private static final class PortTemp {
            String name;
            Direction direction;
            int width;
            int msb;
            int lsb;
            boolean downto;
            int inputIndex = -1;
            int outputIndex = -1;
        }

        static VhdlParseResult parse(String sourceText, String label) {
            final var result = new VhdlParseResult();
            final var uncovered = new ArrayList<String>();
            final var inputs = new ArrayList<PortTemp>();
            final var outputs = new ArrayList<PortTemp>();
            try {
                if (sourceText == null) {
                    throw new Fatal("empty VHDL source");
                }
                if (sourceText.length() > MAX_CONTENT_CHARS) {
                    throw new Fatal("VHDL content exceeds " + MAX_CONTENT_CHARS + " characters");
                }
                final var source = stripVhdlComments(sourceText);
                final var entityKw = findKeyword(source, "entity", 0);
                if (entityKw < 0) {
                    throw new Fatal("cannot find entity declaration");
                }
                var pos = skipWs(source, entityKw + 6);
                final var nameStart = pos;
                pos = readIdentifierEnd(source, pos);
                if (pos == nameStart) {
                    throw new Fatal("entity name missing");
                }
                final var entityName = source.substring(nameStart, pos);
                pos = skipWs(source, pos);
                if (!matchesWordAt(source, pos, "is")) {
                    throw new Fatal("expected 'is' after entity name");
                }
                pos = skipWs(source, pos + 2);
                final var endIdx = findEntityEnd(source, pos, entityName);
                if (endIdx < 0) {
                    throw new Fatal("cannot find matching end of entity " + entityName);
                }
                final var entityBody = source.substring(pos, endIdx);
                final int endClauseSemicolon = source.indexOf(';', endIdx);
                final int afterEntityEnd = endClauseSemicolon < 0
                        ? endIdx + 3 : endClauseSemicolon + 1;
                var candidateEntity = findKeyword(source, "entity", afterEntityEnd);
                while (candidateEntity >= 0) {
                    var candidatePos = skipWs(source, candidateEntity + 6);
                    final int candidateNameStart = candidatePos;
                    candidatePos = readIdentifierEnd(source, candidatePos);
                    candidatePos = skipWs(source, candidatePos);
                    if (candidatePos > candidateNameStart
                            && matchesWordAt(source, candidatePos, "is")) {
                        throw new Fatal("duplicated entity declaration");
                    }
                    candidateEntity = findKeyword(source, "entity", candidateEntity + 6);
                }
                result.entityName = entityName;
                result.libraries = parseVhdlLibraries(source.substring(0, entityKw));

                final var portStart = findKeyword(entityBody, "port", 0);
                if (portStart >= 0) {
                    final var open = skipWs(entityBody, portStart + 4);
                    if (open < entityBody.length() && entityBody.charAt(open) == '(') {
                        final int close = matchingParen(entityBody, open);
                        if (close < 0) {
                            throw new Fatal("unterminated port declaration");
                        }
                        parsePortClause(entityBody.substring(open + 1, close), inputs, outputs,
                                uncovered);
                    }
                } else {
                    final var genericStart = findKeyword(entityBody, "generic", 0);
                    if (genericStart >= 0) {
                        uncovered.add("VHDL generic clause is not evaluated");
                    }
                }

                final var signalMap = new LinkedHashMap<String, VhdlSignal>();
                for (final var input : inputs) {
                    input.inputIndex = inputs.indexOf(input);
                    signalMap.put(input.name.toLowerCase(Locale.ROOT),
                            new VhdlSignal(input.name, input.width, input.msb, input.lsb,
                                    input.downto, input.direction));
                }
                for (final var output : outputs) {
                    output.outputIndex = outputs.indexOf(output);
                    signalMap.put(output.name.toLowerCase(Locale.ROOT),
                            new VhdlSignal(output.name, output.width, output.msb, output.lsb,
                                    output.downto, output.direction));
                }

                final var archStart = findKeyword(source, "architecture", endIdx);
                final var assignments = new ArrayList<VhdlAssignment>();
                if (archStart >= 0) {
                    final var archEnd = findLastKeywordEnd(source, "end");
                    final var archTail = archEnd > archStart
                            ? source.substring(archStart, archEnd) : source.substring(archStart);
                    result.architecture = archTail.trim();
                    parseArchitecture(source, archStart, archEnd, signalMap, assignments,
                            uncovered);
                }

                final int maxInputY = inputs.size();
                final int maxOutputY = outputs.size();
                final var ports = new ArrayList<PortDef>();
                for (final var input : inputs) {
                    ports.add(new PortDef(input.name, Direction.INPUT, input.width, 0,
                            COMPONENT_HEIGHT + input.inputIndex * PORT_GAP));
                }
                for (final var output : outputs) {
                    ports.add(new PortDef(output.name, output.direction, output.width,
                            COMPONENT_WIDTH,
                            COMPONENT_HEIGHT + output.outputIndex * PORT_GAP));
                }
                result.ports = List.copyOf(ports);
                result.signals = Collections.unmodifiableMap(signalMap);
                result.assignments = List.copyOf(assignments);
                result.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
                if (maxInputY == 0 && maxOutputY == 0) {
                    // No ports is legal for an entity, nothing further to do.
                }
                return result;
            } catch (Fatal fatal) {
                result.parseError = fatal.getMessage();
                result.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
                final var ports = new ArrayList<PortDef>();
                for (final var input : inputs) {
                    input.inputIndex = inputs.indexOf(input);
                    ports.add(new PortDef(input.name, Direction.INPUT, input.width, 0,
                            COMPONENT_HEIGHT + input.inputIndex * PORT_GAP));
                }
                for (final var output : outputs) {
                    output.outputIndex = outputs.indexOf(output);
                    ports.add(new PortDef(output.name, output.direction, output.width,
                            COMPONENT_WIDTH,
                            COMPONENT_HEIGHT + output.outputIndex * PORT_GAP));
                }
                result.ports = List.copyOf(ports);
                final var signalMap = new LinkedHashMap<String, VhdlSignal>();
                for (final var input : inputs) {
                    signalMap.put(input.name.toLowerCase(Locale.ROOT),
                            new VhdlSignal(input.name, input.width, input.msb, input.lsb,
                                    input.downto, input.direction));
                }
                for (final var output : outputs) {
                    signalMap.put(output.name.toLowerCase(Locale.ROOT),
                            new VhdlSignal(output.name, output.width, output.msb, output.lsb,
                                    output.downto, output.direction));
                }
                result.signals = Collections.unmodifiableMap(signalMap);
                result.assignments = List.of();
                return result;
            }
        }

        private static void parsePortClause(String clause, List<PortTemp> inputs,
                List<PortTemp> outputs, List<String> uncovered) throws Fatal {
            for (final var statement : splitTopLevel(clause, ';')) {
                final var stmt = statement.trim();
                if (stmt.isEmpty()) {
                    continue;
                }
                final int colon = stmt.indexOf(':');
                if (colon < 0) {
                    throw new Fatal("port declaration missing ':'");
                }
                final var namesPart = stmt.substring(0, colon);
                final var rest = stmt.substring(colon + 1).trim();
                final var names = new ArrayList<String>();
                for (final var rawName : namesPart.split(",")) {
                    final var name = rawName.trim();
                    if (!isIdentifier(name)) {
                        throw new Fatal("invalid port name: '" + name + "'");
                    }
                    names.add(name);
                }
                final int modeEnd = readIdentifierEnd(rest, 0);
                if (modeEnd == 0) {
                    throw new Fatal("port declaration missing mode");
                }
                final var mode = rest.substring(0, modeEnd).toLowerCase(Locale.ROOT);
                if (!mode.equals("in") && !mode.equals("out") && !mode.equals("inout")) {
                    throw new Fatal("invalid port mode: " + mode);
                }
                final var typePart = rest.substring(modeEnd).trim();
                final int typeEnd = readIdentifierEnd(typePart, 0);
                if (typeEnd == 0) {
                    throw new Fatal("port declaration missing type");
                }
                final var type = typePart.substring(0, typeEnd).toLowerCase(Locale.ROOT);
                int width;
                int msb = 0;
                int lsb = 0;
                boolean downto = true;
                if (type.equals("std_logic")) {
                    width = 1;
                } else if (type.equals("std_logic_vector")) {
                    var p = skipWs(typePart, typeEnd);
                    if (p >= typePart.length() || typePart.charAt(p) != '(') {
                        throw new Fatal("std_logic_vector requires range");
                    }
                    final int close = matchingParen(typePart, p);
                    if (close < 0) {
                        throw new Fatal("unterminated vector range");
                    }
                    final var range = typePart.substring(p + 1, close).trim()
                            .replaceAll("\\s+", " ");
                    final var rangeParts = range.split(" ");
                    if (rangeParts.length != 3
                            || (!rangeParts[1].equalsIgnoreCase("downto")
                                    && !rangeParts[1].equalsIgnoreCase("to"))) {
                        throw new Fatal("invalid vector range: " + range);
                    }
                    try {
                        msb = Integer.parseInt(rangeParts[0]);
                        lsb = Integer.parseInt(rangeParts[2]);
                    } catch (NumberFormatException exception) {
                        throw new Fatal("invalid vector bounds: " + range);
                    }
                    downto = rangeParts[1].equalsIgnoreCase("downto");
                    width = downto ? msb - lsb + 1 : lsb - msb + 1;
                    if (width < 1 || width > Value.MAX_WIDTH) {
                        throw new Fatal("invalid vector width: " + width);
                    }
                } else {
                    throw new Fatal("unsupported port type: " + type);
                }
                final var direction = mode.equals("in") ? Direction.INPUT
                        : mode.equals("out") ? Direction.OUTPUT : Direction.INOUT;
                for (final var name : names) {
                    final var temp = new PortTemp();
                    temp.name = name;
                    temp.direction = direction;
                    temp.width = width;
                    temp.msb = msb;
                    temp.lsb = lsb;
                    temp.downto = downto;
                    if (direction == Direction.INPUT) {
                        inputs.add(temp);
                    } else {
                        outputs.add(temp);
                    }
                }
            }
        }

        private static void parseArchitecture(String source, int archStart, int archEnd,
                Map<String, VhdlSignal> signals, List<VhdlAssignment> assignments,
                List<String> uncovered) throws Fatal {
            var p = skipWs(source, archStart + "architecture".length());
            final int archNameStart = p;
            p = readIdentifierEnd(source, p);
            if (p == archNameStart) {
                throw new Fatal("architecture name missing");
            }
            p = skipWs(source, p);
            if (!matchesWordAt(source, p, "of")) {
                throw new Fatal("architecture header missing 'of'");
            }
            p = skipWs(source, p + 2);
            p = readIdentifierEnd(source, p);
            p = skipWs(source, p);
            if (matchesWordAt(source, p, "is")) {
                p += 2;
            }
            final int beginIdx = findKeyword(source, "begin", p);
            if (beginIdx < 0 || beginIdx > archEnd) {
                uncovered.add("VHDL architecture has no begin section");
                return;
            }
            final var declarations = source.substring(p, beginIdx);
            parseDeclarations(declarations, signals, uncovered);
            final var body = source.substring(beginIdx + 5, Math.max(beginIdx + 5, archEnd));
            final var env = new LinkedHashMap<String, Value>();
            for (final var entry : signals.entrySet()) {
                env.put(entry.getKey(), Value.unknown(entry.getValue().width));
            }
            for (final var statement : splitTopLevel(body, ';')) {
                final var raw = statement.trim();
                if (raw.isEmpty()) {
                    continue;
                }
                var stmt = raw;
                final int labelColon = findTopLevelColon(stmt);
                if (labelColon > 0) {
                    final var maybeLabel = stmt.substring(0, labelColon).trim();
                    if (isIdentifier(maybeLabel)) {
                        stmt = stmt.substring(labelColon + 1).trim();
                    }
                }
                final var lower = stmt.toLowerCase(Locale.ROOT);
                if (startsKeyword(lower, "process")) {
                    uncovered.add("VHDL process/sequential statements are not evaluated");
                    continue;
                }
                if (startsKeyword(lower, "with")) {
                    uncovered.add("VHDL selected signal assignment (with/select) is not evaluated");
                    continue;
                }
                if (startsKeyword(lower, "assert") || startsKeyword(lower, "wait")) {
                    uncovered.add("VHDL assert/wait statements are not evaluated");
                    continue;
                }
                if (startsKeyword(lower, "component") || startsKeyword(lower, "for")
                        || startsKeyword(lower, "generate") || startsKeyword(lower, "if")
                        || startsKeyword(lower, "case") || startsKeyword(lower, "function")
                        || startsKeyword(lower, "procedure")) {
                    uncovered.add("VHDL concurrent/declarative construct is not evaluated: "
                            + firstWord(stmt));
                    continue;
                }
                final int arrow = findTopLevelOperator(stmt, "<=");
                if (arrow < 0) {
                    if (startsKeyword(lower, "end")) {
                        continue;
                    }
                    if (!startsKeyword(lower, "library") && !startsKeyword(lower, "use")) {
                        uncovered.add("VHDL concurrent statement/instantiation is not evaluated: "
                                + firstWord(stmt));
                    }
                    continue;
                }
                final var targetText = stmt.substring(0, arrow).trim();
                final var exprText = stmt.substring(arrow + 2).trim();
                final var target = parseTarget(targetText, signals, uncovered);
                if (target == null) {
                    continue;
                }
                try {
                    final var expression = parseConditionalExpression(exprText, signals, env,
                            uncovered);
                    assignments.add(new VhdlAssignment(target, expression, null));
                } catch (VhdlExpressionParser.ParseFailure failure) {
                    uncovered.add("VHDL assignment not evaluated (" + failure.getMessage()
                            + "): " + compactWhitespace(stmt));
                }
            }
        }

        private static VhdlExpr parseConditionalExpression(String text,
                Map<String, VhdlSignal> signals, Map<String, Value> env,
                List<String> uncovered) throws VhdlExpressionParser.ParseFailure {
            final int when = findTopLevelKeyword(text, "when");
            if (when < 0) {
                return new VhdlExpressionParser(text, signals, env, uncovered).parse();
            }
            final var valueText = text.substring(0, when).trim();
            final var rest = text.substring(when + 4).trim();
            final int elseIdx = findTopLevelKeyword(rest, "else");
            if (elseIdx < 0) {
                throw new VhdlExpressionParser.ParseFailure(
                        "conditional assignment is missing 'else'");
            }
            final var condText = rest.substring(0, elseIdx).trim();
            final var elseText = rest.substring(elseIdx + 4).trim();
            final var value = new VhdlExpressionParser(valueText, signals, env, uncovered)
                    .parse();
            final var cond = new VhdlExpressionParser(condText, signals, env, uncovered).parse();
            final var otherwise = parseConditionalExpression(elseText, signals, env, uncovered);
            return values -> truthy(cond.eval(values)) ? value.eval(values)
                    : otherwise.eval(values);
        }

        private static int findTopLevelKeyword(String text, String keyword) {
            boolean inString = false;
            boolean inChar = false;
            var depth = 0;
            for (var i = 0; i + keyword.length() <= text.length(); i++) {
                final char c = text.charAt(i);
                if (inString) {
                    if (c == '"') {
                        inString = false;
                    }
                    continue;
                }
                if (inChar) {
                    if (c == '\'') {
                        inChar = false;
                    }
                    continue;
                }
                if (c == '"') {
                    inString = true;
                    continue;
                }
                if (c == '\'') {
                    inChar = true;
                    continue;
                }
                if (c == '(') {
                    depth++;
                } else if (c == ')') {
                    depth = Math.max(0, depth - 1);
                } else if (depth == 0 && text.regionMatches(true, i, keyword, 0, keyword.length())) {
                    final boolean leftOk = i == 0
                            || !(Character.isLetterOrDigit(text.charAt(i - 1))
                                    || text.charAt(i - 1) == '_');
                    final int end = i + keyword.length();
                    final boolean rightOk = end >= text.length()
                            || !(Character.isLetterOrDigit(text.charAt(end))
                                    || text.charAt(end) == '_');
                    if (leftOk && rightOk) {
                        return i;
                    }
                }
            }
            return -1;
        }

        private static void parseDeclarations(String declarations, Map<String, VhdlSignal> signals,
                List<String> uncovered) {
            for (final var raw : splitTopLevel(declarations, ';')) {
                final var stmt = raw.trim();
                if (stmt.isEmpty()) {
                    continue;
                }
                final var lower = stmt.toLowerCase(Locale.ROOT);
                if (startsKeyword(lower, "signal")) {
                    try {
                        final int colon = stmt.indexOf(':');
                        if (colon < 0) {
                            throw new Fatal("signal declaration missing ':'");
                        }
                        final var namesPart = stmt.substring("signal".length(), colon).trim();
                        final var typePart = stmt.substring(colon + 1).trim();
                        final var typeEnd = readIdentifierEnd(typePart, 0);
                        final var type = typePart.substring(0, typeEnd).toLowerCase(Locale.ROOT);
                        int width = 1;
                        int msb = 0;
                        int lsb = 0;
                        boolean downto = true;
                        if (type.equals("std_logic_vector")) {
                            var p = skipWs(typePart, typeEnd);
                            if (p >= typePart.length() || typePart.charAt(p) != '(') {
                                throw new Fatal("signal vector range missing");
                            }
                            final int close = matchingParen(typePart, p);
                            final var range = typePart.substring(p + 1, close).trim()
                                    .replaceAll("\\s+", " ");
                            final var parts = range.split(" ");
                            if (parts.length != 3) {
                                throw new Fatal("invalid signal range: " + range);
                            }
                            msb = Integer.parseInt(parts[0]);
                            lsb = Integer.parseInt(parts[2]);
                            downto = parts[1].equalsIgnoreCase("downto");
                            width = downto ? msb - lsb + 1 : lsb - msb + 1;
                            if (width < 1 || width > Value.MAX_WIDTH) {
                                throw new Fatal("invalid signal width: " + width);
                            }
                        } else if (!type.equals("std_logic")) {
                            throw new Fatal("unsupported signal type: " + type);
                        }
                        for (final var name : namesPart.split(",")) {
                            final var trimmed = name.trim();
                            if (isIdentifier(trimmed)) {
                                signals.putIfAbsent(trimmed.toLowerCase(Locale.ROOT),
                                        new VhdlSignal(trimmed, width, msb, lsb, downto,
                                                Direction.INOUT));
                            }
                        }
                    } catch (RuntimeException | Fatal exception) {
                        uncovered.add("VHDL signal declaration not evaluated: "
                                + compactWhitespace(stmt));
                    }
                } else if (startsKeyword(lower, "constant") || startsKeyword(lower, "type")
                        || startsKeyword(lower, "function") || startsKeyword(lower, "procedure")) {
                    uncovered.add("VHDL declaration is not evaluated: " + firstWord(stmt));
                }
            }
        }

        private static VhdlTarget parseTarget(String text, Map<String, VhdlSignal> signals,
                List<String> uncovered) {
            final var t = text.trim();
            var p = readIdentifierEnd(t, 0);
            if (p == 0) {
                uncovered.add("VHDL assignment target is not an identifier: " + t);
                return null;
            }
            final var target = new VhdlTarget(t.substring(0, p).toLowerCase(Locale.ROOT));
            if (!signals.containsKey(target.name)) {
                uncovered.add("VHDL assignment target is not declared: " + target.name);
                return null;
            }
            p = skipWs(t, p);
            if (p < t.length() && t.charAt(p) == '(') {
                final int close = matchingParen(t, p);
                if (close < 0) {
                    uncovered.add("VHDL assignment target has unterminated index");
                    return null;
                }
                final var inside = t.substring(p + 1, close).trim()
                        .replaceAll("\\s+", " ");
                final var down = inside.toLowerCase(Locale.ROOT).indexOf(" downto ");
                if (down >= 0) {
                    final var hi = inside.substring(0, down).trim();
                    final var lo = inside.substring(down + 8).trim();
                    try {
                        target.kind = VhdlTargetKind.SLICE;
                        target.high = Integer.parseInt(hi);
                        target.low = Integer.parseInt(lo);
                        target.downto = true;
                    } catch (NumberFormatException exception) {
                        uncovered.add("VHDL assignment slice is not constant: " + inside);
                        return null;
                    }
                } else {
                    try {
                        target.kind = VhdlTargetKind.BIT;
                        target.high = Integer.parseInt(inside);
                        target.low = target.high;
                    } catch (NumberFormatException exception) {
                        uncovered.add("VHDL assignment bit index is not constant: " + inside);
                        return null;
                    }
                }
            }
            return target;
        }

        private static String parseVhdlLibraries(String text) {
            final var result = new StringBuilder();
            final var parts = splitTopLevel(text, ';');
            for (final var part : parts) {
                final var stmt = part.trim();
                if (stmt.isEmpty()) {
                    continue;
                }
                final var lower = stmt.toLowerCase(Locale.ROOT);
                if (startsKeyword(lower, "library") || startsKeyword(lower, "use")) {
                    result.append(compactWhitespace(stmt)).append('\n');
                }
            }
            return result.toString();
        }

        private static String stripVhdlComments(String source) {
            final var result = new StringBuilder(source.length());
            boolean inString = false;
            for (var i = 0; i < source.length(); i++) {
                final char c = source.charAt(i);
                if (inString) {
                    result.append(c);
                    if (c == '"') {
                        inString = false;
                    }
                    continue;
                }
                if (c == '"') {
                    inString = true;
                    result.append(c);
                } else if (c == '-' && i + 1 < source.length() && source.charAt(i + 1) == '-') {
                    while (i < source.length() && source.charAt(i) != '\n'
                            && source.charAt(i) != '\r') {
                        i++;
                    }
                    if (i < source.length()) {
                        result.append(source.charAt(i));
                    }
                } else {
                    result.append(c);
                }
            }
            return result.toString();
        }

        private static int findEntityEnd(String source, int from, String entityName) {
            var pos = from;
            while (true) {
                final int end = findKeyword(source, "end", pos);
                if (end < 0) {
                    return -1;
                }
                var p = skipWs(source, end + 3);
                if (matchesWordAt(source, p, "entity")) {
                    p = skipWs(source, p + 6);
                }
                final int nameStart = p;
                p = readIdentifierEnd(source, p);
                final var name = source.substring(nameStart, p);
                p = skipWs(source, p);
                if ((name.isEmpty() || name.equalsIgnoreCase(entityName))
                        && p < source.length() && source.charAt(p) == ';') {
                    return end;
                }
                pos = end + 3;
            }
        }

        private static int findLastKeywordEnd(String source, String keyword) {
            var pos = 0;
            int last = -1;
            while (true) {
                final int found = findKeyword(source, keyword, pos);
                if (found < 0) {
                    break;
                }
                last = found;
                pos = found + keyword.length();
            }
            return last < 0 ? source.length() : last;
        }

        private static int findTopLevelColon(String s) {
            boolean inString = false;
            int depth = 0;
            for (var i = 0; i < s.length(); i++) {
                final char c = s.charAt(i);
                if (c == '"') {
                    inString = !inString;
                } else if (!inString) {
                    if (c == '(') {
                        depth++;
                    } else if (c == ')') {
                        depth = Math.max(0, depth - 1);
                    } else if (c == ':' && depth == 0) {
                        if (i + 1 < s.length() && s.charAt(i + 1) == '=') {
                            continue;
                        }
                        return i;
                    } else if (c == '<' && depth == 0) {
                        return -1;
                    }
                }
            }
            return -1;
        }

        private static int findTopLevelOperator(String s, String op) {
            boolean inString = false;
            boolean inChar = false;
            int depth = 0;
            for (var i = 0; i + op.length() <= s.length(); i++) {
                final char c = s.charAt(i);
                if (inString) {
                    if (c == '"') {
                        inString = false;
                    }
                    continue;
                }
                if (inChar) {
                    if (c == '\'') {
                        inChar = false;
                    }
                    continue;
                }
                if (c == '"') {
                    inString = true;
                    continue;
                }
                if (c == '\'') {
                    inChar = true;
                    continue;
                }
                if (c == '(') {
                    depth++;
                } else if (c == ')') {
                    depth = Math.max(0, depth - 1);
                } else if (depth == 0 && s.startsWith(op, i)) {
                    return i;
                }
            }
            return -1;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // VHDL expression AST and parser

    @FunctionalInterface
    interface VhdlExpr {
        Value eval(Map<String, Value> env);
    }

    static final class VhdlExpressionParser {
        static final class ParseFailure extends Exception {
            ParseFailure(String message) {
                super(message);
            }
        }

        private enum Kind {
            ID,
            INT,
            STRING,
            CHAR,
            SYMBOL,
            EOF
        }

        private static final class Token {
            final Kind kind;
            final String text;

            Token(Kind kind, String text) {
                this.kind = kind;
                this.text = text;
            }
        }

        private static final class Conditional {
            final VhdlExpr value;
            final VhdlExpr condition;

            Conditional(VhdlExpr value, VhdlExpr condition) {
                this.value = value;
                this.condition = condition;
            }
        }

        private final String source;
        private final Map<String, VhdlSignal> signals;
        private final Map<String, Value> env;
        private final List<String> uncovered;
        private final List<Token> tokens = new ArrayList<>();
        private int index;

        VhdlExpressionParser(String source, Map<String, VhdlSignal> signals,
                Map<String, Value> env, List<String> uncovered) throws ParseFailure {
            this.source = source;
            this.signals = signals;
            this.env = env;
            this.uncovered = uncovered;
            lex(source);
        }

        Conditional parseConditional() throws ParseFailure {
            final var whole = parse();
            return new Conditional(whole, null);
        }

        VhdlExpr parse() throws ParseFailure {
            final var expr = parseComparison();
            if (peek().kind != Kind.EOF) {
                throw new ParseFailure("unexpected token '" + peek().text + "'");
            }
            return expr;
        }

        private VhdlExpr parseComparison() throws ParseFailure {
            final var left = parseOr();
            final var token = peek();
            if (token.kind == Kind.SYMBOL && isComparison(token.text)) {
                next();
                final var right = parseOr();
                final var op = token.text;
                return values -> compareValues(op, left.eval(values), right.eval(values));
            }
            return left;
        }

        private static boolean isComparison(String symbol) {
            return symbol.equals("=") || symbol.equals("/=") || symbol.equals("<")
                    || symbol.equals("<=") || symbol.equals(">") || symbol.equals(">=");
        }

        private static Value compareValues(String op, Value left, Value right) {
            if (op.equals("=")) {
                return left.equals(right) ? Value.TRUE : Value.FALSE;
            }
            if (op.equals("/=")) {
                return left.equals(right) ? Value.FALSE : Value.TRUE;
            }
            if (left.width() != right.width() || !left.isFullyDefined()
                    || !right.isFullyDefined()) {
                return Value.UNKNOWN;
            }
            var l = 0L;
            var r = 0L;
            for (var i = 0; i < left.width(); i++) {
                if (left.get(i) == Value.Signal.TRUE) {
                    l |= 1L << i;
                }
                if (right.get(i) == Value.Signal.TRUE) {
                    r |= 1L << i;
                }
            }
            return switch (op) {
                case "<" -> l < r ? Value.TRUE : Value.FALSE;
                case "<=" -> l <= r ? Value.TRUE : Value.FALSE;
                case ">" -> l > r ? Value.TRUE : Value.FALSE;
                case ">=" -> l >= r ? Value.TRUE : Value.FALSE;
                default -> Value.UNKNOWN;
            };
        }

        private void lex(String text) throws ParseFailure {
            var p = 0;
            while (p < text.length()) {
                final char c = text.charAt(p);
                if (Character.isWhitespace(c)) {
                    p++;
                    continue;
                }
                if (Character.isLetter(c) || c == '_') {
                    final int start = p;
                    p++;
                    while (p < text.length()
                            && (Character.isLetterOrDigit(text.charAt(p))
                                    || text.charAt(p) == '_')) {
                        p++;
                    }
                    final var id = text.substring(start, p);
                    final var lower = id.toLowerCase(Locale.ROOT);
                    if (lower.equals("when") || lower.equals("else")) {
                        throw new ParseFailure("conditional assignment is only supported at "
                                + "top level");
                    }
                    tokens.add(new Token(Kind.ID, lower));
                    continue;
                }
                if (Character.isDigit(c)) {
                    final int start = p;
                    while (p < text.length() && Character.isDigit(text.charAt(p))) {
                        p++;
                    }
                    tokens.add(new Token(Kind.INT, text.substring(start, p)));
                    continue;
                }
                if (c == '"') {
                    final int start = p++;
                    while (p < text.length() && text.charAt(p) != '"') {
                        p++;
                    }
                    if (p >= text.length()) {
                        throw new ParseFailure("unterminated string literal");
                    }
                    p++;
                    tokens.add(new Token(Kind.STRING, text.substring(start + 1, p - 1)));
                    continue;
                }
                if (c == '\'') {
                    if (p + 2 < text.length() && text.charAt(p + 2) == '\'') {
                        tokens.add(new Token(Kind.CHAR,
                                String.valueOf(text.charAt(p + 1))));
                        p += 3;
                        continue;
                    }
                    throw new ParseFailure("invalid character literal");
                }
                if (c == '(' || c == ')' || c == '&') {
                    tokens.add(new Token(Kind.SYMBOL, String.valueOf(c)));
                    p++;
                    continue;
                }
                if (c == '=') {
                    tokens.add(new Token(Kind.SYMBOL, "="));
                    p++;
                    continue;
                }
                if (c == '/' && p + 1 < text.length() && text.charAt(p + 1) == '=') {
                    tokens.add(new Token(Kind.SYMBOL, "/="));
                    p += 2;
                    continue;
                }
                if (c == '<' || c == '>') {
                    if (p + 1 < text.length() && text.charAt(p + 1) == '=') {
                        tokens.add(new Token(Kind.SYMBOL, c + "="));
                        p += 2;
                    } else {
                        tokens.add(new Token(Kind.SYMBOL, String.valueOf(c)));
                        p++;
                    }
                    continue;
                }
                throw new ParseFailure("unsupported character '" + c + "'");
            }
            tokens.add(new Token(Kind.EOF, ""));
        }

        private Token peek() {
            return tokens.get(Math.min(index, tokens.size() - 1));
        }

        private Token next() {
            final var token = peek();
            if (index < tokens.size() - 1) {
                index++;
            }
            return token;
        }

        private boolean acceptSymbol(String symbol) {
            if (peek().kind == Kind.SYMBOL && peek().text.equals(symbol)) {
                next();
                return true;
            }
            return false;
        }

        private boolean acceptId(String word) {
            if (peek().kind == Kind.ID && peek().text.equals(word)) {
                next();
                return true;
            }
            return false;
        }

        private VhdlExpr parseOr() throws ParseFailure {
            var left = parseXor();
            while (true) {
                if (acceptId("or")) {
                    final var rhs = parseXor();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).or(rhs.eval(envMap));
                } else if (acceptId("nor")) {
                    final var rhs = parseXor();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).or(rhs.eval(envMap)).not();
                } else {
                    return left;
                }
            }
        }

        private VhdlExpr parseXor() throws ParseFailure {
            var left = parseAnd();
            while (true) {
                if (acceptId("xor")) {
                    final var rhs = parseAnd();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).xor(rhs.eval(envMap));
                } else if (acceptId("xnor")) {
                    final var rhs = parseAnd();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).xor(rhs.eval(envMap)).not();
                } else {
                    return left;
                }
            }
        }

        private VhdlExpr parseAnd() throws ParseFailure {
            var left = parseNot();
            while (true) {
                if (acceptId("and")) {
                    final var rhs = parseNot();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).and(rhs.eval(envMap));
                } else if (acceptId("nand")) {
                    final var rhs = parseNot();
                    final var lhs = left;
                    left = envMap -> lhs.eval(envMap).and(rhs.eval(envMap)).not();
                } else {
                    return left;
                }
            }
        }

        private VhdlExpr parseNot() throws ParseFailure {
            if (acceptId("not")) {
                final var operand = parseNot();
                return envMap -> operand.eval(envMap).not();
            }
            return parseConcat();
        }

        private VhdlExpr parseConcat() throws ParseFailure {
            var left = parsePrimary();
            while (acceptSymbol("&")) {
                final var rhs = parsePrimary();
                final var lhs = left;
                left = envMap -> concatValues(lhs.eval(envMap), rhs.eval(envMap));
            }
            return left;
        }

        private VhdlExpr parsePrimary() throws ParseFailure {
            final var token = next();
            switch (token.kind) {
                case STRING -> {
                    final var value = logicStringValue(token.text);
                    return envMap -> value;
                }
                case CHAR -> {
                    final var value = charValue(token.text.charAt(0));
                    return envMap -> value;
                }
                case ID -> {
                    if (token.text.equals("true")) {
                        return envMap -> Value.TRUE;
                    }
                    if (token.text.equals("false")) {
                        return envMap -> Value.FALSE;
                    }
                    final var sig = signals.get(token.text);
                    if (sig == null) {
                        uncovered.add("VHDL unknown identifier: " + token.text);
                        return envMap -> Value.UNKNOWN;
                    }
                    if (acceptSymbol("(")) {
                        final var first = next();
                        if (first.kind != Kind.INT) {
                            throw new ParseFailure("bit index is not constant");
                        }
                        final var firstIdx = Integer.parseInt(first.text);
                        if (acceptId("downto")) {
                            final var last = next();
                            if (last.kind != Kind.INT) {
                                throw new ParseFailure("slice bound is not constant");
                            }
                            final var lastIdx = Integer.parseInt(last.text);
                            if (!acceptSymbol(")")) {
                                throw new ParseFailure("missing ')' after slice");
                            }
                            return envMap -> sliceValue(envMap.get(sig.name), sig,
                                    firstIdx, lastIdx);
                        }
                        if (!acceptSymbol(")")) {
                            throw new ParseFailure("missing ')' after bit index");
                        }
                        return envMap -> bitSelect(envMap.get(sig.name), sig, firstIdx);
                    }
                    return envMap -> envMap.getOrDefault(sig.name, Value.unknown(sig.width));
                }
                case SYMBOL -> {
                    if (token.text.equals("(")) {
                        final var inner = parse();
                        if (!acceptSymbol(")")) {
                            throw new ParseFailure("missing ')'");
                        }
                        return inner;
                    }
                    throw new ParseFailure("unexpected symbol '" + token.text + "'");
                }
                default -> throw new ParseFailure("unexpected end of expression");
            }
        }

        private static Value bitSelect(Value raw, VhdlSignal sig, int idx) {
            final var value = raw == null ? Value.unknown(sig.width) : raw;
            final int offset = sig.downto ? idx - sig.lsb : sig.lsb - idx;
            if (offset < 0 || offset >= value.width()) {
                return Value.ERROR;
            }
            return value.get(offset) == Value.Signal.TRUE ? Value.TRUE
                    : value.get(offset) == Value.Signal.FALSE ? Value.FALSE
                    : value.get(offset) == Value.Signal.ERROR ? Value.ERROR : Value.UNKNOWN;
        }

        private static Value sliceValue(Value raw, VhdlSignal sig, int high, int low) {
            final var value = raw == null ? Value.unknown(sig.width) : raw;
            if (high < low) {
                return Value.unknown(1);
            }
            final int width = high - low + 1;
            var result = Value.unknown(width);
            for (var i = 0; i < width; i++) {
                final int idx = low + i;
                final int offset = sig.downto ? idx - sig.lsb : sig.lsb - idx;
                final var bit = offset < 0 || offset >= value.width()
                        ? Value.Signal.ERROR : value.get(offset);
                result = result.set(i, bit);
            }
            return result;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // BLIF Component

    private static Definition createBlif(String id, Map<String, String> attrs,
            Map<String, ?> rawAttributes) {
        final var content = attrs.getOrDefault("content",
                attrs.getOrDefault("blifcontent", attrs.getOrDefault("source", BLIF_TEMPLATE)));
        final var parsed = BlifModel.parse(content);
        final var inputs = new ArrayList<PortDef>();
        final var outputs = new ArrayList<PortDef>();
        final var ports = new ArrayList<PortDef>();
        if (parsed.valid()) {
            final var inputSet = new TreeSet<String>(parsed.inputNames());
            final var outputSet = new TreeSet<String>(parsed.outputNames());
            inputSet.removeIf(outputSet::contains);
            inputs.addAll(BlifParser.parseNameSet(inputSet, Direction.INPUT));
            outputs.addAll(BlifParser.parseNameSet(outputSet, Direction.OUTPUT));
            for (var i = 0; i < inputs.size(); i++) {
                final var p = inputs.get(i);
                ports.add(new PortDef(p.name(), Direction.INPUT, p.width(), 0,
                        COMPONENT_HEIGHT + i * PORT_GAP));
            }
            for (var i = 0; i < outputs.size(); i++) {
                final var p = outputs.get(i);
                ports.add(new PortDef(p.name(), Direction.OUTPUT, p.width(),
                        COMPONENT_WIDTH, COMPONENT_HEIGHT + i * PORT_GAP));
            }
        }
        final var state = new BlifCircuitState(content, parsed.modelName(), List.copyOf(ports),
                List.copyOf(inputs), List.copyOf(outputs), parsed.parseError(),
                new ArrayList<String>(), parsed);
        final var serialized = new LinkedHashMap<String, String>(attrs);
        serialized.put("content", content);
        serialized.putIfAbsent("label", "");
        final var uncovered = new ArrayList<String>();
        if (parsed.parseError() != null) {
            uncovered.add("BLIF parse error: " + parsed.parseError());
        }
        uncovered.addAll(parsed.limitations());
        return new Definition(COMPONENT_BLIF, LIB_HDL_IP, id, state.ports(), serialized, content,
                parsed.modelName(), state, uncovered);
    }

    /** Parses and regenerates BLIF through the standard combinational model. */
    public static String generateBlif(String content) {
        return BlifModel.parseStrict(content).toBlif();
    }

    private static final String BLIF_TEMPLATE = """
            # Combinational BLIF subset.
            # Supported commands: .model, .inputs, .outputs, .names, .end.
            # .names truth tables use "-" input don't-care, 0/1/X output bits
            # and default to 0 when no row matches.
            # Comments start with # and a trailing \\ continues the line.
            # Sequential .latch and hierarchical .subckt are rejected.

            # The value of the .model statement is used as the model name.
            .model lightswitch
            .inputs button reset
            .outputs light_out

            .names button light_inv
            0 1
            .names light_inv reset light_out
            10 1
            .end
            """;

    static final class BlifParseResult {
        String modelName;
        String parseError;
        List<PortDef> ports = List.of();
        List<PortDef> inputs = List.of();
        List<PortDef> outputs = List.of();
        List<String> uncovered = List.of();
        BlifCompiled circuit;
    }

    private static final class BlifParser {
        private record GateSpec(int type, String a, String b, String y) {
        }

        private record MuxSpec(String a, String b, String s, String y) {
        }

        private record DffSpec(String c, String d, String q) {
        }

        private record DffsrSpec(String c, String d, String q, String s, String r) {
        }

        private record LatchSpec(String d, String e, String q) {
        }

        private static final String[] GATE_TYPE_NAMES = {
                "BUS", "TRIS", "TRISI", "AND", "OR", "XOR", "NAND", "NOR", "NXOR",
                "ANDNOT", "ORNOT"
        };

        static BlifParseResult parse(String sourceText) {
            final var result = new BlifParseResult();
            final var uncovered = new ArrayList<String>();
            try {
                if (sourceText == null) {
                    throw new IllegalArgumentException("empty BLIF source");
                }
                if (sourceText.length() > MAX_CONTENT_CHARS) {
                    throw new IllegalArgumentException("BLIF content exceeds "
                            + MAX_CONTENT_CHARS + " characters");
                }
                final var inputSet = new TreeSet<String>();
                final var outputSet = new TreeSet<String>();
                final var gates = new ArrayList<GateSpec>();
                final var muxes = new ArrayList<MuxSpec>();
                final var dffs = new ArrayList<DffSpec>();
                final var dffsrs = new ArrayList<DffsrSpec>();
                final var latches = new ArrayList<LatchSpec>();
                final var pullups = new ArrayList<String>();
                final var pulldowns = new ArrayList<String>();
                String modelName = null;
                final var lines = sourceText.split("\n");
                for (final var rawLine : lines) {
                    final var line = rawLine.trim();
                    if (!line.startsWith(".")) {
                        continue;
                    }
                    final var words = line.split("\\s+");
                    switch (words[0]) {
                        case ".inputs" -> {
                            for (var i = 1; i < words.length; i++) {
                                inputSet.add(words[i]);
                            }
                        }
                        case ".outputs" -> {
                            for (var i = 1; i < words.length; i++) {
                                outputSet.add(words[i]);
                            }
                        }
                        case ".model" -> {
                            if (words.length > 1) {
                                if (modelName != null) {
                                    throw new IllegalArgumentException("many tops (try "
                                            + "'synth -flatten -top " + modelName + "')");
                                }
                                modelName = words[1];
                            }
                        }
                        case ".names" -> {
                            if (words.length == 2) {
                                if (!words[1].equals("$true") && !words[1].equals("$false")
                                        && !words[1].equals("$undef")) {
                                    throw new IllegalArgumentException("odd .names (try "
                                            + "'write_blif -icells -conn out.blif')");
                                }
                            } else {
                                throw new IllegalArgumentException("odd .names (try "
                                        + "'write_blif -icells -conn out.blif')");
                            }
                        }
                        case ".conn" -> {
                            if (words.length < 3) {
                                throw new IllegalArgumentException(".conn requires IN OUT");
                            }
                            gates.add(new GateSpec(BlifCompiled.GATE_BUS, words[1], words[1],
                                    words[2]));
                        }
                        case ".subckt", ".gate" -> {
                            if (words.length < 2) {
                                throw new IllegalArgumentException(words[0] + " missing type");
                            }
                            final var type = words[1];
                            final var pins = new HashMap<String, String>();
                            for (var i = 2; i < words.length; i++) {
                                final var assignment = words[i];
                                final int eq = assignment.indexOf('=');
                                if (eq <= 0 || eq == assignment.length() - 1) {
                                    throw new IllegalArgumentException("invalid pin assignment: "
                                            + assignment);
                                }
                                pins.put(assignment.substring(0, eq),
                                        assignment.substring(eq + 1));
                            }
                            if (type.equals("BUF")) {
                                gates.add(new GateSpec(BlifCompiled.GATE_BUS,
                                        requirePin(pins, "A"), requirePin(pins, "A"),
                                        requirePin(pins, "Y")));
                            } else if (type.equals("NOT")) {
                                final var a = requirePin(pins, "A");
                                gates.add(new GateSpec(BlifCompiled.GATE_NOR, a, a,
                                        requirePin(pins, "Y")));
                            } else if (type.equals("MUX")) {
                                muxes.add(new MuxSpec(requirePin(pins, "A"),
                                        requirePin(pins, "B"), requirePin(pins, "S"),
                                        requirePin(pins, "Y")));
                            } else if (type.equals("PULLUP")) {
                                pullups.add(requirePin(pins, "Y"));
                            } else if (type.equals("PULLDOWN")) {
                                pulldowns.add(requirePin(pins, "Y"));
                            } else if (type.equals("DFF")) {
                                dffs.add(new DffSpec(requirePin(pins, "C"),
                                        requirePin(pins, "D"), requirePin(pins, "Q")));
                            } else if (type.equals("DFFSR")) {
                                dffsrs.add(new DffsrSpec(requirePin(pins, "C"),
                                        requirePin(pins, "D"), requirePin(pins, "Q"),
                                        requirePin(pins, "S"), requirePin(pins, "R")));
                            } else if (type.equals("DLATCH")) {
                                latches.add(new LatchSpec(requirePin(pins, "D"),
                                        requirePin(pins, "E"), requirePin(pins, "Q")));
                            } else {
                                var found = false;
                                for (var gateType = 0; gateType < GATE_TYPE_NAMES.length;
                                        gateType++) {
                                    if (type.equals(GATE_TYPE_NAMES[gateType])) {
                                        gates.add(new GateSpec(gateType,
                                                requirePin(pins, "A"), requirePin(pins, "B"),
                                                requirePin(pins, "Y")));
                                        found = true;
                                        break;
                                    }
                                }
                                if (!found) {
                                    throw new IllegalArgumentException("unknown gate " + type
                                            + " (try basing your script on "
                                            + "https://github.com/YosysHQ/yosys/tree/main/"
                                            + "examples/cmos)");
                                }
                            }
                        }
                        case ".end" -> {
                            // ignored like upstream
                        }
                        default -> {
                            // unknown dot commands are ignored like upstream
                        }
                    }
                }
                inputSet.removeIf(outputSet::contains);
                final var inputs = parseNameSet(inputSet, Direction.INPUT);
                final var outputs = parseNameSet(outputSet, Direction.OUTPUT);
                final var ports = new ArrayList<PortDef>();
                for (var i = 0; i < inputs.size(); i++) {
                    final var p = inputs.get(i);
                    ports.add(new PortDef(p.name(), Direction.INPUT, p.width(), 0,
                            COMPONENT_HEIGHT + i * PORT_GAP));
                }
                for (var i = 0; i < outputs.size(); i++) {
                    final var p = outputs.get(i);
                    ports.add(new PortDef(p.name(), Direction.OUTPUT, p.width(),
                            COMPONENT_WIDTH, COMPONENT_HEIGHT + i * PORT_GAP));
                }
                final var compiler = new BlifCompiled.Builder();
                compiler.symbolTable.put("i.$false", BlifCompiled.LEV_LOW);
                compiler.symbolTable.put("o.$false", BlifCompiled.LEV_LOW);
                compiler.symbolTable.put("i.$true", BlifCompiled.LEV_HIGH);
                compiler.symbolTable.put("o.$true", BlifCompiled.LEV_HIGH);
                compiler.symbolTable.put("i.$undef", BlifCompiled.LEV_NONE);
                compiler.symbolTable.put("o.$undef", BlifCompiled.LEV_NONE);
                for (final var port : inputs) {
                    compilePort(compiler, port);
                }
                for (final var port : outputs) {
                    compilePort(compiler, port);
                }
                for (final var g : gates) {
                    final int a = compileGetInput(compiler, g.a());
                    final int b = compileGetInput(compiler, g.b());
                    final int y = compileGetOutput(compiler, g.y());
                    compiler.attachGate(g.type(), a, b, y);
                }
                for (final var m : muxes) {
                    final int a = compileGetInput(compiler, m.a());
                    final int b = compileGetInput(compiler, m.b());
                    final int s = compileGetInput(compiler, m.s());
                    final int y = compileGetOutput(compiler, m.y());
                    compiler.attachGate(BlifCompiled.GATE_TRISI, a, s, y);
                    compiler.attachGate(BlifCompiled.GATE_TRIS, b, s, y);
                }
                for (final var ff : dffs) {
                    final int c = compileGetInput(compiler, ff.c());
                    final int d = compileGetInput(compiler, ff.d());
                    final int q = compileGetOutput(compiler, ff.q());
                    compiler.attachBuffer(compiler.addDff(c, d), q);
                }
                for (final var l : latches) {
                    final int d = compileGetInput(compiler, l.d());
                    final int e = compileGetInput(compiler, l.e());
                    final int q = compileGetOutput(compiler, l.q());
                    compiler.attachBuffer(compiler.addLatch(d, e), q);
                }
                for (final var ff : dffsrs) {
                    final int c = compileGetInput(compiler, ff.c());
                    final int d = compileGetInput(compiler, ff.d());
                    final int q = compileGetOutput(compiler, ff.q());
                    final int s = compileGetInput(compiler, ff.s());
                    final int r = compileGetInput(compiler, ff.r());
                    compiler.attachBuffer(compiler.addDffsr(c, d, s, r), q);
                }
                for (final var s : pullups) {
                    compiler.setCellPull(compileGetOutput(compiler, s),
                            BlifCompiled.LEV_HIGH);
                }
                for (final var s : pulldowns) {
                    compiler.setCellPull(compileGetOutput(compiler, s),
                            BlifCompiled.LEV_LOW);
                }
                result.modelName = modelName;
                result.inputs = List.copyOf(inputs);
                result.outputs = List.copyOf(outputs);
                result.ports = List.copyOf(ports);
                result.uncovered = List.copyOf(new LinkedHashSet<>(uncovered));
                result.circuit = compiler.build();
                return result;
            } catch (IllegalArgumentException exception) {
                result.modelName = null;
                result.parseError = exception.getMessage();
                result.inputs = List.of();
                result.outputs = List.of();
                result.ports = List.of();
                result.uncovered = List.of();
                result.circuit = null;
                return result;
            }
        }

        private static String requirePin(Map<String, String> pins, String name) {
            final var value = pins.get(name);
            if (value == null || value.isEmpty()) {
                throw new IllegalArgumentException("missing pin " + name);
            }
            return value;
        }

        private static List<PortDef> parseNameSet(SortedSet<String> input, Direction direction) {
            final var source = new TreeSet<>(input);
            final var maxBitNumbers = new TreeMap<String, Integer>();
            final var ports = new ArrayList<PortDef>();
            while (!source.isEmpty()) {
                final String queue = source.pollFirst();
                if (queue.endsWith("]")) {
                    final int leftIdx = queue.lastIndexOf('[');
                    if (leftIdx != -1) {
                        final var bitIndex = queue.substring(leftIdx + 1, queue.length() - 1);
                        try {
                            int num = Integer.parseUnsignedInt(bitIndex);
                            final String prefix = queue.substring(0, leftIdx);
                            final Integer existing = maxBitNumbers.get(prefix);
                            if (existing != null && existing > num) {
                                num = existing;
                            }
                            maxBitNumbers.put(prefix, num);
                            continue;
                        } catch (NumberFormatException ignored) {
                            // fall back to a single-bit port
                        }
                    }
                }
                ports.add(new PortDef(queue, direction, 1, 0, 0));
            }
            for (final var entry : maxBitNumbers.entrySet()) {
                final int width = entry.getValue() + 1;
                if (width > Value.MAX_WIDTH) {
                    throw new IllegalArgumentException("BLIF bus too wide: " + entry.getKey());
                }
                if (width == 1) {
                    ports.add(new PortDef(entry.getKey() + "[0]", direction, 1, 0, 0));
                } else {
                    ports.add(new PortDef(entry.getKey(), direction, width, 0, 0));
                }
            }
            return ports;
        }

        private static String getPinSymbol(PortDef port, int index) {
            return port.width() == 1 ? port.name() : port.name() + "[" + index + "]";
        }

        private static void compilePort(BlifCompiled.Builder builder, PortDef port) {
            for (var i = 0; i < port.width(); i++) {
                final var pin = getPinSymbol(port, i);
                final int externalInput = builder.addCell(true);
                final int internalInput = builder.addCell(false);
                final int externalOutput = builder.addCell(false);
                builder.symbolTable.put("x." + pin, externalInput);
                builder.symbolTable.put("i." + pin, internalInput);
                builder.symbolTable.put("o." + pin, externalOutput);
                builder.attachGate(BlifCompiled.GATE_BUS, externalInput, externalOutput,
                        internalInput);
            }
        }

        private static int compileGetInput(BlifCompiled.Builder builder, String pin) {
            var existing = builder.symbolTable.get("i." + pin);
            if (existing == null) {
                existing = builder.addCell(false);
                builder.symbolTable.put("i." + pin, existing);
                builder.symbolTable.put("o." + pin, existing);
            }
            return existing;
        }

        private static int compileGetOutput(BlifCompiled.Builder builder, String pin) {
            var existing = builder.symbolTable.get("o." + pin);
            if (existing == null) {
                existing = builder.addCell(false);
                builder.symbolTable.put("i." + pin, existing);
                builder.symbolTable.put("o." + pin, existing);
            }
            return existing;
        }
    }

    static final class BlifCompiled {
        static final int LEV_NONE = 0;
        static final int LEV_LOW = 1;
        static final int LEV_HIGH = 2;
        static final int LEV_ERR = 3;

        static final int GATE_BUS = 0;
        static final int GATE_TRIS = 1;
        static final int GATE_TRISI = 2;
        static final int GATE_AND = 3;
        static final int GATE_OR = 4;
        static final int GATE_XOR = 5;
        static final int GATE_NAND = 6;
        static final int GATE_NOR = 7;
        static final int GATE_NXOR = 8;
        static final int GATE_ANDNOT = 9;
        static final int GATE_ORNOT = 10;

        static final int SQOP_DFF = 0;
        static final int SQOP_LATCH = 1;

        final byte[] cellPull;
        final byte[] gateTypes;
        final int[] gateCellA;
        final int[] gateCellB;
        final int[] gateCellO;
        final int[] sequentialScript;
        final int sequentialDataSize;
        final Map<String, Integer> symbolTable;

        BlifCompiled(byte[] cellPull, byte[] gateTypes, int[] gateCellA, int[] gateCellB,
                int[] gateCellO, int[] sequentialScript, int sequentialDataSize,
                Map<String, Integer> symbolTable) {
            this.cellPull = cellPull;
            this.gateTypes = gateTypes;
            this.gateCellA = gateCellA;
            this.gateCellB = gateCellB;
            this.gateCellO = gateCellO;
            this.sequentialScript = sequentialScript;
            this.sequentialDataSize = sequentialDataSize;
            this.symbolTable = Collections.unmodifiableMap(new HashMap<>(symbolTable));
        }

        byte[] newCells() {
            return cellPull.clone();
        }

        int[] newSequentialState() {
            return new int[sequentialDataSize];
        }

        void simulate(byte[] cells, int[] seqX) {
            simulateCombinatorial(cells);
            simulateSequential(cells, seqX);
            simulateCombinatorial(cells);
        }

        private void simulateCombinatorial(byte[] cells) {
            final long passes = Math.max(16L,
                    Math.min(4096L, (long) gateTypes.length * gateTypes.length));
            for (long pass = 0; pass < passes; pass++) {
                boolean changed = false;
                for (var i = 0; i < gateTypes.length; i++) {
                    final int va = cells[gateCellA[i]] & 0xFF;
                    final int vb = cells[gateCellB[i]] & 0xFF;
                    int vo;
                    switch (gateTypes[i]) {
                        case GATE_BUS -> vo = va | vb;
                        case GATE_TRIS -> vo = vb == LEV_HIGH ? va : LEV_NONE;
                        case GATE_TRISI -> vo = vb != LEV_HIGH ? va : LEV_NONE;
                        case GATE_AND -> vo = (va == LEV_HIGH && vb == LEV_HIGH)
                                ? LEV_HIGH : LEV_LOW;
                        case GATE_OR -> vo = (va == LEV_HIGH || vb == LEV_HIGH)
                                ? LEV_HIGH : LEV_LOW;
                        case GATE_XOR -> vo = ((va == LEV_HIGH) ^ (vb == LEV_HIGH))
                                ? LEV_HIGH : LEV_LOW;
                        case GATE_NAND -> vo = (va == LEV_HIGH && vb == LEV_HIGH)
                                ? LEV_LOW : LEV_HIGH;
                        case GATE_NOR -> vo = (va == LEV_HIGH || vb == LEV_HIGH)
                                ? LEV_LOW : LEV_HIGH;
                        case GATE_NXOR -> vo = ((va == LEV_HIGH) ^ (vb == LEV_HIGH))
                                ? LEV_LOW : LEV_HIGH;
                        case GATE_ANDNOT -> vo = (va == LEV_HIGH && vb != LEV_HIGH)
                                ? LEV_HIGH : LEV_LOW;
                        case GATE_ORNOT -> vo = (va == LEV_HIGH || vb != LEV_HIGH)
                                ? LEV_HIGH : LEV_LOW;
                        default -> throw new RuntimeException("invalid gate opcode "
                                + gateTypes[i]);
                    }
                    final int outCell = gateCellO[i];
                    if (vo == LEV_NONE) {
                        vo = cellPull[outCell] & 0xFF;
                    }
                    if ((cells[outCell] & 0xFF) != vo) {
                        cells[outCell] = (byte) vo;
                        changed = true;
                    }
                }
                if (!changed) {
                    return;
                }
            }
        }

        private void simulateSequential(byte[] cells, int[] seqX) {
            var ptr = 0;
            while (ptr < sequentialScript.length) {
                final int seqType = sequentialScript[ptr++];
                switch (seqType) {
                    case SQOP_DFF -> {
                        final int d = sequentialScript[ptr++];
                        final int c = sequentialScript[ptr++];
                        final int q = sequentialScript[ptr++];
                        final int x = sequentialScript[ptr++];
                        final int old = seqX[x];
                        final int now = cells[c] & 0xFF;
                        seqX[x] = now;
                        final int source = (now == LEV_HIGH && now != old) ? d : q;
                        final byte newValue = (byte) ((cells[source] & 0xFF) == LEV_HIGH
                                ? LEV_HIGH : LEV_LOW);
                        if ((cells[q] & 0xFF) != newValue) {
                            cells[q] = newValue;
                        }
                    }
                    case SQOP_LATCH -> {
                        final int d = sequentialScript[ptr++];
                        final int e = sequentialScript[ptr++];
                        final int q = sequentialScript[ptr++];
                        if ((cells[e] & 0xFF) == LEV_HIGH) {
                            final byte newValue = (byte) ((cells[d] & 0xFF) == LEV_HIGH
                                    ? LEV_HIGH : LEV_LOW);
                            if ((cells[q] & 0xFF) != newValue) {
                                cells[q] = newValue;
                            }
                        }
                    }
                    default -> throw new RuntimeException("invalid seq opcode " + seqType);
                }
            }
        }

        static final class Builder {
            private static final class Cell {
                final int index;
                Gate currentDrivingGate;
                boolean externallyDriven;
                int pull = LEV_NONE;

                Cell(int index, boolean external) {
                    this.index = index;
                    this.externallyDriven = external;
                }
            }

            private static final class Gate {
                final int type;
                Cell pinA;
                Cell pinB;
                Cell pinOutput;

                Gate(int type, Cell a, Cell b) {
                    this.type = type;
                    this.pinA = a;
                    this.pinB = b;
                }

                void setPinB(Cell b) {
                    this.pinB = b;
                }

                Gate setOutput(Cell cell) {
                    if (pinOutput != null) {
                        pinOutput.currentDrivingGate = null;
                        pinOutput = null;
                    }
                    if (cell != null) {
                        if (cell.externallyDriven) {
                            throw new IllegalArgumentException(
                                    "Cannot set driving gate for an externally driven cell");
                        }
                        if (cell.currentDrivingGate != null) {
                            throw new IllegalArgumentException(
                                    "setOutput does not insert bus gates automatically");
                        }
                        cell.currentDrivingGate = this;
                    }
                    pinOutput = cell;
                    return this;
                }
            }

            final List<Cell> cells = new ArrayList<>();
            final List<Gate> gates = new ArrayList<>();
            final List<Integer> seq = new ArrayList<>();
            final HashMap<String, Integer> symbolTable = new HashMap<>();
            int seqDataSize;

            Builder() {
                for (var i = 0; i < 4; i++) {
                    final var cell = new Cell(i, true);
                    cell.pull = i;
                    cells.add(cell);
                }
            }

            int addCell(boolean external) {
                final int idx = cells.size();
                cells.add(new Cell(idx, external));
                return idx;
            }

            void setCellPull(int cell, int pull) {
                cells.get(cell).pull = pull;
            }

            void attachGate(int type, int a, int b, int o) {
                final var outCell = cells.get(o);
                final var oldGate = outCell.currentDrivingGate;
                if (oldGate != null) {
                    if (oldGate.pinA == oldGate.pinB && oldGate.type == GATE_BUS) {
                        if (a == b && type == GATE_BUS) {
                            oldGate.setPinB(cells.get(b));
                        } else {
                            final int newOut = addCell(false);
                            addGate(type, cells.get(a), cells.get(b)).setOutput(cells.get(newOut));
                            oldGate.setPinB(cells.get(newOut));
                        }
                    } else {
                        final int oldOut = addCell(false);
                        oldGate.setOutput(cells.get(oldOut));
                        if (a == b && type == GATE_BUS) {
                            addGate(GATE_BUS, cells.get(oldOut), cells.get(a)).setOutput(outCell);
                        } else {
                            final int newOut = addCell(false);
                            addGate(type, cells.get(a), cells.get(b))
                                    .setOutput(cells.get(newOut));
                            addGate(GATE_BUS, cells.get(oldOut), cells.get(newOut))
                                    .setOutput(outCell);
                        }
                    }
                } else {
                    addGate(type, cells.get(a), cells.get(b)).setOutput(outCell);
                }
            }

            private Gate addGate(int type, Cell a, Cell b) {
                final var gate = new Gate(type, a, b);
                gates.add(gate);
                return gate;
            }

            void attachBuffer(int from, int to) {
                attachGate(GATE_BUS, from, from, to);
            }

            int addDff(int c, int d) {
                final int q = addCell(true);
                final int x = seqDataSize++;
                seq.add(SQOP_DFF);
                seq.add(d);
                seq.add(c);
                seq.add(q);
                seq.add(x);
                setCellPull(q, LEV_LOW);
                return q;
            }

            int addLatch(int d, int e) {
                final int q = addCell(true);
                seq.add(SQOP_LATCH);
                seq.add(d);
                seq.add(e);
                seq.add(q);
                setCellPull(q, LEV_LOW);
                return q;
            }

            int addDffsr(int c, int d, int s, int r) {
                final int q = addCell(true);
                final int xc = seqDataSize++;
                seq.add(SQOP_DFF);
                seq.add(d);
                seq.add(c);
                seq.add(q);
                seq.add(xc);
                seq.add(SQOP_LATCH);
                seq.add(LEV_HIGH);
                seq.add(s);
                seq.add(q);
                seq.add(SQOP_LATCH);
                seq.add(LEV_LOW);
                seq.add(r);
                seq.add(q);
                setCellPull(q, LEV_LOW);
                return q;
            }

            BlifCompiled build() {
                final var cellPull = new byte[cells.size()];
                for (var i = 0; i < cellPull.length; i++) {
                    cellPull[i] = (byte) cells.get(i).pull;
                }
                final var gateTypes = new byte[gates.size()];
                final var gateA = new int[gates.size()];
                final var gateB = new int[gates.size()];
                final var gateO = new int[gates.size()];
                for (var i = 0; i < gates.size(); i++) {
                    final var g = gates.get(i);
                    gateTypes[i] = (byte) g.type;
                    gateA[i] = g.pinA.index;
                    gateB[i] = g.pinB.index;
                    gateO[i] = g.pinOutput.index;
                }
                final var seqArray = new int[seq.size()];
                for (var i = 0; i < seq.size(); i++) {
                    seqArray[i] = seq.get(i);
                }
                return new BlifCompiled(cellPull, gateTypes, gateA, gateB, gateO, seqArray,
                        seqDataSize, symbolTable);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // TCL components

    private static Definition createTclReds(String id, Map<String, String> attrs,
            Map<String, ?> rawAttributes) {
        final var ports = tclRedsPorts();
        final var filePath = attrs.getOrDefault("filepath",
                System.getProperty("user.home", ""));
        final var script = firstNonBlank(attrs, "script", "tclscript", "tclcontent", "program",
                "content");
        final var service = findService(rawAttributes);
        final var state = new TclState(COMPONENT_TCL_REDS, filePath, "", script, ports, null,
                List.of(), service);
        final var serialized = new LinkedHashMap<String, String>(attrs);
        serialized.put("filepath", filePath);
        serialized.putIfAbsent("label", "");
        if (script != null) {
            serialized.put("script", script);
        }
        final var uncovered = new ArrayList<String>();
        if (script == null && service == null) {
            uncovered.add("TCL REDS console: no script or TclService attached; outputs stay "
                    + "UNKNOWN until a service or inline script is provided");
        }
        return new Definition(COMPONENT_TCL_REDS, LIB_TCL, id, ports, serialized, filePath,
                "", state, uncovered);
    }

    private static Definition createTclGeneric(String id, Map<String, String> attrs,
            Map<String, ?> rawAttributes) {
        final var filePath = attrs.getOrDefault("filepath",
                System.getProperty("user.home", ""));
        final var interfaceContent = attrs.getOrDefault("content",
                attrs.getOrDefault("vhdlcontent", TCL_GENERIC_TEMPLATE));
        final var script = firstNonBlank(attrs, "script", "tclscript", "tclcontent", "program");
        final var service = findService(rawAttributes);
        final var parsed = VhdlParser.parse(interfaceContent, attrs.getOrDefault("label", ""));
        final var parsedPorts = parsed.ports;
        final var state = new TclState(COMPONENT_TCL_GENERIC, filePath, interfaceContent, script,
                parsedPorts, parsed.parseError, parsed.uncovered, service);
        final var serialized = new LinkedHashMap<String, String>(attrs);
        serialized.put("filepath", filePath);
        serialized.put("content", interfaceContent);
        serialized.putIfAbsent("label", "");
        if (script != null) {
            serialized.put("script", script);
        }
        final var uncovered = new ArrayList<String>();
        if (parsed.parseError != null) {
            uncovered.add("TCL generic interface parse error: " + parsed.parseError);
        }
        uncovered.addAll(parsed.uncovered);
        if (parsedPorts.stream().noneMatch(p -> p.name().equals("sysclk_i")
                && p.directionKind() == Direction.INPUT)) {
            uncovered.add("TCL generic: interface has no sysclk_i input port; upstream "
                    + "TclComponentData.isNewTick requires it, so every evaluation is "
                    + "treated as a tick here");
        }
        if (script == null && service == null) {
            uncovered.add("TCL generic: no script or TclService attached; outputs stay "
                    + "UNKNOWN until a service or inline script is provided");
        }
        return new Definition(COMPONENT_TCL_GENERIC, LIB_TCL, id, parsedPorts, serialized,
                interfaceContent, parsed.entityName, state, uncovered);
    }

    private static final String TCL_GENERIC_TEMPLATE = """
            library ieee;
            use ieee.std_logic_1164.all;

            entity TCL_Generic is
              port(
                --Insert input ports below
                horloge_i  : in  std_logic;                    -- input bit example
                val_i      : in  std_logic_vector(3 downto 0); -- input vector example

            	  --Insert output ports below
                max_o      : out std_logic;                    -- output bit example
                cpt_o      : out std_logic_vector(3 downto 0)  -- output vector example
              );
            end TCL_Generic;
            """;

    private static List<PortDef> tclRedsPorts() {
        final var inputs = new ArrayList<PortDef>();
        final var outputs = new ArrayList<PortDef>();
        final var inSpecs = new Object[][] {
                {"Hex0_obs", 4}, {"Hex1_obs", 4},
                {"L0_obs", 1}, {"L1_obs", 1}, {"L2_obs", 1}, {"L3_obs", 1},
                {"L4_obs", 1}, {"L5_obs", 1}, {"L6_obs", 1}, {"L7_obs", 1},
                {"L8_obs", 1}, {"L9_obs", 1}, {"L10_obs", 1}, {"L11_obs", 1},
                {"L12_obs", 1}, {"L13_obs", 1}, {"L14_obs", 1}, {"L15_obs", 1},
                {"Result_A_obs", 16}, {"Result_B_obs", 16}, {"seg7_obs", 8},
                {"sysclk_i", 1}, {"rst_in", 1}
        };
        for (var i = 0; i < inSpecs.length; i++) {
            inputs.add(new PortDef((String) inSpecs[i][0], Direction.INPUT,
                    (Integer) inSpecs[i][1], 0, COMPONENT_HEIGHT + i * PORT_GAP));
        }
        final var outSpecs = new Object[][] {
                {"S0_sti", 1}, {"S1_sti", 1}, {"S2_sti", 1}, {"S3_sti", 1},
                {"S4_sti", 1}, {"S5_sti", 1}, {"S6_sti", 1}, {"S7_sti", 1},
                {"S8_sti", 1}, {"S9_sti", 1}, {"S10_sti", 1}, {"S11_sti", 1},
                {"S12_sti", 1}, {"S13_sti", 1}, {"S14_sti", 1}, {"S15_sti", 1},
                {"Val_A_sti", 16}, {"Val_B_sti", 16}, {"rst_o", 1}
        };
        for (var i = 0; i < outSpecs.length; i++) {
            outputs.add(new PortDef((String) outSpecs[i][0], Direction.OUTPUT,
                    (Integer) outSpecs[i][1], COMPONENT_WIDTH,
                    COMPONENT_HEIGHT + i * PORT_GAP));
        }
        final var all = new ArrayList<PortDef>(inputs.size() + outputs.size());
        all.addAll(inputs);
        all.addAll(outputs);
        return List.copyOf(all);
    }

    private static TclService findService(Map<String, ?> rawAttributes) {
        if (rawAttributes == null) {
            return null;
        }
        for (final var entry : rawAttributes.entrySet()) {
            if (entry.getKey() == null || entry.getValue() == null) {
                continue;
            }
            final var compactKey = compact(entry.getKey());
            if (compactKey.equals("service") || compactKey.equals("tclservice")
                    || compactKey.equals("externalservice")) {
                if (entry.getValue() instanceof TclService service) {
                    return service;
                }
                throw new IllegalArgumentException(
                        entry.getKey() + " attribute must implement TclService");
            }
        }
        return null;
    }

    /**
     * Side-effect-free restricted Tcl command interpreter used when no external
     * {@link TclService} is supplied. It never spawns processes, opens files/sockets, evaluates
     * nested command substitution, or calls unknown commands.
     */
    public static final class TclRestrictedInterpreter {
        private final Map<String, String> variables = new LinkedHashMap<>();
        private final List<String> log = new ArrayList<>();
        private static final Set<String> DENIED = Set.of(
                "exec", "open", "close", "socket", "source", "proc", "eval", "subst",
                "uplevel", "upvar", "interp", "load", "package", "namespace", "file", "glob",
                "cd", "pwd", "env", "environment", "pid", "after", "exit", "fconfigure",
                "flush", "gets", "read", "vwait", "puts_channel", "unknown", "catch", "trace",
                "rename", "unset", "array", "info", "history", "time", "clock", "encoding");
        private static final Set<String> ALLOWED = Set.of(
                "set", "get", "examine", "force", "puts", "echo", "expr", "incr", "if",
                "list", "llength", "lindex", "run", "return", "error");

        public Map<String, String> variables() {
            return variables;
        }

        public List<String> log() {
            return Collections.unmodifiableList(log);
        }

        public TclRestrictedInterpreter() {
        }

        public void setVariable(String name, String value) {
            if (name != null && !name.isBlank()) {
                variables.put(name, value == null ? "" : value);
            }
        }

        public String getVariable(String name) {
            return variables.get(name);
        }

        public TclResult execute(String script) {
            final var localLogStart = log.size();
            try {
                final var result = executeScript(script == null ? "" : script);
                return new TclResult(true, result, "", log.subList(localLogStart, log.size()));
            } catch (TclError error) {
                return new TclResult(false, "", error.getMessage(),
                        log.subList(localLogStart, log.size()));
            }
        }

        private String executeScript(String script) throws TclError {
            final var commands = splitTclCommands(script);
            var last = "";
            for (final var command : commands) {
                final var trimmed = command.trim();
                if (trimmed.isEmpty() || trimmed.startsWith("#")) {
                    continue;
                }
                last = executeCommand(trimmed);
            }
            return last;
        }

        private String executeCommand(String command) throws TclError {
            final var words = splitTclWords(command);
            if (words.isEmpty()) {
                return "";
            }
            final var name = words.get(0);
            if (DENIED.contains(name)) {
                throw new TclError("Tcl command '" + name + "' is not permitted");
            }
            if (!ALLOWED.contains(name)) {
                throw new TclError("Tcl command '" + name + "' is not supported");
            }
            final var args = words.subList(1, words.size());
            switch (name) {
                case "set" -> {
                    if (args.isEmpty() || args.size() > 2) {
                        throw new TclError("wrong # args: should be \"set varName ?newValue?\"");
                    }
                    if (args.size() == 1) {
                        return variableOrEmpty(args.get(0));
                    }
                    variables.put(args.get(0), args.get(1));
                    return args.get(1);
                }
                case "get", "examine" -> {
                    if (args.isEmpty()) {
                        throw new TclError("wrong # args: should be \"examine signal\"");
                    }
                    return variableOrEmpty(args.get(args.size() - 1));
                }
                case "force" -> {
                    if (args.size() < 2) {
                        throw new TclError("wrong # args: should be \"force signal value\"");
                    }
                    final var value = args.get(args.size() - 1);
                    final var sig = args.get(args.size() - 2);
                    variables.put(sig, value);
                    return value;
                }
                case "puts", "echo" -> {
                    final var builder = new StringBuilder();
                    for (final var arg : args) {
                        if (arg.equals("-nonewline")) {
                            continue;
                        }
                        if (builder.length() > 0) {
                            builder.append(' ');
                        }
                        builder.append(arg);
                    }
                    log.add(builder.toString());
                    return builder.toString();
                }
                case "expr" -> {
                    if (args.isEmpty()) {
                        throw new TclError("wrong # args: should be \"expr expression\"");
                    }
                    final var expression = String.join(" ", args);
                    return Long.toString(evalTclExpr(expression));
                }
                case "incr" -> {
                    if (args.isEmpty() || args.size() > 2) {
                        throw new TclError("wrong # args: should be \"incr varName ?increment?\"");
                    }
                    final long delta = args.size() == 2 ? parseLong(args.get(1)) : 1;
                    final long current = parseLong(variableOrEmpty(args.get(0)));
                    final var next = current + delta;
                    variables.put(args.get(0), Long.toString(next));
                    return Long.toString(next);
                }
                case "if" -> {
                    return evalTclIf(args);
                }
                case "list" -> {
                    return String.join(" ", args);
                }
                case "llength" -> {
                    if (args.isEmpty()) {
                        return "0";
                    }
                    final var text = args.get(0).trim();
                    return Integer.toString(text.isEmpty() ? 0 : text.split("\\s+").length);
                }
                case "lindex" -> {
                    if (args.size() < 2) {
                        throw new TclError("wrong # args: should be \"lindex list index\"");
                    }
                    final var items = args.get(0).trim().isEmpty() ? new String[0]
                            : args.get(0).trim().split("\\s+");
                    final int index = (int) parseLong(args.get(1));
                    if (index < 0 || index >= items.length) {
                        return "";
                    }
                    return items[index];
                }
                case "run" -> {
                    return "";
                }
                case "return" -> {
                    return args.isEmpty() ? "" : args.get(0);
                }
                case "error" -> {
                    throw new TclError(args.isEmpty() ? "error" : String.join(" ", args));
                }
                default -> throw new TclError("Tcl command '" + name + "' is not supported");
            }
        }

        private String evalTclIf(List<String> args) throws TclError {
            var i = 0;
            while (i < args.size()) {
                final var cond = args.get(i++);
                if (cond.equalsIgnoreCase("else")) {
                    if (i >= args.size()) {
                        throw new TclError("if else missing body");
                    }
                    return executeScript(args.get(i));
                }
                if (i >= args.size()) {
                    throw new TclError("if missing body");
                }
                final var body = args.get(i++);
                if (evalTclExpr(cond) != 0) {
                    return executeScript(body);
                }
                if (i < args.size() && args.get(i).equalsIgnoreCase("elseif")) {
                    i++;
                    continue;
                }
                if (i < args.size() && args.get(i).equalsIgnoreCase("else")) {
                    i++;
                    if (i >= args.size()) {
                        throw new TclError("if else missing body");
                    }
                    return executeScript(args.get(i));
                }
            }
            return "";
        }

        private String variableOrEmpty(String name) throws TclError {
            if (!variables.containsKey(name)) {
                throw new TclError("can't read \"" + name + "\": no such variable");
            }
            return variables.get(name);
        }

        private long parseLong(String text) throws TclError {
            try {
                final var trimmed = text.trim();
                if (trimmed.startsWith("0x") || trimmed.startsWith("0X")) {
                    return Long.parseLong(trimmed.substring(2), 16);
                }
                return Long.parseLong(trimmed);
            } catch (NumberFormatException exception) {
                throw new TclError("expected integer but got \"" + text + "\"");
            }
        }

        private static List<String> splitTclCommands(String script) {
            final var commands = new ArrayList<String>();
            final var current = new StringBuilder();
            var braceDepth = 0;
            var inQuote = false;
            for (var i = 0; i < script.length(); i++) {
                final char c = script.charAt(i);
                if (c == '\\' && i + 1 < script.length()) {
                    current.append(c).append(script.charAt(++i));
                    continue;
                }
                if (!inQuote && c == '{') {
                    braceDepth++;
                } else if (!inQuote && c == '}' && braceDepth > 0) {
                    braceDepth--;
                } else if (!inQuote && braceDepth == 0 && c == '"') {
                    inQuote = !inQuote;
                }
                if (braceDepth == 0 && !inQuote && (c == '\n' || c == ';')) {
                    commands.add(current.toString());
                    current.setLength(0);
                } else {
                    current.append(c);
                }
            }
            if (current.length() > 0) {
                commands.add(current.toString());
            }
            return commands;
        }

        private List<String> splitTclWords(String command) throws TclError {
            final var words = new ArrayList<String>();
            var i = 0;
            while (i < command.length()) {
                final char c = command.charAt(i);
                if (Character.isWhitespace(c)) {
                    i++;
                    continue;
                }
                if (c == '{') {
                    var depth = 1;
                    i++;
                    final int start = i;
                    while (i < command.length() && depth > 0) {
                        final char ch = command.charAt(i);
                        if (ch == '\\' && i + 1 < command.length()) {
                            i += 2;
                            continue;
                        }
                        if (ch == '{') {
                            depth++;
                        } else if (ch == '}') {
                            depth--;
                            if (depth == 0) {
                                break;
                            }
                        }
                        i++;
                    }
                    if (depth != 0) {
                        throw new TclError("unmatched brace in command");
                    }
                    words.add(command.substring(start, i));
                    i++;
                    continue;
                }
                if (c == '"') {
                    i++;
                    final var word = new StringBuilder();
                    while (i < command.length() && command.charAt(i) != '"') {
                        final char ch = command.charAt(i);
                        if (ch == '\\' && i + 1 < command.length()) {
                            word.append(unescape(command.charAt(i + 1)));
                            i += 2;
                        } else if (ch == '[') {
                            throw new TclError("command substitution is not supported");
                        } else if (ch == '$') {
                            i = appendVariable(command, i, word);
                        } else {
                            word.append(ch);
                            i++;
                        }
                    }
                    if (i >= command.length()) {
                        throw new TclError("unmatched quote in command");
                    }
                    i++;
                    words.add(word.toString());
                    continue;
                }
                final var word = new StringBuilder();
                while (i < command.length() && !Character.isWhitespace(command.charAt(i))) {
                    final char ch = command.charAt(i);
                    if (ch == '\\' && i + 1 < command.length()) {
                        word.append(unescape(command.charAt(i + 1)));
                        i += 2;
                    } else if (ch == '[') {
                        throw new TclError("command substitution is not supported");
                    } else if (ch == '$') {
                        i = appendVariable(command, i, word);
                    } else if (ch == '}' && word.length() == 0) {
                        throw new TclError("unmatched brace in command");
                    } else {
                        word.append(ch);
                        i++;
                    }
                }
                words.add(word.toString());
            }
            return words;
        }

        private int appendVariable(String command, int dollar, StringBuilder out)
                throws TclError {
            var i = dollar + 1;
            if (i < command.length() && command.charAt(i) == '{') {
                final int close = command.indexOf('}', i + 1);
                if (close < 0) {
                    throw new TclError("unmatched variable brace");
                }
                final var varName = command.substring(i + 1, close);
                out.append(variableOrEmpty(varName));
                return close + 1;
            }
            final int start = i;
            while (i < command.length()
                    && (Character.isLetterOrDigit(command.charAt(i))
                            || command.charAt(i) == '_')) {
                i++;
            }
            if (start == i) {
                out.append('$');
                return dollar + 1;
            }
            out.append(variableOrEmpty(command.substring(start, i)));
            return i;
        }

        private static char unescape(char c) {
            return switch (c) {
                case 'n' -> '\n';
                case 't' -> '\t';
                case 'r' -> '\r';
                default -> c;
            };
        }

        private long evalTclExpr(String expression) throws TclError {
            final var parser = new TclExprParser(expression, this);
            final long value = parser.parseOr();
            parser.expectEnd();
            return value;
        }

        private static final class TclExprParser {
            private static final class EvalFailure extends RuntimeException {
                EvalFailure(String message) {
                    super(message);
                }
            }

            private final String text;
            private final TclRestrictedInterpreter interpreter;
            private int pos;

            TclExprParser(String text, TclRestrictedInterpreter interpreter) {
                this.text = text;
                this.interpreter = interpreter;
            }

            void expectEnd() throws TclError {
                skipWs();
                if (pos != text.length()) {
                    throw new TclError("unexpected expression text: " + text.substring(pos));
                }
            }

            private void skipWs() {
                while (pos < text.length() && Character.isWhitespace(text.charAt(pos))) {
                    pos++;
                }
            }

            private boolean accept(String token) {
                skipWs();
                if (text.startsWith(token, pos)) {
                    if (token.chars().allMatch(Character::isLetter)) {
                        final int end = pos + token.length();
                        if (end < text.length() && (Character.isLetterOrDigit(text.charAt(end))
                                || text.charAt(end) == '_')) {
                            return false;
                        }
                    }
                    pos += token.length();
                    return true;
                }
                return false;
            }

            long parseOr() throws TclError {
                var left = parseAnd();
                while (true) {
                    if (accept("||")) {
                        final long right = parseAnd();
                        left = (left != 0 || right != 0) ? 1 : 0;
                    } else {
                        return left;
                    }
                }
            }

            long parseAnd() throws TclError {
                var left = parseBitOr();
                while (true) {
                    if (accept("&&")) {
                        final long right = parseBitOr();
                        left = (left != 0 && right != 0) ? 1 : 0;
                    } else {
                        return left;
                    }
                }
            }

            long parseBitOr() throws TclError {
                var left = parseBitXor();
                while (true) {
                    skipWs();
                    if (pos < text.length() && text.charAt(pos) == '|'
                            && !text.startsWith("||", pos)) {
                        pos++;
                        left = left | parseBitXor();
                    } else {
                        return left;
                    }
                }
            }

            long parseBitXor() throws TclError {
                var left = parseBitAnd();
                while (true) {
                    skipWs();
                    if (pos < text.length() && text.charAt(pos) == '^') {
                        pos++;
                        left = left ^ parseBitAnd();
                    } else {
                        return left;
                    }
                }
            }

            long parseBitAnd() throws TclError {
                var left = parseEquality();
                while (true) {
                    skipWs();
                    if (pos < text.length() && text.charAt(pos) == '&'
                            && !text.startsWith("&&", pos)) {
                        pos++;
                        left = left & parseEquality();
                    } else {
                        return left;
                    }
                }
            }

            long parseEquality() throws TclError {
                var left = parseRelational();
                while (true) {
                    if (accept("==")) {
                        left = left == parseRelational() ? 1 : 0;
                    } else if (accept("!=")) {
                        left = left != parseRelational() ? 1 : 0;
                    } else {
                        return left;
                    }
                }
            }

            long parseRelational() throws TclError {
                var left = parseShift();
                while (true) {
                    if (accept("<=")) {
                        left = left <= parseShift() ? 1 : 0;
                    } else if (accept(">=")) {
                        left = left >= parseShift() ? 1 : 0;
                    } else if (accept("<")) {
                        left = left < parseShift() ? 1 : 0;
                    } else if (accept(">")) {
                        left = left > parseShift() ? 1 : 0;
                    } else {
                        return left;
                    }
                }
            }

            long parseShift() throws TclError {
                var left = parseAdditive();
                while (true) {
                    if (accept("<<")) {
                        left = left << (int) parseAdditive();
                    } else if (accept(">>")) {
                        left = left >> (int) parseAdditive();
                    } else {
                        return left;
                    }
                }
            }

            long parseAdditive() throws TclError {
                var left = parseMultiplicative();
                while (true) {
                    skipWs();
                    if (pos < text.length() && text.charAt(pos) == '+') {
                        pos++;
                        left += parseMultiplicative();
                    } else if (pos < text.length() && text.charAt(pos) == '-') {
                        pos++;
                        left -= parseMultiplicative();
                    } else {
                        return left;
                    }
                }
            }

            long parseMultiplicative() throws TclError {
                var left = parseUnary();
                while (true) {
                    if (accept("*")) {
                        left *= parseUnary();
                    } else if (accept("/")) {
                        final long right = parseUnary();
                        if (right == 0) {
                            throw new TclError("division by zero");
                        }
                        left /= right;
                    } else if (accept("%")) {
                        final long right = parseUnary();
                        if (right == 0) {
                            throw new TclError("division by zero");
                        }
                        left %= right;
                    } else {
                        return left;
                    }
                }
            }

            long parseUnary() throws TclError {
                skipWs();
                if (pos < text.length()) {
                    final char c = text.charAt(pos);
                    if (c == '-' && !text.startsWith("--", pos)) {
                        pos++;
                        return -parseUnary();
                    }
                    if (c == '+') {
                        pos++;
                        return parseUnary();
                    }
                    if (c == '~') {
                        pos++;
                        return ~parseUnary();
                    }
                    if (c == '!' && !text.startsWith("!=", pos)) {
                        pos++;
                        return parseUnary() == 0 ? 1 : 0;
                    }
                }
                return parsePrimary();
            }

            long parsePrimary() throws TclError {
                skipWs();
                if (pos >= text.length()) {
                    throw new TclError("unexpected end of expression");
                }
                final char c = text.charAt(pos);
                if (c == '(') {
                    pos++;
                    final long value = parseOr();
                    skipWs();
                    if (pos >= text.length() || text.charAt(pos) != ')') {
                        throw new TclError("missing ')' in expression");
                    }
                    pos++;
                    return value;
                }
                if (c == '$') {
                    final var builder = new StringBuilder();
                    pos = interpreter.appendVariable(text, pos, builder);
                    try {
                        return interpreter.parseLong(builder.toString());
                    } catch (TclError error) {
                        throw new EvalFailure(error.getMessage());
                    }
                }
                final int start = pos;
                if (c == '0' && pos + 1 < text.length()
                        && (text.charAt(pos + 1) == 'x' || text.charAt(pos + 1) == 'X')) {
                    pos += 2;
                    while (pos < text.length()
                            && Character.digit(text.charAt(pos), 16) >= 0) {
                        pos++;
                    }
                } else {
                    while (pos < text.length() && Character.isDigit(text.charAt(pos))) {
                        pos++;
                    }
                }
                if (start == pos) {
                    throw new TclError("unsupported expression token at: "
                            + text.substring(pos));
                }
                final var raw = text.substring(start, pos);
                try {
                    if (raw.startsWith("0x") || raw.startsWith("0X")) {
                        return Long.parseLong(raw.substring(2), 16);
                    }
                    return Long.parseLong(raw);
                } catch (NumberFormatException exception) {
                    throw new TclError("invalid integer in expression: " + raw);
                }
            }
        }

        private static final class TclError extends Exception {
            TclError(String message) {
                super(message);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Temporary parse/behaviour self-check

    /**
     * Runs temporary parsing and behaviour checks against all four components and returns the
     * verified checks plus the known uncovered/unsupported areas. Does not touch the file system
     * or execute any external process.
     */
    public static SelfCheckResult selfCheck() {
        final var checks = new ArrayList<String>();
        final var failures = new ArrayList<String>();
        final var uncovered = new LinkedHashSet<String>();
        final var vhdlTemplate = VHDL_TEMPLATE;
        try {
            final var def = create(COMPONENT_VHDL_ENTITY, "vhdl-check",
                    Map.of("Content", vhdlTemplate));
            final var state = def.vhdl();
            if (state == null || state.parseError() != null) {
                failures.add("default VHDL template failed to parse: "
                        + (state == null ? "wrong state" : state.parseError()));
            } else if (!state.entityName().equals("VHDL_Component")
                    || def.port("horloge_i") == null || def.port("horloge_i").width() != 1
                    || def.port("val_i") == null || def.port("val_i").width() != 4
                    || def.port("max_o") == null || def.port("cpt_o") == null
                    || def.port("val_i").dx() != 0
                    || def.port("cpt_o").dx() != COMPONENT_WIDTH) {
                failures.add("VHDL template entity/port geometry mismatch");
            } else {
                checks.add("VHDL Entity template parses entity VHDL_Component with upstream "
                        + "port widths/geometry");
            }
            uncovered.addAll(def.uncovered());
        } catch (RuntimeException exception) {
            failures.add("VHDL template check threw: " + exception);
        }
        try {
            final var vhdl = """
                    library ieee;
                    use ieee.std_logic_1164.all;
                    entity comb is
                      port(
                        a : in std_logic;
                        b : in std_logic;
                        y : out std_logic;
                        z : out std_logic_vector(1 downto 0)
                      );
                    end comb;
                    architecture rtl of comb is
                    begin
                      y <= a and b;
                      z(0) <= a xor b;
                      z(1) <= not a;
                    end rtl;
                    """;
            final var def = create(COMPONENT_VHDL_ENTITY, "vhdl-comb", Map.of("content", vhdl));
            final var out1 = def.node().evaluate(Map.of(
                    "a", Value.TRUE, "b", Value.FALSE));
            final var out2 = def.node().evaluate(Map.of(
                    "a", Value.TRUE, "b", Value.TRUE));
            if (!Value.FALSE.equals(out1.get("y"))
                    || !Value.known(2, 1).equals(out1.get("z"))
                    || !Value.TRUE.equals(out2.get("y"))
                    || !Value.known(2, 0).equals(out2.get("z"))) {
                failures.add("VHDL combinational evaluation mismatch: " + out1 + " / " + out2);
            } else {
                checks.add("VHDL combinational concurrent assignments evaluate four-state "
                        + "logic/vectors");
            }
            final var processVhdl = """
                    entity p is port(a : in std_logic; y : out std_logic); end p;
                    architecture r of p is begin
                      process(a) begin y <= a; end process;
                    end r;
                    """;
            final var pdef = create(COMPONENT_VHDL_ENTITY, "vhdl-proc",
                    Map.of("content", processVhdl));
            if (pdef.vhdl().uncovered().stream()
                    .noneMatch(s -> s.contains("process"))) {
                failures.add("VHDL process construct was not reported as uncovered");
            } else {
                checks.add("VHDL unsupported process construct reports an uncovered item");
            }
            uncovered.add("VHDL process/sequential probe: "
                    + pdef.vhdl().uncovered().stream()
                            .filter(s -> s.contains("process")).findFirst().orElse(""));
        } catch (RuntimeException exception) {
            failures.add("VHDL combinational check threw: " + exception);
        }
        try {
            final var blif = """
                    .model and2
                    .inputs a b
                    .outputs y
                    .names a b y
                    11 1
                    .end
                    """;
            final var def = create(COMPONENT_BLIF, "blif-and", Map.of("Content", blif));
            if (def.blif() == null || def.blif().parseError() != null
                    || def.port("a") == null || def.port("a").width() != 1
                    || def.port("y") == null || def.port("y").dx() != COMPONENT_WIDTH) {
                failures.add("BLIF AND parse/ports mismatch: "
                        + (def.blif() == null ? "wrong state" : def.blif().parseError()));
            } else {
                final var t = def.node().evaluate(Map.of("a", Value.TRUE, "b", Value.TRUE));
                final var f = def.node().evaluate(Map.of("a", Value.TRUE, "b", Value.FALSE));
                if (!Value.TRUE.equals(t.get("y")) || !Value.FALSE.equals(f.get("y"))) {
                    failures.add("BLIF combinational evaluation mismatch: " + t + " / " + f);
                } else {
                    checks.add("BLIF Component parses .inputs/.outputs/.names and evaluates "
                            + "combinational cover");
                }
            }
            final var template = create(COMPONENT_BLIF, "blif-template", Map.of());
            if (template.blif() == null || template.blif().parseError() != null
                    || template.port("button") == null || template.port("reset") == null
                    || template.port("light_out") == null
                    || template.blif().hasSequentialCells()) {
                failures.add("BLIF default template parse/ports mismatch");
            } else {
                checks.add("BLIF Component template parses combinational lightswitch");
            }
            final var busBlif = """
                    .model bus
                    .inputs a[0] a[1] b
                    .outputs y[0] y[1]
                    .names a[0] a[1] y[0]
                    01 1
                    10 1
                    .names b y[1]
                    0 1
                    .end
                    """;
            final var busDef = create(COMPONENT_BLIF, "blif-bus", Map.of("content", busBlif));
            final var busOut = busDef.node().evaluate(Map.of(
                    "a", Value.known(2, 2), "b", Value.FALSE));
            if (!Value.known(2, 3).equals(busOut.get("y"))) {
                failures.add("BLIF bus/bit aggregation mismatch: " + busOut
                        + " ports=" + busDef.ports());
            } else {
                checks.add("BLIF Component aggregates indexed bus ports in upstream sorted order");
            }
            uncovered.addAll(def.blif().uncovered());
        } catch (RuntimeException exception) {
            failures.add("BLIF check threw: " + exception);
        }
        try {
            final var reds = create(COMPONENT_TCL_REDS, "tcl-reds", Map.of());
            final var tcl = reds.tcl();
            if (tcl == null || reds.ports().size() != 42
                    || reds.node().inputs().size() != 23
                    || reds.node().outputs().size() != 19
                    || reds.port("Hex0_obs") == null || reds.port("Hex0_obs").width() != 4
                    || reds.port("Result_A_obs") == null
                    || reds.port("Result_A_obs").width() != 16
                    || reds.port("seg7_obs") == null || reds.port("seg7_obs").width() != 8
                    || reds.port("Val_A_sti") == null || reds.port("Val_A_sti").width() != 16
                    || reds.port("rst_o") == null || !tcl.hasClockPort()) {
                failures.add("TCL REDS console port layout mismatch");
            } else {
                final var out = reds.node().evaluate(Map.of(
                        "sysclk_i", Value.FALSE, "rst_in", Value.TRUE));
                if (!Value.unknown(16).equals(out.get("Val_A_sti"))) {
                    failures.add("TCL REDS default output mismatch");
                } else {
                    checks.add("TCL REDS console has all 23 upstream inputs/19 outputs, "
                            + "widths, geometry and sysclk_i clock");
                }
            }
            uncovered.addAll(reds.uncovered());
        } catch (RuntimeException exception) {
            failures.add("TCL REDS check threw: " + exception);
        }
        try {
            final var iface = """
                    library ieee;
                    use ieee.std_logic_1164.all;
                    entity tcl_if is
                      port(
                        a : in std_logic;
                        sysclk_i : in std_logic;
                        y : out std_logic
                      );
                    end tcl_if;
                    """;
            final var generic = create(COMPONENT_TCL_GENERIC, "tcl-generic", Map.of(
                    "filePath", "/tmp/example.tcl",
                    "content", iface,
                    "script", "set y $a\n"));
            final var tcl = generic.tcl();
            if (tcl == null || generic.port("a") == null || generic.port("y") == null
                    || !tcl.hasClockPort()) {
                failures.add("TCL generic interface parse mismatch");
            } else {
                final var first = generic.node().evaluate(Map.of(
                        "a", Value.TRUE, "sysclk_i", Value.FALSE));
                final var held = generic.node().evaluate(Map.of(
                        "a", Value.FALSE, "sysclk_i", Value.FALSE));
                final var ticked = generic.node().evaluate(Map.of(
                        "a", Value.FALSE, "sysclk_i", Value.TRUE));
                if (!Value.TRUE.equals(first.get("y"))
                        || !Value.TRUE.equals(held.get("y"))
                        || !Value.FALSE.equals(ticked.get("y"))
                        || tcl.ticks() != 2) {
                    failures.add("TCL generic clock/script behaviour mismatch: "
                            + first + " / " + held + " / " + ticked);
                } else {
                    checks.add("TCL generic parses VHDL entity ports and evaluates restricted "
                            + "script only on sysclk_i changes");
                }
                final var blocked = tcl.runRestricted("exec echo dangerous");
                final var allowed = tcl.runRestricted("expr {$a + 2}");
                if (blocked.ok() || !blocked.error().contains("not permitted")
                        || !allowed.ok()) {
                    failures.add("TCL restricted interpreter permission check failed");
                } else {
                    checks.add("TCL restricted interpreter denies exec and evaluates safe expr");
                }
            }
            uncovered.addAll(generic.uncovered());
        } catch (RuntimeException exception) {
            failures.add("TCL generic check threw: " + exception);
        }
        if (uncovered.stream().anyMatch(String::isEmpty)) {
            uncovered.remove("");
        }
        return new SelfCheckResult(failures.isEmpty(), checks, failures,
                new ArrayList<>(uncovered));
    }

    // ---------------------------------------------------------------------------------------------
    // Shared helpers

    private static Map<String, String> normalizeAttributes(Map<String, ?> raw) {
        final var result = new LinkedHashMap<String, String>();
        if (raw == null) {
            return result;
        }
        for (final var entry : raw.entrySet()) {
            if (entry.getKey() == null || entry.getValue() == null) {
                continue;
            }
            if (entry.getValue() instanceof TclService) {
                continue;
            }
            final var key = entry.getKey().trim().toLowerCase(Locale.ROOT);
            if (key.isEmpty()) {
                continue;
            }
            result.put(key, String.valueOf(entry.getValue()));
        }
        return result;
    }

    private static String firstNonBlank(Map<String, String> attrs, String... keys) {
        for (final var key : keys) {
            final var value = attrs.get(key);
            if (value != null && !value.isBlank()) {
                return value;
            }
        }
        return null;
    }

    private static String compact(String text) {
        final var builder = new StringBuilder();
        if (text == null) {
            return "";
        }
        for (var i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        return builder.toString();
    }

    private static Value fitValue(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        if (value.width() < width) {
            return value.extendWidth(width, Value.Signal.UNKNOWN);
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width; i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    private static Value concatValues(Value left, Value right) {
        final int total = left.width() + right.width();
        if (total > Value.MAX_WIDTH) {
            return Value.error(1);
        }
        var result = Value.unknown(total);
        for (var i = 0; i < right.width(); i++) {
            result = result.set(i, right.get(i));
        }
        for (var i = 0; i < left.width(); i++) {
            result = result.set(right.width() + i, left.get(i));
        }
        return result;
    }

    private static boolean truthy(Value value) {
        if (value == null || value.width() == 0) {
            return false;
        }
        final var bit = value.get(0);
        return bit == Value.Signal.TRUE;
    }

    private static Value logicStringValue(String literal) {
        final int width = literal.length();
        if (width == 0) {
            return Value.unknown(1);
        }
        if (width > Value.MAX_WIDTH) {
            return Value.error(1);
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width; i++) {
            final char c = literal.charAt(width - 1 - i);
            result = result.set(i, charSignal(c));
        }
        return result;
    }

    private static Value charValue(char c) {
        return switch (charSignal(c)) {
            case FALSE -> Value.FALSE;
            case TRUE -> Value.TRUE;
            case ERROR -> Value.ERROR;
            default -> Value.UNKNOWN;
        };
    }

    private static Value.Signal charSignal(char c) {
        return switch (Character.toUpperCase(c)) {
            case '0', 'L' -> Value.Signal.FALSE;
            case '1', 'H' -> Value.Signal.TRUE;
            case 'E' -> Value.Signal.ERROR;
            default -> Value.Signal.UNKNOWN;
        };
    }

    private static byte levelOf(Value.Signal signal) {
        return switch (signal) {
            case FALSE -> (byte) BlifCompiled.LEV_LOW;
            case TRUE -> (byte) BlifCompiled.LEV_HIGH;
            case ERROR -> (byte) BlifCompiled.LEV_ERR;
            default -> (byte) BlifCompiled.LEV_NONE;
        };
    }

    private static Value.Signal valueOfLevel(int level) {
        return switch (level) {
            case BlifCompiled.LEV_LOW -> Value.Signal.FALSE;
            case BlifCompiled.LEV_HIGH -> Value.Signal.TRUE;
            case BlifCompiled.LEV_ERR -> Value.Signal.ERROR;
            default -> Value.Signal.UNKNOWN;
        };
    }

    private static Value parseLogicString(String raw, int width) {
        if (raw == null) {
            return Value.unknown(width);
        }
        final var text = raw.trim();
        if (text.isEmpty()) {
            return Value.unknown(width);
        }
        if (text.equalsIgnoreCase("true")) {
            return fitValue(Value.TRUE, width);
        }
        if (text.equalsIgnoreCase("false")) {
            return fitValue(Value.FALSE, width);
        }
        var source = text;
        if (source.length() > width) {
            source = source.substring(source.length() - width);
        }
        var result = Value.unknown(width);
        for (var i = 0; i < source.length(); i++) {
            final char c = source.charAt(source.length() - 1 - i);
            final var signal = switch (Character.toUpperCase(c)) {
                case '0', 'L' -> Value.Signal.FALSE;
                case '1', 'H' -> Value.Signal.TRUE;
                case 'E' -> Value.Signal.ERROR;
                default -> Value.Signal.UNKNOWN;
            };
            result = result.set(i, signal);
        }
        return result;
    }

    private static boolean isIdentifier(String text) {
        if (text == null || text.isEmpty()) {
            return false;
        }
        if (!(Character.isLetter(text.charAt(0)) || text.charAt(0) == '_')) {
            return false;
        }
        for (var i = 1; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (!(Character.isLetterOrDigit(c) || c == '_')) {
                return false;
            }
        }
        return true;
    }

    private static int skipWs(String text, int from) {
        var p = from;
        while (p < text.length() && Character.isWhitespace(text.charAt(p))) {
            p++;
        }
        return p;
    }

    private static int readIdentifierEnd(String text, int from) {
        var p = from;
        if (p < text.length()
                && (Character.isLetter(text.charAt(p)) || text.charAt(p) == '_')) {
            p++;
            while (p < text.length()
                    && (Character.isLetterOrDigit(text.charAt(p)) || text.charAt(p) == '_')) {
                p++;
            }
        }
        return p;
    }

    private static boolean matchesWordAt(String text, int pos, String word) {
        if (pos < 0 || pos + word.length() > text.length()) {
            return false;
        }
        if (!text.regionMatches(true, pos, word, 0, word.length())) {
            return false;
        }
        if (pos > 0 && (Character.isLetterOrDigit(text.charAt(pos - 1))
                || text.charAt(pos - 1) == '_')) {
            return false;
        }
        final int end = pos + word.length();
        return end >= text.length() || (!(Character.isLetterOrDigit(text.charAt(end))
                || text.charAt(end) == '_'));
    }

    private static int findKeyword(String text, String keyword, int from) {
        var pos = Math.max(0, from);
        while (pos + keyword.length() <= text.length()) {
            final int idx = indexOfIgnoreCase(text, keyword, pos);
            if (idx < 0) {
                return -1;
            }
            if (matchesWordAt(text, idx, keyword)) {
                return idx;
            }
            pos = idx + 1;
        }
        return -1;
    }

    private static int indexOfIgnoreCase(String text, String needle, int from) {
        for (var i = from; i + needle.length() <= text.length(); i++) {
            if (text.regionMatches(true, i, needle, 0, needle.length())) {
                return i;
            }
        }
        return -1;
    }

    private static int matchingParen(String text, int open) {
        var depth = 0;
        boolean inString = false;
        for (var i = open; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (inString) {
                if (c == '"') {
                    inString = false;
                }
                continue;
            }
            if (c == '"') {
                inString = true;
            } else if (c == '(') {
                depth++;
            } else if (c == ')') {
                depth--;
                if (depth == 0) {
                    return i;
                }
            }
        }
        return -1;
    }

    private static List<String> splitTopLevel(String text, char delimiter) {
        final var result = new ArrayList<String>();
        final var current = new StringBuilder();
        var depth = 0;
        var inString = false;
        var inChar = false;
        for (var i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (inString) {
                current.append(c);
                if (c == '"') {
                    inString = false;
                }
                continue;
            }
            if (inChar) {
                current.append(c);
                if (c == '\'') {
                    inChar = false;
                }
                continue;
            }
            if (c == '"') {
                inString = true;
                current.append(c);
            } else if (c == '\'') {
                inChar = true;
                current.append(c);
            } else if (c == '(') {
                depth++;
                current.append(c);
            } else if (c == ')') {
                depth = Math.max(0, depth - 1);
                current.append(c);
            } else if (c == delimiter && depth == 0) {
                result.add(current.toString());
                current.setLength(0);
            } else {
                current.append(c);
            }
        }
        result.add(current.toString());
        return result;
    }

    private static boolean startsKeyword(String lowerText, String keyword) {
        final var trimmed = lowerText.trim();
        if (!trimmed.startsWith(keyword)) {
            return false;
        }
        if (trimmed.length() == keyword.length()) {
            return true;
        }
        final char c = trimmed.charAt(keyword.length());
        return !(Character.isLetterOrDigit(c) || c == '_');
    }

    private static String firstWord(String text) {
        final var trimmed = text.trim();
        final int end = readIdentifierEnd(trimmed, 0);
        return end == 0 ? trimmed : trimmed.substring(0, end);
    }

    private static String compactWhitespace(String text) {
        return text.trim().replaceAll("\\s+", " ");
    }
}
