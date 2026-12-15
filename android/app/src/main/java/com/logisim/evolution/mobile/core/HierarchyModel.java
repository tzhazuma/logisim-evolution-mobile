package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Read-only hierarchy / live-state inspection model for the .circ document screen.
 *
 * <p>Walks the project's circuit definitions following the same subcircuit rule as
 * {@link SubcircuitExpander} (a component with no resolvable builtin library is a
 * subcircuit instance). Missing and cyclic subcircuit references are represented as
 * flagged leaf nodes instead of throwing. The helper never mutates the project.
 *
 * <p>Expanded mapper ids follow {@link SubcircuitExpander}: root components are
 * {@code c<index>} and children of an instance at index {@code i} are prefixed with
 * {@code c<i>/}, nested instances append another {@code c<i>/}.
 */
public final class HierarchyModel {

    private static final int MAX_DEPTH = 10;
    private static final int MAX_NODES = 300;
    private static final int MAX_VALUE_ITEMS = 6;

    private HierarchyModel() {
    }

    /** One occurrence of a circuit in the hierarchy tree. */
    public static final class Node {
        public final String circuitName;
        public final String instanceName;
        public final String label;
        public final int instanceIndex;
        public final int x;
        public final int y;
        public final int depth;
        /** Component id prefix used by the expanded mapper (empty for the root). */
        public final String mappingPrefix;
        public final String key;
        public final String path;
        public final boolean root;
        public final boolean cyclic;
        public final boolean missing;
        public final String note;
        public final Node parent;
        public final List<Node> children = new ArrayList<>();

        Node(String circuitName, String instanceName, String label, int instanceIndex,
                int x, int y, int depth, String mappingPrefix, String key, String path,
                boolean root, boolean cyclic, boolean missing, String note, Node parent) {
            this.circuitName = circuitName;
            this.instanceName = instanceName;
            this.label = label;
            this.instanceIndex = instanceIndex;
            this.x = x;
            this.y = y;
            this.depth = depth;
            this.mappingPrefix = mappingPrefix;
            this.key = key;
            this.path = path;
            this.root = root;
            this.cyclic = cyclic;
            this.missing = missing;
            this.note = note == null ? "" : note;
            this.parent = parent;
        }

        public boolean enterable() {
            return !cyclic && !missing;
        }
    }

    /** Builds the hierarchy tree for {@code rootCircuitName} (main circuit when empty). */
    public static Node buildTree(CircProject project, String rootCircuitName) {
        if (project == null) {
            return null;
        }
        String name = rootCircuitName;
        if (name == null || name.isEmpty()) {
            name = project.mainCircuitName();
        }
        if ((name == null || name.isEmpty()) && !project.circuits().isEmpty()) {
            name = project.circuits().get(0).name();
        }
        if (name == null || name.isEmpty()) {
            return null;
        }
        final CircProject.Circuit rootCircuit = project.circuit(name);
        if (rootCircuit == null) {
            return null;
        }
        final Map<String, String> libraries = libraryTable(project);
        final int[] budget = {MAX_NODES};
        final Node root = new Node(name, name, name, -1, 0, 0, 0, "", "root:" + name,
                name, true, false, false, "", null);
        budget[0]--;
        final List<String> stack = new ArrayList<>();
        stack.add(name);
        buildChildren(project, libraries, rootCircuit, root, stack, budget);
        return root;
    }

    private static void buildChildren(CircProject project, Map<String, String> libraries,
            CircProject.Circuit circuit, Node parent, List<String> stack, int[] budget) {
        if (parent.depth >= MAX_DEPTH) {
            return;
        }
        final List<CircProject.Component> components = circuit.components();
        for (int i = 0; i < components.size(); i++) {
            if (budget[0] <= 0) {
                return;
            }
            final CircProject.Component component = components.get(i);
            if (isBuiltin(component, libraries)) {
                continue;
            }
            final String childName = component.name();
            final String rawLabel = component.attribute("label");
            final String label = rawLabel == null || rawLabel.isEmpty() ? childName : rawLabel;
            final String prefix = parent.mappingPrefix + "c" + i + "/";
            final String path = parent.path + " \u203a "
                    + (label.equals(childName) ? childName : label + " (" + childName + ")")
                    + " #" + i;
            final CircProject.Circuit childCircuit = project.circuit(childName);
            if (childCircuit == null) {
                parent.children.add(new Node(childName, childName, label, i,
                        component.x(), component.y(), parent.depth + 1, prefix,
                        prefix + childName, path, false, false, true,
                        "缺失子电路 \"" + childName + "\"", parent));
                budget[0]--;
                continue;
            }
            if (stack.contains(childCircuit.name())) {
                parent.children.add(new Node(childCircuit.name(), childName, label, i,
                        component.x(), component.y(), parent.depth + 1, prefix,
                        prefix + childCircuit.name(), path, false, true, false,
                        "循环引用: " + String.join(" -> ", stack) + " -> " + childCircuit.name(),
                        parent));
                budget[0]--;
                continue;
            }
            final Node child = new Node(childCircuit.name(), childName, label, i,
                    component.x(), component.y(), parent.depth + 1, prefix,
                    prefix + childCircuit.name(), path, false, false, false, "", parent);
            budget[0]--;
            parent.children.add(child);
            stack.add(childCircuit.name());
            buildChildren(project, libraries, childCircuit, child, stack, budget);
            stack.remove(stack.size() - 1);
        }
    }

    /** Depth-first flattened list of all nodes. */
    public static List<Node> flatten(Node root) {
        final List<Node> result = new ArrayList<>();
        if (root != null) {
            collect(root, result);
        }
        return result;
    }

    private static void collect(Node node, List<Node> out) {
        out.add(node);
        for (final Node child : node.children) {
            collect(child, out);
        }
    }

    /** Finds a node by {@link Node#key}, or {@code null}. */
    public static Node findByKey(Node root, String key) {
        if (root == null || key == null) {
            return null;
        }
        if (key.equals(root.key)) {
            return root;
        }
        for (final Node child : root.children) {
            final Node found = findByKey(child, key);
            if (found != null) {
                return found;
            }
        }
        return null;
    }

    /** Component id in the expanded mapper for a component index inside {@code node}. */
    public static String mappedId(Node node, int componentIndex) {
        return node.mappingPrefix + "c" + componentIndex;
    }

    /**
     * Compact one-line summary for a tree row: component counts plus live output,
     * input-pin and clock values when the mapping/simulation is available.
     */
    public static String summary(CircProject project, Node node,
            CircSimulationMapper.MappingResult mapping, Simulator.Result simulation) {
        if (project == null || node == null) {
            return "";
        }
        if (node.missing) {
            return "状态: " + node.note;
        }
        if (node.cyclic) {
            return "状态: " + node.note;
        }
        final CircProject.Circuit circuit = project.circuit(node.circuitName);
        if (circuit == null) {
            return "状态: 找不到电路定义";
        }
        final Map<String, String> libraries = libraryTable(project);
        int subcircuits = 0;
        int liveCount = 0;
        final List<String> live = new ArrayList<>();
        final List<CircProject.Component> components = circuit.components();
        for (int i = 0; i < components.size(); i++) {
            final CircProject.Component component = components.get(i);
            if (!isBuiltin(component, libraries)) {
                subcircuits++;
                continue;
            }
            if (live.size() >= MAX_VALUE_ITEMS) {
                continue;
            }
            final String value = liveValue(component, mappedId(node, i), mapping, simulation);
            if (value == null) {
                continue;
            }
            final String label = component.attribute("label");
            final String name = label != null && !label.isEmpty()
                    ? label : component.name() + "#" + i;
            live.add(name + "=" + value);
            liveCount++;
        }
        final StringBuilder text = new StringBuilder();
        text.append("组件 ").append(components.size())
                .append(" · 导线 ").append(circuit.wires().size())
                .append(" · 实例 ").append(subcircuits);
        if (live.isEmpty()) {
            text.append(" · 状态: ").append(mapping == null ? "未映射" : "无引脚值");
        } else {
            text.append(" · ").append(String.join(" ", live));
            if (liveCount < components.size() && live.size() >= MAX_VALUE_ITEMS) {
                text.append(" ...");
            }
        }
        return text.toString();
    }

    /**
     * Detailed read-only inspection lines for one scope: local components (with live
     * values), local wires and the scope's live state summary.
     */
    public static List<String> scopeLines(CircProject project, Node node,
            CircSimulationMapper.MappingResult mapping, Simulator.Result simulation) {
        final List<String> lines = new ArrayList<>();
        if (project == null || node == null) {
            lines.add("没有可检查的范围");
            return lines;
        }
        lines.add("路径: " + node.path + (node.root ? " （顶层）" : " （子电路实例 · 只读）"));
        if (node.missing) {
            lines.add(node.note);
            lines.add("该实例引用的子电路不在当前工程中，无法进入检查。");
            return lines;
        }
        if (node.cyclic) {
            lines.add(node.note);
            lines.add("检测到循环引用，已停止展开该分支。");
            return lines;
        }
        final CircProject.Circuit circuit = project.circuit(node.circuitName);
        if (circuit == null) {
            lines.add("找不到电路定义 \"" + node.circuitName + "\"");
            return lines;
        }
        final Map<String, String> libraries = libraryTable(project);
        int subcircuits = 0;
        for (final CircProject.Component component : circuit.components()) {
            if (!isBuiltin(component, libraries)) {
                subcircuits++;
            }
        }
        lines.add("电路: " + circuit.name() + " · 组件 " + circuit.components().size()
                + " · 导线 " + circuit.wires().size() + " · 子电路实例 " + subcircuits);
        lines.add("实时状态: " + summary(project, node, mapping, simulation));
        lines.add("映射前缀: " + (node.mappingPrefix.isEmpty() ? "(根)" : node.mappingPrefix));
        lines.add("—— 本地组件（只读）——");
        final List<CircProject.Component> components = circuit.components();
        final int componentLimit = Math.min(components.size(), 120);
        for (int i = 0; i < componentLimit; i++) {
            final CircProject.Component component = components.get(i);
            final String rawLabel = component.attribute("label");
            final String label = rawLabel != null && !rawLabel.isEmpty()
                    ? rawLabel : component.name();
            final String where = "@(" + component.x() + "," + component.y() + ")";
            if (!isBuiltin(component, libraries)) {
                final boolean childMissing = project.circuit(component.name()) == null;
                lines.add("  #" + i + " [子电路] " + label + " -> " + component.name()
                        + (childMissing ? " (缺失)" : "") + " " + where);
                continue;
            }
            final String id = mappedId(node, i);
            final CircSimulationMapper.ComponentInfo info =
                    mapping == null ? null : mapping.info(id);
            final String kind = info == null ? component.name() : info.kind().name();
            final String value = liveValue(component, id, mapping, simulation);
            final boolean boundaryPort = info == null && !node.root
                    && "Pin".equals(component.name());
            lines.add("  #" + i + " [" + kind + "] " + label + " id=" + id
                    + (value == null ? "" : " = " + value)
                    + (boundaryPort ? " （边界端口，已合并入父级网络）" : "")
                    + " " + where);
        }
        if (components.size() > componentLimit) {
            lines.add("  ... 其余 " + (components.size() - componentLimit) + " 个组件未列出");
        }
        lines.add("—— 本地导线（只读）——");
        final List<CircProject.Wire> wires = circuit.wires();
        final int wireLimit = Math.min(wires.size(), 80);
        for (int i = 0; i < wireLimit; i++) {
            final CircProject.Wire wire = wires.get(i);
            lines.add("  w#" + i + " (" + wire.from().x() + "," + wire.from().y() + ") -> ("
                    + wire.to().x() + "," + wire.to().y() + ")");
        }
        if (wires.size() > wireLimit) {
            lines.add("  ... 其余 " + (wires.size() - wireLimit) + " 条导线未列出");
        }
        return lines;
    }

    private static String liveValue(CircProject.Component component, String id,
            CircSimulationMapper.MappingResult mapping, Simulator.Result simulation) {
        if (mapping == null) {
            return null;
        }
        try {
            final CircSimulationMapper.ComponentInfo info = mapping.info(id);
            if (info == null) {
                return null;
            }
            if (info.kind() == CircSimulationMapper.Kind.INPUT_PIN) {
                return mapping.pinValue(id).toHexString();
            }
            if (info.kind() == CircSimulationMapper.Kind.CLOCK) {
                final var clock = mapping.clockState(id);
                return clock == null ? null : clock.value().toHexString();
            }
            if (simulation == null) {
                return null;
            }
            if (info.kind() == CircSimulationMapper.Kind.OUTPUT_PIN
                    || info.kind() == CircSimulationMapper.Kind.PROBE) {
                return mapping.read(simulation, id).toHexString();
            }
            final List<CircSimulationMapper.PortPlacement> ports = mapping.ports(id);
            if (!ports.isEmpty()) {
                final Value value = simulation.value(ports.get(0).netId());
                if (value != null) {
                    return value.toHexString();
                }
            }
        } catch (RuntimeException ignored) {
            return null;
        }
        return null;
    }

    private static boolean isBuiltin(CircProject.Component component,
            Map<String, String> libraries) {
        return resolveLibrary(component, libraries) != null;
    }

    private static Map<String, String> libraryTable(CircProject project) {
        final Map<String, String> table = new LinkedHashMap<>();
        for (final CircProject.Library library : project.libraries()) {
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

    private static String resolveLibrary(CircProject.Component component,
            Map<String, String> libraries) {
        final String raw = component.lib();
        if (raw.isEmpty()) {
            return null;
        }
        final String fromTable = libraries.get(raw);
        if (fromTable != null) {
            return fromTable;
        }
        return canonicalLibrary(raw);
    }

    private static String canonicalLibrary(String raw) {
        if (raw == null) {
            return null;
        }
        String name = raw.trim();
        if (name.startsWith("#")) {
            name = name.substring(1);
        }
        name = name.toLowerCase(Locale.ROOT);
        return switch (name) {
            case "wiring" -> "Wiring";
            case "gates" -> "Gates";
            case "plexers" -> "Plexers";
            case "arithmetic" -> "Arithmetic";
            case "fparithmetic", "floatingpoint" -> "FPArithmetic";
            case "memory" -> "Memory";
            case "i/o" -> "I/O";
            case "input/output-extra" -> "Input/Output-Extra";
            case "ttl" -> "TTL";
            case "bfh-praktika", "bfhpraktika", "bfh" -> "BFH-Praktika";
            case "soc", "systemonachip", "system-on-a-chip" -> "Soc";
            case "hdl-ip", "hdlip", "hdl" -> "HDL-IP";
            case "tcl" -> "TCL";
            case "base" -> "Base";
            default -> null;
        };
    }
}
