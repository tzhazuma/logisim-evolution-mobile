package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/**
 * {@link ComponentNode} factories and exact port definitions for the Plexers library's
 * {@code Priority Encoder} and {@code BitSelector}, following upstream
 * {@code com.cburch.logisim.std.plexers.PriorityEncoder} and
 * {@code com.cburch.logisim.std.plexers.BitSelector}.
 *
 * <p>Port offsets are the upstream offsets for the default orientation ({@code east}).
 * {@code BitSelector} also uses the upstream default {@code select_loc} value
 * ({@code bottom-left}). The mapper is responsible for applying any facing / select-location
 * geometry transform.
 *
 * <p>{@link Definition#ports()} lists every port exactly once in upstream port-index order. The
 * port names match {@link ComponentNode#inputs()} and {@link ComponentNode#outputs()}.
 *
 * <ul>
 *   <li>{@code Priority Encoder}: inputs {@code in0..inN-1} (1 bit) and {@code en} (1 bit);
 *       outputs {@code out} ({@code selectWidth} bits), {@code en_out} (1 bit) and {@code gs}
 *       (1 bit), where {@code N = 1 << selectWidth}. Upstream port order is {@code in0..inN-1},
 *       {@code out}, {@code en}, {@code en_out}, {@code gs}.
 *   <li>{@code BitSelector}: inputs {@code in} ({@code width} bits) and {@code sel} (derived
 *       selector width); output {@code out} ({@code groupWidth} bits). Upstream port order is
 *       {@code out}, {@code in}, {@code sel}.
 * </ul>
 */
public final class PlexerComponents {

    public static final String PRIORITY_ENCODER = "Priority Encoder";
    public static final String BIT_SELECTOR = "BitSelector";

    /** Smallest upstream {@code select} width of a Priority Encoder. */
    public static final int MIN_PRIORITY_SELECT_WIDTH = 1;
    /** Largest upstream {@code select} width of a Priority Encoder. */
    public static final int MAX_PRIORITY_SELECT_WIDTH = 5;

    /** Port signal direction. */
    public enum Direction {
        INPUT,
        OUTPUT
    }

    /** One component port and its canonical (east-facing) offset from the component origin. */
    public record Port(String name, Direction direction, int width, int dx, int dy) {
        public Port {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            Objects.requireNonNull(direction, "direction must not be null");
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "port width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
            }
        }
    }

    /** The simulated node and its complete port definition. */
    public record Definition(ComponentNode node, List<Port> ports) {
        public Definition {
            Objects.requireNonNull(node, "node must not be null");
            ports = List.copyOf(Objects.requireNonNull(ports, "ports must not be null"));
        }
    }

    private PlexerComponents() {
    }

    /**
     * Creates a Priority Encoder or BitSelector definition.
     *
     * <p>For {@code Priority Encoder}, {@code width} must be 1 because the upstream component has
     * no data-width attribute, {@code selectWidth} is the upstream {@code select} attribute
     * (1..5), {@code enable} must be true because the enable pins are always present,
     * {@code disabledZero} selects zero (true) or floating/unknown (false) output when disabled,
     * and {@code tristate} must equal {@code !disabledZero}. With floating disabled outputs the
     * upstream component reports three-state drivers.
     *
     * <p>For {@code BitSelector}, {@code width} is the upstream {@code width} attribute (1..64),
     * {@code selectWidth} is the upstream {@code group} attribute width (1..64); the selector
     * port width is derived from those two values exactly as upstream does. BitSelector has no
     * enable, tristate or disabled attribute, so {@code enable} and {@code tristate} must be
     * false and {@code disabledZero} must be true.
     *
     * @param componentName {@code "Priority Encoder"}, {@code "PriorityEncoder"},
     *     {@code "BitSelector"} or {@code "Bit Selector"}
     * @throws IllegalArgumentException for an unknown component name or any unsupported
     *     configuration
     */
    public static Definition create(String componentName, String id, int width, int selectWidth,
            boolean enable, boolean tristate, boolean disabledZero) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        return switch (componentName) {
            case PRIORITY_ENCODER, "PriorityEncoder" -> {
                if (width != 1) {
                    throw new IllegalArgumentException(
                            "Priority Encoder has no width attribute; width must be 1: " + width);
                }
                if (!enable) {
                    throw new IllegalArgumentException(
                            "Priority Encoder always has enable pins; enable must be true");
                }
                if (tristate != !disabledZero) {
                    throw new IllegalArgumentException(
                            "Priority Encoder disabled mode conflict: tristate must be "
                                    + "!disabledZero (tristate=" + tristate
                                    + ", disabledZero=" + disabledZero + ")");
                }
                yield priorityEncoder(id, selectWidth, disabledZero);
            }
            case BIT_SELECTOR, "Bit Selector" -> {
                if (enable) {
                    throw new IllegalArgumentException(
                            "BitSelector has no enable attribute; enable must be false");
                }
                if (tristate) {
                    throw new IllegalArgumentException(
                            "BitSelector has no tristate attribute; tristate must be false");
                }
                if (!disabledZero) {
                    throw new IllegalArgumentException(
                            "BitSelector has no disabled attribute; disabledZero must be true");
                }
                yield bitSelector(id, width, selectWidth);
            }
            default -> throw new IllegalArgumentException(
                    "Unsupported Plexer component: '" + componentName + "'");
        };
    }

    /**
     * A Priority Encoder with the given upstream {@code select} width and disabled mode.
     *
     * <p>The highest-indexed input equal to {@code TRUE} wins. The enable input enables the
     * component unless it is exactly {@code FALSE}; {@code UNKNOWN} and {@code ERROR} therefore
     * count as enabled, matching upstream. When enabled with no {@code TRUE} input, {@code out}
     * is all-unknown, {@code en_out} is {@code TRUE} and {@code gs} is {@code FALSE}. When
     * disabled, {@code out} is all-zero if {@code disabledZero} is true and all-unknown
     * otherwise, with {@code en_out} and {@code gs} both {@code FALSE}.
     *
     * @throws IllegalArgumentException if {@code selectWidth} is outside 1..5
     */
    public static Definition priorityEncoder(String id, int selectWidth, boolean disabledZero) {
        if (selectWidth < MIN_PRIORITY_SELECT_WIDTH
                || selectWidth > MAX_PRIORITY_SELECT_WIDTH) {
            throw new IllegalArgumentException(
                    "Priority Encoder selectWidth must be between "
                            + MIN_PRIORITY_SELECT_WIDTH + " and " + MAX_PRIORITY_SELECT_WIDTH
                            + ": " + selectWidth);
        }
        final var inputCount = 1 << selectWidth;
        final var inputNames = new ArrayList<String>(inputCount + 1);
        for (var i = 0; i < inputCount; i++) {
            inputNames.add("in" + i);
        }
        inputNames.add("en");
        final var inputPorts = List.copyOf(inputNames);

        final var node = new ComponentNode(id, inputPorts,
                List.of("out", "en_out", "gs"), inputs -> {
                    final var enValue = inputs.get("en");
                    final var enBit = enValue == null || enValue.width() == 0
                            ? Value.Signal.UNKNOWN
                            : enValue.get(0);
                    final var enabled = enBit != Value.Signal.FALSE;

                    var outIndex = -1;
                    if (enabled) {
                        for (var i = inputCount - 1; i >= 0; i--) {
                            final var value = inputs.get("in" + i);
                            if (value != null && value.width() > 0
                                    && value.get(0) == Value.Signal.TRUE) {
                                outIndex = i;
                                break;
                            }
                        }
                    }

                    final Value out;
                    final Value enOut;
                    final Value groupSignal;
                    if (outIndex < 0) {
                        if (enabled) {
                            out = Value.unknown(selectWidth);
                            enOut = Value.TRUE;
                        } else {
                            out = disabledZero
                                    ? Value.known(selectWidth, 0L)
                                    : Value.unknown(selectWidth);
                            enOut = Value.FALSE;
                        }
                        groupSignal = Value.FALSE;
                    } else {
                        out = Value.known(selectWidth, outIndex);
                        enOut = Value.FALSE;
                        groupSignal = Value.TRUE;
                    }
                    return java.util.Map.of(
                            "out", out,
                            "en_out", enOut,
                            "gs", groupSignal);
                });

        final var ports = new ArrayList<Port>(inputCount + 4);
        final var y0 = -5 * inputCount + 10;
        for (var i = 0; i < inputCount; i++) {
            ports.add(new Port("in" + i, Direction.INPUT, 1, -40, y0 + 10 * i));
        }
        ports.add(new Port("out", Direction.OUTPUT, selectWidth, 0, 0));
        ports.add(new Port("en", Direction.INPUT, 1, -20, 5 * inputCount + 10));
        ports.add(new Port("en_out", Direction.OUTPUT, 1, -20, -5 * inputCount));
        ports.add(new Port("gs", Direction.OUTPUT, 1, 0, 10));
        return new Definition(node, ports);
    }

    /**
     * A BitSelector selecting {@code groupWidth} bits starting at {@code sel * groupWidth}.
     *
     * <p>The selector input width is derived as upstream does: with
     * {@code groups = ceil(width / groupWidth)} the selector has at least one bit and enough bits
     * to index {@code groups} groups. A selector containing any unknown or error bit yields an
     * all-unknown output. A selector that shifts past the data yields all-zero output. Selected
     * bits keep their four-state values; bits beyond the data width are {@code FALSE}.
     *
     * @param width upstream data {@code width} attribute (1..64)
     * @param groupWidth upstream {@code group} attribute width (1..64)
     */
    public static Definition bitSelector(String id, int width, int groupWidth) {
        checkWidth(width, "width");
        checkWidth(groupWidth, "selectWidth (group width)");
        final var selectBits = bitSelectorSelectWidth(width, groupWidth);

        final var node = new ComponentNode(id, List.of("in", "sel"), List.of("out"), inputs -> {
            final var data = lowBits(inputs.get("in"), width);
            final var select = lowBits(inputs.get("sel"), selectBits);
            final Value out;
            if (!select.isFullyDefined()) {
                out = Value.unknown(groupWidth);
            } else {
                long selector = 0L;
                for (var i = 0; i < selectBits; i++) {
                    if (select.get(i) == Value.Signal.TRUE) {
                        selector |= 1L << i;
                    }
                }
                final var shift = selector * groupWidth;
                if (shift >= width) {
                    out = Value.known(groupWidth, 0L);
                } else {
                    var result = Value.known(groupWidth, 0L);
                    for (var i = 0; i < groupWidth; i++) {
                        final var position = shift + i;
                        final var signal = position >= width
                                ? Value.Signal.FALSE
                                : data.get((int) position);
                        result = result.set(i, signal);
                    }
                    out = result;
                }
            }
            return java.util.Map.of("out", out);
        });

        final var ports = List.of(
                new Port("out", Direction.OUTPUT, groupWidth, 0, 0),
                new Port("in", Direction.INPUT, width, -30, 0),
                new Port("sel", Direction.INPUT, selectBits, -10, 10));
        return new Definition(node, ports);
    }

    /** Returns the upstream derived selector bit width of a BitSelector. */
    public static int bitSelectorSelectWidth(int width, int groupWidth) {
        checkWidth(width, "width");
        checkWidth(groupWidth, "selectWidth (group width)");
        var groups = (width + groupWidth - 1) / groupWidth - 1;
        var selectBits = 1;
        if (groups > 0) {
            while (groups != 1) {
                groups >>= 1;
                selectBits++;
            }
        }
        return selectBits;
    }

    private static Value lowBits(Value value, int width) {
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

    private static void checkWidth(int width, String name) {
        if (width < 1 || width > Value.MAX_WIDTH) {
            throw new IllegalArgumentException(
                    name + " must be between 1 and " + Value.MAX_WIDTH + ": " + width);
        }
    }
}
