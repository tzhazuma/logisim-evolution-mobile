package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeSet;

/**
 * Deterministic structural VHDL and Verilog generator for {@link FpgaNetlist}.
 *
 * <p>Entity/module ports come from the circuit pins extracted into the netlist, or from the
 * supplied {@link FpgaConstraints} (names, widths and directions) when present. Internal nets
 * become {@code signal} / {@code wire} declarations, gates and constants become concurrent
 * assignments, splitters become bit-slice assignments, and D flip-flops / registers become
 * clocked processes / {@code always} blocks.
 *
 * <p>When constraints are supplied the generated file starts with a comment header mapping every
 * port bit to its assigned board pin.
 */
public final class FpgaHdlGenerator {

    private FpgaHdlGenerator() {
    }

    /** Generates structural VHDL for the netlist. */
    public static String generateVhdl(FpgaNetlist netlist) {
        return generateVhdl(netlist, null);
    }

    /** Generates structural VHDL with a pin constraint header when constraints are non-null. */
    public static String generateVhdl(FpgaNetlist netlist, FpgaConstraints constraints) {
        Objects.requireNonNull(netlist, "netlist must not be null");
        return new Emitter(netlist, constraints, true).emit();
    }

    /** Generates structural Verilog for the netlist. */
    public static String generateVerilog(FpgaNetlist netlist) {
        return generateVerilog(netlist, null);
    }

    /** Generates structural Verilog with a pin constraint header when constraints are non-null. */
    public static String generateVerilog(FpgaNetlist netlist, FpgaConstraints constraints) {
        Objects.requireNonNull(netlist, "netlist must not be null");
        return new Emitter(netlist, constraints, false).emit();
    }

    private static final class EffectivePort {
        final String name;
        final String originalName;
        final int width;
        final FpgaDirection direction;
        final int netId;

        EffectivePort(String name, String originalName, int width, FpgaDirection direction,
                int netId) {
            this.name = name;
            this.originalName = originalName;
            this.width = width;
            this.direction = direction;
            this.netId = netId;
        }
    }

    private static final class Emitter {
        private final FpgaNetlist netlist;
        private final FpgaConstraints constraints;
        private final boolean vhdl;
        private final List<EffectivePort> ports = new ArrayList<>();
        private final Map<Integer, String> netNames = new HashMap<>();
        private final Map<Integer, EffectivePort> canonicalPorts = new HashMap<>();
        private final Map<Integer, Integer> netWidths = new HashMap<>();
        private final Set<Integer> drivenBase = new HashSet<>();
        private final Set<Integer> drivenNets = new HashSet<>();
        private final Set<Integer> proceduralNets = new HashSet<>();

        Emitter(FpgaNetlist netlist, FpgaConstraints constraints, boolean vhdl) {
            this.netlist = netlist;
            this.constraints = constraints;
            this.vhdl = vhdl;
        }

        String emit() {
            collectWidths();
            collectPorts();
            assignNetNames();
            computeDrivers();

            final var out = new StringBuilder();
            appendHeader(out);
            if (vhdl) {
                appendVhdl(out);
            } else {
                appendVerilog(out);
            }
            return out.toString();
        }

        private void collectWidths() {
            for (final var net : netlist.nets()) {
                netWidths.put(net.id(), net.width());
            }
        }

        private void collectPorts() {
            final Map<String, FpgaNetlist.Port> byName = new LinkedHashMap<>();
            final Map<String, FpgaNetlist.Port> byLowerName = new LinkedHashMap<>();
            for (final var port : netlist.ports()) {
                byName.putIfAbsent(port.name(), port);
                byLowerName.putIfAbsent(port.name().toLowerCase(java.util.Locale.ROOT), port);
            }
            final var raw = new ArrayList<FpgaPort>();
            final var hasConstraintPorts = constraints != null && !constraints.ports().isEmpty();
            if (hasConstraintPorts) {
                for (final var port : constraints.ports()) {
                    raw.add(port);
                }
            } else {
                for (final var port : netlist.ports()) {
                    raw.add(new FpgaPort(port.name(), port.width(), port.direction()));
                }
            }
            final Set<String> usedNames = new LinkedHashSet<>();
            for (final var port : raw) {
                final String originalName = port.name().trim();
                final String name = uniqueName(FpgaNetlist.sanitizeIdentifier(originalName),
                        usedNames);
                int netId = -1;
                if (!hasConstraintPorts) {
                    for (final var netPort : netlist.ports()) {
                        if (netPort.name().equals(originalName)) {
                            netId = netPort.netId();
                            break;
                        }
                    }
                } else {
                    final var matched = byName.get(originalName);
                    final FpgaNetlist.Port fallback = matched != null ? matched
                            : byLowerName.get(originalName.toLowerCase(java.util.Locale.ROOT));
                    if (fallback != null) {
                        netId = fallback.netId();
                    }
                }
                ports.add(new EffectivePort(name, originalName, port.width(), port.direction(),
                        netId));
            }
        }

        private void assignNetNames() {
            final Set<String> used = new LinkedHashSet<>();
            for (final var port : ports) {
                used.add(port.name);
            }
            for (final var port : ports) {
                if (port.netId < 0) {
                    continue;
                }
                final EffectivePort current = canonicalPorts.get(port.netId);
                if (current == null || score(port.direction) < score(current.direction)) {
                    canonicalPorts.put(port.netId, port);
                }
            }
            for (final var entry : canonicalPorts.entrySet()) {
                netNames.put(entry.getKey(), entry.getValue().name);
            }
            final var ids = new TreeSet<Integer>();
            for (final var net : netlist.nets()) {
                ids.add(net.id());
            }
            for (final var port : ports) {
                if (port.netId >= 0) {
                    ids.add(port.netId);
                }
            }
            for (final var cell : netlist.cells()) {
                ids.addAll(cell.inputs().values());
                ids.addAll(cell.outputs().values());
            }
            for (final int id : ids) {
                if (!netNames.containsKey(id)) {
                    netNames.put(id, uniqueName("net_" + id, used));
                }
            }
        }

        private static int score(FpgaDirection direction) {
            return switch (direction) {
                case INPUT -> 0;
                case BIDIRECTIONAL -> 1;
                case OUTPUT -> 2;
                default -> 3;
            };
        }

        private String uniqueName(String base, Set<String> used) {
            String candidate = base;
            int suffix = 2;
            while (used.contains(candidate)) {
                candidate = base + "_" + suffix++;
            }
            used.add(candidate);
            return candidate;
        }

        private void computeDrivers() {
            for (final var port : ports) {
                if (port.netId >= 0 && (port.direction == FpgaDirection.INPUT
                        || port.direction == FpgaDirection.BIDIRECTIONAL)) {
                    drivenBase.add(port.netId);
                }
            }
            for (final var cell : netlist.cells()) {
                if (cell.type() == FpgaNetlist.CellType.SPLITTER) {
                    continue;
                }
                drivenBase.addAll(cell.outputs().values());
                if (cell.type() == FpgaNetlist.CellType.DFF
                        || cell.type() == FpgaNetlist.CellType.REGISTER) {
                    final Integer q = cell.outputs().get("q");
                    if (q != null) {
                        proceduralNets.add(q);
                    }
                }
            }
            drivenNets.addAll(drivenBase);
            boolean changed = true;
            while (changed) {
                changed = false;
                for (final var cell : netlist.cells()) {
                    if (cell.type() != FpgaNetlist.CellType.SPLITTER) {
                        continue;
                    }
                    final Integer combined = cell.outputs().get("combined");
                    if (combined == null) {
                        continue;
                    }
                    for (final var bit : cell.splitterBits()) {
                        final Integer end = cell.outputs().get("end" + bit.endNumber());
                        if (end == null) {
                            continue;
                        }
                        if (drivenNets.contains(combined) || drivenNets.contains(end)) {
                            if (drivenNets.add(combined)) {
                                changed = true;
                            }
                            if (drivenNets.add(end)) {
                                changed = true;
                            }
                        }
                    }
                }
            }
        }

        private String netName(int netId) {
            final String name = netNames.get(netId);
            return name == null ? "net_" + netId : name;
        }

        private int netWidth(int netId) {
            final Integer width = netWidths.get(netId);
            return width == null ? 1 : width;
        }

        private String portType(int width) {
            if (width <= 1) {
                return "STD_LOGIC";
            }
            return "STD_LOGIC_VECTOR(" + (width - 1) + " downto 0)";
        }

        private String bitRef(int netId, int bit) {
            final String name = netName(netId);
            final int width = netWidth(netId);
            if (width <= 1) {
                return name;
            }
            return vhdl ? name + "(" + bit + ")" : name + "[" + bit + "]";
        }

        private String constLiteral(String bits, int width) {
            if (vhdl) {
                if (width <= 1) {
                    return "'" + (bits.isEmpty() ? '0' : bits.charAt(bits.length() - 1)) + "'";
                }
                return "\"" + bits + "\"";
            }
            return width + "'b" + bits;
        }

        private String zeroLiteral(int width) {
            if (vhdl) {
                return width <= 1 ? "'0'" : "(others => '0')";
            }
            return width <= 1 ? "1'b0" : "{" + width + "{1'b0}}";
        }

        private String lit1() {
            return vhdl ? "'1'" : "1'b1";
        }

        private String lit0() {
            return vhdl ? "'0'" : "1'b0";
        }

        // --------------------------------------------------------------------------------
        // Expressions

        private String notExpr(String a) {
            return vhdl ? "(not " + a + ")" : "(~" + a + ")";
        }

        private String andExpr(String a, String b) {
            return vhdl ? "(" + a + " and " + b + ")" : "(" + a + " & " + b + ")";
        }

        private String orExpr(String a, String b) {
            return vhdl ? "(" + a + " or " + b + ")" : "(" + a + " | " + b + ")";
        }

        private String xorExpr(String a, String b) {
            return vhdl ? "(" + a + " xor " + b + ")" : "(" + a + " ^ " + b + ")";
        }

        private String fold(List<String> values, String op) {
            if (values.isEmpty()) {
                return lit0();
            }
            String result = values.get(0);
            for (int i = 1; i < values.size(); i++) {
                result = switch (op) {
                    case "and" -> andExpr(result, values.get(i));
                    case "or" -> orExpr(result, values.get(i));
                    default -> xorExpr(result, values.get(i));
                };
            }
            return result;
        }

        private String exactlyOne(List<String> values) {
            final int n = values.size();
            if (n == 0) {
                return lit0();
            }
            if (n == 1) {
                return values.get(0);
            }
            if (n == 2) {
                return xorExpr(values.get(0), values.get(1));
            }
            final String prefixOne = exactlyOne(values.subList(0, n - 1));
            final String prefixAny = fold(values.subList(0, n - 1), "or");
            final String last = values.get(n - 1);
            return orExpr(andExpr(prefixOne, notExpr(last)),
                    andExpr(notExpr(prefixAny), last));
        }

        private List<String> inputRefs(FpgaNetlist.Cell cell) {
            final var refs = new ArrayList<String>();
            final int count = cell.inputCount();
            for (int i = 0; i < count; i++) {
                final Integer net = cell.inputs().get("in" + i);
                String ref = net == null ? lit0() : netName(net);
                if (cell.negatedInput(i)) {
                    ref = notExpr(ref);
                }
                refs.add(ref);
            }
            return refs;
        }

        private String gateExpression(FpgaNetlist.Cell cell) {
            final var type = cell.type();
            if (type == FpgaNetlist.CellType.NOT) {
                final Integer net = cell.inputs().get("in");
                return notExpr(net == null ? lit0() : netName(net));
            }
            if (type == FpgaNetlist.CellType.BUFFER) {
                final Integer net = cell.inputs().get("in");
                return net == null ? lit0() : netName(net);
            }
            final var refs = inputRefs(cell);
            final boolean odd = cell.xorOdd();
            return switch (type) {
                case AND -> fold(refs, "and");
                case OR -> fold(refs, "or");
                case NAND -> notExpr(fold(refs, "and"));
                case NOR -> notExpr(fold(refs, "or"));
                case XOR -> odd || refs.size() == 2 ? fold(refs, "xor")
                        : exactlyOne(refs);
                case XNOR -> odd || refs.size() == 2
                        ? notExpr(fold(refs, "xor")) : notExpr(exactlyOne(refs));
                default -> lit0();
            };
        }

        // --------------------------------------------------------------------------------
        // Headers and constraint comments

        private void appendHeader(StringBuilder out) {
            final String comment = vhdl ? "-- " : "// ";
            out.append(comment).append("Generated by Logisim Mobile FpgaHdlGenerator\n");
            out.append(comment).append("Circuit: ").append(netlist.circuitName()).append('\n');
            if (constraints != null) {
                out.append(comment).append("FPGA pin constraints\n");
                out.append(comment).append("board: ").append(constraints.board().id())
                        .append('\n');
                out.append(comment).append("format: PORT[BIT] -> BOARD_PIN\n");
                final Map<String, List<String>> byPort = new LinkedHashMap<>();
                for (final var assignment : constraints.assignments()) {
                    byPort.computeIfAbsent(assignment.portName(), key -> new ArrayList<>())
                            .addAll(assignment.pins());
                }
                for (final var port : constraints.ports()) {
                    final List<String> pins = byPort.getOrDefault(port.name(), List.of());
                    for (int bit = 0; bit < port.width(); bit++) {
                        final String pin = bit < pins.size() ? pins.get(bit) : "-";
                        out.append(comment).append(port.name()).append('[').append(bit)
                                .append("] -> ").append(pin).append('\n');
                    }
                }
            }
            out.append('\n');
        }

        // --------------------------------------------------------------------------------
        // VHDL

        private void appendVhdl(StringBuilder out) {
            out.append("library IEEE;\n");
            out.append("use IEEE.STD_LOGIC_1164.ALL;\n\n");
            out.append("entity ").append(netlist.topName()).append(" is\n");
            if (!ports.isEmpty()) {
                out.append("  port (\n");
                for (int i = 0; i < ports.size(); i++) {
                    final var port = ports.get(i);
                    final String mode = switch (port.direction) {
                        case INPUT -> "in";
                        case OUTPUT -> "out";
                        default -> "inout";
                    };
                    out.append("    ").append(port.name).append(" : ").append(mode)
                            .append(' ').append(portType(port.width));
                    if (i + 1 < ports.size()) {
                        out.append(';');
                    }
                    out.append('\n');
                }
                out.append("  );\n");
            }
            out.append("end entity ").append(netlist.topName()).append(";\n\n");
            out.append("architecture structural of ").append(netlist.topName()).append(" is\n");
            final Set<String> entityNames = new HashSet<>();
            for (final var port : ports) {
                entityNames.add(port.name);
            }
            final var signalIds = new TreeSet<Integer>();
            for (final var net : netlist.nets()) {
                signalIds.add(net.id());
            }
            for (final int id : netNames.keySet()) {
                signalIds.add(id);
            }
            for (final int id : signalIds) {
                final String name = netNames.get(id);
                if (name == null || entityNames.contains(name)) {
                    continue;
                }
                out.append("  signal ").append(name).append(" : ")
                        .append(portType(netWidth(id))).append(";\n");
            }
            out.append("begin\n");
            appendAliases(out);
            appendSplitterAssignments(out);
            for (final var cell : netlist.cells()) {
                appendCellVhdl(out, cell);
            }
            out.append("end architecture structural;\n");
        }

        private void appendCellVhdl(StringBuilder out, FpgaNetlist.Cell cell) {
            final var type = cell.type();
            switch (type) {
                case SPLITTER -> {
                    // Splitter bit assignments are emitted before the cells.
                }
                case CONSTANT -> {
                    final Integer net = cell.outputs().get("out");
                    if (net == null) {
                        return;
                    }
                    out.append("  -- ").append(cell.id()).append(" (").append(
                            cell.componentName()).append(")\n");
                    out.append("  ").append(netName(net)).append(" <= ")
                            .append(constLiteral(cell.constantBits(), cell.width()))
                            .append(";\n");
                }
                case NOT, BUFFER, AND, OR, XOR, XNOR, NAND, NOR -> {
                    final Integer net = cell.outputs().get("out");
                    if (net == null) {
                        return;
                    }
                    out.append("  -- ").append(cell.id()).append(" (")
                            .append(cell.componentName()).append(")\n");
                    out.append("  ").append(netName(net)).append(" <= ")
                            .append(gateExpression(cell)).append(";\n");
                }
                case DFF -> appendDffVhdl(out, cell);
                case REGISTER -> appendRegisterVhdl(out, cell);
                default -> {
                }
            }
        }

        private void appendDffVhdl(StringBuilder out, FpgaNetlist.Cell cell) {
            final Integer qNet = cell.outputs().get("q");
            if (qNet == null) {
                return;
            }
            final String q = netName(qNet);
            final Integer dNet = cell.inputs().get("d");
            final String d = dNet == null ? lit0() : netName(dNet);
            final Integer clkNet = cell.inputs().get("clock");
            final String clk = clkNet == null ? lit0() : netName(clkNet);
            final Integer rstNet = cell.inputs().get("reset");
            final Integer setNet = cell.inputs().get("set");
            final boolean useReset = rstNet != null && drivenNets.contains(rstNet);
            final boolean useSet = setNet != null && drivenNets.contains(setNet);
            final String edge = "falling".equals(cell.trigger()) ? "falling_edge" : "rising_edge";
            final var sensitivity = new ArrayList<String>();
            sensitivity.add(clk);
            if (useReset) {
                sensitivity.add(netName(rstNet));
            }
            if (useSet) {
                sensitivity.add(netName(setNet));
            }
            out.append("  -- ").append(cell.id()).append(" (D Flip-Flop)\n");
            out.append("  process (").append(String.join(", ", sensitivity)).append(")\n");
            out.append("  begin\n");
            String indent = "    ";
            if (useReset) {
                out.append(indent).append("if ").append(netName(rstNet)).append(" = '1' then\n");
                out.append(indent).append("  ").append(q).append(" <= '0';\n");
                indent += "  ";
                if (useSet) {
                    out.append(indent).append("elsif ").append(netName(setNet))
                            .append(" = '1' then\n");
                    out.append(indent).append("  ").append(q).append(" <= '1';\n");
                    indent += "  ";
                }
                out.append(indent).append("elsif ").append(edge).append('(').append(clk)
                        .append(") then\n");
                out.append(indent).append("  ").append(q).append(" <= ").append(d)
                        .append(";\n");
                out.append(indent).append("end if;\n");
            } else if (useSet) {
                out.append("    if ").append(netName(setNet)).append(" = '1' then\n");
                out.append("      ").append(q).append(" <= '1';\n");
                out.append("    elsif ").append(edge).append('(').append(clk)
                        .append(") then\n");
                out.append("      ").append(q).append(" <= ").append(d).append(";\n");
                out.append("    end if;\n");
            } else {
                out.append("    if ").append(edge).append('(').append(clk).append(") then\n");
                out.append("      ").append(q).append(" <= ").append(d).append(";\n");
                out.append("    end if;\n");
            }
            out.append("  end process;\n");
            final Integer qbarNet = cell.outputs().get("qbar");
            if (qbarNet != null && !qbarNet.equals(qNet)) {
                out.append("  ").append(netName(qbarNet)).append(" <= not ").append(q)
                        .append(";\n");
            }
        }

        private void appendRegisterVhdl(StringBuilder out, FpgaNetlist.Cell cell) {
            final Integer qNet = cell.outputs().get("q");
            if (qNet == null) {
                return;
            }
            final String q = netName(qNet);
            final Integer dNet = cell.inputs().get("d");
            final String d = dNet == null ? zeroLiteral(cell.width()) : netName(dNet);
            final Integer clkNet = cell.inputs().get("clock");
            final String clk = clkNet == null ? lit0() : netName(clkNet);
            final Integer clearNet = cell.inputs().get("clear");
            final Integer enableNet = cell.inputs().get("enable");
            final boolean useClear = clearNet != null && drivenNets.contains(clearNet);
            final boolean useEnable = enableNet != null && drivenNets.contains(enableNet);
            final String edge = "falling".equals(cell.trigger()) ? "falling_edge"
                    : "rising_edge";
            final var sensitivity = new ArrayList<String>();
            sensitivity.add(clk);
            if (useClear) {
                sensitivity.add(netName(clearNet));
            }
            out.append("  -- ").append(cell.id()).append(" (Register)\n");
            out.append("  process (").append(String.join(", ", sensitivity)).append(")\n");
            out.append("  begin\n");
            if (useClear) {
                out.append("    if ").append(netName(clearNet)).append(" = '1' then\n");
                out.append("      ").append(q).append(" <= ")
                        .append(zeroLiteral(cell.width())).append(";\n");
                out.append("    elsif ").append(edge).append('(').append(clk)
                        .append(") then\n");
                if (useEnable) {
                    out.append("      if ").append(netName(enableNet))
                            .append(" = '1' then\n");
                    out.append("        ").append(q).append(" <= ").append(d).append(";\n");
                    out.append("      end if;\n");
                } else {
                    out.append("      ").append(q).append(" <= ").append(d).append(";\n");
                }
                out.append("    end if;\n");
            } else {
                out.append("    if ").append(edge).append('(').append(clk).append(") then\n");
                if (useEnable) {
                    out.append("      if ").append(netName(enableNet))
                            .append(" = '1' then\n");
                    out.append("        ").append(q).append(" <= ").append(d).append(";\n");
                    out.append("      end if;\n");
                } else {
                    out.append("      ").append(q).append(" <= ").append(d).append(";\n");
                }
                out.append("    end if;\n");
            }
            out.append("  end process;\n");
        }

        // --------------------------------------------------------------------------------
        // Verilog

        private void appendVerilog(StringBuilder out) {
            out.append("module ").append(netlist.topName());
            if (ports.isEmpty()) {
                out.append(";\n");
            } else {
                out.append(" (\n");
                for (int i = 0; i < ports.size(); i++) {
                    final var port = ports.get(i);
                    final String keyword = switch (port.direction) {
                        case INPUT -> "input";
                        case OUTPUT -> "output";
                        default -> "inout";
                    };
                    final boolean reg = port.direction == FpgaDirection.OUTPUT
                            && proceduralNets.contains(port.netId);
                    out.append("  ").append(keyword);
                    if (reg) {
                        out.append(" reg");
                    }
                    if (port.width > 1) {
                        out.append(" [").append(port.width - 1).append(":0]");
                    }
                    out.append(' ').append(port.name);
                    if (i + 1 < ports.size()) {
                        out.append(',');
                    }
                    out.append('\n');
                }
                out.append(");\n");
            }
            final Set<String> entityNames = new HashSet<>();
            for (final var port : ports) {
                entityNames.add(port.name);
            }
            final var signalIds = new TreeSet<Integer>();
            for (final var net : netlist.nets()) {
                signalIds.add(net.id());
            }
            for (final int id : netNames.keySet()) {
                signalIds.add(id);
            }
            for (final int id : signalIds) {
                final String name = netNames.get(id);
                if (name == null || entityNames.contains(name)) {
                    continue;
                }
                final int width = netWidth(id);
                out.append("  ");
                if (proceduralNets.contains(id)) {
                    out.append("reg ");
                } else {
                    out.append("wire ");
                }
                if (width > 1) {
                    out.append('[').append(width - 1).append(":0] ");
                }
                out.append(name).append(";\n");
            }
            out.append('\n');
            appendAliases(out);
            appendSplitterAssignments(out);
            for (final var cell : netlist.cells()) {
                appendCellVerilog(out, cell);
            }
            out.append("endmodule\n");
        }

        private void appendCellVerilog(StringBuilder out, FpgaNetlist.Cell cell) {
            final var type = cell.type();
            switch (type) {
                case SPLITTER -> {
                    // Splitter bit assignments are emitted before the cells.
                }
                case CONSTANT -> {
                    final Integer net = cell.outputs().get("out");
                    if (net == null) {
                        return;
                    }
                    out.append("  // ").append(cell.id()).append(" (")
                            .append(cell.componentName()).append(")\n");
                    out.append("  assign ").append(netName(net)).append(" = ")
                            .append(constLiteral(cell.constantBits(), cell.width())).append(";\n");
                }
                case NOT, BUFFER, AND, OR, XOR, XNOR, NAND, NOR -> {
                    final Integer net = cell.outputs().get("out");
                    if (net == null) {
                        return;
                    }
                    out.append("  // ").append(cell.id()).append(" (")
                            .append(cell.componentName()).append(")\n");
                    out.append("  assign ").append(netName(net)).append(" = ")
                            .append(gateExpression(cell)).append(";\n");
                }
                case DFF -> appendDffVerilog(out, cell);
                case REGISTER -> appendRegisterVerilog(out, cell);
                default -> {
                }
            }
        }

        private void appendDffVerilog(StringBuilder out, FpgaNetlist.Cell cell) {
            final Integer qNet = cell.outputs().get("q");
            if (qNet == null) {
                return;
            }
            final String q = netName(qNet);
            final Integer dNet = cell.inputs().get("d");
            final String d = dNet == null ? lit0() : netName(dNet);
            final Integer clkNet = cell.inputs().get("clock");
            final String clk = clkNet == null ? lit0() : netName(clkNet);
            final Integer rstNet = cell.inputs().get("reset");
            final Integer setNet = cell.inputs().get("set");
            final boolean useReset = rstNet != null && drivenNets.contains(rstNet);
            final boolean useSet = setNet != null && drivenNets.contains(setNet);
            final String edge = "falling".equals(cell.trigger()) ? "negedge" : "posedge";
            final var sensitivity = new ArrayList<String>();
            sensitivity.add(edge + " " + clk);
            if (useReset) {
                sensitivity.add("posedge " + netName(rstNet));
            }
            if (useSet) {
                sensitivity.add("posedge " + netName(setNet));
            }
            out.append("  // ").append(cell.id()).append(" (D Flip-Flop)\n");
            out.append("  always @(").append(String.join(" or ", sensitivity)).append(") begin\n");
            String indent = "    ";
            if (useReset) {
                out.append(indent).append("if (").append(netName(rstNet))
                        .append(") begin\n");
                out.append(indent).append("  ").append(q).append(" <= ").append(lit0())
                        .append(";\n");
                out.append(indent).append("end");
                indent += "  ";
                if (useSet) {
                    out.append(" else if (").append(netName(setNet)).append(") begin\n");
                    out.append(indent).append("  ").append(q).append(" <= ").append(lit1())
                            .append(";\n");
                    out.append(indent).append("end");
                    indent += "  ";
                }
                out.append(" else begin\n");
                out.append(indent).append("  ").append(q).append(" <= ").append(d)
                        .append(";\n");
                out.append(indent).append("end\n");
            } else if (useSet) {
                out.append("    if (").append(netName(setNet)).append(") begin\n");
                out.append("      ").append(q).append(" <= ").append(lit1()).append(";\n");
                out.append("    end else begin\n");
                out.append("      ").append(q).append(" <= ").append(d).append(";\n");
                out.append("    end\n");
            } else {
                out.append("    ").append(q).append(" <= ").append(d).append(";\n");
            }
            out.append("  end\n");
            final Integer qbarNet = cell.outputs().get("qbar");
            if (qbarNet != null && !qbarNet.equals(qNet)) {
                out.append("  assign ").append(netName(qbarNet)).append(" = ~")
                        .append(q).append(";\n");
            }
        }

        private void appendRegisterVerilog(StringBuilder out, FpgaNetlist.Cell cell) {
            final Integer qNet = cell.outputs().get("q");
            if (qNet == null) {
                return;
            }
            final String q = netName(qNet);
            final Integer dNet = cell.inputs().get("d");
            final String d = dNet == null ? zeroLiteral(cell.width()) : netName(dNet);
            final Integer clkNet = cell.inputs().get("clock");
            final String clk = clkNet == null ? lit0() : netName(clkNet);
            final Integer clearNet = cell.inputs().get("clear");
            final Integer enableNet = cell.inputs().get("enable");
            final boolean useClear = clearNet != null && drivenNets.contains(clearNet);
            final boolean useEnable = enableNet != null && drivenNets.contains(enableNet);
            final String edge = "falling".equals(cell.trigger()) ? "negedge" : "posedge";
            final var sensitivity = new ArrayList<String>();
            sensitivity.add(edge + " " + clk);
            if (useClear) {
                sensitivity.add("posedge " + netName(clearNet));
            }
            out.append("  // ").append(cell.id()).append(" (Register)\n");
            out.append("  always @(").append(String.join(" or ", sensitivity)).append(") begin\n");
            String indent = "    ";
            boolean hasIf = false;
            if (useClear) {
                out.append(indent).append("if (").append(netName(clearNet))
                        .append(") begin\n");
                out.append(indent).append("  ").append(q).append(" <= ")
                        .append(zeroLiteral(cell.width())).append(";\n");
                out.append(indent).append("end");
                indent += "  ";
                hasIf = true;
            }
            if (useEnable) {
                out.append(hasIf ? " else if (" : "if (").append(netName(enableNet))
                        .append(") begin\n");
                out.append(indent).append("  ").append(q).append(" <= ").append(d)
                        .append(";\n");
                out.append(indent).append("end\n");
            } else {
                if (hasIf) {
                    out.append(" else begin\n");
                }
                out.append(indent).append(hasIf ? "  " : "").append(q).append(" <= ")
                        .append(d).append(";\n");
                if (hasIf) {
                    out.append(indent).append("end\n");
                }
            }
            out.append("  end\n");
        }

        // --------------------------------------------------------------------------------
        // Aliases and splitters

        private void appendAliases(StringBuilder out) {
            for (final var port : ports) {
                if (port.netId < 0) {
                    continue;
                }
                final EffectivePort canonical = canonicalPorts.get(port.netId);
                if (canonical == null || canonical == port) {
                    continue;
                }
                if (port.direction != FpgaDirection.OUTPUT
                        && port.direction != FpgaDirection.BIDIRECTIONAL) {
                    continue;
                }
                if (vhdl) {
                    out.append("  ").append(port.name).append(" <= ")
                            .append(canonical.name).append(";\n");
                } else {
                    out.append("  assign ").append(port.name).append(" = ")
                            .append(canonical.name).append(";\n");
                }
            }
        }

        private void appendSplitterAssignments(StringBuilder out) {
            for (final var cell : netlist.cells()) {
                if (cell.type() != FpgaNetlist.CellType.SPLITTER) {
                    continue;
                }
                final Integer combined = cell.outputs().get("combined");
                if (combined == null) {
                    continue;
                }
                final var lines = new ArrayList<String>();
                for (final var bit : cell.splitterBits()) {
                    final Integer end = cell.outputs().get("end" + bit.endNumber());
                    if (end == null) {
                        continue;
                    }
                    final boolean combine = drivenBase.contains(end)
                            && !drivenBase.contains(combined);
                    final int targetNet;
                    final int targetBit;
                    final int sourceNet;
                    final int sourceBit;
                    if (combine) {
                        targetNet = combined;
                        targetBit = bit.combinedBit();
                        sourceNet = end;
                        sourceBit = bit.endBit();
                    } else {
                        targetNet = end;
                        targetBit = bit.endBit();
                        sourceNet = combined;
                        sourceBit = bit.combinedBit();
                    }
                    if (vhdl) {
                        lines.add("  " + bitRef(targetNet, targetBit) + " <= "
                                + bitRef(sourceNet, sourceBit) + ";");
                    } else {
                        lines.add("  assign " + bitRef(targetNet, targetBit) + " = "
                                + bitRef(sourceNet, sourceBit) + ";");
                    }
                }
                if (!lines.isEmpty()) {
                    out.append(vhdl ? "  -- " : "  // ").append(cell.id())
                            .append(" (Splitter)" + (char) 10);
                    for (final var line : lines) {
                        out.append(line).append((char) 10);
                    }
                }
            }
        }
    }
}
