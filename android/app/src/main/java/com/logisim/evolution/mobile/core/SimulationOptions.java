package com.logisim.evolution.mobile.core;

import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Project/circuit simulation options mirroring upstream logisim-evolution circuit semantics:
 * propagation step limit ({@code simlimit}), undefined gate input policy, deterministic
 * randomization seed and unknown memory initial contents ({@code MemStartUnknown}).
 *
 * <p>Defaults preserve the existing simulator behaviour: a limit of
 * {@link Simulator#MAX_BATCHES} batches, unknown input propagation, a non-deterministic
 * (seedless) random stream and zero-initialized memory.
 */
public final class SimulationOptions {

    public static final int DEFAULT_SIMULATION_LIMIT = 1000;
    public static final int MIN_SIMULATION_LIMIT = 1;
    public static final int MAX_SIMULATION_LIMIT = 1_000_000;

    public static final String ATTR_SIM_LIMIT = "simlimit";
    public static final String ATTR_UNDEFINED_POLICY = "undefinedPolicy";
    public static final String ATTR_RANDOM_SEED = "randomSeed";
    public static final String ATTR_DETERMINISTIC_RANDOM = "deterministicRandom";
    public static final String ATTR_MEMORY_INITIAL_UNKNOWN = "memStartUnknown";

    /** How floating/unknown input bits are presented to component evaluators. */
    public enum UndefinedInputPolicy {
        /** Keep UNKNOWN bits; gates and arithmetic propagate them per {@link Value}. */
        PROPAGATE("propagate"),
        /** Treat UNKNOWN input bits as known FALSE before evaluation. */
        TREAT_AS_ZERO("zero"),
        /** Treat UNKNOWN input bits as known TRUE before evaluation. */
        TREAT_AS_ONE("one"),
        /** Turn UNKNOWN input bits into ERROR before evaluation. */
        ERROR("error");

        private final String token;

        UndefinedInputPolicy(String token) {
            this.token = token;
        }

        public String token() {
            return token;
        }

        public static UndefinedInputPolicy parse(String raw) {
            if (raw == null) {
                throw new IllegalArgumentException("undefined policy must not be null");
            }
            final String text = raw.trim().toLowerCase(Locale.ROOT);
            switch (text) {
                case "propagate":
                case "unknown":
                case "x":
                    return PROPAGATE;
                case "zero":
                case "0":
                case "treat_as_zero":
                    return TREAT_AS_ZERO;
                case "one":
                case "1":
                case "treat_as_one":
                    return TREAT_AS_ONE;
                case "error":
                case "e":
                    return ERROR;
                default:
                    throw new IllegalArgumentException("unknown undefined policy: " + raw);
            }
        }
    }

    /** Validation failures mapped to messages by the caller/UI layer. */
    public enum Error {
        LIMIT_RANGE,
        UNDEFINED_POLICY_MISSING,
        SEED_NOT_SAFE
    }

    /** Immutable option snapshot. {@code randomSeed} is ignored unless deterministic mode is on. */
    public record Config(
            int simulationLimit,
            UndefinedInputPolicy undefinedPolicy,
            long randomSeed,
            boolean deterministicRandomization,
            boolean memoryInitialUnknown) {

        public Config {
            Objects.requireNonNull(undefinedPolicy, "undefinedPolicy must not be null");
            if (simulationLimit < MIN_SIMULATION_LIMIT
                    || simulationLimit > MAX_SIMULATION_LIMIT) {
                throw new IllegalArgumentException(
                        "simulationLimit must be in " + MIN_SIMULATION_LIMIT + ".."
                                + MAX_SIMULATION_LIMIT + ": " + simulationLimit);
            }
        }

        public Config withSimulationLimit(int value) {
            return new Config(value, undefinedPolicy, randomSeed,
                    deterministicRandomization, memoryInitialUnknown);
        }

        public Config withUndefinedPolicy(UndefinedInputPolicy value) {
            return new Config(simulationLimit, value, randomSeed,
                    deterministicRandomization, memoryInitialUnknown);
        }

        public Config withRandomSeed(long value) {
            return new Config(simulationLimit, undefinedPolicy, value,
                    deterministicRandomization, memoryInitialUnknown);
        }

        public Config withDeterministicRandomization(boolean value) {
            return new Config(simulationLimit, undefinedPolicy, randomSeed, value,
                    memoryInitialUnknown);
        }

        public Config withMemoryInitialUnknown(boolean value) {
            return new Config(simulationLimit, undefinedPolicy, randomSeed,
                    deterministicRandomization, value);
        }
    }

    private SimulationOptions() {
    }

    public static Config defaults() {
        return new Config(DEFAULT_SIMULATION_LIMIT, UndefinedInputPolicy.PROPAGATE, 0L,
                false, false);
    }

    /** Returns {@code null} when {@code config} is valid. */
    public static Error validate(Config config) {
        Objects.requireNonNull(config, "config must not be null");
        if (config.simulationLimit() < MIN_SIMULATION_LIMIT
                || config.simulationLimit() > MAX_SIMULATION_LIMIT) {
            return Error.LIMIT_RANGE;
        }
        if (config.undefinedPolicy() == null) {
            return Error.UNDEFINED_POLICY_MISSING;
        }
        return null;
    }

    /** Parses option attributes; missing entries keep defaults. Unknown keys are ignored. */
    public static Config fromAttributes(Map<String, String> attributes) {
        Config config = defaults();
        if (attributes == null || attributes.isEmpty()) {
            return config;
        }
        final String limitRaw = lookup(attributes, ATTR_SIM_LIMIT, "simulationLimit",
                "simulation_limit");
        if (limitRaw != null && !limitRaw.isBlank()) {
            config = config.withSimulationLimit(parseSimulationLimit(limitRaw));
        }
        final String policyRaw = lookup(attributes, ATTR_UNDEFINED_POLICY,
                "undefinedInputPolicy", "undefinedGatePolicy");
        if (policyRaw != null && !policyRaw.isBlank()) {
            config = config.withUndefinedPolicy(UndefinedInputPolicy.parse(policyRaw));
        }
        final String seedRaw = lookup(attributes, ATTR_RANDOM_SEED, "randseed",
                "simulationSeed");
        if (seedRaw != null && !seedRaw.isBlank()) {
            config = config.withRandomSeed(parseLong(seedRaw, "randomSeed"));
        }
        final String deterministicRaw = lookup(attributes, ATTR_DETERMINISTIC_RANDOM,
                "deterministicRandomization", "deterministic");
        if (deterministicRaw != null && !deterministicRaw.isBlank()) {
            config = config.withDeterministicRandomization(
                    parseBoolean(deterministicRaw, "deterministicRandom"));
        }
        final String memoryRaw = lookup(attributes, ATTR_MEMORY_INITIAL_UNKNOWN,
                "memoryInitialUnknown", "MemStartUnknown");
        if (memoryRaw != null && !memoryRaw.isBlank()) {
            config = config.withMemoryInitialUnknown(
                    parseBoolean(memoryRaw, "memoryInitialUnknown"));
        }
        final Error error = validate(config);
        if (error != null) {
            throw new IllegalArgumentException("invalid simulation options: " + error);
        }
        return config;
    }

    /** Serializes every option using its canonical attribute key. */
    public static Map<String, String> toAttributes(Config config) {
        Objects.requireNonNull(config, "config must not be null");
        final Map<String, String> attrs = new LinkedHashMap<>();
        attrs.put(ATTR_SIM_LIMIT, Integer.toString(config.simulationLimit()));
        attrs.put(ATTR_UNDEFINED_POLICY, config.undefinedPolicy().token());
        attrs.put(ATTR_RANDOM_SEED, Long.toString(config.randomSeed()));
        attrs.put(ATTR_DETERMINISTIC_RANDOM,
                Boolean.toString(config.deterministicRandomization()));
        attrs.put(ATTR_MEMORY_INITIAL_UNKNOWN,
                Boolean.toString(config.memoryInitialUnknown()));
        return attrs;
    }

    public static int parseSimulationLimit(String raw) {
        final int value = parseInt(raw, ATTR_SIM_LIMIT);
        if (value < MIN_SIMULATION_LIMIT || value > MAX_SIMULATION_LIMIT) {
            throw new IllegalArgumentException(
                    "simulationLimit must be in " + MIN_SIMULATION_LIMIT + ".."
                            + MAX_SIMULATION_LIMIT + ": " + value);
        }
        return value;
    }

    /**
     * Applies the undefined input policy to every UNKNOWN bit of {@code value}. ERROR bits are
     * left unchanged; known bits are never modified.
     */
    public static Value applyUndefinedPolicy(Value value, UndefinedInputPolicy policy) {
        Objects.requireNonNull(value, "value must not be null");
        Objects.requireNonNull(policy, "policy must not be null");
        if (policy == UndefinedInputPolicy.PROPAGATE) {
            return value;
        }
        final Value.Signal replacement = switch (policy) {
            case TREAT_AS_ZERO -> Value.Signal.FALSE;
            case TREAT_AS_ONE -> Value.Signal.TRUE;
            case ERROR -> Value.Signal.ERROR;
            case PROPAGATE -> Value.Signal.UNKNOWN;
        };
        Value result = value;
        for (int i = 0; i < value.width(); i++) {
            if (value.get(i) == Value.Signal.UNKNOWN) {
                result = result.set(i, replacement);
            }
        }
        return result;
    }

    private static String lookup(Map<String, String> attributes, String... names) {
        for (final String name : names) {
            final String direct = attributes.get(name);
            if (direct != null) {
                return direct;
            }
            for (final var entry : attributes.entrySet()) {
                if (entry.getKey() != null && entry.getKey().equalsIgnoreCase(name)) {
                    return entry.getValue();
                }
            }
        }
        return null;
    }

    private static int parseInt(String raw, String name) {
        final String text = raw == null ? "" : raw.trim();
        if (text.isEmpty()) {
            throw new IllegalArgumentException(name + " must not be empty");
        }
        try {
            return Integer.parseInt(text);
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException("not an integer for " + name + ": " + raw,
                    error);
        }
    }

    private static long parseLong(String raw, String name) {
        final String text = raw == null ? "" : raw.trim();
        if (text.isEmpty()) {
            throw new IllegalArgumentException(name + " must not be empty");
        }
        try {
            return Long.parseLong(text);
        } catch (NumberFormatException error) {
            throw new IllegalArgumentException("not an integer for " + name + ": " + raw,
                    error);
        }
    }

    private static boolean parseBoolean(String raw, String name) {
        final String text = raw == null ? "" : raw.trim().toLowerCase(Locale.ROOT);
        if (text.equals("true") || text.equals("1") || text.equals("yes")) {
            return true;
        }
        if (text.equals("false") || text.equals("0") || text.equals("no")) {
            return false;
        }
        throw new IllegalArgumentException("not a boolean for " + name + ": " + raw);
    }

    /**
     * Deterministic 32-bit LCG stream, matching the HarmonyOS implementation bit for bit.
     * Separate instances created with the same seed yield identical sequences.
     */
    public static final class RandomStream {
        private int state;

        public RandomStream(long seed) {
            this.state = (int) (seed ^ (seed >>> 32));
        }

        public int nextInt() {
            state = state * 1664525 + 1013904223;
            return state;
        }

        public int nextInt(int bound) {
            if (bound <= 0) {
                throw new IllegalArgumentException("bound must be positive: " + bound);
            }
            return (int) Integer.remainderUnsigned(nextInt(), bound);
        }

        public boolean nextBoolean() {
            return (nextInt() & 1) != 0;
        }
    }
}
