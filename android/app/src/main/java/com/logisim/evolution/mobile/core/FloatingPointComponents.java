package com.logisim.evolution.mobile.core;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Factories, port geometry and four-state evaluators for the upstream {@code FPArithmetic}
 * library.
 *
 * <p>All 18 upstream components are supported: Floating Point Constant, Adder, Subtractor,
 * Multiplier, Divider, Negator, Exponentiator, Logarithm, Square Root, Absolute, Comparator,
 * Minimum and Maximum, Round, Trigonometry, Classificator, Converter, to Integer and Integer to
 * Floating Point. Component names and attribute names are matched case-insensitively; missing
 * attributes use the upstream defaults.
 *
 * <p>Floating-point values are raw bit patterns interpreted through
 * {@link FloatingPoint}: width 8 is the upstream 1-4-3 mini-float, width 16 is IEEE binary16,
 * width 32 is single precision and width 64 is double precision. Any undefined input (an {@code X}
 * or {@code E} bit) produces error outputs of the port width and an error bit of {@code E}; a
 * defined input yielding a NaN result produces the format's NaN pattern and an error bit of
 * {@code 1}.
 */
public final class FloatingPointComponents {

    /** Upstream library id. */
    public static final String LIB_FP_ARITHMETIC = "FPArithmetic";

    private FloatingPointComponents() {
    }

    /**
     * One port with its upstream offset from the component origin.
     *
     * @param name port name matching the {@link ComponentNode} input/output name
     * @param input {@code true} for an input port, {@code false} for an output port
     * @param width port bit width
     * @param dx x offset from the component origin
     * @param dy y offset from the component origin
     */
    public record PortDef(String name, boolean input, int width, int dx, int dy) {
        public PortDef {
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

        public boolean isInput() {
            return input;
        }

        public boolean isOutput() {
            return !input;
        }

        public String direction() {
            return input ? "input" : "output";
        }

        public int x() {
            return dx;
        }

        public int y() {
            return dy;
        }
    }

    /** A created floating-point component: node, port geometry and normalized attributes. */
    public static final class Definition {
        private final String componentName;
        private final String library;
        private final String id;
        private final ComponentNode node;
        private final List<PortDef> ports;
        private final Map<String, PortDef> portsByName;
        private final Map<String, String> aliases;
        private final Map<String, String> attributes;

        private Definition(String componentName, String id, List<PortDef> ports,
                ComponentNode.Evaluator evaluator, Map<String, String> attributes,
                Map<String, String> aliases) {
            this.componentName = componentName;
            this.library = LIB_FP_ARITHMETIC;
            this.id = id;
            this.ports = List.copyOf(ports);
            final var inputs = new ArrayList<String>();
            final var outputs = new ArrayList<String>();
            final var byName = new LinkedHashMap<String, PortDef>();
            for (final var port : this.ports) {
                Objects.requireNonNull(port, "ports must not contain null");
                if (port.input()) {
                    inputs.add(port.name());
                } else {
                    outputs.add(port.name());
                }
                byName.put(port.name(), port);
            }
            this.node = new ComponentNode(id, inputs, outputs, evaluator);
            this.portsByName = Map.copyOf(byName);
            this.aliases = Map.copyOf(aliases);
            this.attributes = Map.copyOf(attributes);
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
            var port = portsByName.get(name);
            if (port == null) {
                final var primary = aliases.get(name);
                if (primary != null) {
                    port = portsByName.get(primary);
                }
            }
            if (port == null) {
                final var primary = aliases.get(name.toLowerCase(Locale.ROOT));
                if (primary != null) {
                    port = portsByName.get(primary);
                }
            }
            return port;
        }

        public Map<String, String> attributes() {
            return attributes;
        }
    }

    /** Returns the upstream component names supported by this factory. */
    public static List<String> supportedComponentNames() {
        return List.of(
                "Floating Point Constant",
                "Floating Point Adder",
                "Floating Point Subtractor",
                "Floating Point Multiplier",
                "Floating Point Divider",
                "Floating Point Negator",
                "Floating Point Exponentiator",
                "Floating Point Logarithm",
                "Floating Point Square Root",
                "Floating Point Absolute",
                "Floating Point Comparator",
                "Floating Point Minimum and Maximum",
                "Floating Point Round",
                "Floating Point Trigonometry",
                "Floating Point Classificator",
                "Floating Point Converter",
                "Floating Point to Integer",
                "Integer to Floating Point");
    }

    /**
     * Creates one of the 18 upstream floating-point components.
     *
     * @param componentName upstream component name, e.g. {@code "Floating Point Adder"}
     * @param id stable component id
     * @param attributes component attributes keyed by upstream attribute name; keys are matched
     *     case-insensitively and missing attributes use upstream defaults
     * @throws IllegalArgumentException for an unknown component or an invalid attribute value
     */
    public static Definition create(String componentName, String id,
            Map<String, ?> attributes) {
        if (componentName == null || componentName.isBlank()) {
            throw new IllegalArgumentException("componentName must not be blank");
        }
        final var attrs = normalizeAttributes(attributes);
        final var canonical = canonicalComponentName(componentName);
        return switch (canonical) {
            case "Floating Point Constant" -> constant(id, attrs);
            case "Floating Point Adder" -> adder(id, attrs);
            case "Floating Point Subtractor" -> subtractor(id, attrs);
            case "Floating Point Multiplier" -> multiplier(id, attrs);
            case "Floating Point Divider" -> divider(id, attrs);
            case "Floating Point Negator" -> negator(id, attrs);
            case "Floating Point Exponentiator" -> exponentiator(id, attrs);
            case "Floating Point Logarithm" -> logarithm(id, attrs);
            case "Floating Point Square Root" -> squareRoot(id, attrs);
            case "Floating Point Absolute" -> absolute(id, attrs);
            case "Floating Point Comparator" -> comparator(id, attrs);
            case "Floating Point Minimum and Maximum" -> minMax(id, attrs);
            case "Floating Point Round" -> round(id, attrs);
            case "Floating Point Trigonometry" -> trigonometry(id, attrs);
            case "Floating Point Classificator" -> classificator(id, attrs);
            case "Floating Point Converter" -> converter(id, attrs);
            case "Floating Point to Integer" -> toInteger(id, attrs);
            case "Integer to Floating Point" -> integerToFp(id, attrs);
            default -> throw new IllegalArgumentException(
                    "Unsupported floating-point component: " + componentName);
        };
    }

    /** Convenience overload using all default attributes. */
    public static Definition create(String componentName, String id) {
        return create(componentName, id, Map.of());
    }

    // ---------------------------------------------------------------------------------------------
    // Components

    private static Definition constant(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final double value = doubleAttr(attrs, "value", 0.0);
        final var outValue = fromDouble(value, precision);
        final var ports = List.of(out("out", width, 0, 0));
        return new Definition("Floating Point Constant", id, ports,
                inputs -> Map.of("out", outValue), attrs, Map.of());
    }

    private static Definition adder(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Adder", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            if (!defined(a) || !defined(b)) {
                return errorResult(width, "out", "err");
            }
            final var result = FloatingPoint.add(a, b, precision);
            return Map.of("out", result, "err", nanFlag(result, precision));
        }, attrs, Map.of());
    }

    private static Definition subtractor(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Subtractor", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            if (!defined(a) || !defined(b)) {
                return errorResult(width, "out", "err");
            }
            final var result = FloatingPoint.subtract(a, b, precision);
            return Map.of("out", result, "err", nanFlag(result, precision));
        }, attrs, Map.of());
    }

    private static Definition multiplier(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var mode = option(attrs, "multiplymode", "multiply",
                "multiply", "fusedmultiplyadd");
        final boolean fma = !mode.equals("multiply");
        final var ports = new ArrayList<PortDef>();
        ports.add(in("in0", width, -40, -10));
        ports.add(in("in1", width, -40, 10));
        if (fma) {
            ports.add(in("in2", width, -20, -20));
        }
        ports.add(out("out", width, 0, 0));
        ports.add(out("err", 1, -20, 20));
        return new Definition("Floating Point Multiplier", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            final var c = inputs.get("in2");
            if (!defined(a) || !defined(b) || (fma && !defined(c))) {
                return errorResult(width, "out", "err");
            }
            final Value result;
            if (fma) {
                final double av = toDoubleValue(a, precision);
                final double bv = toDoubleValue(b, precision);
                final double cv = toDoubleValue(c, precision);
                final double value = fusedMultiplyAdd(av, bv, cv);
                result = fromDouble(value, precision);
                return Map.of("out", result,
                        "err", Double.isNaN(value) ? Value.TRUE : Value.FALSE);
            }
            result = FloatingPoint.multiply(a, b, precision);
            return Map.of("out", result, "err", nanFlag(result, precision));
        }, attrs, Map.of());
    }

    private static double fusedMultiplyAdd(double a, double b, double c) {
        if (Double.isNaN(a) || Double.isNaN(b) || Double.isNaN(c)) {
            return Double.NaN;
        }
        final boolean aInfinite = Double.isInfinite(a);
        final boolean bInfinite = Double.isInfinite(b);
        final boolean cInfinite = Double.isInfinite(c);
        if ((aInfinite && b == 0.0) || (bInfinite && a == 0.0)) {
            return Double.NaN;
        }
        if (aInfinite || bInfinite) {
            final boolean productNegative = signNegative(a) != signNegative(b);
            if (cInfinite && productNegative != signNegative(c)) {
                return Double.NaN;
            }
            return productNegative ? Double.NEGATIVE_INFINITY : Double.POSITIVE_INFINITY;
        }
        if (cInfinite) {
            return c;
        }
        if (a == 0.0 || b == 0.0) {
            if (c == 0.0) {
                final boolean productNegative = signNegative(a) != signNegative(b);
                return productNegative && signNegative(c) ? -0.0 : 0.0;
            }
            return c;
        }
        return new BigDecimal(a).multiply(new BigDecimal(b))
                .add(new BigDecimal(c)).doubleValue();
    }

    private static boolean signNegative(double value) {
        return Double.doubleToRawLongBits(value) < 0;
    }

    private static Definition divider(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("out", width, 0, 0),
                out("rem", width, -10, 20),
                out("err", 1, -20, 20));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("out1", "out");
        aliases.put("quotient", "out");
        aliases.put("out2", "rem");
        aliases.put("remainder", "rem");
        return new Definition("Floating Point Divider", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            if (!defined(a) || !defined(b)) {
                return errorResult(width, "out", "rem", "err");
            }
            final var quotient = FloatingPoint.divide(a, b, precision);
            final double remainderValue = Math.IEEEremainder(
                    toDoubleValue(a, precision), toDoubleValue(b, precision));
            final var remainder = fromDouble(remainderValue, precision);
            final boolean hasError = Double.isNaN(remainderValue)
                    || FloatingPoint.isNaN(quotient, precision) == Value.TRUE;
            return Map.of("out", quotient,
                    "rem", remainder,
                    "err", hasError ? Value.TRUE : Value.FALSE);
        }, attrs, aliases);
    }

    private static Definition negator(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Negator", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(width, "out", "err");
            }
            final var result = FloatingPoint.negate(value, precision);
            return Map.of("out", result, "err", nanFlag(result, precision));
        }, attrs, Map.of());
    }

    private static Definition exponentiator(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var mode = option(attrs, "mode", "arb", "arb", "exp", "expm1");
        final boolean arbitrary = mode.equals("arb");
        final var ports = new ArrayList<PortDef>();
        if (arbitrary) {
            ports.add(in("expo", width, -40, 10));
            ports.add(in("base", width, -40, -10));
        } else {
            ports.add(in("expo", width, -40, 0));
        }
        ports.add(out("out", width, 0, 0));
        ports.add(out("err", 1, -20, 20));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("exp", "expo");
        return new Definition("Floating Point Exponentiator", id, ports, inputs -> {
            final var expo = inputs.get("expo");
            final var base = inputs.get("base");
            if (!defined(expo) || (arbitrary && !defined(base))) {
                return errorResult(width, "out", "err");
            }
            final double expoValue = toDoubleValue(expo, precision);
            final double resultValue;
            if (arbitrary) {
                resultValue = Math.pow(toDoubleValue(base, precision), expoValue);
            } else if (mode.equals("exp")) {
                resultValue = Math.exp(expoValue);
            } else {
                resultValue = Math.expm1(expoValue);
            }
            final var result = fromDouble(resultValue, precision);
            return Map.of("out", result,
                    "err", Double.isNaN(resultValue) ? Value.TRUE : Value.FALSE);
        }, attrs, aliases);
    }

    private static Definition logarithm(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var mode = option(attrs, "mode", "logxy",
                "logxy", "log", "log10", "log1p");
        final boolean arbitrary = mode.equals("logxy");
        final var ports = new ArrayList<PortDef>();
        if (arbitrary) {
            ports.add(in("alog", width, -40, -10));
            ports.add(in("base", width, -40, 10));
        } else {
            ports.add(in("alog", width, -40, 0));
        }
        ports.add(out("out", width, 0, 0));
        ports.add(out("err", 1, -20, 20));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("in", "alog");
        aliases.put("x", "alog");
        return new Definition("Floating Point Logarithm", id, ports, inputs -> {
            final var alog = inputs.get("alog");
            final var base = inputs.get("base");
            if (!defined(alog) || (arbitrary && !defined(base))) {
                return errorResult(width, "out", "err");
            }
            final double value = toDoubleValue(alog, precision);
            final double resultValue;
            if (arbitrary) {
                resultValue = Math.log(value) / Math.log(toDoubleValue(base, precision));
            } else if (mode.equals("log")) {
                resultValue = Math.log(value);
            } else if (mode.equals("log10")) {
                resultValue = Math.log10(value);
            } else {
                resultValue = Math.log1p(value);
            }
            final var result = fromDouble(resultValue, precision);
            return Map.of("out", result,
                    "err", Double.isNaN(resultValue) ? Value.TRUE : Value.FALSE);
        }, attrs, aliases);
    }

    private static Definition squareRoot(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Square Root", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(width, "out", "err");
            }
            final double resultValue = Math.sqrt(toDoubleValue(value, precision));
            final var result = fromDouble(resultValue, precision);
            return Map.of("out", result,
                    "err", Double.isNaN(resultValue) ? Value.TRUE : Value.FALSE);
        }, attrs, Map.of());
    }

    private static Definition absolute(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Absolute", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(width, "out", "err");
            }
            final var result = FloatingPoint.abs(value, precision);
            return Map.of("out", result, "err", nanFlag(result, precision));
        }, attrs, Map.of());
    }

    private static Definition comparator(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("gt", 1, 0, -10),
                out("eq", 1, 0, 0),
                out("lt", 1, 0, 10),
                out("err", 1, -20, 20));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("agreaterthanb", "gt");
        aliases.put("aequalsb", "eq");
        aliases.put("alessthanb", "lt");
        aliases.put("greater", "gt");
        aliases.put("equal", "eq");
        aliases.put("less", "lt");
        return new Definition("Floating Point Comparator", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            if (!defined(a) || !defined(b)) {
                return errorResult(1, "gt", "eq", "lt", "err");
            }
            final int code = FloatingPoint.compare(
                    FloatingPoint.toDouble(a, precision),
                    FloatingPoint.toDouble(b, precision));
            return Map.of(
                    "gt", bit(code == FloatingPoint.COMPARE_GREATER),
                    "eq", bit(code == FloatingPoint.COMPARE_EQUAL),
                    "lt", bit(code == FloatingPoint.COMPARE_LESS),
                    "err", bit(code == FloatingPoint.COMPARE_UNORDERED));
        }, attrs, aliases);
    }

    private static Definition minMax(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var ports = List.of(
                in("in0", width, -40, -10),
                in("in1", width, -40, 10),
                out("min", width, 0, -10),
                out("max", width, 0, 10),
                out("err", 1, -20, 20));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("minimum", "min");
        aliases.put("maximum", "max");
        return new Definition("Floating Point Minimum and Maximum", id, ports, inputs -> {
            final var a = inputs.get("in0");
            final var b = inputs.get("in1");
            if (!defined(a) || !defined(b)) {
                return errorResult(width, "min", "max", "err");
            }
            final double av = toDoubleValue(a, precision);
            final double bv = toDoubleValue(b, precision);
            final double minValue = Math.min(av, bv);
            final double maxValue = Math.max(av, bv);
            final boolean hasError = Double.isNaN(av) || Double.isNaN(bv);
            return Map.of(
                    "min", fromDouble(minValue, precision),
                    "max", fromDouble(maxValue, precision),
                    "err", hasError ? Value.TRUE : Value.FALSE);
        }, attrs, aliases);
    }

    private static Definition round(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var mode = option(attrs, "mode", "round",
                "ceil", "floor", "round", "rint", "truncate");
        final var ports = List.of(
                in("in", width, -40, 0),
                out("out", width, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Round", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(width, "out", "err");
            }
            final double a = toDoubleValue(value, precision);
            final double rounded;
            if (mode.equals("ceil")) {
                rounded = Math.ceil(a);
            } else if (mode.equals("floor")) {
                rounded = Math.floor(a);
            } else if (mode.equals("round")) {
                rounded = Math.abs(a) < 0x1p52
                        ? Math.copySign(Math.round(a), a) : a;
            } else if (mode.equals("rint")) {
                rounded = Math.rint(a);
            } else {
                rounded = a < 0 ? Math.ceil(a) : Math.floor(a);
            }
            return Map.of(
                    "out", fromDouble(rounded, precision),
                    "err", Double.isNaN(a) ? Value.TRUE : Value.FALSE);
        }, attrs, Map.of());
    }

    private static Definition trigonometry(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(width);
        final var type = option(attrs, "type", "trig", "trig", "arc", "hyp");
        final var ports = List.of(
                in("in", width, -40, 0),
                out("sin", width, 0, -10),
                out("tan", width, 0, 0),
                out("cos", width, 0, 10),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Trigonometry", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(width, "sin", "tan", "cos", "err");
            }
            final double a = toDoubleValue(value, precision);
            final double sinValue;
            final double tanValue;
            final double cosValue;
            if (type.equals("trig")) {
                sinValue = Math.sin(a);
                tanValue = Math.tan(a);
                cosValue = Math.cos(a);
            } else if (type.equals("arc")) {
                sinValue = Math.asin(a);
                tanValue = Math.atan(a);
                cosValue = Math.acos(a);
            } else {
                sinValue = Math.sinh(a);
                tanValue = Math.tanh(a);
                cosValue = Math.cosh(a);
            }
            final boolean hasError = Double.isNaN(a)
                    || Double.isNaN(sinValue)
                    || Double.isNaN(tanValue)
                    || Double.isNaN(cosValue);
            return Map.of(
                    "sin", fromDouble(sinValue, precision),
                    "tan", fromDouble(tanValue, precision),
                    "cos", fromDouble(cosValue, precision),
                    "err", hasError ? Value.TRUE : Value.FALSE);
        }, attrs, Map.of());
    }

    private static Definition classificator(String id, Map<String, String> attrs) {
        final int width = fpWidth(attrs, "fpwidth", 32);
        final var ports = List.of(
                in("in", width, -40, 0),
                out("negative", 1, 0, -30),
                out("zero", 1, 0, -20),
                out("subnormal", 1, 0, -10),
                out("normal", 1, 0, 0),
                out("infinite", 1, 0, 10),
                out("quietNan", 1, 0, 30));
        final var aliases = new LinkedHashMap<String, String>();
        aliases.put("nan", "quietNan");
        aliases.put("isnan", "quietNan");
        aliases.put("qnan", "quietNan");
        aliases.put("quietnan", "quietNan");
        aliases.put("quiet_nan", "quietNan");
        return new Definition("Floating Point Classificator", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(1, "negative", "zero", "subnormal",
                        "normal", "infinite", "quietNan");
            }
            final long bits = rawBits(value, width);
            final int exponentBits = switch (width) {
                case 8 -> 4;
                case 16 -> 5;
                case 32 -> 8;
                case 64 -> 11;
                default -> throw new IllegalArgumentException(
                        "Unsupported floating-point width " + width);
            };
            final int fractionBits = width - 1 - exponentBits;
            final long exponentMask = (1L << exponentBits) - 1;
            final long fractionMask = (1L << fractionBits) - 1;
            final boolean negative = ((bits >>> (width - 1)) & 1L) != 0;
            final long exponent = (bits >>> fractionBits) & exponentMask;
            final long fraction = bits & fractionMask;
            final boolean isZero = exponent == 0 && fraction == 0;
            final boolean isSubnormal = exponent == 0 && fraction != 0;
            final boolean isNormal = exponent > 0 && exponent < exponentMask;
            final boolean isInfinite = exponent == exponentMask && fraction == 0;
            final boolean isNaN = exponent == exponentMask && fraction != 0;
            return Map.of(
                    "negative", bit(negative),
                    "zero", bit(isZero),
                    "subnormal", bit(isSubnormal),
                    "normal", bit(isNormal),
                    "infinite", bit(isInfinite),
                    "quietNan", bit(isNaN));
        }, attrs, aliases);
    }

    private static Definition converter(String id, Map<String, String> attrs) {
        final int inputWidth = fpWidth(attrs, "fpwidthin", 32);
        final int outputWidth = fpWidth(attrs, "fpwidthout", 32);
        final var inputPrecision = precisionOf(inputWidth);
        final var outputPrecision = precisionOf(outputWidth);
        final var ports = List.of(
                in("in", inputWidth, -40, 0),
                out("out", outputWidth, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point Converter", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(outputWidth, "out", "err");
            }
            final double numeric = toDoubleValue(value, inputPrecision);
            final var result = fromDouble(numeric, outputPrecision);
            return Map.of(
                    "out", result,
                    "err", Double.isNaN(numeric) ? Value.TRUE : Value.FALSE);
        }, attrs, Map.of());
    }

    private static Definition toInteger(String id, Map<String, String> attrs) {
        final int fpWidth = fpWidth(attrs, "fpwidth", 32);
        final int outWidth = intAttr(attrs, "width", 8, 1, Value.MAX_WIDTH);
        final var precision = precisionOf(fpWidth);
        final var mode = option(attrs, "mode", "round",
                "ceil", "floor", "round", "rint", "truncate");
        final var ports = List.of(
                in("in", fpWidth, -40, 0),
                out("out", outWidth, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Floating Point to Integer", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(outWidth, "out", "err");
            }
            final double a = toDoubleValue(value, precision);
            final long converted;
            if (mode.equals("ceil")) {
                converted = (long) Math.ceil(a);
            } else if (mode.equals("floor")) {
                converted = (long) Math.floor(a);
            } else if (mode.equals("round")) {
                converted = Math.round(a);
            } else if (mode.equals("rint")) {
                converted = (long) Math.rint(a);
            } else {
                converted = (long) a;
            }
            return Map.of(
                    "out", Value.known(outWidth, converted),
                    "err", Double.isNaN(a) ? Value.TRUE : Value.FALSE);
        }, attrs, Map.of());
    }

    private static Definition integerToFp(String id, Map<String, String> attrs) {
        final int inWidth = intAttr(attrs, "width", 8, 1, Value.MAX_WIDTH);
        final int fpWidth = fpWidth(attrs, "fpwidth", 32);
        final var precision = precisionOf(fpWidth);
        final var mode = option(attrs, "mode", "twoscomplement",
                "twoscomplement", "unsigned");
        final boolean unsigned = mode.equals("unsigned");
        final var ports = List.of(
                in("in", inWidth, -40, 0),
                out("out", fpWidth, 0, 0),
                out("err", 1, -20, 20));
        return new Definition("Integer to Floating Point", id, ports, inputs -> {
            final var value = inputs.get("in");
            if (!defined(value)) {
                return errorResult(fpWidth, "out", "err");
            }
            final var integer = toBigInteger(value, unsigned);
            final var result = precision == FloatingPoint.Precision.SINGLE
                    ? FloatingPoint.floatBits(integer.floatValue())
                    : FloatingPoint.fromDouble(integer.doubleValue(), precision);
            return Map.of("out", result, "err", Value.FALSE);
        }, attrs, Map.of());
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers

    private static PortDef in(String name, int width, int dx, int dy) {
        return new PortDef(name, true, width, dx, dy);
    }

    private static PortDef out(String name, int width, int dx, int dy) {
        return new PortDef(name, false, width, dx, dy);
    }

    private static Value bit(boolean flag) {
        return flag ? Value.TRUE : Value.FALSE;
    }

    private static boolean defined(Value value) {
        return value != null && value.isFullyDefined();
    }

    private static FloatingPoint.Precision precisionOf(int width) {
        return switch (width) {
            case FloatingPoint.MINI_WIDTH -> FloatingPoint.Precision.MINI;
            case FloatingPoint.HALF_WIDTH -> FloatingPoint.Precision.HALF;
            case FloatingPoint.FLOAT_WIDTH -> FloatingPoint.Precision.SINGLE;
            case FloatingPoint.DOUBLE_WIDTH -> FloatingPoint.Precision.DOUBLE;
            default -> throw new IllegalArgumentException(
                    "Unsupported floating-point width " + width
                            + " (supported widths are 8, 16, 32 and 64)");
        };
    }

    private static double toDoubleValue(Value value, FloatingPoint.Precision precision) {
        return FloatingPoint.toDouble(value, precision);
    }

    private static Value fromDouble(double value, FloatingPoint.Precision precision) {
        return FloatingPoint.fromDouble(value, precision);
    }

    private static Value nanFlag(Value fp, FloatingPoint.Precision precision) {
        return FloatingPoint.isNaN(fp, precision);
    }

    private static Map<String, Value> errorResult(int width, String... names) {
        final var result = new LinkedHashMap<String, Value>();
        for (final var name : names) {
            result.put(name, "err".equals(name) ? Value.ERROR : Value.error(width));
        }
        return result;
    }

    private static long rawBits(Value value, int width) {
        var bits = 0L;
        final var count = Math.min(width, value.width());
        for (var i = 0; i < count; i++) {
            if (value.get(i) == Value.Signal.TRUE) {
                bits |= 1L << i;
            }
        }
        return bits;
    }

    private static BigInteger toBigInteger(Value value, boolean unsigned) {
        var magnitude = BigInteger.ZERO;
        for (var i = value.width() - 1; i >= 0; i--) {
            magnitude = magnitude.shiftLeft(1);
            if (value.get(i) == Value.Signal.TRUE) {
                magnitude = magnitude.add(BigInteger.ONE);
            }
        }
        if (!unsigned && value.get(value.width() - 1) == Value.Signal.TRUE) {
            magnitude = magnitude.subtract(BigInteger.ONE.shiftLeft(value.width()));
        }
        return magnitude;
    }

    private static String canonicalComponentName(String raw) {
        final var builder = new StringBuilder();
        for (var i = 0; i < raw.length(); i++) {
            final var c = raw.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                builder.append(Character.toLowerCase(c));
            }
        }
        final var key = builder.toString();
        return switch (key) {
            case "floatingpointconstant", "fpconstant", "constant" ->
                    "Floating Point Constant";
            case "floatingpointadder", "fpadder", "adder" -> "Floating Point Adder";
            case "floatingpointsubtractor", "fpsubtractor", "subtractor" ->
                    "Floating Point Subtractor";
            case "floatingpointmultiplier", "fpmultiplier", "multiplier" ->
                    "Floating Point Multiplier";
            case "floatingpointdivider", "fpdivider", "divider" ->
                    "Floating Point Divider";
            case "floatingpointnegator", "fpnegator", "negator" ->
                    "Floating Point Negator";
            case "floatingpointexponentiator", "fpexponentiator", "exponentiator" ->
                    "Floating Point Exponentiator";
            case "floatingpointlogarithm", "fplogarithm", "logarithm" ->
                    "Floating Point Logarithm";
            case "floatingpointsquareroot", "fpsquareroot", "squareroot" ->
                    "Floating Point Square Root";
            case "floatingpointabsolute", "fpabsolute", "absolute" ->
                    "Floating Point Absolute";
            case "floatingpointcomparator", "fpcomparator", "comparator" ->
                    "Floating Point Comparator";
            case "floatingpointminimumandmaximum", "fpminmax",
                    "minimumandmaximum", "minmax", "minimummaximum" ->
                    "Floating Point Minimum and Maximum";
            case "floatingpointround", "fpround", "round" -> "Floating Point Round";
            case "floatingpointtrigonometry", "fptrigonometry", "trigonometry" ->
                    "Floating Point Trigonometry";
            case "floatingpointclassificator", "fpclassificator", "classificator" ->
                    "Floating Point Classificator";
            case "floatingpointconverter", "fptofp", "converter" ->
                    "Floating Point Converter";
            case "floatingpointtointeger", "fptoint", "tointeger" ->
                    "Floating Point to Integer";
            case "integertofloatingpoint", "inttofp", "integertofp" ->
                    "Integer to Floating Point";
            default -> raw;
        };
    }

    private static Map<String, String> normalizeAttributes(Map<String, ?> raw) {
        final var result = new LinkedHashMap<String, String>();
        if (raw == null) {
            return result;
        }
        for (final var entry : raw.entrySet()) {
            if (entry.getKey() == null || entry.getValue() == null) {
                continue;
            }
            final var key = entry.getKey().trim().toLowerCase(Locale.ROOT);
            if (key.isEmpty()) {
                continue;
            }
            result.put(key, String.valueOf(entry.getValue()).trim());
        }
        return result;
    }

    private static String attr(Map<String, String> attrs, String key) {
        final var value = attrs.get(key);
        return value == null || value.isEmpty() ? null : value;
    }

    private static String option(Map<String, String> attrs, String key, String defaultValue,
            String... allowed) {
        final var raw = attr(attrs, key);
        final var value = raw == null ? defaultValue : raw.toLowerCase(Locale.ROOT);
        for (final var candidate : allowed) {
            if (candidate.equals(value)) {
                return value;
            }
        }
        throw new IllegalArgumentException(
                "Invalid " + key + " attribute: " + raw
                        + " (expected one of " + List.of(allowed) + ")");
    }

    private static double doubleAttr(Map<String, String> attrs, String key,
            double defaultValue) {
        final var raw = attr(attrs, key);
        if (raw == null) {
            return defaultValue;
        }
        try {
            return Double.parseDouble(raw);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid " + key + " attribute: " + raw,
                    exception);
        }
    }

    private static int fpWidth(Map<String, String> attrs, String key, int defaultValue) {
        final int value = intAttr(attrs, key, defaultValue, 1, Value.MAX_WIDTH);
        precisionOf(value);
        return value;
    }

    private static int intAttr(Map<String, String> attrs, String key, int defaultValue,
            int min, int max) {
        final var raw = attr(attrs, key);
        if (raw == null) {
            return defaultValue;
        }
        final int value;
        try {
            value = Integer.parseInt(raw);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException("Invalid " + key + " attribute: " + raw,
                    exception);
        }
        if (value < min || value > max) {
            throw new IllegalArgumentException(
                    "Invalid " + key + " attribute: " + value
                            + " (expected " + min + ".." + max + ")");
        }
        return value;
    }
}
