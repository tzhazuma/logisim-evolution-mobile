package com.logisim.evolution.mobile;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Reads and writes the shared logisim-mobile JSON format (version 1). */
public final class CircuitJson {
    private CircuitJson() {
    }

    public static String toJson(Circuit circuit) {
        try {
            JSONObject root = new JSONObject();
            root.put("format", Circuit.FORMAT);
            root.put("version", Circuit.VERSION);
            root.put("name", circuit.name == null || circuit.name.isEmpty()
                    ? "未命名电路" : circuit.name);

            JSONArray components = new JSONArray();
            for (CircuitComponent component : circuit.components) {
                JSONObject object = new JSONObject();
                object.put("id", component.id);
                object.put("type", component.type.jsonName());
                if (component.label != null && !component.label.isEmpty()) {
                    object.put("label", component.label);
                }
                object.put("x", component.x);
                object.put("y", component.y);
                if (component.type == ComponentType.INPUT) {
                    object.put("value", component.value);
                }
                components.put(object);
            }
            root.put("components", components);

            JSONArray connections = new JSONArray();
            for (Connection connection : circuit.connections) {
                JSONObject object = new JSONObject();
                object.put("from", connection.from);
                object.put("to", connection.to);
                object.put("input", connection.input);
                connections.put(object);
            }
            root.put("connections", connections);
            return root.toString(2);
        } catch (JSONException exception) {
            return null;
        }
    }

    /** Returns null when the payload is missing or violates the shared schema. */
    public static Circuit fromJson(String json) {
        if (json == null) {
            return null;
        }
        try {
            JSONObject root = new JSONObject(json);
            if (!Circuit.FORMAT.equals(root.optString("format", ""))) {
                return null;
            }
            if (root.optInt("version", -1) != Circuit.VERSION) {
                return null;
            }
            JSONArray components = root.optJSONArray("components");
            if (components == null) {
                return null;
            }

            Circuit circuit = new Circuit();
            String name = root.optString("name", "");
            circuit.name = name.isEmpty() ? "未命名电路" : name;

            for (int i = 0; i < components.length(); i++) {
                JSONObject object = components.optJSONObject(i);
                if (object == null) {
                    continue;
                }
                String id = object.optString("id", "");
                if (!id.matches("[A-Za-z0-9_-]+") || circuit.findComponent(id) != null) {
                    continue;
                }
                ComponentType type = ComponentType.fromJson(object.optString("type", ""));
                if (type == null || !object.has("x") || !object.has("y")) {
                    continue;
                }
                double x = object.optDouble("x", Double.NaN);
                double y = object.optDouble("y", Double.NaN);
                if (!Double.isFinite(x) || !Double.isFinite(y)) {
                    continue;
                }
                CircuitComponent component = new CircuitComponent(
                        id, type, object.optString("label", ""), x, y);
                component.value = type == ComponentType.INPUT
                        && object.optBoolean("value", false);
                circuit.addComponent(component);
            }

            JSONArray connections = root.optJSONArray("connections");
            if (connections != null) {
                for (int i = 0; i < connections.length(); i++) {
                    JSONObject object = connections.optJSONObject(i);
                    if (object == null) {
                        continue;
                    }
                    String from = object.optString("from", "");
                    String to = object.optString("to", "");
                    CircuitComponent source = circuit.findComponent(from);
                    CircuitComponent target = circuit.findComponent(to);
                    if (source == null || target == null || target.type.inputCount() == 0) {
                        continue;
                    }
                    int input = object.optInt("input", -1);
                    if (input < 0 || input >= target.type.inputCount()) {
                        continue;
                    }
                    if (circuit.findConnection(from, to, input) == null) {
                        circuit.connections.add(new Connection(from, to, input));
                    }
                }
            }
            return circuit;
        } catch (JSONException exception) {
            return null;
        }
    }
}
