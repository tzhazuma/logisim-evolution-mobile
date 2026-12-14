package com.logisim.evolution.mobile;

import java.util.ArrayList;
import java.util.List;

/** In-memory circuit matching shared/circuit-schema.json (format 1). */
public final class Circuit {
    public static final String FORMAT = "logisim-mobile";
    public static final int VERSION = 1;

    public String name = "未命名电路";
    public final List<CircuitComponent> components = new ArrayList<>();
    public final List<Connection> connections = new ArrayList<>();

    public CircuitComponent findComponent(String id) {
        if (id == null) {
            return null;
        }
        for (CircuitComponent component : components) {
            if (id.equals(component.id)) {
                return component;
            }
        }
        return null;
    }

    public Connection findConnection(String from, String to, int input) {
        for (Connection connection : connections) {
            if (connection.from.equals(from)
                    && connection.to.equals(to)
                    && connection.input == input) {
                return connection;
            }
        }
        return null;
    }

    public int connectionCountTo(String id, int input) {
        int count = 0;
        for (Connection connection : connections) {
            if (connection.to.equals(id) && connection.input == input) {
                count++;
            }
        }
        return count;
    }

    public String newId() {
        int index = 1;
        while (findComponent("c" + index) != null) {
            index++;
        }
        return "c" + index;
    }

    public void addComponent(CircuitComponent component) {
        components.add(component);
    }

    public void removeComponent(String id) {
        components.removeIf(component -> component.id.equals(id));
        connections.removeIf(connection -> connection.from.equals(id) || connection.to.equals(id));
    }

    public void removeConnectionAt(int index) {
        if (index >= 0 && index < connections.size()) {
            connections.remove(index);
        }
    }

    public void clear() {
        components.clear();
        connections.clear();
    }

    /** Built-in fallback identical to shared/circuits/half-adder.json. */
    public static Circuit halfAdder() {
        Circuit circuit = new Circuit();
        circuit.name = "Half Adder";
        circuit.components.add(new CircuitComponent("a", ComponentType.INPUT, "A", 80, 120));
        circuit.components.add(new CircuitComponent("b", ComponentType.INPUT, "B", 80, 280));
        circuit.components.add(new CircuitComponent("xor", ComponentType.XOR, "SUM", 360, 100));
        circuit.components.add(new CircuitComponent("and", ComponentType.AND, "CARRY", 360, 280));
        circuit.components.add(new CircuitComponent("sum", ComponentType.OUTPUT, "S", 620, 120));
        circuit.components.add(new CircuitComponent("carry", ComponentType.OUTPUT, "C", 620, 300));

        circuit.connections.add(new Connection("a", "xor", 0));
        circuit.connections.add(new Connection("b", "xor", 1));
        circuit.connections.add(new Connection("a", "and", 0));
        circuit.connections.add(new Connection("b", "and", 1));
        circuit.connections.add(new Connection("xor", "sum", 0));
        circuit.connections.add(new Connection("and", "carry", 0));
        return circuit;
    }

    public Circuit copy() {
        Circuit copy = new Circuit();
        copy.name = name;
        for (CircuitComponent component : components) {
            CircuitComponent duplicate = new CircuitComponent(
                    component.id, component.type, component.label, component.x, component.y);
            duplicate.value = component.value;
            copy.components.add(duplicate);
        }
        for (Connection connection : connections) {
            copy.connections.add(new Connection(connection.from, connection.to, connection.input));
        }
        return copy;
    }
}
