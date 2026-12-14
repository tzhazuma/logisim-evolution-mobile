package com.logisim.evolution.mobile;

/** Component kinds allowed by shared/circuit-schema.json. */
public enum ComponentType {
    INPUT("input", "输入", 0, false),
    OUTPUT("output", "输出", 1, false),
    AND("and", "与", 2, true),
    OR("or", "或", 2, true),
    XOR("xor", "异或", 2, true),
    NOT("not", "非", 1, true),
    NAND("nand", "与非", 2, true),
    NOR("nor", "或非", 2, true);

    private final String jsonName;
    private final String displayName;
    private final int inputCount;
    private final boolean gate;

    ComponentType(String jsonName, String displayName, int inputCount, boolean gate) {
        this.jsonName = jsonName;
        this.displayName = displayName;
        this.inputCount = inputCount;
        this.gate = gate;
    }

    public String jsonName() {
        return jsonName;
    }

    public String displayName() {
        return displayName;
    }

    public int inputCount() {
        return inputCount;
    }

    public boolean isGate() {
        return gate;
    }

    public boolean isSink() {
        return this == OUTPUT;
    }

    public LogicValue compute(LogicValue[] inputs) {
        switch (this) {
            case AND: {
                LogicValue result = LogicValue.ONE;
                for (LogicValue input : inputs) {
                    result = result.and(input);
                }
                return result;
            }
            case OR: {
                LogicValue result = LogicValue.ZERO;
                for (LogicValue input : inputs) {
                    result = result.or(input);
                }
                return result;
            }
            case XOR: {
                LogicValue result = LogicValue.ZERO;
                for (LogicValue input : inputs) {
                    result = result.xor(input);
                }
                return result;
            }
            case NOT:
                return inputs.length > 0 ? inputs[0].not() : LogicValue.UNKNOWN;
            case NAND: {
                LogicValue result = LogicValue.ONE;
                for (LogicValue input : inputs) {
                    result = result.and(input);
                }
                return result.not();
            }
            case NOR: {
                LogicValue result = LogicValue.ZERO;
                for (LogicValue input : inputs) {
                    result = result.or(input);
                }
                return result.not();
            }
            default:
                return LogicValue.UNKNOWN;
        }
    }

    public static ComponentType fromJson(String name) {
        if (name != null) {
            for (ComponentType type : values()) {
                if (type.jsonName.equals(name)) {
                    return type;
                }
            }
        }
        return null;
    }
}
