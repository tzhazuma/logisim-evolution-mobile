package com.logisim.evolution.mobile.core;

import java.math.BigInteger;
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
 * Structural FPGA netlist derived from a {@link CircProject} circuit.
 *
 * <p>Wire connectivity, component port geometry and net widths are obtained from
 * {@link CircSimulationMapper}, so the netlist follows exactly the same geometry rules as the
 * simulator: wire endpoints, collinear overlaps and T-junctions merge into nets, component ports
 * attach at their upstream offsets, and tunnels with the same label share a net.
 *
 * <p>Only synthesizable components are mapped: basic gates ({@code NOT Gate}, {@code Buffer},
 * {@code AND Gate}, {@code OR Gate}, {@code XOR Gate}, {@code NAND Gate}, {@code NOR Gate},
 * {@code XNOR Gate}), wiring constants ({@code Power}, {@code Ground}, {@code Constant}),
 * {@code Splitter}, top-level {@code Pin}s, and sequential {@code D Flip-Flop} / {@code Register}.
 * {@code Tunnel} is transparent in the net topology and {@code Probe} is ignored with a warning.
 * Every other component (plexers, arithmetic, counters, RAM, TTL, SoC, subcircuits, ...) is
 * skipped and reported in {@link Analysis#unsupported()} instead of producing wrong HDL.
 *
 * <p>Top-level ports are extracted from the circuit's {@code Pin} components with the same
 * direction / width rules as {@link FpgaCircuitPorts}: {@code tristate=true} is bidirectional,
 * {@code output=true} (or {@code type=output}) is an output, otherwise an input.
 */
public final class FpgaNetlist {

    /** Cell kinds supported by the structural HDL generators. */
    public enum CellType {
        CONSTANT,
        NOT,
        BUFFER,
        AND,
        OR,
        XOR,
        XNOR,
        NAND,
        NOR,
        DFF,
        REGISTER,
        SPLITTER
    }

    public enum Severity {
        WARNING,
        ERROR
    }

    /** One top-level circuit port. {@code netId} is {@code -1} when the pin has no mapped net. */
    public record Port(String name, int width, FpgaDirection direction, int netId) {
        public Port {
            Objects.requireNonNull(name, "name");
            Objects.requireNonNull(direction, "direction");
        }
    }

    /** One bit-level connection through a splitter. */
    public record SplitterBit(int combinedBit, int endNumber, int endBit) {
    }

    /** One net; widths and ids match {@link CircSimulationMapper.MappingResult#nets()}. */
    public record Net(int id, int width) {
    }

    /** A mapping / synthesis diagnostic. */
    public record Diagnostic(Severity severity, String code, String componentName, String lib,
            int x, int y, String message) {
        @Override
        public String toString() {
            return "[" + severity + "] " + code
                    + (componentName == null || componentName.isEmpty() ? ""
                            : " " + componentName)
                    + (message == null || message.isEmpty() ? "" : ": " + message);
        }
    }

    /** One mapped component. Pin cells are represented by {@link #ports()} instead. */
    public static final class Cell {
        private final String id;
        private final CellType type;
        private final String componentName;
        private final String lib;
        private final String label;
        private final int x;
        private final int y;
        private final int width;
        private final Map<String, Integer> inputs;
        private final Map<String, Integer> outputs;
        private final int inputCount;
        private final boolean[] negatedInputs;
        private final boolean xorOdd;
        private final String constantBits;
        private final String trigger;
        private final List<SplitterBit> splitterBits;
        private final int splitterFanout;
        private final int splitterIncoming;

        Cell(String id, CellType type, String componentName, String lib, String label, int x, int y,
                int width, Map<String, Integer> inputs, Map<String, Integer> outputs,
                int inputCount, boolean[] negatedInputs, boolean xorOdd, String constantBits,
                String trigger, List<SplitterBit> splitterBits, int splitterFanout,
                int splitterIncoming) {
            this.id = Objects.requireNonNull(id, "id");
            this.type = Objects.requireNonNull(type, "type");
            this.componentName = componentName == null ? "" : componentName;
            this.lib = lib == null ? "" : lib;
            this.label = label == null ? "" : label;
            this.x = x;
            this.y = y;
            this.width = width;
            this.inputs = Collections.unmodifiableMap(new LinkedHashMap<>(inputs));
            this.outputs = Collections.unmodifiableMap(new LinkedHashMap<>(outputs));
            this.inputCount = inputCount;
            this.negatedInputs = negatedInputs == null ? new boolean[0] : negatedInputs.clone();
            this.xorOdd = xorOdd;
            this.constantBits = constantBits == null ? "" : constantBits;
            this.trigger = trigger == null ? "rising" : trigger;
            this.splitterBits = Collections.unmodifiableList(new ArrayList<>(
                    splitterBits == null ? List.of() : splitterBits));
            this.splitterFanout = splitterFanout;
            this.splitterIncoming = splitterIncoming;
        }

        public String id() {
            return id;
        }

        public CellType type() {
            return type;
        }

        public String componentName() {
            return componentName;
        }

        public String lib() {
            return lib;
        }

        public String label() {
            return label;
        }

        public int x() {
            return x;
        }

        public int y() {
            return y;
        }

        /** Data width of the cell (gate/data width; incoming width for splitters). */
        public int width() {
            return width;
        }

        /** Cell input port name -> net id. */
        public Map<String, Integer> inputs() {
            return inputs;
        }

        /**
         * Cell output port name -> net id. For splitters this holds the bidirectional
         * {@code combined} and {@code end1..endN} nets.
         */
        public Map<String, Integer> outputs() {
            return outputs;
        }

        public int netId(String portName) {
            final Integer in = inputs.get(portName);
            if (in != null) {
                return in;
            }
            final Integer out = outputs.get(portName);
            return out == null ? -1 : out;
        }

        /** Number of gate inputs (0 for non-gates). */
        public int inputCount() {
            return inputCount;
        }

        public boolean negatedInput(int index) {
            return index >= 0 && index < negatedInputs.length && negatedInputs[index];
        }

        /** True for XOR/XNOR gates using odd-parity mode ({@code xor="odd"}). */
        public boolean xorOdd() {
            return xorOdd;
        }

        /** Constant bits MSB first, length {@link #width()}, for {@link CellType#CONSTANT}. */
        public String constantBits() {
            return constantBits;
        }

        /** Clock trigger of a flip-flop/register: {@code rising} or {@code falling}. */
        public String trigger() {
            return trigger;
        }

        public List<SplitterBit> splitterBits() {
            return splitterBits;
        }

        public int splitterFanout() {
            return splitterFanout;
        }

        public int splitterIncoming() {
            return splitterIncoming;
        }
    }

    /** Analysis summary of a netlist. */
    public static final class Analysis {
        private final int cellCount;
        private final int netCount;
        private final int portCount;
        private final List<Diagnostic> unsupported;
        private final List<Diagnostic> warnings;
        private final List<Diagnostic> errors;
        private final List<Diagnostic> diagnostics;

        Analysis(int cellCount, int netCount, int portCount, List<Diagnostic> diagnostics) {
            this.cellCount = cellCount;
            this.netCount = netCount;
            this.portCount = portCount;
            final var unsupportedList = new ArrayList<Diagnostic>();
            final var warningList = new ArrayList<Diagnostic>();
            final var errorList = new ArrayList<Diagnostic>();
            for (final var diagnostic : diagnostics) {
                if ("UNSUPPORTED_COMPONENT".equals(diagnostic.code())) {
                    unsupportedList.add(diagnostic);
                } else if (diagnostic.severity() == Severity.ERROR) {
                    errorList.add(diagnostic);
                } else {
                    warningList.add(diagnostic);
                }
            }
            this.unsupported = Collections.unmodifiableList(unsupportedList);
            this.warnings = Collections.unmodifiableList(warningList);
            this.errors = Collections.unmodifiableList(errorList);
            this.diagnostics = Collections.unmodifiableList(new ArrayList<>(diagnostics));
        }

        public int cellCount() {
            return cellCount;
        }

        public int netCount() {
            return netCount;
        }

        public int portCount() {
            return portCount;
        }

        /** Components that could not be mapped (unsupported list). */
        public List<Diagnostic> unsupported() {
            return unsupported;
        }

        public List<Diagnostic> warnings() {
            return warnings;
        }

        public List<Diagnostic> errors() {
            return errors;
        }

        public List<Diagnostic> diagnostics() {
            return diagnostics;
        }

        /** True when no unsupported component and no error-level diagnostic exists. */
        public boolean isValid() {
            return unsupported.isEmpty() && errors.isEmpty();
        }

        public String toText() {
            final var out = new StringBuilder();
            out.append("FPGA netlist analysis\n");
            out.append("cells: ").append(cellCount).append('\n');
            out.append("nets: ").append(netCount).append('\n');
            out.append("ports: ").append(portCount).append('\n');
            out.append("unsupported: ").append(unsupported.size()).append('\n');
            out.append("warnings: ").append(warnings.size()).append('\n');
            out.append("errors: ").append(errors.size()).append('\n');
            if (unsupported.isEmpty()) {
                out.append("unsupported list: none\n");
            } else {
                out.append("unsupported list:\n");
                for (final var diagnostic : unsupported) {
                    out.append("  ").append(diagnostic).append('\n');
                }
            }
            for (final var diagnostic : warnings) {
                out.append("  warning: ").append(diagnostic).append('\n');
            }
            for (final var diagnostic : errors) {
                out.append("  error: ").append(diagnostic).append('\n');
            }
            return out.toString();
        }
    }

    private final String circuitName;
    private final String topName;
    private final List<Port> ports;
    private final List<Net> nets;
    private final List<Cell> cells;
    private final List<Diagnostic> diagnostics;
    private final Analysis analysis;

    private FpgaNetlist(String circuitName, List<Port> ports, List<Net> nets,
            List<Cell> cells, List<Diagnostic> diagnostics) {
        this.circuitName = circuitName;
        this.topName = sanitizeIdentifier(circuitName);
        this.ports = Collections.unmodifiableList(new ArrayList<>(ports));
        this.nets = Collections.unmodifiableList(new ArrayList<>(nets));
        this.cells = Collections.unmodifiableList(new ArrayList<>(cells));
        this.diagnostics = Collections.unmodifiableList(new ArrayList<>(diagnostics));
        this.analysis = new Analysis(this.cells.size(), this.nets.size(), this.ports.size(),
                this.diagnostics);
    }

    /** Builds the netlist of the project's main circuit. */
    public static FpgaNetlist build(CircProject project) {
        if (project == null) {
            throw new IllegalArgumentException("project must not be null");
        }
        String name = project.mainCircuitName();
        if (name == null || name.isEmpty()) {
            if (project.circuits().isEmpty()) {
                throw new IllegalArgumentException("project has no circuits");
            }
            name = project.circuits().get(0).name();
        }
        return build(project, name);
    }

    /** Builds the netlist of the named circuit (or the main circuit when {@code null}). */
    public static FpgaNetlist build(CircProject project, String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        CircProject.Circuit circuit;
        if (circuitName == null || circuitName.isEmpty()) {
            final String main = project.mainCircuitName();
            circuit = main == null ? null : project.circuit(main);
            if (circuit == null && project.mainCircuitName() == null
                    && !project.circuits().isEmpty()) {
                circuit = project.circuits().get(0);
            }
        } else {
            circuit = project.circuit(circuitName);
        }
        if (circuit == null) {
            throw new IllegalArgumentException("unknown circuit: " + circuitName);
        }
        return build(project, circuit);
    }

    private static FpgaNetlist build(CircProject project, CircProject.Circuit circuit) {
        final var diagnostics = new ArrayList<Diagnostic>();
        final var libraries = libraryTable(project);
        final var kept = new ArrayList<CircProject.Component>();
        final var keptIndex = new java.util.IdentityHashMap<CircProject.Component, Integer>();
        for (final var component : circuit.components()) {
            final String lib = resolveLibrary(component, libraries);
            if (lib != null && isSupported(lib, component.name())) {
                keptIndex.put(component, kept.size());
                kept.add(component);
            } else {
                final String displayLib = lib != null ? lib
                        : component.hasLibrary() ? component.lib() : "";
                diagnostics.add(new Diagnostic(Severity.ERROR, "UNSUPPORTED_COMPONENT",
                        component.name(), displayLib, component.x(), component.y(),
                        "Unsupported component '" + component.name() + "'"
                                + (displayLib.isEmpty() ? "" : " in library '" + displayLib + "'")
                                + " at " + component.location() + " in circuit '"
                                + circuit.name() + "'; skipped by FPGA netlist mapping"));
            }
        }

        final var pendingPorts = new ArrayList<PendingPort>();
        for (final var component : circuit.components()) {
            if (!keptIndex.containsKey(component)) {
                continue;
            }
            final String lib = resolveLibrary(component, libraries);
            if (!"Wiring".equals(lib) || !"Pin".equals(component.name())) {
                continue;
            }
            final var attrs = lowerAttributes(component);
            final String label = attrs.getOrDefault("label", "").trim();
            if (label.isEmpty()) {
                diagnostics.add(new Diagnostic(Severity.ERROR, "PIN_WITHOUT_LABEL", "Pin",
                        "Wiring", component.x(), component.y(),
                        "Pin component at " + component.location()
                                + " has no label; skipped as top-level port"));
                continue;
            }
            final int width = parsePositiveInt(attrs.get("width"), 1);
            final FpgaDirection direction;
            final boolean outputFlag;
            if (isTrue(attrs.get("tristate"))) {
                direction = FpgaDirection.BIDIRECTIONAL;
                outputFlag = false;
            } else if (isTrue(attrs.get("output"))
                    || "output".equalsIgnoreCase(trim(attrs.get("type")))) {
                direction = FpgaDirection.OUTPUT;
                outputFlag = true;
            } else {
                direction = FpgaDirection.INPUT;
                outputFlag = false;
            }
            pendingPorts.add(new PendingPort(label, width, direction,
                    outputFlag ? "in" : "out", keptIndex.get(component)));
        }

        final List<Port> ports = new ArrayList<>();
        final List<Net> nets = new ArrayList<>();
        final List<Cell> cells = new ArrayList<>();
        CircSimulationMapper.MappingResult mapping = null;

        if (!kept.isEmpty() || !circuit.wires().isEmpty()) {
            final var filteredCircuit = new CircProject.Circuit(circuit.name(),
                    circuit.attributes(), circuit.extraAttributes(), kept, circuit.wires(), null);
            final var filteredProject = new CircProject(project.attributes(),
                    circuit.name(), project.libraries(), List.of(filteredCircuit));
            try {
                mapping = CircSimulationMapper.map(filteredProject, circuit.name());
            } catch (RuntimeException exception) {
                diagnostics.add(new Diagnostic(Severity.ERROR, "MAPPING_ERROR", "", "",
                        circuit.components().isEmpty() ? 0 : circuit.components().get(0).x(),
                        circuit.components().isEmpty() ? 0 : circuit.components().get(0).y(),
                        "Failed to map circuit '" + circuit.name() + "': "
                                + exception.getMessage()));
            }
        }

        if (mapping != null) {
            for (final var net : mapping.nets()) {
                nets.add(new Net(net.id(), net.width()));
            }
            for (final var pending : pendingPorts) {
                final String cid = "c" + pending.keptIndex;
                final var placement = mapping.port(cid, pending.portName);
                final int netId = placement == null ? -1 : placement.netId();
                ports.add(new Port(pending.name, pending.width, pending.direction, netId));
            }
            for (final var node : mapping.components()) {
                final String cid = node.id();
                final int index;
                try {
                    index = Integer.parseInt(cid.substring(1));
                } catch (RuntimeException exception) {
                    continue;
                }
                if (index < 0 || index >= kept.size()) {
                    continue;
                }
                final var info = mapping.info(cid);
                if (info == null) {
                    continue;
                }
                final var original = kept.get(index);
                final var placements = mapping.ports(cid);
                switch (info.kind()) {
                    case INPUT_PIN, OUTPUT_PIN -> {
                        // Represented by Port entries.
                    }
                    case PROBE -> diagnostics.add(new Diagnostic(Severity.WARNING,
                            "IGNORED_PROBE", "Probe", "Wiring", original.x(), original.y(),
                            "Probe at " + original.location()
                                    + " is ignored by FPGA netlist mapping"));
                    case TUNNEL -> {
                        // Tunnels merge nets in the mapper and need no HDL cell.
                    }
                    case POWER, GROUND, CONSTANT -> {
                        final var outputs = new LinkedHashMap<String, Integer>();
                        int width = 1;
                        for (final var placement : placements) {
                            if (!placement.input()) {
                                outputs.put(placement.portName(), placement.netId());
                                width = placement.width();
                            }
                        }
                        final String bits = constantBits(original, width, info.kind());
                        cells.add(new Cell("u" + cells.size(), CellType.CONSTANT,
                                original.name(), info.lib(), info.label(), original.x(),
                                original.y(), width, Map.of(), outputs, 0, null, false, bits,
                                "rising", List.of(), 0, 0));
                    }
                    case SPLITTER -> {
                        final var outputs = new LinkedHashMap<String, Integer>();
                        for (final var placement : placements) {
                            outputs.put(placement.portName(), placement.netId());
                        }
                        final var splitter = parseSplitter(original, outputs);
                        cells.add(new Cell("u" + cells.size(), CellType.SPLITTER, original.name(),
                                info.lib(), info.label(), original.x(), original.y(),
                                splitter.incoming, Map.of(), outputs, 0, null, false, "",
                                "rising", splitter.bits, splitter.fanout, splitter.incoming));
                    }
                    case MEMORY -> {
                        final String cname = info.name();
                        if ("D Flip-Flop".equals(cname)) {
                            final var inputs = new LinkedHashMap<String, Integer>();
                            final var outputs = new LinkedHashMap<String, Integer>();
                            for (final var placement : placements) {
                                if (placement.input()) {
                                    inputs.put(placement.portName(), placement.netId());
                                } else {
                                    outputs.put(placement.portName(), placement.netId());
                                }
                            }
                            final String trigger = parseTrigger(original, "rising", diagnostics);
                            cells.add(new Cell("u" + cells.size(), CellType.DFF,
                                    original.name(), info.lib(), info.label(), original.x(),
                                    original.y(), 1, inputs, outputs, 4, null, false, "",
                                    trigger, List.of(), 0, 0));
                        } else if ("Register".equals(cname)) {
                            final var inputs = new LinkedHashMap<String, Integer>();
                            final var outputs = new LinkedHashMap<String, Integer>();
                            int width = 1;
                            for (final var placement : placements) {
                                if (placement.input()) {
                                    inputs.put(placement.portName(), placement.netId());
                                } else {
                                    outputs.put(placement.portName(), placement.netId());
                                    if ("q".equals(placement.portName())) {
                                        width = placement.width();
                                    }
                                }
                            }
                            final String trigger = parseTrigger(original, "rising", diagnostics);
                            cells.add(new Cell("u" + cells.size(), CellType.REGISTER,
                                    original.name(), info.lib(), info.label(), original.x(),
                                    original.y(), width, inputs, outputs, 4, null, false, "",
                                    trigger, List.of(), 0, 0));
                        } else {
                            diagnostics.add(new Diagnostic(Severity.ERROR,
                                    "UNSUPPORTED_COMPONENT", original.name(), info.lib(),
                                    original.x(), original.y(),
                                    "Unsupported Memory component '" + cname + "' at "
                                            + original.location() + "; skipped"));
                        }
                    }
                    default -> {
                        final CellType type = mapGateType(info.kind());
                        if (type == null) {
                            diagnostics.add(new Diagnostic(Severity.ERROR,
                                    "UNSUPPORTED_COMPONENT", original.name(), info.lib(),
                                    original.x(), original.y(),
                                    "Unsupported mapped component '" + original.name()
                                            + "' at " + original.location() + "; skipped"));
                            break;
                        }
                        final var inputs = new LinkedHashMap<String, Integer>();
                        final var outputs = new LinkedHashMap<String, Integer>();
                        int width = 1;
                        final Set<String> inputNames = new LinkedHashSet<>();
                        for (final var placement : placements) {
                            if (placement.input()) {
                                inputs.put(placement.portName(), placement.netId());
                                inputNames.add(placement.portName());
                            } else {
                                outputs.put(placement.portName(), placement.netId());
                                if ("out".equals(placement.portName())) {
                                    width = placement.width();
                                }
                            }
                        }
                        final var attrs = lowerAttributes(original);
                        final int inputCount;
                        if (type == CellType.NOT || type == CellType.BUFFER) {
                            inputCount = 1;
                        } else {
                            int count = 0;
                            for (final var inputName : inputNames) {
                                if (inputName.matches("in\\d+")) {
                                    count = Math.max(count,
                                            Integer.parseInt(inputName.substring(2)) + 1);
                                }
                            }
                            inputCount = count;
                        }
                        final boolean[] negated = new boolean[inputCount];
                        for (final var entry : attrs.entrySet()) {
                            final String key = entry.getKey();
                            if (!key.matches("negate\\d+") || !isTrue(entry.getValue())) {
                                continue;
                            }
                            final int negIndex = Integer.parseInt(key.substring(6));
                            if (negIndex >= 0 && negIndex < inputCount) {
                                negated[negIndex] = true;
                            }
                        }
                        final boolean xorOdd = (type == CellType.XOR || type == CellType.XNOR)
                                && "odd".equalsIgnoreCase(trim(attrs.get("xor")));
                        cells.add(new Cell("u" + cells.size(), type, original.name(), info.lib(),
                                info.label(), original.x(), original.y(), width, inputs, outputs,
                                inputCount, negated, xorOdd, "", "rising", List.of(), 0, 0));
                    }
                }
            }
        } else {
            for (final var pending : pendingPorts) {
                ports.add(new Port(pending.name, pending.width, pending.direction, -1));
            }
        }

        return new FpgaNetlist(circuit.name(), ports, nets, cells, diagnostics);
    }

    private record PendingPort(String name, int width, FpgaDirection direction,
            String portName, int keptIndex) {
    }

    private static final class ParsedSplitter {
        final int incoming;
        final int fanout;
        final List<SplitterBit> bits;

        ParsedSplitter(int incoming, int fanout, List<SplitterBit> bits) {
            this.incoming = incoming;
            this.fanout = fanout;
            this.bits = bits;
        }
    }

    private static ParsedSplitter parseSplitter(CircProject.Component component,
            Map<String, Integer> outputs) {
        final var attrs = lowerAttributes(component);
        final int fanout = clamp(parsePositiveInt(attrs.get("fanout"), 2), 1, 64);
        final int incoming = parsePositiveInt(attrs.get("incoming"), 2);
        final int[] bitEnd = computeSplitterDistribution(fanout, incoming, 1);
        for (final var entry : attrs.entrySet()) {
            final String key = entry.getKey();
            if (!key.matches("bit\\d+")) {
                continue;
            }
            final int index = Integer.parseInt(key.substring(3));
            if (index < 0 || index >= incoming) {
                continue;
            }
            final String raw = trim(entry.getValue());
            if ("none".equalsIgnoreCase(raw)) {
                bitEnd[index] = 0;
            } else {
                try {
                    final int parsed = Integer.parseInt(raw);
                    if (parsed >= 0 && parsed < fanout) {
                        bitEnd[index] = parsed + 1;
                    }
                } catch (NumberFormatException ignored) {
                    // Mapper validation already rejected invalid values.
                }
            }
        }
        final int[] counters = new int[fanout + 1];
        final var bits = new ArrayList<SplitterBit>();
        for (int i = 0; i < incoming; i++) {
            final int end = bitEnd[i];
            if (end <= 0) {
                continue;
            }
            final int thread = counters[end]++;
            bits.add(new SplitterBit(i, end, thread));
        }
        return new ParsedSplitter(incoming, fanout, bits);
    }

    private static int[] computeSplitterDistribution(int fanout, int bits, int order) {
        final int[] result = new int[bits];
        if (order >= 0) {
            if (fanout >= bits) {
                for (int i = 0; i < bits; i++) {
                    result[i] = i + 1;
                }
            } else {
                final int threadsPerEnd = bits / fanout;
                int endsWithExtra = bits % fanout;
                int curEnd = -1;
                int leftInEnd = 0;
                for (int i = 0; i < bits; i++) {
                    if (leftInEnd == 0) {
                        ++curEnd;
                        leftInEnd = threadsPerEnd + (endsWithExtra > 0 ? 1 : 0);
                        if (endsWithExtra > 0) {
                            endsWithExtra--;
                        }
                    }
                    result[i] = curEnd + 1;
                    leftInEnd--;
                }
            }
        } else {
            for (int i = 0; i < bits; i++) {
                result[i] = fanout - (i % fanout);
            }
        }
        return result;
    }

    private static String parseTrigger(CircProject.Component component, String defaultTrigger,
            List<Diagnostic> diagnostics) {
        final var attrs = lowerAttributes(component);
        final String raw = trim(attrs.get("trigger")).toLowerCase(Locale.ROOT);
        if (raw.isEmpty()) {
            return defaultTrigger;
        }
        if (raw.equals("falling") || raw.equals("negedge") || raw.equals("negative")) {
            return "falling";
        }
        if (raw.equals("high") || raw.equals("low") || raw.equals("level")) {
            diagnostics.add(new Diagnostic(Severity.WARNING, "LEVEL_TRIGGER",
                    component.name(), "Memory", component.x(), component.y(),
                    "Level trigger '" + raw + "' on " + component.name() + " at "
                            + component.location() + " is approximated as a rising edge in HDL"));
            return "rising";
        }
        return "rising";
    }

    private static CellType mapGateType(CircSimulationMapper.Kind kind) {
        return switch (kind) {
            case NOT -> CellType.NOT;
            case BUFFER -> CellType.BUFFER;
            case AND -> CellType.AND;
            case OR -> CellType.OR;
            case XOR -> CellType.XOR;
            case XNOR -> CellType.XNOR;
            case NAND -> CellType.NAND;
            case NOR -> CellType.NOR;
            default -> null;
        };
    }

    private static String constantBits(CircProject.Component component, int width,
            CircSimulationMapper.Kind kind) {
        if (kind == CircSimulationMapper.Kind.GROUND) {
            return "0".repeat(width);
        }
        if (kind == CircSimulationMapper.Kind.POWER) {
            return "1".repeat(width);
        }
        final var attrs = lowerAttributes(component);
        final String raw = attrs.get("value");
        if (raw == null || raw.isBlank()) {
            return "1".repeat(width);
        }
        try {
            var text = raw.trim().toLowerCase(Locale.ROOT);
            boolean negative = false;
            if (text.startsWith("-") || text.startsWith("+")) {
                negative = text.startsWith("-");
                text = text.substring(1);
            }
            int radix = 10;
            if (text.startsWith("0x")) {
                radix = 16;
                text = text.substring(2);
            } else if (text.startsWith("0b")) {
                radix = 2;
                text = text.substring(2);
            } else if (text.startsWith("0") && text.length() > 1) {
                radix = 8;
                text = text.substring(1);
            }
            BigInteger value = new BigInteger(text, radix);
            if (negative) {
                value = value.negate();
            }
            final BigInteger mask = BigInteger.ONE.shiftLeft(width).subtract(BigInteger.ONE);
            final String bits = value.and(mask).toString(2);
            return bits.length() >= width ? bits.substring(bits.length() - width)
                    : "0".repeat(width - bits.length()) + bits;
        } catch (RuntimeException exception) {
            return "1".repeat(width);
        }
    }

    private static boolean isSupported(String lib, String name) {
        switch (lib) {
            case "Wiring":
                return switch (name) {
                    case "Pin", "Power", "Ground", "Constant", "Splitter", "Tunnel", "Probe" ->
                            true;
                    default -> false;
                };
            case "Gates":
                return switch (name) {
                    case "NOT Gate", "Buffer", "AND Gate", "OR Gate", "XOR Gate", "NAND Gate",
                            "NOR Gate", "XNOR Gate" -> true;
                    default -> false;
                };
            case "Memory":
                return "D Flip-Flop".equals(name) || "Register".equals(name);
            default:
                return false;
        }
    }

    private static Map<String, String> libraryTable(CircProject project) {
        final var table = new LinkedHashMap<String, String>();
        for (final var library : project.libraries()) {
            final String canonical = canonicalLibrary(library.desc());
            if (canonical != null) {
                table.put(library.name(), canonical);
            } else {
                final String fromName = canonicalLibrary(library.name());
                if (fromName != null) {
                    table.put(library.name(), fromName);
                }
            }
        }
        return table;
    }

    private static String canonicalLibrary(String raw) {
        if (raw == null) {
            return null;
        }
        var name = raw.trim();
        if (name.startsWith("#")) {
            name = name.substring(1);
        }
        name = name.toLowerCase(Locale.ROOT);
        return switch (name) {
            case "wiring" -> "Wiring";
            case "gates" -> "Gates";
            case "memory" -> "Memory";
            case "plexers" -> "Plexers";
            case "arithmetic" -> "Arithmetic";
            case "fparithmetic", "floatingpoint" -> "FPArithmetic";
            case "i/o" -> "I/O";
            case "input/output-extra" -> "Input/Output-Extra";
            case "ttl" -> "TTL";
            case "bfh-praktika", "bfhpraktika", "bfh" -> "BFH-Praktika";
            case "soc", "systemonachip", "system-on-a-chip" -> "Soc";
            case "hdl-ip", "hdlip", "hdl" -> "HDL-IP";
            case "tcl" -> "TCL";
            default -> null;
        };
    }

    private static String resolveLibrary(CircProject.Component component,
            Map<String, String> libraries) {
        final String raw = component.lib();
        if (!raw.isEmpty()) {
            final String fromTable = libraries.get(raw);
            if (fromTable != null) {
                return fromTable;
            }
            final String canonical = canonicalLibrary(raw);
            if (canonical != null) {
                return canonical;
            }
            return null;
        }
        final String name = component.name();
        if (name.equals("Pin") || name.equals("Probe") || name.equals("Power")
                || name.equals("Ground") || name.equals("Constant")
                || name.equals("Splitter") || name.equals("Tunnel")) {
            return "Wiring";
        }
        if (name.endsWith("Gate") || name.equals("Buffer")) {
            return "Gates";
        }
        if (name.equals("D Flip-Flop") || name.equals("Register")) {
            return "Memory";
        }
        return null;
    }

    private static Map<String, String> lowerAttributes(CircProject.Component component) {
        final var result = new LinkedHashMap<String, String>();
        for (final var entry : component.attributes().entrySet()) {
            result.put(entry.getKey().toLowerCase(Locale.ROOT), entry.getValue());
        }
        return result;
    }

    private static String trim(String value) {
        return value == null ? "" : value.trim();
    }

    private static boolean isTrue(String value) {
        return value != null && "true".equalsIgnoreCase(value.trim());
    }

    private static int parsePositiveInt(String value, int defaultValue) {
        if (value == null || value.isBlank()) {
            return defaultValue;
        }
        try {
            final int parsed = Integer.parseInt(value.trim());
            return parsed >= 1 ? parsed : defaultValue;
        } catch (NumberFormatException exception) {
            return defaultValue;
        }
    }

    private static int clamp(int value, int min, int max) {
        return Math.max(min, Math.min(max, value));
    }

    /** Sanitizes a circuit/port label into a legal VHDL/Verilog identifier stem. */
    public static String sanitizeIdentifier(String raw) {
        final var out = new StringBuilder();
        final String text = raw == null ? "" : raw.trim();
        for (int i = 0; i < text.length(); i++) {
            final char ch = text.charAt(i);
            if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '_') {
                out.append(ch);
            } else {
                out.append('_');
            }
        }
        String result = out.toString();
        while (result.contains("__")) {
            result = result.replace("__", "_");
        }
        if (result.isEmpty()) {
            result = "unnamed";
        }
        if (Character.isDigit(result.charAt(0))) {
            result = "_" + result;
        }
        if (isReserved(result)) {
            result = result + "_sig";
        }
        return result;
    }

    private static final Set<String> RESERVED = Set.of(
            "abs", "access", "after", "alias", "all", "always", "and", "architecture", "array",
            "assert", "assign", "attribute", "begin", "block", "body", "buffer", "bus", "case",
            "cell", "component", "configuration", "constant", "disconnect", "downto", "else",
            "elsif", "end", "entity", "exit", "file", "for", "function", "generate", "generic",
            "group", "guarded", "if", "impure", "in", "inertial", "inout", "input", "is", "label",
            "library", "linkage", "literal", "loop", "map", "mod", "module", "nand", "new", "next",
            "nor", "not", "null", "of", "on", "open", "or", "others", "out", "output", "package",
            "port", "postponed", "procedure", "process", "pure", "range", "record", "register",
            "reg", "reject", "rem", "report", "return", "rol", "ror", "select", "severity",
            "signal", "shared", "sla", "sll", "sra", "srl", "subtype", "then", "to", "transport",
            "type", "unaffected", "units", "until", "use", "variable", "wait", "when", "while",
            "wire", "with", "xnor", "xor");

    private static boolean isReserved(String name) {
        return RESERVED.contains(name.toLowerCase(Locale.ROOT));
    }

    public String circuitName() {
        return circuitName;
    }

    /** Sanitized top-level entity/module name derived from {@link #circuitName()}. */
    public String topName() {
        return topName;
    }

    public List<Port> ports() {
        return ports;
    }

    public List<Net> nets() {
        return nets;
    }

    public List<Cell> cells() {
        return cells;
    }

    public List<Diagnostic> diagnostics() {
        return diagnostics;
    }

    public Analysis analysis() {
        return analysis;
    }

    @Override
    public String toString() {
        return "FpgaNetlist{top=" + topName + ", ports=" + ports.size() + ", nets="
                + nets.size() + ", cells=" + cells.size() + ", unsupported="
                + analysis.unsupported().size() + "}";
    }
}
