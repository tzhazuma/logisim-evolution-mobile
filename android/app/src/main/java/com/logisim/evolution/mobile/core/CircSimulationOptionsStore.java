package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Persists simulation options in the current circuit's {@code <a name="...">}
 * attributes. Only non-default values are written, so untouched circuits keep
 * their original XML byte structure and default simulator behavior.
 */
public final class CircSimulationOptionsStore {

    private static final String[] OPTION_ALIASES = {
        "simlimit", "simulationLimit", "simulation_limit",
        "undefinedPolicy", "undefinedInputPolicy", "undefinedGatePolicy",
        "randomSeed", "randseed", "simulationSeed",
        "deterministicRandom", "deterministicRandomization", "deterministic",
        "memStartUnknown", "memoryInitialUnknown", "MemStartUnknown"
    };

    private CircSimulationOptionsStore() {
    }

    /** Reads options from the named circuit's attributes, falling back to defaults. */
    public static SimulationOptions.Config optionsFor(CircProject project, String circuitName) {
        final CircProject.Circuit circuit = project == null ? null : project.circuit(circuitName);
        if (circuit == null) {
            return SimulationOptions.defaults();
        }
        try {
            return SimulationOptions.fromAttributes(circuit.attributes());
        } catch (RuntimeException ignored) {
            return SimulationOptions.defaults();
        }
    }

    /** Returns a copy of {@code project} with options stored on the named circuit. */
    public static CircProject withOptions(CircProject project, String circuitName,
            SimulationOptions.Config config) {
        Objects.requireNonNull(project, "project must not be null");
        Objects.requireNonNull(config, "config must not be null");
        final SimulationOptions.Error error = SimulationOptions.validate(config);
        if (error != null) {
            throw new IllegalArgumentException("invalid simulation options: " + error);
        }
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            return project;
        }
        final boolean defaults = isDefault(config);
        final Map<String, String> optionAttrs = defaults
                ? Map.of() : SimulationOptions.toAttributes(config);

        final Map<String, String> attrs = new LinkedHashMap<>(circuit.attributes());
        for (final String key : new ArrayList<>(attrs.keySet())) {
            if (isOptionKey(key)) {
                attrs.remove(key);
            }
        }
        attrs.putAll(optionAttrs);
        if (attrs.equals(circuit.attributes())) {
            return project;
        }

        final List<CircProject.XmlPart> parts = new ArrayList<>();
        final var emitted = new java.util.HashSet<String>();
        for (final CircProject.XmlPart part : circuit.parts()) {
            if (part.kind == CircProject.XmlPart.Kind.ATTRIBUTE) {
                if (attrs.containsKey(part.key)) {
                    parts.add(CircProject.XmlPart.attribute(part.key));
                    emitted.add(part.key);
                }
            } else {
                parts.add(part);
            }
        }
        for (final String key : attrs.keySet()) {
            if (!emitted.contains(key)) {
                parts.add(CircProject.XmlPart.attribute(key));
            }
        }
        final CircProject.Circuit updated = new CircProject.Circuit(circuit.name(), attrs,
                circuit.extraAttributes(), circuit.components(), circuit.wires(), parts);

        final List<CircProject.Circuit> circuits =
                new ArrayList<>(project.circuits().size());
        for (final CircProject.Circuit existing : project.circuits()) {
            circuits.add(existing.name().equals(circuit.name()) ? updated : existing);
        }
        return new CircProject(project.attributes(), project.mainCircuitName(),
                project.libraries(), circuits, project.parts(),
                project.mainExtraAttributes(), project.mainExtraChildren(),
                project.prologueNodes(), project.epilogueNodes());
    }

    private static boolean isDefault(SimulationOptions.Config config) {
        final SimulationOptions.Config defaults = SimulationOptions.defaults();
        return config.simulationLimit() == defaults.simulationLimit()
                && config.undefinedPolicy() == defaults.undefinedPolicy()
                && config.randomSeed() == defaults.randomSeed()
                && config.deterministicRandomization() == defaults.deterministicRandomization()
                && config.memoryInitialUnknown() == defaults.memoryInitialUnknown();
    }

    private static boolean isOptionKey(String key) {
        if (key == null) {
            return false;
        }
        final String lower = key.toLowerCase(Locale.ROOT);
        for (final String alias : OPTION_ALIASES) {
            if (alias.toLowerCase(Locale.ROOT).equals(lower)) {
                return true;
            }
        }
        return false;
    }
}
