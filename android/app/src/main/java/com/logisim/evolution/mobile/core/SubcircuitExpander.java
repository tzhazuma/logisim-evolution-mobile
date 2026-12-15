package com.logisim.evolution.mobile.core;

import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Expands Logisim-evolution subcircuit instances into the flat component/net topology consumed
 * by {@link Simulator}.
 *
 * <p>A component references a subcircuit when it has no {@code lib} attribute, or when its
 * {@code lib} cannot be resolved to a known standard library, and its {@code name} matches one of
 * the project's circuits. Each instance is mapped independently, its component ids are prefixed
 * by the instance path (for example {@code c3/c0}), and its boundary pins are spliced onto the
 * parent nets at the port coordinates. Because every instance is mapped separately, stateful
 * components inside different instances keep independent state.
 *
 * <p>Port coordinates follow upstream {@code SubcircuitFactory} / default circuit appearance
 * geometry: classic appearance uses each Pin's {@code facing} to choose the box edge, while the
 * evolution and Holy Cross appearances use the Pin labels, widths and the circuit name. The
 * instance's own {@code facing} rotates the port offsets around the instance location.
 */
public final class SubcircuitExpander {

    private SubcircuitExpander() {
    }

    /**
     * Expands the named circuit of {@code project}, recursively inlining every subcircuit
     * instance.
     *
     * @throws CircSimulationMapper.MappingException if the circuit is missing, references a
     *     missing subcircuit, contains a circular subcircuit reference, or a component cannot be
     *     mapped
     */
    public static CircSimulationMapper.MappingResult expand(CircProject project,
            String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        CircProject.Circuit circuit;
        if (circuitName == null || circuitName.isEmpty()) {
            final var main = project.mainCircuitName();
            if (main != null) {
                circuit = project.circuit(main);
                if (circuit == null) {
                    throw new CircSimulationMapper.MappingException(
                            "main circuit not found: " + main);
                }
            } else if (!project.circuits().isEmpty()) {
                circuit = project.circuits().get(0);
            } else {
                throw new CircSimulationMapper.MappingException("project contains no circuits");
            }
        } else {
            circuit = project.circuit(circuitName);
            if (circuit == null) {
                throw new CircSimulationMapper.MappingException(
                        "circuit not found: " + circuitName);
            }
        }
        final var libraries = libraryTable(project);
        final var stack = new ArrayList<String>();
        stack.add(circuit.name());
        final var expansion = expandCircuit(project, libraries, circuit, "", stack);
        return buildResult(expansion);
    }

    /** Expands the main circuit of {@code project}. */
    public static CircSimulationMapper.MappingResult expand(CircProject project) {
        Objects.requireNonNull(project, "project must not be null");
        return expand(project, null);
    }

    // ---------------------------------------------------------------------------------------------
    // Recursive expansion

    private static Expansion expandCircuit(CircProject project, Map<String, String> libraries,
            CircProject.Circuit circuit, String prefix, List<String> stack) {
        final var components = circuit.components();
        final var componentCount = components.size();
        final var subcircuit = new boolean[componentCount];
        final var subcircuitDefinition = new CircProject.Circuit[componentCount];
        final var primitiveIndex = new int[componentCount];
        java.util.Arrays.fill(primitiveIndex, -1);
        var primitiveCount = 0;

        for (var i = 0; i < componentCount; i++) {
            final var component = components.get(i);
            if (isBuiltinComponent(component, libraries)) {
                primitiveIndex[i] = primitiveCount++;
                continue;
            }
            final var definition = project.circuit(component.name());
            if (definition == null) {
                throw new CircSimulationMapper.MappingException(
                        "Missing circuit '" + component.name() + "' referenced by component at "
                                + component.location() + " in circuit '" + circuit.name() + "'");
            }
            if (stack.contains(definition.name())) {
                final var chain = new ArrayList<String>(stack);
                chain.add(definition.name());
                throw new CircSimulationMapper.MappingException(
                        "Circular subcircuit reference: " + String.join(" -> ", chain));
            }
            subcircuit[i] = true;
            subcircuitDefinition[i] = definition;
        }

        // Build a mapper-compatible copy: non-subcircuit components stay in order and every
        // subcircuit port becomes a temporary Wiring Pin at the port coordinate. The stub pins
        // are appended after the real components so their mapped ids are easy to compute.
        final var modifiedComponents = new ArrayList<CircProject.Component>(componentCount);
        for (var i = 0; i < componentCount; i++) {
            if (!subcircuit[i]) {
                modifiedComponents.add(components.get(i));
            }
        }

        final var plans = new ArrayList<InstancePlan>();
        for (var i = 0; i < componentCount; i++) {
            if (!subcircuit[i]) {
                continue;
            }
            final var definition = subcircuitDefinition[i];
            final var component = components.get(i);
            final var instanceFacing = parseDirection(
                    lowerAttributes(component).get("facing"), Direction.EAST,
                    "facing", component, circuit);
            final var pins = scanPins(project, libraries, definition);
            final var ports = computePortOffsets(definition, pins);
            final var plan = new InstancePlan(i, definition);
            for (final var port : ports) {
                final var rotated = rotateOffset(port.dx, port.dy, Direction.EAST, instanceFacing);
                final var x = component.x() + rotated[0];
                final var y = component.y() + rotated[1];
                final var attributes = new LinkedHashMap<String, String>();
                attributes.put("facing", "east");
                attributes.put("width", String.valueOf(port.width));
                attributes.put("output", "false");
                attributes.put("label", "");
                final var stubIndex = modifiedComponents.size();
                modifiedComponents.add(new CircProject.Component("Wiring", "Pin",
                        new CircProject.Point(x, y), attributes));
                plan.stubs.add(new StubRef(port, stubIndex, prefix + "s" + stubIndex));
            }
            plans.add(plan);
        }

        final var modifiedCircuit = new CircProject.Circuit(circuit.name(), circuit.attributes(),
                modifiedComponents, circuit.wires());
        final var syntheticProject = new CircProject(project.attributes(), modifiedCircuit.name(),
                project.libraries(), List.of(modifiedCircuit));
        final var mapped = CircSimulationMapper.map(syntheticProject);
        final var originalIds = new int[modifiedComponents.size()];
        java.util.Arrays.fill(originalIds, -1);
        var idPosition = 0;
        for (var i = 0; i < componentCount; i++) {
            if (!subcircuit[i]) {
                originalIds[idPosition++] = i;
            }
        }
        final var expansion = fromMappingResult(mapped, prefix, originalIds);

        // Remove the temporary port pins from the parent, remembering the net at each port.
        for (final var plan : plans) {
            for (final var stub : plan.stubs) {
                final var port = findPort(expansion, stub.componentId, "out");
                if (port == null) {
                    throw new CircSimulationMapper.MappingException(
                            "Internal error: missing stub pin " + stub.componentId);
                }
                stub.net = port.net;
                removeComponentAndEndpoints(expansion, stub.componentId);
            }
        }

        for (final var plan : plans) {
            final var childPrefix = prefix + "c" + plan.originalIndex + "/";
            final var nextStack = new ArrayList<String>(stack);
            nextStack.add(plan.definition.name());
            final var child = expandCircuit(project, libraries, plan.definition, childPrefix,
                    nextStack);

            final var internalNets = new ArrayList<NetData>(plan.stubs.size());
            for (final var stub : plan.stubs) {
                final var internalId = childPrefix + "c" + stub.port.pin.componentIndex();
                final var portName = stub.port.output ? "in" : "out";
                final var pinPort = findPort(child, internalId, portName);
                if (pinPort == null) {
                    throw new CircSimulationMapper.MappingException(
                            "Internal error: missing subcircuit pin " + internalId);
                }
                internalNets.add(pinPort.net);
                removeComponentAndEndpoints(child, internalId);
            }

            mergeInto(expansion, child);
            for (var i = 0; i < plan.stubs.size(); i++) {
                mergeNets(plan.stubs.get(i).net, internalNets.get(i));
            }
        }
        return expansion;
    }

    private static void mergeInto(Expansion target, Expansion source) {
        target.components.addAll(source.components);
        target.infos.putAll(source.infos);
        target.ports.addAll(source.ports);
        target.portAliases.putAll(source.portAliases);
        target.inputPins.putAll(source.inputPins);
        target.readableHeights.putAll(source.readableHeights);
        target.memoryDefinitions.putAll(source.memoryDefinitions);
        target.ioDefinitions.putAll(source.ioDefinitions);
        target.ttlCombinationalDefinitions.putAll(source.ttlCombinationalDefinitions);
        target.ttlSequentialDefinitions.putAll(source.ttlSequentialDefinitions);
        target.advancedIoDefinitions.putAll(source.advancedIoDefinitions);
        target.wiringStateDefinitions.putAll(source.wiringStateDefinitions);
        target.socDefinitions.putAll(source.socDefinitions);
        target.hdlTclDefinitions.putAll(source.hdlTclDefinitions);
        target.nets.addAll(source.nets);
    }

    private static final class StubRef {
        final PortDef port;
        final int stubIndex;
        final String componentId;
        NetData net;

        StubRef(PortDef port, int stubIndex, String componentId) {
            this.port = port;
            this.stubIndex = stubIndex;
            this.componentId = componentId;
        }
    }

    private static final class InstancePlan {
        final int originalIndex;
        final CircProject.Circuit definition;
        final List<StubRef> stubs = new ArrayList<>();

        InstancePlan(int originalIndex, CircProject.Circuit definition) {
            this.originalIndex = originalIndex;
            this.definition = definition;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Expansion model and conversion from CircSimulationMapper.MappingResult

    private static final class NetData {
        int width = 1;
        final List<Net.Point> points = new ArrayList<>();
        final List<Net.Endpoint> drivers = new ArrayList<>();
        final List<Net.Endpoint> sinks = new ArrayList<>();
        NetData mergedInto;
    }

    private static final class PortRec {
        final String componentId;
        final String portName;
        final boolean input;
        final int x;
        final int y;
        final int width;
        final NetData net;

        PortRec(String componentId, String portName, boolean input, int x, int y, int width,
                NetData net) {
            this.componentId = componentId;
            this.portName = portName;
            this.input = input;
            this.x = x;
            this.y = y;
            this.width = width;
            this.net = net;
        }
    }

    private static final class Expansion {
        final List<ComponentNode> components = new ArrayList<>();
        final Map<String, CircSimulationMapper.ComponentInfo> infos = new LinkedHashMap<>();
        final List<PortRec> ports = new ArrayList<>();
        final Map<String, String> portAliases = new LinkedHashMap<>();
        final Map<String, Object> inputPins = new LinkedHashMap<>();
        final Map<String, Integer> readableHeights = new LinkedHashMap<>();
        final Map<String, Object> memoryDefinitions = new LinkedHashMap<>();
        final Map<String, Object> ioDefinitions = new LinkedHashMap<>();
        final Map<String, Object> ttlCombinationalDefinitions = new LinkedHashMap<>();
        final Map<String, Object> ttlSequentialDefinitions = new LinkedHashMap<>();
        final Map<String, Object> advancedIoDefinitions = new LinkedHashMap<>();
        final Map<String, Object> wiringStateDefinitions = new LinkedHashMap<>();
        final Map<String, Object> socDefinitions = new LinkedHashMap<>();
        final Map<String, Object> hdlTclDefinitions = new LinkedHashMap<>();
        final List<NetData> nets = new ArrayList<>();
    }

    private static Expansion fromMappingResult(CircSimulationMapper.MappingResult result,
            String prefix, int[] originalIds) {
        final var expansion = new Expansion();
        final var netsByOldId = new HashMapById();

        for (final var net : result.nets()) {
            final var data = new NetData();
            data.width = net.width();
            data.points.addAll(net.points());
            for (final var endpoint : net.drivers()) {
                data.drivers.add(rename(endpoint, prefix, originalIds));
            }
            for (final var endpoint : net.sinks()) {
                data.sinks.add(rename(endpoint, prefix, originalIds));
            }
            expansion.nets.add(data);
            netsByOldId.put(net.id(), data);
        }

        for (final var node : result.components()) {
            final var oldId = node.id();
            final var info = result.info(oldId);
            final var newId = mappedComponentId(oldId, prefix, originalIds);
            expansion.components.add(new ComponentNode(newId, node.inputs(), node.outputs(),
                    node.evaluator()));
            if (info != null) {
                expansion.infos.put(newId, new CircSimulationMapper.ComponentInfo(newId,
                        info.kind(), info.label(), info.lib(), info.name(), info.x(), info.y()));
            }
        }

        for (final var placement : result.ports()) {
            final var net = netsByOldId.get(placement.netId());
            expansion.ports.add(new PortRec(
                    mappedComponentId(placement.componentId(), prefix, originalIds),
                    placement.portName(), placement.input(), placement.x(), placement.y(),
                    placement.width(), net));
        }

        for (final var entry : readMapField(result, "portAliases").entrySet()) {
            final var key = mappedPortKey((String) entry.getKey(), prefix, originalIds);
            final var value = mappedPortKey((String) entry.getValue(), prefix, originalIds);
            expansion.portAliases.put(key, value);
        }
        copyRenamed(result, "inputPins", prefix, originalIds, expansion.inputPins);
        copyRenamed(result, "readableHeights", prefix, originalIds, expansion.readableHeights);
        copyRenamed(result, "memoryDefinitions", prefix, originalIds,
                expansion.memoryDefinitions);
        copyRenamed(result, "ioDefinitions", prefix, originalIds, expansion.ioDefinitions);
        copyRenamed(result, "ttlCombinationalDefinitions", prefix, originalIds,
                expansion.ttlCombinationalDefinitions);
        copyRenamed(result, "ttlSequentialDefinitions", prefix, originalIds,
                expansion.ttlSequentialDefinitions);
        copyRenamed(result, "advancedIoDefinitions", prefix, originalIds,
                expansion.advancedIoDefinitions);
        copyRenamed(result, "wiringStateDefinitions", prefix, originalIds,
                expansion.wiringStateDefinitions);
        copyRenamed(result, "socDefinitions", prefix, originalIds, expansion.socDefinitions);
        copyRenamed(result, "hdlTclDefinitions", prefix, originalIds,
                expansion.hdlTclDefinitions);
        return expansion;
    }

    private static final class HashMapById {
        private final Map<Integer, NetData> map = new LinkedHashMap<>();

        void put(int id, NetData data) {
            map.put(id, data);
        }

        NetData get(int id) {
            return map.get(id);
        }
    }

    private static Net.Endpoint rename(Net.Endpoint endpoint, String prefix, int[] originalIds) {
        final var newId = mappedComponentId(endpoint.componentId(), prefix, originalIds);
        if (newId.equals(endpoint.componentId())) {
            return endpoint;
        }
        return new Net.Endpoint(newId, endpoint.portId());
    }

    private static String mappedComponentId(String oldId, String prefix, int[] originalIds) {
        if (oldId == null || oldId.length() < 2 || oldId.charAt(0) != 'c') {
            return prefix + oldId;
        }
        final int index;
        try {
            index = Integer.parseInt(oldId.substring(1));
        } catch (NumberFormatException exception) {
            return prefix + oldId;
        }
        if (index < 0 || index >= originalIds.length) {
            return prefix + oldId;
        }
        if (originalIds[index] < 0) {
            return prefix + "s" + index;
        }
        return prefix + "c" + originalIds[index];
    }

    private static String mappedPortKey(String key, String prefix, int[] originalIds) {
        final var separator = key.indexOf('\u0000');
        if (separator < 0) {
            return mappedComponentId(key, prefix, originalIds);
        }
        return mappedComponentId(key.substring(0, separator), prefix, originalIds)
                + key.substring(separator);
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> readMapField(CircSimulationMapper.MappingResult result,
            String fieldName) {
        try {
            final Field field = CircSimulationMapper.MappingResult.class
                    .getDeclaredField(fieldName);
            field.setAccessible(true);
            return (Map<String, Object>) field.get(result);
        } catch (ReflectiveOperationException exception) {
            throw new CircSimulationMapper.MappingException(
                    "Cannot access MappingResult field '" + fieldName + "'", exception);
        }
    }

    private static void copyRenamed(CircSimulationMapper.MappingResult result, String fieldName,
            String prefix, int[] originalIds, Map<String, ?> target) {
        @SuppressWarnings("unchecked")
        final var values = (Map<String, Object>) (Map<String, ?>) readMapField(result, fieldName);
        for (final var entry : values.entrySet()) {
            @SuppressWarnings("unchecked")
            final var typedTarget = (Map<String, Object>) target;
            typedTarget.put(mappedPortKey(entry.getKey(), prefix, originalIds), entry.getValue());
        }
    }

    private static PortRec findPort(Expansion expansion, String componentId, String portName) {
        for (final var port : expansion.ports) {
            if (port.componentId.equals(componentId) && port.portName.equals(portName)) {
                return port;
            }
        }
        return null;
    }

    private static void removeComponentAndEndpoints(Expansion expansion, String componentId) {
        expansion.components.removeIf(node -> node.id().equals(componentId));
        expansion.infos.remove(componentId);
        expansion.ports.removeIf(port -> port.componentId.equals(componentId));
        final var keyPrefix = componentId + "\u0000";
        expansion.portAliases.keySet().removeIf(key -> key.startsWith(keyPrefix));
        expansion.portAliases.entrySet().removeIf(entry ->
                entry.getValue().startsWith(keyPrefix));
        expansion.inputPins.remove(componentId);
        expansion.readableHeights.remove(componentId);
        expansion.memoryDefinitions.remove(componentId);
        expansion.ioDefinitions.remove(componentId);
        expansion.ttlCombinationalDefinitions.remove(componentId);
        expansion.ttlSequentialDefinitions.remove(componentId);
        expansion.advancedIoDefinitions.remove(componentId);
        expansion.wiringStateDefinitions.remove(componentId);
        expansion.socDefinitions.remove(componentId);
        expansion.hdlTclDefinitions.remove(componentId);
        for (final var net : expansion.nets) {
            net.drivers.removeIf(endpoint -> endpoint.componentId().equals(componentId));
            net.sinks.removeIf(endpoint -> endpoint.componentId().equals(componentId));
        }
    }

    private static NetData root(NetData net) {
        var current = net;
        while (current.mergedInto != null) {
            current = current.mergedInto;
        }
        return current;
    }

    private static void mergeNets(NetData first, NetData second) {
        final var a = root(first);
        final var b = root(second);
        if (a == b) {
            return;
        }
        a.width = Math.max(a.width, b.width);
        a.points.addAll(b.points);
        a.drivers.addAll(b.drivers);
        a.sinks.addAll(b.sinks);
        b.mergedInto = a;
    }

    private static CircSimulationMapper.MappingResult buildResult(Expansion expansion) {
        final var netIds = new IdentityHashMap<NetData, Integer>();
        final var nets = new ArrayList<Net>();
        for (final var net : expansion.nets) {
            final var root = root(net);
            if (netIds.containsKey(root)) {
                continue;
            }
            final var id = nets.size();
            netIds.put(root, id);
            final var points = new LinkedHashSet<>(root.points);
            final var drivers = new LinkedHashSet<>(root.drivers);
            final var sinks = new LinkedHashSet<>(root.sinks);
            nets.add(new Net(id, root.width, new ArrayList<>(points),
                    new ArrayList<>(drivers), new ArrayList<>(sinks)));
        }

        final var placements = new ArrayList<CircSimulationMapper.PortPlacement>(
                expansion.ports.size());
        for (final var port : expansion.ports) {
            final var netId = netIds.get(root(port.net));
            if (netId == null) {
                throw new CircSimulationMapper.MappingException(
                        "Internal error: port has no net: " + port.componentId + ":"
                                + port.portName);
            }
            placements.add(new CircSimulationMapper.PortPlacement(port.componentId,
                    port.portName, port.input, port.x, port.y, port.width, netId));
        }

        try {
            final Constructor<CircSimulationMapper.MappingResult> constructor =
                    CircSimulationMapper.MappingResult.class.getDeclaredConstructor(
                            List.class, List.class, Map.class, List.class, Map.class, Map.class,
                            Map.class, Map.class, Map.class, Map.class, Map.class, Map.class,
                            Map.class, Map.class, Map.class);
            constructor.setAccessible(true);
            return constructor.newInstance(nets, expansion.components, expansion.infos,
                    placements, expansion.portAliases, expansion.inputPins,
                    expansion.readableHeights, expansion.memoryDefinitions,
                    expansion.ioDefinitions, expansion.ttlCombinationalDefinitions,
                    expansion.ttlSequentialDefinitions, expansion.advancedIoDefinitions,
                    expansion.wiringStateDefinitions, expansion.socDefinitions,
                    expansion.hdlTclDefinitions);
        } catch (ReflectiveOperationException exception) {
            throw new CircSimulationMapper.MappingException(
                    "Cannot construct MappingResult for expanded circuit", exception);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Library / component classification

    private static Map<String, String> libraryTable(CircProject project) {
        final var table = new LinkedHashMap<String, String>();
        for (final var library : project.libraries()) {
            final var canonical = canonicalLibrary(library.desc());
            if (canonical != null) {
                table.put(library.name(), canonical);
            } else {
                final var fromName = canonicalLibrary(library.name());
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

    private static String resolveLibrary(CircProject.Component component,
            Map<String, String> libraries) {
        final var raw = component.lib();
        if (raw.isEmpty()) {
            return null;
        }
        final var fromTable = libraries.get(raw);
        if (fromTable != null) {
            return fromTable;
        }
        return canonicalLibrary(raw);
    }

    private static boolean isBuiltinComponent(CircProject.Component component,
            Map<String, String> libraries) {
        return resolveLibrary(component, libraries) != null;
    }

    private static Map<String, String> lowerAttributes(CircProject.Component component) {
        final var result = new LinkedHashMap<String, String>();
        for (final var entry : component.attributes().entrySet()) {
            result.put(entry.getKey().toLowerCase(Locale.ROOT), entry.getValue());
        }
        return result;
    }

    private static String lowerCircuitAttribute(CircProject.Circuit circuit, String name) {
        for (final var entry : circuit.attributes().entrySet()) {
            if (entry.getKey().equalsIgnoreCase(name)) {
                return entry.getValue();
            }
        }
        return null;
    }

    // ---------------------------------------------------------------------------------------------
    // Subcircuit port geometry (upstream SubcircuitFactory + default appearances)

    private enum Direction {
        EAST(0), WEST(2), NORTH(1), SOUTH(3);

        final int id;

        Direction(int id) {
            this.id = id;
        }

        Direction reverse() {
            return switch (this) {
                case EAST -> WEST;
                case WEST -> EAST;
                case NORTH -> SOUTH;
                case SOUTH -> NORTH;
            };
        }
    }

    private enum AppearanceStyle {
        CLASSIC,
        HOLY_CROSS,
        EVOLUTION
    }

    private record PinDef(int componentIndex, int primitiveIndex, int x, int y,
            Direction facing, String label, int width, boolean output) {
    }

    private static final class PortDef {
        final PinDef pin;
        final int dx;
        final int dy;
        final int width;
        final int pinPrimitiveIndex;
        final boolean output;

        PortDef(PinDef pin, int dx, int dy) {
            this.pin = pin;
            this.dx = dx;
            this.dy = dy;
            this.width = pin.width;
            this.pinPrimitiveIndex = pin.primitiveIndex;
            this.output = pin.output;
        }
    }

    private static List<PinDef> scanPins(CircProject project, Map<String, String> libraries,
            CircProject.Circuit circuit) {
        final var pins = new ArrayList<PinDef>();
        var primitiveIndex = 0;
        final var components = circuit.components();
        for (var i = 0; i < components.size(); i++) {
            final var component = components.get(i);
            if (!isBuiltinComponent(component, libraries)) {
                continue;
            }
            if ("Wiring".equals(resolveLibrary(component, libraries))
                    && "Pin".equals(component.name())) {
                pins.add(parsePin(component, i, primitiveIndex, circuit));
            }
            primitiveIndex++;
        }
        return pins;
    }

    private static PinDef parsePin(CircProject.Component component, int componentIndex,
            int primitiveIndex, CircProject.Circuit circuit) {
        final var attrs = lowerAttributes(component);
        var width = 1;
        final var widthRaw = attrs.get("width");
        if (widthRaw != null) {
            try {
                width = Integer.parseInt(widthRaw.trim());
            } catch (NumberFormatException exception) {
                throw new CircSimulationMapper.MappingException("Invalid width '" + widthRaw
                        + "' on 'Pin' at " + component.location() + " in circuit '"
                        + circuit.name() + "'", exception);
            }
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new CircSimulationMapper.MappingException("Invalid width " + width
                        + " on 'Pin' at " + component.location() + " in circuit '"
                        + circuit.name() + "'");
            }
        }
        final boolean output;
        final var typeRaw = attrs.get("type");
        if (typeRaw != null) {
            output = switch (typeRaw.trim().toLowerCase(Locale.ROOT)) {
                case "output" -> true;
                case "input" -> false;
                default -> throw new CircSimulationMapper.MappingException("Invalid pin type '"
                        + typeRaw + "' at " + component.location() + " in circuit '"
                        + circuit.name() + "'");
            };
        } else if (attrs.containsKey("output")) {
            final var value = attrs.get("output").trim().toLowerCase(Locale.ROOT);
            if (value.equals("true")) {
                output = true;
            } else if (value.equals("false")) {
                output = false;
            } else {
                throw new CircSimulationMapper.MappingException("Invalid boolean for output '"
                        + attrs.get("output") + "' on 'Pin' at " + component.location()
                        + " in circuit '" + circuit.name() + "'");
            }
        } else {
            output = false;
        }
        final var facing = parseDirection(attrs.get("facing"), Direction.EAST, "facing",
                component, circuit);
        final var label = attrs.getOrDefault("label", "");
        return new PinDef(componentIndex, primitiveIndex, component.x(), component.y(), facing,
                label == null ? "" : label, width, output);
    }

    private static Direction parseDirection(String raw, Direction defaultValue, String name,
            CircProject.Component component, CircProject.Circuit circuit) {
        if (raw == null) {
            return defaultValue;
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "east" -> Direction.EAST;
            case "west" -> Direction.WEST;
            case "north" -> Direction.NORTH;
            case "south" -> Direction.SOUTH;
            default -> throw new CircSimulationMapper.MappingException("Invalid " + name + " '"
                    + raw + "' on '" + component.name() + "' at " + component.location()
                    + " in circuit '" + circuit.name() + "'");
        };
    }

    private static AppearanceStyle appearanceStyle(CircProject.Circuit circuit) {
        final var raw = lowerCircuitAttribute(circuit, "appearance");
        if (raw == null || raw.isBlank()) {
            return lowerCircuitAttribute(circuit, "circuitnamedbox") != null
                    ? AppearanceStyle.EVOLUTION : AppearanceStyle.CLASSIC;
        }
        final var value = raw.trim().toLowerCase(Locale.ROOT);
        if (value.equals("classic")) {
            return AppearanceStyle.CLASSIC;
        }
        if (value.equals("evolution") || value.equals("fpga")) {
            return AppearanceStyle.HOLY_CROSS;
        }
        if (value.equals("logisim_evolution")) {
            return AppearanceStyle.EVOLUTION;
        }
        throw new CircSimulationMapper.MappingException("Circuit '" + circuit.name()
                + "' appearance '" + raw + "' is not supported by SubcircuitExpander");
    }

    private static boolean fixedSize(CircProject.Circuit circuit) {
        final var raw = lowerCircuitAttribute(circuit, "circuitnamedboxfixedsize");
        if (raw == null || raw.isBlank()) {
            return true;
        }
        return raw.trim().equalsIgnoreCase("true");
    }

    private static List<PortDef> computePortOffsets(CircProject.Circuit circuit,
            List<PinDef> pins) {
        final var style = appearanceStyle(circuit);
        return switch (style) {
            case CLASSIC -> classicPorts(pins);
            case HOLY_CROSS -> holyCrossPorts(circuit, pins);
            case EVOLUTION -> evolutionPorts(circuit, pins);
        };
    }

    private static void sortVertical(List<PinDef> pins) {
        pins.sort(Comparator.comparingInt(PinDef::y).thenComparingInt(PinDef::x));
    }

    private static void sortHorizontal(List<PinDef> pins) {
        pins.sort(Comparator.comparingInt(PinDef::x).thenComparingInt(PinDef::y));
    }

    private static int[] rotateOffset(int dx, int dy, Direction from, Direction to) {
        var degrees = (to.id - from.id) * 90;
        while (degrees >= 360) {
            degrees -= 360;
        }
        while (degrees < 0) {
            degrees += 360;
        }
        return switch (degrees) {
            case 90 -> new int[] {dy, -dx};
            case 180 -> new int[] {-dx, -dy};
            case 270 -> new int[] {-dy, dx};
            default -> new int[] {dx, dy};
        };
    }

    // DefaultClassicAppearance
    private static List<PortDef> classicPorts(List<PinDef> pins) {
        final var north = new ArrayList<PinDef>();
        final var south = new ArrayList<PinDef>();
        final var east = new ArrayList<PinDef>();
        final var west = new ArrayList<PinDef>();
        for (final var pin : pins) {
            switch (pin.facing.reverse()) {
                case NORTH -> north.add(pin);
                case SOUTH -> south.add(pin);
                case EAST -> east.add(pin);
                case WEST -> west.add(pin);
            }
        }
        sortVertical(west);
        sortVertical(east);
        sortHorizontal(north);
        sortHorizontal(south);

        final int numNorth = north.size();
        final int numSouth = south.size();
        final int numEast = east.size();
        final int numWest = west.size();
        final int maxVert = Math.max(numNorth, numSouth);
        final int maxHorz = Math.max(numEast, numWest);

        final int offsNorth = classicOffset(numNorth, numSouth, maxHorz);
        final int offsSouth = classicOffset(numSouth, numNorth, maxHorz);
        final int offsEast = classicOffset(numEast, numWest, maxVert);
        final int offsWest = classicOffset(numWest, numEast, maxVert);

        final int width = classicDimension(maxVert, maxHorz);
        final int height = classicDimension(maxHorz, maxVert);

        int ax;
        int ay;
        if (numEast > 0) {
            ax = width;
            ay = offsEast;
        } else if (numNorth > 0) {
            ax = offsNorth;
            ay = 0;
        } else if (numWest > 0) {
            ax = 0;
            ay = offsWest;
        } else if (numSouth > 0) {
            ax = offsSouth;
            ay = height;
        } else {
            ax = 0;
            ay = 0;
        }

        final int rx = ((50 + ax) / 10) * 10;
        final int ry = ((50 + ay) / 10) * 10;
        final int anchorX = rx + ax;
        final int anchorY = ry + ay;

        final var result = new ArrayList<PortDef>();
        placePorts(result, west, rx, ry + offsWest, 0, 10, anchorX, anchorY);
        placePorts(result, east, rx + width, ry + offsEast, 0, 10, anchorX, anchorY);
        placePorts(result, north, rx + offsNorth, ry, 10, 0, anchorX, anchorY);
        placePorts(result, south, rx + offsSouth, ry + height, 10, 0, anchorX, anchorY);
        return result;
    }

    private static int classicDimension(int maxThis, int maxOthers) {
        if (maxThis < 3) {
            return 30;
        } else if (maxOthers == 0) {
            return 10 * maxThis;
        } else {
            return 10 * maxThis + 10;
        }
    }

    private static int classicOffset(int numFacing, int numOpposite, int maxOthers) {
        final int maxThis = Math.max(numFacing, numOpposite);
        final int maxOffs;
        if (maxThis <= 1) {
            maxOffs = (maxOthers == 0 ? 15 : 10);
        } else if (maxThis == 2) {
            maxOffs = 10;
        } else {
            maxOffs = (maxOthers == 0 ? 5 : 10);
        }
        return maxOffs + 10 * ((maxThis - numFacing) / 2);
    }

    // DefaultEvolutionAppearance ("logisim_evolution")
    private static List<PortDef> evolutionPorts(CircProject.Circuit circuit, List<PinDef> pins) {
        final var east = new ArrayList<PinDef>();
        final var west = new ArrayList<PinDef>();
        var maxLeftLabelLength = 0;
        var maxRightLabelLength = 0;
        final var titleWidth = circuit.name().length() * 8;
        for (final var pin : pins) {
            final var labelWidth = pin.label.length() * 8;
            if (pin.output) {
                east.add(pin);
                if (labelWidth > maxRightLabelLength) {
                    maxRightLabelLength = labelWidth;
                }
            } else {
                west.add(pin);
                if (labelWidth > maxLeftLabelLength) {
                    maxLeftLabelLength = labelWidth;
                }
            }
        }
        sortVertical(west);
        sortVertical(east);
        final int numEast = east.size();
        final int numWest = west.size();
        final int maxVert = Math.max(numEast, numWest);

        final int dy = ((12 + (12 >> 2) + 5) / 10) * 10;
        final int textWidth = fixedSize(circuit)
                ? 25 * 8
                : Math.max(maxLeftLabelLength + maxRightLabelLength + 35, titleWidth + 15);
        final int thight = ((12 + 10) / 10) * 10;
        final int width = (textWidth / 10) * 10 + 20;
        final int height = maxVert > 0 ? maxVert * dy + thight : 10 + thight;

        int ax;
        int ay;
        if (numEast > 0) {
            ax = width;
            ay = 10;
        } else if (numWest > 0) {
            ax = 0;
            ay = 10;
        } else {
            ax = 0;
            ay = 0;
        }
        final int rx = 50 + (9 - (ax + 9) % 10);
        final int ry = 50 + (9 - (ay + 9) % 10);
        final int anchorX = rx + ax;
        final int anchorY = ry + ay;

        final var result = new ArrayList<PortDef>();
        placePorts(result, west, rx, ry + 10, 0, dy, anchorX, anchorY);
        placePorts(result, east, rx + width, ry + 10, 0, dy, anchorX, anchorY);
        return result;
    }

    // DefaultHolyCrossAppearance (the "evolution"/APPEAR_FPGA style)
    private static final int[] HOLY_CROSS_ASCII_WIDTHS = {
        3, 4, 5, 8, 6, 10, 9, 3,
        4, 4, 5, 8, 3, 4, 3, 3,
        6, 6, 6, 6, 6, 6, 6, 6,
        6, 6, 3, 3, 8, 8, 8, 5,
        11, 7, 7, 8, 8, 7, 6, 8,
        8, 3, 3, 7, 6, 9, 8, 8,
        7, 8, 7, 7, 5, 8, 7, 9,
        6, 7, 6, 4, 3, 4, 8, 5,
        5, 6, 6, 5, 6, 6, 4, 6,
        6, 2, 2, 5, 2, 10, 6, 6,
        6, 6, 4, 5, 4, 6, 6, 8,
        6, 6, 5, 6, 3, 6
    };

    private static int holyCrossTextWidth(String text) {
        var width = 0;
        for (var i = 0; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (c >= ' ' && c <= '~') {
                width += HOLY_CROSS_ASCII_WIDTHS[c - ' '];
            } else {
                width += 8;
            }
        }
        return width;
    }

    private static List<PortDef> holyCrossPorts(CircProject.Circuit circuit, List<PinDef> pins) {
        final var east = new ArrayList<PinDef>();
        final var west = new ArrayList<PinDef>();
        var maxLeftLabelLength = 0;
        var maxRightLabelLength = 0;
        for (final var pin : pins) {
            final var labelWidth = holyCrossTextWidth(pin.label);
            if (pin.output) {
                east.add(pin);
                if (labelWidth > maxRightLabelLength) {
                    maxRightLabelLength = labelWidth;
                }
            } else {
                west.add(pin);
                if (labelWidth > maxLeftLabelLength) {
                    maxLeftLabelLength = labelWidth;
                }
            }
        }
        sortVertical(west);
        sortVertical(east);
        final int numEast = east.size();
        final int numWest = west.size();
        final int maxHorz = Math.max(numEast, numWest);
        final int offsEast = 30;
        final int offsWest = 30;

        var width = 2 * 5 + maxLeftLabelLength + maxRightLabelLength + 15;
        width = Math.max(100, (width + 9) / 10 * 10);
        var height = 10 * maxHorz + 30 + 5;
        height = Math.max(40, height);

        int ax;
        int ay;
        if (numEast > 0) {
            ax = width;
            ay = offsEast;
        } else if (numWest > 0) {
            ax = 0;
            ay = offsWest;
        } else {
            ax = 0;
            ay = 0;
        }
        final int rx = 50 + (9 - (ax + 9) % 10);
        final int ry = 50 + (9 - (ay + 9) % 10);
        final int anchorX = rx + ax;
        final int anchorY = ry + ay;

        final var result = new ArrayList<PortDef>();
        placePorts(result, west, rx, ry + offsWest, 0, 10, anchorX, anchorY);
        placePorts(result, east, rx + width, ry + offsEast, 0, 10, anchorX, anchorY);
        return result;
    }

    private static void placePorts(List<PortDef> result, List<PinDef> pins, int x, int y,
            int dx, int dy, int anchorX, int anchorY) {
        var px = x;
        var py = y;
        for (final var pin : pins) {
            result.add(new PortDef(pin, px - anchorX, py - anchorY));
            px += dx;
            py += dy;
        }
    }
}
