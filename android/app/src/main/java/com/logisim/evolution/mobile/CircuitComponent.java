package com.logisim.evolution.mobile;

/** One placed component. x/y are the top-left corner in circuit coordinates. */
public final class CircuitComponent {
    public String id;
    public ComponentType type;
    public String label;
    public double x;
    public double y;
    public boolean value;

    public CircuitComponent(String id, ComponentType type, String label, double x, double y) {
        this.id = id;
        this.type = type;
        this.label = label == null ? "" : label;
        this.x = x;
        this.y = y;
    }

    public float width() {
        return type == ComponentType.INPUT || type == ComponentType.OUTPUT ? 76f : 84f;
    }

    public float height() {
        return type == ComponentType.INPUT || type == ComponentType.OUTPUT ? 50f : 60f;
    }

    public float centerX() {
        return (float) x + width() / 2f;
    }

    public float centerY() {
        return (float) y + height() / 2f;
    }

    public String displayName() {
        if (label != null && !label.isEmpty()) {
            return label;
        }
        return type.displayName();
    }

    public float inputPortX() {
        return (float) x;
    }

    public float inputPortY(int index) {
        if (type.inputCount() <= 1) {
            return centerY();
        }
        return (float) y + height() * (index == 0 ? 0.3f : 0.7f);
    }

    public float outputPortX() {
        return (float) x + width();
    }

    public float outputPortY() {
        return centerY();
    }
}
