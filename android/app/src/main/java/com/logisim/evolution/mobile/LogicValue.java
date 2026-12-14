package com.logisim.evolution.mobile;

import java.util.List;

/**
 * Four-state signal value, modeled after Logisim's Value semantics.
 * ZERO = 0, ONE = 1, UNKNOWN = X (undriven / indeterminate), ERROR = E (conflict).
 */
public enum LogicValue {
    ZERO("0"),
    ONE("1"),
    UNKNOWN("X"),
    ERROR("E");

    private final String symbol;

    LogicValue(String symbol) {
        this.symbol = symbol;
    }

    public String symbol() {
        return symbol;
    }

    public boolean isKnown() {
        return this == ZERO || this == ONE;
    }

    public static LogicValue of(boolean value) {
        return value ? ONE : ZERO;
    }

    public LogicValue not() {
        switch (this) {
            case ZERO:
                return ONE;
            case ONE:
                return ZERO;
            case ERROR:
                return ERROR;
            default:
                return ERROR;
        }
    }

    /** AND: FALSE dominates; an indeterminate non-FALSE result is ERROR. */
    public LogicValue and(LogicValue other) {
        if (this == ZERO || other == ZERO) {
            return ZERO;
        }
        if (this == ERROR || other == ERROR) {
            return ERROR;
        }
        if (this == UNKNOWN || other == UNKNOWN) {
            return ERROR;
        }
        return ONE;
    }

    /** OR: TRUE dominates; an indeterminate non-TRUE result is ERROR. */
    public LogicValue or(LogicValue other) {
        if (this == ONE || other == ONE) {
            return ONE;
        }
        if (this == ERROR || other == ERROR) {
            return ERROR;
        }
        if (this == UNKNOWN || other == UNKNOWN) {
            return ERROR;
        }
        return ZERO;
    }

    /** ERROR and UNKNOWN propagate through XOR; otherwise parity decides. */
    public LogicValue xor(LogicValue other) {
        if (this == ERROR || other == ERROR) {
            return ERROR;
        }
        if (this == UNKNOWN || other == UNKNOWN) {
            return ERROR;
        }
        return this == other ? ZERO : ONE;
    }

    /**
     * Resolves all drivers of a single input port. No driver means UNKNOWN.
     * UNKNOWN yields to a driven value; conflicting known values become ERROR.
     */
    public static LogicValue merge(List<LogicValue> drivers) {
        if (drivers == null || drivers.isEmpty()) {
            return UNKNOWN;
        }
        LogicValue result = UNKNOWN;
        for (LogicValue value : drivers) {
            if (result == ERROR || value == ERROR) {
                result = ERROR;
            } else if (result == UNKNOWN) {
                result = value;
            } else if (value != UNKNOWN && value != result) {
                result = ERROR;
            }
        }
        return result;
    }
}
