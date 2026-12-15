package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Deterministic Poke tool support for mapped interactive components.
 *
 * <p>Covers input Pins, Button, DipSwitch, Switch, Slider, Joystick, Keyboard,
 * TwoWaySwitch and Matrix Keypad. Unsupported components report a clear
 * status instead of silently doing nothing. State mutations happen on the
 * live mapping state objects and are visible after the next simulation run.
 */
public final class CircPokeSupport {

    private CircPokeSupport() {
    }

    public record Result(boolean changed, String message) {
    }

    public record Target(int componentIndex, String mappedId, String label, String componentName) {
    }

    private static final String[] JOYSTICK_CYCLE = {
            "0,0", "14,0", "0,14", "-14,0", "0,-14"
    };

    private static final String[] KEYPAD_LABELS = {
            "1", "2", "3", "A", "4", "5", "6", "B",
            "7", "8", "9", "C", "*", "0", "#", "D"
    };

    public static boolean isPokeableName(String name) {
        if (name == null) {
            return false;
        }
        return switch (name) {
            case "Pin", "Button", "DipSwitch", "Switch", "Slider", "Joystick",
                    "Keyboard", "TwoWaySwitch", "Matrix Keypad" -> true;
            default -> false;
        };
    }

    /** Pokes the component at {@code componentIndex} mapped under {@code mappedId}. */
    public static Result poke(CircSimulationMapper.MappingResult mapping, String mappedId,
            CircProject.Component component) {
        if (mapping == null || mappedId == null || component == null) {
            return new Result(false, "未映射，无法 Poke");
        }
        try {
            final String name = component.name();
            final CircSimulationMapper.ComponentInfo info = mapping.info(mappedId);
            if ("Pin".equals(name)) {
                if (info == null || info.kind() != CircSimulationMapper.Kind.INPUT_PIN) {
                    return new Result(false, "输出 Pin 不可 Poke");
                }
                final Value current = mapping.pinValue(mappedId);
                final boolean bit0 = current.get(0) == Value.Signal.TRUE;
                mapping.setPinBit(mappedId, 0, !bit0);
                final String label = labelOf(info, mappedId);
                return new Result(true, label + " = " + mapping.pinValue(mappedId).toHexString());
            }
            if ("Button".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.button() == null) {
                    return unsupported(name);
                }
                final IoComponents.ButtonState state = def.button();
                state.setPressed(!state.isPressed());
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + (state.isPressed() ? " 按下" : " 释放")
                        + " -> " + state.value().toHexString());
            }
            if ("DipSwitch".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.dipSwitch() == null) {
                    return unsupported(name);
                }
                final IoComponents.DipSwitchState state = def.dipSwitch();
                state.toggleBit(0);
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + " = 0x" + Integer.toHexString(state.getValue()));
            }
            if ("Switch".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.switchState() == null) {
                    return unsupported(name);
                }
                final IoComponents.SwitchState state = def.switchState();
                state.toggle();
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + (state.isClosed() ? " 闭合" : " 断开"));
            }
            if ("TwoWaySwitch".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.twoWaySwitch() == null) {
                    return unsupported(name);
                }
                final IoComponents.TwoWaySwitchState state = def.twoWaySwitch();
                state.toggle();
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + (state.isToggled() ? " 选中 B" : " 选中 A"));
            }
            if ("Slider".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.slider() == null) {
                    return unsupported(name);
                }
                final IoComponents.SliderState state = def.slider();
                final int bits = Math.max(1, Math.min(8, state.getCurrentBitWidth()));
                final int modulus = 1 << bits;
                final int next = (state.getValue() + 1) % modulus;
                state.setValue(next);
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + " = " + state.getValue());
            }
            if ("Joystick".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.joystick() == null) {
                    return unsupported(name);
                }
                final IoComponents.JoystickState state = def.joystick();
                int currentIndex = 0;
                for (int i = 0; i < JOYSTICK_CYCLE.length; i++) {
                    final String[] parts = JOYSTICK_CYCLE[i].split(",");
                    if (Integer.parseInt(parts[0]) == state.getX()
                            && Integer.parseInt(parts[1]) == state.getY()) {
                        currentIndex = i;
                        break;
                    }
                }
                final String[] next = JOYSTICK_CYCLE[(currentIndex + 1) % JOYSTICK_CYCLE.length]
                        .split(",");
                state.setPosition(Integer.parseInt(next[0]), Integer.parseInt(next[1]));
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + " = (" + state.getX() + "," + state.getY() + ")");
            }
            if ("Keyboard".equals(name)) {
                final IoComponents.Definition def = mapping.ioDefinition(mappedId);
                if (def == null || def.keyboard() == null) {
                    return unsupported(name);
                }
                final IoComponents.KeyboardState state = def.keyboard();
                if (state.length() >= state.capacity()) {
                    state.clear();
                }
                final char next = (char) ('0' + (state.length() % 10));
                state.insert(next);
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + " 输入 '" + next + "' 缓冲=\"" + state.bufferString() + "\"");
            }
            if ("Matrix Keypad".equals(name)) {
                final AdvancedIoComponents.Definition def =
                        mapping.advancedIoDefinition(mappedId);
                if (def == null || def.matrixKeypad() == null) {
                    return unsupported(name);
                }
                final AdvancedIoComponents.MatrixKeypadState state = def.matrixKeypad();
                int pressed = -1;
                final boolean[][] snapshot = state.snapshot();
                for (int r = 0; r < 4 && pressed < 0; r++) {
                    for (int c = 0; c < 4; c++) {
                        if (snapshot[r][c]) {
                            pressed = r * 4 + c;
                            break;
                        }
                    }
                }
                final int next = (pressed + 1) % 16;
                state.releaseAll();
                state.press(next / 4, next % 4);
                return new Result(true, labelOf(def.attributes(), mappedId, name)
                        + " 按下 " + KEYPAD_LABELS[next]);
            }
            return unsupported(name);
        } catch (RuntimeException error) {
            final String reason = error.getMessage() == null
                    ? error.getClass().getSimpleName() : error.getMessage();
            return new Result(false, component.name() + " Poke 失败: " + reason);
        }
    }

    private static Result unsupported(String name) {
        return new Result(false, "该组件不支持 Poke: " + name);
    }

    private static String labelOf(CircSimulationMapper.ComponentInfo info, String fallback) {
        return info.label() == null || info.label().isEmpty() ? fallback : info.label();
    }

    private static String labelOf(java.util.Map<String, String> attributes, String fallback,
            String componentName) {
        final String label = attributes == null ? null : attributes.get("label");
        return label == null || label.isEmpty() ? componentName + "(" + fallback + ")" : label;
    }

    /** Interactive targets in the scope's circuit using the expanded mapping ids. */
    public static List<Target> collectTargets(CircProject project,
            CircSimulationMapper.MappingResult mapping, String circuitName,
            String mappingPrefix) {
        final List<Target> result = new ArrayList<>();
        if (project == null || mapping == null || circuitName == null) {
            return result;
        }
        final CircProject.Circuit circuit = project.circuit(circuitName);
        if (circuit == null) {
            return result;
        }
        final String prefix = mappingPrefix == null ? "" : mappingPrefix;
        final List<CircProject.Component> components = circuit.components();
        for (int i = 0; i < components.size(); i++) {
            final CircProject.Component component = components.get(i);
            if (!isPokeableName(component.name())) {
                continue;
            }
            final String id = prefix + "c" + i;
            if ("Pin".equals(component.name())) {
                final CircSimulationMapper.ComponentInfo info = mapping.info(id);
                if (info == null || info.kind() != CircSimulationMapper.Kind.INPUT_PIN) {
                    continue;
                }
            } else if (mapping.ioDefinition(id) == null
                    && mapping.advancedIoDefinition(id) == null) {
                continue;
            }
            String label = component.attribute("label");
            if (label == null || label.isEmpty()) {
                label = component.name();
            }
            result.add(new Target(i, id, label + " #" + i, component.name()));
        }
        return result;
    }

    /** Targets inside a hierarchy scope node. */
    public static List<Target> collectScopeTargets(CircProject project,
            CircSimulationMapper.MappingResult mapping, HierarchyModel.Node node) {
        if (node == null || node.missing || node.cyclic) {
            return new ArrayList<>();
        }
        return collectTargets(project, mapping, node.circuitName, node.mappingPrefix);
    }

    /** Targets of one subcircuit instance on the current top-level circuit. */
    public static List<Target> collectInstanceTargets(CircProject project,
            CircSimulationMapper.MappingResult mapping, CircProject.Component instance,
            int instanceIndex) {
        if (project == null || mapping == null || instance == null) {
            return new ArrayList<>();
        }
        return collectTargets(project, mapping, instance.name(), "c" + instanceIndex + "/");
    }

    /** Best-effort current value text for a mapped interactive target. */
    public static String describe(CircSimulationMapper.MappingResult mapping, Target target,
            Simulator.Result simulation) {
        if (mapping == null || target == null) {
            return "";
        }
        try {
            final CircSimulationMapper.ComponentInfo info = mapping.info(target.mappedId());
            if (info != null && info.kind() == CircSimulationMapper.Kind.INPUT_PIN) {
                return mapping.pinValue(target.mappedId()).toHexString();
            }
            final IoComponents.Definition io = mapping.ioDefinition(target.mappedId());
            if (io != null) {
                switch (target.componentName()) {
                    case "Button":
                        if (io.button() != null) {
                            return io.button().isPressed() ? "按下" : "释放";
                        }
                        break;
                    case "DipSwitch":
                        if (io.dipSwitch() != null) {
                            return "0x" + Integer.toHexString(io.dipSwitch().getValue());
                        }
                        break;
                    case "Switch":
                        if (io.switchState() != null) {
                            return io.switchState().isClosed() ? "闭合" : "断开";
                        }
                        break;
                    case "TwoWaySwitch":
                        if (io.twoWaySwitch() != null) {
                            return io.twoWaySwitch().isToggled() ? "B" : "A";
                        }
                        break;
                    case "Slider":
                        if (io.slider() != null) {
                            return String.valueOf(io.slider().getValue());
                        }
                        break;
                    case "Joystick":
                        if (io.joystick() != null) {
                            return "(" + io.joystick().getX() + "," + io.joystick().getY() + ")";
                        }
                        break;
                    case "Keyboard":
                        if (io.keyboard() != null) {
                            return "[" + io.keyboard().bufferString() + "]";
                        }
                        break;
                    default:
                        break;
                }
            }
            final AdvancedIoComponents.Definition adv =
                    mapping.advancedIoDefinition(target.mappedId());
            if (adv != null && adv.matrixKeypad() != null) {
                final boolean[][] matrix = adv.matrixKeypad().snapshot();
                for (int r = 0; r < 4; r++) {
                    for (int c = 0; c < 4; c++) {
                        if (matrix[r][c]) {
                            return "键 " + KEYPAD_LABELS[r * 4 + c];
                        }
                    }
                }
                return "无按键";
            }
            if (info != null) {
                final List<CircSimulationMapper.PortPlacement> ports =
                        mapping.ports(target.mappedId());
                if (!ports.isEmpty() && simulation != null) {
                    final Value value = simulation.value(ports.get(0).netId());
                    if (value != null) {
                        return value.toHexString();
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // Fall through to blank status.
        }
        return "";
    }

    static String lower(String value) {
        return value == null ? "" : value.trim().toLowerCase(Locale.ROOT);
    }
}
