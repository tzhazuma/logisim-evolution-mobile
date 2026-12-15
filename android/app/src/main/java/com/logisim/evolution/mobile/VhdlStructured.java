package com.logisim.evolution.mobile;

import com.logisim.evolution.mobile.core.Value;
import com.logisim.evolution.mobile.core.VhdlCore;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Structured entity/architecture state for the VHDL workbench. Converts between
 * raw VHDL source and editable port/signal/statement rows using {@link VhdlCore}.
 */
final class VhdlStructured {

    private VhdlStructured() {
    }

    static final class PortRow {
        String name;
        VhdlCore.Direction direction;
        int width;

        PortRow(String name, VhdlCore.Direction direction, int width) {
            this.name = name;
            this.direction = direction;
            this.width = width;
        }
    }

    static final class SignalRow {
        String name;
        int width;

        SignalRow(String name, int width) {
            this.name = name;
            this.width = width;
        }
    }

    static final class State {
        String entityName = "circuit";
        String archName = "rtl";
        final List<PortRow> ports = new ArrayList<>();
        final List<SignalRow> signals = new ArrayList<>();
        final List<String> statements = new ArrayList<>();
    }

    static final class Result {
        final String text;
        final String error;

        private Result(String text, String error) {
            this.text = text;
            this.error = error;
        }

        static Result ok(String text) {
            return new Result(text, null);
        }

        static Result fail(String error) {
            return new Result(null, error);
        }
    }

    static VhdlCore.Direction parseDirection(String raw) {
        final String lower = raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
        if ("out".equals(lower)) {
            return VhdlCore.Direction.OUT;
        }
        if ("inout".equals(lower)) {
            return VhdlCore.Direction.INOUT;
        }
        return VhdlCore.Direction.IN;
    }

    static VhdlCore.Direction nextDirection(VhdlCore.Direction current) {
        if (current == VhdlCore.Direction.IN) {
            return VhdlCore.Direction.OUT;
        }
        if (current == VhdlCore.Direction.OUT) {
            return VhdlCore.Direction.INOUT;
        }
        return VhdlCore.Direction.IN;
    }

    static String directionText(VhdlCore.Direction direction) {
        if (direction == VhdlCore.Direction.OUT) {
            return "out";
        }
        if (direction == VhdlCore.Direction.INOUT) {
            return "inout";
        }
        return "in";
    }

    /**
     * Parses {@code source} into structured rows. Returns an error message (and
     * leaves {@code out} untouched) when the source cannot be parsed cleanly.
     */
    static String loadFromSource(String source, State out) {
        final VhdlCore.VhdlParseResult parsed = VhdlCore.parse(source);
        if (!parsed.ok() || parsed.model == null) {
            final List<VhdlCore.Diagnostic> errors = parsed.errors();
            if (!errors.isEmpty()) {
                return errors.get(0).format();
            }
            return "VHDL 源码无法解析";
        }
        final VhdlCore.VhdlModel model = parsed.model;
        final VhdlCore.Entity entity = model.entities.isEmpty() ? null : model.entities.get(0);
        final VhdlCore.Architecture arch = entity != null
                ? model.architectureFor(entity.name)
                : (model.architectures.isEmpty() ? null : model.architectures.get(0));
        out.entityName = entity != null ? entity.name : (arch != null ? arch.entityName : "circuit");
        out.archName = arch != null ? arch.name : "rtl";
        out.ports.clear();
        if (entity != null) {
            for (VhdlCore.Port p : entity.ports) {
                out.ports.add(new PortRow(p.name, p.direction, p.width()));
            }
        }
        out.signals.clear();
        if (arch != null) {
            for (VhdlCore.SignalDecl s : arch.signals) {
                out.signals.add(new SignalRow(s.name, s.width()));
            }
        }
        out.statements.clear();
        out.statements.addAll(extractStatementLines(model));
        return null;
    }

    private static List<String> extractStatementLines(VhdlCore.VhdlModel model) {
        final List<String> lines = new ArrayList<>();
        final String normalized = VhdlCore.toVhdl(model);
        final int archStart = normalized.indexOf("\narchitecture ");
        if (archStart < 0) {
            return lines;
        }
        final int beginIdx = normalized.indexOf("\nbegin\n", archStart);
        if (beginIdx < 0) {
            return lines;
        }
        final int bodyStart = beginIdx + "\nbegin\n".length();
        final int endIdx = normalized.indexOf("\nend architecture", bodyStart);
        if (endIdx < 0) {
            return lines;
        }
        final String body = normalized.substring(bodyStart, endIdx);
        for (String line : body.split("\n")) {
            final String trimmed = line.trim();
            if (!trimmed.isEmpty()) {
                lines.add(trimmed);
            }
        }
        return lines;
    }

    private static String typeText(int width) {
        final int w = Math.max(1, Math.min(Value.MAX_WIDTH, width));
        if (w == 1) {
            return "std_logic";
        }
        return "std_logic_vector(" + (w - 1) + " downto 0)";
    }

    private static boolean validIdentifier(String name) {
        if (name == null || name.isEmpty()) {
            return false;
        }
        final char first = name.charAt(0);
        if (!((first >= 'a' && first <= 'z') || first == '_')) {
            return false;
        }
        for (int i = 1; i < name.length(); i++) {
            final char ch = name.charAt(i);
            if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '_')) {
                return false;
            }
        }
        return true;
    }

    private static String normalizeName(String raw) {
        return raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
    }

    /** Builds clean VHDL from structured rows and validates it via VhdlCore. */
    static Result apply(State state) {
        final String entityName = normalizeName(state.entityName);
        if (!validIdentifier(entityName)) {
            return Result.fail("实体名称无效：" + state.entityName + "（需为小写字母开头的标识符）");
        }
        String archName = normalizeName(state.archName);
        if (!validIdentifier(archName)) {
            archName = "rtl";
        }
        final StringBuilder sb = new StringBuilder();
        sb.append("library ieee;\n");
        sb.append("use ieee.std_logic_1164.all;\n\n");
        sb.append("entity ").append(entityName).append(" is\n");
        if (!state.ports.isEmpty()) {
            sb.append("  port (\n");
            for (int i = 0; i < state.ports.size(); i++) {
                final PortRow row = state.ports.get(i);
                final String name = normalizeName(row.name);
                if (!validIdentifier(name)) {
                    return Result.fail("端口名称无效：" + row.name + "（第 " + (i + 1) + " 项）");
                }
                if (row.width < 1 || row.width > Value.MAX_WIDTH) {
                    return Result.fail("端口 " + name + " 的位宽无效（1–" + Value.MAX_WIDTH + "）");
                }
                sb.append("    ").append(name).append(" : ")
                        .append(directionText(row.direction)).append(' ')
                        .append(typeText(row.width));
                sb.append(i + 1 < state.ports.size() ? ";\n" : "\n");
            }
            sb.append("  );\n");
        }
        sb.append("end entity ").append(entityName).append(";\n\n");
        sb.append("architecture ").append(archName).append(" of ")
                .append(entityName).append(" is\n");
        for (int i = 0; i < state.signals.size(); i++) {
            final SignalRow row = state.signals.get(i);
            final String name = normalizeName(row.name);
            if (!validIdentifier(name)) {
                return Result.fail("信号名称无效：" + row.name + "（第 " + (i + 1) + " 项）");
            }
            if (row.width < 1 || row.width > Value.MAX_WIDTH) {
                return Result.fail("信号 " + name + " 的位宽无效（1–" + Value.MAX_WIDTH + "）");
            }
            sb.append("  signal ").append(name).append(" : ")
                    .append(typeText(row.width)).append(";\n");
        }
        sb.append("begin\n");
        for (String stmt : state.statements) {
            final String line = stmt == null ? "" : stmt.trim();
            if (line.isEmpty()) {
                continue;
            }
            sb.append("  ").append(line);
            if (!line.endsWith(";")) {
                sb.append(';');
            }
            sb.append('\n');
        }
        sb.append("end architecture ").append(archName).append(";\n");

        final String draft = sb.toString();
        final VhdlCore.VhdlParseResult parsed = VhdlCore.parse(draft);
        final StringBuilder errors = new StringBuilder();
        if (parsed.model != null) {
            for (VhdlCore.Diagnostic d : VhdlCore.validate(parsed.model)) {
                if (d.error) {
                    if (errors.length() > 0) {
                        errors.append('\n');
                    }
                    errors.append(d.format());
                }
            }
        }
        if (!parsed.ok() || errors.length() > 0) {
            final StringBuilder report = new StringBuilder();
            for (VhdlCore.Diagnostic d : parsed.diagnostics) {
                if (d.error) {
                    if (report.length() > 0) {
                        report.append('\n');
                    }
                    report.append(d.format());
                }
            }
            if (errors.length() > 0) {
                if (report.length() > 0) {
                    report.append('\n');
                }
                report.append(errors);
            }
            return Result.fail(report.length() == 0 ? "生成的 VHDL 未通过校验" : report.toString());
        }
        return Result.ok(VhdlCore.toVhdl(parsed.model));
    }
}
