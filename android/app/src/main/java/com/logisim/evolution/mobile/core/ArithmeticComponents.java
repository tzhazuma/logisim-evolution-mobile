package com.logisim.evolution.mobile.core;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Factories and port geometry for the remaining upstream {@code std.arith} components.
 *
 * <p>Port names and offsets mirror the upstream Logisim-evolution factories. Inputs are listed
 * before outputs in {@link Definition#ports()}, in the same order as {@link ComponentNode}'s
 * input and output lists. The {@code width} argument is the upstream {@code StdAttr.WIDTH}
 * attribute; derived widths (Shifter distance, Bit Adder output, Bit Finder index) are computed
 * from it.
 *
 * <p>The three-argument {@code create} uses the upstream constructor defaults: Multiplier,
 * Divider, Exponentiator and Minimum and Maximum are unsigned; Comparator is signed (two's
 * complement); Shifter is logical left; Bit Adder has one input; Bit Finder searches for the
 * lowest {@code 1}. The seven-argument overload accepts the non-default mode attributes.
 */
public final class ArithmeticComponents {

    /** A port definition with its upstream offset from the component origin. */
    public record Port(String name, boolean input, int width, int dx, int dy) {

        public Port {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("port name must not be blank");
            }
            if (width < 1 || width > Value.MAX_WIDTH) {
                throw new IllegalArgumentException(
                        "port width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
            }
        }

        public boolean output() {
            return !input;
        }
    }

    /** A component node together with the port geometry needed by the circuit mapper. */
    public record Definition(ComponentNode node, List<Port> ports) {

        public Definition {
            Objects.requireNonNull(node, "node must not be null");
            if (ports == null) {
                throw new IllegalArgumentException("ports must not be null");
            }
            ports = List.copyOf(ports);
            final var inputNames = new ArrayList<String>();
            final var outputNames = new ArrayList<String>();
            for (final var port : ports) {
                Objects.requireNonNull(port, "ports must not contain null");
                if (port.input()) {
                    inputNames.add(port.name());
                } else {
                    outputNames.add(port.name());
                }
            }
            if (!inputNames.equals(node.inputs()) || !outputNames.equals(node.outputs())) {
                throw new IllegalArgumentException(
                        "ports do not match node inputs/outputs: " + ports);
            }
        }
    }

    private ArithmeticComponents() {
    }

    /**
     * Creates one of the eleven remaining Arithmetic components.
     *
     * @param componentName upstream component name, e.g. {@code "Multiplier"}
     * @param id stable component id
     * @param width upstream data width, between 1 and {@link Value#MAX_WIDTH}
     * @throws IllegalArgumentException for an unknown component name or invalid width
     */
    public static Definition create(String componentName, String id, int width) {
        return create(componentName, id, width, null, null, null, null);
    }

    /**
     * Creates one of the eleven remaining Arithmetic components with optional upstream
     * attributes. A {@code null} option selects the upstream default for that component.
     *
     * @param mode Multiplier: {@code unsigned}, {@code twosComplement}, {@code signedUnsigned};
     *     Divider, Exponentiator, Minimum and Maximum, Comparator: {@code unsigned},
     *     {@code twosComplement}
     * @param inputs Bit Adder input count, 1 through 64
     * @param shift Shifter type: {@code ll}, {@code lr}, {@code ar}, {@code rl}, {@code rr}
     * @param type Bit Finder type: {@code low1}, {@code high1}, {@code low0}, {@code high0}
     */
    public static Definition create(String componentName, String id, int width,
            String mode, Integer inputs, String shift, String type) {
        if (componentName == null) {
            throw new IllegalArgumentException("componentName must not be null");
        }
        checkWidth(width);
        return switch (componentName) {
            case "Multiplier" -> multiplier(id, width,
                    option(componentName, mode, "unsigned",
                            "unsigned", "twosComplement", "signedUnsigned"));
            case "Divider" -> divider(id, width,
                    option(componentName, mode, "unsigned", "unsigned", "twosComplement"));
            case "Negator" -> negator(id, width);
            case "Exponentiator" -> exponentiator(id, width,
                    option(componentName, mode, "unsigned", "unsigned", "twosComplement"));
            case "Square Root" -> squareRoot(id, width);
            case "Absolute" -> absolute(id, width);
            case "Comparator" -> comparator(id, width,
                    option(componentName, mode, "twosComplement", "unsigned", "twosComplement"));
            case "Minimum and Maximum" -> minMax(id, width,
                    option(componentName, mode, "unsigned", "unsigned", "twosComplement"));
            case "Shifter" -> shifter(id, width,
                    option(componentName, shift, "ll", "ll", "lr", "ar", "rl", "rr"));
            case "Bit Adder" -> bitAdder(id, width, bitAdderInputs(inputs));
            case "Bit Finder" -> bitFinder(id, width,
                    option(componentName, type, "low1", "low1", "high1", "low0", "high0"));
            default -> throw new IllegalArgumentException(
                    "Unknown Arithmetic component: " + componentName
                            + " (supported: Multiplier, Divider, Negator, Exponentiator,"
                            + " Square Root, Absolute, Comparator, Minimum and Maximum,"
                            + " Shifter, Bit Adder, Bit Finder)");
        };
    }

    // ---------------------------------------------------------------------------------------------
    // Components

    private static Definition multiplier(String id, int width, String mode) {
        final var unsignedA = mode.equals("unsigned");
        final var unsignedB = !mode.equals("twosComplement");
        final var node = new ComponentNode(id, List.of("in0", "in1", "cin"),
                List.of("out", "cout"), inputs -> {
                    final var a = fitToWidth(inputs.get("in0"), width);
                    final var b = fitToWidth(inputs.get("in1"), width);
                    var c = inputs.get("cin");
                    if (c == null || c.width() == 0 || allUnknown(c)) {
                        c = Value.known(width, 0L);
                    } else {
                        c = fitToWidth(c, width);
                    }
                    final var outs = multiply(width, a, b, c, unsignedA, unsignedB);
                    return Map.of("out", outs[0], "cout", outs[1]);
                });
        return new Definition(node, List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                in("cin", width, -20, -20),
                out("out", width, 0, 0),
                out("cout", width, -20, 20)));
    }

    private static Definition divider(String id, int width, String mode) {
        final var unsigned = mode.equals("unsigned");
        final var node = new ComponentNode(id, List.of("in0", "in1", "upper"),
                List.of("out", "rem"), inputs -> {
                    final var a = fitToWidth(inputs.get("in0"), width);
                    final var b = fitToWidth(inputs.get("in1"), width);
                    final var rawUpper = inputs.get("upper");
                    final var hasUpper = rawUpper != null && rawUpper.width() > 0
                            && !allUnknown(rawUpper);
                    final var upper = hasUpper
                            ? fitToWidth(rawUpper, width)
                            : Value.known(width, 0L);
                    final var outs = divide(width, a, b, upper, hasUpper, unsigned);
                    return Map.of("out", outs[0], "rem", outs[1]);
                });
        return new Definition(node, List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                in("upper", width, -20, -20),
                out("out", width, 0, 0),
                out("rem", width, -20, 20)));
    }

    private static Definition negator(String id, int width) {
        final var node = new ComponentNode(id, List.of("in"), List.of("out"), inputs -> {
            final var value = fitToWidth(inputs.get("in"), width);
            final Value result;
            if (value.isFullyDefined()) {
                result = Value.known(width, -unsignedLong(value));
            } else {
                result = negateFourState(value);
            }
            return Map.of("out", result);
        });
        return new Definition(node, List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0)));
    }

    private static Definition exponentiator(String id, int width, String mode) {
        final var unsigned = mode.equals("unsigned");
        final var node = new ComponentNode(id, List.of("base", "exp"),
                List.of("out", "upper"), inputs -> {
                    final var a = fitToWidth(inputs.get("base"), width);
                    final var b = fitToWidth(inputs.get("exp"), width);
                    final var outs = power(width, a, b, unsigned);
                    return Map.of("out", outs[0], "upper", outs[1]);
                });
        return new Definition(node, List.of(
                in("base", width, -40, -10),
                in("exp", width, -40, 10),
                out("out", width, 0, 0),
                out("upper", width, -20, 20)));
    }

    private static Definition squareRoot(String id, int width) {
        final var node = new ComponentNode(id, List.of("in", "upper"),
                List.of("out", "rem"), inputs -> {
                    final var a = fitToWidth(inputs.get("in"), width);
                    final var rawUpper = inputs.get("upper");
                    final var upper = rawUpper == null || rawUpper.width() == 0
                            || allUnknown(rawUpper)
                            ? Value.known(width, 0L)
                            : fitToWidth(rawUpper, width);
                    final var outs = squareRootResult(width, a, upper);
                    return Map.of("out", outs[0], "rem", outs[1]);
                });
        return new Definition(node, List.of(
                in("in", width, -40, 0),
                in("upper", width, -20, -20),
                out("out", width, 0, 0),
                out("rem", width, -20, 20)));
    }

    private static Definition absolute(String id, int width) {
        final var node = new ComponentNode(id, List.of("in"),
                List.of("out", "overflow"), inputs -> {
                    final var value = fitToWidth(inputs.get("in"), width);
                    final Value out;
                    final Value overflow;
                    if (value.isFullyDefined()) {
                        final var signed = toBigInteger(value, false);
                        final var magnitude = signed.abs();
                        out = Value.known(width, magnitude.longValue());
                        overflow = out.get(width - 1) == Value.Signal.TRUE
                                ? Value.TRUE : Value.FALSE;
                    } else {
                        out = absoluteFourState(value);
                        overflow = Value.ERROR;
                    }
                    return Map.of("out", out, "overflow", overflow);
                });
        return new Definition(node, List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0),
                out("overflow", 1, -20, 20)));
    }

    private static Definition comparator(String id, int width, String mode) {
        final var signed = mode.equals("twosComplement");
        final var node = new ComponentNode(id, List.of("in0", "in1"),
                List.of("gt", "eq", "lt"), inputs -> {
                    final var a = fitToWidth(inputs.get("in0"), width);
                    final var b = fitToWidth(inputs.get("in1"), width);
                    var gt = Value.Signal.FALSE;
                    var eq = Value.Signal.TRUE;
                    var lt = Value.Signal.FALSE;
                    for (var pos = width - 1; pos >= 0; pos--) {
                        var ab = a.get(pos);
                        var bb = b.get(pos);
                        if (signed && pos == width - 1 && ab != bb) {
                            final var swap = ab;
                            ab = bb;
                            bb = swap;
                        }
                        if (ab == Value.Signal.ERROR || bb == Value.Signal.ERROR) {
                            gt = Value.Signal.ERROR;
                            eq = Value.Signal.ERROR;
                            lt = Value.Signal.ERROR;
                            break;
                        }
                        if (ab == Value.Signal.UNKNOWN || bb == Value.Signal.UNKNOWN) {
                            gt = Value.Signal.UNKNOWN;
                            eq = Value.Signal.UNKNOWN;
                            lt = Value.Signal.UNKNOWN;
                            break;
                        }
                        if (ab != bb) {
                            eq = Value.Signal.FALSE;
                            if (ab == Value.Signal.TRUE) {
                                gt = Value.Signal.TRUE;
                            } else {
                                lt = Value.Signal.TRUE;
                            }
                            break;
                        }
                    }
                    return Map.of("gt", bit(gt), "eq", bit(eq), "lt", bit(lt));
                });
        return new Definition(node, List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("gt", 1, 0, -10),
                out("eq", 1, 0, 0),
                out("lt", 1, 0, 10)));
    }

    private static Definition minMax(String id, int width, String mode) {
        final var unsigned = mode.equals("unsigned");
        final var node = new ComponentNode(id, List.of("in0", "in1"),
                List.of("min", "max"), inputs -> {
                    final var a = fitToWidth(inputs.get("in0"), width);
                    final var b = fitToWidth(inputs.get("in1"), width);
                    if (!a.isFullyDefined() || !b.isFullyDefined()) {
                        return Map.of("min", Value.error(width), "max", Value.error(width));
                    }
                    final var av = unsigned ? unsignedLong(a) : signedLong(a);
                    final var bv = unsigned ? unsignedLong(b) : signedLong(b);
                    final var aLess = unsigned
                            ? Long.compareUnsigned(av, bv) < 0
                            : av < bv;
                    final var min = aLess ? av : bv;
                    final var max = aLess ? bv : av;
                    return Map.of(
                            "min", Value.known(width, min),
                            "max", Value.known(width, max));
                });
        return new Definition(node, List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("min", width, 0, -10),
                out("max", width, 0, 10)));
    }

    private static Definition shifter(String id, int width, String shiftMode) {
        final var shiftWidth = shiftInputWidth(width);
        final var node = new ComponentNode(id, List.of("in0", "in1"), List.of("out"),
                inputs -> {
                    final var vx = inputs.get("in0");
                    final var vd = inputs.get("in1");
                    final Value result;
                    if (vd == null || !vd.isFullyDefined() || vx == null
                            || vx.width() != width) {
                        result = Value.error(width);
                    } else {
                        final var d = (int) unsignedLong(vd);
                        if (d == 0) {
                            result = vx;
                        } else if (vx.isFullyDefined()) {
                            result = shiftKnown(vx, width, d, shiftMode);
                        } else {
                            result = shiftFourState(vx, width, d, shiftMode);
                        }
                    }
                    return Map.of("out", result);
                });
        return new Definition(node, List.of(
                in("in0", width, -40, -10),
                in("in1", shiftWidth, -40, 10),
                out("out", width, 0, 0)));
    }

    private static Definition bitAdder(String id, int width, int inputCount) {
        final var outputWidth = bitAdderOutputWidth(width, inputCount);
        final var inputNames = new ArrayList<String>(inputCount);
        for (var i = 0; i < inputCount; i++) {
            inputNames.add("in" + i);
        }
        final var node = new ComponentNode(id, inputNames, List.of("out"), inputs -> {
            var minCount = 0;
            var maxCount = 0;
            for (final var name : inputNames) {
                final var value = fitToWidth(inputs.get(name), width);
                for (var i = 0; i < width; i++) {
                    final var signal = value.get(i);
                    if (signal == Value.Signal.TRUE) {
                        minCount++;
                    }
                    if (signal != Value.Signal.FALSE) {
                        maxCount++;
                    }
                }
            }
            var unknownMask = 0;
            for (var i = minCount + 1; i <= maxCount; i++) {
                unknownMask |= (minCount ^ i);
            }
            final var signals = new Value.Signal[outputWidth];
            for (var i = 0; i < outputWidth; i++) {
                if (((unknownMask >>> i) & 1) != 0) {
                    signals[i] = Value.Signal.ERROR;
                } else if (((minCount >>> i) & 1) != 0) {
                    signals[i] = Value.Signal.TRUE;
                } else {
                    signals[i] = Value.Signal.FALSE;
                }
            }
            return Map.of("out", valueOf(signals));
        });

        final var ports = new ArrayList<Port>(inputCount + 1);
        final int y;
        final int dy;
        switch (inputCount) {
            case 1 -> {
                y = 0;
                dy = 10;
            }
            case 2 -> {
                y = -10;
                dy = 20;
            }
            case 3 -> {
                y = -10;
                dy = 10;
            }
            default -> {
                y = ((inputCount - 1) / 2) * -10;
                dy = 10;
            }
        }
        for (var i = 0; i < inputCount; i++) {
            ports.add(in(inputNames.get(i), width, -40, y + i * dy));
        }
        ports.add(out("out", outputWidth, 0, 0));
        return new Definition(node, ports);
    }

    private static Definition bitFinder(String id, int width, String type) {
        final var outputWidth = bitFinderOutputWidth(width);
        final var node = new ComponentNode(id, List.of("in"),
                List.of("present", "index"), inputs -> {
                    final var value = fitToWidth(inputs.get("in"), width);
                    final var high = type.equals("high1") || type.equals("high0");
                    final var want = type.equals("low1") || type.equals("high1")
                            ? Value.Signal.TRUE : Value.Signal.FALSE;
                    final var skip = want == Value.Signal.TRUE
                            ? Value.Signal.FALSE : Value.Signal.TRUE;
                    var i = high ? width - 1 : 0;
                    final var step = high ? -1 : 1;
                    while (i >= 0 && i < width && value.get(i) == skip) {
                        i += step;
                    }
                    final Value present;
                    final Value index;
                    if (i < 0 || i >= width) {
                        present = Value.FALSE;
                        index = Value.known(outputWidth, 0L);
                    } else if (value.get(i) == want) {
                        present = Value.TRUE;
                        index = Value.known(outputWidth, i);
                    } else {
                        present = Value.ERROR;
                        index = Value.error(outputWidth);
                    }
                    return Map.of("present", present, "index", index);
                });
        return new Definition(node, List.of(
                in("in", width, -40, 0),
                out("present", 1, -20, 20),
                out("index", outputWidth, 0, 0)));
    }

    // ---------------------------------------------------------------------------------------------
    // Arithmetic semantics

    private static Value[] multiply(int width, Value a, Value b, Value c,
            boolean unsignedA, boolean unsignedB) {
        if (a.isFullyDefined() && b.isFullyDefined() && c.isFullyDefined()) {
            final var aa = toBigInteger(a, unsignedA);
            final var bb = toBigInteger(b, unsignedB);
            final var cc = toBigInteger(c, unsignedA && unsignedB);
            final var product = aa.multiply(bb).add(cc);
            return new Value[] {
                    Value.known(width, product.longValue()),
                    Value.known(width, product.shiftRight(width).longValue())
            };
        }
        final var known = Math.min(Math.min(firstNotKnown(a), firstNotKnown(b)),
                firstNotKnown(c));
        final var error = Math.min(Math.min(firstError(a), firstError(b)), firstError(c));
        final var product = toBigInteger(a, unsignedA).multiply(toBigInteger(b, unsignedB))
                .add(toBigInteger(c, unsignedA && unsignedB));
        final var low = new Value.Signal[width];
        for (var i = 0; i < width; i++) {
            if (i < known) {
                low[i] = product.testBit(i) ? Value.Signal.TRUE : Value.Signal.FALSE;
            } else if (i < error) {
                low[i] = Value.Signal.UNKNOWN;
            } else {
                low[i] = Value.Signal.ERROR;
            }
        }
        final var high = error < width ? Value.error(width) : Value.unknown(width);
        return new Value[] {valueOf(low), high};
    }

    private static Value[] divide(int width, Value a, Value b, Value upper,
            boolean hasUpper, boolean unsigned) {
        if (a.isFullyDefined() && b.isFullyDefined() && upper.isFullyDefined()) {
            final var aa = toBigInteger(a, unsigned);
            final var bb = toBigInteger(b, unsigned);
            final var den = bb.signum() == 0 ? BigInteger.ONE : bb;
            final BigInteger num;
            if (hasUpper) {
                if (unsigned) {
                    num = toBigInteger(upper, true).shiftLeft(width).or(unsignedValue(a));
                } else {
                    num = toBigInteger(upper, false).shiftLeft(width).add(unsignedValue(a));
                }
            } else {
                num = aa;
            }
            final var result = num.divide(den);
            final var remainder = num.remainder(den);
            return new Value[] {
                    Value.known(width, result.longValue()),
                    Value.known(width, remainder.longValue())
            };
        } else if (hasErrorBit(a) || hasErrorBit(b) || hasErrorBit(upper)) {
            return new Value[] {Value.error(width), Value.error(width)};
        }
        return new Value[] {Value.unknown(width), Value.unknown(width)};
    }

    private static Value[] power(int width, Value a, Value b, boolean unsigned) {
        if (a.isFullyDefined() && b.isFullyDefined()) {
            if (unsignedLong(a) == 1L) {
                return new Value[] {Value.known(width, 1L), Value.known(width, 0L)};
            }
            final var aa = toBigInteger(a, unsigned);
            final var bb = toBigInteger(b, unsigned);
            if (bb.signum() < 0) {
                return new Value[] {Value.known(width, 0L), Value.known(width, 0L)};
            }
            final var modulus = BigInteger.ONE.shiftLeft(2 * width);
            final var result = aa.modPow(bb, modulus);
            return new Value[] {
                    Value.known(width, result.longValue()),
                    Value.known(width, result.shiftRight(width).longValue())
            };
        } else if (hasErrorBit(a) || hasErrorBit(b)) {
            return new Value[] {Value.error(width), Value.error(width)};
        }
        return new Value[] {Value.unknown(width), Value.unknown(width)};
    }

    private static Value[] squareRootResult(int width, Value a, Value upper) {
        if (a.isFullyDefined() && upper.isFullyDefined()) {
            final var num = toBigInteger(upper, true).shiftLeft(width)
                    .or(unsignedValue(a));
            final var root = integerSqrt(num);
            final var remainder = num.subtract(root.multiply(root));
            return new Value[] {
                    Value.known(width, root.longValue()),
                    Value.known(width, remainder.longValue())
            };
        } else if (hasErrorBit(a) || hasErrorBit(upper)) {
            return new Value[] {Value.error(width), Value.error(width)};
        }
        return new Value[] {Value.unknown(width), Value.unknown(width)};
    }

    private static BigInteger integerSqrt(BigInteger value) {
        if (value.signum() <= 0) {
            return BigInteger.ZERO;
        }
        var x = BigInteger.ONE.shiftLeft((value.bitLength() + 1) / 2);
        while (true) {
            final var next = x.add(value.divide(x)).shiftRight(1);
            if (next.compareTo(x) >= 0) {
                return x;
            }
            x = next;
        }
    }

    private static Value negateFourState(Value value) {
        final var width = value.width();
        final var bits = new Value.Signal[width];
        for (var i = 0; i < width; i++) {
            bits[i] = value.get(i);
        }
        var fill = Value.Signal.FALSE;
        var pos = 0;
        while (pos < bits.length) {
            if (bits[pos] == Value.Signal.FALSE) {
                bits[pos] = fill;
            } else if (bits[pos] == Value.Signal.TRUE) {
                if (fill != Value.Signal.FALSE) {
                    bits[pos] = fill;
                }
                pos++;
                break;
            } else if (bits[pos] == Value.Signal.ERROR) {
                fill = Value.Signal.ERROR;
            } else {
                if (fill == Value.Signal.FALSE) {
                    fill = bits[pos];
                } else {
                    bits[pos] = fill;
                }
            }
            pos++;
        }
        while (pos < bits.length) {
            if (bits[pos] == Value.Signal.TRUE) {
                bits[pos] = Value.Signal.FALSE;
            } else if (bits[pos] == Value.Signal.FALSE) {
                bits[pos] = Value.Signal.TRUE;
            }
            pos++;
        }
        return valueOf(bits);
    }

    private static Value absoluteFourState(Value value) {
        final var width = value.width();
        final var bits = new Value.Signal[width];
        for (var i = 0; i < width; i++) {
            bits[i] = value.get(i);
        }
        var fill = Value.Signal.FALSE;
        var pos = 0;
        while (pos < bits.length) {
            if (bits[pos] == Value.Signal.FALSE) {
                bits[pos] = fill;
            } else if (bits[pos] == Value.Signal.TRUE) {
                if (fill != Value.Signal.FALSE) {
                    bits[pos] = fill;
                }
                pos++;
                break;
            } else if (bits[pos] == Value.Signal.ERROR) {
                fill = Value.Signal.ERROR;
            } else {
                if (fill == Value.Signal.FALSE) {
                    fill = bits[pos];
                } else {
                    bits[pos] = fill;
                }
            }
            pos++;
        }
        return valueOf(bits);
    }

    private static Value shiftKnown(Value value, int width, int distance, String shiftMode) {
        final var x = unsignedLong(value);
        final long y;
        switch (shiftMode) {
            case "lr" -> y = x >>> distance;
            case "ar" -> {
                var d = distance;
                if (d >= width) {
                    d = width - 1;
                }
                y = (x >> d) | ((x << (64 - width)) >> (64 - width + d));
            }
            case "rr" -> {
                var d = distance;
                if (d >= width) {
                    d -= width;
                }
                y = (x >>> d) | (x << (width - d));
            }
            case "rl" -> {
                var d = distance;
                if (d >= width) {
                    d -= width;
                }
                y = (x << d) | (x >>> (width - d));
            }
            default -> y = x << distance;
        }
        return Value.known(width, y);
    }

    private static Value shiftFourState(Value value, int width, int distance,
            String shiftMode) {
        final var signals = new Value.Signal[width];
        switch (shiftMode) {
            case "lr" -> {
                final var d = Math.min(distance, width);
                for (var i = 0; i < width; i++) {
                    signals[i] = i + d < width ? value.get(i + d) : Value.Signal.FALSE;
                }
            }
            case "ar" -> {
                final var d = Math.min(distance, width);
                final var sign = value.get(width - 1);
                for (var i = 0; i < width; i++) {
                    signals[i] = i + d < width ? value.get(i + d) : sign;
                }
            }
            case "rr" -> {
                var d = distance;
                if (d >= width) {
                    d -= width;
                }
                for (var i = 0; i < width; i++) {
                    signals[i] = i + d < width ? value.get(i + d)
                            : value.get(i + d - width);
                }
            }
            case "rl" -> {
                var d = distance;
                if (d >= width) {
                    d -= width;
                }
                for (var i = 0; i < width; i++) {
                    signals[i] = i < d ? value.get(width - d + i) : value.get(i - d);
                }
            }
            default -> {
                final var d = Math.min(distance, width);
                for (var i = 0; i < width; i++) {
                    signals[i] = i >= d ? value.get(i - d) : Value.Signal.FALSE;
                }
            }
        }
        return valueOf(signals);
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers

    private static Port in(String name, int width, int dx, int dy) {
        return new Port(name, true, width, dx, dy);
    }

    private static Port out(String name, int width, int dx, int dy) {
        return new Port(name, false, width, dx, dy);
    }

    private static String option(String component, String value, String defaultValue,
            String... allowed) {
        final var resolved = value == null ? defaultValue : value;
        for (final var candidate : allowed) {
            if (candidate.equals(resolved)) {
                return resolved;
            }
        }
        throw new IllegalArgumentException("Unsupported " + component + " option: " + value
                + " (supported: " + String.join(", ", allowed) + ")");
    }

    private static int bitAdderInputs(Integer inputs) {
        if (inputs == null) {
            return 1;
        }
        if (inputs < 1 || inputs > 64) {
            throw new IllegalArgumentException(
                    "Bit Adder inputs must be between 1 and 64: " + inputs);
        }
        return inputs;
    }

    private static long signedLong(Value value) {
        var result = unsignedLong(value);
        if (value.width() > 0 && value.width() < 64
                && value.get(value.width() - 1) == Value.Signal.TRUE) {
            result |= -1L << value.width();
        }
        return result;
    }

    private static void checkWidth(int width) {
        if (width < 1 || width > Value.MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
        }
    }

    private static int shiftInputWidth(int width) {
        var shift = 1;
        while ((1 << shift) < width) {
            shift++;
        }
        return shift;
    }

    private static int bitAdderOutputWidth(int width, int inputCount) {
        final var maxBits = width * inputCount;
        var outWidth = 1;
        while ((1 << outWidth) <= maxBits) {
            outWidth++;
        }
        return Math.min(outWidth, Value.MAX_WIDTH);
    }

    private static int bitFinderOutputWidth(int width) {
        var outWidth = 1;
        while ((1L << outWidth) < width) {
            outWidth++;
        }
        return Math.min(outWidth, Value.MAX_WIDTH);
    }

    private static Value bit(Value.Signal signal) {
        return switch (signal) {
            case TRUE -> Value.TRUE;
            case FALSE -> Value.FALSE;
            case UNKNOWN -> Value.UNKNOWN;
            case ERROR -> Value.ERROR;
        };
    }

    private static Value valueOf(Value.Signal[] signals) {
        if (signals.length == 0) {
            return Value.NIL;
        }
        var result = Value.known(signals.length, 0L);
        for (var i = 0; i < signals.length; i++) {
            result = result.set(i, signals[i]);
        }
        return result;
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

    private static long unsignedLong(Value value) {
        var result = 0L;
        for (var i = 0; i < value.width() && i < 64; i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result |= 1L << i;
            }
        }
        return result;
    }

    private static BigInteger unsignedValue(Value value) {
        var result = BigInteger.ZERO;
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                result = result.setBit(i);
            }
        }
        return result;
    }

    private static BigInteger toBigInteger(Value value, boolean unsigned) {
        var result = unsignedValue(value);
        if (!unsigned && value.width() > 0
                && value.get(value.width() - 1) == Value.Signal.TRUE) {
            result = result.subtract(BigInteger.ONE.shiftLeft(value.width()));
        }
        return result;
    }

    private static boolean allUnknown(Value value) {
        if (value == null || value.width() == 0) {
            return true;
        }
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) != Value.Signal.UNKNOWN) {
                return false;
            }
        }
        return true;
    }

    private static boolean hasErrorBit(Value value) {
        if (value == null) {
            return false;
        }
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.ERROR) {
                return true;
            }
        }
        return false;
    }

    private static int firstNotKnown(Value value) {
        for (var i = 0; i < value.width(); i++) {
            if (!value.get(i).isKnown()) {
                return i;
            }
        }
        return value.width();
    }

    private static int firstError(Value value) {
        for (var i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.ERROR) {
                return i;
            }
        }
        return value.width();
    }
}
