package com.logisim.evolution.mobile.core;

import java.math.BigInteger;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeSet;

/**
 * Converts a {@link CircProject.Circuit} into {@link Net}s and {@link ComponentNode}s that can be
 * run by {@link Simulator}.
 *
 * <p>Coordinates follow the Logisim-evolution file format: {@code loc} of a component is its
 * origin, and every port coordinate is an offset from that origin (see the upstream factories in
 * {@code com.cburch.logisim.std}). Wires are merged into nets by geometry:
 *
 * <ul>
 *   <li>wire endpoints at the same coordinate are connected;
 *   <li>collinear overlapping or touching wires are connected;
 *   <li>a wire endpoint or component port lying on the interior of another wire connects (T
 *       junction);
 *   <li>two perpendicular wires crossing at interior points of both do <em>not</em> connect;
 *   <li>component ports at the same coordinate connect even without a wire.
 * </ul>
 *
 * <p>Every component port belongs to exactly one net; an unconnected port gets a single-point net.
 * Net widths are the maximum fixed port width on the net (a {@code Probe} port without an explicit
 * width is unconstrained and does not raise the width). Port names follow {@link
 * StandardComponents}: gates use {@code in0..inN-1}, {@code out}; multiplexer uses {@code
 * in0..inN-1}, {@code sel}, optional {@code en}, {@code out}; demultiplexer uses {@code in0},
 * {@code sel}, optional {@code en}, {@code out0..outN-1}; decoder uses {@code sel}, optional
 * {@code en}, {@code out0..outN-1}; a pin uses {@code out} (input pin) or {@code in} (output pin);
 * a probe uses {@code in}. Arithmetic components use {@code in0}, {@code in1}, {@code cin} or
 * {@code bin}, {@code out}, and {@code cout} or {@code bout}. A splitter exposes the combined end
 * as {@code combined} and its fanout ends as {@code end1..endN} (all bidirectional on separate
 * nets); a tunnel uses the passive {@code inout} port and merges by trimmed non-empty label; a
 * pull resistor uses {@code inout}; a bit extender uses {@code in}, {@code out}, and {@code ext}
 * for the {@code input} extension type.
 *
 * <p>Entry points:
 *
 * <ul>
 *   <li>{@link #map(CircProject)} maps the main circuit using the project's {@code <lib>}
 *       declarations (required when component {@code lib} attributes are numeric, as written by
 *       Logisim-evolution);
 *   <li>{@link #map(CircProject, String)} maps a named circuit;
 *   <li>{@link #map(CircProject.Circuit)} works only when component {@code lib} attributes are
 *       canonical library names such as {@code "Wiring"} or {@code "#Gates"}.
 * </ul>
 *
 * <p>Querying the result: use {@link MappingResult#netId(String, String)} or {@link
 * MappingResult#netOf(String, String)} with a component id and port name, {@link
 * MappingResult#port(String, String)} for coordinates and net id, and {@link
 * MappingResult#read(Simulator.Result, String)} to read a probe or output pin after a simulation
 * run. Input pins are toggled through {@link MappingResult#setPin(String, long)}, {@link
 * MappingResult#setPin(String, Value)} or {@link MappingResult#setPinBit(String, int, boolean)}.
 *
 * <p>Supported components: Wiring {@code Pin}, {@code Probe}, {@code Power}, {@code Ground},
 * {@code Constant}, {@code Splitter}, {@code Tunnel}, {@code Pull Resistor}, {@code Bit Extender};
 * all 13 Gates components; all five Plexers components; all 13 Arithmetic components; all 11 Memory
 * components; the basic digital I/O components implemented by {@link IoComponents}; the eight
 * {@code Soc} components implemented by {@link SocComponents}; and the four {@code HDL-IP}/TCL
 * components implemented by {@link HdlTclComponents}. Any other component, unsupported attribute or
 * unsupported variant throws {@link MappingException} instead of being ignored.
 */
public final class CircSimulationMapper {

    private CircSimulationMapper() {
    }

    /** Thrown when a circuit contains an unknown component, library, attribute or unsupported mode. */
    public static final class MappingException extends IllegalArgumentException {
        public MappingException(String message) {
            super(message);
        }

        public MappingException(String message, Throwable cause) {
            super(message, cause);
        }
    }

    /** Component kinds known to the mapper. */
    public enum Kind {
        INPUT_PIN,
        OUTPUT_PIN,
        PROBE,
        POWER,
        GROUND,
        CONSTANT,
        NOT,
        AND,
        OR,
        XOR,
        XNOR,
        NAND,
        NOR,
        ODD_PARITY,
        EVEN_PARITY,
        PLA,
        BUFFER,
        CONTROLLED_BUFFER,
        CONTROLLED_INVERTER,
        MUX,
        DEMUX,
        DECODER,
        ADDER,
        SUBTRACTOR,
        SPLITTER,
        TUNNEL,
        PULL_RESISTOR,
        BIT_EXTENDER,
        PRIORITY_ENCODER,
        BIT_SELECTOR,
        ARITHMETIC,
        FP_ARITHMETIC,
        MEMORY,
        IO,
        TTL_COMBINATIONAL,
        TTL_SEQUENTIAL,
        BFH,
        ADVANCED_IO,
        CLOCK,
        POR,
        TRANSISTOR,
        TRANSMISSION_GATE,
        NO_CONNECT,
        SOC,
        HDL_IP,
        TCL
    }

    /** Static metadata about a mapped component. */
    public record ComponentInfo(String id, Kind kind, String label, String lib, String name,
            int x, int y) {
    }

    /**
     * A mapped port: its containing component, port name, direction, absolute canvas coordinate,
     * effective width and net id. {@code input} is {@code true} for a sink port, {@code false} for
     * a driver port. Every mapped port has a valid net id (a lone port forms a one-point net).
     */
    public record PortPlacement(String componentId, String portName, boolean input,
            int x, int y, int width, int netId) {
    }

    /** Fully built mapping, ready to pass to {@code new Simulator(result.nets(), result.components())}. */
    public static final class MappingResult {
        private final List<Net> nets;
        private final List<ComponentNode> components;
        private final Map<Integer, Net> netsById;
        private final Map<String, ComponentNode> componentsById;
        private final Map<String, ComponentInfo> infosById;
        private final Map<String, PortPlacement> portsByKey;
        private final Map<String, String> portAliases;
        private final List<PortPlacement> ports;
        private final Map<String, PinState> inputPins;
        private final Map<String, Integer> readableHeights;
        private final Map<String, MemoryComponents.Definition> memoryDefinitions;
        private final Map<String, IoComponents.Definition> ioDefinitions;
        private final Map<String, TtlCombinationalComponents.Definition>
                ttlCombinationalDefinitions;
        private final Map<String, TtlSequentialComponents.Definition> ttlSequentialDefinitions;
        private final Map<String, AdvancedIoComponents.Definition> advancedIoDefinitions;
        private final Map<String, WiringStateComponents.Definition> wiringStateDefinitions;
        private final Map<String, SocComponents.Definition> socDefinitions;
        private final Map<String, HdlTclComponents.Definition> hdlTclDefinitions;

        private MappingResult(List<Net> nets, List<ComponentNode> components,
                Map<String, ComponentInfo> infosById, List<PortPlacement> ports,
                Map<String, String> portAliases, Map<String, PinState> inputPins,
                Map<String, Integer> readableHeights,
                Map<String, MemoryComponents.Definition> memoryDefinitions,
                Map<String, IoComponents.Definition> ioDefinitions,
                Map<String, TtlCombinationalComponents.Definition> ttlCombinationalDefinitions,
                Map<String, TtlSequentialComponents.Definition> ttlSequentialDefinitions,
                Map<String, AdvancedIoComponents.Definition> advancedIoDefinitions,
                Map<String, WiringStateComponents.Definition> wiringStateDefinitions,
                Map<String, SocComponents.Definition> socDefinitions,
                Map<String, HdlTclComponents.Definition> hdlTclDefinitions) {
            this.nets = List.copyOf(nets);
            this.components = List.copyOf(components);
            final var netMap = new LinkedHashMap<Integer, Net>();
            for (final var net : nets) {
                netMap.put(net.id(), net);
            }
            this.netsById = Collections.unmodifiableMap(netMap);
            final var compMap = new LinkedHashMap<String, ComponentNode>();
            for (final var component : components) {
                compMap.put(component.id(), component);
            }
            this.componentsById = Collections.unmodifiableMap(compMap);
            this.infosById = Collections.unmodifiableMap(new LinkedHashMap<>(infosById));
            this.ports = List.copyOf(ports);
            final var portMap = new LinkedHashMap<String, PortPlacement>();
            for (final var port : ports) {
                portMap.put(portKey(port.componentId(), port.portName()), port);
            }
            this.portsByKey = Collections.unmodifiableMap(portMap);
            this.portAliases = Collections.unmodifiableMap(new LinkedHashMap<>(portAliases));
            this.inputPins = inputPins;
            this.readableHeights = readableHeights;
            this.memoryDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(memoryDefinitions));
            this.ioDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(ioDefinitions));
            this.ttlCombinationalDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(ttlCombinationalDefinitions));
            this.ttlSequentialDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(ttlSequentialDefinitions));
            this.advancedIoDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(advancedIoDefinitions));
            this.wiringStateDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(wiringStateDefinitions));
            this.socDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(socDefinitions));
            this.hdlTclDefinitions = Collections.unmodifiableMap(
                    new LinkedHashMap<>(hdlTclDefinitions));
        }

        /** All nets, ordered deterministically by their smallest point. */
        public List<Net> nets() {
            return nets;
        }

        /** All component nodes in circuit order. */
        public List<ComponentNode> components() {
            return components;
        }

        /** Returns the net with the given id, or {@code null}. */
        public Net net(int netId) {
            return netsById.get(netId);
        }

        /** Returns the component node with the given id, or {@code null}. */
        public ComponentNode component(String componentId) {
            return componentsById.get(componentId);
        }

        /** Returns metadata for the component, or {@code null}. */
        public ComponentInfo info(String componentId) {
            return infosById.get(componentId);
        }

        /** All mapped ports. */
        public List<PortPlacement> ports() {
            return ports;
        }

        /** Ports belonging to one component. */
        public List<PortPlacement> ports(String componentId) {
            requireComponent(componentId);
            final var result = new ArrayList<PortPlacement>();
            for (final var port : ports) {
                if (port.componentId().equals(componentId)) {
                    result.add(port);
                }
            }
            return result;
        }

        /** Returns the port placement for a component port, or {@code null} if either is unknown. */
        public PortPlacement port(String componentId, String portName) {
            if (componentId == null || portName == null) {
                return null;
            }
            return lookupPort(componentId, portName);
        }

        private PortPlacement lookupPort(String componentId, String portName) {
            final var key = portKey(componentId, portName);
            var placement = portsByKey.get(key);
            if (placement != null) {
                return placement;
            }
            final var primary = portAliases.get(key);
            return primary == null ? null : portsByKey.get(primary);
        }

        /**
         * Returns the net id attached to a component port.
         *
         * @throws IllegalArgumentException if the component or port name is unknown
         */
        public int netId(String componentId, String portName) {
            return requirePort(componentId, portName).netId();
        }

        /**
         * Returns the net attached to a component port.
         *
         * @throws IllegalArgumentException if the component or port name is unknown
         */
        public Net netOf(String componentId, String portName) {
            final var net = netsById.get(requirePort(componentId, portName).netId());
            if (net == null) {
                throw new IllegalStateException("port has no net: " + componentId + ":" + portName);
            }
            return net;
        }

        /** Ids of components that are input pins, in circuit order. */
        public List<String> inputPinIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.INPUT_PIN) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of components that are output observation pins, in circuit order. */
        public List<String> outputPinIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.OUTPUT_PIN) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of probe components, in circuit order. */
        public List<String> probeIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.PROBE) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of Memory library components, in circuit order. */
        public List<String> memoryIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.MEMORY) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of I/O library components, in circuit order. */
        public List<String> ioIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.IO) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /**
         * Returns the Memory component definition for the given id (including its contents
         * access for RAM/ROM/Dual Port RAM), or {@code null} when the id is not a mapped Memory
         * component.
         */
        public MemoryComponents.Definition memoryDefinition(String componentId) {
            return componentId == null ? null : memoryDefinitions.get(componentId);
        }

        /**
         * Returns the I/O component definition for the given id (whose {@code state()} exposes
         * the mutable I/O state object), or {@code null} when the id is not a mapped I/O
         * component.
         */
        public IoComponents.Definition ioDefinition(String componentId) {
            return componentId == null ? null : ioDefinitions.get(componentId);
        }

        /** Returns the TTL combinational definition, or {@code null}. */
        public TtlCombinationalComponents.Definition ttlCombinationalDefinition(
                String componentId) {
            return componentId == null ? null : ttlCombinationalDefinitions.get(componentId);
        }

        /** Returns the TTL sequential definition, or {@code null}. */
        public TtlSequentialComponents.Definition ttlSequentialDefinition(String componentId) {
            return componentId == null ? null : ttlSequentialDefinitions.get(componentId);
        }

        /** Returns the advanced I/O or BFH definition, or {@code null}. */
        public AdvancedIoComponents.Definition advancedIoDefinition(String componentId) {
            return componentId == null ? null : advancedIoDefinitions.get(componentId);
        }

        /** Returns the wiring state component definition, or {@code null}. */
        public WiringStateComponents.Definition wiringStateDefinition(String componentId) {
            return componentId == null ? null : wiringStateDefinitions.get(componentId);
        }

        /** Returns the SoC component definition (ports, attributes, state), or {@code null}. */
        public SocComponents.Definition socDefinition(String componentId) {
            return componentId == null ? null : socDefinitions.get(componentId);
        }

        /** Alias of {@link #socDefinition(String)}. */
        public SocComponents.Definition socDefinitionById(String componentId) {
            return socDefinition(componentId);
        }

        /** Returns the HDL-IP or TCL component definition, or {@code null}. */
        public HdlTclComponents.Definition hdlTclDefinition(String componentId) {
            return componentId == null ? null : hdlTclDefinitions.get(componentId);
        }

        /** Alias of {@link #hdlTclDefinition(String)}. */
        public HdlTclComponents.Definition hdlTclDefinitionById(String componentId) {
            return hdlTclDefinition(componentId);
        }

        /** Returns the retained SoC state object, or {@code null}. */
        public Object socState(String componentId) {
            final var definition = socDefinition(componentId);
            return definition == null ? null : definition.state();
        }

        /** Alias of {@link #socState(String)}. */
        public Object socStateById(String componentId) {
            return socState(componentId);
        }

        /** Returns the retained HDL-IP or TCL state object, or {@code null}. */
        public Object hdlTclState(String componentId) {
            final var definition = hdlTclDefinition(componentId);
            return definition == null ? null : definition.state();
        }

        /** Alias of {@link #hdlTclState(String)}. */
        public Object hdlTclStateById(String componentId) {
            return hdlTclState(componentId);
        }

        /** Returns the normalized SoC attributes, or {@code null}. */
        public Map<String, String> socAttributes(String componentId) {
            final var definition = socDefinition(componentId);
            return definition == null ? null : definition.attributes();
        }

        /** Returns the normalized HDL-IP or TCL attributes, or {@code null}. */
        public Map<String, String> hdlTclAttributes(String componentId) {
            final var definition = hdlTclDefinition(componentId);
            return definition == null ? null : definition.attributes();
        }

        /** Returns the SoC port definition for the given component and port name, or {@code null}. */
        public SocComponents.PortDef socPort(String componentId, String portName) {
            final var definition = socDefinition(componentId);
            return definition == null ? null : definition.port(portName);
        }

        /** Returns the HDL-IP or TCL port definition, or {@code null}. */
        public HdlTclComponents.PortDef hdlTclPort(String componentId, String portName) {
            final var definition = hdlTclDefinition(componentId);
            return definition == null ? null : definition.port(portName);
        }

        /**
         * Returns the retained {@link WiringStateComponents.ClockState} for a mapped Clock,
         * or {@code null} for any other component. A simulator advances simulation time
         * through the returned state; evaluating the node itself never toggles the clock.
         */
        public WiringStateComponents.ClockState clockState(String componentId) {
            final var definition = wiringStateDefinition(componentId);
            return definition == null ? null : definition.clockState();
        }

        /**
         * Returns the retained {@link WiringStateComponents.PorState} for a mapped POR,
         * or {@code null} for any other component.
         */
        public WiringStateComponents.PorState porState(String componentId) {
            final var definition = wiringStateDefinition(componentId);
            return definition == null ? null : definition.porState();
        }

        /** Ids of mapped Clock components, in circuit order. */
        public List<String> clockIds() {
            return idsWithKind(Kind.CLOCK);
        }

        /** Ids of mapped POR components, in circuit order. */
        public List<String> porIds() {
            return idsWithKind(Kind.POR);
        }

        /** Ids of mapped TTL components, in circuit order. */
        public List<String> ttlIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.TTL_COMBINATIONAL
                        || info.kind() == Kind.TTL_SEQUENTIAL) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of mapped advanced I/O and BFH components, in circuit order. */
        public List<String> advancedIoIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.ADVANCED_IO || info.kind() == Kind.BFH) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of mapped SoC components, in circuit order. */
        public List<String> socIds() {
            return idsWithKind(Kind.SOC);
        }

        /** Ids of mapped HDL-IP and TCL components, in circuit order. */
        public List<String> hdlTclIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.HDL_IP || info.kind() == Kind.TCL) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /** Ids of mapped HDL-IP components, in circuit order. */
        public List<String> hdlIpIds() {
            return idsWithKind(Kind.HDL_IP);
        }

        /** Ids of mapped TCL components, in circuit order. */
        public List<String> tclIds() {
            return idsWithKind(Kind.TCL);
        }

        /** Ids of mapped wiring state components, in circuit order. */
        public List<String> wiringStateIds() {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == Kind.CLOCK || info.kind() == Kind.POR
                        || info.kind() == Kind.TRANSISTOR
                        || info.kind() == Kind.TRANSMISSION_GATE
                        || info.kind() == Kind.NO_CONNECT) {
                    result.add(info.id());
                }
            }
            return result;
        }

        private List<String> idsWithKind(Kind kind) {
            final var result = new ArrayList<String>();
            for (final var info : infosById.values()) {
                if (info.kind() == kind) {
                    result.add(info.id());
                }
            }
            return result;
        }

        /**
         * Returns the retained state object for a mapped stateful component, by component id.
         *
         * <p>For I/O components this is the component-specific state object obtained from
         * {@link IoComponents.Definition#state()} (for example {@code ButtonState}). For Memory
         * components this is the {@link MemoryComponents.Definition} itself, which exposes direct
         * contents access for RAM/ROM/Dual Port RAM. Returns {@code null} for other components or
         * unknown ids.
         */
        public Object componentState(String componentId) {
            if (componentId == null) {
                return null;
            }
            final var io = ioDefinitions.get(componentId);
            if (io != null) {
                return io.state();
            }
            final var memory = memoryDefinitions.get(componentId);
            if (memory != null) {
                return memory;
            }
            final var advanced = advancedIoDefinitions.get(componentId);
            if (advanced != null) {
                return advanced.state();
            }
            final var wiring = wiringStateDefinitions.get(componentId);
            if (wiring != null) {
                return wiring.state();
            }
            final var sequential = ttlSequentialDefinitions.get(componentId);
            if (sequential != null) {
                return sequential.state();
            }
            final var soc = socDefinitions.get(componentId);
            if (soc != null) {
                return soc.state();
            }
            final var hdlTcl = hdlTclDefinitions.get(componentId);
            if (hdlTcl != null) {
                return hdlTcl.state();
            }
            return null;
        }

        /** Alias of {@link #componentState(String)}. */
        public Object state(String componentId) {
            return componentState(componentId);
        }

        /**
         * Returns the retained state object for the component if it is an instance of
         * {@code type}, otherwise {@code null}.
         */
        public <T> T componentState(String componentId, Class<T> type) {
            Objects.requireNonNull(type, "type must not be null");
            final var state = componentState(componentId);
            return type.isInstance(state) ? type.cast(state) : null;
        }

        /** Alias of {@link #componentState(String, Class)}. */
        public <T> T state(String componentId, Class<T> type) {
            return componentState(componentId, type);
        }

        /**
         * Finds the first component with the given non-empty label (pins, probes or labeled
         * components), or {@code null} when none matches.
         */
        public String componentIdForLabel(String label) {
            if (label == null) {
                return null;
            }
            String tunnelMatch = null;
            for (final var info : infosById.values()) {
                if (label.equals(info.label())) {
                    if (info.kind() != Kind.TUNNEL) {
                        return info.id();
                    }
                    if (tunnelMatch == null) {
                        tunnelMatch = info.id();
                    }
                }
            }
            return tunnelMatch;
        }

        /** Sets all bits of an input pin from the low {@code width} bits of {@code value}. */
        public void setPin(String componentId, long value) {
            final var state = requireInputPin(componentId);
            state.value = Value.known(state.width, value);
        }

        /**
         * Sets an input pin to an exact-width value. Unknown bits are accepted only for a
         * tristate pin; setting them on a simple, pull-up or pull-down pin is rejected.
         */
        public void setPin(String componentId, Value value) {
            Objects.requireNonNull(value, "value must not be null");
            final var state = requireInputPin(componentId);
            if (value.width() != state.width) {
                throw new IllegalArgumentException("value width " + value.width()
                        + " does not match pin width " + state.width);
            }
            if (!state.tristate && !value.isFullyDefined()) {
                throw new IllegalArgumentException(
                        "pin " + componentId + " is not tristate; unknown bits are not allowed");
            }
            state.value = value;
        }

        /** Changes one bit of an input pin, keeping all other bits. */
        public void setPinBit(String componentId, int bit, boolean on) {
            final var state = requireInputPin(componentId);
            if (bit < 0 || bit >= state.width) {
                throw new IllegalArgumentException(
                        "bit " + bit + " out of range for width " + state.width);
            }
            state.value = state.value.set(bit, on ? Value.Signal.TRUE : Value.Signal.FALSE);
        }

        /** Returns the value currently driven by an input pin, after pull-up/down behavior. */
        public Value pinValue(String componentId) {
            return requireInputPin(componentId).drive();
        }

        /**
         * Reads a probe or output pin from a simulation result. Returns the value of the net
         * connected to its {@code in} port, or all-unknown of its width when the net has no value.
         */
        public Value read(Simulator.Result result, String componentId) {
            Objects.requireNonNull(result, "result must not be null");
            final var info = requireComponent(componentId);
            if (info.kind() != Kind.PROBE && info.kind() != Kind.OUTPUT_PIN) {
                throw new IllegalArgumentException(
                        "component " + componentId + " is not a probe or output pin");
            }
            final var port = requirePort(componentId, "in");
            final var value = result.value(port.netId());
            if (value != null) {
                return value;
            }
            final var height = readableHeights.getOrDefault(componentId, 1);
            return Value.unknown(Math.max(1, height));
        }

        private ComponentInfo requireComponent(String componentId) {
            final var info = componentId == null ? null : infosById.get(componentId);
            if (info == null) {
                throw new IllegalArgumentException("unknown component: " + componentId);
            }
            return info;
        }

        private PortPlacement requirePort(String componentId, String portName) {
            if (componentId == null || portName == null) {
                throw new IllegalArgumentException(
                        "unknown port: " + componentId + ":" + portName);
            }
            final var port = lookupPort(componentId, portName);
            if (port == null) {
                throw new IllegalArgumentException(
                        "unknown port: " + componentId + ":" + portName);
            }
            return port;
        }

        private PinState requireInputPin(String componentId) {
            final var info = requireComponent(componentId);
            if (info.kind() != Kind.INPUT_PIN) {
                throw new IllegalArgumentException(
                        "component " + componentId + " is not an input pin");
            }
            return inputPins.get(componentId);
        }
    }

    /** Maps the main circuit of {@code project}; the project library table resolves lib ids. */
    public static MappingResult map(CircProject project) {
        Objects.requireNonNull(project, "project must not be null");
        final var main = project.mainCircuitName();
        CircProject.Circuit circuit;
        if (main != null) {
            circuit = project.circuit(main);
            if (circuit == null) {
                throw new MappingException("main circuit not found: " + main);
            }
        } else if (!project.circuits().isEmpty()) {
            circuit = project.circuits().get(0);
        } else {
            throw new MappingException("project contains no circuits");
        }
        return mapInternal(circuit, libraryTable(project), project.attributes().get("source"));
    }

    /** Maps the circuit named {@code circuitName} of {@code project}. */
    public static MappingResult map(CircProject project, String circuitName) {
        Objects.requireNonNull(project, "project must not be null");
        final var circuit = project.circuit(circuitName);
        if (circuit == null) {
            throw new MappingException("circuit not found: " + circuitName);
        }
        return mapInternal(circuit, libraryTable(project), project.attributes().get("source"));
    }

    /**
     * Maps a circuit whose components use canonical library names ({@code Wiring}, {@code Gates},
     * {@code Plexers}, {@code Arithmetic}, {@code Memory}, {@code I/O}, {@code
     * Input/Output-Extra}, with or without a leading {@code #}). Numeric library ids need the
     * project table and are rejected here.
     */
    public static MappingResult map(CircProject.Circuit circuit) {
        Objects.requireNonNull(circuit, "circuit must not be null");
        return mapInternal(circuit, Map.of(), null);
    }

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
            Map<String, String> libraries, CircProject.Circuit circuit) {
        final var raw = component.lib();
        if (raw.isEmpty()) {
            throw new MappingException("Unsupported component '" + component.name()
                    + "' at " + component.location() + " in circuit '" + circuit.name()
                    + "': missing library (subcircuits are not supported)");
        }
        final var fromTable = libraries.get(raw);
        if (fromTable != null) {
            return fromTable;
        }
        final var canonical = canonicalLibrary(raw);
        if (canonical != null) {
            return canonical;
        }
        if (libraries.isEmpty()) {
            throw new MappingException("Cannot resolve component library '" + raw + "' for '"
                    + component.name() + "' at " + component.location()
                    + ": numeric library ids require map(CircProject)");
        }
        throw new MappingException("Unsupported library '" + raw + "' for component '"
                + component.name() + "' at " + component.location() + " in circuit '"
                + circuit.name() + "'");
    }

    // ---------------------------------------------------------------------------------------------
    // Internal mapping

    private static final class RawPort {
        final String componentId;
        final String portName;
        final boolean input;
        final int x;
        final int y;
        final int fixedWidth; // 0 means unconstrained (probe/pull tunnel-like port)
        final int portId; // index in inputs() or outputs()
        final int outputPortId; // index in outputs() (differs from portId for INOUT ports)
        final boolean bidirectional;
        final boolean passive;
        final boolean pull;
        final String tunnelLabel;

        RawPort(String componentId, String portName, boolean input, int x, int y,
                int fixedWidth, int portId, boolean bidirectional, boolean passive,
                boolean pull, String tunnelLabel) {
            this(componentId, portName, input, x, y, fixedWidth, portId, portId,
                    bidirectional, passive, pull, tunnelLabel);
        }

        RawPort(String componentId, String portName, boolean input, int x, int y,
                int fixedWidth, int portId, int outputPortId, boolean bidirectional,
                boolean passive, boolean pull, String tunnelLabel) {
            this.componentId = componentId;
            this.portName = portName;
            this.input = input;
            this.x = x;
            this.y = y;
            this.fixedWidth = fixedWidth;
            this.portId = portId;
            this.outputPortId = outputPortId;
            this.bidirectional = bidirectional;
            this.passive = passive;
            this.pull = pull;
            this.tunnelLabel = tunnelLabel;
        }
    }

    private static final class SplitterInfo {
        final int incomingWidth;
        final int fanout;
        final int[] bitEnd;
        final int[] bitThread;
        final int[] bitDirections; // 0 none, 1 combined->branch, 2 branch->combined
        final boolean[] endNeedsInput;
        final boolean[] endNeedsOutput;

        SplitterInfo(int incomingWidth, int fanout, int[] bitEnd, int[] bitThread) {
            this.incomingWidth = incomingWidth;
            this.fanout = fanout;
            this.bitEnd = bitEnd;
            this.bitThread = bitThread;
            this.bitDirections = new int[incomingWidth];
            this.endNeedsInput = new boolean[fanout + 1];
            this.endNeedsOutput = new boolean[fanout + 1];
        }
    }

    private static final class SplitterBitEdge {
        final SplitterInfo info;
        final int bitIndex;
        final long combinedNode;
        final long branchNode;

        SplitterBitEdge(SplitterInfo info, int bitIndex, long combinedNode, long branchNode) {
            this.info = info;
            this.bitIndex = bitIndex;
            this.combinedNode = combinedNode;
            this.branchNode = branchNode;
        }
    }

    private static final class PinState {
        final int width;
        final boolean tristate;
        final int pull; // 0 none, 1 up, -1 down
        Value value;

        PinState(int width, boolean tristate, int pull, Value value) {
            this.width = width;
            this.tristate = tristate;
            this.pull = pull;
            this.value = value;
        }

        Value drive() {
            if (pull == 0) {
                return value;
            }
            final var target = pull > 0 ? Value.Signal.TRUE : Value.Signal.FALSE;
            var result = value;
            for (var i = 0; i < width; i++) {
                if (result.get(i) == Value.Signal.UNKNOWN) {
                    result = result.set(i, target);
                }
            }
            return result;
        }
    }

    private static final class BuildContext {
        final CircProject.Circuit circuit;
        final Map<String, String> libraries;
        final boolean legacyPlexerEnable;
        final boolean legacySplitterAppearance;
        final List<ComponentNode> components = new ArrayList<>();
        final Map<String, ComponentInfo> infos = new LinkedHashMap<>();
        final List<RawPort> ports = new ArrayList<>();
        final Map<String, PinState> inputPins = new LinkedHashMap<>();
        final Map<String, Integer> readableHeights = new LinkedHashMap<>();
        final Map<String, WiringComponents.PullState> pullStates = new LinkedHashMap<>();
        final Map<String, SplitterInfo> splitters = new LinkedHashMap<>();
        final Map<String, String> portAliases = new LinkedHashMap<>();
        final Map<String, MemoryComponents.Definition> memoryDefinitions =
                new LinkedHashMap<>();
        final Map<String, IoComponents.Definition> ioDefinitions = new LinkedHashMap<>();
        final Map<String, TtlCombinationalComponents.Definition> ttlCombinationalDefinitions =
                new LinkedHashMap<>();
        final Map<String, TtlSequentialComponents.Definition> ttlSequentialDefinitions =
                new LinkedHashMap<>();
        final Map<String, AdvancedIoComponents.Definition> advancedIoDefinitions =
                new LinkedHashMap<>();
        final Map<String, WiringStateComponents.Definition> wiringStateDefinitions =
                new LinkedHashMap<>();
        final Map<String, SocComponents.Definition> socDefinitions = new LinkedHashMap<>();
        final Map<String, HdlTclComponents.Definition> hdlTclDefinitions =
                new LinkedHashMap<>();

        BuildContext(CircProject.Circuit circuit, Map<String, String> libraries,
                String projectSource) {
            this.circuit = circuit;
            this.libraries = libraries;
            this.legacyPlexerEnable = versionAtMost(projectSource, 3, 6, 1);
            this.legacySplitterAppearance = projectSource != null && !projectSource.isBlank()
                    && versionAtMost(projectSource, 2, 6, 3);
        }
    }

    private static MappingResult mapInternal(CircProject.Circuit circuit,
            Map<String, String> libraries, String projectSource) {
        final var context = new BuildContext(circuit, libraries, projectSource);
        var nextId = 0;
        for (final var component : circuit.components()) {
            final var id = "c" + nextId++;
            final var lib = resolveLibrary(component, libraries, circuit);
            mapComponent(context, id, lib, component);
        }
        return buildNetsAndResult(context);
    }

    private static void mapComponent(BuildContext context, String id, String lib,
            CircProject.Component component) {
        final var name = component.name();
        switch (lib) {
            case "Wiring" -> {
                switch (name) {
                    case "Pin" -> mapPin(context, id, component);
                    case "Probe" -> mapProbe(context, id, component);
                    case "Power" -> mapPower(context, id, component);
                    case "Ground" -> mapGround(context, id, component);
                    case "Constant" -> mapConstant(context, id, component);
                    case "Splitter" -> mapSplitter(context, id, component);
                    case "Tunnel" -> mapTunnel(context, id, component);
                    case "Pull Resistor" -> mapPullResistor(context, id, component);
                    case "Bit Extender" -> mapBitExtender(context, id, component);
                    default -> {
                        if (isWiringStateName(name)) {
                            mapWiringState(context, id, component);
                        } else {
                            throw unsupported(context, component, lib);
                        }
                    }
                }
            }
            case "Gates" -> {
                switch (name) {
                    case "NOT Gate" -> mapNot(context, id, component);
                    case "AND Gate" -> mapGate(context, id, component, Kind.AND);
                    case "OR Gate" -> mapGate(context, id, component, Kind.OR);
                    case "XOR Gate" -> mapGate(context, id, component, Kind.XOR);
                    case "XNOR Gate" -> mapXnor(context, id, component);
                    case "NAND Gate" -> mapGate(context, id, component, Kind.NAND);
                    case "NOR Gate" -> mapGate(context, id, component, Kind.NOR);
                    case "Odd Parity" -> mapParity(context, id, component, false);
                    case "Even Parity" -> mapParity(context, id, component, true);
                    case "PLA" -> mapPla(context, id, component);
                    case "Buffer" -> mapBuffer(context, id, component);
                    case "Controlled Buffer" -> mapControlledBuffer(context, id, component, false);
                    case "Controlled Inverter" -> mapControlledBuffer(context, id, component, true);
                    default -> throw unsupported(context, component, lib);
                }
            }
            case "Plexers" -> {
                switch (name) {
                    case "Multiplexer" -> mapMux(context, id, component);
                    case "Demultiplexer" -> mapDemux(context, id, component);
                    case "Decoder" -> mapDecoder(context, id, component);
                    case "Priority Encoder", "BitSelector", "Bit Selector" ->
                            mapExtendedPlexer(context, id, component);
                    default -> throw unsupported(context, component, lib);
                }
            }
            case "Arithmetic" -> {
                switch (name) {
                    case "Adder" -> mapArithmetic(context, id, component, true);
                    case "Subtractor" -> mapArithmetic(context, id, component, false);
                    case "Multiplier", "Divider", "Negator", "Exponentiator", "Square Root",
                            "Absolute", "Comparator", "Minimum and Maximum", "Shifter",
                            "Bit Adder", "Bit Finder" ->
                            mapRemainingArithmetic(context, id, component);
                    default -> throw unsupported(context, component, lib);
                }
            }
            case "Memory" -> mapMemory(context, id, component);
            case "FPArithmetic" -> mapFloatingPoint(context, id, component);
            case "TTL" -> mapTtl(context, id, component);
            case "BFH-Praktika" -> mapAdvancedIo(context, id, lib, component);
            case "I/O", "Input/Output-Extra" -> {
                if (isAdvancedIoName(name, lib)) {
                    mapAdvancedIo(context, id, lib, component);
                } else {
                    mapIo(context, id, lib, component);
                }
            }
            case "Soc" -> mapSoc(context, id, lib, component);
            case "HDL-IP", "TCL" -> mapHdlTcl(context, id, lib, component);
            case "Base" -> {
                // Canvas annotations (Text/Image) have no simulation ports. The id counter
                // still advances in mapInternal, so later component ids stay index-aligned.
                if (!"Text".equals(name) && !"Image".equals(name)) {
                    throw unsupported(context, component, lib);
                }
            }
            default -> throw unsupported(context, component, lib);
        }
    }

    private static MappingException unsupported(BuildContext context,
            CircProject.Component component, String lib) {
        return new MappingException("Unsupported component name '" + component.name() + "' in "
                + "library '" + lib + "' at " + component.location() + " in circuit '"
                + context.circuit.name() + "'");
    }

    // ---------------------------------------------------------------------------------------------
    // Wiring

    private static void mapPin(BuildContext context, String id, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "output", "type", "tristate", "behavior", "pull",
                        "label", "labelloc", "labelfont", "radix", "appearance", "initial" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var x = component.x();
        final var y = component.y();
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        parseFacing(attrs.get("facing"), "east", component, context);
        final var label = attrs.getOrDefault("label", "");

        final var typeRaw = attrs.get("type");
        final boolean output;
        if (typeRaw != null) {
            output = switch (typeRaw.toLowerCase(Locale.ROOT)) {
                case "output" -> true;
                case "input" -> false;
                default -> throw new MappingException("Invalid pin type '" + typeRaw + "' at "
                        + component.location() + " in circuit '" + context.circuit.name() + "'");
            };
        } else if (attrs.containsKey("output")) {
            output = parseBoolean(attrs.get("output"), "output", component, context);
        } else {
            output = false;
        }

        if (output) {
            final var node = new ComponentNode(id, List.of("in"), List.of(),
                    inputs -> Map.of());
            addComponent(context, node, new ComponentInfo(id, Kind.OUTPUT_PIN, label,
                    "Wiring", "Pin", x, y));
            addPort(context, id, "in", true, x, y, width, 0);
            context.readableHeights.put(id, width);
            return;
        }

        final var behaviorRaw = attrs.get("behavior");
        final boolean tristate;
        final int pull;
        if (behaviorRaw != null) {
            switch (behaviorRaw.toLowerCase(Locale.ROOT)) {
                case "simple" -> {
                    tristate = false;
                    pull = 0;
                }
                case "tristate" -> {
                    tristate = true;
                    pull = 0;
                }
                case "pullup" -> {
                    tristate = false;
                    pull = 1;
                }
                case "pulldown" -> {
                    tristate = false;
                    pull = -1;
                }
                default -> throw new MappingException("Invalid pin behavior '" + behaviorRaw
                        + "' at " + component.location() + " in circuit '"
                        + context.circuit.name() + "'");
            }
        } else if (attrs.containsKey("pull")) {
            final var p = attrs.get("pull").toLowerCase(Locale.ROOT);
            if (p.equals("up")) {
                tristate = false;
                pull = 1;
            } else if (p.equals("down")) {
                tristate = false;
                pull = -1;
            } else {
                throw new MappingException("Invalid pin pull '" + attrs.get("pull") + "' at "
                        + component.location() + " in circuit '" + context.circuit.name() + "'");
            }
        } else {
            tristate = attrs.containsKey("tristate")
                    && parseBoolean(attrs.get("tristate"), "tristate", component, context);
            pull = 0;
        }

        final long initial = attrs.containsKey("initial")
                ? parseHexLong(attrs.get("initial"), "initial", component, context)
                : 0L;
        final var state = new PinState(width, tristate, pull, Value.known(width, initial));
        final var node = new ComponentNode(id, List.of(), List.of("out"),
                inputs -> Map.of("out", state.drive()));
        addComponent(context, node, new ComponentInfo(id, Kind.INPUT_PIN, label,
                "Wiring", "Pin", x, y));
        context.inputPins.put(id, state);
        addPort(context, id, "out", false, x, y, width, 0);
    }

    private static void mapProbe(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "label", "labelloc", "labelfont", "radix",
                        "appearance" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), "east", component, context);
        final var width = attrs.containsKey("width")
                ? parseWidth(attrs.get("width"), 1, component, context)
                : 0;
        final var componentWidth = Math.max(1, width);
        final var node = new ComponentNode(id, List.of("in"), List.of(),
                inputs -> Map.of());
        addComponent(context, node, new ComponentInfo(id, Kind.PROBE,
                attrs.getOrDefault("label", ""), "Wiring", "Probe",
                component.x(), component.y()));
        context.readableHeights.put(id, componentWidth);
        addPort(context, id, "in", true, component.x(), component.y(), width, 0);
    }

    private static void mapPower(BuildContext context, String id, CircProject.Component component) {
        mapConstantSource(context, id, component, Kind.POWER, "Power", "north", true);
    }

    private static void mapGround(BuildContext context, String id,
            CircProject.Component component) {
        mapConstantSource(context, id, component, Kind.GROUND, "Ground", "south", false);
    }

    private static void mapConstantSource(BuildContext context, String id,
            CircProject.Component component, Kind kind, String name, String defaultFacing,
            boolean high) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), defaultFacing, component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var node = StandardComponents.constant(id, width, high ? -1L : 0L);
        addComponent(context, node, new ComponentInfo(id, kind, "", "Wiring", name,
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
    }

    private static void mapConstant(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "value" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final long value;
        if (attrs.containsKey("value")) {
            value = parseHexLong(attrs.get("value"), "value", component, context);
        } else {
            // Upstream ConstantAttributes starts at a 1-bit TRUE and sign-extends on width change.
            value = width == 1 ? 1L : -1L;
        }
        final var node = StandardComponents.constant(id, width, value);
        addComponent(context, node, new ComponentInfo(id, Kind.CONSTANT, "", "Wiring", "Constant",
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
    }

    private static void mapSplitter(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            if (key.matches("bit\\d+")) {
                continue;
            }
            switch (key) {
                case "facing", "fanout", "incoming", "appear", "spacing" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var fanout = parseInt(attrs.get("fanout"), 2, 1, 64, "fanout", component, context);
        final var incoming = parseInt(attrs.get("incoming"), 2, 1, Value.MAX_WIDTH,
                "incoming", component, context);
        final var spacing = parseInt(attrs.get("spacing"), 1, 1, 9, "spacing",
                component, context);
        final var appearRaw = attrs.getOrDefault("appear",
                context.legacySplitterAppearance ? "legacy" : "left")
                .trim().toLowerCase(Locale.ROOT);
        final int justify;
        switch (appearRaw) {
            case "left" -> justify = -1;
            case "right" -> justify = 1;
            case "center", "legacy" -> justify = 0;
            default -> throw new MappingException("Invalid splitter appear value '"
                    + attrs.get("appear") + "' on 'Splitter' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "'");
        }

        final var bitEnd = computeSplitterDistribution(fanout, incoming, 1);
        for (final var entry : attrs.entrySet()) {
            final var key = entry.getKey();
            if (!key.matches("bit\\d+")) {
                continue;
            }
            final int index;
            try {
                index = Integer.parseInt(key.substring(3));
            } catch (NumberFormatException exception) {
                throw new MappingException("Invalid splitter bit attribute '" + key
                        + "' on 'Splitter' at " + component.location()
                        + " in circuit '" + context.circuit.name() + "'", exception);
            }
            if (index < 0 || index >= incoming) {
                throw new MappingException("Splitter attribute '" + key
                        + "' is out of range for incoming width " + incoming
                        + " at " + component.location() + " in circuit '"
                        + context.circuit.name() + "'");
            }
            final var raw = entry.getValue().trim();
            if (raw.toLowerCase(Locale.ROOT).equals("none")) {
                bitEnd[index] = 0;
            } else {
                final int parsed;
                try {
                    parsed = Integer.parseInt(raw);
                } catch (NumberFormatException exception) {
                    throw new MappingException("Invalid splitter bit mapping '" + raw
                            + "' for '" + key + "' on 'Splitter' at " + component.location()
                            + " in circuit '" + context.circuit.name() + "'", exception);
                }
                if (parsed < 0 || parsed >= fanout) {
                    throw new MappingException("Splitter bit mapping '" + raw + "' for '" + key
                            + "' is out of range for fanout " + fanout + " at "
                            + component.location() + " in circuit '"
                            + context.circuit.name() + "'");
                }
                bitEnd[index] = parsed + 1;
            }
        }

        final var endWidths = WiringComponents.splitterEndWidths(incoming, fanout, bitEnd);
        final int gap = spacing * 10;
        final int width = 20;
        final int dxEnd0;
        final int dyEnd0;
        final int ddxEnd;
        final int ddyEnd;
        if (facing == Facing.NORTH || facing == Facing.SOUTH) {
            final int m = facing == Facing.NORTH ? 1 : -1;
            dxEnd0 = justify == 0
                    ? gap * ((fanout + 1) / 2 - 1)
                    : m * justify < 0 ? -10 : (10 + gap * (fanout - 1));
            dyEnd0 = -m * width;
            ddxEnd = -gap;
            ddyEnd = 0;
        } else {
            final int m = facing == Facing.WEST ? -1 : 1;
            dxEnd0 = m * width;
            dyEnd0 = justify == 0
                    ? -gap * (fanout / 2)
                    : m * justify > 0 ? 10 : -(10 + gap * (fanout - 1));
            ddxEnd = 0;
            ddyEnd = gap;
        }

        final var bitThread = new int[incoming];
        final var endCounters = new int[fanout + 1];
        for (var i = 0; i < incoming; i++) {
            final var end = bitEnd[i];
            if (end > 0) {
                bitThread[i] = endCounters[end]++;
            } else {
                bitThread[i] = -1;
            }
        }
        final var info = new SplitterInfo(incoming, fanout, bitEnd, bitThread);
        context.splitters.put(id, info);
        final var node = WiringComponents.splitter(id, incoming, fanout, bitEnd,
                info.bitDirections);
        addComponent(context, node, new ComponentInfo(id, Kind.SPLITTER, "", "Wiring",
                "Splitter", component.x(), component.y()));
        addBidirectionalPort(context, id, "combined",
                component.x(), component.y(), incoming, 0);
        addPortAliases(context, id, "combined", "e0", "end0", "in", "in0");
        for (var end = 1; end <= fanout; end++) {
            final var portName = "end" + end;
            addBidirectionalPort(context, id, portName,
                    component.x() + dxEnd0 + (end - 1) * ddxEnd,
                    component.y() + dyEnd0 + (end - 1) * ddyEnd,
                    Math.max(1, endWidths[end]), end);
            addPortAliases(context, id, portName, "e" + end, "out" + end,
                    "out" + (end - 1), "in" + end);
        }
    }

    private static int[] computeSplitterDistribution(int fanout, int bits, int order) {
        final var result = new int[bits];
        if (order >= 0) {
            if (fanout >= bits) {
                for (var i = 0; i < bits; i++) {
                    result[i] = i + 1;
                }
            } else {
                final var threadsPerEnd = bits / fanout;
                var endsWithExtra = bits % fanout;
                var curEnd = -1;
                var leftInEnd = 0;
                for (var i = 0; i < bits; i++) {
                    if (leftInEnd == 0) {
                        ++curEnd;
                        leftInEnd = threadsPerEnd;
                        if (endsWithExtra > 0) {
                            ++leftInEnd;
                            --endsWithExtra;
                        }
                    }
                    result[i] = 1 + curEnd;
                    --leftInEnd;
                }
            }
        } else {
            if (fanout >= bits) {
                for (var i = 0; i < bits; i++) {
                    result[i] = fanout - i;
                }
            } else {
                final var threadsPerEnd = bits / fanout;
                var endsWithExtra = bits % fanout;
                var curEnd = -1;
                var leftInEnd = 0;
                for (var i = bits - 1; i >= 0; i--) {
                    if (leftInEnd == 0) {
                        ++curEnd;
                        leftInEnd = threadsPerEnd;
                        if (endsWithExtra > 0) {
                            ++leftInEnd;
                            --endsWithExtra;
                        }
                    }
                    result[i] = 1 + curEnd;
                    --leftInEnd;
                }
            }
        }
        return result;
    }

    private static void mapTunnel(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "label", "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), "west", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var label = attrs.getOrDefault("label", "");
        final var trimmedLabel = label.trim();
        final var node = WiringComponents.tunnel(id);
        addComponent(context, node, new ComponentInfo(id, Kind.TUNNEL, label, "Wiring",
                "Tunnel", component.x(), component.y()));
        addPassivePort(context, id, "inout", component.x(), component.y(), width, 0,
                trimmedLabel);
        addPortAliases(context, id, "inout", "in", "out");
    }

    private static void mapPullResistor(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "pull" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), "south", component, context);
        final var pullRaw = attrs.getOrDefault("pull", "0").trim();
        final Value.Signal pullSignal;
        switch (pullRaw.toLowerCase(Locale.ROOT)) {
            case "0" -> pullSignal = Value.Signal.FALSE;
            case "1" -> pullSignal = Value.Signal.TRUE;
            case "x" -> pullSignal = Value.Signal.ERROR;
            default -> throw new MappingException("Invalid pull value '" + attrs.get("pull")
                    + "' on 'Pull Resistor' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "'");
        }
        final var state = new WiringComponents.PullState(pullSignal);
        context.pullStates.put(id, state);
        final var node = WiringComponents.pullResistor(id, state);
        addComponent(context, node, new ComponentInfo(id, Kind.PULL_RESISTOR, "", "Wiring",
                "Pull Resistor", component.x(), component.y()));
        addPullPort(context, id, "inout", component.x(), component.y(), 0);
        addPortAliases(context, id, "inout", "in", "out", "pull");
    }

    private static void mapBitExtender(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "in_width", "out_width", "type" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        parseFacing(attrs.get("facing"), "east", component, context);
        final var inWidth = parseInt(attrs.get("in_width"), 8, 1, Value.MAX_WIDTH,
                "in_width", component, context);
        final var outWidth = parseInt(attrs.get("out_width"), 16, 1, Value.MAX_WIDTH,
                "out_width", component, context);
        final var typeRaw = attrs.getOrDefault("type", "sign").trim().toLowerCase(Locale.ROOT);
        final String type;
        switch (typeRaw) {
            case "zero", "one", "sign", "input" -> type = typeRaw;
            default -> throw new MappingException("Invalid bit extender type '"
                    + attrs.get("type") + "' on 'Bit Extender' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "'");
        }
        final var node = WiringComponents.bitExtender(id, inWidth, outWidth, type);
        addComponent(context, node, new ComponentInfo(id, Kind.BIT_EXTENDER, "", "Wiring",
                "Bit Extender", component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), outWidth, 0);
        addPort(context, id, "in", true, component.x() - 40, component.y(), inWidth, 0);
        addPortAliases(context, id, "in", "in0");
        if (type.equals("input")) {
            addPort(context, id, "ext", true, component.x() - 20, component.y() - 20, 1, 1);
            addPortAliases(context, id, "ext", "extend", "ext_in");
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Gates

    private static void mapNot(BuildContext context, String id, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "size", "out", "label", "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        requireOutput01(attrs.get("out"), component, context);
        final var size = parseSize(attrs.get("size"), 30, new int[] {20, 30},
                new String[] {"narrow", "wide"}, component, context);
        final var dx = size == 20 ? -20 : -30;
        final var inputOffset = translate(facing, 0, 0, dx);
        final var node = StandardComponents.not(id, width);
        addComponent(context, node, new ComponentInfo(id, Kind.NOT,
                attrs.getOrDefault("label", ""), "Gates", "NOT Gate",
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        addPort(context, id, "in", true, component.x() + inputOffset[0],
                component.y() + inputOffset[1], width, 0);
    }

    private static void mapGate(BuildContext context, String id, CircProject.Component component,
            Kind kind) {
        final var attrs = lowerAttributes(component);
        final boolean xorGate = kind == Kind.XOR;
        for (final var key : attrs.keySet()) {
            if (key.matches("negate\\d+")) {
                continue;
            }
            switch (key) {
                case "facing", "width", "size", "inputs", "out", "label", "labelfont" -> {
                }
                case "xor" -> {
                    if (!xorGate) {
                        throw unknownAttribute(context, component, key);
                    }
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var inputs = parseInt(attrs.get("inputs"), 2, 2, 64, "inputs", component, context);
        final var size = parseSize(attrs.get("size"), 50, new int[] {30, 50, 70},
                new String[] {"narrow", "normal", "wide"}, component, context);
        requireOutput01(attrs.get("out"), component, context);
        final var negated = parseNegatedInputs(attrs, inputs, component, context);

        final boolean xorOdd;
        if (xorGate) {
            final var xorMode = attrs.getOrDefault("xor", "1").toLowerCase(Locale.ROOT);
            if (xorMode.equals("odd")) {
                xorOdd = true;
            } else if (xorMode.equals("1")) {
                xorOdd = false;
            } else {
                throw new MappingException("Invalid XOR behavior '" + xorMode + "' at "
                        + component.location() + " in circuit '" + context.circuit.name() + "'");
            }
        } else {
            xorOdd = false;
        }

        final int bonus = xorGate ? 10 : 0;
        final int negateOutput = (kind == Kind.NAND || kind == Kind.NOR) ? 10 : 0;
        final int axisLength = size + bonus + negateOutput;

        final var inputNames = new ArrayList<String>(inputs);
        for (var i = 0; i < inputs; i++) {
            inputNames.add("in" + i);
        }
        final ComponentNode node;
        switch (kind) {
            case AND -> node = StandardComponents.and(id, width, inputs, negated);
            case OR -> node = StandardComponents.or(id, width, inputs, negated);
            case NAND -> node = StandardComponents.nand(id, width, inputs, negated);
            case NOR -> node = StandardComponents.nor(id, width, inputs, negated);
            case XOR -> node = xorGate && !xorOdd
                    ? exactlyOneGate(id, width, inputNames, negated)
                    : StandardComponents.xor(id, width, inputs, negated);
            default -> throw new IllegalStateException("unexpected gate kind: " + kind);
        }
        addComponent(context, node, new ComponentInfo(id, kind, attrs.getOrDefault("label", ""),
                "Gates", component.name(), component.x(), component.y()));

        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        for (var i = 0; i < inputs; i++) {
            final var offset = gateInputOffset(facing, inputs, size, axisLength, i, negated[i]);
            addPort(context, id, "in" + i, true, component.x() + offset[0],
                    component.y() + offset[1], width, i);
        }
    }

    private static ComponentNode exactlyOneGate(String id, int width, List<String> inputNames,
            boolean[] negated) {
        return new ComponentNode(id, inputNames, List.of("out"), inputs -> {
            final var values = new Value[inputNames.size()];
            for (var i = 0; i < inputNames.size(); i++) {
                var value = inputs.get(inputNames.get(i));
                if (negated[i] && value != null) {
                    value = value.not();
                }
                values[i] = value;
            }
            var result = Value.known(width, 0L);
            for (var bit = 0; bit < width; bit++) {
                var count = 0;
                for (final var value : values) {
                    final var signal = value == null || bit >= value.width()
                            ? Value.Signal.UNKNOWN
                            : value.get(bit);
                    if (signal == Value.Signal.TRUE) {
                        count++;
                    } else if (signal == Value.Signal.FALSE) {
                        // count unchanged
                    } else {
                        count = -1;
                        break;
                    }
                }
                final Value.Signal out;
                if (count < 0) {
                    out = Value.Signal.ERROR;
                } else if (count == 1) {
                    out = Value.Signal.TRUE;
                } else {
                    out = Value.Signal.FALSE;
                }
                result = result.set(bit, out);
            }
            return Map.of("out", result);
        });
    }

    private static boolean[] parseNegatedInputs(Map<String, String> attrs, int inputs,
            CircProject.Component component, BuildContext context) {
        final var result = new boolean[inputs];
        for (final var entry : attrs.entrySet()) {
            final var key = entry.getKey();
            if (!key.matches("negate\\d+")) {
                continue;
            }
            final var enabled = parseBoolean(entry.getValue(), key, component, context);
            if (!enabled) {
                continue;
            }
            final int index;
            try {
                index = Integer.parseInt(key.substring("negate".length()));
            } catch (NumberFormatException exception) {
                throw new MappingException("Invalid negated gate input '" + key + "' on "
                        + component.name() + " at " + component.location()
                        + " in circuit '" + context.circuit.name() + "'", exception);
            }
            if (index < 0 || index >= inputs) {
                throw new MappingException("Negated gate input '" + key + "' is out of range for "
                        + inputs + " inputs on " + component.name() + " at "
                        + component.location() + " in circuit '" + context.circuit.name() + "'");
            }
            result[index] = true;
        }
        return result;
    }

    private static void mapXnor(BuildContext context, String id, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            if (key.matches("negate\\d+")) {
                continue;
            }
            switch (key) {
                case "facing", "width", "size", "inputs", "out", "label", "labelfont", "xor" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var inputs = parseInt(attrs.get("inputs"), 2, 2, 64, "inputs", component, context);
        final var size = parseSize(attrs.get("size"), 50, new int[] {30, 50, 70},
                new String[] {"narrow", "normal", "wide"}, component, context);
        final var outputMode = parseOutputMode(attrs.get("out"), component, context);
        final var negated = parseNegatedInputs(attrs, inputs, component, context);
        final var xorMode = attrs.getOrDefault("xor", "1").toLowerCase(Locale.ROOT);
        final boolean oddMode;
        if (xorMode.equals("odd")) {
            oddMode = true;
        } else if (xorMode.equals("1")) {
            oddMode = false;
        } else {
            throw new MappingException("Invalid XOR behavior '" + xorMode + "' at "
                    + component.location() + " in circuit '" + context.circuit.name() + "'");
        }
        final int axisLength = size + 10 + 10;
        var node = StandardComponents.xnor(id, width, inputs, oddMode, negated);
        node = applyOutputMode(node, outputMode);
        addComponent(context, node, new ComponentInfo(id, Kind.XNOR,
                attrs.getOrDefault("label", ""), "Gates", component.name(),
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        for (var i = 0; i < inputs; i++) {
            final var offset = gateInputOffset(facing, inputs, size, axisLength, i, negated[i]);
            addPort(context, id, "in" + i, true, component.x() + offset[0],
                    component.y() + offset[1], width, i);
        }
    }

    private static void mapParity(BuildContext context, String id,
            CircProject.Component component, boolean even) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            if (key.matches("negate\\d+")) {
                continue;
            }
            switch (key) {
                case "facing", "width", "size", "inputs", "out", "label", "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var inputs = parseInt(attrs.get("inputs"), 2, 2, 64, "inputs", component, context);
        final var size = parseSize(attrs.get("size"), 50, new int[] {30, 50, 70},
                new String[] {"narrow", "normal", "wide"}, component, context);
        final var outputMode = parseOutputMode(attrs.get("out"), component, context);
        final var negated = parseNegatedInputs(attrs, inputs, component, context);
        final int axisLength = size;
        var node = even
                ? StandardComponents.evenParity(id, width, inputs, negated)
                : StandardComponents.oddParity(id, width, inputs, negated);
        node = applyOutputMode(node, outputMode);
        addComponent(context, node, new ComponentInfo(id,
                even ? Kind.EVEN_PARITY : Kind.ODD_PARITY,
                attrs.getOrDefault("label", ""), "Gates", component.name(),
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        for (var i = 0; i < inputs; i++) {
            final var offset = gateInputOffset(facing, inputs, size, axisLength, i, negated[i]);
            addPort(context, id, "in" + i, true, component.x() + offset[0],
                    component.y() + offset[1], width, i);
        }
    }

    private static void mapPla(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "in_width", "out_width", "table", "label", "labelloc",
                        "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var inWidth = parseInt(attrs.get("in_width"), 2, 1, Value.MAX_WIDTH,
                "in_width", component, context);
        final var outWidth = parseInt(attrs.get("out_width"), 2, 1, Value.MAX_WIDTH,
                "out_width", component, context);
        final ComponentNode node;
        try {
            node = StandardComponents.pla(id, inWidth, outWidth, attrs.get("table"));
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid PLA table on 'PLA' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "': " + exception.getMessage(),
                    exception);
        }
        addComponent(context, node, new ComponentInfo(id, Kind.PLA,
                attrs.getOrDefault("label", ""), "Gates", component.name(),
                component.x(), component.y()));
        addPort(context, id, "in0", true, component.x(), component.y(), inWidth, 0);
        final var outputOffset = translate(facing, 0, 0, 50);
        addPort(context, id, "out", false, component.x() + outputOffset[0],
                component.y() + outputOffset[1], outWidth, 0);
    }

    private static void mapBuffer(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "out", "label", "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var outputMode = parseOutputMode(attrs.get("out"), component, context);
        final var node = applyOutputMode(StandardComponents.buffer(id, width), outputMode);
        addComponent(context, node, new ComponentInfo(id, Kind.BUFFER,
                attrs.getOrDefault("label", ""), "Gates", component.name(),
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        final var inputOffset = translate(facing, 0, 0, -20);
        addPort(context, id, "in", true, component.x() + inputOffset[0],
                component.y() + inputOffset[1], width, 0);
    }

    private static void mapControlledBuffer(BuildContext context, String id,
            CircProject.Component component, boolean inverter) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "facing", "width", "control", "label", "labelfont" -> {
                }
                case "size" -> {
                    if (!inverter) {
                        throw unknownAttribute(context, component, key);
                    }
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var width = parseWidth(attrs.get("width"), 1, component, context);
        final var controlRaw = attrs.get("control");
        final boolean leftHanded;
        if (controlRaw == null || controlRaw.trim().toLowerCase(Locale.ROOT).equals("right")) {
            leftHanded = false;
        } else if (controlRaw.trim().toLowerCase(Locale.ROOT).equals("left")) {
            leftHanded = true;
        } else {
            throw new MappingException("Invalid control side '" + controlRaw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'");
        }
        final int size = inverter
                ? parseSize(attrs.get("size"), 30, new int[] {20, 30},
                        new String[] {"narrow", "wide"}, component, context)
                : 20;
        final int d = inverter && size != 20 ? 10 : 0;
        final var reverse = reverseFacing(facing);
        final var inputOffset = translate(reverse, 0, 0, 20 + d);
        final var controlOffset = translate(reverse, 0, 0, 10 + d, leftHanded ? 10 : -10);
        final var node = StandardComponents.controlledBuffer(id, width, inverter);
        addComponent(context, node, new ComponentInfo(id,
                inverter ? Kind.CONTROLLED_INVERTER : Kind.CONTROLLED_BUFFER,
                attrs.getOrDefault("label", ""), "Gates", component.name(),
                component.x(), component.y()));
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        addPort(context, id, "in", true, component.x() + inputOffset[0],
                component.y() + inputOffset[1], width, 0);
        addPort(context, id, "control", true, component.x() + controlOffset[0],
                component.y() + controlOffset[1], 1, 1);
    }

    private static Facing reverseFacing(Facing facing) {
        return switch (facing) {
            case EAST -> Facing.WEST;
            case WEST -> Facing.EAST;
            case NORTH -> Facing.SOUTH;
            case SOUTH -> Facing.NORTH;
        };
    }

    private static int parseOutputMode(String raw, CircProject.Component component,
            BuildContext context) {
        if (raw == null) {
            return 0;
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "01" -> 0;
            case "0z" -> 1;
            case "z1" -> 2;
            default -> throw new MappingException("Unsupported gate output mode '" + raw
                    + "' on '" + component.name() + "' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "'");
        };
    }

    private static ComponentNode applyOutputMode(ComponentNode node, int outputMode) {
        if (outputMode == 0) {
            return node;
        }
        return new ComponentNode(node.id(), node.inputs(), node.outputs(), inputs -> {
            final var outputs = node.evaluate(inputs);
            final var result = new LinkedHashMap<String, Value>(outputs);
            if (result.containsKey("out")) {
                result.put("out", pullOutput(result.get("out"), outputMode));
            }
            return result;
        });
    }

    private static Value pullOutput(Value value, int outputMode) {
        if (value == null || outputMode == 0) {
            return value;
        }
        var result = value;
        for (var i = 0; i < value.width(); i++) {
            final var bit = value.get(i);
            if (outputMode == 1 && bit == Value.Signal.TRUE) {
                result = result.set(i, Value.Signal.UNKNOWN);
            } else if (outputMode == 2 && bit == Value.Signal.FALSE) {
                result = result.set(i, Value.Signal.UNKNOWN);
            }
        }
        return result;
    }

    // Port offsets mirror AbstractGate.getInputOffset (and its getInputOffset axis rule:
    // size + bonusWidth + (negateOutput ? 10 : 0)).
    private static int[] gateInputOffset(Facing facing, int inputs, int size, int axisLength,
            int index, boolean negated) {
        final int skipStart;
        final int skipDist;
        final int skipLowerEven;
        if (inputs <= 3) {
            if (size < 40) {
                skipStart = -5;
                skipDist = 10;
                skipLowerEven = 10;
            } else if (size < 60 || inputs <= 2) {
                skipStart = -10;
                skipDist = 20;
                skipLowerEven = 20;
            } else {
                skipStart = -15;
                skipDist = 30;
                skipLowerEven = 30;
            }
        } else if (inputs == 4 && size >= 60) {
            skipStart = -5;
            skipDist = 20;
            skipLowerEven = 0;
        } else {
            skipStart = -5;
            skipDist = 10;
            skipLowerEven = 10;
        }
        int dy;
        if ((inputs & 1) == 1) {
            dy = skipStart * (inputs - 1) + skipDist * index;
        } else {
            dy = skipStart * inputs + skipDist * index;
            if (index >= inputs / 2) {
                dy += skipLowerEven;
            }
            if (inputs == 4 && size >= 60) {
                dy -= 10;
            }
        }
        final int dx = axisLength + (negated ? 10 : 0);
        return switch (facing) {
            case NORTH -> new int[] {dy, dx};
            case SOUTH -> new int[] {dy, -dx};
            case WEST -> new int[] {dx, dy};
            case EAST -> new int[] {-dx, dy};
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Plexers

    private static void mapMux(BuildContext context, String id, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        validatePlexerAttributes(context, component, attrs, Set.of("facing", "size", "selloc",
                "select", "width", "disabled", "enable", "label", "labelfont"));
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var dataWidth = parseWidth(attrs.get("width"), 1, component, context);
        final var selectBits = parseSelectBits(attrs.get("select"), component, context);
        final var inputs = 1 << selectBits;
        final var wide = parseSize(attrs.get("size"), 40, new int[] {20, 40},
                new String[] {"narrow", "wide"}, component, context) == 40;
        final var bottomLeft = parseSelectLoc(attrs.get("selloc"), component, context);
        final var disabledFloating = parseDisabled(attrs.get("disabled"), component, context);
        final var enable = attrs.containsKey("enable")
                ? parseBoolean(attrs.get("enable"), "enable", component, context)
                : context.legacyPlexerEnable;
        final var selMult = bottomLeft ? 1 : -1;

        int x;
        int y;
        int[] sel;
        final var dataPoints = new int[inputs][];
        if (inputs == 2) {
            final int w = wide ? 30 : 20;
            final int s = wide ? 20 : 10;
            switch (facing) {
                case WEST -> {
                    dataPoints[0] = new int[] {w, -10};
                    dataPoints[1] = new int[] {w, 10};
                    sel = new int[] {s, selMult * 20};
                }
                case NORTH -> {
                    dataPoints[0] = new int[] {-10, w};
                    dataPoints[1] = new int[] {10, w};
                    sel = new int[] {selMult * -20, s};
                }
                case SOUTH -> {
                    dataPoints[0] = new int[] {-10, -w};
                    dataPoints[1] = new int[] {10, -w};
                    sel = new int[] {selMult * -20, -s};
                }
                default -> {
                    dataPoints[0] = new int[] {-w, -10};
                    dataPoints[1] = new int[] {-w, 10};
                    sel = new int[] {-s, selMult * 20};
                }
            }
        } else {
            final int w = wide ? 40 : 20;
            final int s = wide ? 20 : 10;
            int dx = -(inputs / 2) * 10;
            int ddx = 10;
            int dy = -(inputs / 2) * 10;
            int ddy = 10;
            switch (facing) {
                case WEST -> {
                    dx = w;
                    ddx = 0;
                    sel = new int[] {s, selMult * (dy + 10 * inputs)};
                }
                case NORTH -> {
                    dy = w;
                    ddy = 0;
                    sel = new int[] {selMult * dx, s};
                }
                case SOUTH -> {
                    dy = -w;
                    ddy = 0;
                    sel = new int[] {selMult * dx, -s};
                }
                default -> {
                    dx = -w;
                    ddx = 0;
                    sel = new int[] {-s, selMult * (dy + 10 * inputs)};
                }
            }
            for (var i = 0; i < inputs; i++) {
                dataPoints[i] = new int[] {dx, dy};
                dx += ddx;
                dy += ddy;
            }
        }
        if (!wide && facing != Facing.NORTH && facing != Facing.SOUTH && bottomLeft && inputs > 2) {
            sel[0] -= 10;
        } else if (!wide && (facing == Facing.NORTH || facing == Facing.SOUTH) && !bottomLeft
                && inputs > 2) {
            sel[1] -= 10;
        }
        final var en = translate(facing, sel[0], sel[1], 10);

        final var inputNames = new ArrayList<String>(inputs + 2);
        for (var i = 0; i < inputs; i++) {
            inputNames.add("in" + i);
        }
        inputNames.add("sel");
        if (enable) {
            inputNames.add("en");
        }
        final var node = muxNode(id, dataWidth, inputs, selectBits, enable, disabledFloating,
                inputNames);
        addComponent(context, node, new ComponentInfo(id, Kind.MUX,
                attrs.getOrDefault("label", ""), "Plexers", "Multiplexer",
                component.x(), component.y()));
        for (var i = 0; i < inputs; i++) {
            addPort(context, id, "in" + i, true, component.x() + dataPoints[i][0],
                    component.y() + dataPoints[i][1], dataWidth, i);
        }
        addPort(context, id, "sel", true, component.x() + sel[0], component.y() + sel[1],
                selectBits, inputs);
        if (enable) {
            addPort(context, id, "en", true, component.x() + en[0], component.y() + en[1],
                    1, inputs + 1);
        }
        addPort(context, id, "out", false, component.x(), component.y(), dataWidth, 0);
    }

    private static ComponentNode muxNode(String id, int dataWidth, int inputCount,
            int selectBits, boolean enable, boolean disabledFloating, List<String> inputNames) {
        return new ComponentNode(id, inputNames, List.of("out"), inputs -> {
            final var disabledBase = disabledFloating
                    ? Value.unknown(dataWidth)
                    : Value.known(dataWidth, 0L);
            if (enable) {
                final var en = inputs.get("en");
                if (en != null && isSingleBit(en, Value.Signal.FALSE)) {
                    return Map.of("out", disabledBase);
                }
                if (en != null && isSingleBit(en, Value.Signal.ERROR)) {
                    return Map.of("out", Value.error(dataWidth));
                }
            }
            final var selector = fitSelector(inputs.get("sel"), selectBits);
            if (hasSignal(selector, Value.Signal.ERROR)) {
                return Map.of("out", Value.error(dataWidth));
            }
            if (!selector.isFullyDefined()) {
                return Map.of("out", Value.unknown(dataWidth));
            }
            final var index = selectorToInt(selector);
            if (index < 0 || index >= inputCount) {
                return Map.of("out", Value.unknown(dataWidth));
            }
            final var selected = inputs.get("in" + index);
            final var result = selected == null ? Value.unknown(dataWidth)
                    : fitToWidth(selected, dataWidth);
            return Map.of("out", result);
        });
    }

    private static void mapDemux(BuildContext context, String id, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        validatePlexerAttributes(context, component, attrs, Set.of("facing", "selloc", "select",
                "width", "tristate", "disabled", "enable", "label", "labelfont"));
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var dataWidth = parseWidth(attrs.get("width"), 1, component, context);
        final var selectBits = parseSelectBits(attrs.get("select"), component, context);
        final var outputs = 1 << selectBits;
        final var bottomLeft = parseSelectLoc(attrs.get("selloc"), component, context);
        final var threeState = parseBoolean(attrs.get("tristate"), "tristate", component, context);
        final var disabledFloating = parseDisabled(attrs.get("disabled"), component, context);
        final var enable = attrs.containsKey("enable")
                ? parseBoolean(attrs.get("enable"), "enable", component, context)
                : context.legacyPlexerEnable;
        final var selMult = bottomLeft ? 1 : -1;

        final var outputPoints = new int[outputs][];
        int[] sel;
        if (outputs == 2) {
            switch (facing) {
                case WEST -> {
                    outputPoints[0] = new int[] {-30, -10};
                    outputPoints[1] = new int[] {-30, 10};
                    sel = new int[] {-20, selMult * 20};
                }
                case NORTH -> {
                    outputPoints[0] = new int[] {-10, -30};
                    outputPoints[1] = new int[] {10, -30};
                    sel = new int[] {selMult * -20, -20};
                }
                case SOUTH -> {
                    outputPoints[0] = new int[] {-10, 30};
                    outputPoints[1] = new int[] {10, 30};
                    sel = new int[] {selMult * -20, 20};
                }
                default -> {
                    outputPoints[0] = new int[] {30, -10};
                    outputPoints[1] = new int[] {30, 10};
                    sel = new int[] {20, selMult * 20};
                }
            }
        } else {
            int dx = -(outputs / 2) * 10;
            int ddx = 10;
            int dy = dx;
            int ddy = 10;
            switch (facing) {
                case WEST -> {
                    dx = -40;
                    ddx = 0;
                    sel = new int[] {-20, selMult * (dy + 10 * outputs)};
                }
                case NORTH -> {
                    dy = -40;
                    ddy = 0;
                    sel = new int[] {selMult * dx, -20};
                }
                case SOUTH -> {
                    dy = 40;
                    ddy = 0;
                    sel = new int[] {selMult * dx, 20};
                }
                default -> {
                    dx = 40;
                    ddx = 0;
                    sel = new int[] {20, selMult * (dy + 10 * outputs)};
                }
            }
            for (var i = 0; i < outputs; i++) {
                outputPoints[i] = new int[] {dx, dy};
                dx += ddx;
                dy += ddy;
            }
        }
        final var en = translate(facing, sel[0], sel[1], -10);

        final var inputNames = new ArrayList<String>();
        inputNames.add("in0");
        inputNames.add("sel");
        if (enable) {
            inputNames.add("en");
        }
        final var outputNames = new ArrayList<String>(outputs);
        for (var i = 0; i < outputs; i++) {
            outputNames.add("out" + i);
        }
        final var node = demuxNode(id, dataWidth, outputs, selectBits, enable, threeState,
                disabledFloating, inputNames, outputNames);
        addComponent(context, node, new ComponentInfo(id, Kind.DEMUX,
                attrs.getOrDefault("label", ""), "Plexers", "Demultiplexer",
                component.x(), component.y()));
        for (var i = 0; i < outputs; i++) {
            addPort(context, id, "out" + i, false, component.x() + outputPoints[i][0],
                    component.y() + outputPoints[i][1], dataWidth, i);
        }
        addPort(context, id, "sel", true, component.x() + sel[0], component.y() + sel[1],
                selectBits, 1);
        if (enable) {
            addPort(context, id, "en", true, component.x() + en[0], component.y() + en[1],
                    1, 2);
        }
        addPort(context, id, "in0", true, component.x(), component.y(), dataWidth, 0);
    }

    private static ComponentNode demuxNode(String id, int dataWidth, int outputCount,
            int selectBits, boolean enable, boolean threeState, boolean disabledFloating,
            List<String> inputNames, List<String> outputNames) {
        return new ComponentNode(id, inputNames, outputNames, inputs -> {
            final var first = inputs.get("in0");
            final var data = first == null ? Value.unknown(dataWidth)
                    : fitToWidth(first, dataWidth);
            final var othersDefault = threeState ? Value.unknown(dataWidth)
                    : Value.known(dataWidth, 0L);
            var others = othersDefault;
            var outIndex = -1;
            if (enable) {
                final var en = inputs.get("en");
                if (en != null && isSingleBit(en, Value.Signal.FALSE)) {
                    others = disabledFloating ? Value.unknown(dataWidth)
                            : Value.known(dataWidth, 0L);
                } else if (en != null && isSingleBit(en, Value.Signal.ERROR)) {
                    others = Value.error(dataWidth);
                } else {
                    final int selected = selectDemuxIndex(inputs.get("sel"), selectBits);
                    if (selected == SELECT_ERROR) {
                        others = Value.error(dataWidth);
                    } else if (selected == SELECT_UNKNOWN) {
                        others = Value.unknown(dataWidth);
                    } else if (selected >= 0 && selected < outputCount) {
                        outIndex = selected;
                    }
                }
            } else {
                final int selected = selectDemuxIndex(inputs.get("sel"), selectBits);
                if (selected == SELECT_ERROR) {
                    others = Value.error(dataWidth);
                } else if (selected == SELECT_UNKNOWN) {
                    others = Value.unknown(dataWidth);
                } else if (selected >= 0 && selected < outputCount) {
                    outIndex = selected;
                }
            }
            final var result = new LinkedHashMap<String, Value>(outputCount);
            for (var i = 0; i < outputCount; i++) {
                result.put("out" + i, i == outIndex ? data : others);
            }
            return result;
        });
    }

    private static void mapDecoder(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        validatePlexerAttributes(context, component, attrs, Set.of("facing", "selloc", "select",
                "tristate", "disabled", "enable", "label", "labelfont"));
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final var selectBits = parseSelectBits(attrs.get("select"), component, context);
        final var outputs = 1 << selectBits;
        final var bottomLeft = parseSelectLoc(attrs.get("selloc"), component, context);
        final var threeState = parseBoolean(attrs.get("tristate"), "tristate", component, context);
        final var disabledFloating = parseDisabled(attrs.get("disabled"), component, context);
        // Upstream Decoder's default for enable is true (constructor sets Boolean.TRUE).
        final var enable = attrs.containsKey("enable")
                ? parseBoolean(attrs.get("enable"), "enable", component, context)
                : true;

        final var outputPoints = new int[outputs][];
        if (outputs == 2) {
            if (facing == Facing.NORTH || facing == Facing.SOUTH) {
                final int y = facing == Facing.NORTH ? -10 : 10;
                if (bottomLeft) {
                    outputPoints[0] = new int[] {10, y};
                    outputPoints[1] = new int[] {30, y};
                } else {
                    outputPoints[0] = new int[] {-30, y};
                    outputPoints[1] = new int[] {-10, y};
                }
            } else {
                final int x = facing == Facing.WEST ? -10 : 10;
                if (bottomLeft) {
                    outputPoints[0] = new int[] {x, -30};
                    outputPoints[1] = new int[] {x, -10};
                } else {
                    outputPoints[0] = new int[] {x, 10};
                    outputPoints[1] = new int[] {x, 30};
                }
            }
        } else {
            int dx;
            int ddx;
            int dy;
            int ddy;
            if (facing == Facing.NORTH || facing == Facing.SOUTH) {
                dy = facing == Facing.NORTH ? -20 : 20;
                ddy = 0;
                dx = bottomLeft ? 0 : -10 * outputs;
                ddx = 10;
            } else {
                dx = facing == Facing.WEST ? -20 : 20;
                ddx = 0;
                dy = bottomLeft ? -10 * outputs : 0;
                ddy = 10;
            }
            for (var i = 0; i < outputs; i++) {
                outputPoints[i] = new int[] {dx, dy};
                dx += ddx;
                dy += ddy;
            }
        }
        final var en = translate(facing, 0, 0, -10);

        final var inputNames = new ArrayList<String>();
        inputNames.add("sel");
        if (enable) {
            inputNames.add("en");
        }
        final var outputNames = new ArrayList<String>(outputs);
        for (var i = 0; i < outputs; i++) {
            outputNames.add("out" + i);
        }
        final var node = decoderNode(id, outputs, selectBits, enable, threeState,
                disabledFloating, inputNames, outputNames);
        addComponent(context, node, new ComponentInfo(id, Kind.DECODER,
                attrs.getOrDefault("label", ""), "Plexers", "Decoder",
                component.x(), component.y()));
        for (var i = 0; i < outputs; i++) {
            addPort(context, id, "out" + i, false, component.x() + outputPoints[i][0],
                    component.y() + outputPoints[i][1], 1, i);
        }
        addPort(context, id, "sel", true, component.x(), component.y(), selectBits, 0);
        if (enable) {
            addPort(context, id, "en", true, component.x() + en[0], component.y() + en[1],
                    1, 1);
        }
    }

    private static ComponentNode decoderNode(String id, int outputCount, int selectBits,
            boolean enable, boolean threeState, boolean disabledFloating,
            List<String> inputNames, List<String> outputNames) {
        return new ComponentNode(id, inputNames, outputNames, inputs -> {
            var others = threeState ? Value.UNKNOWN : Value.FALSE;
            var outIndex = -1;
            if (enable) {
                final var en = inputs.get("en");
                if (en != null && isSingleBit(en, Value.Signal.FALSE)) {
                    others = disabledFloating ? Value.UNKNOWN : Value.FALSE;
                } else if (en != null && isSingleBit(en, Value.Signal.ERROR)) {
                    others = Value.ERROR;
                } else {
                    final int selected = selectDemuxIndex(inputs.get("sel"), selectBits);
                    if (selected == SELECT_ERROR) {
                        others = Value.ERROR;
                    } else if (selected == SELECT_UNKNOWN) {
                        others = Value.UNKNOWN;
                    } else if (selected >= 0 && selected < outputCount) {
                        outIndex = selected;
                    }
                }
            } else {
                final int selected = selectDemuxIndex(inputs.get("sel"), selectBits);
                if (selected == SELECT_ERROR) {
                    others = Value.ERROR;
                } else if (selected == SELECT_UNKNOWN) {
                    others = Value.UNKNOWN;
                } else if (selected >= 0 && selected < outputCount) {
                    outIndex = selected;
                }
            }
            final var result = new LinkedHashMap<String, Value>(outputCount);
            for (var i = 0; i < outputCount; i++) {
                result.put("out" + i, i == outIndex ? Value.TRUE : others);
            }
            return result;
        });
    }

    private static void validatePlexerAttributes(BuildContext context,
            CircProject.Component component, Map<String, String> attrs, Set<String> allowed) {
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
    }

    private static final int SELECT_ERROR = -2;
    private static final int SELECT_UNKNOWN = -1;

    private static int selectDemuxIndex(Value raw, int selectBits) {
        final var selector = fitSelector(raw, selectBits);
        if (hasSignal(selector, Value.Signal.ERROR)) {
            return SELECT_ERROR;
        }
        if (!selector.isFullyDefined()) {
            return SELECT_UNKNOWN;
        }
        return selectorToInt(selector);
    }

    private static Value fitSelector(Value raw, int selectBits) {
        if (raw == null) {
            return Value.unknown(selectBits);
        }
        if (raw.width() == selectBits) {
            return raw;
        }
        if (raw.width() > selectBits) {
            var result = Value.unknown(selectBits);
            for (var i = 0; i < selectBits; i++) {
                result = result.set(i, raw.get(i));
            }
            return result;
        }
        return raw.extendWidth(selectBits, Value.Signal.UNKNOWN);
    }

    private static int selectorToInt(Value selector) {
        var value = 0;
        for (var i = 0; i < selector.width() && i < Integer.SIZE; i++) {
            if (selector.get(i) == Value.Signal.TRUE) {
                value |= 1 << i;
            }
        }
        return value;
    }

    // ---------------------------------------------------------------------------------------------
    // Arithmetic

    private static void mapExtendedPlexer(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final boolean priority = "Priority Encoder".equals(component.name());
        final var allowed = priority ? Set.of("facing", "select", "disabled")
                : Set.of("facing", "select_loc", "width", "group");
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final var facing = parseFacing(attrs.get("facing"), "east", component, context);
        final PlexerComponents.Definition definition;
        final String selectLoc;
        if (priority) {
            final int select = parseInt(attrs.get("select"), 3, 1, 5,
                    "select", component, context);
            final var disabled = attrs.getOrDefault("disabled", "0").trim().toLowerCase(Locale.ROOT);
            final boolean disabledZero;
            if (disabled.equals("0")) {
                disabledZero = true;
            } else if (disabled.equals("z")) {
                disabledZero = false;
            } else {
                throw new MappingException("Invalid disabled value '" + disabled + "' on '"
                        + component.name() + "' at " + component.location());
            }
            definition = PlexerComponents.create(component.name(), id, 1, select,
                    true, !disabledZero, disabledZero);
            selectLoc = "bl";
        } else {
            final int width = parseWidth(attrs.get("width"), 8, component, context);
            final int group = parseInt(attrs.get("group"), 1, 1, Value.MAX_WIDTH,
                    "group", component, context);
            definition = PlexerComponents.create(component.name(), id, width, group,
                    false, false, true);
            selectLoc = parseSelectLoc(attrs.get("select_loc"), component, context) ? "bl" : "tr";
        }
        addComponent(context, definition.node(), new ComponentInfo(id,
                priority ? Kind.PRIORITY_ENCODER : Kind.BIT_SELECTOR, "", "Plexers",
                component.name(), component.x(), component.y()));
        var inputIndex = 0;
        var outputIndex = 0;
        for (var i = 0; i < definition.ports().size(); i++) {
            final var port = definition.ports().get(i);
            final int portId = port.direction() == PlexerComponents.Direction.INPUT
                    ? inputIndex++ : outputIndex++;
            var offset = rotatePlexerOffset(facing, port.dx(), port.dy());
            if (!priority && "sel".equals(port.name())) {
                offset = new int[] {facing == Facing.WEST ? 10 : -10,
                        (facing == Facing.EAST || facing == Facing.NORTH) == (selectLoc.equals("bl"))
                                ? 10 : -10};
            }
            addPort(context, id, port.name(), port.direction() == PlexerComponents.Direction.INPUT,
                    component.x() + offset[0], component.y() + offset[1], port.width(), portId);
        }
    }

    private static int[] rotatePlexerOffset(Facing facing, int dx, int dy) {
        return switch (facing) {
            case WEST -> new int[] {-dx, -dy};
            case NORTH -> new int[] {dy, -dx};
            case SOUTH -> new int[] {dy, dx};
            case EAST -> new int[] {dx, dy};
        };
    }

    private static void mapRemainingArithmetic(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var allowed = new HashSet<String>(Set.of("width", "label", "labelfont"));
        switch (component.name()) {
            case "Multiplier", "Divider", "Exponentiator", "Comparator",
                    "Minimum and Maximum" -> allowed.add("mode");
            case "Shifter" -> allowed.add("shift");
            case "Bit Adder" -> allowed.add("inputs");
            case "Bit Finder" -> allowed.add("type");
            default -> {
            }
        }
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final int width = parseWidth(attrs.get("width"), 8, component, context);
        final String mode = optionText(attrs.get("mode"));
        final Integer inputs = attrs.get("inputs") == null ? null
                : parseInt(attrs.get("inputs"), 0, 1, 64, "inputs", component, context);
        final String shift = optionText(attrs.get("shift"));
        final String type = optionText(attrs.get("type"));
        final ArithmeticComponents.Definition definition;
        try {
            definition = ArithmeticComponents.create(component.name(), id, width, mode, inputs,
                    shift, type);
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid arithmetic configuration on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "': " + exception.getMessage(), exception);
        }
        addComponent(context, definition.node(), new ComponentInfo(id, Kind.ARITHMETIC,
                attrs.getOrDefault("label", ""), "Arithmetic", component.name(),
                component.x(), component.y()));
        var inputIndex = 0;
        var outputIndex = 0;
        for (var i = 0; i < definition.ports().size(); i++) {
            final var port = definition.ports().get(i);
            final int portId = port.input() ? inputIndex++ : outputIndex++;
            addPort(context, id, port.name(), port.input(),
                    component.x() + port.dx(), component.y() + port.dy(), port.width(), portId);
        }
    }

    private static String optionText(String raw) {
        if (raw == null) {
            return null;
        }
        final var trimmed = raw.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    // ---------------------------------------------------------------------------------------------
    // Memory

    private static final Set<String> COMMON_VISUAL_ATTRIBUTES =
            Set.of("facing", "label", "labelfont", "labelloc", "appearance");

    private static void mapFloatingPoint(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var allowed = Set.of("fpwidth", "value", "multiplymode", "mode", "type",
                "fpwidthin", "fpwidthout", "width", "label", "labelfont");
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final var definition = FloatingPointComponents.create(component.name(), id, attrs);
        addComponent(context, definition.node(), new ComponentInfo(id, Kind.FP_ARITHMETIC,
                attrs.getOrDefault("label", ""), "FPArithmetic", component.name(),
                component.x(), component.y()));
        var inputIndex = 0;
        var outputIndex = 0;
        for (var i = 0; i < definition.ports().size(); i++) {
            final var port = definition.ports().get(i);
            final int portId = port.input() ? inputIndex++ : outputIndex++;
            addPort(context, id, port.name(), port.input(),
                    component.x() + port.dx(), component.y() + port.dy(), port.width(), portId);
        }
    }

    private static void mapMemory(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var allowed = new HashSet<String>(COMMON_VISUAL_ATTRIBUTES);
        switch (component.name()) {
            case "D Flip-Flop", "T Flip-Flop", "J-K Flip-Flop", "S-R Flip-Flop" -> {
                allowed.addAll(Set.of("trigger", "startupunknown", "memstartunknown"));
            }
            case "Register" -> {
                allowed.addAll(Set.of("width", "trigger", "startupunknown",
                        "memstartunknown"));
            }
            case "Counter" -> {
                allowed.addAll(Set.of("width", "max", "ongoal", "trigger",
                        "startupunknown", "memstartunknown"));
            }
            case "Shift Register" -> {
                allowed.addAll(Set.of("width", "length", "parallel", "trigger",
                        "startupunknown", "memstartunknown"));
            }
            case "Random Generator" -> {
                allowed.addAll(Set.of("width", "seed", "trigger"));
            }
            case "RAM", "ROM", "Dual Port RAM" -> {
                allowed.addAll(Set.of("addrwidth", "datawidth", "trigger", "databus",
                        "enables", "byteenables", "asyncread", "readbehav", "clearpin",
                        "misaligned", "line", "contents", "hex", "init",
                        "startupunknown", "memstartunknown"));
            }
            default -> throw unsupported(context, component, "Memory");
        }
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final MemoryComponents.Definition definition;
        try {
            definition = MemoryComponents.create(component.name(), id,
                    new LinkedHashMap<String, String>(attrs));
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid Memory configuration on '" + component.name()
                    + "' at " + component.location() + " in circuit '" + context.circuit.name()
                    + "': " + exception.getMessage(), exception);
        }
        context.memoryDefinitions.put(id, definition);
        addComponent(context, definition.node(), new ComponentInfo(id, Kind.MEMORY,
                attrs.getOrDefault("label", ""), "Memory", component.name(),
                component.x(), component.y()));
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            if (port.direction() == MemoryComponents.Direction.INOUT) {
                final int inputIndex = node.inputs().indexOf(port.name());
                final int outputIndex = node.outputs().indexOf(port.name());
                if (inputIndex < 0 || outputIndex < 0) {
                    throw new MappingException("Memory component '" + component.name()
                            + "' has inconsistent INOUT port '" + port.name() + "' at "
                            + component.location() + " in circuit '"
                            + context.circuit.name() + "'");
                }
                addInoutPort(context, id, port.name(), px, py, port.width(),
                        inputIndex, outputIndex);
            } else {
                final boolean input = port.direction() == MemoryComponents.Direction.INPUT;
                final int portId = input ? node.inputs().indexOf(port.name())
                        : node.outputs().indexOf(port.name());
                if (portId < 0) {
                    throw new MappingException("Memory component '" + component.name()
                            + "' has missing port '" + port.name() + "' at "
                            + component.location() + " in circuit '"
                            + context.circuit.name() + "'");
                }
                addPort(context, id, port.name(), input, px, py, port.width(), portId);
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // I/O

    private static void mapIo(BuildContext context, String id, String lib, CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var allowed = new HashSet<String>(COMMON_VISUAL_ATTRIBUTES);
        final var normalized = normalizeIoName(component.name());
        switch (normalized) {
            case "button" -> allowed.add("press");
            case "dipswitch" -> allowed.addAll(Set.of("number", "resetbehavior", "positions"));
            case "joystick" -> allowed.add("bits");
            case "keyboard" -> allowed.addAll(Set.of("buflen", "trigger"));
            case "led" -> allowed.addAll(Set.of("active", "color"));
            case "ledbar" -> allowed.addAll(Set.of("inputtype", "matrixcols", "matrixrows",
                    "height", "persist", "selloc", "active", "color"));
            case "rgbled" -> allowed.addAll(Set.of("active", "color"));
            case "7segmentdisplay" -> allowed.addAll(Set.of("decimalpoint", "active", "input",
                    "busside", "color"));
            case "hexdigitdisplay" -> allowed.addAll(Set.of("decimalpoint", "color"));
            case "switch" -> allowed.add("width");
            case "buzzer" -> allowed.addAll(Set.of("selectloc", "vol_width", "freq_measure",
                    "waveform", "channel", "smooth_level", "smooth_width"));
            case "slider" -> allowed.addAll(Set.of("width", "direction"));
            case "twowayswitch" -> allowed.addAll(Set.of("width", "mode"));
            case "twopinled" -> allowed.addAll(Set.of("bipolar", "color"));
            default -> throw unsupported(context, component, lib);
        }
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final String library = "Input/Output-Extra".equals(lib)
                ? IoComponents.LIB_IO_EXTRA : IoComponents.LIB_IO;
        final IoComponents.Definition definition;
        try {
            definition = IoComponents.create(component.name(), id,
                    new LinkedHashMap<String, String>(attrs));
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid I/O configuration on '" + component.name()
                    + "' at " + component.location() + " in circuit '" + context.circuit.name()
                    + "': " + exception.getMessage(), exception);
        }
        context.ioDefinitions.put(id, definition);
        addComponent(context, definition.node(), new ComponentInfo(id, Kind.IO,
                attrs.getOrDefault("label", ""), library, component.name(),
                component.x(), component.y()));
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final boolean input = port.input();
            final int portId = input ? node.inputs().indexOf(port.name())
                    : node.outputs().indexOf(port.name());
            if (portId < 0) {
                throw new MappingException("I/O component '" + component.name()
                        + "' has missing port '" + port.name() + "' at "
                        + component.location() + " in circuit '" + context.circuit.name() + "'");
            }
            addPort(context, id, port.name(), input, component.x() + port.dx(),
                    component.y() + port.dy(), port.width(), portId);
        }
    }

    private static String normalizeIoName(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        final var key = builder.toString();
        return switch (key) {
            case "sevensegment", "sevensegmentdisplay", "7seg", "7segdisplay" ->
                    "7segmentdisplay";
            case "hexdigit", "hexdisplay" -> "hexdigitdisplay";
            case "rgb" -> "rgbled";
            case "2pinled", "twopin" -> "twopinled";
            default -> key;
        };
    }

    // ---------------------------------------------------------------------------------------------
    // TTL, BFH, advanced I/O and wiring state components

    private static final Set<String> TTL_ATTRIBUTES = Set.of(
            "vccgndports", "vccgnd", "vcc_gnd_ports", "showvccgnd",
            "startupunknown", "memstartunknown", "startunknown",
            "1rext", "rext1", "1cext", "cext1", "2rext", "rext2", "2cext", "cext2");

    private static final Set<String> ADVANCED_IO_IO_COMPONENTS = Set.of(
            "ledmatrix", "tty", "portio", "reptarlocalbus", "telnet", "realtimeclock",
            "matrixkeypad", "rgbvideo");
    private static final Set<String> ADVANCED_IO_EXTRA_COMPONENTS = Set.of(
            "pla", "digitaloscilloscope", "ne555");
    private static final Set<String> ADVANCED_IO_BFH_COMPONENTS = Set.of(
            "binarytobcd", "bcdtosevensegment");

    private static String alnumLower(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final char c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        return builder.toString();
    }

    private static String normalizeTtlName(String raw) {
        var text = raw.trim();
        if (text.length() > 3 && text.regionMatches(true, 0, "ttl", 0, 3)) {
            text = text.substring(3).trim();
        }
        final var colon = text.indexOf(':');
        if (colon > 0) {
            text = text.substring(0, colon).trim();
        }
        final var space = text.indexOf(' ');
        if (space > 0) {
            text = text.substring(0, space).trim();
        }
        final var upper = text.toUpperCase(Locale.ROOT);
        if (upper.matches("74(?:LS|HC|HCT|F|ALS|S)\\d+")) {
            text = upper.replaceFirst("^74(?:LS|HC|HCT|F|ALS|S)(\\d+)$", "74$1");
        }
        return text;
    }

    private static boolean isUnsupportedFactoryMessage(IllegalArgumentException exception,
            String prefix) {
        return exception.getMessage() != null && exception.getMessage().startsWith(prefix);
    }

    private static void mapTtl(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var allowed = new HashSet<String>(COMMON_VISUAL_ATTRIBUTES);
        allowed.addAll(TTL_ATTRIBUTES);
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final var ttlName = normalizeTtlName(component.name());
        TtlCombinationalComponents.Definition combinational = null;
        try {
            combinational = TtlCombinationalComponents.create(ttlName, id, attrs);
        } catch (IllegalArgumentException exception) {
            if (!isUnsupportedFactoryMessage(exception,
                    "Unsupported combinational TTL component")) {
                throw new MappingException("Invalid TTL configuration on '"
                        + component.name() + "' at " + component.location() + " in circuit '"
                        + context.circuit.name() + "': " + exception.getMessage(), exception);
            }
        }
        if (combinational != null) {
            context.ttlCombinationalDefinitions.put(id, combinational);
            addComponent(context, combinational.node(), new ComponentInfo(id,
                    Kind.TTL_COMBINATIONAL, attrs.getOrDefault("label", ""), "TTL",
                    component.name(), component.x(), component.y()));
            addTtlCombinationalPorts(context, id, component, combinational);
            return;
        }
        final TtlSequentialComponents.Definition sequential;
        try {
            sequential = TtlSequentialComponents.create(ttlName, id, attrs);
        } catch (IllegalArgumentException exception) {
            if (isUnsupportedFactoryMessage(exception,
                    "Unsupported TTL sequential component")) {
                throw unsupported(context, component, "TTL");
            }
            throw new MappingException("Invalid TTL configuration on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "': " + exception.getMessage(), exception);
        }
        context.ttlSequentialDefinitions.put(id, sequential);
        addComponent(context, sequential.node(), new ComponentInfo(id, Kind.TTL_SEQUENTIAL,
                attrs.getOrDefault("label", ""), "TTL", component.name(),
                component.x(), component.y()));
        addTtlSequentialPorts(context, id, component, sequential);
    }

    private static void addTtlCombinationalPorts(BuildContext context, String id,
            CircProject.Component component, TtlCombinationalComponents.Definition definition) {
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            switch (port.direction()) {
                case INPUT -> addPort(context, id, port.name(), true, px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"));
                case OUTPUT -> addPort(context, id, port.name(), false, px, py, port.width(),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
                case INOUT -> addInoutPort(context, id, port.name(), px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            }
        }
    }

    private static void addTtlSequentialPorts(BuildContext context, String id,
            CircProject.Component component, TtlSequentialComponents.Definition definition) {
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            switch (port.direction()) {
                case INPUT -> addPort(context, id, port.name(), true, px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"));
                case OUTPUT -> addPort(context, id, port.name(), false, px, py, port.width(),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
                case INOUT -> addInoutPort(context, id, port.name(), px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            }
        }
    }

    private static String canonicalAdvancedIoName(String raw) {
        final var key = alnumLower(raw);
        return switch (key) {
            case "binarytobcd", "bintobcd", "binarytobcdconverter",
                    "binarytobcdconversion" -> "binarytobcd";
            case "bcdtosevensegment", "bcdtosevensegmentdisplay",
                    "bcdto7segmentdecoder", "bcdto7segment", "bcdtosevenseg" ->
                    "bcdtosevensegment";
            case "ledmatrix", "dotmatrix" -> "ledmatrix";
            case "tty", "terminal" -> "tty";
            case "portio", "porti/o" -> "portio";
            case "reptarlocalbus", "reptarlb", "localbus" -> "reptarlocalbus";
            case "telnet" -> "telnet";
            case "realtimeclock", "rtc" -> "realtimeclock";
            case "matrixkeypad", "keypad" -> "matrixkeypad";
            case "rgbvideo", "video" -> "rgbvideo";
            case "pla", "plarom", "plaroman" -> "pla";
            case "digitaloscilloscope", "oscilloscope", "digitalscope" ->
                    "digitaloscilloscope";
            case "ne555", "555" -> "ne555";
            default -> null;
        };
    }

    private static boolean isAdvancedIoName(String name, String lib) {
        final var canonical = canonicalAdvancedIoName(name);
        if (canonical == null) {
            return false;
        }
        return switch (lib) {
            case "BFH-Praktika" -> ADVANCED_IO_BFH_COMPONENTS.contains(canonical);
            case "I/O" -> ADVANCED_IO_IO_COMPONENTS.contains(canonical);
            case "Input/Output-Extra" -> ADVANCED_IO_EXTRA_COMPONENTS.contains(canonical);
            default -> false;
        };
    }

    private static void mapAdvancedIo(BuildContext context, String id, String lib,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var canonical = canonicalAdvancedIoName(component.name());
        if (canonical == null || !isAdvancedIoName(component.name(), lib)) {
            throw unsupported(context, component, lib);
        }
        final var allowed = new HashSet<String>(COMMON_VISUAL_ATTRIBUTES);
        switch (canonical) {
            case "binarytobcd" -> allowed.addAll(Set.of("width", "binvalue"));
            case "bcdtosevensegment" -> {
            }
            case "ledmatrix" -> allowed.addAll(Set.of("inputtype", "matrixcols",
                    "matrixrows", "persist", "selectloc"));
            case "tty" -> allowed.addAll(Set.of("rows", "cols", "trigger", "edgetrigger",
                    "edge"));
            case "portio" -> allowed.addAll(Set.of("number", "direction"));
            case "reptarlocalbus" -> {
            }
            case "telnet" -> allowed.addAll(Set.of("port", "buflen", "telnetmode",
                    "trigger", "edgetrigger", "edge"));
            case "realtimeclock" -> allowed.addAll(Set.of("timetype", "porsize"));
            case "matrixkeypad" -> allowed.addAll(Set.of("mode", "size"));
            case "rgbvideo" -> allowed.addAll(Set.of("width", "height", "resolution",
                    "scale", "cursor", "reset", "color"));
            case "pla" -> allowed.addAll(Set.of("inputs", "outputs", "and", "select",
                    "selection", "contents"));
            case "digitaloscilloscope" -> allowed.addAll(Set.of("inputs", "nstate",
                    "frontlines", "showclock"));
            case "ne555" -> allowed.addAll(Set.of("mode", "r1", "c1"));
            default -> throw unsupported(context, component, lib);
        }
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final AdvancedIoComponents.Definition definition;
        try {
            definition = AdvancedIoComponents.create(component.name(), id, attrs);
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid I/O configuration on '" + component.name()
                    + "' at " + component.location() + " in circuit '" + context.circuit.name()
                    + "': " + exception.getMessage(), exception);
        }
        context.advancedIoDefinitions.put(id, definition);
        final var kind = "BFH-Praktika".equals(definition.library())
                ? Kind.BFH : Kind.ADVANCED_IO;
        addComponent(context, definition.node(), new ComponentInfo(id, kind,
                attrs.getOrDefault("label", ""), definition.library(), component.name(),
                component.x(), component.y()));
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final boolean input = port.input();
            final int portId = input
                    ? requirePortIndex(node.inputs(), port.name(), component, context, "input")
                    : requirePortIndex(node.outputs(), port.name(), component, context,
                            "output");
            addPort(context, id, port.name(), input, component.x() + port.dx(),
                    component.y() + port.dy(), port.width(), portId);
        }
    }

    private static String canonicalWiringStateName(String raw) {
        return switch (alnumLower(raw)) {
            case "clock" -> "clock";
            case "por", "poweronreset" -> "por";
            case "transistor" -> "transistor";
            case "transmissiongate" -> "transmissiongate";
            case "noconnect", "donotconnect", "donotconnectcomponent" -> "noconnect";
            default -> null;
        };
    }

    private static boolean isWiringStateName(String name) {
        return canonicalWiringStateName(name) != null;
    }

    private static void mapWiringState(BuildContext context, String id,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final var canonical = canonicalWiringStateName(component.name());
        if (canonical == null) {
            throw unsupported(context, component, "Wiring");
        }
        final var allowed = new HashSet<String>(COMMON_VISUAL_ATTRIBUTES);
        final Kind kind;
        switch (canonical) {
            case "clock" -> {
                allowed.addAll(Set.of("highduration", "high", "lowduration", "low",
                        "phaseoffset", "phase"));
                kind = Kind.CLOCK;
            }
            case "por" -> {
                allowed.addAll(Set.of("porsize", "portransition", "porhighduration",
                        "highduration"));
                kind = Kind.POR;
            }
            case "transistor" -> {
                allowed.addAll(Set.of("type", "width", "selloc"));
                kind = Kind.TRANSISTOR;
            }
            case "transmissiongate" -> {
                allowed.addAll(Set.of("width", "selloc"));
                kind = Kind.TRANSMISSION_GATE;
            }
            case "noconnect" -> {
                allowed.add("width");
                kind = Kind.NO_CONNECT;
            }
            default -> throw unsupported(context, component, "Wiring");
        }
        for (final var key : attrs.keySet()) {
            if (!allowed.contains(key)) {
                throw unknownAttribute(context, component, key);
            }
        }
        final WiringStateComponents.Definition definition;
        try {
            definition = WiringStateComponents.create(canonical, id, attrs);
        } catch (IllegalArgumentException exception) {
            throw new MappingException("Invalid Wiring configuration on '" + component.name()
                    + "' at " + component.location() + " in circuit '" + context.circuit.name()
                    + "': " + exception.getMessage(), exception);
        }
        context.wiringStateDefinitions.put(id, definition);
        addComponent(context, definition.node(), new ComponentInfo(id, kind,
                attrs.getOrDefault("label", ""), "Wiring", component.name(),
                component.x(), component.y()));
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            switch (port.direction()) {
                case INPUT -> addPort(context, id, port.name(), true, px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"));
                case OUTPUT -> addPort(context, id, port.name(), false, px, py, port.width(),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
                case BIDIRECTIONAL -> addInoutPort(context, id, port.name(), px, py,
                        port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            }
        }
    }

    private static int requirePortIndex(List<String> names, String portName,
            CircProject.Component component, BuildContext context, String direction) {
        final int index = names.indexOf(portName);
        if (index < 0) {
            throw new MappingException("Component '" + component.name()
                    + "' is missing " + direction + " port '" + portName + "' at "
                    + component.location() + " in circuit '" + context.circuit.name() + "'");
        }
        return index;
    }

    // ---------------------------------------------------------------------------------------------
    // SoC and HDL-IP / TCL components

    private static void mapSoc(BuildContext context, String id, String lib,
            CircProject.Component component) {
        final var attrs = lowerAttributes(component);
        final SocComponents.Definition definition;
        try {
            definition = SocComponents.create(component.name(), id,
                    new LinkedHashMap<String, String>(attrs));
        } catch (IllegalArgumentException exception) {
            if (isUnsupportedFactoryMessage(exception, "Unsupported SoC component")) {
                throw unsupported(context, component, lib);
            }
            throw new MappingException("Invalid SoC configuration on '" + component.name()
                    + "' at " + component.location() + " in circuit '" + context.circuit.name()
                    + "': " + exception.getMessage(), exception);
        }
        context.socDefinitions.put(id, definition);
        addComponent(context, definition.node(), new ComponentInfo(id, Kind.SOC,
                attrs.getOrDefault("label", ""), SocComponents.LIB_SOC, component.name(),
                component.x(), component.y()));
        addSocPorts(context, id, component, definition);
    }

    private static void addSocPorts(BuildContext context, String id,
            CircProject.Component component, SocComponents.Definition definition) {
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            if (port.isBidirectional()) {
                addInoutPort(context, id, port.name(), px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            } else if (port.isInput()) {
                addPort(context, id, port.name(), true, px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"));
            } else {
                addPort(context, id, port.name(), false, px, py, port.width(),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            }
        }
        addSocPortAliases(context, id, definition);
    }

    private static void addSocPortAliases(BuildContext context, String componentId,
            SocComponents.Definition definition) {
        final var canonical = definition.canonicalName();
        if (SocComponents.RV32IM.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "Reset", "reset");
            addSocPortAliases(context, componentId, definition, "Clock", "clock", "clk");
            for (final var port : definition.ports()) {
                final var name = port.name();
                if (name.startsWith("IRQ")) {
                    addSocPortAliases(context, componentId, definition, name,
                            "irq" + name.substring(3));
                }
            }
        } else if (SocComponents.NIOS2.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "clock", "clk");
            addSocPortAliases(context, componentId, definition, "dataa", "DATAA");
            addSocPortAliases(context, componentId, definition, "datab", "DATAB");
            addSocPortAliases(context, componentId, definition, "start", "START");
            addSocPortAliases(context, componentId, definition, "result", "RESULT");
            addSocPortAliases(context, componentId, definition, "done", "DONE");
            for (final var port : definition.ports()) {
                final var name = port.name();
                if (name.startsWith("IRQ")) {
                    addSocPortAliases(context, componentId, definition, name,
                            "irq" + name.substring(3));
                }
            }
        } else if (SocComponents.SOC_BUS.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "Reset", "reset");
        } else if (SocComponents.SOC_PIO.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "reset", "Reset");
            addSocPortAliases(context, componentId, definition, "irq", "IRQ");
            for (final var port : definition.ports()) {
                final var name = port.name();
                if (name.startsWith("in") && name.length() > 2
                        && isDecimalSuffix(name, 2)) {
                    final var bit = name.substring(2);
                    addSocPortAliases(context, componentId, definition, name,
                            "input" + bit, "inpin" + bit);
                } else if (name.startsWith("out") && name.length() > 3
                        && isDecimalSuffix(name, 3)) {
                    final var bit = name.substring(3);
                    addSocPortAliases(context, componentId, definition, name,
                            "output" + bit, "bidir" + bit, "pin" + bit);
                }
            }
        } else if (SocComponents.SOC_DMA.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "reset", "Reset");
            addSocPortAliases(context, componentId, definition, "clock", "Clock");
            addSocPortAliases(context, componentId, definition, "irq", "IRQ");
        } else if (SocComponents.SOC_JTAG_UART.equals(canonical)) {
            addSocPortAliases(context, componentId, definition, "clock", "clk");
            addSocPortAliases(context, componentId, definition, "reset", "Reset");
            addSocPortAliases(context, componentId, definition, "irq", "IRQ");
            addSocPortAliases(context, componentId, definition, "readEnable",
                    "keyboardReadEnable");
            addSocPortAliases(context, componentId, definition, "clearKeyboard", "clearKeyb");
            addSocPortAliases(context, componentId, definition, "available", "keybAvailable");
            addSocPortAliases(context, componentId, definition, "dataIn", "keybData");
            addSocPortAliases(context, componentId, definition, "dataOut", "ttyData");
            addSocPortAliases(context, componentId, definition, "write", "ttyWrite");
            addSocPortAliases(context, componentId, definition, "clearTty", "clearTTY");
        }
    }

    private static void addSocPortAliases(BuildContext context, String componentId,
            SocComponents.Definition definition, String primaryPortName, String... aliases) {
        if (definition.port(primaryPortName) == null) {
            return;
        }
        addPortAliases(context, componentId, primaryPortName, aliases);
    }

    private static boolean isDecimalSuffix(String text, int start) {
        for (var i = start; i < text.length(); i++) {
            final char c = text.charAt(i);
            if (c < '0' || c > '9') {
                return false;
            }
        }
        return start < text.length();
    }

    private static String canonicalHdlTclName(String raw, String lib) {
        final var key = alnumLower(raw);
        final String name = switch (key) {
            case "vhdlentity", "vhdlentitycomponent", "vhdentity", "vhdl",
                    "vhdlcomponent" -> HdlTclComponents.COMPONENT_VHDL_ENTITY;
            case "blif", "blifcomponent", "blifcircuit", "blifcircuitcomponent" ->
                    HdlTclComponents.COMPONENT_BLIF;
            case "tclconsolereds", "tclredsconsole", "tclreds", "redsconsole" ->
                    HdlTclComponents.COMPONENT_TCL_REDS;
            case "tclgeneric", "tclgenericcomponent" ->
                    HdlTclComponents.COMPONENT_TCL_GENERIC;
            default -> null;
        };
        if (name == null) {
            return null;
        }
        if ("HDL-IP".equals(lib)) {
            return HdlTclComponents.COMPONENT_VHDL_ENTITY.equals(name)
                    || HdlTclComponents.COMPONENT_BLIF.equals(name) ? name : null;
        }
        if ("TCL".equals(lib)) {
            return HdlTclComponents.COMPONENT_TCL_REDS.equals(name)
                    || HdlTclComponents.COMPONENT_TCL_GENERIC.equals(name) ? name : null;
        }
        return null;
    }

    private static void mapHdlTcl(BuildContext context, String id, String lib,
            CircProject.Component component) {
        final var canonical = canonicalHdlTclName(component.name(), lib);
        if (canonical == null) {
            throw unsupported(context, component, lib);
        }
        final var attrs = lowerAttributes(component);
        final HdlTclComponents.Definition definition;
        try {
            definition = HdlTclComponents.create(canonical, id,
                    new LinkedHashMap<String, String>(attrs));
        } catch (IllegalArgumentException exception) {
            if (isUnsupportedFactoryMessage(exception, "Unsupported HDL/TCL component")) {
                throw unsupported(context, component, lib);
            }
            throw new MappingException("Invalid " + lib + " configuration on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "': " + exception.getMessage(), exception);
        }
        context.hdlTclDefinitions.put(id, definition);
        final Kind kind = HdlTclComponents.LIB_HDL_IP.equals(definition.library())
                ? Kind.HDL_IP : Kind.TCL;
        addComponent(context, definition.node(), new ComponentInfo(id, kind,
                attrs.getOrDefault("label", ""), definition.library(), component.name(),
                component.x(), component.y()));
        addHdlTclPorts(context, id, component, definition);
    }

    private static void addHdlTclPorts(BuildContext context, String id,
            CircProject.Component component, HdlTclComponents.Definition definition) {
        final var node = definition.node();
        for (final var port : definition.ports()) {
            final int px = component.x() + port.dx();
            final int py = component.y() + port.dy();
            switch (port.directionKind()) {
                case INPUT -> addPort(context, id, port.name(), true, px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"));
                case OUTPUT -> addPort(context, id, port.name(), false, px, py, port.width(),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
                case INOUT -> addInoutPort(context, id, port.name(), px, py, port.width(),
                        requirePortIndex(node.inputs(), port.name(), component, context, "input"),
                        requirePortIndex(node.outputs(), port.name(), component, context,
                                "output"));
            }
            final var lower = port.name().toLowerCase(Locale.ROOT);
            if (!lower.equals(port.name())) {
                addPortAliases(context, id, port.name(), lower);
            }
        }
    }

    private static void mapArithmetic(BuildContext context, String id,
            CircProject.Component component, boolean adder) {
        final var attrs = lowerAttributes(component);
        for (final var key : attrs.keySet()) {
            switch (key) {
                case "width", "label", "labelfont" -> {
                }
                default -> throw unknownAttribute(context, component, key);
            }
        }
        final var width = parseWidth(attrs.get("width"), 8, component, context);
        final var inName = adder ? "cin" : "bin";
        final var outName = adder ? "cout" : "bout";
        final var inputNames = List.of("in0", "in1", inName);
        final var outputNames = List.of("out", outName);
        final var node = new ComponentNode(id, inputNames, outputNames, inputs -> {
            final var a = scaleToWidth(inputs.get("in0"), width);
            final var b = scaleToWidth(inputs.get("in1"), width);
            final var carryIn = inputs.get(inName);
            if (adder) {
                var cIn = carryIn == null ? Value.FALSE : carryIn;
                if (isSingleBit(cIn, Value.Signal.UNKNOWN)) {
                    cIn = Value.FALSE;
                }
                final var sum = addWithCarry(width, a, b, cIn);
                return Map.of("out", sum[0], outName, sum[1]);
            }
            var bIn = carryIn == null ? Value.FALSE : carryIn;
            if (isSingleBit(bIn, Value.Signal.UNKNOWN)) {
                bIn = Value.FALSE;
            }
            final var sum = addWithCarry(width, a, b.not(), bIn.not());
            return Map.of("out", sum[0], outName, sum[1].not());
        });
        addComponent(context, node, new ComponentInfo(id, adder ? Kind.ADDER : Kind.SUBTRACTOR,
                attrs.getOrDefault("label", ""), "Arithmetic", component.name(),
                component.x(), component.y()));
        addPort(context, id, "in0", true, component.x() - 40, component.y() - 10, width, 0);
        addPort(context, id, "in1", true, component.x() - 40, component.y() + 10, width, 1);
        addPort(context, id, inName, true, component.x() - 20, component.y() - 20, 1, 2);
        addPort(context, id, "out", false, component.x(), component.y(), width, 0);
        addPort(context, id, outName, false, component.x() - 20, component.y() + 20, 1, 1);
    }

    /** Mirrors Adder.computeSum: returns {sum(width), carryOut(1 bit)}. */
    private static Value[] addWithCarry(int width, Value a, Value b, Value carryIn) {
        var carry = narrowBit(carryIn);
        final var bits = new Value.Signal[width];
        for (var i = 0; i < width; i++) {
            if (carry == Value.Signal.ERROR) {
                bits[i] = Value.Signal.ERROR;
            } else if (carry == Value.Signal.UNKNOWN) {
                bits[i] = Value.Signal.UNKNOWN;
            } else {
                final var ab = a.get(i);
                final var bb = b.get(i);
                if (ab == Value.Signal.ERROR || bb == Value.Signal.ERROR) {
                    bits[i] = Value.Signal.ERROR;
                    carry = Value.Signal.ERROR;
                } else if (ab == Value.Signal.UNKNOWN || bb == Value.Signal.UNKNOWN) {
                    bits[i] = Value.Signal.UNKNOWN;
                    carry = Value.Signal.UNKNOWN;
                } else {
                    final var sum = (ab == Value.Signal.TRUE ? 1 : 0)
                            + (bb == Value.Signal.TRUE ? 1 : 0)
                            + (carry == Value.Signal.TRUE ? 1 : 0);
                    bits[i] = (sum & 1) == 1 ? Value.Signal.TRUE : Value.Signal.FALSE;
                    carry = sum >= 2 ? Value.Signal.TRUE : Value.Signal.FALSE;
                }
            }
        }
        var sumValue = Value.known(width, 0L);
        for (var i = 0; i < width; i++) {
            sumValue = sumValue.set(i, bits[i]);
        }
        return new Value[] {sumValue, valueOfSignal(carry)};
    }

    private static Value.Signal narrowBit(Value value) {
        if (value == null) {
            return Value.Signal.FALSE;
        }
        return value.width() > 0 ? value.get(0) : Value.Signal.FALSE;
    }

    private static Value valueOfSignal(Value.Signal signal) {
        return switch (signal) {
            case TRUE -> Value.TRUE;
            case FALSE -> Value.FALSE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Net construction

    private static MappingResult buildNetsAndResult(BuildContext context) {
        final var wires = context.circuit.wires();
        final var portList = context.ports;
        final var wireCount = wires.size();
        final var portCount = portList.size();
        final var dsu = new Dsu(wireCount + portCount);

        // Collinear overlaps (including touching endpoints) connect wires.
        for (var i = 0; i < wireCount; i++) {
            final var a = wires.get(i);
            for (var j = i + 1; j < wireCount; j++) {
                final var b = wires.get(j);
                if (collinearOverlap(a, b)) {
                    dsu.union(i, j);
                }
            }
        }
        // Wire endpoints touching the interior/body of another wire (T junctions, shared ends).
        for (var i = 0; i < wireCount; i++) {
            final var wire = wires.get(i);
            for (var j = 0; j < wireCount; j++) {
                if (i == j) {
                    continue;
                }
                final var other = wires.get(j);
                if (containsPoint(other, wire.from().x(), wire.from().y())
                        || containsPoint(other, wire.to().x(), wire.to().y())) {
                    dsu.union(i, j);
                }
            }
        }
        // Ports connect to any wire passing through their coordinate.
        for (var p = 0; p < portCount; p++) {
            final var port = portList.get(p);
            for (var w = 0; w < wireCount; w++) {
                if (containsPoint(wires.get(w), port.x, port.y)) {
                    dsu.union(wireCount + p, w);
                }
            }
        }
        // Ports at the same coordinate connect to each other.
        for (var p = 0; p < portCount; p++) {
            final var a = portList.get(p);
            for (var q = p + 1; q < portCount; q++) {
                final var b = portList.get(q);
                if (a.x == b.x && a.y == b.y) {
                    dsu.union(wireCount + p, wireCount + q);
                }
            }
        }
        // Tunnels with the same non-empty trimmed label are one net, even without wires.
        final var tunnelGroups = new LinkedHashMap<String, List<Integer>>();
        for (var p = 0; p < portCount; p++) {
            final var port = portList.get(p);
            if (port.tunnelLabel != null && !port.tunnelLabel.isEmpty()) {
                tunnelGroups.computeIfAbsent(port.tunnelLabel, ignored -> new ArrayList<>())
                        .add(p);
            }
        }
        for (final var entry : tunnelGroups.entrySet()) {
            final var indices = entry.getValue();
            final var firstPort = portList.get(indices.get(0));
            for (var i = 1; i < indices.size(); i++) {
                final var other = portList.get(indices.get(i));
                if (other.fixedWidth != firstPort.fixedWidth) {
                    throw new MappingException("Tunnel label '" + entry.getKey()
                            + "' has inconsistent widths " + firstPort.fixedWidth + " and "
                            + other.fixedWidth + " in circuit '" + context.circuit.name() + "'");
                }
                dsu.union(wireCount + indices.get(0), wireCount + indices.get(i));
            }
        }

        // Collect groups keyed by root.
        final var groupWires = new LinkedHashMap<Integer, List<Integer>>();
        final var groupPorts = new LinkedHashMap<Integer, List<Integer>>();
        final var groupAnchor = new HashMap<Integer, int[]>();
        for (var i = 0; i < wireCount; i++) {
            final var root = dsu.find(i);
            groupWires.computeIfAbsent(root, k -> new ArrayList<>()).add(i);
            final var wire = wires.get(i);
            updateAnchor(groupAnchor, root, Math.min(wire.from().x(), wire.to().x()),
                    Math.min(wire.from().y(), wire.to().y()));
        }
        for (var p = 0; p < portCount; p++) {
            final var root = dsu.find(wireCount + p);
            groupPorts.computeIfAbsent(root, k -> new ArrayList<>()).add(p);
            final var port = portList.get(p);
            updateAnchor(groupAnchor, root, port.x, port.y);
        }

        final var roots = new LinkedHashSet<Integer>();
        roots.addAll(groupWires.keySet());
        roots.addAll(groupPorts.keySet());
        final var sortedRoots = new ArrayList<>(roots);
        sortedRoots.sort(Comparator
                .comparingInt((Integer root) -> groupAnchor.get(root)[1])
                .thenComparingInt(root -> groupAnchor.get(root)[0]));

        final var rootWidths = new HashMap<Integer, Integer>();
        for (final var root : sortedRoots) {
            var rootWidth = 1;
            for (final var portIndex : groupPorts.getOrDefault(root, List.of())) {
                final var port = portList.get(portIndex);
                if (port.fixedWidth > rootWidth) {
                    rootWidth = port.fixedWidth;
                }
            }
            if (rootWidth > Value.MAX_WIDTH) {
                throw new MappingException(
                        "Net width exceeds " + Value.MAX_WIDTH + ": " + rootWidth);
            }
            rootWidths.put(root, rootWidth);
        }
        orientSplitters(context, dsu, wireCount, portList, rootWidths);

        final var nets = new ArrayList<Net>(sortedRoots.size());
        final var portNetIds = new int[portCount];
        for (var netId = 0; netId < sortedRoots.size(); netId++) {
            final var root = sortedRoots.get(netId);
            final var wireIndices = groupWires.getOrDefault(root, List.of());
            final var portIndices = groupPorts.getOrDefault(root, List.of());

            final var points = new TreeSet<PointKey>();
            for (final var wireIndex : wireIndices) {
                final var wire = wires.get(wireIndex);
                points.add(new PointKey(wire.from().x(), wire.from().y()));
                points.add(new PointKey(wire.to().x(), wire.to().y()));
            }
            for (final var portIndex : portIndices) {
                final var port = portList.get(portIndex);
                points.add(new PointKey(port.x, port.y));
            }
            final var netPoints = new ArrayList<Net.Point>(points.size());
            for (final var point : points) {
                netPoints.add(new Net.Point(point.x, point.y));
            }

            int width = 1;
            for (final var portIndex : portIndices) {
                final var port = portList.get(portIndex);
                if (port.fixedWidth > width) {
                    width = port.fixedWidth;
                }
            }
            if (width > Value.MAX_WIDTH) {
                throw new MappingException("Net width exceeds " + Value.MAX_WIDTH + ": " + width);
            }

            final var drivers = new ArrayList<Net.Endpoint>();
            final var sinks = new ArrayList<Net.Endpoint>();
            RawPort firstPull = null;
            var pullSignal = Value.Signal.UNKNOWN;
            for (final var portIndex : portIndices) {
                final var port = portList.get(portIndex);
                portNetIds[portIndex] = netId;
                if (port.passive) {
                    continue;
                }
                if (port.bidirectional) {
                    final var info = context.splitters.get(port.componentId);
                    final var sinkEndpoint = new Net.Endpoint(port.componentId, port.portId);
                    final var driverEndpoint =
                            new Net.Endpoint(port.componentId, port.outputPortId);
                    if (info != null && port.portId < info.endNeedsInput.length) {
                        if (info.endNeedsInput[port.portId]) {
                            sinks.add(sinkEndpoint);
                        }
                        if (info.endNeedsOutput[port.portId]) {
                            drivers.add(driverEndpoint);
                        }
                    } else {
                        sinks.add(sinkEndpoint);
                        drivers.add(driverEndpoint);
                    }
                } else if (port.input) {
                    sinks.add(new Net.Endpoint(port.componentId, port.portId));
                } else {
                    drivers.add(new Net.Endpoint(port.componentId, port.portId));
                }
                if (port.pull) {
                    final var state = context.pullStates.get(port.componentId);
                    if (state != null) {
                        pullSignal = WiringComponents.combinePullSignals(
                                pullSignal, state.signal());
                    }
                    if (firstPull == null) {
                        firstPull = port;
                    }
                }
            }
            if (firstPull != null) {
                drivers.add(new Net.Endpoint(firstPull.componentId, firstPull.portId));
                final var state = context.pullStates.get(firstPull.componentId);
                if (state != null) {
                    state.setSignal(pullSignal);
                }
            }
            nets.add(new Net(netId, width, netPoints, drivers, sinks));
        }

        final var placements = new ArrayList<PortPlacement>(portCount);
        for (var p = 0; p < portCount; p++) {
            final var port = portList.get(p);
            final var netId = portNetIds[p];
            final var net = nets.get(netId);
            final var effectiveWidth = port.fixedWidth > 0 ? port.fixedWidth : net.width();
            placements.add(new PortPlacement(port.componentId, port.portName, port.input,
                    port.x, port.y, effectiveWidth, netId));
        }
        return new MappingResult(nets, context.components, context.infos, placements,
                context.portAliases, context.inputPins, context.readableHeights,
                context.memoryDefinitions, context.ioDefinitions,
                context.ttlCombinationalDefinitions, context.ttlSequentialDefinitions,
                context.advancedIoDefinitions, context.wiringStateDefinitions,
                context.socDefinitions, context.hdlTclDefinitions);
    }

    private static long bitNodeKey(int root, int bit) {
        return ((long) root << 8) | (bit & 0xFF);
    }

    /**
     * Determines signal flow through splitter bit links so each splitter end only becomes a
     * sink and/or driver when it actually needs that direction. This mirrors wires passing
     * signals through splitters without creating algebraic feedback loops between the splitter's
     * own ends.
     */
    private static void orientSplitters(BuildContext context, Dsu dsu, int wireCount,
            List<RawPort> portList, Map<Integer, Integer> rootWidths) {
        if (context.splitters.isEmpty()) {
            return;
        }
        final var endRoots = new HashMap<String, int[]>();
        for (var p = 0; p < portList.size(); p++) {
            final var port = portList.get(p);
            if (!port.bidirectional) {
                continue;
            }
            final var info = context.splitters.get(port.componentId);
            if (info == null || port.portId < 0 || port.portId > info.fanout) {
                continue;
            }
            endRoots.computeIfAbsent(port.componentId, ignored -> new int[info.fanout + 1])
                    [port.portId] = dsu.find(wireCount + p);
        }

        final var edges = new ArrayList<SplitterBitEdge>();
        final var adjacency = new HashMap<Long, List<Integer>>();
        for (final var entry : context.splitters.entrySet()) {
            final var info = entry.getValue();
            final var roots = endRoots.get(entry.getKey());
            if (roots == null) {
                continue;
            }
            for (var bit = 0; bit < info.incomingWidth; bit++) {
                final var end = info.bitEnd[bit];
                if (end <= 0) {
                    continue;
                }
                final var combinedNode = bitNodeKey(roots[0], bit);
                final var branchNode = bitNodeKey(roots[end], info.bitThread[bit]);
                if (combinedNode == branchNode) {
                    continue;
                }
                final var edge = new SplitterBitEdge(info, bit, combinedNode, branchNode);
                final var index = edges.size();
                edges.add(edge);
                adjacency.computeIfAbsent(combinedNode, ignored -> new ArrayList<>())
                        .add(index);
                adjacency.computeIfAbsent(branchNode, ignored -> new ArrayList<>())
                        .add(index);
            }
        }
        if (edges.isEmpty()) {
            computeSplitterEndNeeds(context);
            return;
        }

        final var regularSources = new HashSet<Long>();
        final var pullSources = new HashSet<Long>();
        for (var p = 0; p < portList.size(); p++) {
            final var port = portList.get(p);
            if (port.passive || port.bidirectional) {
                continue;
            }
            final var root = dsu.find(wireCount + p);
            final var rootWidth = rootWidths.getOrDefault(root, 1);
            if (port.pull) {
                for (var bit = 0; bit < rootWidth; bit++) {
                    pullSources.add(bitNodeKey(root, bit));
                }
            } else if (!port.input) {
                final var drivenWidth = port.fixedWidth > 0 ? port.fixedWidth : rootWidth;
                for (var bit = 0; bit < rootWidth && bit < drivenWidth; bit++) {
                    regularSources.add(bitNodeKey(root, bit));
                }
            }
        }

        final var discovered = new HashSet<Long>();
        for (final var start : adjacency.keySet()) {
            if (!discovered.add(start)) {
                continue;
            }
            final var componentNodes = new ArrayList<Long>();
            final var componentEdges = new HashSet<Integer>();
            final var queue = new ArrayDeque<Long>();
            queue.add(start);
            while (!queue.isEmpty()) {
                final var node = queue.poll();
                componentNodes.add(node);
                for (final var edgeIndex : adjacency.getOrDefault(node, List.of())) {
                    componentEdges.add(edgeIndex);
                    final var edge = edges.get(edgeIndex);
                    final long other = edge.combinedNode == node ? edge.branchNode
                            : edge.combinedNode;
                    if (discovered.add(other)) {
                        queue.add(other);
                    }
                }
            }
            Long rootSource = null;
            int sourceCount = 0;
            for (final var node : componentNodes) {
                if (regularSources.contains(node)) {
                    sourceCount++;
                    if (rootSource == null || node < rootSource) {
                        rootSource = node;
                    }
                }
            }
            if (rootSource == null) {
                for (final var node : componentNodes) {
                    if (pullSources.contains(node)) {
                        sourceCount++;
                        if (rootSource == null || node < rootSource) {
                            rootSource = node;
                        }
                    }
                }
            }
            if (rootSource == null) {
                continue;
            }
            if (sourceCount > 1) {
                // Multiple drivers on the same bit thread must merge across every splitter
                // end (a splitter is just wiring), so allow flow in both directions and
                // let net resolution report the conflict on both sides.
                for (final int edgeIndex : componentEdges) {
                    final var edge = edges.get(edgeIndex);
                    edge.info.bitDirections[edge.bitIndex] = 3;
                }
                continue;
            }
            final var reached = new HashSet<Long>();
            final var orientedEdges = new HashSet<Integer>();
            final var bfs = new ArrayDeque<Long>();
            reached.add(rootSource);
            bfs.add(rootSource);
            while (!bfs.isEmpty()) {
                final var node = bfs.poll();
                for (final var edgeIndex : adjacency.getOrDefault(node, List.of())) {
                    if (!orientedEdges.add(edgeIndex)) {
                        continue;
                    }
                    final var edge = edges.get(edgeIndex);
                    final long other;
                    final int direction;
                    if (edge.combinedNode == node) {
                        other = edge.branchNode;
                        direction = 1;
                    } else if (edge.branchNode == node) {
                        other = edge.combinedNode;
                        direction = 2;
                    } else {
                        continue;
                    }
                    edge.info.bitDirections[edge.bitIndex] = direction;
                    if (reached.add(other)) {
                        bfs.add(other);
                    }
                }
            }
        }
        computeSplitterEndNeeds(context);
    }

    private static void computeSplitterEndNeeds(BuildContext context) {
        for (final var info : context.splitters.values()) {
            for (var bit = 0; bit < info.incomingWidth; bit++) {
                final var direction = info.bitDirections[bit];
                if (direction == 0) {
                    continue;
                }
                final var end = info.bitEnd[bit];
                if (end <= 0) {
                    continue;
                }
                if ((direction & 1) != 0) {
                    info.endNeedsInput[0] = true;
                    info.endNeedsOutput[end] = true;
                }
                if ((direction & 2) != 0) {
                    info.endNeedsInput[end] = true;
                    info.endNeedsOutput[0] = true;
                }
            }
        }
    }

    private record PointKey(int x, int y) implements Comparable<PointKey> {
        @Override
        public int compareTo(PointKey other) {
            final var byY = Integer.compare(y, other.y);
            return byY != 0 ? byY : Integer.compare(x, other.x);
        }
    }

    private static void updateAnchor(Map<Integer, int[]> anchors, int root, int x, int y) {
        final var anchor = anchors.get(root);
        if (anchor == null) {
            anchors.put(root, new int[] {x, y});
        } else if (x < anchor[0] || (x == anchor[0] && y < anchor[1])) {
            anchor[0] = x;
            anchor[1] = y;
        }
    }

    private static boolean collinearOverlap(CircProject.Wire a, CircProject.Wire b) {
        if (a.horizontal() && b.horizontal()) {
            if (a.from().y() != b.from().y()) {
                return false;
            }
            final var a0 = Math.min(a.from().x(), a.to().x());
            final var a1 = Math.max(a.from().x(), a.to().x());
            final var b0 = Math.min(b.from().x(), b.to().x());
            final var b1 = Math.max(b.from().x(), b.to().x());
            return a0 <= b1 && b0 <= a1;
        }
        if (a.vertical() && b.vertical()) {
            if (a.from().x() != b.from().x()) {
                return false;
            }
            final var a0 = Math.min(a.from().y(), a.to().y());
            final var a1 = Math.max(a.from().y(), a.to().y());
            final var b0 = Math.min(b.from().y(), b.to().y());
            final var b1 = Math.max(b.from().y(), b.to().y());
            return a0 <= b1 && b0 <= a1;
        }
        return false;
    }

    private static boolean containsPoint(CircProject.Wire wire, int x, int y) {
        if (wire.horizontal()) {
            if (y != wire.from().y()) {
                return false;
            }
            final var min = Math.min(wire.from().x(), wire.to().x());
            final var max = Math.max(wire.from().x(), wire.to().x());
            return x >= min && x <= max;
        }
        if (wire.vertical()) {
            if (x != wire.from().x()) {
                return false;
            }
            final var min = Math.min(wire.from().y(), wire.to().y());
            final var max = Math.max(wire.from().y(), wire.to().y());
            return y >= min && y <= max;
        }
        return x == wire.from().x() && y == wire.from().y();
    }

    private static final class Dsu {
        private final int[] parent;
        private final int[] rank;

        Dsu(int size) {
            parent = new int[size];
            rank = new int[size];
            for (var i = 0; i < size; i++) {
                parent[i] = i;
            }
        }

        int find(int value) {
            var root = value;
            while (parent[root] != root) {
                root = parent[root];
            }
            var current = value;
            while (parent[current] != current) {
                final var next = parent[current];
                parent[current] = root;
                current = next;
            }
            return root;
        }

        void union(int a, int b) {
            final var ra = find(a);
            final var rb = find(b);
            if (ra == rb) {
                return;
            }
            if (rank[ra] < rank[rb]) {
                parent[ra] = rb;
            } else if (rank[ra] > rank[rb]) {
                parent[rb] = ra;
            } else {
                parent[rb] = ra;
                rank[ra]++;
            }
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Attribute and geometry helpers

    private enum Facing {
        EAST, WEST, NORTH, SOUTH
    }

    private static Facing parseFacing(String raw, String defaultRaw, CircProject.Component component,
            BuildContext context) {
        final var value = raw == null ? defaultRaw : raw.trim().toLowerCase(Locale.ROOT);
        return switch (value) {
            case "east" -> Facing.EAST;
            case "west" -> Facing.WEST;
            case "north" -> Facing.NORTH;
            case "south" -> Facing.SOUTH;
            default -> throw new MappingException("Invalid facing '" + raw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'");
        };
    }

    /** Mirrors Location.translate(Direction, dist) (right == 0) for a point (x, y). */
    private static int[] translate(Facing facing, int x, int y, int dist) {
        return switch (facing) {
            case EAST -> new int[] {x + dist, y};
            case WEST -> new int[] {x - dist, y};
            case SOUTH -> new int[] {x, y + dist};
            case NORTH -> new int[] {x, y - dist};
        };
    }

    private static int[] translate(Facing facing, int x, int y, int dist, int right) {
        return switch (facing) {
            case EAST -> new int[] {x + dist, y + right};
            case WEST -> new int[] {x - dist, y - right};
            case SOUTH -> new int[] {x - right, y + dist};
            case NORTH -> new int[] {x + right, y - dist};
        };
    }

    private static Map<String, String> lowerAttributes(CircProject.Component component) {
        final var result = new LinkedHashMap<String, String>();
        for (final var entry : component.attributes().entrySet()) {
            result.put(entry.getKey().toLowerCase(Locale.ROOT), entry.getValue());
        }
        return result;
    }

    private static MappingException unknownAttribute(BuildContext context,
            CircProject.Component component, String attribute) {
        return new MappingException("Unsupported attribute '" + attribute + "' on component '"
                + component.name() + "' at " + component.location() + " in circuit '"
                + context.circuit.name() + "'");
    }

    private static int parseWidth(String raw, int defaultValue, CircProject.Component component,
            BuildContext context) {
        return parseInt(raw, defaultValue, 1, Value.MAX_WIDTH, "width", component, context);
    }

    private static int parseInt(String raw, int defaultValue, int min, int max, String name,
            CircProject.Component component, BuildContext context) {
        if (raw == null) {
            return defaultValue;
        }
        final int value;
        try {
            value = Integer.parseInt(raw.trim());
        } catch (NumberFormatException exception) {
            throw new MappingException("Invalid " + name + " '" + raw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'", exception);
        }
        if (value < min || value > max) {
            throw new MappingException("Invalid " + name + " " + value + " (expected " + min
                    + ".." + max + ") on '" + component.name() + "' at " + component.location()
                    + " in circuit '" + context.circuit.name() + "'");
        }
        return value;
    }

    private static int parseSelectBits(String raw, CircProject.Component component,
            BuildContext context) {
        return parseInt(raw, 1, 1, 8, "select", component, context);
    }

    private static int parseSize(String raw, int defaultValue, int[] sizes, String[] labels,
            CircProject.Component component, BuildContext context) {
        if (raw == null) {
            return defaultValue;
        }
        final var trimmed = raw.trim().toLowerCase(Locale.ROOT);
        try {
            final var numeric = Integer.parseInt(trimmed);
            for (final var size : sizes) {
                if (size == numeric) {
                    return numeric;
                }
            }
        } catch (NumberFormatException ignored) {
            // fall through to textual names
        }
        for (var i = 0; i < labels.length && i < sizes.length; i++) {
            if (labels[i].equals(trimmed)) {
                return sizes[i];
            }
        }
        throw new MappingException("Invalid size '" + raw + "' on '" + component.name()
                + "' at " + component.location() + " in circuit '" + context.circuit.name() + "'");
    }

    private static boolean parseSelectLoc(String raw, CircProject.Component component,
            BuildContext context) {
        if (raw == null) {
            return true; // bottom-left is the upstream default ("bl")
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "bl" -> true;
            case "tr" -> false;
            default -> throw new MappingException("Invalid selloc '" + raw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'");
        };
    }

    private static boolean parseDisabled(String raw, CircProject.Component component,
            BuildContext context) {
        if (raw == null) {
            return false; // "0" is the upstream default
        }
        return switch (raw.trim().toLowerCase(Locale.ROOT)) {
            case "0" -> false;
            case "z" -> true;
            default -> throw new MappingException("Invalid disabled value '" + raw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'");
        };
    }

    private static boolean parseBoolean(String raw, String name, CircProject.Component component,
            BuildContext context) {
        if (raw == null) {
            return false;
        }
        final var value = raw.trim().toLowerCase(Locale.ROOT);
        if (value.equals("true")) {
            return true;
        }
        if (value.equals("false")) {
            return false;
        }
        throw new MappingException("Invalid boolean for " + name + " '" + raw + "' on '"
                + component.name() + "' at " + component.location() + " in circuit '"
                + context.circuit.name() + "'");
    }

    private static void requireOutput01(String raw, CircProject.Component component,
            BuildContext context) {
        if (raw == null || raw.trim().equals("01")) {
            return;
        }
        throw new MappingException("Unsupported gate output mode '" + raw + "' on '"
                + component.name() + "' at " + component.location() + " in circuit '"
                + context.circuit.name() + "' (only 01 is supported)");
    }

    private static long parseHexLong(String raw, String name, CircProject.Component component,
            BuildContext context) {
        try {
            var text = raw.trim().toLowerCase(Locale.ROOT);
            var negative = false;
            if (text.startsWith("-") || text.startsWith("+")) {
                negative = text.startsWith("-");
                text = text.substring(1);
            }
            final var radix = text.startsWith("0x") ? 16
                    : text.startsWith("0b") ? 2
                    : (text.startsWith("0") && text.length() > 1) ? 8 : 10;
            if (radix == 16) {
                text = text.substring(2);
            } else if (radix == 2) {
                text = text.substring(2);
            } else if (radix == 8 && text.length() > 1) {
                text = text.substring(1);
            }
            if (text.isEmpty()) {
                throw new NumberFormatException("empty number");
            }
            var parsed = new BigInteger(text, radix);
            if (negative) {
                parsed = parsed.negate();
            }
            return parsed.longValue();
        } catch (RuntimeException exception) {
            throw new MappingException("Invalid " + name + " '" + raw + "' on '"
                    + component.name() + "' at " + component.location() + " in circuit '"
                    + context.circuit.name() + "'", exception);
        }
    }

    private static void addComponent(BuildContext context, ComponentNode node, ComponentInfo info) {
        context.components.add(node);
        context.infos.put(node.id(), info);
    }

    private static void addPort(BuildContext context, String componentId, String portName,
            boolean input, int x, int y, int fixedWidth, int portId) {
        context.ports.add(new RawPort(componentId, portName, input, x, y, fixedWidth, portId,
                false, false, false, null));
    }

    private static void addBidirectionalPort(BuildContext context, String componentId,
            String portName, int x, int y, int fixedWidth, int portId) {
        context.ports.add(new RawPort(componentId, portName, false, x, y, fixedWidth, portId,
                true, false, false, null));
    }

    private static void addInoutPort(BuildContext context, String componentId, String portName,
            int x, int y, int fixedWidth, int inputPortId, int outputPortId) {
        context.ports.add(new RawPort(componentId, portName, false, x, y, fixedWidth,
                inputPortId, outputPortId, true, false, false, null));
    }

    private static void addPassivePort(BuildContext context, String componentId,
            String portName, int x, int y, int fixedWidth, int portId, String tunnelLabel) {
        context.ports.add(new RawPort(componentId, portName, true, x, y, fixedWidth, portId,
                false, true, false, tunnelLabel));
    }

    private static void addPullPort(BuildContext context, String componentId,
            String portName, int x, int y, int portId) {
        context.ports.add(new RawPort(componentId, portName, true, x, y, 0, portId,
                false, false, true, null));
    }

    private static void addPortAliases(BuildContext context, String componentId,
            String primaryPortName, String... aliases) {
        final var primaryKey = portKey(componentId, primaryPortName);
        for (final var alias : aliases) {
            if (alias == null || alias.equals(primaryPortName)) {
                continue;
            }
            context.portAliases.putIfAbsent(portKey(componentId, alias), primaryKey);
        }
    }

    private static String portKey(String componentId, String portName) {
        return componentId + "\u0000" + portName;
    }

    private static boolean hasSignal(Value value, Value.Signal signal) {
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == signal) {
                return true;
            }
        }
        return false;
    }

    private static boolean isSingleBit(Value value, Value.Signal signal) {
        return value != null && value.width() >= 1 && value.get(0) == signal
                && (value.width() == 1 || allBits(value, signal));
    }

    private static boolean allBits(Value value, Value.Signal signal) {
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) != signal) {
                return false;
            }
        }
        return true;
    }

    private static Value fitToWidth(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        if (value.width() < width) {
            return value.extendWidth(width, Value.Signal.FALSE);
        }
        var result = Value.known(width, 0L);
        for (var i = 0; i < width; i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    /** Keeps low bits and pads missing high bits with unknown (like StandardComponents.lowBits). */
    private static Value scaleToWidth(Value value, int width) {
        if (value == null) {
            return Value.unknown(width);
        }
        if (value.width() == width) {
            return value;
        }
        var result = Value.unknown(width);
        for (var i = 0; i < width && i < value.width(); i++) {
            result = result.set(i, value.get(i));
        }
        return result;
    }

    private static boolean versionAtMost(String source, int major, int minor, int patch) {
        if (source == null || source.isBlank()) {
            return false;
        }
        final var match = java.util.regex.Pattern
                .compile("(\\d+)(?:\\.(\\d+))?(?:\\.(\\d+))?")
                .matcher(source.trim());
        if (!match.find()) {
            return false;
        }
        final int actualMajor = Integer.parseInt(match.group(1));
        final int actualMinor = match.group(2) == null ? 0 : Integer.parseInt(match.group(2));
        final int actualPatch = match.group(3) == null ? 0 : Integer.parseInt(match.group(3));
        if (actualMajor != major) {
            return actualMajor < major;
        }
        if (actualMinor != minor) {
            return actualMinor < minor;
        }
        return actualPatch <= patch;
    }
}
