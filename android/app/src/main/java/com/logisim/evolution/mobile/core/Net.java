package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * A single net connecting one or more driver ports to sink ports.
 * Values are resolved on demand; the net itself only carries topology.
 */
public final class Net {

    public record Point(int x, int y) {
    }

    public record Endpoint(String componentId, int portId) {

        public Endpoint {
            if (componentId == null || componentId.isBlank()) {
                throw new IllegalArgumentException("componentId must not be blank");
            }
            if (portId < 0) {
                throw new IllegalArgumentException("portId must be non-negative: " + portId);
            }
        }
    }

    private final int id;
    private final int width;
    private final List<Point> points;
    private final List<Endpoint> drivers;
    private final List<Endpoint> sinks;
    private final String[] driverKeys;

    public Net(int id, int width, List<Point> points,
            List<Endpoint> drivers, List<Endpoint> sinks) {
        if (id < 0) {
            throw new IllegalArgumentException("id must be non-negative: " + id);
        }
        if (width < 1 || width > Value.MAX_WIDTH) {
            throw new IllegalArgumentException(
                    "width must be between 1 and " + Value.MAX_WIDTH + ": " + width);
        }
        this.id = id;
        this.width = width;
        this.points = copyPoints(points);
        this.drivers = copyEndpoints(drivers, "drivers");
        this.sinks = copyEndpoints(sinks, "sinks");
        this.driverKeys = new String[this.drivers.size()];
        for (int i = 0; i < this.drivers.size(); i++) {
            final var driver = this.drivers.get(i);
            this.driverKeys[i] = driver.componentId() + ":" + driver.portId();
        }
    }

    private static List<Point> copyPoints(List<Point> points) {
        if (points == null) {
            throw new IllegalArgumentException("points must not be null");
        }
        final var copy = new ArrayList<Point>(points.size());
        for (final var point : points) {
            copy.add(Objects.requireNonNull(point, "point must not be null"));
        }
        return Collections.unmodifiableList(copy);
    }

    private static List<Endpoint> copyEndpoints(List<Endpoint> endpoints, String name) {
        if (endpoints == null) {
            throw new IllegalArgumentException(name + " must not be null");
        }
        final var unique = new LinkedHashSet<Endpoint>();
        for (final var endpoint : endpoints) {
            if (!unique.add(Objects.requireNonNull(endpoint, name + " entry must not be null"))) {
                throw new IllegalArgumentException("duplicate " + name + " entry: " + endpoint);
            }
        }
        return Collections.unmodifiableList(new ArrayList<>(unique));
    }

    public int id() {
        return id;
    }

    public int width() {
        return width;
    }

    public List<Point> points() {
        return points;
    }

    public List<Endpoint> drivers() {
        return drivers;
    }

    public List<Endpoint> sinks() {
        return sinks;
    }

    /**
     * Resolves the net value by combining every driver value, in driver order.
     * Missing values are treated as all-unknown; narrower drivers are padded
     * with unknown bits. Conflicting known bits become {@link Value.Signal#ERROR}.
     */
    public Value resolve(Map<String, Value> drivenValues) {
        if (drivenValues == null) {
            return Value.unknown(width);
        }
        final int driverCount = drivers.size();
        if (driverCount == 0) {
            return Value.unknown(width);
        }
        if (driverCount == 1) {
            return resolveDriver(drivenValues, drivers.get(0), driverKeys[0]);
        }
        var result = Value.NIL;
        for (int i = 0; i < driverCount; i++) {
            result = result.combine(resolveDriver(drivenValues, drivers.get(i), driverKeys[i]));
        }
        return result;
    }

    private Value resolveDriver(Map<String, Value> drivenValues, Endpoint endpoint,
            String key) {
        var value = drivenValues.get(key);
        if (value == null) {
            value = drivenValues.get(endpoint.componentId());
        }
        if (value == null) {
            return Value.unknown(width);
        }
        return value.width() == width ? value : fitWidth(value, width);
    }

    private static Value fitWidth(Value value, int width) {
        if (value.width() < width) {
            return value.extendWidth(width, Value.UNKNOWN);
        }
        return Value.error(width);
    }

    @Override
    public String toString() {
        return "Net{id=" + id + ", width=" + width
                + ", drivers=" + drivers + ", sinks=" + sinks + "}";
    }
}
